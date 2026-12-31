import Foundation
import simd

/// A frame described by numbers alone (ios/compare/stills.json), which web/probe draws with the web game's modules.
struct Still: Decodable {
    struct Pack: Decodable { var rotation: SIMD3<Float>, tear: Float, strip: Bool?, layered: Bool?, mouth: SIMD3<Float>? }
    struct Card: Decodable { var index: Int, rotation: SIMD3<Float>, bend: Float?, dim: Float? }
    var name: String
    var pack: Pack?, card: Card?, inside: Float?
    var light: SIMD2<Float>?, environment: SIMD3<Float>?, burst: SIMD3<Float>?, tint: SIMD3<Float>?
    var time: Float?, dark: Float?, flash: Float?

    func picture(_ art: Art, view: Viewport) -> Picture {
        var p = Picture()
        p.eye.z = view.distance
        p.time = time ?? 3
        p.light = light ?? .zero
        p.environment = environment ?? .zero
        p.backdrop = .init(tint: tint ?? [0.18, 0.42, 0.36], dark: dark ?? 0, flash: flash ?? 0)
        if let pack {
            let pose = Pose(position: [0, 0.35, 0], rotation: pack.rotation)
            p.pack = .init(pose: pose, tear: pack.tear, strip: pack.strip ?? true ? Pose() : nil, isLayered: pack.layered ?? false,
                           mouth: pack.mouth.map { .init(from: $0.x, to: $0.y, strength: $0.z) })
            if let inside {
                p.cards = art.cards.enumerated().map { i, card in
                    let at = SIMD3(0, -0.45 + inside, (5 - Float(i)) * Size.cardT * 0.5).turned(by: pack.rotation)
                    return .init(pose: Pose(position: at + [0, 0.35, 0], rotation: pack.rotation + [0, .pi, 0], scale: 0.97), art: card.art, mask: card.mask)
                }
            }
        }
        if let card {
            p.cards = [.init(pose: Pose(position: [0, 0.35, 0], rotation: card.rotation), bend: card.bend ?? 0, dim: card.dim ?? 1, art: art.cards[card.index].art, mask: art.cards[card.index].mask)]
        }
        if let burst { p.burst = .init(t: burst.x, charge: burst.y, strength: burst.z, colour: Colours.gold) }
        return p
    }
}
