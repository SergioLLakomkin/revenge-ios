import SwiftUI
import MediaPlayer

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
                !$0.isCloudItem && !$0.hasProtectedAsset && $0.playbackDuration > 0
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

/// Время отдельно от остального состояния, чтобы список не перерисовывался каждые полсекунды
final class Clock: ObservableObject {
    @Published var time: Double = 0
}

final class PlayerModel: ObservableObject {
    private let mp = MPMusicPlayerController.applicationQueuePlayer
    let clock = Clock()
    @Published var current: MPMediaItem?
    @Published var isPlaying = false
    @Published var shuffle = false
    @Published var repeatAll = false
    @Published var rate: Float = 1.0
    private var timer: Timer?

    init() {
        mp.beginGeneratingPlaybackNotifications()
        let nc = NotificationCenter.default
        nc.addObserver(forName: .MPMusicPlayerControllerNowPlayingItemDidChange, object: mp, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.current = self.mp.nowPlayingItem
            self.mp.currentPlaybackRate = self.rate
        }
        nc.addObserver(forName: .MPMusicPlayerControllerPlaybackStateDidChange, object: mp, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.isPlaying = self.mp.playbackState == .playing
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            let t = self.mp.currentPlaybackTime
            if t.isFinite { self.clock.time = t }
        }
    }

    func play(_ items: [MPMediaItem], start: MPMediaItem? = nil, shuffled: Bool = false) {
        guard !items.isEmpty else { return }
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(itemCollection: MPMediaItemCollection(items: items))
        if let start { descriptor.startItem = start }
        mp.setQueue(with: descriptor)
        mp.shuffleMode = shuffled ? .songs : .off
        shuffle = shuffled
        mp.repeatMode = repeatAll ? .all : .none
        mp.currentPlaybackRate = rate
        mp.play()
    }

    func toggle() { isPlaying ? mp.pause() : mp.play() }
    func next() { mp.skipToNextItem() }
    func previous() {
        if clock.time > 3 { mp.skipToBeginning(); clock.time = 0 } else { mp.skipToPreviousItem() }
    }
    func seek(_ t: Double) { mp.currentPlaybackTime = t; clock.time = t }
    func toggleShuffle() { shuffle.toggle(); mp.shuffleMode = shuffle ? .songs : .off }
    func toggleRepeat() { repeatAll.toggle(); mp.repeatMode = repeatAll ? .all : .none }
    func setRate(_ r: Float) { rate = r; mp.currentPlaybackRate = r }
}

final class ArtCache {
    static let shared = ArtCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for item: MPMediaItem, size: CGFloat) async -> UIImage? {
        let key = "\(item.persistentID)-\(Int(size))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let img = await Task.detached(priority: .utility) {
            item.artwork?.image(at: CGSize(width: size, height: size))
        }.value
        if let img { cache.setObject(img, forKey: key) }
        return img
    }
}
