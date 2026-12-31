import Foundation

/// All that this phone keeps of its server: the address and the pictures. Another server gets none of it, so forgetting one is
/// deleting the folder.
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
}
