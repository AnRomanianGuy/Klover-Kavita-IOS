import SwiftUI
import UIKit

// The book on the screen: which sections are laid out, which page of which one is showing, and what the reader is doing in it.
// Sections are built and cut into pages away from the main thread, a section or two ahead of the reader in either direction, so
// turning into the next one is turning a page.
@MainActor
@Observable
final class BookModel: BookPageHost {
    unowned let app: AppModel
    unowned let reader: ReaderModel
    let chapterId: Int
    let sections: Int

    var section = 0
    var page = 0
    var pageCount = 1
    var total = 0
    var loading = true
    var waiting = false
    var toc: [TocEntry] = []
    var selection: SelectionInfo?
    var footnote: String?
    var imageURL: URL?
    var hits: [SearchHit] = []
    var hitIndex = -1
    var searching = false
    var searchQuery = ""
    var activeMatch: (section: Int, index: Int)?
    var language = ""
    var onToggleChrome: () -> Void = {}
    var onNeedNote: (BookHighlight) -> Void = { _ in }
    var aloud: ReadAloud?
    var style: BookStyle?

    // the pager listens to these
    @ObservationIgnored var pagingEnabled: ((Bool) -> Void)?
    @ObservationIgnored var navigate: ((PageSlot, Int, Bool) -> Void)?
    @ObservationIgnored var pagesChanged: (() -> Void)?
    @ObservationIgnored var layoutArrived: ((Int) -> Void)?
    @ObservationIgnored var selectRange: ((Range<Int>) -> Void)?
    private(set) var selectionToken = 0
    private(set) var generation = 0

    @ObservationIgnored private var pageSize: CGSize = .zero
    @ObservationIgnored private var typography: BookTypography?
    @ObservationIgnored private var signature = ""
    @ObservationIgnored private var layouts: [Int: SectionLayout] = [:]
    @ObservationIgnored private var builds: [Int: Task<SectionLayout?, Never>] = [:]
    @ObservationIgnored private var htmlCache: [Int: String] = [:]
    @ObservationIgnored private var imageSizes: [String: CGSize] = [:]
    @ObservationIgnored private var seen: [Int: Int] = [:]
    @ObservationIgnored private var lastOffset = -1
    @ObservationIgnored private var started = false
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private var markCache: [Int: [BookMark]] = [:]
    @ObservationIgnored private var speech: Range<Int>?
    @ObservationIgnored var pendingMatch: SearchHit?

    init(app: AppModel, reader: ReaderModel, loaded: ReaderModel.Loaded) {
        self.app = app
        self.reader = reader
        chapterId = loaded.chapterId
        sections = max(loaded.info.pages, 1)
    }

    var settings: SettingsValues { reader.prefs }
    var hasStarted: Bool { !loading || section > 0 || total > 0 }

    func close() {
        guard !closed else { return }
        closed = true
        opening?.cancel()
        builds.values.forEach { $0.cancel() }
        aloud?.stop()
    }

    // MARK: the pages' look

    // the look is the settings and the page; when neither changed, nothing is laid out again
    func updateLook(style new: BookStyle, pageSize size: CGSize, traits: UITraitCollection) {
        style = new
        pageSize = size
        guard size.width > 0, size.height > 0 else { return }
        let typo = makeTypography(new, size, traits)
        let sig = Self.signature(typo, new) + "|\(traits.userInterfaceStyle.rawValue)"
        guard sig != signature else { return }
        let first = typography == nil
        let place = layouts[section].map { $0.plainOffset(ofPage: page) }
        signature = sig
        typography = typo
        generation += 1
        builds.values.forEach { $0.cancel() }
        builds = [:]
        layouts = [:]
        markCache = [:]
        if first { if started { begin() } } else if hasStarted { open(section: section, position: .offset(place ?? 0), animated: false) }
    }

