import CoreHaptics
import CoreMotion
import Foundation

/// Which way is down, from Core Motion. iOS asks nobody for this.
final class MotionSensor {
    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1 / 100
        manager.startDeviceMotionUpdates()
    }
    func stop() { manager.stopDeviceMotionUpdates() }

    var latest: (gravity: SIMD3<Float>, time: Double)? {
        guard let m = manager.deviceMotion else { return nil }
        return ([Float(m.gravity.x), Float(m.gravity.y), Float(m.gravity.z)], m.timestamp)
    }
}

final class Haptics {
    private var engine: CHHapticEngine?

    init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.playsHapticsOnly = true
        prepare()
    }

    /// Starting the engine blocks for tens of milliseconds, so it is done ahead of the first tear. iOS stops it when the app
    /// goes to the background.
    func prepare() { engine?.start { error in if let error { print("haptics didn’t start: \(error)") } } }

    private func tick(_ intensity: Float, _ sharpness: Float, at time: Double = 0) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: time)
    }
    private func hum(_ intensity: Float, _ sharpness: Float, at time: Double, for duration: Double) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: time, duration: duration)
    }

    func play(_ feel: Feel) {
        guard let engine else { return }
        let events = switch feel {
        case let .rip(strength): [tick(strength, 0.85)]
        case .torn: [tick(1, 0.5), hum(0.35, 0.3, at: 0.02, for: 0.12)]
        case .turn: [tick(0.55, 0.5)]
        case .putAway: [tick(0.35, 0.7)]
        // As the web game's pattern: ever closer and stronger over 0.6 seconds.
        case .charge: (0 ..< 7).map { tick(0.3 + 0.1 * Float($0), 0.4, at: 0.62 * (1 - pow(1 - Double($0) / 7, 1.6))) }
        case .reveal: [tick(0.7, 0.4)]
        case .hit: [tick(1, 0.3), hum(0.6, 0.2, at: 0.03, for: 0.25), tick(0.8, 0.6, at: 0.32)]
        case let .glint(strength): [tick(strength, 1)]
        }
        do {
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: 0)
        } catch { print("haptics failed: \(error)") }
    }
}
