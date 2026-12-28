import PDFKit
import SwiftUI

struct ReaderScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    let target: ReaderTarget
    @State private var reader: ReaderModel?
    @State private var ui = ReaderUI()
    @State private var pdf: Loadable<PDFDocument> = .loading
    @State private var showSettings = false
    @State private var showTools = false
    @State private var showChapters = false
    @State private var askNote = false
    @State private var noteText = ""
    @State private var autoScroll = false
    @State private var savedBrightness: CGFloat?
    @State private var size: CGSize = .zero
    // the whole window, which a fold divides, and its safe area
    @State private var fullSize: CGSize = .zero
    @State private var safe = UIEdgeInsets.zero
    @State private var book: BookModel?
    @State private var showContents = false
    @State private var showSearch = false
    @State private var showBookSettings = false

    var body: some View {
        ZStack {
            backgroundColor.ignoresSafeArea()
            if let reader { content(reader) } else { ReaderOpening(chapterId: target.chapterId) }
        }
        .animation(.smooth(duration: 0.4), value: reader?.state.isLoading ?? true)
        .foldSettle(tabletop || spread)
        .preferredColorScheme(chromeScheme)
        .statusBarHidden(!ui.chromeVisible && app.settings.v.immersive)
        .persistentSystemOverlays(ui.chromeVisible || !app.settings.v.immersive ? .automatic : .hidden)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in safe = Self.windowInsets(); fullSize = Self.windowBounds() }
        .onChange(of: tabletop, initial: true) { _, on in
            ui.locked = on
            ui.chromeVisible = !on
        }
        .task {
            let model = ReaderModel(target: target, app: app)
            reader = model
            await model.load()
            model.startSession()
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = app.settings.v.keepScreenOn
            applyBrightness()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            book?.close()
            restoreBrightness()
            Orientation.unlock()
            reader?.flush()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reader?.startSession() } else { reader?.stopSession(); reader?.flush() }
        }
        .onChange(of: app.settings.v.readerBrightness) { applyBrightness() }
        .onChange(of: app.settings.v.readerOrientation) { applyOrientation() }
        .onChange(of: reader?.loaded?.chapterId) { applyOrientation() }
        .alert("Good night", isPresented: Binding(get: { reader?.sleepDone ?? false }, set: { if !$0 { reader?.cancelSleep() } })) {
            Button("Stop reading") { reader?.cancelSleep(); close() }
            Button("5 more minutes") { reader?.startSleep(minutes: 5) }
        } message: { Text("The sleep timer ran out.") }
        .alert("Add a note?", isPresented: $askNote) {
            TextField("Note", text: $noteText)
            Button("Save") { reader?.setBookmarkNote(String(noteText.prefix(300))); noteText = "" }
            Button("Skip", role: .cancel) { noteText = "" }
        } message: { Text("Say why you marked this page.") }
    }

    private var backgroundColor: Color {
        switch app.settings.v.readerBackground {
        case .black: .black
        case .dark: Color(white: 0.12)
        case .paper: Color(argb: 0xFFFAF6EC)
        case .theme: BookPalette.appBackground(app.settings.v.themeMode)
        }
    }

    private var pagerBackground: UIColor { UIColor(backgroundColor) }

    // The bars are drawn over the page, so they follow how light the page is: white text on a white page would vanish. A dark page
    // (the usual case) keeps them dark.
    private var chromeScheme: ColorScheme {
        let page = book?.style != nil ? book!.background : UIColor(backgroundColor)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        page.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)).getRed(&r, green: &g, blue: &b, alpha: nil)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6 ? .light : .dark
    }

    @ViewBuilder
    private func content(_ reader: ReaderModel) -> some View {
        switch reader.state {
        case .loading:
            ReaderOpening(chapterId: target.chapterId)
        case .failed(let error):
            ContentUnavailableView {
                Label("Couldn't Open This", systemImage: "exclamationmark.triangle")
            } description: {
                Text(describe(error))
            } actions: {
                Button("Close") { close() }.glassButtonStyle()
            }
        case .ready(let loaded):
            if tabletop {
                // stood like a laptop: the page in the upper half, and the controls in the lower
                let half = fullSize.height / 2
                VStack(spacing: 0) {
                    reading(reader, loaded).frame(height: half).clipped()
                    panel(reader, loaded).frame(height: half)
                }
                .ignoresSafeArea(edges: .bottom)
            } else {
                reading(reader, loaded)
            }
        }
    }

    // a foldable that is bent with its fold lying across the window, and the reader is not switched off from it
    private var tabletop: Bool {
        app.settings.v.tabletopMode && app.fold.posture(for: fullSize) == .tabletop
    }

    // a foldable held open like a book: two pages side by side, nothing across the fold
    private var spread: Bool { app.fold.posture(for: fullSize) == .book }

    private func panel(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        TabletopPanel(
            title: loaded.info.seriesName ?? "",
            subtitle: innerChapter(at: reader.currentIndex, in: reader.innerChapters)?.title ?? reader.title,
            rtl: reader.layout == .rightToLeft && loaded.format != .epub,
            previousChapter: loaded.previousChapterId, nextChapter: loaded.nextChapterId, bottomInset: safe.bottom,
            onBack: { close() },
            onSettings: { if loaded.format == .epub { showBookSettings = true } else { showSettings = true } },
            onOpenChapter: { app.reading = ReaderTarget(chapterId: $0) },
            onPrevious: { step(-1, reader, loaded) }, onNext: { step(1, reader, loaded) },
            pills: { pills(reader, loaded) },
            tools: { panelTools(reader, loaded) },
            position: { footer(reader, loaded) },
            bar: { infoBar(reader, loaded) },
        )
    }

    // the buttons the top bar has in the normal layout, which the lower half carries when the bar is put away
    @ViewBuilder
    private func panelTools(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        if loaded.format == .epub {
            Button("Contents", systemImage: "list.bullet") { showContents = true }
            Button("Search", systemImage: "magnifyingglass") { showSearch = true }
            Button("Text", systemImage: "textformat.size") { showBookSettings = true }
            Button("Listen", systemImage: "speaker.wave.2") { book?.listen() }
        } else {
            Button("Chapters", systemImage: "list.bullet") { showChapters = true }
        }
        Button(reader.isBookmarked ? "Remove Bookmark" : "Bookmark", systemImage: reader.isBookmarked ? "bookmark.fill" : "bookmark") {
            if reader.toggleBookmark() { askNote = true }
        }
        Button("Tools", systemImage: "moon.zzz") { showTools = true }
    }

    // a page back or on, as the big buttons do it
    private func step(_ direction: Int, _ reader: ReaderModel, _ loaded: ReaderModel.Loaded) {
        if loaded.format == .epub {
            if direction > 0 { book?.next() } else { book?.previous() }
        } else {
            jumpTo(min(max(reader.currentIndex + direction, 0), max(loaded.pageCount - 1, 0)))
        }
    }

    @ViewBuilder
    private func reading(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        NavigationStack {
                ZStack {
                    surface(reader, loaded)
                    if app.settings.v.readerWarmth > 0 { warmthOverlay }
                }
                .navigationBarTitleDisplayMode(.inline)
                .navigationTitle(loaded.info.seriesName ?? "")
                .titleSubtitle(innerChapter(at: reader.currentIndex, in: reader.innerChapters)?.title ?? reader.title)
                .toolbar(ui.chromeVisible ? .visible : .hidden, for: .navigationBar)
                .toolbar { toolbar(reader, loaded) }
                .safeAreaInset(edge: .top, spacing: 0) { if ui.chromeVisible { pills(reader, loaded).transition(.chrome(.top)) } }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 8) {
                        if reader.chapterFinished, atEnd(reader, loaded) {
                            EndOfChapterCard(next: loaded.nextChapterId) { app.reading = ReaderTarget(chapterId: $0) }
                                .transition(.chrome(.bottom))
                        }
                        if ui.chromeVisible, !(reader.layout == .webtoon && loaded.format != .epub) { footer(reader, loaded).transition(.chrome(.bottom, delay: 0.04)) }
                        if !tabletop, !ui.zoomed || ui.chromeVisible { infoBar(reader, loaded) }
                    }
                }
                .sheet(isPresented: $showSettings) { ReaderSettingsSheet(reader: reader) }
                .sheet(isPresented: $showContents) { if let book { BookContentsSheet(book: book) } }
                .sheet(isPresented: $showSearch) { if let book { BookSearchSheet(book: book) } }
                .sheet(isPresented: $showBookSettings) { BookSettingsSheet(reader: reader) }
                .sheet(isPresented: $showTools) { ReaderToolsSheet(reader: reader, autoScroll: $autoScroll, isWebtoon: reader.layout == .webtoon) }
                .sheet(isPresented: $showChapters) {
                    ChaptersSheet(reader: reader, loaded: loaded) { target in
                        showChapters = false
                        if let page = target { jumpTo(page) }
                    }
                }
            }
            .animation(.spring(duration: 0.4, bounce: 0.12), value: ui.chromeVisible)
            .animation(.spring(duration: 0.5, bounce: 0.25), value: reader.chapterFinished && atEnd(reader, loaded))
            .overlay { BadgeCelebrationLayer() }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
    }

    // MARK: surface

    @ViewBuilder
    private func surface(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        let urls = app.urls
        let p = reader.prefs
        switch loaded.format {
        case .epub:
            Group {
                if let book { BookReaderView(book: book, insets: bookInsets, size: size, spread: spread) } else { ProgressView().tint(.white) }
            }
            .ignoresSafeArea()
            .task(id: loaded.chapterId) {
                book?.close()
                let model = BookModel(app: app, reader: reader, loaded: loaded)
                model.onToggleChrome = { ui.toggleChrome() }
                book = model
            }
        case .pdf:
            switch pdf {
            case .loading:
                ProgressView().tint(.white)
                    .task {
                        if let local = app.downloads.pdfFile(loaded.chapterId), let doc = PDFDocument(url: local), app.downloads.completed(loaded.chapterId) != nil {
                            pdf = .ready(doc)
                            return
                        }
                        guard let url = urls?.pdf(chapterId: loaded.chapterId) else { return }
                        pdf = (try? await loadable { try await PDFLoader.fetch(url, key: "\(loaded.chapterId)") }) ?? .loading
                    }
            case .failed(let error):
                Text(describe(error)).foregroundStyle(.white)
            case .ready(let document):
                PDFReader(document: document, startIndex: loaded.startIndex, onPage: reader.pageChanged(_:), onTap: { ui.toggleChrome() })
                    .ignoresSafeArea()
            }
        default:
            if loaded.pageCount == 0 {
                ContentUnavailableView("This chapter has no pages", systemImage: "doc").foregroundStyle(.white)
            } else if reader.layout == .webtoon {
                WebtoonReader(
                    pages: loaded.info.pageDimensions ?? [], count: loaded.pageCount, startIndex: loaded.startIndex,
                    background: backgroundColor, treatment: treatment(p),
                    autoScrollSpeed: autoScroll ? Double(40 * app.settings.v.autoScrollSpeed * app.settings.v.autoScrollSpeed) : nil,
                    url: { pageURL(loaded.chapterId, $0, urls) },
                    onPage: reader.pageChanged(_:), onTap: { ui.toggleChrome() }, onAutoScrollEnd: { autoScroll = false }, ui: ui,
                )
                .ignoresSafeArea()
                .overlay {
                    WebtoonProgress(ui: ui, count: loaded.pageCount, previous: loaded.previousChapterId, next: loaded.nextChapterId, chromeVisible: ui.chromeVisible) {
                        app.reading = ReaderTarget(chapterId: $0)
                    }
                }
            } else {
                ImagePagerSurface(reader: reader, loaded: loaded, ui: ui, size: size, background: backgroundColor, bookPosture: spread)
                    .overlay { if spread, reader.prefs.pageMode != .single { BookSpine(color: .black).ignoresSafeArea().allowsHitTesting(false) } }
            }
        }
    }

    // a downloaded page comes from the device, any other from the server
    private func pageURL(_ chapterId: Int, _ page: Int, _ urls: ServerURLs?) -> URL? {
        app.downloads.localPage(chapterId, page) ?? urls?.readerPage(chapterId: chapterId, page: page)
    }

    private func treatment(_ p: SettingsValues) -> ImageTreatment {
        ImageTreatment(trim: p.imageTrim, auto: p.imageAutoContrast, contrast: p.imageContrast, brightness: p.imageBrightness)
    }

    // MARK: chrome

    // the device's own safe area: it stays put when the bars come and go, so the text does not move with them
    private static func windowInsets() -> UIEdgeInsets {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets ?? .zero
    }

    private static func windowBounds() -> CGSize {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.bounds.size ?? .zero
    }

    // room kept round the text: the bars when they are shown, and the safe area when they are not
    private var bookInsets: UIEdgeInsets {
        UIEdgeInsets(top: max(safe.top, 20), left: safe.left, bottom: (tabletop ? 0 : max(safe.bottom, 12)) + 14, right: safe.right)
    }

    @ToolbarContentBuilder
    private func toolbar(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { CloseButton { close() } }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { if reader.toggleBookmark() { askNote = true } } label: {
                Label(reader.isBookmarked ? "Remove Bookmark" : "Add Bookmark", systemImage: reader.isBookmarked ? "bookmark.fill" : "bookmark")
            }
            .symbolEffect(.bounce, value: reader.isBookmarked)
            Button { showTools = true } label: {
                Label("Reader Tools", systemImage: (reader.sleepLeft != nil || reader.sleepAtChapterEnd) ? "moon.zzz.fill" : "moon.zzz")
            }
            Menu {
                if loaded.format == .epub {
                    Button("Listen", systemImage: "speaker.wave.2") { book?.listen() }
                    Button("Contents", systemImage: "list.bullet") { showContents = true }
                    Button("Search", systemImage: "magnifyingglass") { showSearch = true }
                    Button("Text", systemImage: "textformat.size") { showBookSettings = true }
                } else {
                    Button("Chapters", systemImage: "list.bullet") { showChapters = true }
                    Button("Reader Settings", systemImage: "slider.horizontal.3") { showSettings = true }
                }
            } label: { Label("More", systemImage: "ellipsis") }
        }
    }

    // the time left in the chapter and the reading streak, as two small pills under the bar
    @ViewBuilder
    private func pills(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        let left = reader.smoothedLeft
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let streak = reader.streak()
            pillRow(reader, loaded, left: left, streak: streak)
            .font(.footnote.weight(.medium))
            .monospacedDigit()
            .padding(.horizontal, 16)
        }
    }

    // side by side; when the two texts do not both fit they shrink a little, and only the very largest text sizes stack them
    private func pillRow(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded, left: Int64?, streak: StreakStatus?) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Group {
                if let left, left > 0 {
                    let cal = reader.calibration
                    let text = timeLeftText(left, cal, progress: Float(reader.currentIndex) / Float(max(loaded.pageCount, 1)))
                    Label(text, systemImage: "clock")
                        .contentTransition(.numericText(countsDown: true))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassSurface(in: .capsule)
                        .animation(.smooth(duration: 0.45), value: text)
                }
                if let streak, streak.days > 0 || !streak.todayDone {
                    let text = streakText(streak)
                    Label(text, systemImage: "flame.fill")
                        .contentTransition(.numericText(countsDown: !streak.todayDone))
                        .foregroundStyle(streak.atRisk ? Color.orange : Color.primary)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .glassSurface(in: .capsule)
                        .animation(.smooth(duration: 0.45), value: text)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
    }

    private func timeLeftText(_ seconds: Int64, _ cal: Calibration, progress: Float) -> String {
        if cal.accurateAt(progress) { return leftText(seconds).text }
        let range = cal.range(seconds: seconds, progress: progress)
        let lo = max(Int(range.lowerBound / 60), 1), hi = max(Int(range.upperBound / 60), lo)
        return lo == hi ? leftText(seconds).text : String(localized: "\(lo)–\(hi) min left")
    }

    private func streakText(_ s: StreakStatus) -> String {
        if s.todayDone { return String(localized: "\(s.days) day streak") }
        let m = Int(s.secondsToKeep) / 60, sec = Int(s.secondsToKeep) % 60
        return s.days > 0 ? String(localized: "\(s.days) days · \(m):\(String(format: "%02d", sec)) to keep") : String(localized: "\(m):\(String(format: "%02d", sec)) to a streak")
    }

    @ViewBuilder
    private func infoBar(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        let kind: InfoBarKind = loaded.format == .epub ? .book : (loaded.format == .pdf ? .pdf : (reader.layout == .webtoon ? .webtoon : .pages))
        let progress = loaded.pageCount > 0 ? Double(reader.currentIndex + 1) / Double(loaded.pageCount) : nil
        InfoBarView(bar: app.settings.infoBar(kind), title: reader.title, progress: progress, onPhoto: kind != .book)
            .padding(.bottom, ui.chromeVisible ? 0 : 2)
        if app.settings.v.showPageNumber, !ui.chromeVisible, loaded.pageCount > 0 {
            Text("\(reader.currentIndex + 1) / \(loaded.pageCount)")
                .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.8))
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.3), value: reader.currentIndex)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: .capsule)
        }
    }

    // on the last page of the chapter (the last page of the last section, in a book)
    private func atEnd(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> Bool {
        if loaded.format == .epub {
            guard let book else { return false }
            return book.section >= book.sections - 1 && book.page >= book.pageCount - 1
        }
        return reader.currentIndex >= loaded.pageCount - 1
    }

    private func footer(_ reader: ReaderModel, _ loaded: ReaderModel.Loaded) -> some View {
        VStack(spacing: 10) {
            Group {
                if loaded.format == .epub, let book {
                    BookScrubber(book: book, haptics: app.settings.v.haptics)
                } else if loaded.pageCount > 1, loaded.format != .epub {
                    let rtl = reader.layout == .rightToLeft
                    Slider(
                        value: Binding(
                            get: { Double(reader.currentIndex) },
                            set: { jumpTo(Int($0.rounded())) },
                        ),
                        in: 0...Double(loaded.pageCount - 1), step: 1,
                    ) {
                        Text("Page")
                    } minimumValueLabel: {
                        Text("1").monospacedDigit().font(.footnote)
                    } maximumValueLabel: {
                        Text("\(loaded.pageCount)").monospacedDigit().font(.footnote)
                    }
                    .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                    .sensoryFeedback(.selection, trigger: app.settings.v.haptics ? reader.currentIndex : -1)
                    .accessibilityValue("Page \(reader.currentIndex + 1) of \(loaded.pageCount)")
                } else if loaded.pageCount > 0 {
                    Text("\(reader.currentIndex + 1) of \(loaded.pageCount)").font(.footnote.monospacedDigit())
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 10)
            // over a page of text the bar needs something solid behind it, or the track is lost among the lines
            .background(.black.opacity(loaded.format == .epub ? 0.55 : 0), in: .capsule)
            .glassSurface(in: .capsule)
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
    }

    private var warmthOverlay: some View {
        // takes the blue (and some green) out of everything the page shows, instead of laying an orange film over it
        let w = app.settings.v.readerWarmth
        return Color(red: 1, green: 1 - 0.28 * w, blue: 1 - 0.62 * w)
            .blendMode(.multiply)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    // MARK: actions

    private func jumpTo(_ page: Int) {
        if reader?.layout == .webtoon { ui.pageHandler?(page) } else { ui.jumpTo(page) }
        reader?.pageChanged(page)
    }

    private func close() {
        if app.settings.v.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        reader?.flush()
        app.reading = nil
    }

    private func applyBrightness() {
        let value = app.settings.v.readerBrightness
        if value < 0.05 { restoreBrightness(); return }
        if savedBrightness == nil { savedBrightness = UIScreen.main.brightness }
        UIScreen.main.brightness = CGFloat(value)
    }

    private func restoreBrightness() {
        if let savedBrightness { UIScreen.main.brightness = savedBrightness }
        savedBrightness = nil
    }

    private func applyOrientation() {
        switch app.settings.v.readerOrientation {
        case .auto: Orientation.unlock()
        case .portrait: Orientation.lock(.portrait)
        case .landscape: Orientation.lock(.landscape)
        }
    }
}

enum Orientation {
    static func lock(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }

    static func unlock() { lock(.all) }
}
