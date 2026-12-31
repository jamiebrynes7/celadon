/// When to ask the server for home: every minute, when the next ticket comes, and soon again after a failure
/// (web/src/home/visits.ts). Times are in seconds, by this device's clock.
public struct Visits: Sendable {
    /// How often an open tab asks for news, and how soon again after a failure or while a ticket is late.
    private static let news = 60.0, retry = 5.0
    private var askedAt = -Double.infinity, failedAt: Double?
    /// When the next ticket comes.
    private var nextTicketAt: Double?

    public init() {}

    public mutating func asked(at now: Double) {
        askedAt = now
        failedAt = nil
    }

    /// The server's clock may be another one, so only the time between counts.
    public mutating func answered(_ info: HomeInfo, at now: Double) { nextTicketAt = now + Double(info.nextTicketAt - info.now) / 1000 }

    public mutating func failed(at now: Double) { failedAt = now }

    /// Whether it is time to ask. Ask anyway when the player comes back to the tab.
    public func isDue(at now: Double) -> Bool {
        if let failedAt { return now - failedAt >= Visits.retry }
        // Asking a moment later makes sure that the server's day has turned too.
        let isLate = nextTicketAt.map { $0 - now <= -0.5 } ?? false
        return now - askedAt >= (isLate ? Visits.retry : Visits.news)
    }

    /// The time until the next ticket, in words.
    public func countdown(at now: Double) -> String? { nextTicketAt.map { Visits.countdown($0 - now) } }

    static func countdown(_ seconds: Double) -> String {
        if seconds <= 0 { return "The next ticket is on its way" }
        if seconds < 60 { return "Next ticket in \(Int(seconds.rounded(.up))) s" }
        let minutes = Int(seconds) / 60, hours = minutes / 60
        return "Next ticket in " + [hours > 0 ? "\(hours) h" : nil, minutes % 60 > 0 ? "\(minutes % 60) min" : nil].compactMap(\.self).joined(separator: " ")
    }
}
