import SwiftUI

// A dip and a spring back when the posture of a foldable changes, so the layout moving reads as the screen adapting and not as a jump.
// Nothing on first appearance; with Reduce Motion it is only a short fade.
private struct FoldSettle: ViewModifier {
    let posture: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppSettings.self) private var settings
    @State private var progress = 1.0

    func body(content: Content) -> some View {
        let reduced = reduceMotion || settings.v.motionStyle == .reduced
        content
            .opacity(0.35 + 0.65 * progress)
            .scaleEffect(reduced ? 1 : 0.94 + 0.06 * progress)
            .onChange(of: posture) {
                var instant = Transaction(animation: nil)
                instant.disablesAnimations = true
                withTransaction(instant) { progress = 0 }
                withAnimation(reduced ? .easeOut(duration: 0.18) : .spring(duration: 0.6, bounce: 0.28)) { progress = 1 }
            }
    }
}

extension View {
    func foldSettle(_ posture: Bool) -> some View { modifier(FoldSettle(posture: posture)) }
}
