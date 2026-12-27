import SwiftUI
import MediaPlayer

enum LibTab { case all, favs }

enum SortMode: String, CaseIterable {
    case artist = "Исполнитель А → Я"
    case title = "Название А → Я"
    case recent = "Недавно добавленные"
}

struct RootView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var favs: Favs
    @EnvironmentObject var player: PlayerModel
    @State private var tab: LibTab = .all
    @State private var query = ""
    @State private var sort: SortMode = .artist
    @State private var visible: [MPMediaItem] = []
    @State private var showPlayer = false
    @State private var showEQ = false

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 12) {
                header
                tabs
                searchRow
                listCard
            }
            .padding(.horizontal, 14)
        }
        .safeAreaInset(edge: .bottom) {
            if player.current != nil {
                MiniPlayer(showPlayer: $showPlayer)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 4)
            }
        }
        .sheet(isPresented: $showPlayer) {
            NowPlayingView()
                .presentationDragIndicator(.hidden)
        }
        .sheet(isPresented: $showEQ) { EQView() }
        .task { lib.start() }
        .onChange(of: lib.tracks) { rebuild() }
        .onChange(of: tab) { rebuild() }
        .onChange(of: query) { rebuild() }
        .onChange(of: sort) { rebuild() }
        .onChange(of: favs.ids) { rebuild() }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                Text("By Walkman")
                    .font(.custom("Italiana-Regular", size: 14))
                    .tracking(3)
                    .foregroundStyle(.white.opacity(0.7))
                DripLogo()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Button { showEQ = true } label: {
                    Image(systemName: "slider.vertical.3")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .glass(14)
                }
                .buttonStyle(.plain)
                Text("\(lib.tracks.count) треков")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.bottom, 10)
        }
        .padding(.top, 4)
    }

    private var tabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                pill("Вся музыка", icon: nil, active: tab == .all) { tab = .all }
                pill("💔 Избранное", icon: nil, active: tab == .favs) { tab = .favs }
                Button {
                    player.play(lib.tracks, shuffled: true)
                } label: {
                    Label("Случайный микс", systemImage: "shuffle")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(LinearGradient(colors: [Theme.violet.opacity(0.55), Theme.pink.opacity(0.35)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pill(_ title: String, icon: String?, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).foregroundStyle(Theme.pink) }
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(active ? AnyShapeStyle(Theme.cyan.opacity(0.22)) : AnyShapeStyle(.white.opacity(0.07)), in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Theme.cyan : .white.opacity(0.15), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
                TextField("Исполнитель или название", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.5)) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .glass(16)
            Menu {
                Picker("Сортировка", selection: $sort) {
                    ForEach(SortMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .frame(width: 44, height: 44)
                    .glass(16)
            }
        }
    }

    private var listCard: some View {
        Group {
            if lib.denied {
                message("Нет доступа к медиатеке", "Разрешите доступ в Настройки → Revenge → Медиа и Apple Music.", action: true)
            } else if !lib.loaded {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                message(tab == .favs ? "Пока пусто" : "Ничего не найдено",
                        tab == .favs ? "Нажмите на 💔 у трека." : "Попробуйте другой запрос.", action: false)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible, id: \.persistentID) { item in
                            TrackRow(item: item, playing: player.current?.persistentID == item.persistentID)
                                .contentShape(Rectangle())
                                .onTapGesture { player.play(visible, start: item) }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glass(26)
    }

    private func message(_ title: String, _ text: String, action: Bool) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if action {
                Button("Открыть настройки") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent).tint(Theme.violet)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rebuild() {
        var list = tab == .favs ? lib.tracks.filter { favs.has($0) } : lib.tracks
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter { ($0.title ?? "").lowercased().contains(q) || ($0.artist ?? "").lowercased().contains(q) }
        }
        switch sort {
        case .artist:
            list.sort { a, b in
                let c = (a.artist ?? "").localizedCaseInsensitiveCompare(b.artist ?? "")
                if c == .orderedSame { return (a.title ?? "").localizedCaseInsensitiveCompare(b.title ?? "") == .orderedAscending }
                return c == .orderedAscending
            }
        case .title:
            list.sort { ($0.title ?? "").localizedCaseInsensitiveCompare($1.title ?? "") == .orderedAscending }
        case .recent:
            list.sort { $0.dateAdded > $1.dateAdded }
        }
        visible = list
    }
}

struct TrackRow: View {
    let item: MPMediaItem
    let playing: Bool
    @EnvironmentObject var favs: Favs

    var body: some View {
        HStack(spacing: 12) {
            ArtView(item: item, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title ?? "Без названия")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(playing ? Theme.cyan : .white)
                    .lineLimit(1)
                Text(item.artist ?? "Неизвестный исполнитель")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { favs.toggle(item) } label: {
                Text("💔")
                    .font(.title3)
                    .saturation(favs.has(item) ? 1 : 0)
                    .opacity(favs.has(item) ? 1 : 0.3)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
    }
}

struct ArtView: View {
    let item: MPMediaItem
    let size: CGFloat
    @State private var img: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(.white.opacity(0.08))
            if let img {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").foregroundStyle(.white.opacity(0.4))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .task(id: item.persistentID) { img = await ArtCache.shared.image(for: item, size: size) }
    }
}
