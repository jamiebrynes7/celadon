import Game
import SwiftUI

/// The Packs tab: what is drawn, and the words and buttons around it, of the table or of an opening.
struct PacksView: View {
    let app: AppModel, packs: PacksModel, isShown: Bool

    var body: some View {
        ZStack {
            ZStack {
                Color.night
                GameView(packs: packs, isHidden: !isShown).accessibilityHidden(true)
            }
            .ignoresSafeArea()
            switch packs.screen {
            case let .table(page): TableView(app: app, packs: packs, page: page)
            case let .opening(page): OpeningView(packs: packs, page: page)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .toolbarVisibility(packs.isOpening ? .hidden : .visible, for: .tabBar)
        .persistentSystemOverlays(packs.isOpening ? .hidden : .automatic)
        .task(id: isShown) { if isShown { await packs.live() } }
        .task(id: isShown) { if isShown { await packs.followTilt() } }
    }
}

/// The words and buttons around the table.
private struct TableView: View {
    let app: AppModel, packs: PacksModel, page: TablePage
    @AccessibilityFocusState private var focus: Page.Button.Target?
    private var home: HomeInfo? { packs.session.home }

    var body: some View {
        ZStack {
            ZStack {
                labels
                UnseenButtons(buttons: page.buttons, focus: $focus, press: packs.press)
                if let empty = page.empty { gap(empty) }
            }
            .opacity(Double(1 - page.gloom))
            .ignoresSafeArea()
            VStack(spacing: 0) {
                header.frame(height: 62)
                // Gill Sans would pull a T over the space before it.
                Text(hint.replacing(". ", with: ". \u{200A}")).font(.gill(17)).foregroundStyle(.ink).multilineTextAlignment(.center).tableShadow().padding(.top, 6)
                Spacer()
                if home == nil { problem }
            }
            .padding(.horizontal, 16)
        }
        .onChange(of: focus) { if let focus { packs.reveal(focus) } }
        .onChange(of: packs.session.trouble) { if let trouble = packs.session.trouble { AccessibilityNotification.Announcement(trouble).post() } }
    }

    private var hint: String {
        if home == nil { return packs.problem == nil ? "" : "Can’t reach your packs. Trying again" }
        return page.hint
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button("Use another address", systemImage: "network", action: app.askForAddress)
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
            Spacer(minLength: 0)
            if let home {
                TimelineView(.periodic(from: .now, by: 1)) { time in
                    Text(packs.visits.countdown(at: time.date.timeIntervalSinceReferenceDate) ?? "").font(.gill(14)).foregroundStyle(.ink).tableShadow()
                }
                HStack(spacing: 14) {
                    Amount(icon: .ticket, count: home.tickets, unit: home.tickets == 1 ? "ticket" : "tickets", pops: home.tickets)
                    if let coins = packs.coins {
                        Amount(icon: .coin, count: coins.amount, gain: coins.gain, unit: coins.amount == 1 ? "coin" : "coins", pops: packs.pops)
                    }
                }
                .tableShadow()
            }
        }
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
        .tableShadow()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the packs would be.
    private func gap(_ gap: TablePage.Gap) -> some View {
        Button { app.turn(to: .store) } label: {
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

    /// There was no answer yet, so nothing can lie on the table.
    @ViewBuilder private var problem: some View {
        if let problem = packs.problem {
            VStack(spacing: 14) {
                Text(problem).font(.callout).multilineTextAlignment(.center)
                Button("Use another address", action: app.askForAddress).buttonStyle(.glass)
            }
            .foregroundStyle(.ink)
            .padding(20)
            .frame(maxWidth: 340)
            .background(.night.opacity(0.85), in: .rect(cornerRadius: 24))
            .padding(.bottom, 24)
        } else { ProgressView("Fetching your packs").foregroundStyle(.ink).tint(.ink).tableShadow().padding(.bottom, 80) }
    }
}

/// How many of something the player has, and what is still being added.
private struct Amount: View {
    let icon: ImageResource, count: Int, gain: Int?, unit: String, pops: Int
    @Environment(\.accessibilityReduceMotion) private var isCalm

    init(icon: ImageResource, count: Int, gain: Int? = nil, unit: String, pops: Int) {
        self.icon = icon
        self.count = count
        self.gain = gain
        self.unit = unit
        self.pops = pops
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(icon).resizable().frame(width: 23, height: 23)
            Text("\(count)")
                .keyframeAnimator(initialValue: 1.0, trigger: isCalm ? 0 : pops) { $0.scaleEffect($1) } keyframes: { _ in
                    CubicKeyframe(1.35, duration: 0.12)
                    SpringKeyframe(1, duration: 0.4)
                }
        }
        .fixedSize()
        .overlay(alignment: .topTrailing) {
            if let gain { Text("+\(gain)").foregroundStyle(.gold).fixedSize().offset(y: 26).transition(.offset(y: -14).combined(with: .opacity)) }
        }
        .animation(.easeOut(duration: 0.35), value: gain == nil)
        .font(.gill(18, .bold))
        .monospacedDigit()
        .foregroundStyle(.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count + (gain ?? 0)) \(unit)")
    }
}

/// For VoiceOver: what is drawn has no elements of its own.
struct UnseenButtons: View {
    let buttons: [Page.Button], focus: AccessibilityFocusState<Page.Button.Target?>.Binding, press: (Page.Button.Target) -> Void

    var body: some View {
        ForEach(buttons) { button in
            Color.clear
                .frame(width: button.size.cgSize.width, height: button.size.cgSize.height)
                .accessibilityElement()
                .accessibilityLabel(button.label)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { press(button.id) }
                .accessibilityFocused(focus, equals: button.id)
                .position(button.place.point)
        }
        .allowsHitTesting(false)
    }
}

private extension View {
    /// Keeps words readable on the wood.
    func tableShadow() -> some View { shadow(color: .black, radius: 1.5, y: 1).shadow(color: .black.opacity(0.75), radius: 5) }
}

extension SIMD2<Float> {
    var point: CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
    var cgSize: CGSize { CGSize(width: CGFloat(x), height: CGFloat(y)) }
}
