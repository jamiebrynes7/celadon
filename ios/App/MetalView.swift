import Drawing
import Game
import Rendering
import SwiftUI
import UIKit

/// The game's picture, and the finger on it. The tabs with one share the game, which goes on in the one that is seen.
struct GameView: View {
    let stage: Stage, isHidden: Bool

    var body: some View {
        ZStack {
            Color.night
            Canvas(stage: stage, isHidden: isHidden).accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }
}

private struct Canvas: UIViewRepresentable {
    let stage: Stage
    /// Nobody can see it, so nothing is drawn, and the game stands still.
    let isHidden: Bool
    func makeUIView(context _: Context) -> MetalView { MetalView(stage: stage) }
    func updateUIView(_ view: MetalView, context _: Context) { view.isPaused = isHidden }
    static func dismantleUIView(_ view: MetalView, coordinator _: ()) { view.stop() }
}

final class MetalView: UIView, CAMetalDisplayLinkDelegate {
    override static var layerClass: AnyClass { CAMetalLayer.self }
    /// Pixels per point, as in the web game. More cost much and show little.
    private static let sharpness: CGFloat = 2

    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    /// Frames in a second while nothing moves but the dust.
    private static let restingRate: Float = 30

    private let stage: Stage
    /// It hands out a drawable with every frame. A CADisplayLink would have the main thread wait for one: while the glass of the tab
    /// bar moves, iOS holds on to each for longer, and there are only three.
    /// There is none while nobody sees the tab, and until its first picture is there.
    private var link: CAMetalDisplayLink?
    private var finger: UITouch?
    var isPaused = false {
        didSet {
            if isPaused { stop() } else if link == nil { setNeedsLayout() }
        }
    }

    init(stage: Stage) {
        self.stage = stage
        super.init(frame: .zero)
        metal.device = stage.renderer.device
        metal.pixelFormat = Renderer.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        isMultipleTouchEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("not from a storyboard") }

    /// While there is a link, the layer gives no drawable to anything else, such as the first picture of the next time.
    func stop() {
        link?.invalidate()
        link = nil
    }

    private func start() {
        let link = CAMetalDisplayLink(metalLayer: metal)
        link.delegate = self
        link.add(to: .main, forMode: .common)
        self.link = link
        setPace(isResting: false)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stop()
        if window != nil { setNeedsLayout() }
    }

    /// The tab shows with its first picture. The display link would only bring that some frames later, and it would flash dark.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard link == nil, !isPaused, window != nil, !bounds.isEmpty else { return }
        fit()
        metal.presentsWithTransaction = true
        if let drawable = metal.nextDrawable() { draw(at: CACurrentMediaTime(), into: drawable, isFirst: true) }
        start()
    }

    /// A display of 120 Hz takes much of the battery, and the tab may be open for long.
    private func setPace(isResting: Bool) {
        guard let link, let window else { return }
        let most = Float(window.screen.maximumFramesPerSecond)
        let pace = isResting ? CAFrameRateRange(minimum: 20, maximum: MetalView.restingRate, preferred: MetalView.restingRate) : CAFrameRateRange(minimum: min(80, most), maximum: most, preferred: most)
        if link.preferredFrameRateRange != pace { link.preferredFrameRateRange = pace }
    }

    func metalDisplayLink(_: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        guard !bounds.isEmpty else { return }
        metal.presentsWithTransaction = false
        fit()
        draw(at: update.targetPresentationTimestamp, into: update.drawable, isFirst: false)
    }

    /// Gives the layer as many pixels as it has room for.
    private func fit() {
        guard let window else { return }
        let scale = min(MetalView.sharpness, window.screen.nativeScale)
        let pixels = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if metal.drawableSize != pixels {
            metal.contentsScale = scale
            metal.drawableSize = pixels
        }
    }

    private func draw(at time: CFTimeInterval, into drawable: CAMetalDrawable, isFirst: Bool) {
        guard let window else { return }
        let size = bounds.size
        // Its own insets have the tabs too, and the window's only what the phone covers.
        let covered = safeAreaInsets
        let view = Viewport(width: Float(size.width), height: Float(size.height), top: Float(covered.top), bottom: Float(covered.bottom))
        stage.draw(into: drawable, isFirst: isFirst, view: view, at: time, homeBar: Float(window.safeAreaInsets.bottom))
        setPace(isResting: stage.game.isResting)
    }

    private func point(_ t: UITouch) -> Touch {
        let p = t.location(in: self)
        return Touch(x: Float(p.x), y: Float(p.y), t: t.timestamp)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent?) {
        guard finger == nil, let t = touches.first else { return }
        finger = t
        setPace(isResting: false)
        stage.game.down(point(t))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        if let finger, touches.contains(finger) { stage.game.move(point(finger)) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent?) { end(touches, isCancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with _: UIEvent?) { end(touches, isCancelled: true) }
    private func end(_ touches: Set<UITouch>, isCancelled: Bool) {
        guard let finger, touches.contains(finger) else { return }
        stage.game.up(point(finger), isCancelled: isCancelled)
        self.finger = nil
    }
}
