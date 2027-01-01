@testable import Client
import Foundation
import Game
import Phone
import Synchronization
import Testing

struct ServerAddressTests {
    @Test(arguments: [
        ("https://celadon.example.com", "https://celadon.example.com"), (" Celadon.Example.com/ ", "https://celadon.example.com"),
        ("https://celadon.example.com:8443/?tab=store", "https://celadon.example.com:8443"),
        ("http://localhost:8080", "http://localhost:8080"), ("localhost:8080", "http://localhost:8080"), ("127.0.0.1:18080", "http://127.0.0.1:18080"),
        ("192.168.1.20:8080", "http://192.168.1.20:8080"), ("http://10.0.0.3", "http://10.0.0.3"), ("172.31.0.1", "http://172.31.0.1"),
        ("nas.local:8080", "http://nas.local:8080"), ("http://nas:8080", "http://nas:8080"), ("https://nas.local", "https://nas.local"),
        ("http://[fd12::1]:8080", "http://[fd12::1]:8080"), ("http://[::1]", "http://[::1]"),
    ]) func isTaken(typed: String, url: String) throws { #expect(try ServerAddress(typed).url.absoluteString == url) }

    @Test(arguments: [
        "http://celadon.example.com", "http://8.8.8.8", "http://172.32.0.1", "http://192.168.1.20.example.com", "http://localhost.example.com",
        "http://10.0.0.3.4", "http://2130706433", "http://[2001:db8::1]", "ftp://nas.local", "file:///etc", "", "   ", "https://", "two words",
        "https://me:secret@celadon.example.com",
    ]) func isRefused(typed: String) {
        #expect { try ServerAddress(typed) } throws: { error in
            guard let words = (error as? ConnectionProblem)?.words else { return false }
            return !words.isEmpty && !words.contains("secret")
        }
    }
}

/// Answers in place of a server.
private final class Stub: URLProtocol, @unchecked Sendable {
    typealias Answer = @Sendable (URLRequest) throws -> (Int, Data)
    /// By host, so that tests don't get in each other's way.
    static let answers = Mutex<[String: Answer]>([:])
    static let asked = Mutex<[String: [String]]>([:])

    /// The session of a new server, at a host of its own.
    static func server(_ answer: @escaping Answer) -> (host: String, session: URLSession) {
        let host = "\(UUID().uuidString.lowercased()).example.com", configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        answers.withLock { $0[host] = answer }
        return (host, URLSession(configuration: configuration))
    }
    static func requests(to host: String) -> [String] { asked.withLock { $0[host] ?? [] } }

