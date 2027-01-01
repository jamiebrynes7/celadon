import Game
import SwiftUI

/// The three tabs, with their bar at the bottom.
struct TabsView: View {
    let app: AppModel, stage: Stage
    private var game: GameModel { stage.game }
    @Environment(\.scenePhase) private var phase

    init(app: AppModel, stage: Stage) {
        self.app = app
        self.stage = stage
        // SwiftUI has no way to colour it.
        let look = UITabBarAppearance()
        look.configureWithDefaultBackground()
        for item in [look.stackedLayoutAppearance, look.inlineLayoutAppearance, look.compactInlineLayoutAppearance] {
            for state in [item.normal, item.selected] {
                state.badgeBackgroundColor = UIColor(.gold)
                state.badgeTextAttributes = [.foregroundColor: UIColor(.night)]
            }
        }
        UITabBar.appearance().standardAppearance = look
        UITabBar.appearance().scrollEdgeAppearance = look
    }

    var body: some View {
        // Reading it here lets the bar show the tab again that couldn't be left.
        let _ = game.refusals
        TabView(selection: Binding { game.tab } set: { game.turn(to: $0) }) {
            Tab("Collection", systemImage: "books.vertical", value: Tabs.Kind.collection) {
                LaterView(name: "Collection", icon: "books.vertical", words: "Only in the web game for now")
            }
            Tab("Packs", systemImage: "rectangle.portrait.on.rectangle.portrait", value: Tabs.Kind.packs) {
                PacksView(app: app, stage: stage, isShown: game.tab == .packs && phase == .active)
            }
            .badge(game.home?.waiting.count ?? 0)
            Tab("Store", systemImage: "storefront", value: Tabs.Kind.store) {
                StoreView(app: app, stage: stage, isShown: game.tab == .store && phase == .active)
            }
        }
        .task(id: phase) { if phase == .active { await game.live() } }
        .task(id: isPlaying) { if isPlaying { await stage.followHand() } }
    }

    /// The player sees the game itself.
    private var isPlaying: Bool { phase == .active && game.tab != .collection }
}

/// A tab that the app doesn't have yet.
private struct LaterView: View {
    let name: String, icon: String, words: String

    var body: some View {
        ContentUnavailableView(name, systemImage: icon, description: Text(words))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.night)
    }
}
