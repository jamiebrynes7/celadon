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

    static func stroke(_ c: CGContext, _ path: CGPath, _ hex: UInt32, _ width: CGFloat, alpha: CGFloat = 1) {
        c.setStrokeColor(cg(hex, alpha))
        c.setLineWidth(width)
        c.addPath(path)
        c.strokePath()
    }

    static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil) }

    /// Draws an image the right way up, where y goes down.
    static func image(_ c: CGContext, _ image: CGImage, _ rect: CGRect) {
        c.saveGState()
        c.translateBy(x: rect.minX, y: rect.maxY)
        c.scaleBy(x: 1, y: -1)
        c.draw(image, in: CGRect(origin: .zero, size: rect.size))
        c.restoreGState()
    }

    /// Paints with y going down, as on the web. Where a clear one isn't painted it can be seen through.
    static func paint(_ width: Int, _ height: Int, isClear: Bool = false, _ draw: (CGContext) -> Void) -> CGImage? {
        let alpha = isClear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
        guard let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(height))
        c.scaleBy(x: 1, y: -1)
        c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        draw(c)
        return c.makeImage()
    }
}
