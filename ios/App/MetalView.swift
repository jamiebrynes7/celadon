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

final class MetalView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }
    /// Pixels per point, as in the web game. More cost much and show little.
    private static let sharpness: CGFloat = 2

    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    /// Frames in a second while nothing moves but the dust.
    private static let restingRate: Float = 30

    private let stage: Stage
    private var link: CADisplayLink?, finger: UITouch?
    /// What the layer holds is from when the tab was last seen, or nothing yet.
    private var isStale = true
    var isPaused = false {
        didSet {
            link?.isPaused = isPaused
            if isPaused { isStale = true } else if isStale { setNeedsLayout() }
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

    /// The display link holds on to this view until then.
    func stop() {
        link?.invalidate()
        link = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stop()
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.isPaused = isPaused
        link.add(to: .main, forMode: .common)
        self.link = link
        setPace(isResting: false)
        isStale = true
        setNeedsLayout()
    }

    /// The tab shows with its first picture. The display link would only bring that some frames later, and it would flash dark.
    override func layoutSubviews() {
        super.layoutSubviews()
        if isStale, !isPaused { draw(at: CACurrentMediaTime(), isFirst: true) }
    }

    /// A display of 120 Hz takes much of the battery, and the tab may be open for long.
    private func setPace(isResting: Bool) {
        guard let link, let window else { return }
        let most = Float(window.screen.maximumFramesPerSecond)
        let pace = isResting ? CAFrameRateRange(minimum: 20, maximum: MetalView.restingRate, preferred: MetalView.restingRate) : CAFrameRateRange(minimum: min(80, most), maximum: most, preferred: most)
        if link.preferredFrameRateRange != pace { link.preferredFrameRateRange = pace }
    }

    @objc private func frame(_ link: CADisplayLink) { draw(at: link.targetTimestamp, isFirst: false) }

    private func draw(at time: CFTimeInterval, isFirst: Bool) {
        let size = bounds.size
        guard let window, size.width > 0, size.height > 0 else { return }
        let scale = min(MetalView.sharpness, window.screen.nativeScale)
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        if metal.drawableSize != pixels {
            metal.contentsScale = scale
            metal.drawableSize = pixels
        }
        // Its own insets have the tabs too, and the window's only what the phone covers.
        let covered = safeAreaInsets
        let view = Viewport(width: Float(size.width), height: Float(size.height), top: Float(covered.top), bottom: Float(covered.bottom))
        stage.draw(on: metal, view: view, at: time, homeBar: Float(window.safeAreaInsets.bottom), isFirst: isFirst)
        isStale = false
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
