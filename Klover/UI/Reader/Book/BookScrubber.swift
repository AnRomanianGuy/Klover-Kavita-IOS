import SwiftUI

// How far through the book the reader is, as one bar over all its sections. Dragging shows where it would land; letting go goes
// there. Under it, the section and page, as they roll.
struct BookScrubber: View {
    let book: BookModel
    var haptics = true
    @State private var dragging = false
    @State private var dragValue = 0.0

    private var position: Double {
        let sections = Double(max(book.sections, 1))
        let inside = book.pageCount > 1 ? Double(book.page) / Double(book.pageCount - 1) : 0
        // a section's last page is the end of that section, so the bar fills fully only on the book's last page
        return min((Double(book.section) + inside) / sections, 1)
    }

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(get: { dragging ? dragValue : position }, set: { dragValue = $0 }),
                in: 0...1,
                onEditingChanged: { editing in
                    if editing { dragValue = position; dragging = true }
                    else { dragging = false; go(to: dragValue) }
                },
            ) { Text("Place in the book") }
            .tint(.white)
            // the system track is faint over a page of text, so a clear one sits behind it
            .background { Capsule().fill(.white.opacity(0.28)).frame(height: 4).padding(.horizontal, 14) }
            .sensoryFeedback(.selection, trigger: haptics ? Int(dragValue * Double(max(book.sections, 1))) : -1)
            Group {
                if dragging {
                    let s = target(dragValue)
                    Text("Section \(s.section + 1) of \(book.sections)")
                } else {
                    Text("Section \(book.section + 1) of \(book.sections) · page \(book.page + 1) of \(book.pageCount)")
                }
            }
            .font(.footnote.monospacedDigit())
            .contentTransition(.numericText())
            .animation(.snappy(duration: 0.3), value: book.page)
            .animation(.snappy(duration: 0.3), value: book.section)
            .animation(.snappy(duration: 0.2), value: dragging)
        }
    }

    private func target(_ value: Double) -> (section: Int, fraction: Double) {
        let scaled = min(max(value, 0), 1) * Double(max(book.sections, 1))
        let section = min(Int(scaled), max(book.sections - 1, 0))
        return (section, min(max(scaled - Double(section), 0), 1))
    }

    private func go(to value: Double) {
        let t = target(value)
        if t.section == book.section {
            book.goTo(page: Int((t.fraction * Double(max(book.pageCount - 1, 0))).rounded()), animated: false)
        } else {
            book.open(section: t.section, position: .fraction(t.fraction), animated: false)
        }
    }
}



