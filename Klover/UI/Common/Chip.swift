import SwiftUI

// A capsule button that is filled when on and outlined when off, for filters and the library row.
struct Chip: View {
    let title: LocalizedStringKey
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Group {
            if isOn {
                Button(action: action) { label }.buttonStyle(.borderedProminent)
            } else {
                Button(action: action) { label }.buttonStyle(.bordered)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.regular)
        .fixedSize()
        .animation(.snappy(duration: 0.25), value: isOn)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private var label: some View {
        if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
    }
}
