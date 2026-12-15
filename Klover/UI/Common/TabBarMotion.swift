import SwiftUI

// What the tab bar does while a screen scrolls: scrolling down makes it a little smaller, scrolling up (or reaching the top)
// makes it whole again. Each main scroll view reports to TabBarState with tabBarScroll(); TabBarScale does the shrinking.
@MainActor
@Observable
final class TabBarState {
    private(set) var compact = false
    // held while the shrink slider in Settings is being dragged, so the result can be seen
    var previewing = false
    var shown: Bool { compact || previewing }
    // where the scroll was when it last changed direction
    private var anchor: CGFloat = 0
    private var last: CGFloat = 0

    func scrolled(to y: CGFloat) {
        last = y
        if y < 24 { anchor = y; set(false); return }
        if compact {
            anchor = max(anchor, y)
            if y < anchor - 14 { anchor = y; set(false) }
        } else {
            anchor = min(anchor, y)
            if y > anchor + 14 { anchor = y; set(true) }
        }
    }

    func reset() { anchor = 0; set(false) }

    // the bar was touched: whole again, and it takes a real scroll down to shrink it once more
    func touched() { anchor = last; set(false) }

    private func set(_ value: Bool) { if compact != value { compact = value } }
}

private struct TabBarScroll: ViewModifier {
    @Environment(TabBarState.self) private var bar: TabBarState?

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            // the rubber band at either end is not scrolling: it must not bring the bar back or send it away
            let top = geometry.contentOffset.y + geometry.contentInsets.top
            let end = geometry.contentSize.height - geometry.containerSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
            return min(max(top, 0), max(end, 0))
        } action: { _, y in
            bar?.scrolled(to: y)
        }
    }
}

extension View {
    // put on a screen's main vertical scroll view, so the tab bar follows it
    func tabBarScroll() -> some View { modifier(TabBarScroll()) }
}

// The system's own tab bar, made a little smaller while the screen scrolls down and whole again when it scrolls up. It stays at
// the bottom: the system's own "minimize" folds it into a single button at the left, which is turned off (tabBarNeverMinimizes).
//
// The system moves the bar itself while it is pressed, so the two must not fight: while a finger is on the bar it is whole, and
// while it is smaller the scale is put back if the system overwrites it.
@MainActor
enum TabBarScale {
    // called when a finger lands on the bar
    static var onTouch: (() -> Void)?

    private static var target: CGFloat = 1
    private static var touching = false
    private static var enforcing = false
    private static var watches: [ObjectIdentifier: NSKeyValueObservation] = [:]

    static func apply(compact wanted: Bool, shrink: Double, reduceMotion: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        // with no shrink set, the bar is left exactly as the system draws it
        let isCompact = wanted && shrink > 0
        if isCompact && touching { return }
        target = isCompact ? CGFloat(1 - min(max(shrink, 0), 0.4)) : 1
        for bar in tabBars() {
            prepare(bar)
            let end = transform(for: bar)
            let done = { (_: Bool) in if target == 1 { bar.transform = .identity } }
            // the labels fade out while it is smaller; the titles themselves are left alone, as changing them makes the system lay the bar out again
            let fade = isCompact ? 0.0 : 1.0
            // and the icons move to the middle of the space the labels leave. This is an offset on the button's layer: the system sets
            // the frames of the pictures again at every layout, which would undo a transform put on the picture itself
            let moves = icons(in: bar).compactMap { icon -> (CALayer, CGFloat)? in
                guard let button = icon.superview else { return nil }
                return (button.layer, button.bounds.height / 2 - icon.frame.midY)
            }
            UIView.animate(withDuration: reduceMotion ? 0.15 : 0.3, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                labels(in: bar).forEach { $0.alpha = fade }
                for (layer, dy) in moves { layer.sublayerTransform = isCompact ? CATransform3DMakeTranslation(0, dy, 0) : CATransform3DIdentity }
            }
            if reduceMotion {
                UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: { bar.transform = end }, completion: done)
            } else {
                // no overshoot: a bar that swells past its size is wider than the screen
                UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: { bar.transform = end }, completion: done)
            }
        }
    }

    // scaled about its bottom edge, so it settles lower rather than hovering
    private static func transform(for bar: UITabBar) -> CGAffineTransform {
        target == 1 ? .identity : CGAffineTransform(translationX: 0, y: bar.bounds.height * (1 - target) / 2).scaledBy(x: target, y: target)
    }

    static func install() { for bar in tabBars() { prepare(bar) } }

    private static func prepare(_ bar: UITabBar) {
        if !(bar.gestureRecognizers ?? []).contains(where: { $0.name == "klover.touch" }) {
            let touch = UILongPressGestureRecognizer(target: Touch.shared, action: #selector(Touch.changed(_:)))
            touch.name = "klover.touch"
            touch.minimumPressDuration = 0
            touch.cancelsTouchesInView = false
            touch.delegate = Touch.shared
            bar.addGestureRecognizer(touch)
        }
        let key = ObjectIdentifier(bar)
        if watches[key] == nil {
            watches[key] = bar.layer.observe(\.transform, options: [.new]) { [weak bar] _, _ in
                MainActor.assumeIsolated {
                    guard let bar, target < 1, !enforcing, abs(bar.transform.a - target) > 0.002 else { return }
                    enforcing = true
                    bar.transform = transform(for: bar)
                    enforcing = false
                }
            }
        }
    }

    @MainActor
    private final class Touch: NSObject, UIGestureRecognizerDelegate {
        static let shared = Touch()
        @objc func changed(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began: touching = true; TabBarScale.onTouch?()
            case .ended, .cancelled, .failed: touching = false
            default: break
            }
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    // the picture of each tab (the bar keeps two copies of its buttons, one for the selected tab)
    private static func icons(in bar: UITabBar) -> [UIImageView] {
        var found: [UIImageView] = []
        func walk(_ view: UIView) {
            if let icon = view as? UIImageView, let parent = icon.superview, NSStringFromClass(type(of: parent)).contains("TabButton") { found.append(icon) }
            view.subviews.forEach(walk)
        }
        walk(bar)
        return found
    }

    private static func labels(in bar: UITabBar) -> [UILabel] {
        var found: [UILabel] = []
        func walk(_ view: UIView) {
            if let label = view as? UILabel { found.append(label) }
            view.subviews.forEach(walk)
        }
        walk(bar)
        return found
    }

    private static func tabBars() -> [UITabBar] {
        var found: [UITabBar] = []
        func walk(_ view: UIView) {
            if let bar = view as? UITabBar { found.append(bar); return }
            view.subviews.forEach(walk)
        }
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows }.flatMap { $0 }.forEach(walk)
        return found
    }
}
