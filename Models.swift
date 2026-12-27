import SwiftUI
import MediaPlayer
import AVFoundation

// MARK: - Эквалайзер (те же пресеты, что в версии для ПК)
enum EQ {
    static let freqs: [Float] = [60, 120, 250, 500, 1000, 2000, 4000, 8000, 12000]
    static let labels = ["60", "120", "250", "500", "1k", "2k", "4k", "8k", "12k"]
    static let presets: [(name: String, gains: [Float])] = [
        ("Без фанатизма", [0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Пизда соседям", [12, 11, 10, 8, 5, 2, 0, -2, -3]),
        ("200 по МКАДу", [6, 5, 3, 1, 2, 4, 5, 4, 3]),
        ("Минус уши", [-2, -2, -1, 0, 1, 3, 6, 9, 10]),
        ("Гаражная романтика", [5, 4, 2, -1, 1, 3, 5, 4, 2]),
        ("Клубняк", [7, 6, 3, 0, -1, 2, 5, 6, 5]),
        ("Midnight Tokyo", [5, 3, 1, 0, 1, 3, 4, 3, 2])
    ]
}

// MARK: - Медиатека
final class Library: ObservableObject {
    @Published var tracks: [MPMediaItem] = []
    @Published var denied = false
    @Published var loaded = false

    func start() {
        guard !loaded else { return }
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized:
            load()
        case .notDetermined:
            MPMediaLibrary.requestAuthorization { status in
                DispatchQueue.main.async {
                    if status == .authorized { self.load() } else { self.denied = true }
                }
            }
        default:
            denied = true
        }
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            let items = (MPMediaQuery.songs().items ?? []).filter {
                !$0.isCloudItem && !$0.hasProtectedAsset && $0.playbackDuration > 0 && $0.assetURL != nil
            }
            DispatchQueue.main.async {
                self.tracks = items
                self.loaded = true
            }
        }
    }
}

final class Favs: ObservableObject {
    @Published private(set) var ids: Set<String>

    init() { ids = Set(UserDefaults.standard.stringArray(forKey: "favs") ?? []) }

    func has(_ item: MPMediaItem) -> Bool { ids.contains(String(item.persistentID)) }

    func toggle(_ item: MPMediaItem) {
        let key = String(item.persistentID)
        if ids.contains(key) { ids.remove(key) } else { ids.insert(key) }
        UserDefaults.standard.set(Array(ids), forKey: "favs")
    }
}

/// Время отдельно, чтобы список не перерисовывался каждые полсекунды
final class Clock: ObservableObject {
    @Published var time: Double = 0
}

// MARK: - Плеер на AVAudioEngine: скорость меняет и тон (как «slowed» на ПК), есть эквалайзер
final class PlayerModel: ObservableObject {
    let clock = Clock()
    @Published var current: MPMediaItem?
    @Published var isPlaying = false
    @Published var shuffle = false
    @Published var repeatAll = false
    @Published var rate: Float = 1.0
    @Published var eqGains: [Float]
    @Published var eqPreset: String

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let varispeed = AVAudioUnitVarispeed()
    private let eq = AVAudioUnitEQ(numberOfBands: 9)
    private var file: AVAudioFile?
    private var startOffset: Double = 0
    private var queue: [MPMediaItem] = []
    private var order: [Int] = []
    private var pos = 0
    private var generation = 0
    private var idle = true
    private var timer: Timer?

