import SwiftUI

// What the reader shows when the chapter is over: that it is, and the way on to the next one (or that there is no next one).
struct EndOfChapterCard: View {
    let next: Int?
    let open: (Int) -> Void
    @State private var shown = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: next == nil ? "checkmark.seal.fill" : "checkmark.circle.fill")
                .foregroundStyle(.tint)
                .symbolEffect(.bounce, value: shown)
            Text(next == nil ? "You're all caught up" : "Chapter finished").font(.subheadline.weight(.semibold))
            if let next {
                Button("Next Chapter") { open(next) }
                    .buttonBorderShape(.capsule)
                    .glassButtonStyle(prominent: true)
            }
        }
        .padding(.leading, 18).padding(.trailing, next == nil ? 18 : 8).padding(.vertical, 8)
        .glassSurface(in: .capsule)
        .padding(.horizontal, 16)
        .onAppear { shown = true }
        .sensoryFeedback(.success, trigger: shown)
    }
}
