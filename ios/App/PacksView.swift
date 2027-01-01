import Game
import SwiftUI

/// The Packs tab: what is drawn, and the words and buttons around it, of the table or of an opening.
struct PacksView: View {
    let app: AppModel, stage: Stage, isShown: Bool
    private var game: GameModel { stage.game }

    var body: some View {
        ZStack {
            GameView(stage: stage, isHidden: !isShown)
            switch game.screen {
            case let .table(page): TableView(app: app, game: game, page: page)
            case let .opening(page): OpeningView(game: game, page: page)
            case .store, .collection: EmptyView()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .toolbarVisibility(game.isOpening ? .hidden : .visible, for: .tabBar)
        .persistentSystemOverlays(game.isOpening ? .hidden : .automatic)
    }
}

/// The words and buttons around the table.
private struct TableView: View {
    let app: AppModel, game: GameModel, page: TablePage
    @AccessibilityFocusState private var focus: Page.Button.Target?
    private var home: HomeInfo? { game.home }

    var body: some View {
        ZStack {
            ZStack {
                labels
                UnseenButtons(buttons: page.buttons, focus: $focus, press: game.press)
                if let empty = page.empty { gap(empty) }
            }
            .opacity(Double(1 - page.gloom))
            .ignoresSafeArea()
            VStack(spacing: 0) {
                Header(app: app, game: game)
                // Gill Sans would pull a T over the space before it.
                Text(hint.replacing(". ", with: ". \u{200A}")).font(.gill(17)).foregroundStyle(.ink).multilineTextAlignment(.center).drawnShadow().padding(.top, 6)
                Spacer()
                if home == nil { MissingHome(app: app, game: game) }
            }
            .padding(.horizontal, 16)
        }
        .onChange(of: focus) { if let focus { game.reveal(focus) } }
    }

    private var hint: String {
        if home == nil { return game.problem == nil ? "" : "Can’t reach your game. Trying again" }
        return page.hint
    }

    /// What goes with the packs: how many there are, of which set, and what is left of the half-open ones.
    private var labels: some View {
        ZStack {
            ForEach(page.piles) { pile in
                let place = pile.place.point, size = pile.size.cgSize
                Text("\(pile.count)")
                    .font(.gill(18, .bold))
                    .foregroundStyle(.night)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 30, minHeight: 25)
                    .background(.gold, in: .capsule)
                    .shadow(color: .black.opacity(0.6), radius: 3, y: 2)
                    .position(x: place.x + size.width / 2 - 5, y: place.y - size.height / 2 + 2.5)
                Text(pile.name)
                    .font(.gill(15, .semibold))
                    .multilineTextAlignment(.center)
                    .lineSpacing(-2)
                    .frame(width: max(size.width, 74), height: 40, alignment: .top)
                    .position(x: place.x, y: place.y + size.height * 0.54 + 6 + 20)
            }
            if let halfOpen = page.halfOpen { Text(halfOpen.words).font(.gill(16, .semibold)).fixedSize().position(halfOpen.place.point) }
        }
        .foregroundStyle(.ink)
        .drawnShadow()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the packs would be.
    private func gap(_ gap: TablePage.Gap) -> some View {
        Button { game.turn(to: .store) } label: {
            Text("Get a pack in the store")
                .font(.gill(16, .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.ink)
                .padding(10)
                .frame(width: gap.size.cgSize.width, height: gap.size.cgSize.height)
                .background(.black.opacity(0.33), in: .rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.45), style: .init(lineWidth: 1.5, dash: [5, 4])) }
        }
        .buttonStyle(.plain)
        .position(gap.place.point)
    }
}
