import Game
import SwiftUI

/// What the player has, above every tab.
struct Header: View {
    let app: AppModel, game: GameModel

    var body: some View {
        HStack(spacing: 14) {
            Button("Use another address", systemImage: "network", action: app.askForAddress)
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
            Spacer(minLength: 0)
            if let home = game.home {
                HStack(spacing: 14) {
                    Amount(icon: .ticket, count: home.tickets, unit: home.tickets == 1 ? "ticket" : "tickets", pops: home.tickets)
                    if let coins = game.coins {
                        Amount(icon: .coin, count: coins.amount, gain: coins.gain, unit: coins.amount == 1 ? "coin" : "coins", pops: game.pops)
                    }
                }
                .drawnShadow()
            }
        }
        .frame(height: 62)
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

/// There was no answer yet, so there is nothing to show on the tab.
struct Missing: View {
    let app: AppModel, game: GameModel
    /// What the player waits for.
    var what = "packs"

    var body: some View {
        if let problem = game.problem {
            VStack(spacing: 14) {
                Text(problem).font(.callout).multilineTextAlignment(.center)
                Button("Use another address", action: app.askForAddress).buttonStyle(.glass)
            }
            .foregroundStyle(.ink)
            .padding(20)
            .frame(maxWidth: 340)
            .background(.night.opacity(0.85), in: .rect(cornerRadius: 24))
            .padding(.bottom, 24)
        } else { ProgressView("Fetching your \(what)").foregroundStyle(.ink).tint(.ink).drawnShadow().padding(.bottom, 80) }
    }
}
