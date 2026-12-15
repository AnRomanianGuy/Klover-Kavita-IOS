import SwiftUI

// What the screen changes while reading, kept in an object of its own so the pager and the strip are not rebuilt every time
// the bars appear or the reader zooms. Only what a view reads in its body makes it update.
@MainActor
@Observable
final class ReaderUI {
    var chromeVisible = true
    // the surfaces only write it, so a pinch does not make them work out their bodies again
    var zoomed = false
    var jump: PagerProps.PageJump?
    // webtoons: how far down the strip the reader is, 0 to 1, and a way to take the strip to a place. Only the progress control reads
    // the fraction, and the handler is not observed, so scrubbing never makes the reader screen work itself out again.
    var scrollFraction = 0.0
    @ObservationIgnored var scrollHandler: ((Double) -> Void)?
    @ObservationIgnored var pageHandler: ((Int) -> Void)?
    // the piece at the top of the screen, counted from 1
    var scrollPage = 1
    private var jumpCounter = 0

    func jumpTo(_ page: Int) {
        jumpCounter += 1
        jump = PagerProps.PageJump(page: page, token: jumpCounter)
    }

    // held while the controls live in the lower half of a foldable stood like a laptop: a tap on the page then does not bring the bars
    var locked = false

    func toggleChrome() { guard !locked else { return }; chromeVisible.toggle() }
}

// The comic pager as a view of its own. It reads only the settings that decide how pages look, never the page the reader is on,
// so turning a page does not make SwiftUI work the whole screen out again.
struct ImagePagerSurface: View {
    @Environment(AppModel.self) private var app
    let reader: ReaderModel
    let loaded: ReaderModel.Loaded
    let ui: ReaderUI
    let size: CGSize
    let background: Color
    // a foldable held open like a book: two pages, whatever the shape of the screen
    let bookPosture: Bool
    @State private var startPage: Int
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(reader: ReaderModel, loaded: ReaderModel.Loaded, ui: ReaderUI, size: CGSize, background: Color, bookPosture: Bool = false) {
        self.bookPosture = bookPosture
        self.reader = reader
        self.loaded = loaded
        self.ui = ui
        self.size = size
        self.background = background
        _startPage = State(initialValue: loaded.startIndex)
    }

    var body: some View {
        PagedImageReader(props: props)
            .ignoresSafeArea()
    }

    private var props: PagerProps {
        let p = reader.prefs
        let urls = app.urls
        let chapterId = loaded.chapterId
        let downloads = app.downloads
        let local = downloads?.completed(chapterId)
        let spreads = reader.spreads(dual: wantsDual(p), coverAlone: p.coverAlone)
        return PagerProps(
            spreads: spreads, rightToLeft: reader.layout == .rightToLeft, startPage: startPage,
            treatment: ImageTreatment(trim: p.imageTrim, auto: p.imageAutoContrast, contrast: p.imageContrast, brightness: p.imageBrightness),
            doubleTapScale: p.doubleTapZoom.scale, keepZoom: p.keepZoom, tapZones: p.tapZones, tapEdge: p.tapZoneSize.edge,
            invertTapZones: p.invertTapZones, turn: p.pageTurn, background: UIColor(background), haptics: p.haptics,
            url: { downloads?.localPage(local, $0) ?? urls?.readerPage(chapterId: chapterId, page: $0) },
            aspect: { _ in nil },
            jump: ui.jump,
            onPage: { [reader] in reader.pageChanged($0) }, onCenterTap: { [ui] in ui.toggleChrome() }, onZoom: { [ui] in ui.zoomed = $0 },
        )
    }

    // two pages when the screen is wide enough and roughly as wide as tall; a portrait tablet and a phone stay on one
    private func wantsDual(_ p: SettingsValues) -> Bool {
        switch p.pageMode {
        case .single: return false
        case .double: return true
        case .auto:
            if bookPosture { return true }
            guard UIDevice.current.userInterfaceIdiom == .pad || sizeClass == .regular, size.height > 0 else { return false }
            return size.width / size.height >= 0.85
        }
    }
}
