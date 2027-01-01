import CoreGraphics
import Drawing
import Foundation

/// What is printed on the binders, and their pages (web/src/collection/cover-art.ts and page-art.ts).
enum BinderArt {
    /// The gold of the letters on a binder, and that of its lines.
    private static let gilt: UInt32 = 0xFFE9A6, gold: UInt32 = 0xF2CC52

    /// parts has those of the server's pictures that could be had. Without them it does without.
    static func draw(_ art: Art, from parts: [Art: CGImage]) -> CGImage? {
        func part(_ path: String?) -> CGImage? { path.flatMap { parts[.image($0)] } }
        return switch art {
        case let .spine(name, symbol, isOn): spine(name, part(symbol), isOn: isOn)
        case let .cover(name, logo, symbol): cover(name, logo: part(logo), symbol: part(symbol))
        case .lining: lining()
        case .arrow: arrow()
        case .tick: tick()
        case let .page(sheet): page(sheet, parts)
        default: nil
        }
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect { CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2) }

    // MARK: The outside

    /// Light that runs across all of it. The stops are a place, a colour and how much there is of it.
    private static func shine(_ c: CGContext, to end: CGPoint, _ stops: [(CGFloat, UInt32, CGFloat)]) {
        let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { Paint.cg($1, $2) } as CFArray, locations: stops.map(\.0))!
        c.drawLinearGradient(shade, start: .zero, end: end, options: [])
    }

    /// The name runs down the spine, below the set's icon.
    private static func spine(_ name: String, _ symbol: CGImage?, isOn: Bool) -> CGImage? {
        let k: CGFloat = 40, w = CGFloat(BinderSize.spine) * k, h = CGFloat(BinderSize.coverH) * k
        return Paint.paint(Int(w), Int(h), isClear: true) { c in
            let x = w / 2, y = h * 0.125
            // A spine is a little round, and the lamp is above it.
            shine(c, to: CGPoint(x: w, y: 0), [(0, 0, 0.6), (0.16, 0, 0.133), (0.36, 0xFFFFFF, 0.133), (0.55, 0, 0), (0.84, 0, 0.2), (1, 0, 0.667)])
            shine(c, to: CGPoint(x: 0, y: h), [(0, 0xFFE9C4, 0.18), (0.3, 0, 0), (1, 0, 0.6)])
            // Two gilded lines, like those of a bound book.
            if isOn { for at in [0.235, 0.752] { Paint.fill(c, gold, CGRect(x: 0, y: h * at, width: w, height: 5)) } }
            if let symbol {
                let iw = CGFloat(symbol.width), ih = CGFloat(symbol.height), size = min(w * 0.7 / iw, w * 0.56 / ih)
                Paint.image(c, symbol, CGRect(x: x - iw * size / 2, y: y - ih * size / 2, width: iw * size, height: ih * size))
            } else if isOn { ball(c, x, y, w * 0.27) }

            let size: CGFloat = isOn ? 132 : 108
            c.translateBy(x: x, y: h * (isOn ? 0.493 : 0.5))
            c.rotate(by: .pi / 2)
            c.setFillColor(Paint.cg(isOn ? gilt : 0x262D34))
            Signs.write(c, name, .bold, size, x: 0, baseline: 6 + size * 0.345, most: h * (isOn ? 0.48 : 0.53))
        }
    }

    /// Base Set never had an icon, so its binder has a plain Poké Ball.
    private static func ball(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        let ink: UInt32 = 0x101820
        func dot(_ hex: UInt32, _ r: CGFloat) {
            c.setFillColor(Paint.cg(hex))
            c.fillEllipse(in: circle(x, y, r))
        }
        func half(_ hex: UInt32, from: CGFloat) {
            c.setFillColor(Paint.cg(hex))
            c.addArc(center: CGPoint(x: x, y: y), radius: r * 0.88, startAngle: from + 0.1, endAngle: from + .pi - 0.1, clockwise: false)
            c.fillPath()
        }
        dot(0xFFFFFF, r + 7)
        dot(ink, r)
        half(0xE2392F, from: .pi)
        half(0xFFFFFF, from: 0)
        dot(ink, r * 0.34)
        dot(0xFFFFFF, r * 0.21)
    }

    /// The front of the binder: the set's logo, or its icon and name in gold.
    private static func cover(_ name: String, logo: CGImage?, symbol: CGImage?) -> CGImage? {
        let k: CGFloat = 34, w = CGFloat(BinderSize.coverW) * k, h = CGFloat(BinderSize.coverH) * k
        return Paint.paint(Int(w), Int(h), isClear: true) { c in
            Paint.stroke(c, Paint.rounded(CGRect(x: 44, y: 44, width: w - 88, height: h - 88), 22), gold, 5)
            if let logo {
                let lw = w * 0.8, lh = lw * CGFloat(logo.height) / CGFloat(logo.width)
                c.setShadow(offset: CGSize(width: 0, height: -5), blur: 16, color: Paint.cg(0, 0.533))
                return Paint.image(c, logo, CGRect(x: (w - lw) / 2, y: h * 0.4 - lh / 2, width: lw, height: lh))
            }
            if let symbol {
                let sw = (w * 0.5).rounded(), sh = (sw * CGFloat(symbol.height) / CGFloat(symbol.width)).rounded()
                if let stamp = stamp(symbol, Int(sw), Int(sh)) { Paint.image(c, stamp, CGRect(x: (w - sw) / 2, y: h * 0.36 - sh / 2, width: sw, height: sh)) }
            }
            StandIn.write(c, name, gilt, x: w / 2, y: h * (symbol == nil ? 0.4 : 0.62), size: 130, width: w * 0.8)
        }
    }

    /// An icon in gold. The dark parts of it are the drawing, and it is so small that its edges need sharpening.
    private static func stamp(_ symbol: CGImage, _ w: Int, _ h: Int) -> CGImage? {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        c.interpolationQuality = .high
        c.draw(symbol, in: CGRect(x: 0, y: 0, width: w, height: h))
        let gold = [16, 8, 0].map { Float(gilt >> $0 & 255) }
        for i in 0 ..< w * h {
            let pixel = pixels + i * 4, sum = Float(pixel[0]) + Float(pixel[1]) + Float(pixel[2])
            // The colours are multiplied with the alpha already.
            let ink = clamp(((Float(pixel[3]) - sum / 3) / 255 - 0.5) * 5 + 0.5, 0, 1)
            for j in 0 ..< 3 { pixel[j] = UInt8(gold[j] * ink) }
            pixel[3] = UInt8(255 * ink)
        }
        return c.makeImage()
    }

    // MARK: The inside

    /// A darker lining with a pressed Poké Ball.
    private static func lining() -> CGImage? {
        let k: CGFloat = 24, w = CGFloat(BinderSize.coverW) * k, h = CGFloat(BinderSize.coverH) * k, side = CGFloat(BinderSize.side) * k, x = (w + side) / 2, y = h / 2, r = w * 0.2
        return Paint.paint(Int(w), Int(h), isClear: true) { c in
            // The outer edge is on the left, with room for an arrow.
            let edge = Paint.rounded(CGRect(x: side, y: 34, width: w - side - 16, height: h - 68), 14)
            c.setFillColor(Paint.cg(0x040810, 0.6))
            c.addPath(edge)
            c.fillPath()
            Paint.stroke(c, edge, 0xFFFFFF, 2, alpha: 0.11)
            let ball = CGMutablePath()
            ball.addEllipse(in: circle(x, y, r))
            ball.addEllipse(in: circle(x, y, r * 0.3))
            for side in [-1, 1] as [CGFloat] { ball.addLines(between: [CGPoint(x: x + side * r, y: y), CGPoint(x: x + side * r * 0.3, y: y)]) }
            // What is pressed in has a dark upper edge and a light lower one.
            for (by, hex, alpha) in [(2, 0xFFFFFF, 0.141), (-1, 0, 0.439)] as [(CGFloat, UInt32, CGFloat)] {
                c.saveGState()
                c.translateBy(x: 0, y: by)
                Paint.stroke(c, ball, hex, 7, alpha: alpha)
                c.restoreGState()
            }
        }
    }

    /// It is pressed into the cover, which makes it a darker shade of its colour.
    private static func arrow() -> CGImage? {
        Paint.paint(128, 128, isClear: true) { c in
            let arrow = CGMutablePath()
            arrow.addLines(between: [CGPoint(x: 46, y: 24), CGPoint(x: 84, y: 64), CGPoint(x: 46, y: 104)])
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.saveGState()
            c.translateBy(x: 0, y: 4)
            Paint.stroke(c, arrow, 0xFFFFFF, 17, alpha: 0.25)
            c.restoreGState()
            // Otherwise the light edge would shine through.
            c.setBlendMode(.clear)
            Paint.stroke(c, arrow, 0, 17)
            c.setBlendMode(.normal)
            Paint.stroke(c, arrow, 0x020614, 17, alpha: 0.6)
        }
    }

    /// The green tick over a complete binder.
    private static func tick() -> CGImage? {
        Paint.paint(128, 128, isClear: true) { c in
            let tick = CGPath.tick
            c.scaleBy(x: 128 / 24, y: 128 / 24)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            Paint.stroke(c, tick, 0x06180F, 7.4, alpha: 0.878)
            Paint.stroke(c, tick, 0x45E08A, 4)
        }
    }

    // MARK: The pages

    /// The width of a page's picture in pixels. The small pictures of cards are about as wide as they are drawn on it.
    private static let width: CGFloat = 1080
    private static let k = width / CGFloat(BinderSize.pageW), height = (width * CGFloat(BinderSize.pageH) / CGFloat(BinderSize.pageW)).rounded()
    private static let corner = CGFloat(Size.cardRadius) * k

    /// Where a card lies, in pixels.
    private static func place(_ i: Int) -> CGRect {
        let w = CGFloat(Size.cardW) * k, h = CGFloat(Size.cardH) * k, middle = BinderSize.pocket(i)
        return CGRect(x: CGFloat(middle.x - BinderSize.gutter) * k - w / 2, y: CGFloat(BinderSize.pageH / 2 - middle.y) * k - h / 2, width: w, height: h)
    }

    /// One picture, so that its nine cards cost no more to draw than one.
    private static func page(_ sheet: Sheet, _ parts: [Art: CGImage]) -> CGImage? {
        Paint.paint(Int(width), Int(height)) { c in
            // leaf_fragment has the same colour.
            Paint.fill(c, 0x171D25, CGRect(x: 0, y: 0, width: width, height: height))
            for y in BinderSize.holes {
                let hole = CGPath(ellipseIn: circle(CGFloat(BinderSize.strip) / 2 * k, CGFloat(BinderSize.pageH / 2 - y) * k, 0.42 * k), transform: nil)
                c.setFillColor(Paint.cg(0x05080B))
                c.addPath(hole)
                c.fillPath()
                Paint.stroke(c, hole, 0x3A4552, 0.09 * k)
            }
            for (i, pocket) in sheet.pockets.prefix(BinderSize.perPage).enumerated() {
                if let card = pocket.card { draw(c, pocket, card, card.picture.flatMap { parts[.image($0)] }, place(i)) } else { print(c, pocket, place(i)) }
            }
        }
    }

    /// Where the foil shows, if there is a holo on the page.
    static func foil(of sheet: Sheet, from parts: [Art: CGImage]) -> CGImage? {
        // Foil on a plain card would shine around a Pokémon that isn't there.
        let masks = sheet.pockets.prefix(BinderSize.perPage).enumerated().compactMap { i, pocket -> (CGImage, CGRect)? in
            guard let card = pocket.card, let picture = card.picture, parts[.image(picture)] != nil, let mask = card.mask.flatMap({ parts[.mask($0)] }) else { return nil }
            // Its numbers stay as they are.
            return (mask.colorSpace?.model == .rgb ? mask.copy(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? mask : mask, place(i))
        }
        guard !masks.isEmpty else { return nil }
        return Paint.paint(Int(width / 2), Int((height / 2).rounded())) { c in
            c.scaleBy(x: 0.5, y: 0.5)
            for (mask, place) in masks { Paint.image(c, mask, place) }
        }
    }

    private static func draw(_ c: CGContext, _ pocket: Sheet.Pocket, _ card: Sheet.Card, _ picture: CGImage?, _ place: CGRect) {
        let shape = Paint.rounded(place, corner)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: card.isNew ? 0 : -0.06 * k), blur: (card.isNew ? 0.5 : 0.22) * k, color: card.isNew ? Paint.cg(0xFFC94D) : Paint.cg(0, 0.8))
        c.setFillColor(Paint.cg(card.isNew ? 0xFFDF8A : 0))
        // More than once, because a single blurred shadow is faint right at the edge.
        for _ in 0 ..< (card.isNew ? 3 : 1) {
            c.addPath(shape)
            c.fillPath()
        }
        c.restoreGState()
        c.saveGState()
        c.addPath(shape)
        c.clip()
        if let picture { Paint.image(c, picture, place) } else {
            c.translateBy(x: place.minX, y: place.minY)
            c.scaleBy(x: place.width / 600, y: place.height / 825)
            StandIn.card(c, name: pocket.name, number: pocket.number, colour: card.colour)
        }
        c.restoreGState()
        if card.isNew { Paint.stroke(c, shape, 0xFFE9A8, 0.07 * k, alpha: 0.816) }
    }

    /// What the backing says about a card that isn't there.
    private static func print(_ c: CGContext, _ pocket: Sheet.Pocket, _ place: CGRect) {
        let w = place.width, h = place.height, ink: UInt32 = 0x8FA3B5, shape = Paint.rounded(CGRect(x: 0, y: 0, width: w, height: h), corner)
        c.saveGState()
        c.translateBy(x: place.minX, y: place.minY)
        c.setFillColor(Paint.cg(0x10151B))
        c.addPath(shape)
        c.fillPath()
        Paint.stroke(c, shape, ink, 2, alpha: 0.17)
        c.setAlpha(0.5)
        StandIn.write(c, pocket.name, ink, x: w / 2, y: h * 0.5, size: 36, width: w * 0.84)
        c.setFillColor(Paint.cg(ink))
        let number = Signs.Line(pocket.number, .semibold, 38)
        Signs.write(c, number, x: w * 0.09, baseline: h * 0.93)
        if let mark = pocket.mark {
            c.translateBy(x: w * 0.91 - 36, y: h * 0.93 - 32)
            c.scaleBy(x: 36 / 24, y: 36 / 24)
            c.addPath(mark.path)
            c.fillPath()
        }
        c.restoreGState()
    }
}

public extension CGPath {
    /// The outline of a tick in a square of 24, with y going down (web/src/collection/tick.ts).
    static var tick: CGPath {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 5, y: 12.5), CGPoint(x: 10, y: 17.5), CGPoint(x: 19.5, y: 6.5)])
        return path
    }
}
