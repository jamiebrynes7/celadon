import Game
import SwiftUI

/// The Store tab: what is drawn, and the words and buttons around it.
struct StoreView: View {
    let app: AppModel, stage: Stage, isShown: Bool
    private var game: GameModel { stage.game }

    var body: some View {
        ZStack {
            GameView(stage: stage, isHidden: !isShown)
            if case let .store(page) = game.screen { WallView(app: app, game: game, page: page) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// The words and buttons around the wall.
private struct WallView: View {
    let app: AppModel, game: GameModel, page: StorePage
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @AccessibilityFocusState private var focus: Page.Button.Target?
    @AccessibilityFocusState private var isOnOffer: Bool
    /// The peg that was pressed last, for VoiceOver to come back to. After a purchase it is bare for a moment, without a button.
    @State private var pressed: Page.Button.Target?
    /// When its pack left it or came back. A few seconds later the player is somewhere else. Where VoiceOver is by then doesn't
    /// tell, because iOS moves it to another peg by itself when the offer goes away.
    @State private var left = Date.distantPast
    private static let patience: TimeInterval = 3

    var body: some View {
        ZStack {
            UnseenButtons(buttons: page.buttons, focus: $focus, press: press).ignoresSafeArea()
            VStack(spacing: 0) {
                Header(app: app, game: game)
                Spacer()
                if game.home == nil { MissingHome(app: app, game: game) }
            }
            .padding(.horizontal, 16)
            VStack(spacing: 0) {
                Spacer()
                // Only these move in and out. Two lines of words would lie over each other meanwhile.
                ZStack { if let offer = page.offer { OfferView(offer: offer, isOnOffer: $isOnOffer, pay: pay).transition(.offset(y: 24).combined(with: .opacity)) } }
                    .animation(.spring(duration: 0.35, bounce: 0.25), value: page.offer == nil)
                ZStack(alignment: .bottom) { words }
                    .frame(height: 47, alignment: .bottom)
                    .animation(isCalm ? nil : .spring(duration: 0.5, bounce: 0.4), value: page.banner)
            }
            .padding(.horizontal, 12)
        }
        .accessibilityAction(.escape) { if page.offer != nil { game.press(.near) } }
        .onChange(of: focus) {
            if let focus { game.reveal(focus) }
        }
        .onChange(of: page.offer == nil) { left = .now }
        .onChange(of: isPressedThere) { if isPressedThere, left.timeIntervalSinceNow > -WallView.patience { focus = pressed } }
    }

    private var isPressedThere: Bool { page.buttons.contains { $0.id == pressed } }

    private func press(_ target: Page.Button.Target) {
        if target != .near {
            pressed = target
            left = .now
        }
        game.press(target)
    }

    private func pay(_ payment: Payment) { Task { await game.pay(with: payment) } }

    /// What to do or what went wrong, or that a set was unlocked, or else when the next ticket comes.
    @ViewBuilder private var words: some View {
        if let banner = page.banner { BannerView(banner: banner).padding(.bottom, 6) } else if !page.hint.isEmpty { line(page.hint) } else if game.home != nil {
            TimelineView(.periodic(from: .now, by: 1)) { _ in line(game.countdown ?? "").monospacedDigit() }
        }
    }

    private func line(_ text: String) -> some View {
        // Gill Sans would pull a T over the space before it.
        Text(text.replacing(". ", with: ". \u{200A}")).font(.gill(17)).foregroundStyle(.ink).multilineTextAlignment(.center).drawnShadow().padding(.bottom, 11)
    }
}

/// The two ways to pay for the pack that is near.
private struct OfferView: View {
    let offer: StorePage.Offer, isOnOffer: AccessibilityFocusState<Bool>.Binding, pay: (Payment) -> Void

    var body: some View {
        HStack(spacing: 14) {
            button("Use a ticket", .ticket, isOn: offer.takesTicket).accessibilityFocused(isOnOffer)
            button("Buy for \(offer.price)", .coins, isOn: offer.takesCoins).accessibilityLabel("Buy for \(offer.price) coins")
        }
        .font(.gill(18, .semibold))
        .foregroundStyle(.ink)
        .controlSize(.large)
        .onAppear { isOnOffer.wrappedValue = true }
    }

    private func button(_ words: String, _ payment: Payment, isOn: Bool) -> some View {
        Button { pay(payment) } label: { Text(words).fixedSize().opacity(isOn ? 1 : 0.45) }
        .buttonStyle(.glassProminent)
        .tint(.celadon)
        .disabled(!isOn)
    }
}

/// A paper sign that tells of a new set.
private struct BannerView: View {
    let banner: StorePage.Banner

    var body: some View {
        VStack(spacing: 0) {
            Text(banner.title).font(.gill(19, .bold)).foregroundStyle(Color(hex: "#bf3a30"))
            Text(banner.words).font(.gill(17)).foregroundStyle(Color(hex: "#17332c"))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .background { RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#fbf8ee")).stroke(.white, lineWidth: 2).shadow(color: .black.opacity(0.65), radius: 7, y: 4) }
        .rotationEffect(.degrees(-1))
        .transition(.scale(scale: 0.8).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}
