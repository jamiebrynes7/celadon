import CoreGraphics
import Foundation

/// What drawings are made with. Colours are such as 0x2f6a5c.
enum Paint {
    static func cg(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    static func fill(_ c: CGContext, _ hex: UInt32, _ rect: CGRect, alpha: CGFloat = 1) {
        c.setFillColor(cg(hex, alpha))
        c.fill(rect)
    }

    /// Paints with y going down, as on the web.
    static func paint(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1, y: -1)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        draw(c)
        return c.makeImage()
    }
}
