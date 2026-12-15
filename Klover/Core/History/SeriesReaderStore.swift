import Foundation

// What one series reads differently from the general settings, on the device only, per account.
nonisolated struct SeriesReaderPrefs: Codable, Equatable, Sendable {
    var direction: PageDirection?
    var pageMode: PageMode?
    var style: ReadingStyle?
    var zoom: DoubleTapZoom?
    var trim: Bool?
    var autoContrast: Bool?
    // percent, 0 is the page as it is
    var contrast: Int?
    var brightness: Int?
    // the book look this series has of its own: setting name to value
    var book: [String: String] = [:]

    var isEmpty: Bool {
        direction == nil && pageMode == nil && style == nil && zoom == nil && trim == nil && autoContrast == nil
            && contrast == nil && brightness == nil && book.isEmpty
    }

    // the touch-up is only the image settings, so they can be reset without touching the rest
    func withoutImage() -> SeriesReaderPrefs {
        var out = self
        out.trim = nil; out.autoContrast = nil; out.contrast = nil; out.brightness = nil
        return out
    }

    func withoutBook() -> SeriesReaderPrefs {
        var out = self
        out.book = [:]
        return out
    }
}

nonisolated let contrastRange = 50
nonisolated let brightnessRange = 30

nonisolated func defaultPageDirection(libraryType: Int?) -> PageDirection? {
    guard let libraryType else { return nil }
    switch LibraryKind(raw: libraryType) {
    case .manga: return .rightToLeft
    case .comic, .comicVine: return .leftToRight
    default: return nil
    }
}

extension SettingsValues {
    // A choice for the series wins, then what the series looks like (its tags, language and page shapes) and the
    // library's default (manga right to left, comics left to right) when detection is on, then the general setting.
    // Detection can turn a series into a webtoon but never turns a general webtoon choice back into pages.
    func effective(series: SeriesReaderPrefs, libraryType: Int?, guess: ContentGuess?) -> SettingsValues {
        var s = self
        let guessedDirection: PageDirection? = guess?.rightToLeft.map { $0 ? .rightToLeft : .leftToRight }
        s.readingDirection = series.direction
            ?? (autoDirection ? (guessedDirection ?? defaultPageDirection(libraryType: libraryType)) : nil)
            ?? readingDirection
        s.pageMode = series.pageMode ?? pageMode
        s.readingStyle = series.style ?? ((autoDirection && guess?.webtoon == true) ? .webtoon : readingStyle)
        s.doubleTapZoom = series.zoom ?? doubleTapZoom
        s.imageTrim = series.trim ?? imageTrim
        s.imageAutoContrast = series.autoContrast ?? imageAutoContrast
        s.imageContrast = series.contrast ?? 0
        s.imageBrightness = series.brightness ?? 0
        return s.withBookLook(series.book)
    }
}

@MainActor
final class SeriesReaderStore {
    let store: AccountStore<[Int: SeriesReaderPrefs]>
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "series-reader.json", initial: [:]) }

    func prefs(_ seriesId: Int) -> SeriesReaderPrefs { store.value[seriesId] ?? SeriesReaderPrefs() }

    func update(_ seriesId: Int, _ change: (inout SeriesReaderPrefs) -> Void) {
        store.update { all in
            var p = all[seriesId] ?? SeriesReaderPrefs()
            change(&p)
            if p.isEmpty { all[seriesId] = nil } else { all[seriesId] = p }
        }
    }

    func clear(_ seriesId: Int) { update(seriesId) { $0 = SeriesReaderPrefs() } }
}