    override static func canInit(with _: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, let host = url.host(), let answer = Stub.answers.withLock({ $0[host] }) else { return }
        Stub.asked.withLock { $0[host, default: []].append("\(request.httpMethod ?? "") \(url.path())") }
        do {
            let (status, data) = try answer(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
}

private func example(_ name: String) throws -> Data {
    try Data(contentsOf: URL(filePath: #filePath).appending(path: "../../../../../internal/http/testdata/answers/\(name).json").standardizedFileURL)
}

/// The smallest PNG, of a single pixel.
private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!

private func newFolder() throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: "celadon-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

struct RemoteServerTests {
    @Test func celadonIsFound() async throws {
        let (host, session) = Stub.server { _ in (200, try example("home")) }
        let (server, home) = try await RemoteServer.find(host, session: session)
        #expect(server.address.url.absoluteString == "https://\(host)")
        #expect(home.halfOpen.count == 1)
    }

    @Test(arguments: [
        (200, "<html>Welcome</html>", "No Celadon at"), (200, "{}", "No Celadon at"), (404, "", "No Celadon at"),
        (401, "", "sign-in"), (503, "", "503"),
    ]) func whatIsNotCeladonIsRefusedWithAReason(status: Int, body: String, words: String) async {
        let (host, session) = Stub.server { _ in (status, Data(body.utf8)) }
        await #expect { try await RemoteServer.find(host, session: session) } throws: { ($0 as? ConnectionProblem)?.words.contains(words) == true }
    }

    @Test(arguments: [(URLError.notConnectedToInternet, "No internet connection"), (.cannotFindHost, "No answer"), (.serverCertificateUntrusted, "certificate")])
    func aConnectionThatFailsSaysWhy(code: URLError.Code, words: String) async {
        let (host, session) = Stub.server { _ in throw URLError(code) }
        await #expect { try await RemoteServer.find(host, session: session) } throws: { ($0 as? ConnectionProblem)?.words.contains(words) == true }
    }

    @Test func aLocalServerThatIosHidesPointsToTheSetting() throws {
        let problem = { try RemoteServer(ServerAddress($0)).problem(URLError(.notConnectedToInternet)).words }
        #expect(try problem("nas.local").contains("local network"))
        #expect(try !problem("celadon.example.com").contains("local network"))
    }

    @Test func itAsksAsTheWebGameDoes() async throws {
        let (host, session) = Stub.server { request in
            switch request.url?.lastPathComponent {
            case "opening": (200, try example("opening"))
            case "home": (200, try example("home"))
            default: (204, Data())
            }
        }
        let server = RemoteServer(try ServerAddress(host), session: session)
        _ = try await server.home()
        _ = try await server.open(pack: 7)
        _ = try await server.opening(of: 7)
        try await server.save(seen: 4, of: 7)
        try await server.finish(pack: 7)
        #expect(Stub.requests(to: host) == ["GET /api/home", "PUT /api/packs/7/opening", "GET /api/packs/7/opening", "PUT /api/packs/7/opening/seen", "PUT /api/packs/7/opening/finished"])
    }

    @Test func aRefusalKeepsItsCode() async throws {
        let (host, session) = Stub.server { _ in (404, try example("error-not-found")) }
        let server = RemoteServer(try ServerAddress(host), session: session), code = try JSONDecoder().decode(Refusal.self, from: example("error-not-found")).error
        await #expect(throws: ServerError.refused(status: 404, code: code)) { try await server.open(pack: 7) }
    }
}

private final class Asked: Sendable { let body = Mutex<Data?>(nil), patience = Mutex(0.0) }

/// A server that answers every request with this, and keeps the last one.
private func server(_ status: Int, _ body: Data, _ asked: Asked = Asked()) throws -> (host: String, server: RemoteServer) {
    let (host, session) = Stub.server { request in
        asked.patience.withLock { $0 = request.timeoutInterval }
        // URLSession hands the body over as a stream.
        if let stream = request.httpBodyStream {
            stream.open()
            var bytes = [UInt8](repeating: 0, count: 1000)
            let count = stream.read(&bytes, maxLength: bytes.count)
            asked.body.withLock { $0 = Data(bytes.prefix(max(count, 0))) }
        }
        return (status, body)
    }
    return (host, RemoteServer(try ServerAddress(host), session: session))
}

struct PurchaseTests {
    @Test func itNamesTheNumberTheSetAndThePayment() async throws {
        let asked = Asked()
        let (host, server) = try server(200, example("purchase"), asked)
        #expect(try await server.take(purchase: 9, set: "base1", payment: .coins).id == 3)
        #expect(Stub.requests(to: host) == ["PUT /api/purchases/9"])
        let body = asked.body.withLock { $0 ?? Data() }
        #expect(try JSONDecoder().decode([String: String].self, from: body) == ["set": "base1", "payment": "coins"])
    }

    @Test func onlyANumberThatWasUsedMeansThatTheStoreChanged() async throws {
        let (_, taken) = try server(409, example("error-taken")), (_, poor) = try server(409, example("error-no-ticket"))
        await #expect(throws: TakenError.self) { try await taken.take(purchase: 9, set: "base1", payment: .ticket) }
        await #expect(throws: ServerError.refused(status: 409, code: "no_ticket")) { try await poor.take(purchase: 9, set: "base1", payment: .ticket) }
    }
}

struct DeviceRequestTests {
    private let device = PushDevice(token: Data([0x00, 0xFC, 0x13]), environment: .sandbox)

    @Test func theTokenIsNeverInAnAddress() async throws {
        let asked = Asked(), (host, server) = try server(204, Data(), asked)
        let body = { try JSONDecoder().decode([String: String].self, from: asked.body.withLock { $0 ?? Data() }) }
        try await server.save(device)
        #expect(try body() == ["token": "00fc13", "environment": "sandbox"])
        try await server.remove(device)
        #expect(try body() == ["token": "00fc13"])
        #expect(Stub.requests(to: host) == ["PUT /api/notifications/device", "DELETE /api/notifications/device"])
    }

    @Test func aTestHasTheTimeThatTheServerTakes() async throws {
        let asked = Asked(), (host, server) = try server(200, example("notification-test-device-refused"), asked)
        #expect(try await server.test(device) == TestOutcome(isTaken: false, reason: "BadDeviceToken"))
        #expect(Stub.requests(to: host) == ["POST /api/notifications/device/test"])
        #expect(asked.patience.withLock { $0 } > 30)
    }

    @Test(arguments: [("notification-key-app", true), ("notification-key", false), ("notification-key-none", false)]) func theServerSaysWhetherItSendsToTheApp(file: String, sends: Bool) async throws {
        #expect(try await server(200, example(file)).server.sendsToApp() == sends)
    }
}

struct ArrivedSetsTests {
    @Test func theyAreKeptByAddressUntilTheServerIsForgotten() throws {
        let place = try newFolder(), one = try ServerAddress("one.example.com"), other = try ServerAddress("other.example.com")
        defer { try? FileManager.default.removeItem(at: place) }
        let folder = ServerFolder(place.appending(path: "Server"))
        try folder.remember(one)
        #expect(folder.arrivals(of: one).seen.isEmpty)
        var arrivals = folder.arrivals(of: one)
        arrivals.saw("base2")
        #expect(folder.arrivals(of: one).seen == ["base2"])
        #expect(folder.arrivals(of: other).seen.isEmpty)
        try folder.remember(other)
        #expect(folder.arrivals(of: one).seen.isEmpty)
    }

    @Test func whereBindersWereLeftIsKeptForEachServer() throws {
        let place = try newFolder(), (one, other) = (try ServerAddress("https://one.example"), try ServerAddress("https://two.example"))
        defer { try? FileManager.default.removeItem(at: place) }
        let folder = ServerFolder(place.appending(path: "Server"))
        try folder.remember(one)
        var pages = folder.lastPages(of: one)
        #expect(pages.pages.isEmpty)
        pages.remember(4, of: "base1")
        pages.remember(2, of: "base2")
        #expect(folder.lastPages(of: one).pages == ["base1": 4, "base2": 2])
        #expect(folder.lastPages(of: other).pages.isEmpty)
        #expect(folder.arrivals(of: one).seen.isEmpty)
        try folder.remember(other)
        #expect(folder.lastPages(of: one).pages.isEmpty)
    }

    @Test(arguments: ["", "{", "[1, 2]", #"{"base1": "four"}"#]) func aBrokenFileOfPagesCountsAsNone(text: String) throws {
        let place = try newFolder(), one = try ServerAddress("https://one.example")
        defer { try? FileManager.default.removeItem(at: place) }
        let folder = ServerFolder(place.appending(path: "Server"))
        try folder.remember(one)
        var pages = folder.lastPages(of: one)
        pages.remember(4, of: "base1")
        let files = try #require(FileManager.default.enumerator(at: place, includingPropertiesForKeys: [.isRegularFileKey])).compactMap { $0 as? URL }
        let file = try #require(files.first { $0.path().contains("Pages") && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true })
        try Data(text.utf8).write(to: file)
        var broken = folder.lastPages(of: one)
        #expect(broken.pages.isEmpty)
        broken.remember(3, of: "base1")
        #expect(folder.lastPages(of: one).pages == ["base1": 3])
    }
}

struct PicturesTests {
    @Test func aPictureIsDownloadedOnce() async throws {
        let (host, session) = Stub.server { _ in (200, png) }, folder = try newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = RemoteServer(try ServerAddress(host), session: session), pictures = Pictures(server: server, folder: folder)
        async let one = pictures.file("/images/a.webp"), same = pictures.file("/images/a.webp")
        #expect(try await [one, same] == [png, png])
        // After a new start of the app.
        #expect(try await Pictures(server: server, folder: folder).file("/images/a.webp") == png)
        #expect(Stub.requests(to: host) == ["GET /images/a.webp"])
        #expect(try await pictures.file("/images/b.webp") == png)
        #expect(Stub.requests(to: host).count == 2)
    }

    @Test func whatIsNoPictureIsNotKept() async throws {
        let login = Switch()
        let (host, session) = Stub.server { _ in (200, login.isOver.withLock(\.self) ? png : Data("<html>Sign in</html>".utf8)) }, folder = try newFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pictures = Pictures(server: RemoteServer(try ServerAddress(host), session: session), folder: folder)
        await #expect(throws: ServerError.unreadable) { try await pictures.file("/images/a.webp") }
        login.isOver.withLock { $0 = true }
        #expect(try await pictures.file("/images/a.webp") == png)
    }

    @Test(arguments: ["//elsewhere.example.com/a.webp", "https://elsewhere.example.com/a.webp"]) func nothingIsFetchedFromElsewhere(path: String) async throws {
        let (host, session) = Stub.server { _ in (200, png) }, folder = try newFolder()
        let pictures = Pictures(server: RemoteServer(try ServerAddress(host), session: session), folder: folder)
        await #expect(throws: ServerError.unreadable) { try await pictures.file(path) }
        #expect(Stub.requests(to: host).isEmpty)
    }
}

private final class Switch: Sendable { let isOver = Mutex(false) }

struct ServerFolderTests {
    @Test func aServerIsRememberedAndAnotherOneGetsNothingOfIt() async throws {
        let place = try newFolder(), folder = ServerFolder(place)
        defer { try? folder.forget() }
        #expect(folder.address == nil)
        let (host, session) = Stub.server { _ in (200, png) }, address = try ServerAddress(host)
        try folder.remember(address)
        _ = try await folder.pictures(of: RemoteServer(address, session: session)).file("/images/a.webp")
        #expect(ServerFolder(place).address == address)

        try folder.remember(address)
        let kept = { FileManager.default.enumerator(at: place, includingPropertiesForKeys: nil)!.allObjects.filter { !($0 as! URL).hasDirectoryPath }.count }
        #expect(kept() == 2, "the same server keeps its picture")
        let late = folder.pictures(of: RemoteServer(address, session: session)), other = try ServerAddress("nas.local")
        try folder.remember(other)
        #expect(folder.address == other)
        _ = folder.pictures(of: RemoteServer(other, session: session))
        _ = try await late.file("/images/b.webp")
        #expect(kept() == 1, "only the new address, also after a late download for the old server")
        try folder.forget()
        #expect(folder.address == nil)
    }

    /// The files are written here by hand, as the app on phones wrote them before it had settings.
    @Test func anUpdateKeepsAllThatThePhoneHad() throws {
        let place = try newFolder(), hash = "ec97c070ab287a52432ae841fbdf423a4a7c52b7f0057a51f57a16e3d3827c87"
        defer { try? FileManager.default.removeItem(at: place) }
        for (file, text) in [("address", "https://one.example"), ("Arrived/\(hash)", #"["base2"]"#), ("Pages/\(hash)", #"{"base1":4}"#)] {
            let url = place.appending(path: file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let folder = ServerFolder(place), address = try #require(folder.address)
        #expect(address.url.absoluteString == "https://one.example")
        #expect(folder.arrivals(of: address).seen == ["base2"])
        #expect(folder.lastPages(of: address).pages == ["base1": 4])
    }

    @MainActor @Test func anotherServerLeavesTheSettingsOfThePhone() async throws {
        let place = try newFolder(), folder = ServerFolder(place), defaults = try #require(UserDefaults(suiteName: "test-\(UUID())"))
        defer { try? folder.forget() }
        let one = try ServerAddress("https://one.example"), settings = PhoneSettings(defaults)
        let reminder = { Reminder(expiry: .on(.distantFuture), settings: PhoneSettings(defaults), notifier: Agreeing()) }
        try folder.remember(one)
        var arrivals = folder.arrivals(of: one), pages = folder.lastPages(of: one)
        arrivals.saw("base2")
        pages.remember(4, of: "base1")
        var wish = folder.wish(of: one)
        try wish.keep(.on)
        #expect(folder.wish(of: one).wish == .on)
        settings.isTilting = false
        await reminder().turn(true)

        try folder.remember(try ServerAddress("https://two.example"))
        #expect(try FileManager.default.subpathsOfDirectory(atPath: place.path) == ["address"])
        #expect(folder.arrivals(of: one).seen.isEmpty && folder.lastPages(of: one).pages.isEmpty && folder.wish(of: one).wish == .off)
        #expect(!PhoneSettings(defaults).isTilting)
        let after = reminder()
        await after.refresh()
        #expect(after.isOn)
    }
}

/// A phone that lets every reminder come.
private struct Agreeing: Notifier {
    func isAllowed() async -> Bool? { true }
    func ask() async -> Bool { true }
    func plan(_: Reminder.Message, at _: Date) async throws {}
    func cancel() {}
}
