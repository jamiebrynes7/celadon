import Foundation

/// How the Todoist sync is going, for the settings page (web/src/home/sync.ts) and nowhere else:
/// see docs/decisions/2026-12-30-sync-trouble-only-in-settings.md.
public struct SyncWords: Equatable, Sendable {
    public let title: String, checked: String, isStale: Bool

    /// now is the server's time, in Unix milliseconds like all of its times.
    init(_ sync: Sync, now: Int, in zone: TimeZone = .current) {
        isStale = sync.isStale
        title = sync.isStale ? "Todoist sync isn’t working" : "Todoist sync"
        checked = SyncWords.lastChecked(sync.syncedAt, now: now, in: zone)
    }

    private static func lastChecked(_ syncedAt: Int?, now: Int, in zone: TimeZone) -> String {
        guard let syncedAt else { return "Not checked yet" }
        func date(_ time: Int) -> Date { Date(timeIntervalSince1970: Double(time) / 1000) }
        let words = DateFormatter()
        words.locale = Locale(identifier: "en_GB")
        words.timeZone = zone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        words.dateFormat = calendar.isDate(date(syncedAt), inSameDayAs: date(now)) ? "'Last checked at' HH:mm" : "'Last checked on' d MMMM 'at' HH:mm"
        return words.string(from: date(syncedAt))
    }
}
