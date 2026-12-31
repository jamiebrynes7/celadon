import CryptoKit
import Foundation
import ImageIO

/// The pictures of one server. A picture's path has a hash of its content, so one that was downloaded is kept for good.
public actor Pictures {
    private let server: RemoteServer, folder: URL
    /// Whoever asks for a picture that is on its way waits for the same download.
    private var underway: [String: Task<Data, Error>] = [:]

    /// The folder has to be there.
    init(server: RemoteServer, folder: URL) {
        self.server = server
        self.folder = folder
    }

    /// The file of a picture, by its path on the server.
    public func file(_ path: String) async throws -> Data {
        if let task = underway[path] { return try await task.value }
        let place = folder.appending(path: fileName(for: path))
        let task = Task.detached { [server] in
            if let kept = try? Data(contentsOf: place), isPicture(kept) { return kept }
            let data = try await server.picture(path)
            // Such as the page of a proxy that wants a password. It mustn't be kept.
            guard isPicture(data) else { throw ServerError.unreadable }
            // Without room on the phone, the picture still shows this time. The folder is gone if the player has another server now.
            try? data.write(to: place, options: .atomic)
            return data
        }
        underway[path] = task
        defer { underway[path] = nil }
        return try await task.value
    }
}

/// Neither an address nor a path is safe as a file's name.
func fileName(for text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }

private func isPicture(_ data: Data) -> Bool {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
    return CGImageSourceGetCount(source) > 0 && CGImageSourceGetStatus(source) == .statusComplete
}
