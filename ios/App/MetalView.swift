import Drawing
import Game
import Rendering
import SwiftUI
import UIKit

/// The game's picture, and the finger on it.
struct GameView: UIViewRepresentable {
    let opening: OpeningModel
    func makeUIView(context _: Context) -> MetalView { MetalView(opening: opening) }
    func updateUIView(_: MetalView, context _: Context) {}
    static func dismantleUIView(_ view: MetalView, coordinator _: ()) { view.stop() }
}

final class MetalView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }
    /// Pixels per point, as in the web game. More cost much and show little.
    private static let sharpness: CGFloat = 2

    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    private let opening: OpeningModel
    private var link: CADisplayLink?, finger: UITouch?

    init(opening: OpeningModel) {
        self.opening = opening
        super.init(frame: .zero)
        metal.device = opening.renderer.device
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
        guard let window else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        let most = Float(window.screen.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, most), maximum: most, preferred: most)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frame(_ link: CADisplayLink) {
        let size = bounds.size
        guard let window, size.width > 0, size.height > 0 else { return }
        let scale = min(MetalView.sharpness, window.screen.nativeScale)
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        if metal.drawableSize != pixels {
            metal.contentsScale = scale
            metal.drawableSize = pixels
        }
        let covered = window.safeAreaInsets
        opening.draw(on: metal, view: Viewport(width: Float(size.width), height: Float(size.height), top: Float(covered.top), bottom: Float(covered.bottom)), at: link.targetTimestamp)
    }

    private func point(_ t: UITouch) -> Touch {
        let p = t.location(in: self)
        return Touch(x: Float(p.x), y: Float(p.y), t: t.timestamp)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent?) {
        guard finger == nil, let t = touches.first else { return }
        finger = t
        opening.down(point(t))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        if let finger, touches.contains(finger) { opening.move(point(finger)) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent?) { end(touches, isCancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with _: UIEvent?) { end(touches, isCancelled: true) }
    private func end(_ touches: Set<UITouch>, isCancelled: Bool) {
        guard let finger, touches.contains(finger) else { return }
        opening.up(point(finger), isCancelled: isCancelled)
        self.finger = nil
    }
}
