import Drawing
import Foundation
import ImageIO
import Metal
@testable import Rendering
import simd
import Testing

struct LicenceTests {
    @Test func theAppShowsTheLicenceThatTheRepositoryHas() throws {
        let notice = try String(contentsOf: URL(filePath: #filePath).appending(path: "../../../../../NOTICE.md").standardizedFileURL, encoding: .utf8)
        let quoted = notice.split(separator: "\n").filter { $0.hasPrefix(">") }.map { $0.dropFirst(2) }.filter { !$0.isEmpty }.joined(separator: "\n")
        #expect(quoted.contains("three.js authors"))
        #expect(Licence.threeJS.text.split(separator: "\n").joined(separator: "\n") == quoted)
        #expect(Licence.threeJS.paragraphs.count == 5 && Licence.threeJS.paragraphs[0] == "The MIT License")
    }
}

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

    private func binder(_ opened: Float) -> Picture.Collection.Binder {
        let model = Pose(position: [0, Viewport.middle, 0], rotation: [0, opened > 0 ? 0 : .pi / 2, 0], scale: 0.4).matrix
        return .init(model: model, colour: 0x2060FF, spine: .spine(name: "Set", symbol: nil, isOn: true), cover: .cover(name: "Set", logo: nil, symbol: nil), opened: opened)
    }
    private func picture(of binder: Picture.Collection.Binder) -> Picture {
        var p = picture([]), far = matrix_identity_float4x4
        far.columns.3.z = -8
        p.collection = .init(bookcase: .init(model: far, size: [20, 30], boards: [-3], tall: 8, pitch: 2))
        p.collection?.binders = [binder]
        return p
    }

    @Test func aBinderCoversTheBookcase() throws {
        let wood = middle(try draw(picture(of: binder(0)))), open = middle(try draw(picture(of: binder(1))))
        #expect(wood != open && open[0] > open[2], "its cover is blue")
    }

    @Test func aPageFadesInAndHidesTheCardThatIsOut() throws {
        func sheet(_ hex: UInt32) -> Art {
            .page(Sheet((0 ..< 9).map { .init(number: "\($0)", name: "Card", mark: nil, card: .init(picture: nil, mask: nil, colour: hex, isNew: false)) }))
        }
        func drawn(_ ready: Float, out: Set<Int> = []) throws -> [Int] {
            var open = binder(1)
            // Its middle pocket is in the middle of the screen.
            open.model.columns.3.x = -BinderSize.pocket(4).x * 0.4
            open.pages = [.init(curve: .init(root: 0, tip: 0), lift: 0, cast: .zero, art: sheet(0xFF3030), ready: ready, out: out, showsFront: true, showsBack: false)]
            return middle(try draw(picture(of: open)))
        }
        #expect(try renderer.textures.paint(sheet(0xFF3030), from: [:]))
        let there = try drawn(1), empty = try drawn(1, out: [4]), before = try drawn(0)
        #expect(there.max()! > 90 && empty.max()! < 60 && before.max()! < 60)
    }

    @Test func aPagePaintedWithoutAPictureIsThereButNotComplete() throws {
        let page = Art.page(Sheet([.init(number: "1", name: "Card", mark: .star, card: .init(picture: "/images/x", mask: "/masks/x", colour: 0xFF3030, isNew: true))]))
        #expect(try !renderer.textures.paint(page, from: [:]))
        #expect(!renderer.textures.has(page) && renderer.textures.page(page) != nil)
        renderer.textures.forget([page])
        #expect(renderer.textures.page(page) == nil)
    }

    @Test func aSketchIsOnlyForWhatIsNotThereYet() throws {
        let spine = Art.spine(name: "Base Set", symbol: "/images/x", isOn: true), file = NSMutableData()
        let c = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let writer = try #require(CGImageDestinationCreateWithData(file, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(writer, try #require(c.makeImage()), nil)
        #expect(CGImageDestinationFinalize(writer))

        try renderer.textures.sketch(spine)
        #expect(renderer.textures.texture(for: spine) != nil && !renderer.textures.has(spine))
        #expect(try renderer.textures.paint(spine, from: [.image("/images/x"): file as Data]))
        try renderer.textures.sketch(spine)
        #expect(renderer.textures.has(spine))
        // One that was begun before the picture came may be done after it.
        #expect(try renderer.textures.paint(spine, from: [:]))
        #expect(renderer.textures.has(spine))
    }
}
