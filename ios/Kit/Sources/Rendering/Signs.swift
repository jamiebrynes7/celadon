import CoreGraphics
import CoreText
import Drawing
import Foundation

/// The store's price tags and hangers (drawTag in web/src/store/rack.ts, and hanger.ts). Shaders.metal cuts them to shape.
enum Signs {
    static func draw(_ art: Art) -> CGImage? {
        switch art {
        case let .tag(set, label): tag(set, label)
        case let .hangerFront(colour): front(colours(colour))
        case let .hangerBack(before, progress): back(before, progress)
        default: nil
        }
    }

    private enum Weight: String { case regular = "GillSans", bold = "GillSans-Bold", heavy = "GillSans-UltraBold" }

    /// A line of text as an outline, whose start is at 0 on its baseline, with y going up.
    private struct Line {
        let path = CGMutablePath(), width: CGFloat
        /// Around all that is inked.
        var ink: CGRect { path.boundingBoxOfPath }

        init(_ text: String, _ weight: Weight, _ size: CGFloat) {
            let font = CTFontCreateWithName(weight.rawValue as CFString, size, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            width = CTLineGetTypographicBounds(line, nil, nil, nil)
            for run in CTLineGetGlyphRuns(line) as! [CTRun] {
                let count = CTRunGetGlyphCount(run), all = CFRange(location: 0, length: count)
                var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, all, &glyphs)
                CTRunGetPositions(run, all, &places)
                // A letter that Gill Sans lacks comes from another font.
                let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
                for (glyph, place) in zip(glyphs, places) {
                    if let outline = CTFontCreatePathForGlyph(used, glyph, nil) { path.addPath(outline, transform: .init(translationX: place.x, y: place.y)) }
                }
            }
        }
    }

    /// Writes with the line's start at x, in the colour that is set. outline is how wide a line there is around the letters, in the colour for that.
    private static func write(_ c: CGContext, _ line: Line, x: CGFloat, baseline: CGFloat, squeeze: CGFloat = 1, outline: CGFloat = 0) {
        c.saveGState()
        c.translateBy(x: x, y: baseline)
        c.scaleBy(x: squeeze, y: -1)
        if outline > 0 {
            c.setLineWidth(outline)
            c.setLineJoin(.round)
            c.addPath(line.path)
            c.strokePath()
        }
        c.addPath(line.path)
        c.fillPath()
        c.restoreGState()
    }

    /// Writes around x, and narrower if it would be wider than most.
    private static func write(_ c: CGContext, _ text: String, _ weight: Weight, _ size: CGFloat, x: CGFloat, baseline: CGFloat, most: CGFloat = .infinity, outline: CGFloat = 0) {
        let line = Line(text, weight, size), squeeze = min(1, most / line.width)
        write(c, line, x: x - line.width * squeeze / 2, baseline: baseline, squeeze: squeeze, outline: outline)
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect { CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2) }

    // MARK: Price tags

    private static func tag(_ set: String, _ label: TagLabel) -> CGImage? {
        let w: CGFloat = 590, h: CGFloat = 235, isOn = label != .coming
        return Paint.paint(Int(w), Int(h)) { c in
            // Its edge is white.
            Paint.fill(c, 0xFFFFFF, CGRect(x: 0, y: 0, width: w, height: h))
            c.setFillColor(Paint.cg(isOn ? 0xFBF8EE : 0x9FB0AA))
            c.addPath(CGPath(roundedRect: CGRect(x: 8.5, y: 8.5, width: w - 17, height: h - 17), cornerWidth: 13.5, cornerHeight: 13.5, transform: nil))
            c.fillPath()
            c.setFillColor(Paint.cg(isOn ? 0x17332C : 0x22342F))
            write(c, set, .bold, isOn ? 74 : 72, x: w / 2, baseline: isOn ? 88 : h / 2 + 25, most: w - 60)
            guard isOn else { return }
            Paint.fill(c, 0x17332C, CGRect(x: 40, y: 112, width: w - 80, height: 3), alpha: 0.133)
            switch label {
            case let .price(coins):
                c.setFillColor(Paint.cg(0x17332C))
                prices(c, coins, x: w / 2, baseline: 197)
            case .gift:
                c.setFillColor(Paint.cg(0xBF3A30))
                write(c, "Gift", .bold, 84, x: w / 2, baseline: 197)
            case .coming: break
            }
        }
    }

