import Foundation

/// When the player is reminded that the app stops opening.
struct ReminderPlan: Codable, Equatable {
    /// When the app stops opening, and when the reminder comes.
    var end: Date, date: Date

    /// Two weeks, as the page says.
    private static let daysAhead = 14
    /// In the morning, by the clock of the place.
    private static let hour = 10

    /// The plan for an app that stops opening at end, or nil if there is none. One that has come already stays the plan. last is the one that was made before.
    static func next(end: Date, now: Date, isOn: Bool, last: ReminderPlan?, calendar: Calendar) -> ReminderPlan? {
        guard isOn else { return nil }
        if let last, last.end == end, last.date <= now { return last }
        if let usual = usual(before: end, calendar: calendar), usual > now { return ReminderPlan(end: end, date: usual) }
        // Planned anew at every start, it would always be for tomorrow.
        if let last, last.end == end { return last }
        guard let tomorrow = morning(1, from: now, calendar), tomorrow < end else { return nil }
        return ReminderPlan(end: end, date: tomorrow)
    }

    /// When it comes if it was planned in time.
    static func usual(before end: Date, calendar: Calendar) -> Date? { morning(-daysAhead, from: end, calendar) }

    private static func morning(_ days: Int, from date: Date, _ calendar: Calendar) -> Date? {
        calendar.date(byAdding: .day, value: days, to: date).flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
    }
}
