import Drawing

enum Colours {
    static let celadon: UInt32 = 0x2F6A5C
    static let neutral = display(celadon), gold = SIMD3<Float>(1, 0.8, 0.42)

    private static let types: [String: UInt32] = [
        "Fire": 0xC4532A, "Water": 0x2F7FC4, "Grass": 0x4C9A3C, "Lightning": 0xB8922A, "Psychic": 0x8A4FB8,
        "Fighting": 0xA8643C, "Colorless": 0x8A8F94, "Trainer": 0x6F7F8C, "Energy": 0x6F7F8C,
    ]
    static func type(_ name: String) -> UInt32 { types[name] ?? celadon }
    /// The light around a card of this type.
    static func light(_ type: String) -> SIMD3<Float> { display(self.type(type)) }

    /// Reads a colour such as #2f6a5c.
    static func parse(_ hex: String) -> UInt32 { hex.hasPrefix("#") ? UInt32(hex.dropFirst(), radix: 16) ?? celadon : celadon }

    static func plain(_ card: CardInfo) -> Art { .plainCard(name: card.name, number: card.number, colour: type(card.type)) }
}
