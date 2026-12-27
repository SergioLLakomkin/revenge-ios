import SwiftUI

@main
struct RevengeApp: App {
    @StateObject private var library = Library()
    @StateObject private var favs = Favs()
    @StateObject private var player = PlayerModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(favs)
                .environmentObject(player)
                .preferredColorScheme(.dark)
        }
    }
}
