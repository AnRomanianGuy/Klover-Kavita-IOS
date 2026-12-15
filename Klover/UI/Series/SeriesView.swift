import SwiftUI

// A volume, a chapter or a special as one tile in the grid
// how far the series page has scrolled, kept apart from the page so that scrolling redraws only the wash
@MainActor
@Observable
final class WashFade {
    var offset: CGFloat = 0
}

private struct SeriesWash: View {
    let color: Color?
    let fade: WashFade
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // full strength at the top, gone by the time the cover has scrolled out
        let visible = max(0, 1 - fade.offset / 380)
        let top = scheme == .dark ? 0.62 : 0.66
        LinearGradient(
            stops: [
                .init(color: (color ?? .clear).opacity(top), location: 0),
                .init(color: (color ?? .clear).opacity(top * 0.5), location: 0.42),
                .init(color: (color ?? .clear).opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom,
        )
        .frame(height: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(visible)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct InnerOpen: Identifiable {
    let tile: Tile
    let items: [InnerChapter]
    var id: String { tile.id }
}

struct Tile: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let cover: URL?
    let progress: Double?
    let chapterId: Int
    var volumeId: Int?
    var chapters: [ChapterDto]
    var isRead: Bool { progress ?? 0 >= 1 }
}

@MainActor
@Observable
final class SeriesModel {
    let id: Int
    var series: SeriesDto?
    var meta: SeriesMetadataDto?
    var detail: Loadable<SeriesDetailDto> = .loading
    var resume: ChapterDto?
    var actionError: String?
    // volume id -> the cover MangaDex has for it, for the volumes whose own cover is to be swapped
    var coverOverrides: [Int: URL] = [:]
    // the colour of the cover, washed softly behind the top of the page
    var wash: Color?
    // single-file volume tile id -> the chapters found inside it (empty when none could be told)
    private var inner: [String: [InnerChapter]] = [:]

    init(id: Int) { self.id = id }

    // MangaDex is asked only for libraries it can know, never with data saver on (covers), and never for the built-in demo library
    private func lookupAllowed(_ app: AppModel) async -> Bool {
        guard let series, let session = app.session, URL(string: session.serverUrl)?.host != DemoLibrary.host else { return false }
        let kind = (try? await app.library.libraries())?.first { $0.id == series.libraryId }?.kind
        return asksMangaDex(kind)
    }

    private var lookupTitles: [String] { [series?.name, series?.originalName, series?.localizedName].compactMap { $0 } }

    // whole volume numbers only: those are what MangaDex can be matched on
    private func volumeNumber(_ volume: VolumeDto) -> Int? { volume.minNumber >= 1 && volume.minNumber == volume.minNumber.rounded() ? Int(volume.minNumber) : nil }

    func loadWash(_ app: AppModel) async {
        guard wash == nil, let url = app.urls?.seriesCover(id), let image = await ImagePipeline.shared.image(for: url, maxPixel: 64) else { return }
        let color = await Task.detached { image.washColor() }.value
        withAnimation(.smooth(duration: 0.6)) { wash = color.map(Color.init(uiColor:)) }
    }

    func loadCovers(_ app: AppModel) async {
        let level = app.settings.v.mangaDexCovers
        guard level != .off, !app.settings.v.dataSaver, case .ready(let detail) = detail, await lookupAllowed(app) else { coverOverrides = [:]; return }
        let numbered = detail.volumes.compactMap { v in volumeNumber(v).map { (id: v.id, number: $0) } }
        guard !numbered.isEmpty, let remote = await MangaDexLookup.shared.volumeCovers(titles: lookupTitles, network: true) else { coverOverrides = [:]; return }
        let wanted = numbered.compactMap { v in remote[v.number].flatMap(URL.init(string:)).map { (id: v.id, url: $0) } }
        var found: [Int: URL] = [:]
        await withTaskGroup(of: (Int, URL)?.self) { group in
            for item in wanted {
                let own = app.urls?.volumeCover(item.id)
                group.addTask {
                    // "Pages only" leaves a real cover alone; a cover that cannot be loaded counts as a page
                    if level == .pages, let own, let result = await ImagePipeline.shared.cover(for: own, maxPixel: 200), !result.verdict.mangaPage { return nil }
                    return (item.id, item.url)
                }
            }
            for await swap in group { if let swap { found[swap.0] = swap.1 } }
        }
        coverOverrides = found
    }

    // the chapters inside a volume that is one file: the names of its pages first, then what MangaDex says each has; empty when not known
    func innerChapters(_ app: AppModel, tile: Tile) async -> [InnerChapter] {
        if let kept = inner[tile.id] { return kept }
        guard tile.chapters.count == 1, let file = tile.chapters.first, let volumeId = tile.volumeId else { return [] }
        var known = app.downloads.info(file.id)
        if known == nil { known = try? await app.reader.chapterInfo(file.id) }
        if let info = known {
            let named = detectInnerChapters(info)
            if !named.isEmpty { inner[tile.id] = named; return named }
        } else {
            return []
        }
        guard app.settings.v.chapterLookup, case .ready(let detail) = detail, let volume = detail.volumes.first(where: { $0.id == volumeId }),
              let number = volumeNumber(volume), await lookupAllowed(app) else { return [] }
        let found = await MangaDexLookup.shared.volumeChapters(titles: lookupTitles, volume: number, network: !app.settings.v.incognito)
        let result = estimateInnerChapters(found ?? [], filePages: file.pages)
        // a request that got no answer is not kept for the session either, so the next tap asks again
        if found != nil || app.settings.v.incognito { inner[tile.id] = result }
        return result
    }

    func load(_ app: AppModel) async {
        let repo = app.library
        async let s = try? await repo.series(id)
        async let m = try? await repo.seriesMetadata(id)
        async let r = try? await repo.continuePoint(id)
        async let d = (try? await loadable { try await repo.seriesDetail(self.id) }) ?? .loading
        let (series, meta, resume, detail) = await (s, m, r, d)
        self.series = series ?? self.series
        self.meta = meta ?? self.meta
        self.resume = resume ?? self.resume
        // marks still waiting for the server are shown as if they had gone through
        if case .ready(let loaded) = detail {
            self.detail = .ready(applyPending(loaded, seriesId: id, pending: app.services.markQueue.pending))
        } else {
            self.detail = detail
        }
    }

    func mark(_ app: AppModel, tile: Tile? = nil, read: Bool) async {
        if let tile, let volumeId = tile.volumeId { await app.mark(.volume, seriesId: id, id: volumeId, read: read) }
        else if let tile { await app.mark(.chapter, seriesId: id, id: tile.chapterId, read: read) }
        else { await app.mark(.series, seriesId: id, read: read) }
        await load(app)
    }

    func markChapter(_ app: AppModel, _ chapter: ChapterDto, read: Bool) async {
        await app.mark(.chapter, seriesId: id, id: chapter.id, read: read)
        await load(app)
    }
}

struct SeriesView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.coverNamespace) private var namespace
    let route: SeriesRoute
    @State private var vm: SeriesModel
    @State private var summaryExpanded = false
    @State private var openTile: Tile?
    @State private var openInner: InnerOpen?
    @State private var lookingUp: String?
    @State private var showTrack = false
    @State private var fade = WashFade()

    init(route: SeriesRoute) {
        self.route = route
        _vm = State(initialValue: SeriesModel(id: route.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                switch vm.detail {
                case .loading: SkeletonTiles()
                case .failed(let error): SectionFailure(error: error) { Task { await vm.load(model) } }
                case .ready(let detail): tiles(detail)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        // the cover's colour behind the whole top of the screen, status bar and Dynamic Island included; it fades as the page scrolls
        .background { SeriesWash(color: vm.wash, fade: fade) }
        .onScrollGeometryChange(for: CGFloat.self) { max($0.contentOffset.y + $0.contentInsets.top, 0) } action: { _, y in fade.offset = y }
        .tabBarScroll()
        .navigationBarTitleDisplayMode(.inline)
        .zoomTransition(source: route.origin, enabled: settings.v.coverFlight, namespace: namespace)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Mark Series as Read", systemImage: "checkmark.circle") { Task { await vm.mark(model, read: true) } }
                    Button("Mark Series as Unread", systemImage: "circle") { Task { await vm.mark(model, read: false) } }
                    let inWant = model.wantToRead.contains(route.id)
                    Divider()
                    Button("Download All", systemImage: "arrow.down.circle") { Task { if let series = vm.series { await model.downloads.enqueueSeries(series) } } }
                    Button("Download Unread", systemImage: "arrow.down.circle.dotted") { Task { if let series = vm.series { await model.downloads.enqueueSeries(series, onlyUnread: true) } } }
                    if !seriesEntries.isEmpty {
                        Button("Remove Downloads", systemImage: "trash", role: .destructive) { model.downloads.removeSeries(route.id) }
                    }
                    if Tracker.available { Button("Track on AniList", systemImage: "chart.line.uptrend.xyaxis") { showTrack = true } }
                    Divider()
                    Button(inWant ? "Remove from Want to Read" : "Add to Want to Read", systemImage: inWant ? "bookmark.slash" : "bookmark") {
                        Task { await model.setWantToRead(route.id, add: !inWant) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .task { await vm.loadWash(model) }
        .task(id: "\(settings.v.mangaDexCovers)-\(settings.v.dataSaver)") {
            await vm.load(model)
            await vm.loadCovers(model)
        }
        .refreshable { await vm.load(model); await vm.loadCovers(model) }
        .onChange(of: model.reading == nil) { _, closed in
            if closed { Task { await vm.load(model) } }
        }
        .sheet(isPresented: $showTrack) { TrackSheet(seriesId: route.id, seriesName: vm.series?.title ?? route.title) }
        .sheet(item: $openTile) { tile in
            VolumeSheet(tile: tile, vm: vm)
        }
        .sheet(item: $openInner) { open in
            VolumeSheet(tile: open.tile, vm: vm, inner: open.items)
        }
        .alert("Something Went Wrong", isPresented: Binding(get: { vm.actionError != nil }, set: { if !$0 { vm.actionError = nil } })) {
            Button("OK") {}
        } message: { Text(vm.actionError ?? "") }
    }

    // MARK: header

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                cover.frame(width: 200)
                info
            }
            .frame(minWidth: 520)
            VStack(spacing: 20) {
                cover.frame(width: 180)
                info
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var cover: some View {
        CoverView(url: model.urls?.seriesCover(route.id), title: route.title, radius: 16)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 12) {
            let series = vm.series
            Text(series?.title ?? route.title)
                .font(.title.bold())
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            let others = [series?.localizedName, series?.originalName].compactMap { $0 }
                .filter { !$0.isEmpty && $0 != series?.name }
            if !others.isEmpty {
                Text(NSOrderedSet(array: others).array.compactMap { $0 as? String }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            FlowLayout {
                ForEach(chips, id: \.self) { InfoChip(text: $0) }
            }
            if let writers = vm.meta?.writers.map(\.name).filter({ !$0.isEmpty }), !writers.isEmpty {
                Text("By \(writers.joined(separator: ", "))").font(.subheadline).foregroundStyle(.secondary)
            }
            if let summary = vm.meta?.summary.plainText.nonEmpty { summaryBlock(summary) }
            if let series, series.pages > 0, series.pagesRead > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: series.progress)
                    Text("\(series.pagesRead) of \(series.pages) pages").font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let resume = vm.resume {
                Button { model.reading = ReaderTarget(chapterId: resume.id) } label: {
                    Label((vm.series?.pagesRead ?? 0) > 0 ? "Continue Reading" : "Start Reading", systemImage: "book.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }
        }
    }

    private var chips: [String] {
        var out: [String] = []
        if let lib = vm.series?.libraryName, !lib.isEmpty { out.append(lib) }
        if let format = vm.series?.contentFormat { out.append(label(of: format)) }
        if let year = vm.meta?.releaseYear, year > 0 { out.append(String(year)) }
        if let status = vm.meta?.publicationStatus, let name = publicationStatuses.first(where: { $0.id == status })?.label { out.append(name) }
        out += vm.meta?.genres.map(\.title).filter { !$0.isEmpty } ?? []
        return out
    }

    private func label(of format: ContentFormat) -> String {
        switch format {
        case .epub: String(localized: "Book")
        case .pdf: String(localized: "PDF")
        case .image, .archive: String(localized: "Comic / Manga")
        case .unknown: String(localized: "Unknown format")
        }
    }

    private func summaryBlock(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(.body)
                .lineLimit(summaryExpanded ? nil : 4)
            Button(summaryExpanded ? "Less" : "More") { withAnimation { summaryExpanded.toggle() } }
                .font(.subheadline.weight(.semibold))
        }
    }

    // MARK: tiles

    @ViewBuilder
    private func tiles(_ detail: SeriesDetailDto) -> some View {
        let volumes = detail.volumes.map(volumeTile)
        let chapters = detail.chapters.map { chapterTile($0) }
        let specials = detail.specials.map { chapterTile($0) }
        if !volumes.isEmpty { tileSection("Volumes", volumes) }
        if !chapters.isEmpty { tileSection("Chapters", chapters) }
        if !specials.isEmpty { tileSection("Specials", specials) }
    }

    private func tileSection(_ title: LocalizedStringKey, _ tiles: [Tile]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 14, alignment: .top)], spacing: 18) {
                ForEach(tiles) { tile in
                    Button { tap(tile) } label: { tileView(tile) }
                        .buttonStyle(PressableStyle())
                        .scrollTransition(.animated(.smooth)) { content, phase in
                            content.scaleEffect(phase.isIdentity ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.55)
                        }
                        .contextMenu {
                            let b = badge(tile)
                            Button(b == .done || { if case .active = b { return true } else { return false } }() ? "Remove Download" : "Download",
                                   systemImage: b == .done ? "trash" : "arrow.down.circle") { toggleDownload(tile) }
                            if !tile.isRead {
                                Button("Mark as Read", systemImage: "checkmark.circle") { Task { await vm.mark(model, tile: tile, read: true) } }
                            }
                            if tile.progress != nil {
                                Button("Mark as Unread", systemImage: "circle") { Task { await vm.mark(model, tile: tile, read: false) } }
                            }
                        }
                }
            }
        }
    }

    private func tileView(_ tile: Tile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverView(url: tile.cover, title: tile.title)
                .overlay(alignment: .bottom) { if let p = tile.progress, p < 1 { CoverProgress(value: p) } }
                .overlay { if lookingUp == tile.id { ProgressView().tint(.white).padding(14).background(.black.opacity(0.45), in: .circle) } }
                .overlay(alignment: .topTrailing) {
                    if tile.isRead {
                        Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .tint).padding(6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if settings.v.downloadBadges { DownloadBadgeView(badge: badge(tile)) }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(tile.title).font(.subheadline.weight(.medium)).lineLimit(1).foregroundStyle(.primary)
                Text(tile.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var seriesEntries: [DownloadEntry] { model.downloads.entries.filter { $0.seriesId == route.id } }

    private func badge(_ tile: Tile) -> DownloadBadge {
        summarizeDownloads(tile.chapters.map { model.downloads.entry($0.id) })
    }

    private func toggleDownload(_ tile: Tile) {
        let b = badge(tile)
        let ids = tile.chapters.map(\.id)
        if b == .done { model.downloads.remove(ids); return }
        if case .active = b { model.downloads.remove(ids); return }
        guard let series = vm.series else { return }
        model.downloads.enqueue(tile.chapters.map {
            chapterRequest(series, $0, title: tile.chapters.count > 1 ? "\(tile.title) · \(numberedTitle(String(localized: "Chapter"), $0.number))" : tile.title, volumeOrder: 0)
        })
    }

    private func tap(_ tile: Tile) {
        if tile.volumeId != nil, tile.chapters.count > 1 { openTile = tile; return }
        // a volume that is one file: when its page names (or MangaDex) say it holds several chapters they are listed, else it just opens
        guard tile.volumeId != nil, tile.chapters.count == 1, lookingUp == nil else {
            if lookingUp == nil { model.reading = ReaderTarget(chapterId: tile.chapterId) }
            return
        }
        lookingUp = tile.id
        Task {
            let result: Result<[InnerChapter], Error> = await withTimeout(seconds: 4) { await vm.innerChapters(model, tile: tile) }
            lookingUp = nil
            if case .success(let items) = result, !items.isEmpty { openInner = InnerOpen(tile: tile, items: items) }
            else { model.reading = ReaderTarget(chapterId: tile.chapterId) }
        }
    }

    private func volumeTile(_ volume: VolumeDto) -> Tile {
        let target = volume.chapters.first { $0.pagesRead < $0.pages } ?? volume.chapters.first
        let name = volume.name?.nonEmpty ?? String(volume.number)
        return Tile(
            id: "v\(volume.id)", title: String(localized: "Volume \(name)"), subtitle: pagesText(volume.pages),
            cover: vm.coverOverrides[volume.id] ?? model.urls?.volumeCover(volume.id),
            progress: volume.pages > 0 && volume.pagesRead > 0 ? min(1, Double(volume.pagesRead) / Double(volume.pages)) : nil,
            chapterId: target?.id ?? 0, volumeId: volume.id, chapters: volume.chapters,
        )
    }

    private func chapterTile(_ chapter: ChapterDto) -> Tile {
        let title: String
        if chapter.isSpecial { title = chapter.titleName?.nonEmpty ?? chapter.title ?? String(localized: "Special") }
        else { title = String(localized: "Chapter \(chapter.number ?? "")") }
        return Tile(
            id: "c\(chapter.id)", title: title, subtitle: pagesText(chapter.pages), cover: model.urls?.chapterCover(chapter.id),
            progress: chapter.pages > 0 && chapter.pagesRead > 0 ? min(1, Double(chapter.pagesRead) / Double(chapter.pages)) : nil,
            chapterId: chapter.id, volumeId: nil, chapters: [chapter],
        )
    }

    private func pagesText(_ pages: Int) -> String {
        pages == 1 ? String(localized: "1 page") : String(localized: "\(pages) pages")
    }
}

// The chapters inside a volume, in a sheet: the volume at the top with how far along it is and a button for the next chapter,
// then every chapter with its cover, its state and what is next.
struct VolumeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tile: Tile
    let vm: SeriesModel
    // when the volume is one file that holds several chapters (found on MangaDex), those chapters, by the page each starts on
    var inner: [InnerChapter] = []

    private var isInner: Bool { !inner.isEmpty }

    // the chapters as they are now, so a mark made here shows at once; the tile's copy is from when the sheet opened
    private var chapters: [ChapterDto] {
        if case .ready(let detail) = vm.detail, let volume = detail.volumes.first(where: { $0.id == tile.volumeId }) { return volume.chapters }
        return tile.chapters
    }
    private var next: ChapterDto? { chapters.first { !$0.isRead } }
    private var filePagesRead: Int { chapters.first?.pagesRead ?? 0 }
    private var nextInner: InnerChapter? { inner.first { $0.endExclusive > filePagesRead } }
    private var total: Int { isInner ? inner.count : chapters.count }
    private var readCount: Int { isInner ? inner.filter { filePagesRead >= $0.endExclusive }.count : chapters.filter(\.isRead).count }
    private var allRead: Bool { total > 0 && readCount == total }
    private var pages: Int { chapters.reduce(0) { $0 + $1.pages } }
    private var pagesRead: Int { chapters.reduce(0) { $0 + min($1.pagesRead, $1.pages) } }

    var body: some View {
        NavigationStack {
            List {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 10, trailing: 4))
                if isInner {
                    Section {
                        ForEach(inner) { innerRow($0) }
                    } header: { Text("Chapters") } footer: {
                        if inner.contains(where: \.estimated) { Text("Where a chapter starts is estimated from the page counts MangaDex has, so it may be a page or two off.") }
                    }
                } else {
                    Section("Chapters") {
                        ForEach(chapters) { row($0) }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu {
                        if !allRead { Button("Mark as Read", systemImage: "checkmark.circle") { Task { await vm.mark(model, tile: tile, read: true) } } }
                        if pagesRead > 0 { Button("Mark as Unread", systemImage: "circle") { Task { await vm.mark(model, tile: tile, read: false) } } }
                    } label: { Label("More", systemImage: "ellipsis") }
                }
                ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } }
            }
            .animation(.smooth, value: chapters.map(\.pagesRead))
            .sensoryFeedback(.success, trigger: allRead) { _, finished in finished }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            CoverView(url: tile.cover, title: tile.title, radius: 12)
                .frame(width: 108)
            VStack(alignment: .leading, spacing: 8) {
                Text(tile.title).font(.title2.bold()).lineLimit(2)
                Text("\(readCount) of \(total) chapters read · \(tile.subtitle)")
                    .font(.footnote).foregroundStyle(.secondary).contentTransition(.numericText())
                if pagesRead > 0, !allRead {
                    ProgressView(value: Double(pagesRead), total: Double(max(pages, 1))).tint(.accentColor)
                }
                Button {
                    if isInner, let file = chapters.first { open(file, page: allRead ? 0 : -1) }
                    else if let chapter = next ?? chapters.first { open(chapter) }
                } label: {
                    Label(allRead ? "Read Again" : (pagesRead > 0 ? "Continue Reading" : "Start Reading"), systemImage: allRead ? "arrow.counterclockwise" : "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .contentTransition(.identity)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                // the words change when the volume is started or finished; the button keeps its size and does not animate them
                .transaction { $0.animation = nil }
                .padding(.top, 2)
            }
        }
    }

    private func row(_ chapter: ChapterDto) -> some View {
        let isNext = chapter.id == next?.id && !allRead
        let partial = chapter.pagesRead > 0 && !chapter.isRead
        return Button { open(chapter) } label: {
            HStack(spacing: 14) {
                // a made-up cover stands in when the chapter has none
                CoverView(url: model.urls?.chapterCover(chapter.id), title: chapter.isSpecial ? title(of: chapter) : (chapter.number ?? ""), radius: 8, shadow: 5)
                    .frame(width: 56)
                VStack(alignment: .leading, spacing: 3) {
                    if isNext { Text("Up next").font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.tint) }
                    Text(title(of: chapter)).font(.body.weight(isNext ? .semibold : .regular)).foregroundStyle(.primary).lineLimit(2)
                    Text(status(of: chapter)).font(.footnote).foregroundStyle(.secondary).contentTransition(.numericText())
                }
                Spacer(minLength: 8)
                trailing(chapter, isNext: isNext, partial: partial)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(isNext ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
        .swipeActions(edge: .leading) {
            Button { Task { await vm.markChapter(model, chapter, read: !chapter.isRead) } } label: {
                chapter.isRead ? Label("Unread", systemImage: "circle") : Label("Read", systemImage: "checkmark.circle")
            }
            .tint(.accentColor)
        }
        .contextMenu {
            Button(chapter.isRead ? "Mark as Unread" : "Mark as Read", systemImage: chapter.isRead ? "circle" : "checkmark.circle") {
                Task { await vm.markChapter(model, chapter, read: !chapter.isRead) }
            }
        }
    }

    @ViewBuilder
    private func trailing(_ chapter: ChapterDto, isNext: Bool, partial: Bool) -> some View {
        if chapter.isRead {
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.tint).transition(.scale.combined(with: .opacity))
        } else if partial {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 3)
                Circle().trim(from: 0, to: Double(chapter.pagesRead) / Double(max(chapter.pages, 1)))
                    .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .frame(width: 22, height: 22)
        } else if isNext {
            Image(systemName: "play.fill").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 28, height: 28).background(.tint, in: .circle)
        }
    }

    private func title(of chapter: ChapterDto) -> String {
        if chapter.isSpecial { return chapter.titleName?.nonEmpty ?? chapter.title ?? String(localized: "Special") }
        return String(localized: "Chapter \(chapter.number ?? "")")
    }

    private func status(of chapter: ChapterDto) -> String {
        if chapter.isRead { return String(localized: "Read") }
        if chapter.pagesRead > 0 { return String(localized: "\(chapter.pagesRead) of \(chapter.pages) pages") }
        return chapter.pages == 1 ? String(localized: "1 page") : String(localized: "\(chapter.pages) pages")
    }

    private func innerRow(_ chapter: InnerChapter) -> some View {
        let read = filePagesRead >= chapter.endExclusive
        let isNext = chapter.id == nextInner?.id && !allRead
        let partial = filePagesRead > chapter.start && !read
        return Button { if let file = chapters.first { open(file, page: chapter.start) } } label: {
            HStack(spacing: 14) {
                Text(chapter.number ?? "·").font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(.tint)
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .frame(width: 56, height: 56)
                    .background(Color.accentColor.opacity(0.12), in: .rect(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    if isNext { Text("Up next").font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.tint) }
                    Text(chapter.title).font(.body.weight(isNext ? .semibold : .regular)).foregroundStyle(.primary).lineLimit(2)
                    if let name = chapter.name { Text(name).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                    Text(read ? String(localized: "Read") : String(localized: "Pages \(chapter.start + 1)–\(chapter.endExclusive)"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if read {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.tint)
                } else if partial {
                    ZStack {
                        Circle().stroke(.quaternary, lineWidth: 3)
                        Circle().trim(from: 0, to: Double(filePagesRead - chapter.start) / Double(max(chapter.endExclusive - chapter.start, 1)))
                            .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                    .frame(width: 22, height: 22)
                } else if isNext {
                    Image(systemName: "play.fill").font(.caption.weight(.bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(.tint, in: .circle)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(isNext ? Color.accentColor.opacity(0.10) : Color(.secondarySystemGroupedBackground))
    }

    private func open(_ chapter: ChapterDto, page: Int = -1) {
        dismiss()
        model.reading = ReaderTarget(chapterId: chapter.id, startPage: page)
    }
}

extension String {
    // Kavita summaries are small HTML fragments; strip the tags rather than render them
    var plainText: String {
        replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "</p>", with: "\n\n")
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension View {
    @ViewBuilder
    func zoomTransition(source: String, enabled: Bool, namespace: Namespace.ID?) -> some View {
        if enabled, !source.isEmpty, let namespace { navigationTransition(.zoom(sourceID: source, in: namespace)) } else { self }
    }
}
