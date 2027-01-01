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
        guard let file = Profile.file(in: bundle) else { return .never }
        guard let profile = try? Data(contentsOf: file) else { return .unknown }
        return Expiry(profile: profile, executable: bundle.executableURL.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } ?? Data())
    }

    init(profile: Data, executable: Data = Data()) {
        guard let content = Profile(profile) else {
            self = .unknown
            return
        }
        // A new profile may outlast the certificate. Apple only says of apps for a company's own staff that they stop with the
        // certificate, and a date that is too early does less harm than one that is too late.
        // The profile lists all of the team's, and the signature at the end of the executable holds the one that made it.
        let all = content.certificates ?? [], own = all.filter { !$0.isEmpty && executable.range(of: $0, options: .backwards) != nil }
        self = .on((own.isEmpty ? all : own).compactMap(Expiry.end(ofCertificate:)).reduce(content.end, min))
    }

    private static func end(ofCertificate data: Data) -> Date? {
        SecCertificateCreateWithData(nil, data as CFData).flatMap(SecCertificateCopyNotValidAfterDate) as Date?
    }
}
