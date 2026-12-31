import Drawing
import Foundation

/// A number of coins or tickets, as it shows (web/src/home/balance.ts). Times are in seconds, by any clock.
public struct Balance: Equatable, Sendable {
    /// How long both numbers stand still first, how long each coin takes, and the least and most for all of them.
    private static let hold = 0.75, coin = 0.055, shortest = 0.35, longest = 1.6

    /// How many of the coins have moved to the balance after this many seconds.
    static func moved(after seconds: Double, of coins: Int) -> Int {
        let takes = min(longest, max(shortest, Double(coins) * coin))
        return Int((Double(coins) * min(1, max(0, (seconds - hold) / takes))).rounded(.down))
    }

    private var balance: Int?, countsNext = false
    /// Coins that are being added one by one, on top of from.
    private var tally: Tally?
    private struct Tally: Equatable { var from: Int, coins: Int, since: Double }
    /// Goes up each time the number changes at once, or a count ends, for the screen to let it pop.
    public private(set) var pops = 0

    public init() {}

    /// If the next balance is higher, the difference is added one by one, for all to see.
    public mutating func countNext() { countsNext = true }

    public mutating func show(_ balance: Int, at time: Double, isCalm: Bool = false) {
        settle(at: time)
        let before = self.balance, counts = countsNext
        self.balance = balance
        countsNext = false
        guard let before, before != balance else { return }
        if counts, balance > before, !isCalm { return tally = Tally(from: before, coins: balance - before, since: time) }
        // Coins that come in during a tally are added at its end. Spent ones can't wait.
        if let tally, balance > tally.from + tally.coins { return }
        tally = nil
        pops += 1
    }

    /// Ends a count that is over by now.
    public mutating func settle(at time: Double) {
        guard let tally, Balance.moved(after: time - tally.since, of: tally.coins) == tally.coins else { return }
        self.tally = nil
        pops += 1
    }

    public var isCounting: Bool { tally != nil }

    /// The number, and what is still on its way to it. There is none before the server's first answer.
    public func shown(at time: Double) -> (amount: Int, gain: Int?)? {
        guard let balance else { return nil }
        guard let tally else { return (balance, nil) }
        let moved = Balance.moved(after: time - tally.since, of: tally.coins)
        return moved == tally.coins ? (balance, nil) : (tally.from + moved, tally.coins - moved)
    }
}
