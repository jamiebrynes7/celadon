import Foundation

/// A licence of others' work that is in the app, which has to be passed on with it.
public struct Licence: Sendable {
    public let name: String, text: String

    /// Without the line breaks inside them, which suit no phone.
    public var paragraphs: [String] { text.components(separatedBy: "\n\n").map { $0.split(separator: "\n").joined(separator: " ") } }

    /// The shaders and the studio derive from it. NOTICE.md has the same text.
    public static let threeJS = Licence(name: "Three.js", file: "three.js")

    private init(name: String, file: String) {
        self.name = name
        guard let url = Bundle.module.url(forResource: file, withExtension: "txt"), let text = try? String(contentsOf: url, encoding: .utf8) else { fatalError("the app has no licence of \(name)") }
        self.text = text
    }
}
