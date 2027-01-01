import Accelerate
import CoreGraphics
import Drawing
import Foundation
import ImageIO
import Metal
import Synchronization

/// The pictures that are on the GPU. They can be made on any thread, so that a frame never waits for one.
public final class Textures: Sendable {
    /// Metal's textures may be used from any thread, and nothing writes to these once they are kept.
    private struct Kept: @unchecked Sendable {
        let texture: MTLTexture
        /// Where the foil of the cards on a page shows.
        var foil: MTLTexture?
        /// It was painted without a picture that couldn't be had.
        var isPartial = false
    }
    enum Kind {
        case colour, clear
        /// It holds numbers rather than colours. Of grey there is only one for each pixel.
        case numbers, grey
    }

    private let device: MTLDevice, queue: MTLCommandQueue
    private let kept = Mutex<[Art: Kept]>([:])

    init(device: MTLDevice, queue: MTLCommandQueue) {
        self.device = device
        self.queue = queue
    }

    /// Makes room for the pictures of the next pack.
    public func drop(allBut wanted: Set<Art>) {
        kept.withLock { $0 = $0.filter { wanted.contains($0.key) } }
    }

    /// Makes room, where the rest is still needed.
    public func forget(_ arts: Set<Art>) {
        kept.withLock { kept in for art in arts { kept[art] = nil } }
    }

    /// Whether it is there, and lacks nothing.
    public func has(_ art: Art) -> Bool { kept.withLock { $0[art].map { !$0.isPartial } ?? false } }

    /// Takes the file of a picture. Throws if it isn't one.
    public func keep(_ file: Data, as art: Art) throws {
        var kind = Kind.colour
        if case .mask = art { kind = .numbers }
        let made = Kept(texture: try make(Textures.read(file), kind))
        kept.withLock { $0[art] = made }
    }

    private static func read(_ file: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RenderingError("a picture can’t be read") }
        return image
    }

    /// Paints what is made from the server's pictures, of which these are the files that could be had. Returns false if it lacks
    /// one. It is kept all the same, unless a complete one is there, until it is painted again.
    public func paint(_ art: Art, from files: [Art: Data]) throws -> Bool {
        let parts = files.compactMapValues { try? Textures.read($0) }, isPartial = parts.count < art.parts.count
        guard let image = BinderArt.draw(art, from: parts) else { throw RenderingError("a picture can’t be painted") }
        var kind = Kind.clear, foil: MTLTexture?
        if case let .page(sheet) = art {
            kind = .colour
            foil = try BinderArt.foil(of: sheet, from: parts).map { try make($0, .grey) }
        }
        let made = Kept(texture: try make(image, kind), foil: foil, isPartial: isPartial)
        return kept.withLock {
            // A complete one may have been painted meanwhile.
            if isPartial, $0[art]?.isPartial == false { return true }
            $0[art] = made
            return !isPartial
        }
    }

    /// Paints what is made from the server's pictures without them, if it isn't there yet, to have something to show until they come.
    public func sketch(_ art: Art) throws {
        guard art.isPaintedAhead, kept.withLock({ $0[art] == nil }) else { return }
        _ = try paint(art, from: [:])
    }

    /// Draws what isn't a picture of the server ahead of its use. Otherwise it is drawn when it is first asked for.
    public func draw(_ art: Art) { _ = texture(for: art) }

    func texture(for art: Art) -> MTLTexture? {
        if let there = kept.withLock({ $0[art] }) { return there.texture }
        guard !art.isPaintedAhead else { return nil }
        let clear = BinderArt.draw(art, from: [:])
        guard let image = clear ?? StandIn.draw(art) ?? Signs.draw(art), let texture = try? make(image, clear == nil ? .colour : .clear) else { return nil }
        let made = Kept(texture: texture)
        kept.withLock { $0[art] = made }
        return texture
    }

    /// A page's picture, and where its foil shows if a holo is on it.
    func page(_ art: Art) -> (map: MTLTexture, foil: MTLTexture?)? { kept.withLock { $0[art] }.map { ($0.texture, $0.foil) } }

    func make(_ image: CGImage, _ kind: Kind) throws -> MTLTexture {
        let w = image.width, h = image.height, isColour = kind == .colour || kind == .clear
        // In the image's own colour space, so that nothing converts the numbers of a mask or a normal map.
        let space = isColour ? CGColorSpace(name: CGColorSpace.sRGB)! : (image.colorSpace?.model == .rgb ? image.colorSpace! : CGColorSpaceCreateDeviceRGB())
        let alpha = kind == .clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: alpha.rawValue), let pixels = c.data else { throw RenderingError("a picture can’t be drawn") }
        c.setBlendMode(.copy)
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        switch kind {
        case .colour, .numbers: return try upload(pixels, w, h, isColour ? .rgba8Unorm_srgb : .rgba8Unorm, bytes: 4)
        case .clear:
            // The colour of what is half there may not be darker for it, as it is blended by its alpha later.
            var all = vImage_Buffer(data: pixels, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
            vImageUnpremultiplyData_RGBA8888(&all, &all, vImage_Flags(kvImageNoFlags))
            return try upload(pixels, w, h, .rgba8Unorm_srgb, bytes: 4)
        case .grey:
            let all = pixels.assumingMemoryBound(to: UInt8.self)
            for i in 0 ..< w * h { all[i] = all[i * 4] }
            return try upload(pixels, w, h, .r8Unorm, bytes: 1)
        }
    }

    func upload(_ pixels: UnsafeRawPointer, _ w: Int, _ h: Int, _ format: MTLPixelFormat, bytes: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { throw RenderingError("Metal gave no texture") }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * bytes)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        return texture
    }
}
