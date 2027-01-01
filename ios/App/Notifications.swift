import Client
import Phone
import UIKit
import UserNotifications

/// What iOS does for notifications: the reminder, which comes without a server and without the app, and those that the server sends
/// through Apple, which have other IDs.
final class Notifications: NSObject, Notifier, PushPhone, UNUserNotificationCenterDelegate {
    static let shared = Notifications()
    /// With one ID, a new one takes the place of the one before.
    private static let id = "expiry"
    private let center = UNUserNotificationCenter.current()
    /// A notification of the server was tapped.
    var onVisitStore = {}
    /// Who waits for Apple's answer, which comes to the app's delegate.
    private var waiting: [UUID: CheckedContinuation<Data, any Error>] = [:]
    private struct NoAnswer: Error {}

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

    func register() async throws -> PushDevice {
        let id = UUID()
        // Without a connection to Apple, iOS says nothing until there is one.
        let patience = Task {
            try await Task.sleep(for: .seconds(10))
            waiting.removeValue(forKey: id)?.resume(throwing: NoAnswer())
        }
        defer { patience.cancel() }
        let token = try await withCheckedThrowingContinuation {
            waiting[id] = $0
            UIApplication.shared.registerForRemoteNotifications()
        }
        return PushDevice(token: token, environment: .ofThisApp())
    }

    /// Apple's answer.
    func registered(_ result: Result<Data, any Error>) {
        let waiting = waiting
        self.waiting = [:]
        for continuation in waiting.values { continuation.resume(with: result) }
    }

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

    /// internal/notify/phones.go says where a message leads. The reminder leads nowhere.
    /// iOS calls this on the main thread, and stops the app if the handler isn't called there too. An async function would do that.
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, response.notification.request.content.userInfo["tab"] as? String == "store" {
            MainActor.assumeIsolated { onVisitStore() }
        }
        done()
    }
}

/// iOS tells only an app's delegate by which token Apple knows the phone.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // By now it has to be the delegate, or the tap that started the app is lost.
        _ = Notifications.shared
        return true
    }
    func application(_: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) { Notifications.shared.registered(.success(token)) }
    func application(_: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) { Notifications.shared.registered(.failure(error)) }
}
