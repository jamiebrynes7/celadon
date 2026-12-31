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

    @Test func packsAreDrawnInTheirOrderHoweverDeepTheyAre() throws {
        func pack(_ colour: UInt32, z: Float, order: Int, isTorn: Bool = false) -> Picture.Pack {
            let art = Art.plainWrapper(set: "", name: "", colour: colour, isBack: false)
            return .init(model: Pose(position: [0, 0, z]).matrix, front: art, back: art, isTorn: isTorn, order: order)
        }
        func drawn(_ packs: [Picture.Pack]) throws -> [Int] {
            var p = picture([])
            p.packs = packs
            return middle(try draw(p))
        }
        let red = pack(0xE02020, z: 0, order: 2, isTorn: true), blue = pack(0x2020E0, z: -1, order: 1, isTorn: true)
        #expect(try drawn([red, blue]) == drawn([blue, red]))
        let top = try drawn([red, blue])
        #expect(top[2] > top[0], "the red one is over the blue one")
        // The cards in a torn pack clear the depth, so a pack below it stays below even if it is nearer.
        var full = red
        full.inside = [card]
        let near = try drawn([full, pack(0x2020E0, z: 1, order: 1)])
        #expect(near[2] > near[0])
    }

    @Test func theTableCoversWhatIsBehindItAndTheVeilWhatIsBelow() throws {
        var p = picture([])
        p.table = .init(model: Pose(position: [0, Viewport.middle, -0.6]).matrix, size: [20, 30], ball: [0, 3, 3], packs: [0, -4, 5, 4])
        p.backdrop = nil
        let table = middle(try draw(p))
        #expect(table[2] > table[0] + 20, "wood is brown")
        p.veil = .init(ball: [0, 3, 3], far: 10, cover: 1, colour: [0, 0, 1], order: -20)
        let covered = middle(try draw(p))
        #expect(covered[0] > 240 && covered[2] < 15)
    }

    @Test func aPictureThatIsNotAPictureIsRefused() {
        #expect(throws: (any Error).self) { try renderer.textures.keep(Data("<html>".utf8), as: .image("/images/x")) }
        #expect(!renderer.textures.has(.image("/images/x")))
    }
}
