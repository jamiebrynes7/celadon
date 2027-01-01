import Foundation

/// What Xcode puts into an app about its signature.
struct Profile: Decodable {
    var end: Date, certificates: [Data]?, entitlements: Entitlements?
    enum CodingKeys: String, CodingKey { case end = "ExpirationDate", certificates = "DeveloperCertificates", entitlements = "Entitlements" }

    struct Entitlements: Decodable {
        /// Which of Apple's push services knows the app: development or production.
        var push: String?
        enum CodingKeys: String, CodingKey { case push = "aps-environment" }
    }

    /// The file in an app. It is missing in the simulator, and in an app from the App Store.
    static func file(in bundle: Bundle) -> URL? { bundle.url(forResource: "embedded", withExtension: "mobileprovision") }

    /// A profile is a property list inside a signature. iOS has no API that takes it out, but has checked the signature itself
    /// by the time that the app runs.
    init?(_ file: Data) {
        guard let start = file.range(of: Data("<?xml".utf8)), let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound ..< file.endIndex),
              let content = try? PropertyListDecoder().decode(Profile.self, from: file[start.lowerBound ..< end.upperBound]) else { return nil }
        self = content
    }
}
