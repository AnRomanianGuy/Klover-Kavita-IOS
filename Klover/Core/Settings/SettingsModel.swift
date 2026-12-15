import Foundation
import Observation
import SwiftUI

// Every option of the Android app's AppSettings, with the same defaults. The values are one Codable struct, stored as
// JSON in UserDefaults, so a new option only has to be added here: an old save decodes with the default for it.

nonisolated enum ThemeMode: String, Codable, CaseIterable, Sendable { case system, light, dark }

nonisolated enum Accent: String, Codable, CaseIterable, Sendable {
    case system, custom, clover, ocean, violet, rose, amber, teal, graphite

    // RGB seeds, as on Android
    var seed: (Double, Double, Double)? {
        switch self {
        case .system, .custom: nil
        case .clover: (0x3B, 0x8D, 0x5A)
        case .ocean: (0x1E, 0x6F, 0xB8)
        case .violet: (0x6B, 0x4E, 0xC7)
        case .rose: (0xC2, 0x45, 0x6B)
        case .amber: (0xB8, 0x74, 0x1A)
        case .teal: (0x11, 0x80, 0x7F)
        case .graphite: (0x5F, 0x66, 0x70)
        }
    }
}

nonisolated enum CornerStyle: String, Codable, CaseIterable, Sendable {
    case sharp, standard, round
    var scale: Double { switch self { case .sharp: 0.35; case .standard: 1; case .round: 1.5 } }
}

nonisolated enum AppFont: String, Codable, CaseIterable, Sendable { case `default`, serif, mono }

nonisolated enum GridSpacing: String, Codable, CaseIterable, Sendable {
    case compact, normal, relaxed
    var points: Double { switch self { case .compact: 8; case .normal: 16; case .relaxed: 24 } }
}

nonisolated enum CoverSize: String, Codable, CaseIterable, Sendable {
    case small, medium, large
    var minWidth: Double { switch self { case .small: 100; case .medium: 120; case .large: 160 } }
}

nonisolated enum MotionStyle: String, Codable, CaseIterable, Sendable { case bouncy, calm, reduced }

nonisolated enum StartTab: String, Codable, CaseIterable, Sendable { case home, library, wantToRead }

nonisolated enum TapZoneSize: String, Codable, CaseIterable, Sendable {
    case narrow, normal, wide
    var edge: Double { switch self { case .narrow: 0.2; case .normal: 0.3; case .wide: 0.4 } }
}

nonisolated enum PageDirection: String, Codable, CaseIterable, Sendable { case leftToRight, rightToLeft }

nonisolated enum ReadingStyle: String, Codable, CaseIterable, Sendable { case pages, webtoon }

nonisolated enum PageMode: String, Codable, CaseIterable, Sendable { case auto, single, double }

nonisolated enum ReaderOrientation: String, Codable, CaseIterable, Sendable { case auto, portrait, landscape }

nonisolated enum DoubleTapZoom: String, Codable, CaseIterable, Sendable {
    case gentle, normal, close
    var scale: Double { switch self { case .gentle: 2; case .normal: 2.5; case .close: 3.5 } }
}

nonisolated enum ParagraphSpacing: String, Codable, CaseIterable, Sendable {
    case book, tight, normal, wide
    var em: Double? { switch self { case .book: nil; case .tight: 0.3; case .normal: 0.8; case .wide: 1.4 } }
}

nonisolated enum ReaderBackground: String, Codable, CaseIterable, Sendable { case black, dark, paper, theme }

nonisolated enum PageTurn: String, Codable, CaseIterable, Sendable { case slide, fade, instant, flip }

// how readily a volume's cover is swapped for the one MangaDex has: never, only when Kavita's is a page of the manga, always
nonisolated enum MangaDexCovers: String, Codable, CaseIterable, Sendable { case off, pages, always }

nonisolated enum BookFont: String, Codable, CaseIterable, Sendable { case serif, sans, mono, dyslexic }

nonisolated enum BookTheme: String, Codable, CaseIterable, Sendable { case app, paper, sepia, dark, black, custom }

nonisolated enum InfoBarKind: String, Codable, CaseIterable, Sendable { case book, pdf, pages, webtoon }

nonisolated struct InfoBar: Codable, Equatable, Sendable {
    var title = false
    var progress = false
    var battery = false
    var clock = false
    var any: Bool { title || progress || battery || clock }
}

nonisolated enum VerticalText: String, Codable, CaseIterable, Sendable { case off, books, all }

nonisolated enum VerticalEnglish: String, Codable, CaseIterable, Sendable { case letters, words, sideways }

nonisolated enum BookWeight: String, Codable, CaseIterable, Sendable {
    case light, regular, medium, bold
    var value: Int { switch self { case .light: 300; case .regular: 400; case .medium: 500; case .bold: 700 } }
}

