import Foundation
import ImageIO
import Metal

/// The pack to open, as ios/scripts/art.ts saves it from the demo.
struct PackInfo: Decodable, Sendable {
    struct Card: Decodable, Sendable {
        var name: String, type: String, rarity: String
        var image: String, mask: String?
        var isNew: Bool, coins: Int
        var isHolo: Bool { mask != nil }
    }
    var tint: String, front: String, back: String, cardBack: String
    var cards: [Card]
}

/// The pack's pictures, all loaded.
struct Art {
    struct Card { var info: PackInfo.Card, art: MTLTexture, mask: MTLTexture? }
    var info: PackInfo
    var wrapper: WrapperArt, cardBack: MTLTexture, wrinkle: MTLTexture
    var cards: [Card]

    init(folder: URL, device: MTLDevice, queue: MTLCommandQueue) throws {
        let info = try JSONDecoder().decode(PackInfo.self, from: Data(contentsOf: folder.appendingPathComponent("pack.json")))
        guard let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { throw GameError("Metal gave no commands") }
        func load(_ name: String, isColour: Bool = true) throws -> MTLTexture {
            try Art.load(folder.appendingPathComponent(name), isColour: isColour, device: device, blit: blit)
        }
        self.info = info
        wrapper = WrapperArt(front: try load(info.front), back: try load(info.back))
        cardBack = try load(info.cardBack)
        wrinkle = try load("wrinkle.webp", isColour: false)
        cards = try info.cards.map { Card(info: $0, art: try load($0.image), mask: try $0.mask.map { try load($0, isColour: false) }) }
        blit.endEncoding()
        commands.commit()
    }

    private static func load(_ url: URL, isColour: Bool, device: MTLDevice, blit: MTLBlitCommandEncoder) throws -> MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw GameError("\(url.lastPathComponent) can’t be read") }
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        // In the image's own colour space, so that nothing converts the numbers of a mask or a normal map.
        let space = isColour ? CGColorSpace(name: CGColorSpace.sRGB)! : (image.colorSpace?.model == .rgb ? image.colorSpace! : CGColorSpaceCreateDeviceRGB())
        try pixels.withUnsafeMutableBytes { p in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw GameError("\(url.lastPathComponent) can’t be drawn") }
            c.setBlendMode(.copy)
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: isColour ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else { throw GameError("Metal gave no texture") }
        t.label = url.lastPathComponent
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
        blit.generateMipmaps(for: t)
        return t
    }
}
