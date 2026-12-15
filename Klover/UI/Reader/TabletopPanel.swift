import SwiftUI

// The lower half of the reader when a foldable is stood like a laptop (the screen above, a flat half below): the page stays in the upper
// half, and everything that would sit over it is here, within reach of the thumbs: where you are, a slider, the chapters and big buttons
// for the pages before and after.
struct TabletopPanel<Pills: View, Tools: View, Position: View, Bar: View>: View {
    let title: String
    let subtitle: String
    let rtl: Bool
    let previousChapter: Int?
    let nextChapter: Int?
    let bottomInset: CGFloat
    let onBack: () -> Void
    let onSettings: () -> Void
    let onOpenChapter: (Int) -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    @ViewBuilder var pills: () -> Pills
    // what the toolbar holds in the normal layout: contents, search and the rest
    @ViewBuilder var tools: () -> Tools
    @ViewBuilder var position: () -> Position
    @ViewBuilder var bar: () -> Bar

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button(action: onBack) { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 40, height: 40) }
                    .glassButtonStyle()
                    .accessibilityLabel("Close")
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button(action: onSettings) { Image(systemName: "slider.horizontal.3").font(.body.weight(.semibold)).frame(width: 40, height: 40) }
                    .glassButtonStyle()
                    .accessibilityLabel("Reader Settings")
            }
            pills()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { tools() }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.regular)
                    .padding(.horizontal, 2)
            }
            HStack(spacing: 8) {
                chapterButton(rtl ? nextChapter : previousChapter, system: rtl ? "chevron.right.2" : "chevron.left.2", label: rtl ? "Next Chapter" : "Previous Chapter")
                position()
                chapterButton(rtl ? previousChapter : nextChapter, system: rtl ? "chevron.left.2" : "chevron.right.2", label: rtl ? "Previous Chapter" : "Next Chapter")
            }
            bar()
            HStack(spacing: 12) {
                pageButton(rtl ? "Next" : "Previous", system: "chevron.left", leading: true, action: rtl ? onNext : onPrevious)
                pageButton(rtl ? "Previous" : "Next", system: "chevron.right", leading: false, action: rtl ? onPrevious : onNext)
            }
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, max(bottomInset, 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.11), in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func chapterButton(_ id: Int?, system: String, label: LocalizedStringKey) -> some View {
        Button { if let id { onOpenChapter(id) } } label: { Image(systemName: system).frame(width: 36, height: 36) }
            .buttonStyle(.bordered).buttonBorderShape(.circle)
            .disabled(id == nil)
            .accessibilityLabel(label)
    }

    private func pageButton(_ title: LocalizedStringKey, system: String, leading: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if leading { Image(systemName: system) }
                Text(title)
                if !leading { Image(systemName: system) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 18))
        .tint(.white)
    }
}
