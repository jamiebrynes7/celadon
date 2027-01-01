import SwiftUI

/// Celadon's colours, as in web/src/style.css.
extension ShapeStyle where Self == Color {
    static var night: Color { Color(hex: "#0b1218") }
    /// Behind buttons and rows.
    static var band: Color { Color(hex: "#1b2731") }
    static var ink: Color { Color(hex: "#eef2ea") }
    static var celadon: Color { Color(hex: "#2f6a5c") }
    static var gold: Color { Color(hex: "#f4cf3a") }
}

extension Color {
    /// Such as #2f6a5c. Anything else is black.
    init(hex: String) {
        let c = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double(c >> 16 & 0xFF) / 255, green: Double(c >> 8 & 0xFF) / 255, blue: Double(c & 0xFF) / 255)
    }
}

extension Font {
    enum GillWeight: String { case regular = "GillSans", semibold = "GillSans-SemiBold", bold = "GillSans-Bold" }
    /// The web game's typeface, which every iPhone has.
    static func gill(_ size: CGFloat, _ weight: GillWeight = .regular) -> Font { .custom(weight.rawValue, size: size, relativeTo: .body) }
}
