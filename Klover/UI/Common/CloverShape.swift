import SwiftUI

// The four hearts of the app icon, as a shape: drawn on the icon's 1024 canvas and scaled to the rect it is given.
struct CloverShape: Shape {
    func path(in rect: CGRect) -> Path {
        var heart = Path()
        heart.move(to: .zero)
        heart.addCurve(to: CGPoint(x: -0.86, y: -1.02), control1: CGPoint(x: -0.22, y: -0.28), control2: CGPoint(x: -0.86, y: -0.52))
        heart.addCurve(to: CGPoint(x: -0.28, y: -1.62), control1: CGPoint(x: -0.86, y: -1.42), control2: CGPoint(x: -0.56, y: -1.62))
        heart.addCurve(to: CGPoint(x: 0, y: -1.40), control1: CGPoint(x: -0.12, y: -1.62), control2: CGPoint(x: 0, y: -1.52))
        heart.addCurve(to: CGPoint(x: 0.28, y: -1.62), control1: CGPoint(x: 0, y: -1.52), control2: CGPoint(x: 0.12, y: -1.62))
        heart.addCurve(to: CGPoint(x: 0.86, y: -1.02), control1: CGPoint(x: 0.56, y: -1.62), control2: CGPoint(x: 0.86, y: -1.42))
        heart.addCurve(to: .zero, control1: CGPoint(x: 0.86, y: -0.52), control2: CGPoint(x: 0.22, y: -0.28))
        heart.closeSubpath()
        let k = rect.width / 1024
        var out = Path()
        for angle in [0.0, 90, 180, 270] {
            let t = CGAffineTransform(translationX: rect.minX + 512 * k, y: rect.minY + 512 * k)
                .rotated(by: angle * .pi / 180).translatedBy(x: 0, y: -36 * k).scaledBy(x: 212 * k, y: 212 * k)
            out.addPath(heart, transform: t)
        }
        return out
    }
}

// A clover where a symbol goes (toolbars, empty states), filled with the colour the surrounding text has
struct CloverGlyph: View {
    var body: some View { CloverShape().frame(width: 24, height: 24).accessibilityHidden(true) }
}

// The app icon as the system draws it: Liquid Glass on iOS 26 and later (the clover is clear glass on the green), the flat
// picture before that, so the mark inside the app matches the icon on the Home Screen of the same phone.
struct AppIconMark: View {
    var size: CGFloat = 84

    var body: some View {
        Group {
            if #available(iOS 26, *) { GlassIconMark(size: size) } else { Image("IconMark").resizable().scaledToFit() }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.2237, style: .continuous))
        .accessibilityHidden(true)
    }
}

@available(iOS 26, *)
private struct GlassIconMark: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.25, green: 0.78, blue: 0.51), Color(red: 0.07, green: 0.58, blue: 0.33)], startPoint: .top, endPoint: .bottom)
            Color.clear
                .glassEffect(.regular.tint(.white.opacity(0.35)), in: CloverShape())
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.22), radius: size * 0.04, y: size * 0.03)
            // the bright edge glass icons have
            RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05), .white.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: max(size * 0.012, 0.8))
        }
    }
}
