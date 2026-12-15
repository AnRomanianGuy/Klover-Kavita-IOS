import SwiftUI

// The fold of a book where its two pages meet: each page darkens towards it, a fine line marks it, and the edges of the pages show the
// thickness of the book, as the Android app draws it.
struct BookSpine: View {
    let color: Color
    var edges = true

    // a page with light text on it is a dark one, where the fold shows as a glow and not as a shadow
    private var shade: Color {
        var brightness: CGFloat = 0
        UIColor(color).getHue(nil, saturation: nil, brightness: &brightness, alpha: nil)
        return brightness > 0.6 ? .white : .black
    }
    private var strength: Double { shade == .white ? 0.14 : 0.34 }

    var body: some View {
        GeometryReader { g in
            let spine: CGFloat = 56
            let x = g.size.width / 2
            let h = g.size.height
            ZStack {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: shade.opacity(strength * 0.3), location: 0.55), .init(color: shade.opacity(strength), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: spine).position(x: x - spine / 2, y: h / 2)
                LinearGradient(stops: [.init(color: shade.opacity(strength), location: 0), .init(color: shade.opacity(strength * 0.3), location: 0.45), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: spine).position(x: x + spine / 2, y: h / 2)
                Rectangle().fill(color.opacity(0.35)).frame(width: 0.8).position(x: x, y: h / 2)
                if edges {
                    // the stack of pages at the left and right edges: four fine lines, fading in
                    ForEach(0..<4, id: \.self) { i in
                        let inset = 1.5 + CGFloat(i) * 2.4
                        let line = color.opacity(0.42 - Double(i) * 0.09)
                        Rectangle().fill(line).frame(width: 0.7).position(x: inset, y: h / 2)
                        Rectangle().fill(line).frame(width: 0.7).position(x: g.size.width - inset, y: h / 2)
                    }
                }
            }
        }
    }
}
