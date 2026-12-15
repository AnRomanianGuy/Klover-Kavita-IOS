import Foundation
import Network
import Observation
import UserNotifications

// Downloads chapters to the device so they read offline. A chapter is a folder per account: its pages (p0, p1, ...) or
// its PDF, and the chapter's info as it was when it was saved. Runs on its own tasks so downloads go on while the app is
// in use; the entries are kept per account.
@MainActor
@Observable
final class DownloadManager {
    private(set) var entries: [DownloadEntry] = []
    private(set) var online = true
    private(set) var unmetered = true

    private let store: AccountStore<[DownloadEntry]>
    private let storage: AccountStorage
    private let settings: AppSettings
    private let client: KavitaClient
    private let reader: ReaderRepository
    private let library: LibraryRepository
    private let sessionURL: () -> Session?
    private var jobs: [Int: Task<Void, Never>] = [:]
    private let monitor = NWPathMonitor()
    private let session: URLSession

    init(storage: AccountStorage, settings: AppSettings, client: KavitaClient, reader: ReaderRepository, library: LibraryRepository, session: @escaping () -> Session?) {
        self.storage = storage
        self.settings = settings
        self.client = client
        self.reader = reader
        self.library = library
        sessionURL = session
        store = AccountStore(storage, file: "downloads.json", initial: [])
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.httpMaximumConnectionsPerHost = 4
        DemoURLProtocol.install(in: config)
        self.session = URLSession(configuration: config)
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.online = path.status == .satisfied
                self.unmetered = !path.isExpensive
                self.networkChanged()
            }
        }
        monitor.start(queue: DispatchQueue(label: "klover.downloads"))
        reload()
    }

    // MARK: state

    var all: [DownloadEntry] { store.value }
    var waitingForWifi: Bool { online && settings.v.downloadWifiOnly && !unmetered }
    var offline: Bool { !online }

    func reload() {
        store.sync()
        // anything in flight when the app stopped starts again
        store.update { list in for i in list.indices where list[i].state == .running { list[i].state = .queued } }
        entries = visible()
        pump()
    }

    private func visible() -> [DownloadEntry] {
        let server = sessionURL()?.serverUrl
        return store.value.filter { $0.server == server }.sorted { $0.addedAt > $1.addedAt }
    }

    private func refresh() { entries = visible() }

    private func update(_ chapterId: Int, _ change: (inout DownloadEntry) -> Void) {
        store.update { list in if let i = list.firstIndex(where: { $0.chapterId == chapterId }) { change(&list[i]) } }
        refresh()
    }

    func completed(_ chapterId: Int) -> DownloadEntry? { store.value.first { $0.chapterId == chapterId && $0.isCompleted } }
    func entry(_ chapterId: Int) -> DownloadEntry? { store.value.first { $0.chapterId == chapterId } }

    // MARK: files

    private var root: URL? { storage.directory().map { $0.appendingPathComponent("downloads", isDirectory: true) } }

    func folder(_ chapterId: Int) -> URL? { root?.appendingPathComponent("\(chapterId)", isDirectory: true) }
    func pageFile(_ chapterId: Int, _ page: Int) -> URL? { folder(chapterId)?.appendingPathComponent("p\(page)") }
    func pdfFile(_ chapterId: Int) -> URL? { folder(chapterId)?.appendingPathComponent("book.pdf") }
    private func infoFile(_ chapterId: Int) -> URL? { folder(chapterId)?.appendingPathComponent("info.json") }

    // the chapter's info as it was saved with the download, for opening it offline
    func info(_ chapterId: Int) -> ChapterInfoDto? {
        guard let url = infoFile(chapterId), completed(chapterId) != nil || entry(chapterId) != nil,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? KavitaJSON.decoder.decode(ChapterInfoDto.self, from: data)
    }

    // a downloaded page on disk, or nil
    // the same, for a download already looked up: a reader asks for many pages of one chapter
    func localPage(_ entry: DownloadEntry?, _ page: Int) -> URL? {
        guard let e = entry, e.isCompleted, e.isWhole || e.ranges.contains(where: { $0.contains(page) }) else { return nil }
        return pageFile(e.chapterId, page)
    }

    func localPage(_ chapterId: Int, _ page: Int) -> URL? {
        // only a finished download is read from the device; its pages are known to be there, so the disk is not asked
        guard let e = completed(chapterId), e.isWhole || e.ranges.contains(where: { $0.contains(page) }) else { return nil }
        return pageFile(chapterId, page)
    }

    // a file of a downloaded book (picture, style, font), by the name Kavita knows it under
    func bookResource(_ chapterId: Int, file: String) -> Data? {
        guard completed(chapterId) != nil, let dir = folder(chapterId)?.appendingPathComponent("res", isDirectory: true) else { return nil }
        return try? Data(contentsOf: dir.appendingPathComponent(Self.safeName(file)))
    }

    func bookResourceURL(_ chapterId: Int, file: String) -> URL? {
        guard completed(chapterId) != nil, let dir = folder(chapterId)?.appendingPathComponent("res", isDirectory: true) else { return nil }
        let url = dir.appendingPathComponent(Self.safeName(file))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func bookSection(_ chapterId: Int, _ n: Int) -> String? {
        guard completed(chapterId) != nil, let f = folder(chapterId)?.appendingPathComponent("sections/\(n).html") else { return nil }
        return try? String(contentsOf: f, encoding: .utf8)
    }

    func bookToc(_ chapterId: Int) -> [TocEntry]? {
        guard completed(chapterId) != nil, let f = folder(chapterId)?.appendingPathComponent("toc.json"),
              let data = try? Data(contentsOf: f), let items = try? KavitaJSON.decoder.decode([BookChapterItem].self, from: data) else { return nil }
        return flattenToc(items)
    }

    nonisolated static func safeName(_ file: String) -> String {
        file.replacingOccurrences(of: "/", with: "__").replacingOccurrences(of: "..", with: "_")
    }

    func neighbors(_ chapterId: Int) -> (previous: Int?, next: Int?) { neighborsOf(store.value, chapterId: chapterId) }

    func size(_ chapterId: Int) -> Int64 {
        guard let dir = folder(chapterId), let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    var totalBytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }

    // MARK: asking for downloads

    // auto marks smart downloads: they never touch a chapter that already has an entry
    func enqueue(_ requests: [DownloadRequest], auto: Bool = false) {
        guard let server = sessionURL()?.serverUrl, storage.key != nil else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        store.update { list in
            for (index, request) in requests.enumerated() {
                if let i = list.firstIndex(where: { $0.chapterId == request.chapterId }) {
                    let existing = list[i]
                    if existing.server != server {
                        if let dir = folder(request.chapterId) { try? FileManager.default.removeItem(at: dir) }
                        list[i] = entry(for: request, server: server, at: now + Int64(index), auto: auto)
                    } else if auto {
                        continue
                    } else if request.range == nil, !existing.isWhole {
                        list[i].ranges = []; list[i].state = .queued; list[i].error = nil; list[i].auto = false
                    } else if let range = request.range, existing.isWhole {
                        _ = range
                    } else if let range = request.range {
                        list[i].ranges = withRange(existing.ranges, range)
                        if existing.state != .running { list[i].state = .queued }
                        list[i].error = nil; list[i].auto = false
                    } else if existing.state == .paused || existing.state == .failed {
                        list[i].state = .queued; list[i].error = nil; list[i].auto = false
                    } else if existing.auto {
                        list[i].auto = false
                    }
                } else {
                    list.append(entry(for: request, server: server, at: now + Int64(index), auto: auto))
                }
            }
        }
        refresh()
        pump()
    }

    private func entry(for r: DownloadRequest, server: String, at: Int64, auto: Bool) -> DownloadEntry {
        DownloadEntry(
            chapterId: r.chapterId, seriesId: r.seriesId, server: server, seriesName: r.seriesName, title: r.title, format: r.format,
            volumeId: r.volumeId, libraryId: r.libraryId, pages: r.pages, volumeOrder: r.volumeOrder, order: r.order,
            addedAt: at, auto: auto, ranges: r.range.map { [$0] } ?? [], incognito: settings.v.incognito,
        )
    }

    // for a series known only by its id, as in a card's menu
    func enqueueSeries(id: Int, onlyUnread: Bool = false) async {
        guard let series = try? await library.series(id) else { return }
        await enqueueSeries(series, onlyUnread: onlyUnread)
    }

    func enqueueSeries(_ series: SeriesDto, onlyUnread: Bool = false) async {
        guard let detail = try? await library.seriesDetail(series.id) else { return }
        enqueue(requestsForDetail(series: series, detail: detail, volumeLabel: String(localized: "Volume"), chapterLabel: String(localized: "Chapter"), onlyUnread: onlyUnread))
    }

    // downloads the next unread chapters while one is read, on Wi-Fi and with room to spare
    func planAhead(info: ChapterInfoDto, chapterId: Int) {
        let s = settings.v
        guard s.smartDownloads, !s.incognito, info.seriesId > 0, online, unmetered, freeBytes() > 500 << 20 else { return }
        Task {
            guard let series = try? await library.series(info.seriesId), let detail = try? await library.seriesDetail(info.seriesId) else { return }
            let volume = String(localized: "Volume"), chapter = String(localized: "Chapter")
            let ordered = requestsForDetail(series: series, detail: detail, volumeLabel: volume, chapterLabel: chapter, onlyUnread: false)
            let unread = Set(requestsForDetail(series: series, detail: detail, volumeLabel: volume, chapterLabel: chapter, onlyUnread: true).map(\.chapterId))
            let ahead = chaptersAhead(ordered: ordered, unread: unread, currentId: chapterId, count: s.smartAhead)
            if !ahead.isEmpty { enqueue(ahead, auto: true) }
        }
    }

    private func freeBytes() -> Int64 {
        let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? Int64.max
    }

    // MARK: control

    func pause(_ chapterId: Int) {
        update(chapterId) { if $0.isActive { $0.state = .paused } }
        jobs[chapterId]?.cancel()
    }

    func resume(_ chapterId: Int) {
        update(chapterId) { if $0.state == .paused || $0.state == .failed { $0.state = .queued; $0.error = nil } }
        pump()
    }

    func pauseAll() { entries.filter(\.isActive).forEach { pause($0.chapterId) } }
    func resumeAll() { entries.filter { $0.state == .paused || $0.state == .failed }.forEach { resume($0.chapterId) } }

    func remove(_ ids: [Int]) {
        for id in ids { jobs[id]?.cancel(); jobs[id] = nil }
        store.update { $0.removeAll { ids.contains($0.chapterId) } }
        refresh()
        for id in ids { if let dir = folder(id) { try? FileManager.default.removeItem(at: dir) } }
    }

    func removePart(_ chapterId: Int, range: PageRange) {
        guard let e = entry(chapterId) else { return }
        let rest = e.ranges.filter { $0.from != range.from }
        if e.isWhole || rest.isEmpty { remove([chapterId]); return }
        update(chapterId) { $0.ranges = rest }
        let keep = Set(pagesOf(rest))
        for page in range.from..<range.until where !keep.contains(page) { if let f = pageFile(chapterId, page) { try? FileManager.default.removeItem(at: f) } }
        update(chapterId) { $0.bytes = size(chapterId) }
    }

    func removeSeries(_ seriesId: Int) { remove(entries.filter { $0.seriesId == seriesId }.map(\.chapterId)) }
    func removeAll() { remove(entries.map(\.chapterId)) }

    // MARK: reading offline

    // The place in a downloaded chapter is kept on the device first, so it survives an unreachable server.
    func recordProgress(_ chapterId: Int, pagesRead: Int, pendingSync: Bool) {
        update(chapterId) { $0.localPagesRead = pagesRead; $0.pendingSync = pendingSync }
    }

    // after a chapter was read to its end: removed when "delete after reading" is on, and smart downloads clean up
    func sweepRead() {
        if settings.v.autoDeleteRead {
            remove(store.value.filter { $0.isCompleted && $0.pages > 0 && $0.localPagesRead >= $0.pages && !$0.pendingSync }.map(\.chapterId))
        } else if settings.v.smartCleanup {
            remove(smartCleanupCandidates(store.value))
        }
    }

    // places kept while offline are sent now
    func syncPending() async {
        for e in store.value where e.pendingSync && e.localPagesRead >= 0 {
            let progress = ProgressDto(volumeId: e.volumeId, chapterId: e.chapterId, pageNum: e.localPagesRead, seriesId: e.seriesId, libraryId: e.libraryId)
            if (try? await reader.saveProgress(progress)) != nil { update(e.chapterId) { $0.pendingSync = false } }
        }
    }

    // MARK: the work

    private func networkChanged() {
        let allowed = online && (!settings.v.downloadWifiOnly || unmetered)
        if allowed {
            pump()
            Task { await syncPending() }
        } else {
            for e in entries where e.state == .running { requeue(e.chapterId) }
        }
    }

    private func requeue(_ chapterId: Int) {
        jobs[chapterId]?.cancel()
        update(chapterId) { if $0.state == .running { $0.state = .queued } }
    }

    private func pump() {
        guard online, !settings.v.downloadWifiOnly || unmetered, sessionURL() != nil else { return }
        var running = entries.filter { $0.state == .running }.count
        for e in entries.reversed() where e.state == .queued && running < settings.v.downloadParallel {
            // smart downloads follow Wi-Fi even if the general setting allows mobile data
            if e.auto, !unmetered { continue }
            running += 1
            start(e)
        }
    }

    private func start(_ e: DownloadEntry) {
        update(e.chapterId) { $0.state = .running; $0.error = nil }
        let id = e.chapterId
        jobs[id] = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.download(id)
                self.finish(id)
            } catch is CancellationError {
                // paused or removed: the state was set by whoever cancelled
            } catch {
                self.fail(id, error)
            }
            self.jobs[id] = nil
            self.pump()
        }
    }

    private func download(_ id: Int) async throws {
        guard let e = entry(id), let dir = folder(id), let urls = sessionURL().map(ServerURLs.init(session:)) else { throw KavitaError.notSignedIn }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let info = try await reader.chapterInfo(id)
        try KavitaJSON.encoder.encode(info).write(to: dir.appendingPathComponent("info.json"), options: .atomic)
        update(id) { $0.pages = info.pages; $0.title = $0.title.isEmpty ? (info.title ?? "") : $0.title }

        let format = ContentFormat(raw: info.seriesFormat)
        switch format {
        case .pdf:
            guard let url = urls.pdf(chapterId: id) else { throw KavitaError.notSignedIn }
            update(id) { $0.totalItems = 1 }
            let (temp, response) = try await session.download(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw KavitaError.http((response as? HTTPURLResponse)?.statusCode ?? 0) }
            let target = dir.appendingPathComponent("book.pdf")
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: temp, to: target)
            update(id) { $0.doneItems = 1; $0.bytes = size(id) }
        case .epub:
            try await downloadBook(id, info: info, dir: dir, urls: urls)
        default:
            let wanted = e.isWhole ? Array(0..<info.pages) : pagesOf(e.ranges).filter { $0 < info.pages }
            update(id) { $0.totalItems = wanted.count; $0.doneItems = 0 }
            var done = 0
            try await withThrowingTaskGroup(of: Int64.self) { group in
                var next = 0
                func add() {
                    guard next < wanted.count else { return }
                    let page = wanted[next]; next += 1
                    group.addTask { [session] in
                        guard let url = urls.readerPage(chapterId: id, page: page), let file = await self.pageFile(id, page) else { throw KavitaError.notSignedIn }
                        if let have = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, have > 0 { return Int64(have) }
                        let (temp, response) = try await session.download(from: url)
                        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw KavitaError.http((response as? HTTPURLResponse)?.statusCode ?? 0) }
                        try? FileManager.default.removeItem(at: file)
                        try FileManager.default.moveItem(at: temp, to: file)
                        return Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    }
                }
                for _ in 0..<min(3, wanted.count) { add() }
                var bytes: Int64 = 0
                while let size = try await group.next() {
                    done += 1; bytes += size
                    let d = done, b = bytes
                    self.update(id) { $0.doneItems = d; $0.bytes = b }
                    add()
                }
            }
        }
    }

    // A book: its table of contents, every section's HTML, and each picture, style and font those sections ask for.
    private func downloadBook(_ id: Int, info: ChapterInfoDto, dir: URL, urls: ServerURLs) async throws {
        let sections = dir.appendingPathComponent("sections", isDirectory: true)
        let res = dir.appendingPathComponent("res", isDirectory: true)
        try FileManager.default.createDirectory(at: sections, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: res, withIntermediateDirectories: true)
        if let toc = try? await reader.bookChapters(id) { try KavitaJSON.encoder.encode(toc).write(to: dir.appendingPathComponent("toc.json"), options: .atomic) }
        update(id) { $0.totalItems = info.pages; $0.doneItems = 0 }
        var files = Set<String>()
        for n in 0..<info.pages {
            try Task.checkCancellation()
            let html = try await reader.bookPage(chapterId: id, page: n)
            try html.write(to: sections.appendingPathComponent("\(n).html"), atomically: true, encoding: .utf8)
            for f in Self.resourceFiles(in: html) { files.insert(f) }
            update(id) { $0.doneItems = n + 1; $0.bytes = size(id) }
        }
        // the styles may pull in fonts and pictures of their own
        var queue = Array(files), done = Set<String>()
        update(id) { $0.totalItems = info.pages + queue.count; $0.doneItems = info.pages }
        while let file = queue.popLast() {
            try Task.checkCancellation()
            guard done.insert(file).inserted, let url = urls.bookResource(chapterId: id, file: file) else { continue }
            let target = res.appendingPathComponent(Self.safeName(file))
            if (try? target.checkResourceIsReachable()) != true {
                guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
                try data.write(to: target, options: .atomic)
                if mimeForBookFile(file) == "text/css", let css = String(data: data, encoding: .utf8) {
                    for more in Self.resourceFiles(in: css) where !done.contains(more) { queue.append(more) }
                }
            }
            update(id) { $0.doneItems += 1; $0.bytes = size(id) }
        }
    }

    nonisolated static func resourceFiles(in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "book-resources\\?[^\"'\\s)<>]*", options: [.caseInsensitive]) else { return [] }
        var out: [String] = []
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(m.range, in: text) else { continue }
            let query = String(text[r]).drop(while: { $0 != "?" }).dropFirst().replacingOccurrences(of: "&amp;", with: "&")
            if let item = URLComponents(string: "x://x?\(query)")?.queryItems?.first(where: { $0.name == "file" })?.value, !item.isEmpty, !out.contains(item) { out.append(item) }
        }
        return out
    }

    private func finish(_ id: Int) {
        update(id) { $0.state = .completed; $0.bytes = size(id) }
        guard settings.v.notifyDownloads, let e = entry(id), !e.incognito else { return }
        // one quiet notice when the last chapter of a series finishes
        let siblings = store.value.filter { $0.seriesId == e.seriesId && $0.server == e.server }
        if siblings.allSatisfy(\.isCompleted), !e.auto { notifyFinished(e.seriesName) }
    }

    private func fail(_ id: Int, _ error: Error) {
        let code: String
        switch error {
        case KavitaError.transport: code = DownloadError.network
        case KavitaError.http(let c) where c == 401 || c == 403: code = DownloadError.auth
        case KavitaError.http(404): code = DownloadError.notFound
        case KavitaError.http(let c) where c >= 500: code = DownloadError.server
        case let e as CocoaError where e.code == .fileWriteOutOfSpace: code = DownloadError.storage
        default: code = DownloadError.other
        }
        update(id) { $0.state = (code == DownloadError.network) ? .queued : .failed; $0.error = code }
    }

    private func notifyFinished(_ series: String) {
        let content = UNMutableNotificationContent()
        content.title = "Klover"
        content.body = String(localized: "\(series) finished downloading.")
        content.interruptionLevel = .passive
        content.sound = nil
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "dl-\(series)", content: content, trigger: nil))
    }
}
