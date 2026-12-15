import SwiftUI

// The finishing touches that make the app feel made with care: the placeholders that shimmer while a shelf loads, and the readers' opening screen.

extension View {
    func shimmering() -> some View { modifier(Shimmer()) }
}

// a soft light that passes over a placeholder, one sweep for the whole group
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.7) / 1.7
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, .white.opacity(0.32), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.55)
                            .offset(x: (t * 1.9 - 0.45) * g.size.width)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }
}

// How the reader's controls appear and leave: from their own edge, out of focus and a touch smaller, then sharp and in place
struct ChromeReveal: ViewModifier {
    let edge: Edge
    let hidden: Bool

    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .blur(radius: hidden ? 8 : 0)
            .scaleEffect(hidden ? 0.96 : 1, anchor: edge == .top ? .top : .bottom)
            .offset(y: hidden ? (edge == .top ? -18 : 18) : 0)
    }
}

extension AnyTransition {
    static func chrome(_ edge: Edge, delay: Double = 0) -> AnyTransition {
        AnyTransition.modifier(active: ChromeReveal(edge: edge, hidden: true), identity: ChromeReveal(edge: edge, hidden: false))
            .animation(.spring(duration: 0.45, bounce: 0.1).delay(delay))
    }
}

// the grid of series, drawn empty while the real one loads
struct SkeletonGrid: View {
    @Environment(AppSettings.self) private var settings
    var count = 12

    var body: some View {
        LazyVGrid(columns: settings.gridColumns, spacing: settings.v.gridSpacing.points + 6) {
            ForEach(0..<count, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: settings.coverRadius, style: .continuous).fill(Color(.secondarySystemFill))
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(.secondarySystemFill)).frame(height: 12).padding(.trailing, 24)
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(.tertiarySystemFill)).frame(width: 52, height: 10)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .shimmering()
        .accessibilityHidden(true)
    }
}

// the volumes of a series, drawn empty while they load
struct SkeletonTiles: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(.secondarySystemFill)).frame(width: 110, height: 22)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 14, alignment: .top)], spacing: 18) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.secondarySystemFill)).aspectRatio(2.0 / 3.0, contentMode: .fit)
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(.secondarySystemFill)).frame(height: 11)
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(.tertiarySystemFill)).frame(width: 48, height: 9)
                    }
                }
            }
        }
        .shimmering()
        .accessibilityHidden(true)
    }
}

// a shelf, drawn empty while it loads
struct SkeletonRail: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(.secondarySystemFill)).aspectRatio(2.0 / 3.0, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(.secondarySystemFill)).frame(height: 12)
                }
                .frame(width: 128)
            }
        }
        .padding(.horizontal, 16)
        .shimmering()
        .accessibilityHidden(true)
    }
}

// What the reader shows while it opens: the cover, large and soft behind and sharp in front, so the wait is part of the way in
struct ReaderOpening: View {
    @Environment(AppModel.self) private var app
    let chapterId: Int
    @State private var shown = false

    var body: some View {
        VStack(spacing: 24) {
            CoverView(url: app.urls?.chapterCover(chapterId), title: "", radius: 14)
                .frame(width: 150)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
            ProgressView().tint(.white.opacity(0.8))
        }
        .scaleEffect(shown ? 1 : 0.9)
        .opacity(shown ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // behind, and never part of the layout: the same cover, enlarged and out of focus
            Color.black.overlay {
                RemoteImage(url: app.urls?.chapterCover(chapterId), maxPixel: 300) { Color.clear }
                    .scaledToFill()
                    .blur(radius: 60)
                    .opacity(shown ? 0.55 : 0)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(.smooth(duration: 0.55)) { shown = true } }
    }
}