    private func makeTypography(_ s: BookStyle, _ size: CGSize, _ traits: UITraitCollection) -> BookTypography {
        let v = s.values
        let palette = s.palette
        let left = CGFloat(v.bookMargin) + s.insets.left, right = CGFloat(v.bookMargin) + s.insets.right
        let top = CGFloat(v.bookTopPad) + s.insets.top, bottom = CGFloat(v.bookBottomPad) + s.insets.bottom
        let rect = CGRect(x: left, y: top, width: max(size.width - left - right, 80), height: max(size.height - top - bottom, 80)).integral
        var typography = BookTypography(
            baseSize: 18 * CGFloat(v.bookFontScale), family: v.bookFont, customFont: v.bookFontFile, weight: v.bookWeight.value,
            lineHeight: CGFloat(v.bookLineSpacing), justify: v.bookJustify, hyphenate: v.bookHyphenate, indent: v.bookIndent,
            paragraphGap: CGFloat(v.bookParagraphs.em ?? 0.6), letterSpacing: CGFloat(v.bookLetterSpacing), wordSpacing: CGFloat(v.bookWordSpacing),
            bookStyles: v.bookStyles, text: UIColor(palette.text).resolvedColor(with: traits), link: UIColor(palette.link).resolvedColor(with: traits),
            language: language.isEmpty ? Locale.current.language.languageCode?.identifier ?? "en" : language, page: size, textRect: rect)
        typography.vertical = v.verticalText
        typography.verticalEnglish = v.verticalEnglish
        return typography
    }

    private static func signature(_ t: BookTypography, _ s: BookStyle) -> String {
        "\(t.baseSize)|\(t.family.rawValue)|\(t.customFont)|\(t.weight)|\(t.lineHeight)|\(t.justify)|\(t.hyphenate)|\(t.indent)|\(t.paragraphGap)|\(t.letterSpacing)|\(t.wordSpacing)|\(t.bookStyles)|\(t.textRect)|\(t.language)|\(t.vertical)|\(t.verticalEnglish)|\(s.values.bookTheme.rawValue)|\(BookPalette.appearance(s.values.themeMode).rawValue)|\(s.values.bookCustomText)|\(s.values.bookCustomBackground)|\(s.values.bookCustomLink)"
    }

    var background: UIColor { UIColor(style?.palette.background ?? .black) }
    var accent: UIColor { UIColor(Color.accentColor) }

    // MARK: opening

    func start(language: String) async {
        guard !started else { return }
        started = true
        if !language.isEmpty { self.language = language }
        Task { if let toc = try? await reader.app.reader.bookToc(chapterId) { self.toc = toc } }
        reader.loadBookWords()
        begin()
    }

    private func begin() {
        guard typography != nil else { return }
        let start = reader.loaded?.startIndex ?? 0
        let places = reader.services.places
        var position: BookPosition = .start
        if let id = reader.startScrollId { position = .scrollId(id) }
        else if places.speech(chapterId, start) >= 0 { position = .offset(places.speech(chapterId, start)) }
        else if places.fraction(chapterId, start) > 0 { position = .fraction(places.fraction(chapterId, start)) }
        open(section: start, position: position, animated: false)
    }

