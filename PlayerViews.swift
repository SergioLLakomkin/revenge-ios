import SwiftUI
import MediaPlayer

struct MiniPlayer: View {
    @EnvironmentObject var player: PlayerModel
    @Binding var showPlayer: Bool

    var body: some View {
        if let item = player.current {
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    ArtView(item: item, size: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title ?? "—").font(.subheadline.weight(.bold)).lineLimit(1)
                        Text(item.artist ?? "").font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture { showPlayer = true }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 40, height: 40)
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.title3).frame(width: 36, height: 40)
                }
            }
            .buttonStyle(.plain)
            .padding(10)
            .glass(26)
            .overlay(alignment: .bottom) { MiniProgress(clock: player.clock, duration: item.playbackDuration) }
        }
    }
}

struct MiniProgress: View {
    @ObservedObject var clock: Clock
    let duration: Double

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(LinearGradient(colors: [Theme.cyan, Theme.violet], startPoint: .leading, endPoint: .trailing))
                .frame(width: geo.size.width * min(1, max(0, clock.time / max(duration, 1))), height: 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 2)
        .allowsHitTesting(false)
    }
}

struct SeekBar: View {
    @ObservedObject var clock: Clock
    let duration: Double
    let onSeek: (Double) -> Void
    @State private var dragging: Double?

    var body: some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(get: { dragging ?? min(clock.time, max(duration, 1)) }, set: { dragging = $0 }),
                in: 0...max(duration, 1),
                onEditingChanged: { editing in
                    if !editing, let d = dragging { onSeek(d); dragging = nil }
                }
            )
            .tint(Theme.cyan)
            HStack {
                Text(fmtTime(dragging ?? clock.time))
                Spacer()
                Text(fmtTime(duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }
}

struct EQView: View {
    @EnvironmentObject var player: PlayerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("Эквалайзер").font(.title2.bold())
                        Spacer()
                        Button("Закрыть") { dismiss() }.tint(Theme.cyan)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(EQ.presets, id: \.name) { p in
                                let on = player.eqPreset == p.name
                                Button { player.setPreset(p.name) } label: {
                                    Text(p.name)
                                        .font(.subheadline.weight(.semibold))
                                        .padding(.horizontal, 14).padding(.vertical, 9)
                                        .background(on ? AnyShapeStyle(Theme.cyan.opacity(0.22)) : AnyShapeStyle(.white.opacity(0.07)), in: Capsule())
                                        .overlay(Capsule().strokeBorder(on ? Theme.cyan : .white.opacity(0.15), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    VStack(spacing: 6) {
                        ForEach(0..<9, id: \.self) { i in
                            HStack(spacing: 10) {
                                Text(EQ.labels[i]).font(.caption.weight(.bold)).frame(width: 34, alignment: .leading)
                                Slider(value: Binding(get: { Double(player.eqGains[i]) },
                                                      set: { player.setGain(i, Float($0)) }),
                                       in: -12...12, step: 1)
                                    .tint(Theme.cyan)
                                Text((player.eqGains[i] > 0 ? "+" : "") + "\(Int(player.eqGains[i])) dB")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.6))
                                    .frame(width: 58, alignment: .trailing)
                            }
                        }
                    }
                    .padding(16)
                    .glass(22)
                    Text(player.eqPreset.isEmpty ? "Пользовательская настройка" : player.eqPreset)
                        .font(.footnote).foregroundStyle(.white.opacity(0.5))
                }
                .padding(20)
            }
        }
    }
}

struct NowPlayingView: View {
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var favs: Favs
    @State private var showEQ = false

    var body: some View {
        ZStack {
            Backdrop()
            if let item = player.current {
                VStack(spacing: 22) {
                    Capsule().fill(.white.opacity(0.3)).frame(width: 40, height: 5).padding(.top, 10)
                    Spacer(minLength: 0)
                    ArtView(item: item, size: 300).shadow(color: Theme.violet.opacity(0.5), radius: 30)
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title ?? "—").font(.title2.bold()).lineLimit(2)
                            Text(item.artist ?? "").foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        }
                        Spacer()
                        Button { favs.toggle(item) } label: {
                            Text("💔")
                                .font(.title)
                                .saturation(favs.has(item) ? 1 : 0)
                                .opacity(favs.has(item) ? 1 : 0.35)
                        }
                    }
                    .padding(.horizontal, 28)
                    SeekBar(clock: player.clock, duration: item.playbackDuration) { player.seek($0) }
                        .padding(.horizontal, 28)
                    controls
                    speed
                    Button { showEQ = true } label: {
                        Label("Эквалайзер", systemImage: "slider.vertical.3")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .glass(16)
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            }
        }
        .sheet(isPresented: $showEQ) { EQView() }
    }

    private var controls: some View {
        HStack(spacing: 26) {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle").font(.title3).foregroundStyle(player.shuffle ? Theme.cyan : .white.opacity(0.5))
            }
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.title) }
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 30))
                    .frame(width: 76, height: 76)
                    .background(LinearGradient(colors: [Theme.cyan, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    .shadow(color: Theme.cyan.opacity(0.5), radius: 16)
            }
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.title) }
            Button { player.toggleRepeat() } label: {
                Image(systemName: "repeat").font(.title3).foregroundStyle(player.repeatAll ? Theme.cyan : .white.opacity(0.5))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private var speed: some View {
        HStack(spacing: 12) {
            Image(systemName: "speedometer").foregroundStyle(.white.opacity(0.6))
            Slider(value: Binding(get: { Double(player.rate) }, set: { player.setRate(Float($0)) }), in: 0.5...1.5, step: 0.01)
                .tint(Theme.pink)
            Text("×" + String(format: "%.2f", player.rate))
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundStyle(Theme.pink)
                .frame(width: 48)
                .onTapGesture(count: 2) { player.setRate(1.0) }
        }
        .padding(.horizontal, 28)
    }
}
