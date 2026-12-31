import Foundation
import Game

public enum ServerError: Error, Equatable {
    /// code says why, if the server did.
    case refused(status: Int, code: String?)
    /// It isn't an answer of Celadon.
    case unreadable
}

/// Celadon's server, over HTTP.
public struct RemoteServer: Server {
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
            return ConnectionProblem("\(host) wants a password or doesn’t let this phone in. The app can’t sign in there")
        case let ServerError.refused(status, _) where status >= 500: return ConnectionProblem("\(host) has a problem right now (\(status)). Try it again in a moment")
        case is ServerError: return ConnectionProblem("There is something at \(host), but it doesn’t answer like Celadon")
        default: break
        }
        switch (error as? URLError)?.code {
        // iOS also says this of the local network while the player hasn't let the app use it.
        case .notConnectedToInternet where address.isLocal: return ConnectionProblem("This phone can’t reach \(host). Check that the phone is on the same network, and that the phone’s settings let Celadon use the local network")
        case .notConnectedToInternet: return ConnectionProblem("This phone has no connection")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return ConnectionProblem("There is no safe connection to \(host). Its certificate may be wrong")
        default: return ConnectionProblem("Nothing answers at \(host). Check the address, and that this phone can reach it")
        }
    }

    public func home() async throws -> HomeInfo { try await read(call("GET", "/api/home")) }
    public func open(pack: Int) async throws -> OpenedPack { try await read(call("PUT", "/api/packs/\(pack)/opening")) }
    public func opening(of pack: Int) async throws -> OpenedPack { try await read(call("GET", "/api/packs/\(pack)/opening")) }
    public func save(seen: Int, of pack: Int) async throws { _ = try await call("PUT", "/api/packs/\(pack)/opening/seen", body: ["seen": seen]) }
    public func finish(pack: Int) async throws { _ = try await call("PUT", "/api/packs/\(pack)/opening/finished") }

    /// The file of a picture, by the path that the server gave.
    func picture(_ path: String) async throws -> Data { try await call("GET", path) }

    private func read<Answer: Decodable>(_ data: Data) throws -> Answer {
        do { return try JSONDecoder().decode(Answer.self, from: data) } catch { throw ServerError.unreadable }
    }

    private func call(_ method: String, _ path: String, body: [String: Int]? = nil) async throws -> Data {
        // A path that leads to another host isn't one of Celadon's.
        guard path.hasPrefix("/"), !path.hasPrefix("//"), let url = URL(string: path, relativeTo: address.url) else { throw ServerError.unreadable }
        var request = URLRequest(url: url)
        request.httpMethod = method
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
