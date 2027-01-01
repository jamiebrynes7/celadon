import Foundation
import Phone
import UserNotifications

/// The reminder as iOS's own notification, which comes without a server and without the app.
final class Notifications: NSObject, Notifier, UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    /// With one ID, a new one takes the place of the one before.
    private static let id = "expiry"
    private let center = UNUserNotificationCenter.current()

    override private init() {
        super.init()
        center.delegate = self
    }

    func isAllowed() async -> Bool? {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: nil
        case .denied: false
        default: true
        }
    }

    func ask() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false }

    func plan(_ message: Reminder.Message, at date: Date) async throws {
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        var moment = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        // Otherwise it comes at that hour wherever the phone is then, and a start of the app after a flight east would bring it again.
        moment.timeZone = Calendar.current.timeZone
        // One that has come was about an earlier build.
        center.removeDeliveredNotifications(withIdentifiers: [Notifications.id])
        try await center.add(UNNotificationRequest(identifier: Notifications.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: moment, repeats: false)))
    }

    func cancel() {
        center.removePendingNotificationRequests(withIdentifiers: [Notifications.id])
        center.removeDeliveredNotifications(withIdentifiers: [Notifications.id])
    }

    /// iOS shows none over the app that it is from, unless told to.
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
}
