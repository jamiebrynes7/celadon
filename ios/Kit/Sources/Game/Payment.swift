/// The two ways to pay for a pack (web/src/store/payment.ts).
public enum Payment: String, Codable, Sendable { case ticket, coins }

/// A pack in front in the store, as the player sees it. The purchase is the number that came with it.
public struct FrontPack: Equatable, Sendable {
    public var set: SetInfo, wrapper: WrapperInfo, purchase: Int

    public init(set: SetInfo, wrapper: WrapperInfo, purchase: Int) {
        self.set = set
        self.wrapper = wrapper
        self.purchase = purchase
    }
}

/// The purchase's number was used for a pack of another set, so the store isn't as the player saw it.
public struct TakenError: Error {
    public init() {}
}

extension HomeInfo {
    func canAfford(_ payment: Payment) -> Bool {
        switch payment {
        case .ticket: tickets >= 1
        case .coins: coins >= store.coinPrice
        }
    }
}