    init() {
        let saved = UserDefaults.standard.array(forKey: "eq") as? [Double]
        eqGains = (saved?.count == 9) ? saved!.map { Float($0) } : EQ.presets[0].gains
        eqPreset = UserDefaults.standard.string(forKey: "eqp") ?? EQ.presets[0].name

        for (i, f) in EQ.freqs.enumerated() {
            let b = eq.bands[i]
            b.filterType = .parametric
            b.frequency = f
            b.bandwidth = 1.33
            b.gain = eqGains[i]
            b.bypass = false
        }
        engine.attach(node)
        engine.attach(varispeed)
        engine.attach(eq)

        let nc = NotificationCenter.default
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let self,
                  let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: v) else { return }
            if type == .began {
                self.pause()
            } else if let o = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                      AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) {
                self.resume()
            }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let v = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: v) == .oldDeviceUnavailable else { return }
            self?.pause()
        }
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.recover()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.isPlaying, let item = self.current else { return }
            self.clock.time = min(self.currentTime(), item.playbackDuration)
        }
        setupRemote()
    }

    // MARK: Очередь
    func play(_ items: [MPMediaItem], start: MPMediaItem? = nil, shuffled: Bool = false) {
        guard !items.isEmpty else { return }
        queue = items
        shuffle = shuffled
        buildOrder(first: start.flatMap { s in items.firstIndex(where: { $0.persistentID == s.persistentID }) })
        startTrack(at: pos)
    }

    private func buildOrder(first: Int?) {
        var idx = Array(queue.indices)
        if shuffle {
            idx.shuffle()
            if let f = first, let p = idx.firstIndex(of: f) { idx.swapAt(0, p) }
            order = idx
        } else {
            order = idx
        }
        pos = shuffle ? 0 : (first ?? 0)
    }

    private func startTrack(at p: Int, offset: Double = 0, autoplay: Bool = true) {
        guard p >= 0, p < order.count else { return }
        let p0 = p
        pos = p0
        let item = queue[order[p0]]
        guard let url = item.assetURL, let f = try? AVAudioFile(forReading: url) else {
            if p0 + 1 < order.count { startTrack(at: p0 + 1) }
            return
        }
        generation += 1
        let gen = generation
        node.stop()
        engine.stop()
        file = f
        let fmt = f.processingFormat
        engine.connect(node, to: varispeed, format: fmt)
        engine.connect(varispeed, to: eq, format: fmt)
        engine.connect(eq, to: engine.mainMixerNode, format: fmt)
        varispeed.rate = rate
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        do { try engine.start() } catch { return }
        startOffset = offset
        idle = false
        schedule(from: offset, gen: gen)
        current = item
        clock.time = offset
        if autoplay { node.play() }
        isPlaying = autoplay
        updateNowPlaying()
    }

    private func schedule(from offset: Double, gen: Int) {
        guard let f = file else { return }
        let sr = f.processingFormat.sampleRate
        let startFrame = AVAudioFramePosition(offset * sr)
        let frames = AVAudioFrameCount(max(0, f.length - startFrame))
        guard frames > 0 else { DispatchQueue.main.async { self.finished(gen) }; return }
        node.scheduleSegment(f, startingFrame: startFrame, frameCount: frames, at: nil,
                             completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { self?.finished(gen) }
        }
    }

    private func finished(_ gen: Int) {
        guard gen == generation else { return }
        next(auto: true)
    }

    private func currentTime() -> Double {
        guard let rt = node.lastRenderTime, let pt = node.playerTime(forNodeTime: rt) else { return clock.time }
        return startOffset + Double(pt.sampleTime) / pt.sampleRate
    }

    private func recover() {
        guard current != nil, !idle else { return }
        let t = clock.time
        startTrack(at: pos, offset: t, autoplay: isPlaying)
    }

    // MARK: Управление
    func pause() {
        guard isPlaying else { return }
        node.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func resume() {
        guard current != nil, !isPlaying else { return }
        if idle { startTrack(at: 0); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
        node.play()
        isPlaying = true
        updateNowPlaying()
    }

    func toggle() { isPlaying ? pause() : resume() }

    func next(auto: Bool = false) {
        if pos + 1 < order.count {
            startTrack(at: pos + 1)
        } else if repeatAll || !auto {
            startTrack(at: 0)
        } else {
            generation += 1
            node.stop()
            idle = true
            isPlaying = false
            clock.time = 0
            updateNowPlaying()
        }
    }

    func previous() {
        if clock.time > 3 || pos == 0 { seek(0) } else { startTrack(at: pos - 1) }
    }

    func seek(_ t: Double) {
        guard file != nil, !idle else { return }
        generation += 1
        let gen = generation
        node.stop()
        startOffset = t
        schedule(from: t, gen: gen)
        if isPlaying { node.play() }
        clock.time = t
        updateNowPlaying()
    }

    func toggleShuffle() {
        guard !queue.isEmpty else { shuffle.toggle(); return }
        let currentIndex = order.indices.contains(pos) ? order[pos] : 0
        shuffle.toggle()
        var idx = Array(queue.indices)
        if shuffle {
            idx.shuffle()
            if let p = idx.firstIndex(of: currentIndex) { idx.swapAt(0, p) }
            order = idx
            pos = 0
        } else {
            order = idx
            pos = currentIndex
        }
    }

    func toggleRepeat() { repeatAll.toggle() }

    func setRate(_ r: Float) {
        rate = r
        varispeed.rate = r
        updateNowPlaying()
    }

    // MARK: Эквалайзер
    func setPreset(_ name: String) {
        guard let p = EQ.presets.first(where: { $0.name == name }) else { return }
        eqGains = p.gains
        eqPreset = name
        applyEQ()
    }

    func setGain(_ i: Int, _ v: Float) {
        eqGains[i] = v
        eqPreset = ""
        applyEQ()
    }

    private func applyEQ() {
        for i in 0..<9 { eq.bands[i].gain = eqGains[i] }
        UserDefaults.standard.set(eqGains.map { Double($0) }, forKey: "eq")
        UserDefaults.standard.set(eqPreset, forKey: "eqp")
    }

    // MARK: Экран блокировки и наушники
    private func setupRemote() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        rc.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        rc.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        rc.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        rc.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { self?.seek(e.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let item = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title ?? "",
            MPMediaItemPropertyArtist: item.artist ?? "",
            MPMediaItemPropertyPlaybackDuration: item.playbackDuration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: clock.time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0.0
        ]
        if let art = item.artwork { info[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

// MARK: - Обложки: из файла, а если их нет, из каталога iTunes (с паузами, у iTunes лимит запросов)
actor ArtFetcher {
    static let shared = ArtFetcher()
    private var next = Date.distantPast

    func fetch(artist: String, title: String) async throws -> Data? {
        let slot = max(next, Date())
        next = slot.addingTimeInterval(3.2)
        let wait = slot.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        try Task.checkCancellation()
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1")
        ]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = (json["results"] as? [[String: Any]])?.first,
              let u = r["artworkUrl100"] as? String,
              let url = URL(string: u.replacingOccurrences(of: "100x100", with: "300x300")) else { return nil }
        return try await URLSession.shared.data(from: url).0
    }
}

final class ArtCache {
    static let shared = ArtCache()
    private let mem = NSCache<NSString, UIImage>()
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("art")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    func image(for item: MPMediaItem, size: CGFloat) async -> UIImage? {
        let id = item.persistentID
        let key = "\(id)-\(Int(size))" as NSString
        if let hit = mem.object(forKey: key) { return hit }

        let own = await Task.detached(priority: .utility) {
            item.artwork?.image(at: CGSize(width: size, height: size))
        }.value
        if let own { mem.setObject(own, forKey: key); return own }

        let file = dir.appendingPathComponent("\(id).jpg")
        if let d = try? Data(contentsOf: file) {
            if let img = UIImage(data: d) { mem.setObject(img, forKey: key); return img }
            return nil
        }
        let artist = item.artist ?? ""
        guard !artist.isEmpty else { return nil }
        try? await Task.sleep(nanoseconds: 400_000_000)
        if Task.isCancelled { return nil }
        do {
            let data = try await ArtFetcher.shared.fetch(artist: artist, title: item.title ?? "")
            try? (data ?? Data()).write(to: file)
            if let data, let img = UIImage(data: data) { mem.setObject(img, forKey: key); return img }
        } catch {}
        return nil
    }
}
