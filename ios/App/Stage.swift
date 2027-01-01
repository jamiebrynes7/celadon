import Accessibility
import Client
import Drawing
import Game
import QuartzCore
import Rendering
import UIKit

/// Ties the game to the screen, the sensor and the player's hand. What happens in it, and when, is GameModel's.
final class Stage {
    let game: GameModel, renderer: Renderer
    /// It stands still, for a scene to have its picture taken.
    var isFrozen = false

    private let motion: MotionSensor, haptics: Haptics
    private var last: CFTimeInterval = 0
    /// The screen as it was last drawn.
    private(set) var view = Viewport()
    /// How much of the bottom the tabs cover while they are there.
    private var tabs: Float?

    /// seed decides how sparks fly and packs swing, and nothing else.
    init(server: RemoteServer, home: HomeInfo?, arrivals: Arrivals, lastPages: LastPages, pictures: Pictures, renderer: Renderer, motion: MotionSensor, haptics: Haptics, isTilting: Bool, seed: UInt64) {
        self.renderer = renderer
        self.motion = motion
        self.haptics = haptics
        let textures = renderer.textures
        game = GameModel(server: server, home: home, arrivals: arrivals, lastPages: lastPages, phone: .init(
            load: { await load($0, from: pictures, into: textures) },
            sketch: { await sketch($0, into: textures) },
            drop: { textures.drop(allBut: $0) },
            forget: { textures.forget($0) },
            feel: { haptics.play($0) },
            announce: { AccessibilityNotification.Announcement($0).post() },
            now: { Date.now.timeIntervalSinceReferenceDate },
            wait: { try? await Task.sleep(for: .seconds($0)) }
        ), seed: seed, isCalm: UIAccessibility.isReduceMotionEnabled)
        game.isTilting = isTilting
    }

    /// The player is about to play.
    func prepare() { haptics.prepare() }

    /// Runs for as long as the game follows the phone, until it is cancelled.
    func followHand() async {
        motion.start()
        defer { motion.stop() }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    /// The time is when the frame will be on screen. The first one of a tab shows along with it, for which the layer has to
    /// present with the transaction. The game doesn't move yet then, because the screens are still being put together.
    func draw(into drawable: CAMetalDrawable, isFirst: Bool, view: Viewport, at time: CFTimeInterval, homeBar: Float) {
        // After a pause it goes on where it was.
        let dt = min(max(time - last, 0), 0.05)
        last = time
        self.view = view
        // The tabs are away during an opening, and come back a moment after it. All is laid out for them all the same.
        if view.bottom > homeBar + 1 { tabs = view.bottom }
        if !game.isOpening, let tabs { self.view.bottom = tabs }
        game.resize(self.view)
        game.isCalm = UIAccessibility.isReduceMotionEnabled
        if !isFrozen, !isFirst {
            if let (gravity, time) = motion.latest { game.tilt(gravity: gravity, at: time) }
            game.step(dt)
        }
        #if DIRECTED
        let frame = ShownFrames.watch(drawable, isFirst: isFirst, isResting: game.isResting)
        #endif
        let commands: MTLCommandBuffer?
        if isFirst {
            commands = renderer.draw(game.picture, view: self.view, into: drawable.texture)
            commands?.waitUntilScheduled()
            drawable.present()
        } else { commands = renderer.draw(game.picture, view: self.view, into: drawable.texture, present: { $0.present(drawable) }) }
        #if DIRECTED
        frame.commands = commands
        #endif
    }
}

/// Hands pictures to the renderer, and has it draw the rest. Returns those that couldn't be had: the game goes on without them.
@concurrent private func load(_ arts: Set<Art>, from pictures: Pictures, into textures: Textures) async -> Set<Art> {
    await withTaskGroup(of: Art?.self) { group in
        for art in arts where !textures.has(art) {
            group.addTask {
                do {
                    if let path = art.path { try textures.keep(await pictures.file(path), as: art) } else if art.isPaintedAhead {
                        return try textures.paint(art, from: await files(of: art.parts, from: pictures)) ? nil : art
                    } else { textures.draw(art) }
                    return nil
                } catch { return art }
            }
        }
        return await group.reduce(into: []) { missing, art in if let art { missing.insert(art) } }
    }
}

/// Paints them without the server's pictures. What can't be painted is tried again along with those.
@concurrent private func sketch(_ arts: Set<Art>, into textures: Textures) async {
    await withTaskGroup { group in for art in arts { group.addTask { try? textures.sketch(art) } } }
}

/// The files of those pictures that could be had.
@concurrent private func files(of arts: Set<Art>, from pictures: Pictures) async -> [Art: Data] {
    await withTaskGroup(of: (Art, Data?).self) { group in
        for art in arts { if let path = art.path { group.addTask { (art, try? await pictures.file(path)) } } }
        return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
    }
}
