import CoreGraphics
import Drawing

public extension RarityMark {
    /// Its outline in a square of 24, with y going down (web/src/collection/rarity.ts).
    var path: CGPath {
        let path = CGMutablePath()
        func line(_ points: [(CGFloat, CGFloat)]) {
            path.addLines(between: points.map { CGPoint(x: $0, y: $1) })
            path.closeSubpath()
        }
        func star(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            line((0 ..< 10).map { i in
                let a = CGFloat(i) * .pi / 5, d = i % 2 == 0 ? r : r * 0.42
                return (x + sin(a) * d, y - cos(a) * d)
            })
        }
        switch self {
        case .circle: path.addEllipse(in: CGRect(x: 3.5, y: 3.5, width: 17, height: 17))
        case .diamond: line([(12, 1.5), (22.5, 12), (12, 22.5), (1.5, 12)])
        case .star: star(12, 12.8, 10)
        case .shiny:
            star(10, 14, 9)
            // A four-pointed glint.
            let middle = CGPoint(x: 20, y: 5), r: CGFloat = 4.4
            path.move(to: CGPoint(x: 20, y: 5 - r))
            for (x, y) in [(20 + r, 5), (20, 5 + r), (20 - r, 5), (20, 5 - r)] { path.addQuadCurve(to: CGPoint(x: x, y: y), control: middle) }
            path.closeSubpath()
        case .bolt: line([(13.8, 1.5), (4.5, 13.6), (10.4, 13.6), (8.8, 22.5), (19.5, 9.6), (13.2, 9.6)])
        }
        return path
    }
}