    /// Writes "ticket 1 or coin 60" around x. The gaps are between what is inked, because a 1 has more air around it than a 6.
    private static func prices(_ c: CGContext, _ price: Int, x: CGFloat, baseline: CGFloat) {
        let size: CGFloat = 80, byIcon: CGFloat = 20, byOr: CGFloat = 38
        // An icon's picture has an empty edge, 1 of its 24 units wide.
        let edge = size / 24, icon = size - 2 * edge
        let one = Line("1", .bold, 84), or = Line("or", .regular, 54), coins = Line("\(price)", .bold, 84), middle = baseline - coins.ink.maxY / 2
        var at = x - (2 * (icon + byIcon + byOr) + one.ink.width + or.ink.width + coins.ink.width) / 2
        func write(_ line: Line, gap: CGFloat) {
            Signs.write(c, line, x: at - line.ink.minX, baseline: baseline)
            at += line.ink.width + gap
        }
        func stamp(_ icon_: (CGContext) -> Void) {
            c.saveGState()
            c.translateBy(x: at - edge, y: middle - size / 2)
            c.scaleBy(x: size / 24, y: size / 24)
            icon_(c)
            c.restoreGState()
            at += icon + byIcon
        }
        stamp(ticket)
        write(one, gap: byOr)
        write(or, gap: byOr)
        stamp(coin)
        write(coins, gap: 0)
    }

    // The icons of web/src/store/icons.ts, 24 by 24.

    private static func coin(_ c: CGContext) {
        c.setLineWidth(1)
        for (r, fill, edge) in [(11, 0xE2B32C, 0xFFF0A8), (7.8, 0x2F7A68, 0x8A6410)] as [(CGFloat, UInt32, UInt32)] {
            c.setFillColor(Paint.cg(fill))
            c.setStrokeColor(Paint.cg(edge))
            c.addEllipse(in: circle(12, 12, r))
            c.drawPath(using: .fillStroke)
        }
        glint(c, 12, 12, 0xFFE98A, [(0.7, 4, 2.4, 5.7, 6.4, 6.4), (-4, 0.7, -5.7, 2.4, -6.4, 6.4), (-0.7, -4, -2.4, -5.7, -6.4, -6.4), (4, -0.7, 5.7, -2.4, 6.4, -6.4)])
    }

    private static func ticket(_ c: CGContext) {
        let shape = CGMutablePath(), right = CGFloat.pi / 2
        // Its corners are round, and either side has a bite.
        shape.addArc(center: CGPoint(x: 21.5, y: 6.5), radius: 1.5, startAngle: -right, endAngle: 0, clockwise: false)
        shape.addArc(center: CGPoint(x: 23, y: 12), radius: 2.5, startAngle: -right, endAngle: right, clockwise: true)
        shape.addArc(center: CGPoint(x: 21.5, y: 17.5), radius: 1.5, startAngle: 0, endAngle: right, clockwise: false)
        shape.addArc(center: CGPoint(x: 2.5, y: 17.5), radius: 1.5, startAngle: right, endAngle: 2 * right, clockwise: false)
        shape.addArc(center: CGPoint(x: 1, y: 12), radius: 2.5, startAngle: right, endAngle: -right, clockwise: true)
        shape.addArc(center: CGPoint(x: 2.5, y: 6.5), radius: 1.5, startAngle: 2 * right, endAngle: 3 * right, clockwise: false)
        shape.closeSubpath()
        c.setLineWidth(1)
        c.setFillColor(Paint.cg(0xCF3F36))
        c.setStrokeColor(Paint.cg(0xFFD0B8))
        c.addPath(shape)
        c.drawPath(using: .fillStroke)
        for y in [6.6, 11, 15.4] { Paint.fill(c, 0xFFE3D0, CGRect(x: 16.6, y: y, width: 1.1, height: 2)) }
        glint(c, 9.6, 12, 0xFFEEB0, [(0.5, 3, 1.7, 4.1, 4.6, 4.6), (-2.9, 0.5, -4.1, 1.6, -4.6, 4.6), (-0.5, -3, -1.7, -4.1, -4.6, -4.6), (2.9, -0.5, 4.1, -1.6, 4.6, -4.6)])
    }

