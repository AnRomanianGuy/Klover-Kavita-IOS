import Foundation

nonisolated enum DownloadState: String, Codable, Sendable { case queued, running, paused, completed, failed }

// some pages of a single-file volume (one chapter), label like "Chapter 12"
nonisolated struct PageRange: Codable, Equatable, Hashable, Sendable {
    var from: Int
    var until: Int
    var label = ""
    var size: Int { max(until - from, 0) }
    func contains(_ page: Int) -> Bool { page >= from && page < until }
}

nonisolated func pagesOf(_ ranges: [PageRange]) -> [Int] { Array(Set(ranges.flatMap { Array($0.from..<max($0.until, $0.from)) })).sorted() }

// same start means same chapter, so it isn't added twice
nonisolated func withRange(_ ranges: [PageRange], _ range: PageRange) -> [PageRange] {
    ranges.contains { $0.from == range.from } ? ranges : (ranges + [range]).sorted { $0.from < $1.from }
}

nonisolated struct DownloadEntry: Codable, Equatable, Identifiable, Sendable {
    var chapterId: Int
    var seriesId: Int
    // chapter ids only mean something on one server
    var server: String
    var seriesName: String
    var title: String
    var format: Int
    var volumeId = 0
    var libraryId = 0
    var pages = 0
    var volumeOrder: Double = 0
    var order: Double = 0
    var state = DownloadState.queued
    var doneItems = 0
    var totalItems = 0
    var bytes: Int64 = 0
    var totalBytes: Int64 = 0
    var error: String?
    var addedAt: Int64 = 0
    // -1 means nothing recorded
    var localPagesRead = -1
    // not synced yet (was offline)
    var pendingSync = false
    // only these get cleaned up by smart downloads
    var auto = false
    // empty means the whole file
    var ranges: [PageRange] = []
    // asked for in incognito, nothing is learned while it downloads
    var incognito = false

    var id: Int { chapterId }
    var isWhole: Bool { ranges.isEmpty }
    var wantedPages: Int { ranges.isEmpty ? pages : pagesOf(ranges).count }

    var displayTitle: String {
        let labels = ranges.map(\.label).filter { !$0.isEmpty }
        return labels.isEmpty ? title : "\(title) · \(labels.joined(separator: ", "))"
    }

    var isActive: Bool { state == .queued || state == .running }
    var isCompleted: Bool { state == .completed }

    var progress: Double {
        if state == .completed { return 1 }
        if totalBytes > 0 { return min(max(Double(bytes) / Double(totalBytes), 0), 1) }
        if totalItems > 0 { return min(max(Double(doneItems) / Double(totalItems), 0), 1) }
        return 0
    }
}

nonisolated struct DownloadRequest: Sendable {
    var range: PageRange?
    var chapterId: Int
    var seriesId: Int
    var volumeId: Int
    var libraryId: Int
    var seriesName: String
    var title: String
    var format: Int
    var pages: Int
    var volumeOrder: Double
    var order: Double
}

nonisolated enum DownloadError {
    static let network = "network", storage = "storage", auth = "auth", notFound = "not-found", server = "server", other = "other"
}

nonisolated enum DownloadBadge: Equatable, Sendable {
    case none, partial, done
    case active(progress: Double, paused: Bool, failed: Bool)
}

nonisolated func summarizeDownloads(_ entries: [DownloadEntry?]) -> DownloadBadge {
    if entries.isEmpty { return .none }
    let present = entries.compactMap { $0 }
    if present.isEmpty { return .none }
    // a partial range is never the whole file
    if present.count == entries.count, present.allSatisfy({ $0.isCompleted && $0.isWhole }) { return .done }
    let unfinished = present.filter { !$0.isCompleted }
    if !unfinished.isEmpty {
        let inFlight = unfinished.filter { $0.state != .failed }
        let failed = unfinished.contains { $0.state == .failed }
        let progress = present.reduce(0) { $0 + $1.progress } / Double(entries.count)
        let allPaused = !inFlight.isEmpty && inFlight.allSatisfy { $0.state == .paused }
        return .active(progress: progress, paused: allPaused, failed: failed && inFlight.isEmpty)
    }
    return .partial
}

nonisolated func partBadge(_ entry: DownloadEntry?, from: Int, until: Int) -> DownloadBadge {
    guard let entry else { return .none }
    if entry.isWhole { return summarizeDownloads([entry]) }
    let covered = (from..<until).allSatisfy { page in entry.ranges.contains { $0.contains(page) } }
    if !covered { return .none }
    var whole = entry
    whole.ranges = []
    return summarizeDownloads([whole])
}

