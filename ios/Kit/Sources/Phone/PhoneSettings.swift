import Foundation
import Observation

/// What the player chose for this phone, whichever server it plays on.
@MainActor @Observable
public final class PhoneSettings {
    private enum Key { static let tilt = "isTilting", reminder = "wantsReminder", plan = "reminderPlan" }
    @ObservationIgnored private let defaults: UserDefaults

    public init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isTilting = defaults.object(forKey: Key.tilt) as? Bool ?? true
        wantsReminder = defaults.bool(forKey: Key.reminder)
    }

    /// Whether everything follows the phone.
    public var isTilting: Bool { didSet { defaults.set(isTilting, forKey: Key.tilt) } }
    var wantsReminder: Bool { didSet { defaults.set(wantsReminder, forKey: Key.reminder) } }

    /// The reminder that was handed to iOS last, which may have come since.
    var plan: ReminderPlan? {
        get { defaults.data(forKey: Key.plan).flatMap { try? JSONDecoder().decode(ReminderPlan.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.plan) }
    }
}
