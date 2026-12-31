import Game
import SwiftUI

/// The words and buttons around the opening of a pack.
struct OpeningView: View {
    let packs: PacksModel, page: Page
    @AccessibilityFocusState private var focus: Page.Button.Target?

    var body: some View {
        ZStack {
            ZStack {
                values
                UnseenButtons(buttons: page.buttons, focus: $focus, press: packs.press)
            }
            .ignoresSafeArea()
            words.allowsHitTesting(false)
            buttons
        }
        .onChange(of: page.mark) { if let mark = page.mark { AccessibilityNotification.Announcement("\(page.title), \(mark.words)").post() } }
    }

    private var words: some View {
        VStack(spacing: 2) {
            Text(page.title).font(.gill(25, .bold)).accessibilityAddTraits(.isHeader)
            Group {
                switch page.mark {
                case .new: Text("New").foregroundStyle(.gold)
                case let .coins(coins): Gain(coins: coins, size: 18)
                case nil: EmptyView()
                }
            }
            .font(.gill(17, .semibold))
            Spacer()
            // Gill Sans would pull a T over the space before it.
            Text(page.hint.replacing(". ", with: ". \u{200A}")).font(.gill(17)).foregroundStyle(.white.opacity(0.75))
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.ink)
        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
        .padding(.horizontal, 16)
        .padding(.top, 62)
        .padding(.bottom, 84)
    }

    private var buttons: some View {
        VStack {
            HStack {
                if page.canLeave { Button("Packs", action: packs.close).buttonStyle(.glass) }
                Spacer()
                if let earned = page.earned { Gain(coins: earned, size: 24).font(.gill(18, .bold)).foregroundStyle(.ink) }
            }
            .frame(height: 48)
            Spacer()
            if page.canSkip { Button("Skip to all cards") { packs.skip() }.buttonStyle(.glass) }
            if page.isDone { Button(action: packs.close) { Text("Done").frame(minWidth: 72) }.buttonStyle(.glassProminent).tint(packs.tint.map { Color(hex: $0) }) }
        }
        .font(.gill(18, .semibold))
        .foregroundStyle(.ink)
        .controlSize(.large)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// What each duplicate gave. The buttons over the cards say it too.
    private var values: some View {
        ForEach(page.values) { value in
            Gain(coins: value.coins, size: CGFloat(value.size) * 1.25)
                .font(.gill(CGFloat(value.size), .bold))
                .foregroundStyle(.ink)
                .shadow(color: .black.opacity(0.8), radius: 3, y: 1)
                .position(value.place.point)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A coin with an amount that was earned.
private struct Gain: View {
    let coins: Int, size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.2) {
            Image(.coin).resizable().frame(width: size, height: size)
            Text("+\(coins)").monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Page.Mark.coins(coins).words)
    }
}
