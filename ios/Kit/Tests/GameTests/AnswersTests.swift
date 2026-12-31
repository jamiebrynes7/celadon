import Foundation
@testable import Game
import Testing

/// Reads the examples that the server's tests write (internal/http/examples_test.go).
struct AnswersTests {
    private static let folder = URL(filePath: #filePath).appending(path: "../../../../../internal/http/testdata/answers").standardizedFileURL

    /// What each example is read as. A name with a * stands for every file that begins like it.
    private static let types: [(name: String, type: any (Codable & Sendable).Type)] = [
        ("home*", HomeInfo.self), ("opening*", OpenedPack.self), ("purchase", WaitingPack.self),
        ("collection*", CollectionInfo.self), ("binder", BinderInfo.self),
        ("notification-key*", NotificationKey.self), ("notification-test*", TestOutcome.self), ("error-*", Refusal.self),
    ]

    private static func type(of file: String) -> (any (Codable & Sendable).Type)? {
        types.first { $0.name.hasSuffix("*") ? file.hasPrefix($0.name.dropLast()) : file == $0.name }?.type
    }

    private static var files: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    }

    private static func read<T: Decodable>(_ type: T.Type, _ file: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: folder.appending(path: "\(file).json")))
    }

    @Test func thereAreExamplesOfEverything() {
        for (name, _) in Self.types { #expect(Self.files.contains { Self.type(of: $0) != nil && $0.hasPrefix(name.replacing("*", with: "")) }, "\(name)") }
    }

    /// Written again, it has to be the same. So a field that only one side has is noticed, although the app would ignore it.
    @Test(arguments: files) func nothingIsLost(in file: String) throws {
        let type = try #require(Self.type(of: file), "no type reads \(file)")
        let answer = try Self.read(type, file)
        let given = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.folder.appending(path: "\(file).json"))) as? NSDictionary
        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(answer)) as? NSDictionary
        #expect(given == written)
    }

    @Test func whatTheServerAddsLaterIsIgnored() throws {
        var pack = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: Self.folder.appending(path: "opening.json"))) as? [String: Any])
        pack["weather"] = "sunny"
        pack["foil"] = "galaxy"
        var cards = try #require(pack["cards"] as? [[String: Any]])
        cards[0]["rarity"] = "Rare Holo Star"
        cards[0]["type"] = "Fairy"
        cards[0]["mood"] = 7
        pack["cards"] = cards
        let opened = try JSONDecoder().decode(OpenedPack.self, from: JSONSerialization.data(withJSONObject: pack))
        #expect(opened.cards[0].rarity.rawValue == "Rare Holo Star")

        let game = Play(opened)
        game.toSummary()
        #expect(game.page.isDone)
        #expect(game.opening.picture.cards.contains { $0.foil?.pattern == .starlight })
    }
}
