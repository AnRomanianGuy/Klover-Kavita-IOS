import SwiftUI

// A made-up cover: a gradient picked by the title (same title, same colours), two slowly turning scalloped shapes and a
// little book. Still on tiny thumbnails and with Reduced motion; Calm turns slower.
struct PlaceholderCover: View {
    let title: String?
    var mark = true
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let hash = abs((title ?? "").unicodeScalars.reduce(5381) { ($0 &* 33) &+ Int($1.value) })
        let hues: [Double] = [settings.v.accentHue / 360, (settings.v.accentHue + 40).truncatingRemainder(dividingBy: 360) / 360, (settings.v.accentHue + 200).truncatingRemainder(dividingBy: 360) / 360]
        let hue = settings.v.accent == .custom ? hues[hash % 3] : accentHue(hash)
        let container = Color(hue: hue, saturation: scheme == .dark ? 0.35 : 0.28, brightness: scheme == .dark ? 0.38 : 0.92)
        let on = Color(hue: hue, saturation: 0.6, brightness: scheme == .dark ? 0.95 : 0.28)
        GeometryReader { geo in
            let width = geo.size.width
            let moving = !reduceMotion && settings.v.motionStyle != .reduced && width >= 56
            ZStack {
                LinearGradient(colors: [container, container.opacity(0.72)], startPoint: .top, endPoint: .bottom)
                TurningScallop(points: 9, depth: 0.12, color: UIColor(on.opacity(0.10)), start: Double(hash % 360) + 14,
                               seconds: settings.v.motionStyle == .calm ? 90 : 55, moving: moving, reverse: false)
                    .frame(width: width * 0.95, height: width * 0.95)
                    .offset(x: width * 0.28, y: -width * 0.22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                if width >= 96 {
                    TurningScallop(points: 6, depth: 0.12, color: UIColor(on.opacity(0.07)), start: 0, seconds: 70, moving: moving, reverse: true)
                        .frame(width: width * 0.62, height: width * 0.62)
                        .offset(x: -width * 0.2, y: width * 0.24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                if mark { label(width: width, on: on) }
            }
            .clipped()
        }
    }

    @ViewBuilder
    private func label(width: CGFloat, on: Color) -> some View {
        let roomForText = width >= 96 && !(title ?? "").isEmpty
        VStack(spacing: 6) {
            if !roomForText, let short = title, (1...4).contains(short.count), width >= 28 {
                Text(short).font(.system(size: width * (short.count > 2 ? 0.3 : 0.45), weight: .bold)).minimumScaleFactor(0.5).lineLimit(1).foregroundStyle(on)
            } else if !roomForText, let initial = title?.first(where: { $0.isLetter || $0.isNumber }), width >= 28 {
                Text(String(initial).uppercased()).font(.system(size: width * 0.5, weight: .bold)).foregroundStyle(on)
            } else {
                Image(systemName: "book.closed").font(.system(size: max(width * 0.22, 12))).foregroundStyle(on)
                if roomForText {
                    Text(title ?? "").font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                        .lineLimit(4).foregroundStyle(on)
                }
            }
        }
        .padding(.horizontal, roomForText ? 12 : 4)
    }

    private func accentHue(_ hash: Int) -> Double {
        let base = settings.tint
        var h: CGFloat = 0
        UIColor(base).getHue(&h, saturation: nil, brightness: nil, alpha: nil)
        return (Double(h) + Double(hash % 3) * 0.08).truncatingRemainder(dividingBy: 1)
    }
}

// A scalloped shape that turns slowly. The turning is a Core Animation on the layer: it runs on the GPU, costs nothing per
// frame, and never goes through SwiftUI's animation system (an endless SwiftUI animation inside a context menu preview or a
// transition keeps the main thread spinning).
private struct TurningScallop: UIViewRepresentable {
    let points: Int
    let depth: CGFloat
    let color: UIColor
    let start: Double
    let seconds: Double
    let moving: Bool
    let reverse: Bool

    func makeUIView(context: Context) -> ScallopView { ScallopView() }

    func updateUIView(_ v: ScallopView, context: Context) {
        v.configure(points: points, depth: depth, color: color, start: start, seconds: seconds, moving: moving, reverse: reverse)
    }
}

private final class ScallopView: UIView {
    private let shape = CAShapeLayer()
    private var points = 0, depth: CGFloat = 0
    private var moving = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.addSublayer(shape)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(points: Int, depth: CGFloat, color: UIColor, start: Double, seconds: Double, moving: Bool, reverse: Bool) {
        shape.fillColor = color.cgColor
        if self.points != points || self.depth != depth { self.points = points; self.depth = depth; setNeedsLayout() }
        layer.transform = CATransform3DMakeRotation(CGFloat(start * .pi / 180), 0, 0, 1)
        if moving != self.moving || layer.animation(forKey: "turn") == nil && moving {
            self.moving = moving
            layer.removeAnimation(forKey: "turn")
            if moving {
                let a = CABasicAnimation(keyPath: "transform.rotation.z")
                a.fromValue = start * .pi / 180
                a.toValue = start * .pi / 180 + (reverse ? -2 : 2) * .pi
                a.duration = seconds
                a.repeatCount = .infinity
                a.isRemovedOnCompletion = false
                layer.add(a, forKey: "turn")
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.frame = bounds
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let r = min(bounds.width, bounds.height) / 2
        let path = UIBezierPath()
        let steps = 120
        for i in 0...steps {
            let t = Double(i) / Double(steps) * 2 * .pi
            let rr = r * (1 - depth + depth * CGFloat(cos(Double(points) * t)))
            let pt = CGPoint(x: c.x + CGFloat(cos(t)) * rr, y: c.y + CGFloat(sin(t)) * rr)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.close()
        shape.path = path.cgPath
    }
}
