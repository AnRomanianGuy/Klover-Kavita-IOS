import SwiftUI

extension AppSettings {
    var tint: Color { v.accent.color(hue: v.accentHue) }

    var fontDesign: Font.Design {
        switch v.appFont { case .default: .default; case .serif: .serif; case .mono: .monospaced }
    }

    var colorScheme: ColorScheme? {
        switch v.themeMode { case .system: nil; case .light: .light; case .dark: .dark }
    }

    var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: v.coverSize.minWidth, maximum: v.coverSize.minWidth + 70), spacing: v.gridSpacing.points, alignment: .top)]
    }

    // one place for the corner radius of covers, so the Corners option reaches every one of them
    var coverRadius: Double { 10 * v.cornerStyle.scale }

    var animation: Animation? {
        switch v.motionStyle {
        case .bouncy: .spring(response: 0.4, dampingFraction: 0.72)
        case .calm: .easeInOut(duration: 0.3)
        case .reduced: nil
        }
    }
}

private struct AppStyle: ViewModifier {
    let settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .tint(settings.tint)
            .fontDesign(settings.fontDesign)
            .preferredColorScheme(settings.colorScheme)
            // read here, above the override, so this is the system's own appearance
            .onChange(of: scheme) { AppearanceWatch.shared.changed() }
            .transaction { if settings.v.motionStyle == .reduced { $0.animation = nil } }
    }
}

extension View {
    func appStyle(_ settings: AppSettings) -> some View { modifier(AppStyle(settings: settings)) }

    // True black behind the screens in the dark theme, when asked for
    func trueBlack(_ settings: AppSettings) -> some View { modifier(TrueBlack(on: settings.v.amoled)) }
}

private struct TrueBlack: ViewModifier {
    let on: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if on, scheme == .dark {
            content.containerBackground(.black, for: .navigation).scrollContentBackground(.hidden).background(Color.black)
        } else {
            content
        }
    }
}
