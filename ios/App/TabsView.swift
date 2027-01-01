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
                CollectionView(app: app, stage: stage, isShown: isShown(.collection))
            }
            Tab("Packs", systemImage: "rectangle.portrait.on.rectangle.portrait", value: Tabs.Kind.packs) {
                PacksView(app: app, stage: stage, isShown: isShown(.packs))
            }
            .badge(game.home?.waiting.count ?? 0)
            Tab("Store", systemImage: "storefront", value: Tabs.Kind.store) {
                StoreView(app: app, stage: stage, isShown: isShown(.store))
            }
        }
        .task(id: phase) { if phase == .active { await game.live() } }
        .onChange(of: phase, initial: true) { if phase == .active { stage.prepare() } }
        .task(id: isFollowing) { if isFollowing { await stage.followHand() } }
    }

    /// Behind another screen, the last frame stays.
    private func isShown(_ tab: Tabs.Kind) -> Bool { game.tab == tab && phase == .active && !game.isCovered }
    private var isFollowing: Bool { phase == .active && game.isFollowing }
}