nonisolated enum LibrarySortSetting: String, Codable, CaseIterable, Sendable { case name, recentlyAdded, recentlyUpdated, releaseYear }

nonisolated struct SettingsValues: Codable, Equatable, Sendable {
    // appearance
    var themeMode = ThemeMode.system
    var accent = Accent.clover
    var amoled = false
    var accentHue = 150.0
    var cornerStyle = CornerStyle.standard
    var appFont = AppFont.default
    var gridSpacing = GridSpacing.normal
    var showSubtitles = true
    var coverSize = CoverSize.medium
    var showProgress = true
    var motionStyle = MotionStyle.bouncy
    var haptics = true
    var holdToPeek = true
    var startTab = StartTab.home
    var coverFlight = true
    // how much of its size the tab bar gives up while scrolling down: 0 leaves it alone
    var tabBarShrink = 0.26
    var downloadBadges = true
    var homeContinue = true
    var homeUpdated = true
    var homeAdded = true
    var homeStats = true
    var librarySort = LibrarySortSetting.name
    var seasonalEvents = true
    var textCoverPlaceholder = true
    var mangaPageCovers = true

    // pages
    var readingDirection = PageDirection.leftToRight
    var readingStyle = ReadingStyle.pages
    var autoDirection = true
    var imageTrim = false
    var imageAutoContrast = false
    var imageContrast = 0
    var imageBrightness = 0
    var pageMode = PageMode.auto
    var readerBackground = ReaderBackground.black
    var coverAlone = true
    var tapZones = true
    var tapZoneSize = TapZoneSize.normal
    var invertTapZones = false
    var guidedView = false
    var outlinePanels = false
    var pageTurn = PageTurn.slide
    var showPageNumber = false
    var keepScreenOn = true
    var immersive = true
    var volumeKeys = false
    var keepZoom = false
    var readerBrightness = 0.0
    // how much amber is laid over the page, 0 is none
    var readerWarmth = 0.0
    var readerOrientation = ReaderOrientation.auto
    var preloadScreens = 2
    var doubleTapZoom = DoubleTapZoom.normal
    var chapterLookup = true
    var mangaDexCovers = MangaDexCovers.pages
    var autoScrollSpeed = 2

    // books
    var bookFontScale = 1.0
    var bookFont = BookFont.serif
    var bookLineSpacing = 1.6
    var bookMargin = 28
    var bookTopPad = 20
    var bookBottomPad = 28
    var bookWeight = BookWeight.regular
    var bookLetterSpacing = 0.0
    // extra space added to every space between words, in ems
    var bookWordSpacing = 0.0
    // name of an imported font file; empty uses bookFont
    var bookFontFile = ""
    var bookJustify = true
    var verticalText = VerticalText.off
    var verticalEnglish = VerticalEnglish.letters
    var bookTheme = BookTheme.app
    var bookCustomBackground = 0xFF1F2430
    var bookCustomText = 0xFFDDE1EA
    var bookCustomLink = 0xFF8AB4F8
    var tabletopMode = true
    var ttsSpeed = 1.0
    var ttsFollow = true
    var ttsAutoNext = true
    // language code of the voice, empty to follow the book
    var ttsLanguage = ""
    var bookParagraphs = ParagraphSpacing.book
    var bookIndent = false
    var bookHyphenate = true
    var bookStyles = true
    var infoBook = InfoBar()
    var infoPdf = InfoBar()
    var infoPages = InfoBar()
    var infoWebtoon = InfoBar()

    // account, downloads, notifications
    var incognito = false
    var queueMarks = true
    var garden = true
    var weeklyGoalMinutes = 120
    var dataSaver = false
    var downloadWifiOnly = true
    var downloadParallel = 2
    var autoDeleteRead = false
    var smartDownloads = false
    var smartAhead = 3
    var smartCleanup = true
    var notifyNewChapters = false
    var notifyDownloads = true
}

extension SettingsValues {
    // Missing keys take their default, and a key of the wrong type is dropped back to its default, so an old or damaged
    // save never loses the rest.
    static func decode(_ data: Data?) -> SettingsValues {
        let defaults = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(SettingsValues()))) as? [String: Any] ?? [:]
        var merged = defaults
        if let data, let stored = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for (key, value) in stored where defaults[key] != nil { merged[key] = value }
        }
        for _ in 0..<defaults.count {
            guard let json = try? JSONSerialization.data(withJSONObject: merged) else { break }
            do { return try JSONDecoder().decode(SettingsValues.self, from: json) } catch let error as DecodingError {
                let context: DecodingError.Context
                switch error {
                case .typeMismatch(_, let c), .valueNotFound(_, let c), .keyNotFound(_, let c), .dataCorrupted(let c): context = c
                @unknown default: return SettingsValues()
                }
                guard let key = context.codingPath.first?.stringValue, let fallback = defaults[key] else { break }
                merged[key] = fallback
            } catch { break }
        }
        return SettingsValues()
    }
}

