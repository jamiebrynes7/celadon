@testable import Game
import Testing

struct BalanceTests {
    private var balance: Balance
    init() {
        balance = Balance()
        balance.show(61, at: 0)
    }

    private func shown(_ balance: Balance, _ time: Double) -> String { balance.shown(at: time).map { "\($0.amount)" + ($0.gain.map { " +\($0)" } ?? "") } ?? "" }

    @Test mutating func afterAPackItsCoinsAreCountedIntoTheBalance() {
        balance.countNext()
        balance.show(82, at: 10)
        #expect(shown(balance, 10) == "61 +21")
        var frames = 0
        for i in 0 ..< 300 {
            let (amount, gain) = balance.shown(at: 10 + Double(i) / 60)!
            #expect(amount + (gain ?? 0) == 82)
            if gain != nil { frames += 1 }
        }
        #expect(frames > 60 && frames < 180)
        #expect(balance.isCounting)
        balance.settle(at: 15)
        #expect(!balance.isCounting && balance.pops == 1)
        #expect(shown(balance, 15) == "82")
    }

    @Test mutating func otherCoinsAndThoseAfterAPackWithoutDuplicatesAreThereAtOnce() {
        balance.show(73, at: 1)
        #expect(shown(balance, 1) == "73")
        balance.countNext()
        balance.show(73, at: 2)
        balance.show(85, at: 3)
        #expect(shown(balance, 3) == "85")
    }

    @Test mutating func coinsThatComeInDuringTheCountAreAddedAtItsEnd() {
        balance.countNext()
        balance.show(82, at: 0)
        balance.show(94, at: 1)
        #expect(shown(balance, 1).contains("+"))
        #expect(shown(balance, 4) == "94")
    }

    @Test(arguments: [61, 22]) mutating func aBalanceThatTurnsOutLowerEndsTheCount(lower: Int) {
        balance.countNext()
        balance.show(82, at: 0)
        balance.show(lower, at: 1)
        #expect(shown(balance, 1) == "\(lower)")
        #expect(shown(balance, 4) == "\(lower)")
    }

    @Test mutating func withLessMotionNothingIsCounted() {
        balance.countNext()
        balance.show(82, at: 0, isCalm: true)
        #expect(shown(balance, 0) == "82")
    }

    @Test func coinsMoveOneByOneAfterAPauseAndAllArriveWithinThreeSeconds() {
        for coins in [1, 5, 28, 300] {
            #expect(Balance.moved(after: 0, of: coins) == 0)
            #expect(Balance.moved(after: 0.7, of: coins) == 0)
            #expect(Balance.moved(after: 3, of: coins) == coins)
            var before = 0
            for i in 0 ..< 188 {
                let moved = Balance.moved(after: Double(i) * 0.016, of: coins)
                #expect(moved >= before && moved <= coins)
                if coins < 30 { #expect(moved - before <= 1) }
                before = moved
            }
        }
    }
}

struct VisitsTests {
    private static let ahead = 3600.0

    /// A server whose clock is an hour ahead, and which grants a ticket after every day of so many seconds, or a bit later.
    private struct Clock {
        var day: Double, lateBy = 0.0, isDown = false
        var visits = Visits(), now = 0.0, asked = 0, shown = 0

        mutating func ask() {
            asked += 1
            visits.asked(at: now)
            if isDown { return visits.failed(at: now) }
            shown += 1
            let next = ((max(0, now - lateBy) / day).rounded(.down) + 1) * day
            visits.answered(.init(now: Int((now + ahead) * 1000), nextTicketAt: Int((next + ahead) * 1000), store: .init(nextPurchase: 1, coinPrice: 60, lanes: [])), at: now)
        }

        mutating func pass(_ seconds: Int) {
            for _ in 0 ..< seconds {
                now += 1
                if visits.isDue(at: now) { ask() }
            }
        }

        init(day: Double) {
            self.day = day
            ask()
        }
    }

    @Test func itAsksOnceWhenTheNextTicketComesByTheServersClock() {
        var clock = Clock(day: 50)
        #expect(clock.visits.countdown(at: 0) == "Next ticket in 50 s")
        clock.pass(49)
        #expect(clock.asked == 1)
        #expect(clock.visits.countdown(at: clock.now) == "Next ticket in 1 s")
        clock.pass(3)
        #expect(clock.asked == 2)
        #expect(clock.visits.countdown(at: clock.now) == "Next ticket in 48 s")
    }

    @Test func aFailureIsTriedAgainSoonAndTheCountdownStaysAtItsEnd() {
        var clock = Clock(day: 60)
        clock.isDown = true
        clock.pass(70)
        #expect((2 ... 4).contains(clock.asked))
        #expect(clock.visits.countdown(at: clock.now) == "The next ticket is on its way")
        clock.isDown = false
        clock.pass(6)
        #expect(clock.shown == 2)
    }

    @Test func aLateTicketIsAskedForUntilItIsThere() {
        var clock = Clock(day: 60)
        clock.lateBy = 12
        clock.pass(68)
        #expect((2 ... 3).contains(clock.asked))
        #expect(clock.visits.countdown(at: clock.now) == "The next ticket is on its way")
        clock.pass(10)
        #expect(clock.asked <= 5)
        #expect(clock.visits.countdown(at: clock.now) != "The next ticket is on its way")
    }

    @Test func anOpenTabAsksForNewsEveryMinute() {
        var clock = Clock(day: 3600)
        clock.pass(59)
        #expect(clock.asked == 1)
        clock.pass(122)
        #expect(clock.asked == 4)
    }

    @Test func theCountdownGetsFinerTowardsTheEnd() {
        func at(_ h: Double, _ m: Double, _ s: Double = 0) -> String { Visits.countdown((h * 60 + m) * 60 + s) }
        #expect(at(24, 0) == "Next ticket in 24 h")
        #expect(at(7, 12, 59) == "Next ticket in 7 h 12 min")
        #expect(at(7, 0, 59) == "Next ticket in 7 h")
        #expect(at(0, 59, 59) == "Next ticket in 59 min")
        #expect(at(0, 1) == "Next ticket in 1 min")
        #expect(at(0, 0, 59) == "Next ticket in 59 s")
        #expect(Visits.countdown(0.001) == "Next ticket in 1 s")
        #expect(Visits.countdown(0) == "The next ticket is on its way")
        #expect(Visits.countdown(-5) == "The next ticket is on its way")
    }
}
