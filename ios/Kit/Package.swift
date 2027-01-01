// swift-tools-version: 6.2
import PackageDescription

/// All of the app but its screens. The targets keep the game apart from Metal and the network:
/// Drawing is what one frame shows, Game makes it, and Rendering draws it. Phone is what has nothing to do with a server.
let package = Package(
    name: "CeladonKit",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "CeladonKit", targets: ["Drawing", "Game", "Rendering", "Client", "Phone"]),
    ],
    targets: [
        .target(name: "Drawing"),
        .target(name: "Game", dependencies: ["Drawing"]),
        .target(name: "Rendering", dependencies: ["Drawing"], resources: [.process("Shaders.metal"), .copy("wrinkle.webp"), .copy("Licences/three.js.txt")]),
        .target(name: "Client", dependencies: ["Game", "Phone"]),
        .target(name: "Phone"),
        // Only for `just ios-compare`, on a Mac.
        .executableTarget(name: "Compare", dependencies: ["Drawing", "Game", "Rendering"]),
        .testTarget(name: "GameTests", dependencies: ["Game"], exclude: ["web-numbers.json"]),
        .testTarget(name: "RenderingTests", dependencies: ["Rendering"]),
        .testTarget(name: "ClientTests", dependencies: ["Client", "Phone"]),
        .testTarget(name: "PhoneTests", dependencies: ["Phone"]),
    ]
)
