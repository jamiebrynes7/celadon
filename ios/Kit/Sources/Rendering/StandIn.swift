import CoreGraphics
import CoreText
import Drawing
import Foundation

/// Drawings for pictures that aren't there (web/src/gl/plain.ts).
enum StandIn {
    static func draw(_ art: Art) -> CGImage? {
        switch art {
        case let .plainCard(name, number, colour): Paint.paint(600, 825) { card($0, name: name, number: number, colour: colour) }
        case let .plainWrapper(set, name, colour, isBack): Paint.paint(640, 1060) { c in
                let shade = CGGradient(colorsSpace: nil, colors: [Paint.cg(colour), Paint.cg(0x141A2C)] as CFArray, locations: nil)!
                c.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 640, y: 1060), options: [])
                guard !isBack else { return }
                write(c, set, 0xF4CF3A, x: 320, y: 430, size: 110, width: 560)
                write(c, name, 0xFFFFFF, x: 320, y: 620, size: 56, width: 560)
            }
        case .plainBack: Paint.paint(600, 825) { c in
                Paint.fill(c, 0x1D3F7A, CGRect(x: 0, y: 0, width: 600, height: 825))
                Paint.fill(c, 0x2F6A5C, CGRect(x: 34, y: 34, width: 532, height: 757))
                c.setStrokeColor(Paint.cg(0xFFFFFF, 0.25))
                c.setLineWidth(14)
                c.strokeEllipse(in: CGRect(x: 150, y: 262, width: 300, height: 300))
            }
        default: nil
        }
    }

    /// Fills 600 by 825.
    static func card(_ c: CGContext, name: String, number: String, colour: UInt32) {
        Paint.fill(c, 0xE9CF5A, CGRect(x: 0, y: 0, width: 600, height: 825))
        Paint.fill(c, colour, CGRect(x: 30, y: 30, width: 540, height: 765))
        Paint.fill(c, 0xFFFFFF, CGRect(x: 66, y: 250, width: 468, height: 325), alpha: 0.9)
        write(c, name, 0x1C2430, x: 300, y: 385, size: 60, width: 430)
        write(c, number, 0x1C2430, x: 300, y: 520, size: 44, width: 430)
    }

    /// Writes text centred on (x, y), in as many lines as it takes. A word that is too long is made smaller.
    static func write(_ c: CGContext, _ text: String, _ hex: UInt32, x: CGFloat, y: CGFloat, size: CGFloat, width: CGFloat) {
        let font = CTFontCreateWithName("GillSans-SemiBold" as CFString, size, nil)
        func line(_ text: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): Paint.cg(hex),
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
            c.translateBy(x: x - wide * squeeze / 2, y: middle + size * 0.345)
            c.scaleBy(x: squeeze, y: 1)
            c.textPosition = .zero
            CTLineDraw(line, c)
            c.restoreGState()
        }
    }
}
