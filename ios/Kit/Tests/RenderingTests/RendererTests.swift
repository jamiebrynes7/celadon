import Drawing
import Foundation
import Metal
@testable import Rendering
import Testing

/// CI's machines may have no Metal.
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct RendererTests {
    private let renderer: Renderer
    /// Small, as only the content counts.
    private static let w = 201, h = 437

    init() throws { renderer = try Renderer() }

    private func draw(_ picture: Picture) throws -> [UInt8] {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.format, width: Self.w, height: Self.h, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        let texture = try #require(renderer.device.makeTexture(descriptor: d))
        let commands = try #require(renderer.draw(picture, view: Viewport(), into: texture))
        commands.waitUntilCompleted()
        #expect(commands.error == nil)
        var pixels = [UInt8](repeating: 0, count: Self.w * Self.h * 4)
        texture.getBytes(&pixels, bytesPerRow: Self.w * 4, from: MTLRegionMake2D(0, 0, Self.w, Self.h), mipmapLevel: 0)
        return pixels
    }

    /// The colour in the middle of the screen, as blue, green, red.
    private func middle(_ pixels: [UInt8]) -> [Int] {
        let i = (Self.h / 2 * Self.w + Self.w / 2) * 4
        return pixels[i ..< i + 3].map(Int.init)
    }

    private func picture(_ cards: [Picture.Card]) -> Picture {
        var p = Picture()
        p.eye.z = Viewport().distance
        p.cards = cards
        return p
    }

    private let card = Picture.Card(face: .plainCard(name: "Card", number: "1", colour: 0x2060FF), back: .plainBack)

    @Test func itDrawsACardOnItsBackground() throws {
        let without = try draw(picture([])), with = try draw(picture([card]))
        #expect(middle(without) != middle(with))
        #expect(Array(without[0 ..< 4]) == Array(with[0 ..< 4]), "the corner has no card")
    }

    @Test func aCardThatFacesAwayShowsItsBackAlone() throws {
        var turned = card, other = card
        turned.model = Pose(rotation: [0, .pi, 0]).matrix
        other.model = turned.model
        other.face = .plainCard(name: "Another", number: "2", colour: 0xFF2020)
        other.foil = Foil(pattern: .starlight, mask: .mask("/masks/none"))
        #expect(try draw(picture([turned])) == draw(picture([other])))
    }

    @Test func aPictureThatIsNotAPictureIsRefused() {
        #expect(throws: (any Error).self) { try renderer.textures.keep(Data("<html>".utf8), as: .image("/images/x")) }
        #expect(!renderer.textures.has(.image("/images/x")))
    }
}
