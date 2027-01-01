import Foundation
import Security

/// When iOS stops opening this copy of the app.
public enum Expiry: Equatable, Sendable {
    /// Such as in the simulator.
    case never
    case on(Date)
    /// Its profile can't be read.
    case unknown

    /// That of the app that runs, by the profile that Xcode put into it.
    public static func ofThisApp(_ bundle: Bundle = .main) -> Expiry {
        guard let file = bundle.url(forResource: "embedded", withExtension: "mobileprovision") else { return .never }
        guard let profile = try? Data(contentsOf: file) else { return .unknown }
        return Expiry(profile: profile, executable: bundle.executableURL.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } ?? Data())
    }

    /// A profile is a property list inside a signature. iOS has no API that takes it out, but has checked the signature itself
    /// by the time that the app runs.
    init(profile: Data, executable: Data = Data()) {
        guard let start = profile.range(of: Data("<?xml".utf8)), let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound ..< profile.endIndex),
              let content = try? PropertyListDecoder().decode(Content.self, from: profile[start.lowerBound ..< end.upperBound]) else {
            self = .unknown
            return
        }
        // A new profile may outlast the certificate. Apple only says of apps for a company's own staff that they stop with the
        // certificate, and a date that is too early does less harm than one that is too late.
        // The profile lists all of the team's, and the signature at the end of the executable holds the one that made it.
        let all = content.certificates ?? [], own = all.filter { !$0.isEmpty && executable.range(of: $0, options: .backwards) != nil }
        self = .on((own.isEmpty ? all : own).compactMap(Expiry.end(ofCertificate:)).reduce(content.end, min))
    }

    private struct Content: Decodable {
        var end: Date, certificates: [Data]?
        enum CodingKeys: String, CodingKey { case end = "ExpirationDate", certificates = "DeveloperCertificates" }
    }

    private static func end(ofCertificate data: Data) -> Date? {
        SecCertificateCreateWithData(nil, data as CFData).flatMap(SecCertificateCopyNotValidAfterDate) as Date?
    }
}
