import CoreGraphics
import CoreText
import Drawing
import Foundation
import ImageIO
import Metal
import Synchronization

/// The pictures that are on the GPU. They can be made on any thread, so that a frame never waits for one.
public final class Textures: Sendable {
    /// Metal's textures may be used from any thread, and nothing writes to these once they are kept.
    private struct Kept: @unchecked Sendable { let texture: MTLTexture }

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

    public func has(_ art: Art) -> Bool { kept.withLock { $0[art] != nil } }

    /// Takes the file of a picture. Throws if it isn't one.
    public func keep(_ file: Data, as art: Art) throws {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RenderingError("a picture can’t be read") }
        var isColour = true
        if case .mask = art { isColour = false }
        let made = Kept(texture: try make(image, isColour: isColour))
        kept.withLock { $0[art] = made }
    }

    /// A stand-in is drawn when it is first asked for.
    func texture(for art: Art) -> MTLTexture? {
        if let there = kept.withLock({ $0[art] }) { return there.texture }
        guard let image = StandIn.draw(art), let texture = try? make(image, isColour: true) else { return nil }
        let made = Kept(texture: texture)
        kept.withLock { $0[art] = made }
        return texture
    }

    func make(_ image: CGImage, isColour: Bool) throws -> MTLTexture {
        let w = image.width, h = image.height
        // In the image's own colour space, so that nothing converts the numbers of a mask or a normal map.
        let space = isColour ? CGColorSpace(name: CGColorSpace.sRGB)! : (image.colorSpace?.model == .rgb ? image.colorSpace! : CGColorSpaceCreateDeviceRGB())
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let pixels = c.data else { throw RenderingError("a picture can’t be drawn") }
        c.setBlendMode(.copy)
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: isColour ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() else { throw RenderingError("Metal gave no texture") }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        return texture
    }
}

/// Drawings for pictures that aren't there (web/src/gl/plain.ts).
enum StandIn {
    static func draw(_ art: Art) -> CGImage? {
        switch art {
        case .image, .mask: nil
        case let .plainCard(name, number, colour): paint(600, 825) { c in
                fill(c, 0xE9CF5A, CGRect(x: 0, y: 0, width: 600, height: 825))
                fill(c, colour, CGRect(x: 30, y: 30, width: 540, height: 765))
                fill(c, 0xFFFFFF, CGRect(x: 66, y: 250, width: 468, height: 325), alpha: 0.9)
                write(c, name, 0x1C2430, x: 300, y: 385, size: 60, width: 430)
                write(c, number, 0x1C2430, x: 300, y: 520, size: 44, width: 430)
            }
        case let .plainWrapper(set, name, colour, isBack): paint(640, 1060) { c in
                let shade = CGGradient(colorsSpace: nil, colors: [cg(colour), cg(0x141A2C)] as CFArray, locations: nil)!
                c.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 640, y: 1060), options: [])
                guard !isBack else { return }
                write(c, set, 0xF4CF3A, x: 320, y: 430, size: 110, width: 560)
                write(c, name, 0xFFFFFF, x: 320, y: 620, size: 56, width: 560)
            }
        case .plainBack: paint(600, 825) { c in
                fill(c, 0x1D3F7A, CGRect(x: 0, y: 0, width: 600, height: 825))
                fill(c, 0x2F6A5C, CGRect(x: 34, y: 34, width: 532, height: 757))
                c.setStrokeColor(cg(0xFFFFFF, 0.25))
                c.setLineWidth(14)
                c.strokeEllipse(in: CGRect(x: 150, y: 262, width: 300, height: 300))
            }
        }
    }

    private static func cg(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func fill(_ c: CGContext, _ hex: UInt32, _ rect: CGRect, alpha: CGFloat = 1) {
        c.setFillColor(cg(hex, alpha))
        c.fill(rect)
    }

    /// Paints with y going down, as on the web.
    private static func paint(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1, y: -1)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        draw(c)
        return c.makeImage()
    }

    /// Writes text centred on (x, y), in as many lines as it takes. A word that is too long is made smaller.
    private static func write(_ c: CGContext, _ text: String, _ hex: UInt32, x: CGFloat, y: CGFloat, size: CGFloat, width: CGFloat) {
        let font = CTFontCreateWithName("GillSans-SemiBold" as CFString, size, nil)
        func line(_ text: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): cg(hex),
            ]))
        }
        func width_(_ line: CTLine) -> CGFloat { CTLineGetTypographicBounds(line, nil, nil, nil) }
        var lines: [String] = []
        for word in text.split(separator: " ").map(String.init) {
            if let last = lines.last, width_(line("\(last) \(word)")) <= width { lines[lines.count - 1] = "\(last) \(word)" } else { lines.append(word) }
        }
        for (i, text) in lines.enumerated() {
            let line = line(text), wide = width_(line), squeeze = min(1, width / wide)
            let middle = y + (CGFloat(i) - CGFloat(lines.count - 1) / 2) * size * 1.15
            c.saveGState()
            c.translateBy(x: x - wide * squeeze / 2, y: middle + size * 0.33)
            c.scaleBy(x: squeeze, y: 1)
            c.textPosition = .zero
            CTLineDraw(line, c)
            c.restoreGState()
        }
    }
}
