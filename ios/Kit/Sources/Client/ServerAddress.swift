import Foundation

/// Where a server is: a scheme, a host and perhaps a port. Only this device and computers on the local network may do without https.
public struct ServerAddress: Hashable, Sendable {
    public let url: URL

    /// Reads what a person typed. Throws a ConnectionProblem that says what is wrong.
    public init(_ typed: String) throws {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ConnectionProblem("Enter the address where you open Celadon") }
        let notAnAddress = ConnectionProblem("That isn’t an address. One looks like https://celadon.example.com")
        let hasScheme = text.contains("://")
        guard let given = URLComponents(string: hasScheme ? text : "https://\(text)"), let host = given.host, !host.isEmpty else { throw notAnAddress }
        guard given.user == nil, given.password == nil else { throw ConnectionProblem("Leave the name and password out of the address") }
        guard let scheme = given.scheme?.lowercased(), ["http", "https"].contains(scheme) else { throw ConnectionProblem("The address has to start with https://") }

        let isLocal = ServerAddress.isLocal(host)
        guard scheme == "https" || isLocal else { throw ConnectionProblem("Only https is safe outside your own network. Start the address with https://") }
        var origin = URLComponents()
        // A computer at home rarely has a certificate.
        origin.scheme = hasScheme || !isLocal ? scheme : "http"
        origin.host = host.lowercased()
        origin.port = given.port
        guard let url = origin.url else { throw notAnAddress }
        self.url = url
    }

    /// It is this device or on the local network.
    var isLocal: Bool { ServerAddress.isLocal(url.host() ?? "") }

    /// Whether a host is this device or a computer on the local network, by its name alone.
    static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: ["[", "]"])
        if host.contains(":") { return isLocalIPv6(host) }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber) ? UInt8(part) : nil }
        if parts.count == 4, numbers.count == 4 {
            return switch (numbers[0], numbers[1]) {
            case (127, _), (10, _), (192, 168), (169, 254): true
            case let (172, second): (16 ... 31).contains(second)
            default: false
            }
        }
        // Such as localhost or the name of a computer. A number alone would be an address on the internet, written oddly.
        if parts.count == 1 { return host.first?.isLetter ?? false }
        return parts.last == "local"
    }

    private static func isLocalIPv6(_ host: String) -> Bool {
        var address = in6_addr()
        // Behind a % is the network that it is on.
        guard inet_pton(AF_INET6, String(host.prefix { $0 != "%" }), &address) == 1 else { return false }
        let bytes = withUnsafeBytes(of: &address) { Array($0) }
        let isThisDevice = bytes.dropLast().allSatisfy { $0 == 0 } && bytes.last == 1
        return isThisDevice || bytes[0] == 0xFE && bytes[1] & 0xC0 == 0x80 || bytes[0] & 0xFE == 0xFC
    }
}

/// Why an address can't be used, in words for the player.
public struct ConnectionProblem: Error, Equatable, Sendable {
    public let words: String
    init(_ words: String) { self.words = words }
}