nonisolated func neighborsOf(_ entries: [DownloadEntry], chapterId: Int) -> (previous: Int?, next: Int?) {
    guard let current = entries.first(where: { $0.chapterId == chapterId }) else { return (nil, nil) }
    let ordered = entries.filter { $0.isCompleted && $0.seriesId == current.seriesId && $0.server == current.server }
        .sorted { ($0.volumeOrder, $0.order, $0.chapterId) < ($1.volumeOrder, $1.order, $1.chapterId) }
    guard let i = ordered.firstIndex(where: { $0.chapterId == chapterId }) else { return (nil, nil) }
    return (i > 0 ? ordered[i - 1].chapterId : nil, i + 1 < ordered.count ? ordered[i + 1].chapterId : nil)
}

// read to the end and synced; the latest one per series stays
nonisolated func smartCleanupCandidates(_ entries: [DownloadEntry]) -> [Int] {
    let candidates = entries.filter { $0.auto && $0.isCompleted && $0.pages > 0 && $0.localPagesRead >= $0.pages && !$0.pendingSync }
    return Dictionary(grouping: candidates) { "\($0.seriesId)|\($0.server)" }.values.flatMap { group in
        group.sorted { ($0.volumeOrder, $0.order, $0.chapterId) < ($1.volumeOrder, $1.order, $1.chapterId) }.dropLast().map(\.chapterId)
    }
}

nonisolated struct SeriesDownloadSummary: Sendable {
    let completedPages: Int
    let unfinished: Int
    let paused: Bool
    let failed: Bool
    let progressStep: Int

    func badge(totalPages: Int) -> DownloadBadge {
        if unfinished > 0 { return .active(progress: Double(progressStep) / 20, paused: paused, failed: failed) }
        if totalPages > 0, completedPages >= totalPages { return .done }
        return .partial
    }
}

nonisolated func summarizeSeriesDownloads(_ entries: [DownloadEntry]) -> SeriesDownloadSummary? {
    if entries.isEmpty { return nil }
    let unfinished = entries.filter { !$0.isCompleted }
    let inFlight = unfinished.filter { $0.state != .failed }
    return SeriesDownloadSummary(
        completedPages: entries.filter(\.isCompleted).reduce(0) { $0 + $1.wantedPages }, unfinished: unfinished.count,
        paused: !inFlight.isEmpty && inFlight.allSatisfy { $0.state == .paused },
        failed: unfinished.contains { $0.state == .failed } && inFlight.isEmpty,
        progressStep: Int((entries.reduce(0) { $0 + $1.progress } / Double(entries.count) * 20).rounded()),
    )
}

nonisolated func seriesDownloadBadge(_ entries: [DownloadEntry], totalPages: Int) -> DownloadBadge {
    summarizeSeriesDownloads(entries)?.badge(totalPages: totalPages) ?? .none
}

// ordered is every chapter in reading order, unread the ids not read to the end; read ones are skipped, not counted
nonisolated func chaptersAhead(ordered: [DownloadRequest], unread: Set<Int>, currentId: Int, count: Int) -> [DownloadRequest] {
    guard let index = ordered.firstIndex(where: { $0.chapterId == currentId }), count > 0 else { return [] }
    return Array(ordered.dropFirst(index + 1).filter { unread.contains($0.chapterId) }.prefix(count))
}

nonisolated func chapterRequest(_ series: SeriesDto, _ chapter: ChapterDto, title: String, volumeOrder: Double, range: PageRange? = nil) -> DownloadRequest {
    DownloadRequest(
        range: range, chapterId: chapter.id, seriesId: series.id, volumeId: chapter.volumeId, libraryId: series.libraryId,
        seriesName: series.name?.nonEmpty ?? series.localizedName ?? "", title: title, format: series.format, pages: chapter.pages,
        volumeOrder: volumeOrder, order: chapter.sortOrder,
    )
}

nonisolated func requestsForDetail(series: SeriesDto, detail: SeriesDetailDto, volumeLabel: String, chapterLabel: String, onlyUnread: Bool) -> [DownloadRequest] {
    func keep(_ c: ChapterDto) -> Bool { !onlyUnread || c.pagesRead < c.pages }
    var out: [DownloadRequest] = []
    for volume in detail.volumes {
        let base = numberedTitle(volumeLabel, volume.name)
        for chapter in volume.chapters.filter(keep) {
            let title = volume.chapters.count > 1 ? "\(base) · \(numberedTitle(chapterLabel, chapter.number))" : base
            out.append(chapterRequest(series, chapter, title: title, volumeOrder: volume.minNumber))
        }
    }
    for chapter in (detail.chapters + detail.storylineChapters).filter(keep) {
        out.append(chapterRequest(series, chapter, title: numberedTitle(chapterLabel, chapter.number), volumeOrder: 0))
    }
    for chapter in detail.specials.filter(keep) {
        out.append(chapterRequest(series, chapter, title: chapter.titleName?.nonEmpty ?? chapter.title ?? "", volumeOrder: 0))
    }
    var seen = Set<Int>()
    return out.filter { seen.insert($0.chapterId).inserted }
}
