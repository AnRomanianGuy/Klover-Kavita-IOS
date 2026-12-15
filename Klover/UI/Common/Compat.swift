import SwiftUI


// What the newest system adds (the glass material, the confirm and close buttons, the subtitle under a title) used where it
// exists; on iOS 18 to 25 the same places get the material and the button styles the system had then.
extension View {
    @ViewBuilder
    func glassSurface<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26, *) { glassEffect(.regular, in: shape) } else { background(.regularMaterial, in: shape) }
    }

    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    // the newest system folds its tab bar into one button at the left when scrolling; here it stays whole (and TabBarScale shrinks it)
    @ViewBuilder
    func tabBarNeverMinimizes() -> some View {
        if #available(iOS 26, *) { tabBarMinimizeBehavior(.never) } else { self }
    }

    // the same for a fixed line that is translated
    @ViewBuilder
    func titleSubtitle(key: LocalizedStringKey) -> some View {
        if #available(iOS 26, *) { navigationSubtitle(key) } else { self }
    }

    @ViewBuilder
    func titleSubtitle(_ text: String) -> some View {
        if #available(iOS 26, *) { navigationSubtitle(text) } else { self }
    }
}

// "Done" and "Save" at the trailing edge of a sheet: the prominent confirm button on the newest system, a bold one before it
struct ConfirmButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey = "Done", action: @escaping () -> Void) { self.title = title; self.action = action }

    var body: some View {
        if #available(iOS 26, *) { Button(title, role: .confirm, action: action) } else { Button(title, action: action).fontWeight(.semibold) }
    }
}

struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) { Button(role: .close, action: action) } else { Button("Close", action: action) }
    }
}
