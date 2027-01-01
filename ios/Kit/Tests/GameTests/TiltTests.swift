import Drawing
import Foundation
@testable import Game
import simd
import Testing

@MainActor struct TiltSwitchTests {
    private static func makeGame() -> GameModel {
        var time = 0.0
        return GameModel(
            server: FakeServer(), arrivals: Arrivals(seen: []) { _ in },
            phone: .init(load: { _ in [] }, sketch: { _ in }, drop: { _ in }, forget: { _ in }, feel: { _ in }, announce: { _ in }, now: { time }, wait: {
                time += $0
                await Task.yield()
            }), view: Viewport(bottom: 83), seed: 1, isCalm: true
        )
    }

    /// Turns the phone from side to side for a second, and returns the furthest that the light went along.
    private func sway(_ game: GameModel, from start: Double) async -> Float {
        var most: Float = 0
        for i in 0 ..< 60 {
            let time = start + Double(i) / 60, a = Float(0.5 * sin(time * 5))
            game.tilt(gravity: [sin(a), -0.7 * cos(a), -0.7 * cos(a)], at: time)
            game.step(1 / 60)
            most = max(most, abs(game.picture.environment.y))
            await Task.yield()
        }
        return most
    }
    /// Until what leaned is straight again.
    private func settle(_ game: GameModel) { for _ in 0 ..< 120 { game.step(1 / 60) } }

    @Test(arguments: [false, true]) func offNothingFollowsThePhone(isInAnOpening: Bool) async {
        let game = Self.makeGame()
        await game.refresh()
        settle(game)
        if isInAnOpening {
            game.press(.pile("base1"))
            for _ in 0 ..< 1200 where !game.isOpening {
                game.step(1 / 60)
                for _ in 0 ..< 3 { await Task.yield() }
            }
            #expect(game.isOpening)
        }
        #expect(await sway(game, from: 1) > 0.1)
        game.isTilting = false
        settle(game)
        #expect(await sway(game, from: 4) < 0.001)
        game.isTilting = true
        #expect(await sway(game, from: 8) > 0.1)
    }

    @Test func offAFingerStillTurnsThings() async {
        let game = Self.makeGame()
        await game.refresh()
        game.isTilting = false
        settle(game)
        func packs() -> [simd_float4x4] { game.picture.packs.map(\.model) }
        let before = packs()
        game.down(Touch(x: 20, y: 200, t: 0))
        game.move(Touch(x: 160, y: 200, t: 0.2))
        for _ in 0 ..< 30 { game.step(1 / 60) }
        #expect(!before.isEmpty && packs() != before)
    }
}