    /// A star of four curves, which each say how far their two handles and their end are from where they start, at its top.
    private static func glint(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ hex: UInt32, _ curves: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)]) {
        var at = CGPoint(x: x, y: y - curves[0].5)
        c.move(to: at)
        for (ax, ay, bx, by, x, y) in curves {
            let end = CGPoint(x: at.x + x, y: at.y + y)
            c.addCurve(to: end, control1: CGPoint(x: at.x + ax, y: at.y + ay), control2: CGPoint(x: at.x + bx, y: at.y + by))
            at = end
        }
        c.setFillColor(Paint.cg(hex))
        c.fillPath()
    }

    // MARK: Hangers

    private static let w: CGFloat = 513, h: CGFloat = 684
    /// The colour of each, and that of its rays.
    private static func colours(_ colour: HangerColour) -> (plain: UInt32, ray: UInt32) {
        switch colour {
        case .red: (0xD8473B, 0xE8695A)
        case .yellow: (0xE0A526, 0xF0C04E)
        case .blue: (0x2F7FB4, 0x4F9FD0)
        case .purple: (0x7A55A8, 0x9674C2)
        }
    }

    /// Bare cardboard, with what opens the set printed on it in one colour.
    private static func back(_ before: String, _ progress: CardsSeen?) -> CGImage? {
        Paint.paint(Int(w), Int(h)) { c in
            let x = w / 2
            Paint.fill(c, 0xC3A67D, CGRect(x: 0, y: 0, width: w, height: h))
            for y in stride(from: 0, to: h, by: 14) { Paint.fill(c, 0xB7996F, CGRect(x: 0, y: y, width: w, height: 3)) }
            c.setFillColor(Paint.cg(0x43301C))
            guard let progress else {
                write(c, "after", .regular, 58, x: x, baseline: h * 0.47, most: w - 70)
                return write(c, before, .bold, 78, x: x, baseline: h * 0.6, most: w - 70)
            }
            write(c, before, .bold, 78, x: x, baseline: h * 0.36, most: w - 70)
            // The marks that these cards have for their rarity: a circle on commons and a diamond on uncommons.
            let y = h * 0.47
            c.fillEllipse(in: circle(x - 30, y, 17))
            c.addLines(between: [CGPoint(x: x + 30, y: y - 23), CGPoint(x: x + 53, y: y), CGPoint(x: x + 30, y: y + 23), CGPoint(x: x + 7, y: y)])
            c.fillPath()
            write(c, "\(progress.seen) of \(progress.needed)", .bold, 124, x: x, baseline: h * 0.68, most: w - 70)
        }
    }

    private static func front(_ colour: (plain: UInt32, ray: UInt32)) -> CGImage? {
        Paint.paint(Int(w), Int(h)) { c in
            let x = w / 2, y = h * 0.44, r = w * 0.27
            Paint.fill(c, 0xFBF6E6, CGRect(x: 0, y: 0, width: w, height: h))
            c.saveGState()
            c.addPath(CGPath(roundedRect: CGRect(x: 20, y: 20, width: w - 40, height: h - 40), cornerWidth: 26, cornerHeight: 26, transform: nil))
            c.clip()
            Paint.fill(c, colour.plain, CGRect(x: 0, y: 0, width: w, height: h))
            c.setFillColor(Paint.cg(colour.ray))
            for i in 0 ..< 12 {
                c.move(to: CGPoint(x: x, y: y))
                c.addArc(center: CGPoint(x: x, y: y), radius: h, startAngle: CGFloat(i) * .pi / 6, endAngle: (CGFloat(i) + 0.5) * .pi / 6, clockwise: false)
                c.fillPath()
            }
            c.restoreGState()
            sleepingBall(c, x, y, r)
            c.setFillColor(Paint.cg(0xFBF6E6))
            c.setStrokeColor(Paint.cg(ink))
            for (text, part) in [("Coming", 0.79), ("soon!", 0.925)] {
                c.saveGState()
                c.translateBy(x: x, y: h * part)
                c.rotate(by: -0.05)
                write(c, text, .heavy, 112, x: 0, baseline: 0, most: w - 70, outline: 112 * 0.2)
                c.restoreGState()
            }
        }
    }

    private static let ink: UInt32 = 0x1B2A33

    /// A Poké Ball that has nodded off while it waits.
    private static func sleepingBall(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: -0.16)
        c.setStrokeColor(Paint.cg(ink))
        c.setLineWidth(11)
        c.setFillColor(Paint.cg(0xFDFDFB))
        c.fillEllipse(in: circle(0, 0, r))
        c.setFillColor(Paint.cg(0xE4473C))
        c.addArc(center: .zero, radius: r, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
        c.fillPath()
        c.strokeEllipse(in: circle(0, 0, r))
        c.strokeLineSegments(between: [CGPoint(x: -r, y: 0), CGPoint(x: r, y: 0)])
        c.setFillColor(Paint.cg(0xFDFDFB))
        c.addEllipse(in: circle(0, 0, r * 0.2))
        c.drawPath(using: .fillStroke)
        // Closed eyes and a small smile.
        c.setLineWidth(9)
        c.setLineCap(.round)
        for (ex, ey, from, to, size) in [(-0.48, 0.26, 0.15, 0.85, 0.17), (0.48, 0.26, 0.15, 0.85, 0.17), (0, 0.42, 0.2, 0.8, 0.14)] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
            c.addArc(center: CGPoint(x: ex * r, y: ey * r), radius: r * size, startAngle: from * .pi, endAngle: to * .pi, clockwise: false)
            c.strokePath()
        }
        c.restoreGState()
        c.setFillColor(Paint.cg(0xFBF6E6))
        c.setStrokeColor(Paint.cg(ink))
        for (dx, dy, size) in [(0.82, -0.72, 56), (1.12, -1.02, 74)] as [(CGFloat, CGFloat, CGFloat)] {
            // It starts there, unlike the other words.
            write(c, Line("z", .heavy, size), x: x + r * dx, baseline: y + r * dy, outline: 9)
        }
    }
}
