import Game
import SwiftUI

/// For VoiceOver: what is drawn has no elements of its own.
struct UnseenButtons: View {
    let buttons: [Page.Button], focus: AccessibilityFocusState<Page.Button.Target?>.Binding, press: (Page.Button.Target) -> Void

    var body: some View {
        ForEach(buttons) { button in
            Color.clear
                .frame(width: button.size.cgSize.width, height: button.size.cgSize.height)
                .accessibilityElement()
                .accessibilityLabel(button.label)
                .accessibilityAddTraits(button.isOn ? .isButton : .isStaticText)
                .accessibilityAction { press(button.id) }
                .accessibilityFocused(focus, equals: button.id)
                .position(button.place.point)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// Keeps words readable on what is drawn.
    func drawnShadow() -> some View { shadow(color: .black, radius: 1.5, y: 1).shadow(color: .black.opacity(0.75), radius: 5) }
}

extension SIMD2<Float> {
    var point: CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
    var cgSize: CGSize { CGSize(width: CGFloat(x), height: CGFloat(y)) }
}
