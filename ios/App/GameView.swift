import SwiftUI
import UIKit

struct GameView: UIViewRepresentable {
    let game: GameModel
    func makeUIView(context _: Context) -> MetalView { MetalView(game: game) }
    func updateUIView(_: MetalView, context _: Context) {}
}

final class MetalView: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    private let game: GameModel
    private var link: CADisplayLink?, finger: UITouch?

    init(game: GameModel) {
        self.game = game
        super.init(frame: .zero)
        metal.device = game.device
        metal.pixelFormat = Renderer.format
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metal.framebufferOnly = true
        isMultipleTouchEnabled = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("not from a storyboard") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard let window else { return }
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        let most = Float(window.screen.maximumFramesPerSecond)
        game.maximum = window.screen.maximumFramesPerSecond
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, most), maximum: most, preferred: most)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func frame(_ link: CADisplayLink) {
        let size = bounds.size, scale = min(CGFloat(game.sharpness), window?.screen.nativeScale ?? 2)
        guard size.width > 0, size.height > 0 else { return }
        let pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        if metal.drawableSize != pixels {
            metal.contentsScale = scale
            metal.drawableSize = pixels
        }
        game.draw(on: metal, size: size, at: link.targetTimestamp)
    }

    private func point(_ t: UITouch) -> Press.Point {
        let p = t.location(in: self)
        return .init(x: Float(p.x), y: Float(p.y), t: t.timestamp)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with _: UIEvent?) {
        guard finger == nil, let t = touches.first else { return }
        finger = t
        game.down(point(t))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with _: UIEvent?) {
        if let finger, touches.contains(finger) { game.move(point(finger)) }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent?) { end(touches, isCancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with _: UIEvent?) { end(touches, isCancelled: true) }
    private func end(_ touches: Set<UITouch>, isCancelled: Bool) {
        guard let finger, touches.contains(finger) else { return }
        game.up(point(finger), isCancelled: isCancelled)
        self.finger = nil
    }
}
