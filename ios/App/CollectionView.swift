import Drawing
import Game
import Rendering
import SwiftUI

/// The Collection tab: what is drawn, and the words and buttons around it.
struct CollectionView: View {
    let app: AppModel, stage: Stage, isShown: Bool
    private var game: GameModel { stage.game }

    var body: some View {
        ZStack {
            GameView(stage: stage, isHidden: !isShown)
            if case let .collection(page) = game.screen { ShelfView(app: app, game: game, page: page) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// The words and buttons around the shelf, the open binder and a card that is held up.
private struct ShelfView: View {
    let app: AppModel, game: GameModel, page: CollectionPage
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @AccessibilityFocusState private var focus: Page.Button.Target?
    /// What VoiceOver pressed last on the shelf and in the binder, to come back to once the binder or the card is put back.
    @State private var binder: Page.Button.Target?
    @State private var pocket: Page.Button.Target?

    var body: some View {
        ZStack {
            ZStack {
                ForEach(page.counts) { CountView(count: $0) }
                UnseenButtons(buttons: page.buttons, focus: $focus, press: press)
            }
            .ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    if page.canClose { BinderHeader(total: page.held == nil ? page.total : nil) { game.press(.shelf) } } else { Header(app: app, game: game) }
                }
                if let held = page.held { Text(held.name).font(.gill(25, .bold)).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 4).transition(words) }
                Spacer()
                if let held = page.held { HeldView(held: held).padding(.bottom, 19).transition(words) }
                if !page.isThere { Missing(app: app, game: game, what: "collection") }
            }
            .foregroundStyle(.ink)
            .drawnShadow()
            .padding(.horizontal, 16)
            .animation(isCalm ? nil : .easeOut(duration: 0.4), value: page.canClose)
            .animation(isCalm ? nil : .easeOut(duration: 0.4), value: page.total == nil)
            .animation(isCalm ? nil : .easeOut(duration: 0.35), value: page.held)
        }
        .accessibilityAction(.escape) { if page.held != nil { game.press(.held) } else if page.canClose { game.press(.shelf) } }
        .onChange(of: page.held == nil) { focus = page.held == nil ? pocket : .held }
        // The cards come once the binder lies open, and the binders once it is on its way back.
        .onChange(of: page.buttons.first?.id) { before, now in
            switch (before, now) {
            case (_, .pocket) where before != .held && !isPocket(before): focus = now
            case (_, .spine) where !isSpine(before): focus = binder
            default: break
            }
        }
    }

    /// The words of a card come once it's out of its pocket, and go at once.
    private var words: AnyTransition { .asymmetric(insertion: .opacity.animation(isCalm ? nil : .easeOut(duration: 0.35).delay(0.25)), removal: .opacity) }

    private func isPocket(_ target: Page.Button.Target?) -> Bool { if case .pocket = target { true } else { false } }
    private func isSpine(_ target: Page.Button.Target?) -> Bool { if case .spine = target { true } else { false } }

    private func press(_ target: Page.Button.Target) {
        if isSpine(target) { binder = target }
        if isPocket(target) { pocket = target }
        game.press(target)
    }
}

/// How many cards of a set there are, over its binder. The binder's button says so too. The app's own: the
/// web game shows it only under the mouse or the keyboard.
private struct CountView: View {
    let count: CollectionPage.Count

    var body: some View {
        let width = CGFloat(count.width) - 8
        VStack(spacing: 3) {
            Text("\(count.tally.owned) of \(count.tally.cards)").font(.gill(15, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Bar(part: count.tally.part, height: 3)
        }
        .foregroundStyle(.ink)
        .drawnShadow()
        .frame(width: width, height: 30, alignment: .bottom)
        .position(x: count.place.point.x, y: count.place.point.y - 15)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What is above an open binder, in place of the header: nothing can be bought here, so it says how full the binder is instead.
/// The maintainer chose this over the web game's header.
private struct BinderHeader: View {
    let total: Tally?, close: () -> Void

    var body: some View {
        HStack {
            Button("Shelf", systemImage: "chevron.left", action: close)
                .font(.gill(18, .semibold))
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityLabel("Back to the shelf")
            Spacer()
            if let total { TotalView(total: total).transition(.opacity) }
        }
        .frame(height: 62)
    }
}

private struct TotalView: View {
    let total: Tally

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                if total.isComplete {
                    Path(.tick).stroke(Color(hex: "#45e08a"), style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .frame(width: 24, height: 24).scaleEffect(21 / 24).frame(width: 21, height: 18)
                }
                Text("\(total.owned) of \(total.cards)").font(.gill(17))
            }
            Bar(part: total.part, height: 3).frame(width: 130)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(total.owned) of \(total.cards) cards")
    }
}

private struct Bar: View {
    let part: Double, height: CGFloat

    var body: some View {
        GeometryReader { Capsule().fill(.gold).frame(width: $0.size.width * part) }
            .frame(height: height)
            .background(.white.opacity(0.2), in: .capsule)
    }
}

/// What goes with the card that is held up. Its button says all of it.
private struct HeldView: View {
    let held: CollectionPage.Held

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                if let mark = held.mark {
                    Path(mark.path).fill().scaleEffect(17 / 24, anchor: .topLeading).frame(width: 17, height: 17, alignment: .topLeading)
                }
                Text("\(held.rarity) · \(held.number)")
            }
            Text(held.pulls).foregroundStyle(Color(hex: "#b9c8c6"))
        }
        .font(.gill(17))
        .accessibilityHidden(true)
    }
}
