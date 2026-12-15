import SwiftUI

// The webtoon's place in the chapter, down the right edge as on Android. With the bars shown it is a card: the piece the reader
// is on, an arrow to the chapter before, a track to drag along, an arrow to the chapter after. With the bars hidden it is a thin
// rail with a thumb that fades when nothing moves, and that can be grabbed, with a bubble that tells where it is.
struct WebtoonProgress: View {
    let ui: ReaderUI
    let count: Int
    let previous: Int?
    let next: Int?
    let chromeVisible: Bool
    let open: (Int) -> Void

    @State private var dragFraction: Double?
    @State private var dragStart = 0.0
    @State private var active = false
    @State private var fade: Task<Void, Never>?

    private var fraction: Double { dragFraction ?? ui.scrollFraction }
    private var page: Int { min(max(ui.scrollPage, 1), max(count, 1)) }
    private let thumb: CGFloat = 64

    var body: some View {
        if count > 1 {
            GeometryReader { geo in
                let insets = geo.safeAreaInsets
                ZStack(alignment: .topTrailing) {
                    panel
                        .frame(width: 64, height: max(geo.size.height - insets.top - insets.bottom - 200, 160))
                        .offset(x: chromeVisible ? -8 : 30, y: insets.top + 122)
                        .opacity(chromeVisible ? 1 : 0)
                        .allowsHitTesting(chromeVisible)
                    rail(height: max(geo.size.height - insets.top - insets.bottom - 96, 160), top: insets.top + 72)
                        .opacity(chromeVisible ? 0 : 1)
                        .allowsHitTesting(!chromeVisible)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            .ignoresSafeArea()
            .animation(.smooth(duration: 0.35), value: chromeVisible)
            .onChange(of: ui.scrollFraction) { _, _ in wake() }
            .sensoryFeedback(.selection, trigger: dragFraction == nil ? -1 : page)
        }
    }

    // MARK: the card

    private var panel: some View {
        VStack(spacing: 4) {
            Text("\(page)/\(count)").font(.caption.monospacedDigit().weight(.semibold))
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.2), value: page)
                .frame(height: 24)
            Button { if let previous { open(previous) } } label: { Image(systemName: "chevron.up").fontWeight(.semibold).frame(width: 44, height: 36) }
                .disabled(previous == nil)
                .accessibilityLabel("Previous Chapter")
            track
            Button { if let next { open(next) } } label: { Image(systemName: "chevron.down").fontWeight(.semibold).frame(width: 44, height: 36) }
                .disabled(next == nil)
                .accessibilityLabel("Next Chapter")
        }
        .padding(.vertical, 10)
        .foregroundStyle(.white)
        .glassSurface(in: .rect(cornerRadius: 28, style: .continuous))
    }

    private var track: some View {
        GeometryReader { g in
            let h = g.size.height
            ZStack(alignment: .top) {
                Capsule().fill(.white.opacity(0.25)).frame(width: 6)
                Capsule().fill(Color.accentColor).frame(width: 6, height: max(fraction * h, 6))
                    .frame(maxHeight: .infinity, alignment: .top)
                Capsule().fill(.white).frame(width: 30, height: 8)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .scaleEffect(dragFraction == nil ? 1 : 1.25)
                    .offset(y: fraction * (h - 8))
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        let f = min(max(Double(v.location.y / max(h, 1)), 0), 1)
                        dragFraction = f
                        ui.scrollHandler?(f)
                    }
                    .onEnded { _ in dragFraction = nil },
            )
            .animation(.snappy(duration: 0.2), value: dragFraction == nil)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: the rail

    private func rail(height: CGFloat, top: CGFloat) -> some View {
        let travel = max(height - thumb, 1)
        let y = top + CGFloat(fraction) * travel
        return ZStack(alignment: .topTrailing) {
            Capsule().fill(.white.opacity(0.3)).frame(width: 4, height: height).offset(x: -7, y: top)
            Capsule().fill(.white).frame(width: dragFraction == nil ? 6 : 12, height: thumb)
                .shadow(color: .black.opacity(0.35), radius: 2)
                .offset(x: dragFraction == nil ? -6 : -3, y: y)
            // a wide place to take hold, on the edge of the screen
            Color.clear.frame(width: 44, height: thumb).contentShape(.rect)
                .offset(y: y)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if dragFraction == nil { dragStart = ui.scrollFraction }
                            let f = min(max(dragStart + Double(v.translation.height / travel), 0), 1)
                            dragFraction = f
                            ui.scrollHandler?(f)
                        }
                        .onEnded { _ in dragFraction = nil },
                )
            if dragFraction != nil {
                Text("\(page) / \(count)").font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.8), in: .capsule)
                    .offset(x: -34, y: y + thumb / 2 - 15)
                    .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
            }
        }
        .opacity(active || dragFraction != nil ? 1 : 0.4)
        .animation(.easeOut(duration: 0.25), value: active)
        .animation(.snappy(duration: 0.2), value: dragFraction == nil)
    }

    // lit while the strip moves, and for a moment after
    private func wake() {
        active = true
        fade?.cancel()
        fade = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { active = false }
        }
    }
}