    func open(section target: Int, position: BookPosition = .start, animated: Bool = true) {
        let n = min(max(target, 0), sections - 1)
        opening?.cancel()
        let delay = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.waiting = true }
        }
        opening = Task { [weak self] in
            guard let self else { return }
            let layout = await self.layout(of: n)
            delay.cancel()
            guard !Task.isCancelled else { return }
            self.waiting = false
            guard let layout else { self.loading = false; return }
            let p = self.pageFor(position, in: layout)
            let direction = n > self.section || (n == self.section && p > self.page) ? 1 : -1
            self.go(PageSlot(section: n, page: p), direction: direction, animated: animated && !self.loading)
        }
    }

    private func go(_ slot: PageSlot, direction: Int, animated: Bool) {
        var slot = slot
        if spread, slot.page > 0 { slot.page -= slot.page % 2 }
        navigate?(slot, direction, animated)
        if navigate == nil { pendingSlot = slot }
    }

    @ObservationIgnored var pendingSlot: PageSlot?
    // two pages side by side, as a foldable held open like a book shows them: a spread starts on an even page, and a section's pages are
    // paired from its first
    @ObservationIgnored var spread = false
    private var step: Int { spread ? 2 : 1 }

    private func pageFor(_ position: BookPosition, in layout: SectionLayout) -> Int {
        let pages = layout.pageCount
        switch position {
        case .start: return 0
        case .end: return pages - 1
        case .fraction(let f): return min(max(Int((f * Double(pages)).rounded(.down)), 0), pages - 1)
        case .offset(let o): return min(max(layout.page(ofPlain: o), 0), pages - 1)
        case .anchor(let id): return layout.section.anchors[id].map { min(layout.page(ofPlain: $0.lowerBound), pages - 1) } ?? 0
        case .scrollId(let id): return layout.section.offset(ofScrollId: id).map { min(layout.page(ofPlain: $0), pages - 1) } ?? 0
        }
    }

    // MARK: laying out

    func layout(for n: Int) -> SectionLayout? { layouts[n] }

    func layout(of n: Int) async -> SectionLayout? {
        if let hit = layouts[n] { return hit }
        return await build(n).value
    }

    @discardableResult
    func build(_ n: Int) -> Task<SectionLayout?, Never> {
        if let task = builds[n] { return task }
        let gen = generation
        let task = Task { [weak self] () -> SectionLayout? in
            guard let self, n >= 0, n < self.sections, let typo = self.typography, let html = await self.html(for: n) else { return nil }
            var sizes = self.imageSizes
            var built = await Task.detached(priority: .userInitiated) { () -> (BookSection, SectionLayout?) in
                let s = SectionBuilder.build(html: html, typography: typo, imageSizes: sizes)
                return (s, s.imageSources.allSatisfy { sizes[$0] != nil } ? SectionLayout(section: s, typography: typo) : nil)
            }.value
            if built.1 == nil {
                // what the pictures measure is needed before the text can be cut into pages
                let missing = Set(built.0.imageSources.filter { sizes[$0] == nil })
                let found = await self.measure(missing)
                for (k, v) in found { self.imageSizes[k] = v; sizes[k] = v }
                let known = sizes
                built = await Task.detached(priority: .userInitiated) {
                    let s = SectionBuilder.build(html: html, typography: typo, imageSizes: known)
                    return (s, SectionLayout(section: s, typography: typo))
                }.value
            }
            guard !Task.isCancelled, gen == self.generation, let layout = built.1 else { return nil }
            self.layouts[n] = layout
            self.seen[n] = layout.section.length
            if n == self.section + 1 || n == self.section - 1 { self.prerender() }
            if n == self.section { self.reader.noteBookSections(Array(self.seen.values), sections: self.sections) }
            self.layoutArrived?(n)
            return layout
        }
        builds[n] = task
        return task
    }

    // sizes of the pictures, all at once, but not for longer than a reader will wait
    private func measure(_ sources: Set<String>) async -> [String: CGSize] {
        await withTaskGroup(of: (String, CGSize?).self) { group in
            for src in sources {
                group.addTask { [weak self] in
                    guard let self, let url = await self.imageURL(for: src) else { return (src, nil) }
                    return (src, await ImagePipeline.shared.dimensions(of: url))
                }
            }
            group.addTask { try? await Task.sleep(for: .seconds(2.5)); return ("", nil) }
            var found: [String: CGSize] = [:]
            var finished = 0
            for await (src, size) in group {
                if src.isEmpty { group.cancelAll(); break }
                if let size { found[src] = size }
                finished += 1
                if finished == sources.count { group.cancelAll(); break }
            }
            return found
        }
    }

    private func html(for n: Int) async -> String? {
        if let c = htmlCache[n] { return c }
        if let local = app.downloads.bookSection(chapterId, n) { htmlCache[n] = local; return local }
        guard let fetched = try? await app.reader.bookPage(chapterId: chapterId, page: n) else { return nil }
        htmlCache[n] = fetched
        if htmlCache.count > 8, let far = htmlCache.keys.first(where: { abs($0 - n) > 3 }) { htmlCache[far] = nil }
        return fetched
    }

    // the sections round the one being read are ready before they are asked for; the far ones are let go
    private func keepNear() {
        for n in [section + 1, section - 1, section + 2, section - 2] where n >= 0 && n < sections { build(n) }
        for k in layouts.keys where abs(k - section) > 3 { layouts[k] = nil; builds[k] = nil; markCache[k] = nil }
    }

    // MARK: pictures

    func imageURL(for src: String) -> URL? {
        guard let comps = URLComponents(string: src) else { return nil }
        guard let file = comps.queryItems?.first(where: { $0.name == "file" })?.value else {
            return src.lowercased().hasPrefix("http") ? URL(string: src) : nil
        }
        let id = Int(comps.path.split(separator: "/").drop { $0.lowercased() != "book" }.dropFirst().first ?? "") ?? chapterId
        if let local = app.downloads.bookResourceURL(id, file: file) { return local }
        guard let session = app.session else { return nil }
        return ServerURLs(session: session).bookResource(chapterId: id, file: file)
    }

    func image(src: String, maxPixel: CGFloat, ready: @escaping () -> Void) -> UIImage? {
        guard let url = imageURL(for: src) else { return nil }
        let target = ImagePipeline.Target.longest(maxPixel.rounded())
        if let hit = ImagePipeline.shared.cached(url, target: target) { return hit }
        Task { if await ImagePipeline.shared.image(for: url, target: target) != nil { ready() } }
        return nil
    }

    // MARK: where the reader is

    // a page came to rest on the screen
    func pageShown(section n: Int, page p: Int) {
        let changed = n != section
        if !changed, p == page, !loading { return }
        section = n
        page = p
        loading = false
        if let layout = layouts[n] { pageCount = layout.pageCount; total = layout.section.length }
        if changed { lastOffset = -1; reader.noteBookSections(Array(seen.values), sections: sections) }
        moved()
        keepNear()
        prerender()
        if changed { Task { await aloud?.sectionChanged() }; pagesChanged?() }
    }

    // the text of the pages round this one is drawn ahead, away from the main thread
    private func prerender() {
        guard let l = layouts[section] else { return }
        let scale = UIScreen.main.scale
        var targets: [(SectionLayout, Int)] = []
        for d in [1, -1, 2] {
            let p = page + d
            if p >= 0, p < l.pageCount { targets.append((l, p)) }
            else if p >= l.pageCount, let n = layouts[section + 1] { targets.append((n, p - l.pageCount)) }
            else if p < 0, let b = layouts[section - 1] { targets.append((b, b.pageCount + p)) }
        }
        for (layout, p) in targets { layout.prerender(page: p, scale: scale) }
    }

    private func moved() {
        guard let layout = layouts[section] else { return }
        let offset = layout.plainOffset(ofPage: page)
        let moved = lastOffset >= 0 && offset > lastOffset ? offset - lastOffset : 0
        lastOffset = offset
        let fraction = pageCount > 1 ? Double(page) / Double(pageCount) : 0
        reader.bookMoved(.init(section: section, sections: sections, offset: offset, total: layout.section.length, charsMoved: moved, fraction: fraction,
                               onLastScreen: page >= pageCount - 1, scrollId: layout.section.scrollId(at: offset)), seenSizes: seen)
    }

    func next() {
        if page + step < pageCount { go(PageSlot(section: section, page: page + step), direction: 1, animated: true) }
        else if section < sections - 1 { open(section: section + 1, position: .start) }
    }

    func previous() {
        if page > 0 { go(PageSlot(section: section, page: max(page - step, 0)), direction: -1, animated: true) }
        else if section > 0 { open(section: section - 1, position: .end) }
    }

    func goTo(page p: Int, animated: Bool) {
        var target = min(max(p, 0), pageCount - 1)
        if spread { target -= target % 2 }
        guard target != page else { return }
        go(PageSlot(section: section, page: target), direction: target > page ? 1 : -1, animated: animated)
    }

    func tapped(x: CGFloat, y: CGFloat) {
        let s = settings
        guard s.tapZones else { onToggleChrome(); return }
        let edge = CGFloat(s.tapZoneSize.edge)
        // in columns the book is read from the right, so the left edge goes forward
        let flip = s.invertTapZones != (layouts[section]?.section.vertical == true)
        if x < edge { flip ? next() : previous() }
        else if x > 1 - edge { flip ? previous() : next() }
        else { onToggleChrome() }
    }

    // MARK: links and notes

    func linked(_ link: LinkInfo, in text: BookSection) {
        if let url = link.url.flatMap(URL.init) { UIApplication.shared.open(url); return }
        if let target = link.page, target != section {
            open(section: target, position: link.anchor.map { BookPosition.anchor($0) } ?? .start)
            return
        }
        guard let anchor = link.anchor else { return }
        if let range = text.anchors[anchor] {
            if link.noteref {
                var r = range
                if r.count < 2 { r = text.paragraph(around: r.lowerBound) }
                let note = text.nsText.substring(with: NSRange(location: r.lowerBound, length: min(r.count, text.length - r.lowerBound))).trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty { footnote = note; return }
            }
            if let layout = layouts[section] { goTo(page: layout.page(ofPlain: range.lowerBound), animated: true) }
        }
    }

    func openImage(src: String) { imageURL = imageURL(for: src) }
    func openContents(_ entry: TocEntry) { open(section: entry.page, position: .start) }
    func goTo(highlight h: BookHighlight) { open(section: h.section, position: .offset(h.from)) }

    // MARK: marks: highlights, search matches and the sentence being read

    var highlightsHere: [BookHighlight] { reader.services.highlights.items.filter { $0.chapterId == chapterId && $0.section == section } }
    var allHighlights: [BookHighlight] { reader.services.highlights.items.filter { $0.chapterId == chapterId }.sorted { ($0.section, $0.from) < ($1.section, $1.from) } }

    func marks(forSection n: Int) -> [BookMark] {
        if let hit = markCache[n] { return hit }
        guard let layout = layouts[n] else { return [] }
        var out: [BookMark] = []
        for h in reader.services.highlights.items where h.chapterId == chapterId && h.section == n {
            if let r = h.anchored(in: layout.section.text) { out.append(BookMark(kind: .highlight(color: h.color, id: h.id), range: r)) }
        }
        if let match = activeMatch, !searchQuery.isEmpty, match.section == n || !hits.isEmpty {
            for (i, r) in Self.find(searchQuery, in: layout.section.nsText).enumerated() {
                out.append(BookMark(kind: i == match.index && match.section == n ? .searchActive : .search, range: r))
            }
        }
        if let speech, n == section { out.append(BookMark(kind: .speech, range: speech)) }
        markCache[n] = out
        return out
    }

    func applyMarks() async { refreshMarks() }

    func refreshMarks() {
        markCache = [:]
        pagesChanged?()
    }

    static func find(_ query: String, in text: NSString) -> [Range<Int>] {
        let q = query.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
        guard !q.isEmpty else { return [] }
        var found: [Range<Int>] = []
        var from = 0
        let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        while from < text.length, found.count < 2000 {
            let r = text.range(of: q, options: options, range: NSRange(location: from, length: text.length - from))
            if r.location == NSNotFound { break }
            found.append(r.location..<(r.location + r.length))
            from = r.location + max(r.length, 1)
        }
        return found
    }

    // the sentence being read aloud; the page it is on is returned so the reader can follow
    @discardableResult
    func setSpeech(_ range: Range<Int>?) -> Int? {
        speech = range
        markCache[section] = nil
        pagesChanged?()
        guard let range, let layout = layouts[section] else { return nil }
        return layout.page(ofPlain: range.lowerBound)
    }

    func sectionText() -> String { layouts[section]?.section.text ?? "" }

    // MARK: selection

    func selectionChanged(_ info: SelectionInfo?) { selection = info }
    func setPaging(_ on: Bool) { pagingEnabled?(on) }

    func clearSelection() {
        selectionToken += 1
        selection = nil
        pagesChanged?()
    }

    func highlightSelection(color: Int) {
        guard let sel = selection, let info = reader.loaded?.info else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        reader.services.highlights.add(BookHighlight(
            id: now, chapterId: chapterId, seriesId: info.seriesId, seriesName: info.seriesName ?? "", title: reader.title, section: section,
            from: sel.from, until: sel.until, text: String(sel.text.prefix(600)), color: color, note: "", at: now))
        clearSelection()
        refreshMarks()
    }

    func noteSelection() {
        guard let sel = selection, let info = reader.loaded?.info else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let h = reader.services.highlights.add(BookHighlight(
            id: now, chapterId: chapterId, seriesId: info.seriesId, seriesName: info.seriesName ?? "", title: reader.title, section: section,
            from: sel.from, until: sel.until, text: String(sel.text.prefix(600)), color: 0, note: "", at: now))
        clearSelection()
        refreshMarks()
        onNeedNote(h)
    }

    func tappedHighlight(_ id: Int64) {
        if let h = reader.services.highlights.items.first(where: { $0.id == id }) { onNeedNote(h) }
    }

    // wider: a sentence, then the paragraph
    func extend(_ level: Int) {
        guard let sel = selection, let layout = layouts[section] else { return }
        let text = layout.section.nsText
        var from = sel.from, until = sel.until
        if level == 1 {
            let enders = try? NSRegularExpression(pattern: "[.!?。！？…][\"')\\]”’]*\\s")
            var start = 0
            enders?.enumerateMatches(in: text as String, range: NSRange(location: 0, length: min(from, text.length))) { m, _, _ in if let m { start = m.range.location + m.range.length } }
            from = start
            if let m = enders?.firstMatch(in: text as String, range: NSRange(location: min(until, text.length), length: max(text.length - until, 0))) {
                until = m.range.location + (text.substring(with: m.range) as NSString).trimmingCharacters(in: .whitespacesAndNewlines).count
            } else { until = text.length }
        } else {
            let p = layout.section.paragraph(around: from)
            from = p.lowerBound
            until = max(layout.section.paragraph(around: max(until - 1, from)).upperBound, until)
        }
        let r = max(from, 0)..<min(max(until, from + 1), text.length)
        selection = SelectionInfo(from: r.lowerBound, until: r.upperBound, text: text.substring(with: NSRange(location: r.lowerBound, length: r.count)), rect: .zero)
        selectRange?(r)
    }

    func menuActions() -> [UIMenuElement] {
        guard selection != nil else { return [] }
        return [
            UIAction(title: String(localized: "Listen"), image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in
                guard let self, let s = self.selection else { return }
                self.clearSelection()
                self.listen(from: s.from)
            },
            UIAction(title: String(localized: "Highlight"), image: UIImage(systemName: "highlighter")) { [weak self] _ in self?.highlightSelection(color: 0) },
            UIAction(title: String(localized: "Note"), image: UIImage(systemName: "note.text")) { [weak self] _ in self?.noteSelection() },
        ]
    }

    func listen(from offset: Int = 0) {
        let r = aloud ?? ReadAloud(book: self)
        aloud = r
        Task { await r.start(from: offset) }
    }

    // MARK: search

    func search(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        searchQuery = q
        hits = []; hitIndex = -1
        guard q.count >= 2, let typo = typography else { searching = false; refreshMarks(); return }
        searching = true
        defer { searching = false }
        for n in 0..<sections {
            if Task.isCancelled || searchQuery != q { return }
            let text: NSString
            if let l = layouts[n] { text = l.section.nsText }
            else if let html = await html(for: n) {
                let sizes = imageSizes
                text = NSString(string: await Task.detached(priority: .utility) { SectionBuilder.build(html: html, typography: typo, imageSizes: sizes).text }.value)
            } else { continue }
            for (i, r) in Self.find(q, in: text).enumerated() where hits.count < 2000 {
                let from = max(r.lowerBound - 36, 0), to = min(r.upperBound + 48, text.length)
                let snippet = text.substring(with: NSRange(location: from, length: to - from)).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                hits.append(SearchHit(section: n, index: i, snippet: snippet, query: q))
            }
        }
    }

    func show(hit: SearchHit, at index: Int) {
        hitIndex = index
        searchQuery = hit.query
        activeMatch = (hit.section, hit.index)
        markCache = [:]
        Task {
            guard let layout = await layout(of: hit.section) else { return }
            let ranges = Self.find(hit.query, in: layout.section.nsText)
            let p = ranges[safe: hit.index].map { layout.page(ofPlain: $0.lowerBound) } ?? 0
            pagesChanged?()
            if hit.section == section { goTo(page: p, animated: true) } else { open(section: hit.section, position: .offset(ranges[safe: hit.index]?.lowerBound ?? 0)) }
        }
    }

    func stepHit(_ delta: Int) {
        guard !hits.isEmpty else { return }
        let i = (hitIndex + delta + hits.count) % hits.count
        show(hit: hits[i], at: i)
    }

    func clearSearch() { searchQuery = ""; hits = []; hitIndex = -1; activeMatch = nil; refreshMarks() }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

