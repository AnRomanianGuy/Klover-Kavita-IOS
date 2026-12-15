import SwiftUI

private struct ActiveEventKey: EnvironmentKey { static let defaultValue: ActiveEvent? = nil }

extension EnvironmentValues {
    var activeEvent: ActiveEvent? {
        get { self[ActiveEventKey.self] }
        set { self[ActiveEventKey.self] = newValue }
    }
}

// How an event looks: the colours of a profile's ring, and what drifts over the screen. Drawn over the app and never in the
// way of a touch. Calm with Reduced motion: the pieces stand still.
extension SeasonalEvent {
    var ring: [Color] {
        switch self {
        case .halloween: [.orange, .purple, .orange]
        case .stPatricks: [.green, .white, .orange, .green]
        case .christmas: [.red, .white, .green, .red]
        case .christmasNewYear: [.yellow, .white, .blue, .yellow]
        }
    }
}

struct SeasonalDecor: View {
    let event: SeasonalEvent
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let still = reduceMotion || settings.v.motionStyle == .reduced
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            Canvas { context, size in
                let t = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
                draw(&context, size, t)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        switch event {
        case .christmas, .christmasNewYear:
            let flake = ctx.resolve(Image(systemName: event == .christmas ? "snowflake" : "sparkle"))
            for i in 0..<26 {
                let seed = Double(i) * 12.9898
                let speed = 22 + (seed.truncatingRemainder(dividingBy: 17)) * 2
                let x = (sin(seed) * 0.5 + 0.5) * size.width + sin(t * 0.6 + seed) * 18
                let y = ((t * speed + seed * 53).truncatingRemainder(dividingBy: size.height + 40)) - 20
                let s = 8 + CGFloat(i % 5) * 3
                var c = ctx
                c.opacity = 0.55
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(t * 0.4 + seed))
                let colour: Color = event == .christmas ? .white : [Color.yellow, .white, .pink, .cyan][i % 4]
                c.draw(flake, in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
                _ = colour
            }
        case .stPatricks:
            for i in 0..<14 {
                let seed = Double(i) * 7.31
                let x = (sin(seed) * 0.5 + 0.5) * size.width + sin(t * 0.5 + seed) * 22
                let y = ((t * (18 + Double(i % 5) * 3) + seed * 41).truncatingRemainder(dividingBy: size.height + 60)) - 30
                var c = ctx
                c.opacity = 0.45
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(t * 0.3 + seed))
                let s: CGFloat = 16 + CGFloat(i % 4) * 4
                for k in 0..<3 {
                    let a = Double(k) * 2 * .pi / 3 - .pi / 2
                    c.fill(Path(ellipseIn: CGRect(x: cos(a) * s * 0.3 - s * 0.28, y: sin(a) * s * 0.3 - s * 0.28, width: s * 0.56, height: s * 0.56)), with: .color(.green))
                }
            }
        case .halloween:
            for i in 0..<5 {
                let seed = Double(i) * 3.7
                let progress = ((t * (0.04 + Double(i) * 0.008) + seed).truncatingRemainder(dividingBy: 1))
                let x = progress * (size.width + 80) - 40
                let y = size.height * (0.12 + 0.1 * Double(i)) + sin(t * 2 + seed) * 14
                var c = ctx
                c.opacity = 0.6
                c.translateBy(x: x, y: y)
                let flap = 0.6 + 0.4 * sin(t * 9 + seed)
                var bat = Path()
                bat.move(to: .zero)
                bat.addQuadCurve(to: CGPoint(x: -22, y: -4 * flap), control: CGPoint(x: -11, y: -16 * flap))
                bat.addQuadCurve(to: CGPoint(x: -12, y: 4), control: CGPoint(x: -16, y: 0))
                bat.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: -6, y: 2))
                bat.addQuadCurve(to: CGPoint(x: 12, y: 4), control: CGPoint(x: 6, y: 2))
                bat.addQuadCurve(to: CGPoint(x: 22, y: -4 * flap), control: CGPoint(x: 16, y: 0))
                bat.addQuadCurve(to: .zero, control: CGPoint(x: 11, y: -16 * flap))
                c.fill(bat, with: .color(.black))
            }
        }
    }
}

// the ring a profile wears while its event is on
extension View {
    func eventRing(_ profile: SavedProfile, event: ActiveEvent?, size: CGFloat) -> some View {
        overlay {
            if let event, profile.seasonal == event.id {
                ProfileShapeView(index: profile.shape).stroke(AngularGradient(colors: event.event.ring, center: .center), lineWidth: max(size * 0.07, 2)).padding(-size * 0.04)
            }
        }
    }
}
