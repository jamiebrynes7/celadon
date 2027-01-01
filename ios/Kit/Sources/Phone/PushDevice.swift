import Foundation

/// This app on this phone, as Apple's push service knows it.
public struct PushDevice: Codable, Equatable, Sendable {
    /// Which of Apple's two push services knows it.
    public enum Environment: String, Codable, Sendable {
        case sandbox, production

        /// That of the app that runs, by the profile that Xcode put into it.
        public static func ofThisApp(_ bundle: Bundle = .main) -> Environment {
            #if targetEnvironment(simulator)
            return .sandbox
            #else
            // Apps from the App Store have no profile.
            let profile = Profile.file(in: bundle).flatMap { try? Data(contentsOf: $0) }.flatMap(Profile.init)
            return profile?.entitlements?.push == "development" ? .sandbox : .production
            #endif
        }
    }

    /// In hex. It is secret, and Apple says to ask for it at every start and never to keep it.
    public let token: String
    public let environment: Environment

    public init(token: Data, environment: Environment) {
        self.token = token.map { String(format: "%02x", $0) }.joined()
        self.environment = environment
    }
}
