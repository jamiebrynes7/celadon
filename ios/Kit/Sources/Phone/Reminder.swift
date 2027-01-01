import Foundation
import Observation

/// What iOS does for the reminder.
@MainActor public protocol Notifier {
    /// Whether the player lets the app send notifications, or nil if they weren't asked yet.
    func isAllowed() async -> Bool?
    /// Has iOS ask the player.
    func ask() async -> Bool
    /// Has this come at that time, in place of any reminder before it.
    func plan(_ message: Reminder.Message, at date: Date) async throws
    /// Takes the reminder back, also if it has come.
    func cancel()
}

/// The reminder that the app stops opening: the player's switch, what iOS says about it, and the one that is planned.
@MainActor @Observable
public final class Reminder {
    public struct Message: Equatable, Sendable { public let title: String, body: String
        public init(title: String, body: String) { self.title = title; self.body = body }
    }

    /// What became of the player's wish.
    public enum State: Equatable, Sendable {
        case off
        /// The player doesn't let the app send notifications, which only iOS's own settings can change.
        case declined
        /// iOS didn't take it. The next start tries again, and so does the next return to the app.
        case failed
        case planned(Date)
        /// It came already, or there is no morning left for it.
        case over
    }
    public var state: State {
        guard case let .planned(date) = outcome, date <= now() else { return outcome }
        return .over
    }
    /// As of when it was planned, so the date may have passed.
    private var outcome = State.off

    /// How the switch stands: whether the player wants it, as far as they let it come.
    public var isOn: Bool {
        switch state {
        case .planned, .over, .failed: true
        case .off, .declined: false
        }
    }

    public let expiry: Expiry
    private let settings: PhoneSettings, notifier: any Notifier, now: () -> Date, calendar: () -> Calendar
    /// What was asked for last. Each waits for the one before, or a slow answer of iOS could undo a later turn of the switch.
    @ObservationIgnored private var last: Task<Void, Never>?

    public init(expiry: Expiry, settings: PhoneSettings, notifier: any Notifier, now: @escaping () -> Date = { .now }, calendar: @escaping () -> Calendar = { .current }) {
        self.expiry = expiry
        self.settings = settings
        self.notifier = notifier
        self.now = now
        self.calendar = calendar
    }

    /// Plans it for the app that runs. For every start, and for when the player comes back, as they may have been in iOS's settings.
    public func refresh() async {
        await inTurn { [self] in
            await plan(isAllowed: notifier.isAllowed())
        }
    }

    /// The player turns the switch. iOS asks them the first time.
    public func turn(_ isOn: Bool) async {
        await inTurn { [self] in
            var isAllowed = await notifier.isAllowed()
            if isOn, isAllowed == nil { isAllowed = await notifier.ask() }
            settings.wantsReminder = isOn && isAllowed == true
            await plan(isAllowed: isAllowed)
        }
    }

    private func inTurn(_ work: @escaping () async -> Void) async {
        let before = last, task = Task {
            await before?.value
            await work()
        }
        last = task
        await task.value
    }

    private func plan(isAllowed: Bool?) async {
        let isWanted = settings.wantsReminder && isAllowed == true
        guard case let .on(end) = expiry, let next = ReminderPlan.next(end: end, now: now(), isOn: isWanted, last: settings.plan, calendar: calendar()) else {
            takeBack()
            outcome = isAllowed == false ? .declined : isWanted ? .over : .off
            return
        }
        if next.date > now() {
            do { try await notifier.plan(message(end), at: next.date) } catch {
                // iOS still has the same one from before.
                if settings.plan == next { return outcome = .planned(next.date) }
                takeBack()
                return outcome = .failed
            }
        }
        settings.plan = next
        outcome = .planned(next.date)
    }
    private func takeBack() {
        notifier.cancel()
        settings.plan = nil
    }

    private func message(_ end: Date) -> Message {
        Message(title: "Celadon stops opening on \(day(end))", body: "Install it again before then. Your collection is safe on the server.")
    }

    // MARK: For the settings page

    /// When the app stops opening, in words, or nil if that isn't known or never happens.
    public var lastDay: String? { if case let .on(end) = expiry { day(end) } else { nil } }
    /// What the switch does, or what became of it.
    public var words: String {
        switch state {
        case .off: "A notification two weeks before"
        case .declined: "Your phone doesn’t let Celadon send notifications"
        case .failed: "Your phone didn’t take it. Celadon tries again when you next open it"
        case let .planned(date): "Comes on \(day(date))"
        case .over: "Nothing more to come for this build"
        }
    }
    /// It is time to install the app again.
    public var isNear: Bool {
        guard case let .on(end) = expiry, let usual = ReminderPlan.usual(before: end, calendar: calendar()) else { return false }
        return usual <= now()
    }

    private func day(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "en_GB"))
        style.timeZone = calendar().timeZone
        return date.formatted(style)
    }
}
