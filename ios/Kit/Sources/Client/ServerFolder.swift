import Foundation
import Game

/// All that this phone keeps of its server: the address, the pictures, which sets have arrived in the store, the page that each
/// binder was left at, and whether the player wants its notifications. Another server gets none of it, so forgetting one is deleting the folder.
public struct ServerFolder: Sendable {
    private let folder: URL
    private var addressFile: URL { folder.appending(path: "address") }

    public init(_ folder: URL) { self.folder = folder }

    /// Where the app has it. iOS never clears this by itself, unlike its folder for caches.
    public static let usual = ServerFolder(URL.applicationSupportDirectory.appending(path: "Server"))

    /// The server that was found last, or nil at the first start.
    public var address: ServerAddress? {
        (try? String(contentsOf: addressFile, encoding: .utf8)).flatMap { try? ServerAddress($0) }
    }

    /// Remembers a server, and forgets the one before.
    public func remember(_ address: ServerAddress) throws {
        if address != self.address { try forget() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(address.url.absoluteString.utf8).write(to: addressFile, options: .atomic)
    }

    public func forget() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    /// Each address has a folder of its own, so that a download for the server before can't end up with this one's.
    public func pictures(of server: RemoteServer) -> Pictures {
        var pictures = folder.appending(path: "Pictures", directoryHint: .isDirectory).appending(path: fileName(for: server.address.url.absoluteString), directoryHint: .isDirectory)
        // They can be downloaded again, so they don't belong in a backup.
        try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? pictures.setResourceValues(values)
        return Pictures(server: server, folder: pictures)
    }

    /// Which sets this phone has shown to arrive. A file that can't be read counts as none, and then a set whose gift still waits
    /// arrives again.
    public func arrivals(of address: ServerAddress) -> Arrivals {
        let note = Note<Set<String>>(folder, "Arrived", of: address)
        return Arrivals(seen: note.read() ?? [], keep: note.write)
    }

    /// The page that each binder was left at. Without a file that can be read, each opens at its first.
    public func lastPages(of address: ServerAddress) -> LastPages {
        let note = Note<[String: Int]>(folder, "Pages", of: address)
        return LastPages(note.read() ?? [:], keep: note.write)
    }

    /// Whether the player wants the server's notifications.
    public func wish(of address: ServerAddress) -> KeptWish {
        let note = Note<Wish>(folder, "Notifications", of: address)
        return KeptWish(note.read() ?? .off, keep: note.write)
    }
}

/// Something small to remember. Each address has a file of its own, as with the pictures.
private struct Note<Value: Codable> {
    private let folder: URL, file: URL

    init(_ all: URL, _ name: String, of address: ServerAddress) {
        folder = all.appending(path: name, directoryHint: .isDirectory)
        file = folder.appending(path: fileName(for: address.url.absoluteString))
    }

    func read() -> Value? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } }

    func write(_ value: Value) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }
}
