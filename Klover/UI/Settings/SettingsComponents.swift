import SwiftUI

// Titles for the choices, as the Android labels read.
protocol SettingChoice: CaseIterable, Hashable, RawRepresentable where RawValue == String {
    var title: LocalizedStringKey { get }
}

extension SettingChoice {
    var title: LocalizedStringKey {
        // camelCase raw values read as words: recentlyAdded -> Recently Added
        var out = ""
        for ch in rawValue {
            if ch.isUppercase { out.append(" ") }
            out.append(ch)
        }
        return LocalizedStringKey(out.prefix(1).uppercased() + out.dropFirst())
    }
}

extension ThemeMode: SettingChoice {
    // its own keys for light and dark, so a translation can word the theme picker apart from the page colours,
    // which share the plain "Dark" key
    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light (theme)"
        case .dark: "Dark (theme)"
        }
    }
}
extension CornerStyle: SettingChoice {}
extension GridSpacing: SettingChoice {}
extension CoverSize: SettingChoice {}
extension TapZoneSize: SettingChoice {}
extension PageMode: SettingChoice {}
extension ReaderOrientation: SettingChoice {}
extension DoubleTapZoom: SettingChoice {}
extension ReaderBackground: SettingChoice {}
extension PageTurn: SettingChoice {}
extension BookTheme: SettingChoice {}
extension BookWeight: SettingChoice {}
extension VerticalText: SettingChoice {}
extension VerticalEnglish: SettingChoice {}
extension MangaDexCovers: SettingChoice {}

extension AppFont: SettingChoice {
    var title: LocalizedStringKey { switch self { case .default: "Default"; case .serif: "Serif"; case .mono: "Mono" } }
}

extension MotionStyle: SettingChoice {
    var title: LocalizedStringKey { switch self { case .bouncy: "Bouncy"; case .calm: "Calm"; case .reduced: "Reduced" } }
}

extension StartTab: SettingChoice {
    var title: LocalizedStringKey { switch self { case .home: "Home"; case .library: "Library"; case .wantToRead: "Want to Read" } }
}

extension PageDirection: SettingChoice {
    var title: LocalizedStringKey { self == .leftToRight ? "Left to Right" : "Right to Left" }
}

extension ReadingStyle: SettingChoice {
    var title: LocalizedStringKey { self == .pages ? "Pages" : "Webtoon" }
}

extension ParagraphSpacing: SettingChoice {
    var title: LocalizedStringKey { switch self { case .book: "Book"; case .tight: "Tight"; case .normal: "Normal"; case .wide: "Wide" } }
}

extension BookFont: SettingChoice {
    var title: LocalizedStringKey { switch self { case .serif: "Serif"; case .sans: "Sans"; case .mono: "Mono"; case .dyslexic: "OpenDyslexic" } }
}

extension LibrarySortSetting: SettingChoice {
    var title: LocalizedStringKey {
        switch self {
        case .name: "Name"
        case .recentlyAdded: "Recently added"
        case .recentlyUpdated: "Recently updated"
        case .releaseYear: "Release year"
        }
    }
}

extension Accent: SettingChoice {
    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .custom: "Custom"
        default: LocalizedStringKey(rawValue.capitalized)
        }
    }
}

// MARK: rows

// A choice among a few options: a segmented control for up to three short ones, a menu for the rest.
struct ChoiceRow<C: SettingChoice>: View {
    let title: LocalizedStringKey
    var hint: LocalizedStringKey?
    @Binding var selection: C
    var segmented = false

    var body: some View {
        if segmented {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                Picker(title, selection: $selection) {
                    ForEach(Array(C.allCases), id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if let hint { Text(hint).font(.footnote).foregroundStyle(.secondary) }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Picker(title, selection: $selection) {
                    ForEach(Array(C.allCases), id: \.self) { Text($0.title).tag($0) }
                }
                if let hint { Text(hint).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}

struct SwitchRow: View {
    let title: LocalizedStringKey
    var hint: LocalizedStringKey?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let hint { Text(hint).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}

struct SliderRow: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent(title) { Text(format(value)).monospacedDigit().foregroundStyle(.secondary) }
            if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
        }
    }
}

struct IntSliderRow: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit = "pt"

    var body: some View {
        SliderRow(title: title, value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                  range: Double(range.lowerBound)...Double(range.upperBound), step: 1) { "\(Int($0)) \(unit)" }
    }
}
