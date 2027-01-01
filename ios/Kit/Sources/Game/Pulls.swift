import Drawing
import Foundation

extension OwnedCard {
    /// How often it was pulled, and when first (web/src/collection/pulls.ts).
    var pulls: String {
        let date = OwnedCard.day(firstOn)
        return count == 1 ? "Pulled on \(date)" : "Pulled \(count) times, first on \(date)"
    }

    /// A day such as 2026-12-01 in words. Anything else stays as it is.
    private static func day(_ text: String) -> String {
        guard let date = try? Date(text, strategy: .iso8601.year().month().day()) else { return text }
        return date.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: .gmt).day().month(.wide).year())
    }
}

extension Rarity {
    /// What is printed for it. One that this version doesn't know has none.
    var mark: RarityMark? {
        switch rawValue {
        case "Common": .circle
        case "Uncommon": .diamond
        case "Rare": .star
        case "Rare Holo", "Rare Secret", "Rare Shining": .shiny
        case "Basic Energy": .bolt
        default: nil
        }
    }
}