@MainActor
@Observable
final class AppSettings {
    var v: SettingsValues { didSet { if v != oldValue { save() } } }
    private let key: String
    private let store: UserDefaults

    init(key: String = "settings.v1", store: UserDefaults = .standard) {
        self.key = key
        self.store = store
        v = SettingsValues.decode(store.data(forKey: key))
    }

    private func save() {
        if let data = try? JSONEncoder().encode(v) { store.set(data, forKey: key) }
    }

    func reset() { v = SettingsValues() }

    func infoBar(_ kind: InfoBarKind) -> InfoBar {
        switch kind {
        case .book: v.infoBook
        case .pdf: v.infoPdf
        case .pages: v.infoPages
        case .webtoon: v.infoWebtoon
        }
    }

    func setInfoBar(_ kind: InfoBarKind, _ bar: InfoBar) {
        switch kind {
        case .book: v.infoBook = bar
        case .pdf: v.infoPdf = bar
        case .pages: v.infoPages = bar
        case .webtoon: v.infoWebtoon = bar
        }
    }
}

extension LibrarySortSetting {
    var sort: LibrarySort {
        switch self { case .name: .name; case .recentlyAdded: .recentlyAdded; case .recentlyUpdated: .recentlyUpdated; case .releaseYear: .releaseYear }
    }
}

// The text look a series can have of its own, by setting name. What the text looks like, not how it behaves.
nonisolated let bookLookKeys: Set<String> = [
    "bookFontScale", "bookLineSpacing", "bookLetterSpacing", "bookWordSpacing", "bookMargin", "bookTopPad", "bookBottomPad",
    "bookFont", "bookFontFile", "bookWeight", "bookTheme", "bookCustomBackground", "bookCustomText", "bookCustomLink",
]

extension SettingsValues {
    // the book look as it is now, to start a series' own from
    func bookLook() -> [String: String] {
        [
            "bookFontScale": String(bookFontScale), "bookLineSpacing": String(bookLineSpacing),
            "bookLetterSpacing": String(bookLetterSpacing), "bookWordSpacing": String(bookWordSpacing),
            "bookMargin": String(bookMargin), "bookTopPad": String(bookTopPad), "bookBottomPad": String(bookBottomPad),
            "bookFont": bookFont.rawValue, "bookFontFile": bookFontFile, "bookWeight": bookWeight.rawValue,
            "bookTheme": bookTheme.rawValue, "bookCustomBackground": String(bookCustomBackground),
            "bookCustomText": String(bookCustomText), "bookCustomLink": String(bookCustomLink),
        ]
    }

    // what a series says about its book look wins over the general settings; anything it lacks or that does not parse stays general
    func withBookLook(_ look: [String: String]) -> SettingsValues {
        guard !look.isEmpty else { return self }
        var s = self
        func double(_ key: String, _ range: ClosedRange<Double>) -> Double? { look[key].flatMap(Double.init).map { min(max($0, range.lowerBound), range.upperBound) } }
        func int(_ key: String, _ range: ClosedRange<Int>) -> Int? { look[key].flatMap(Int.init).map { min(max($0, range.lowerBound), range.upperBound) } }
        s.bookFontScale = double("bookFontScale", 0.7...2.2) ?? s.bookFontScale
        s.bookLineSpacing = double("bookLineSpacing", 1.2...2.2) ?? s.bookLineSpacing
        s.bookLetterSpacing = double("bookLetterSpacing", 0...0.12) ?? s.bookLetterSpacing
        s.bookWordSpacing = double("bookWordSpacing", 0...0.5) ?? s.bookWordSpacing
        s.bookMargin = int("bookMargin", 8...72) ?? s.bookMargin
        s.bookTopPad = int("bookTopPad", 0...80) ?? s.bookTopPad
        s.bookBottomPad = int("bookBottomPad", 0...80) ?? s.bookBottomPad
        s.bookFont = look["bookFont"].flatMap(BookFont.init(rawValue:)) ?? s.bookFont
        s.bookFontFile = look["bookFontFile"] ?? s.bookFontFile
        s.bookWeight = look["bookWeight"].flatMap(BookWeight.init(rawValue:)) ?? s.bookWeight
        s.bookTheme = look["bookTheme"].flatMap(BookTheme.init(rawValue:)) ?? s.bookTheme
        s.bookCustomBackground = look["bookCustomBackground"].flatMap(Int.init) ?? s.bookCustomBackground
        s.bookCustomText = look["bookCustomText"].flatMap(Int.init) ?? s.bookCustomText
        s.bookCustomLink = look["bookCustomLink"].flatMap(Int.init) ?? s.bookCustomLink
        return s
    }
}
