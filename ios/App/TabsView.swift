import Game
import SwiftUI

/// The three tabs, with their bar at the bottom.
struct TabsView: View {
    let app: AppModel, packs: PacksModel
    @Environment(\.scenePhase) private var phase

    init(app: AppModel, packs: PacksModel) {
        self.app = app
        self.packs = packs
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
        let _ = app.refusals
        TabView(selection: Binding { app.tab } set: { app.turn(to: $0) }) {
            Tab("Collection", systemImage: "books.vertical", value: .collection) {
                LaterView(name: "Collection", icon: "books.vertical", words: "Only in the web game for now")
            }
            Tab("Packs", systemImage: "rectangle.portrait.on.rectangle.portrait", value: .packs) {
                PacksView(app: app, packs: packs, isShown: app.tab == .packs && phase == .active)
            }
            .badge(packs.session.home?.waiting.count ?? 0)
            Tab("Store", systemImage: "storefront", value: .store) {
                LaterView(name: "Store", icon: "storefront", words: "Only in the web game for now")
            }
        }
    }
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
