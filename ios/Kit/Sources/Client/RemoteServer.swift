import Foundation
import Game
import Phone

public enum ServerError: Error, Equatable {
    /// code says why, if the server did.
    case refused(status: Int, code: String?)
    /// It isn't an answer of Celadon.
    case unreadable
}

/// Celadon's server, over HTTP.
public struct RemoteServer: Server, NotificationServer {
    public let address: ServerAddress
    private let session: URLSession

    public init(_ address: ServerAddress, session: URLSession = RemoteServer.session()) {
        self.address = address
        self.session = session
    }

    /// Keeps nothing by itself: answers are never the same twice, and Pictures keeps the pictures.
    public static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    /// The server at an address that a person typed. Throws a ConnectionProblem if there is none, or it isn't Celadon.
    public static func find(_ typed: String, session: URLSession = RemoteServer.session()) async throws -> (server: RemoteServer, home: HomeInfo) {
        let server = RemoteServer(try ServerAddress(typed), session: session)
        do { return try await (server, server.home()) } catch { throw server.problem(error) }
    }

    /// What to tell the player about an answer that didn't come.
    public func problem(_ error: any Error) -> ConnectionProblem {
        let host = address.url.host() ?? ""
        switch error {
        case ServerError.refused(401, _), ServerError.refused(403, _), ServerError.refused(407, _):
            return ConnectionProblem("\(host) needs a sign-in, which the app doesn’t have")
        case let ServerError.refused(status, _) where status >= 500: return ConnectionProblem("\(host) has a problem (\(status))")
        case is ServerError: return ConnectionProblem("No Celadon at \(host)")
        default: break
        }
        switch (error as? URLError)?.code {
        // iOS also says this of the local network while the player hasn't let the app use it.
        case .notConnectedToInternet where address.isLocal: return ConnectionProblem("Can’t reach \(host). Check the Wi-Fi, and Celadon’s local network access in Settings")
        case .notConnectedToInternet: return ConnectionProblem("No internet connection")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return ConnectionProblem("No secure connection to \(host). Check its certificate")
        default: return ConnectionProblem("No answer from \(host)")
        }
    }

    public func words(for error: any Error) -> String { problem(error).words }

    public func home() async throws -> HomeInfo { try await read(call("GET", "/api/home")) }
    public func collection() async throws -> CollectionInfo { try await read(call("GET", "/api/collection")) }
    public func binder(of set: String) async throws -> BinderInfo { try await read(call("GET", "/api/collection/\(set)")) }
    public func open(pack: Int) async throws -> OpenedPack { try await read(call("PUT", "/api/packs/\(pack)/opening")) }
    public func opening(of pack: Int) async throws -> OpenedPack { try await read(call("GET", "/api/packs/\(pack)/opening")) }
    public func save(seen: Int, of pack: Int) async throws { _ = try await call("PUT", "/api/packs/\(pack)/opening/seen", body: ["seen": seen]) }
    public func finish(pack: Int) async throws { _ = try await call("PUT", "/api/packs/\(pack)/opening/finished") }

    private struct Purchase: Encodable { var set: String, payment: Payment }
    public func take(purchase: Int, set: String, payment: Payment) async throws -> WaitingPack {
        do { return try await read(call("PUT", "/api/purchases/\(purchase)", body: Purchase(set: set, payment: payment))) } catch ServerError.refused(409, "taken") { throw TakenError() }
    }

    // The token is in the body, as it is secret and servers write addresses into their logs.
    private static let device = "/api/notifications/device"
    private struct Named: Encodable { var token: String }
    public func sendsToApp() async throws -> Bool { try await (read(call("GET", "/api/notifications/key")) as NotificationKey).sendsToApp ?? false }
    public func save(_ device: PushDevice) async throws { _ = try await call("PUT", Self.device, body: device) }
    public func remove(_ device: PushDevice) async throws { _ = try await call("DELETE", Self.device, body: Named(token: device.token)) }
    /// The server waits for 10 seconds, and answers within 30.
    public func test(_ device: PushDevice) async throws -> TestOutcome { try await read(call("POST", "\(Self.device)/test", body: Named(token: device.token), takes: 35)) }

    /// The file of a picture, by the path that the server gave.
    func picture(_ path: String) async throws -> Data { try await call("GET", path) }

    private func read<Answer: Decodable>(_ data: Data) throws -> Answer {
        do { return try JSONDecoder().decode(Answer.self, from: data) } catch { throw ServerError.unreadable }
    }

    /// takes is how many seconds the answer may need, if that is more than usual.
    private func call(_ method: String, _ path: String, body: (any Encodable)? = nil, takes: TimeInterval? = nil) async throws -> Data {
        // A path that leads to another host isn't one of Celadon's.
        guard path.hasPrefix("/"), !path.hasPrefix("//"), let url = URL(string: path, relativeTo: address.url) else { throw ServerError.unreadable }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let takes { request.timeoutInterval = takes }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ServerError.unreadable }
        guard 200 ..< 300 ~= status else { throw ServerError.refused(status: status, code: try? JSONDecoder().decode(Refusal.self, from: data).error) }
        return data
    }
}
