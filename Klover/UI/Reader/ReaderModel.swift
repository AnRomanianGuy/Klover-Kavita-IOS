import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class ReaderModel {
    struct Loaded {
        let chapterId: Int
        let info: ChapterInfoDto
        let format: ContentFormat
        let startIndex: Int
        let nextChapterId: Int?
        let previousChapterId: Int?
        let guess: ContentGuess?
        var pageCount: Int { info.pages }
    }

    var state: Loadable<Loaded> = .loading
    var currentIndex = 0
    // chapter finished once the last page was reached (drives the sleep timer and the "finished" haptic)
    var chapterFinished = false
    var sleepLeft: Double?
    var sleepAtChapterEnd = false
    var sleepDone = false
    // the shown time left in this chapter, in seconds
    var smoothedLeft: Int64?

    let target: ReaderTarget
    unowned let app: AppModel
    var services: Services { app.services }
    var lastSavedPage = -1
    var saveTask: Task<Void, Never>?
    var strips: [Int: Float] = [:]
    // the chapters inside this file, read from the page names or (estimated) from MangaDex
    var innerChapters: [InnerChapter] = []

    // time on this chapter, as the app counts it
    var sessionSince: Date?
    var spentAtOpen = 0
    var spentThisOpen = 0
    var openedAtPage = 0
    var lastNoted = -1
    var lastStepAt: Date?
    var finishedNoted = false
    var leftTheApp = false
    var touches = 0
    var lastTouchAt = Date.distantPast
    var sessionPace: [String: PaceSample] = [:]
    let smoother = LeftSmoother()
    var smoothKind: PaceKind?
    var lastUnitsLeft: Float?
    var segmentSpent = 0
    var segmentUnits: Float = -1
    var segmentProgress: Float = 0
    var sleepTask: Task<Void, Never>?
    var serverWords = 0
    // a place inside the section that another device sent, when it differs from the one this device sent
    var startScrollId: String?

    init(target: ReaderTarget, app: AppModel) {
        self.target = target
        self.app = app
    }

    var loaded: Loaded? { state.value }

    // MARK: settings that apply to this series

    var seriesPrefs: SeriesReaderPrefs { loaded.map { services.seriesPrefs.prefs($0.info.seriesId) } ?? SeriesReaderPrefs() }

    // the general settings with what this series asks for on top
    var prefs: SettingsValues {
        guard let loaded else { return app.settings.v }
        return app.settings.v.effective(series: seriesPrefs, libraryType: loaded.info.libraryType, guess: loaded.guess)
    }

    var layout: PageLayout {
        let p = prefs
        if p.readingStyle == .webtoon { return .webtoon }
        return p.readingDirection == .rightToLeft ? .rightToLeft : .leftToRight
    }

    var incognito: Bool { app.settings.v.incognito }

    // MARK: loading

    // MangaDex's chapters for this volume, laid over the file by their page counts; only when the page names said nothing
    private func lookupInnerChapters(_ info: ChapterInfoDto) async {
        let settings = app.settings.v
        guard settings.chapterLookup, asksMangaDex(info.kind), let host = app.session.flatMap({ URL(string: $0.serverUrl)?.host }), host != DemoLibrary.host,
              let volume = info.volumeNumber.flatMap(Double.init), volume >= 1, volume == volume.rounded(), let name = info.seriesName else { return }
        guard let found = await MangaDexLookup.shared.volumeChapters(titles: [name], volume: Int(volume), network: !settings.incognito) else { return }
        let estimated = estimateInnerChapters(found, filePages: info.pages)
        if !estimated.isEmpty, case .ready = state { innerChapters = estimated }
    }

    func load() async {
        state = .loading
        do {
            let chapterId = target.chapterId
            let local = app.downloads.completed(chapterId)
            // a downloaded chapter opens without the server; the server is only given a moment to answer
            let info: ChapterInfoDto
            if let saved = app.downloads.info(chapterId), local != nil { info = saved } else { info = try await app.reader.chapterInfo(chapterId) }
            let format = info.contentFormat
            let grace: Duration? = local == nil ? nil : .seconds(3)
            async let progress = Self.reachable(grace) { await self.app.reader.progress(chapterId) }
            // the tags only decide the direction, and are waited for only a moment; the neighbouring chapters not at all
            async let meta = Self.reachable(grace ?? .milliseconds(1500)) { format.isPaged || format == .epub ? await self.app.reader.seriesMetadata(info.seriesId) : nil }

            let serverProgress = await progress
            let serverRead = serverProgress?.pageNum
            let queued = services.progressQueue.pending.first { $0.chapterId == chapterId }?.page
            // a place kept on the device or in the queue counts until it is sent, unless the server is further along
            let offline = local.flatMap { $0.localPagesRead >= 0 && ($0.pendingSync || serverRead == nil) ? $0.localPagesRead : nil }
            let unsent = [queued, offline].compactMap { $0 }.max()
            let saved = unsent.map { max($0, serverRead ?? 0) } ?? (serverRead ?? 0)
            let opened = target.startPage >= 0 && target.startPage < info.pages ? target.startPage : nil
            let start = opened ?? resumeIndex(savedPagesRead: saved, pageCount: info.pages)

            var guess: ContentGuess?
            let next: Int? = local != nil ? app.downloads.neighbors(chapterId).next : nil
            let prev: Int? = local != nil ? app.downloads.neighbors(chapterId).previous : nil
            if format.isPaged {
                let about = await meta
                guess = detectContent(
                    libraryType: info.libraryType, pages: info.pageDimensions,
                    genres: about?.genres.map(\.title) ?? [], tags: about?.tags.map(\.title) ?? [], language: about?.language,
                )
            }
            strips = stripAspects(info.pageDimensions)
            lastSavedPage = saved
            lastNoted = saved
            openedAtPage = saved >= info.pages ? 0 : saved
            spentAtOpen = services.accuracy.spent(chapterId)
            currentIndex = start
            if format == .epub, opened == nil, let serverRead, start == resumeIndex(savedPagesRead: serverRead, pageCount: info.pages),
               let id = serverProgress?.bookScrollId, !id.isEmpty, id != services.places.pushed(chapterId, start) {
                startScrollId = id
            }
            state = .ready(Loaded(
                chapterId: chapterId, info: info, format: format, startIndex: start,
                nextChapterId: next, previousChapterId: prev, guess: guess,
            ))
            app.downloads.planAhead(info: info, chapterId: chapterId)
            Task { await self.loadNeighbours(info, chapterId) }
            if let ready = state.value { noteForecast(ready, pages: pagesRead(lastVisibleIndex: start, pageCount: info.pages)) }
            if !incognito {
                services.lastRead.set(LastRead(
                    chapterId: chapterId, seriesId: info.seriesId, seriesName: info.seriesName ?? "",
                    title: titleOf(info), at: Int64(Date().timeIntervalSince1970 * 1000),
                ))
            }
            innerChapters = info.contentFormat.isPaged ? detectInnerChapters(info) : []
            if innerChapters.isEmpty, info.contentFormat.isPaged { Task { await lookupInnerChapters(info) } }
        } catch is CancellationError {
        } catch {
            state = .failed(error)
        }
    }

    // the chapters before and after fill in a moment after the first page is up
    func loadNeighbours(_ info: ChapterInfoDto, _ chapterId: Int) async {
        async let n = app.reader.nextChapter(info, from: chapterId)
        async let p = app.reader.previousChapter(info, from: chapterId)
        let (next, prev) = await (n, p)
        guard case .ready(let old) = state, old.chapterId == chapterId else { return }
        state = .ready(Loaded(chapterId: old.chapterId, info: old.info, format: old.format, startIndex: old.startIndex,
                              nextChapterId: next ?? old.nextChapterId, previousChapterId: prev ?? old.previousChapterId, guess: old.guess))
    }

    // runs the work, and gives up on it after the grace period when there is one
    nonisolated private static func reachable<T: Sendable>(_ grace: Duration?, _ work: @escaping @Sendable () async -> T?) async -> T? {
        guard let grace else { return await work() }
        return await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask { try? await Task.sleep(for: grace); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    func titleOf(_ info: ChapterInfoDto) -> String {
        if let t = info.chapterTitle?.nonEmpty { return t }
        if let t = info.title?.nonEmpty { return t }
        if let v = info.volumeNumber?.nonEmpty, v != "0" { return numberedTitle(String(localized: "Volume"), v) }
        if let c = info.chapterNumber?.nonEmpty, c != "0" { return numberedTitle(String(localized: "Chapter"), c) }
        return ""
    }

    var title: String { loaded.map { titleOf($0.info) } ?? "" }

    // MARK: pages

    // The spreads of the chapter for this screen shape. They are worked out when the shape or the setting changes, not on
    // every frame the page counter moves.
    private var spreadCache: (key: String, spreads: [Spread])?

    func spreads(dual: Bool, coverAlone: Bool) -> [Spread] {
        guard let loaded else { return [] }
        let key = "\(loaded.chapterId)-\(loaded.pageCount)-\(dual)-\(coverAlone)"
        if let c = spreadCache, c.key == key { return c.spreads }
        let dims = Dictionary(loaded.info.pageDimensions?.map { ($0.pageNumber, $0) } ?? [], uniquingKeysWith: { a, _ in a })
        let built = buildSpreads(pageCount: loaded.pageCount, dual: dual, coverAlone: coverAlone) { page in
            dims[page].map { $0.isWide || $0.width > $0.height } ?? false
        }
        spreadCache = (key, built)
        return built
    }

    func pageChanged(_ index: Int) {
        guard let loaded else { return }
        let clamped = min(max(index, 0), max(loaded.pageCount - 1, 0))
        guard clamped != currentIndex else { return }
        currentIndex = clamped
        noteActivity()
        savePlace(after: clamped)
    }

    // saves the last visible page (zero based). Kavita stores pages read, so index 5 saves as 6
    func savePlace(after index: Int) {
        guard let loaded, !incognito else { return }
        let pages = pagesRead(lastVisibleIndex: index, pageCount: loaded.pageCount)
        guard pages != lastSavedPage else { return }
        let now = Date()
        // a few pages forward is reading, a bigger jump is the slider
        if loaded.format != .epub, lastNoted >= 0, (1...4).contains(pages - lastNoted) {
            services.stats.addPages(pages - lastNoted)
            if let last = lastStepAt {
                let kind = paceKind(for: loaded.format)
                let units = kind == .strips ? stripUnits(strips, from: lastNoted, until: pages) : Float(pages - lastNoted)
                notePace(kind, seconds: Float(now.timeIntervalSince(last)), units: units)
            }
        }
        lastStepAt = now
        lastNoted = pages
        if !finishedNoted, loaded.pageCount > 0, pages >= loaded.pageCount { noteFinished(loaded) }
        noteForecast(loaded, pages: pages)
        lastSavedPage = pages

        // the place is sent a moment after the last turn, so flicking through does not send every page
        saveTask?.cancel()
        let atEnd = pages >= loaded.pageCount
        saveTask = Task { [weak self] in
            if !atEnd { try? await Task.sleep(for: .seconds(1)) }
            if Task.isCancelled { return }
            await self?.send(pages)
        }
    }

    func send(_ pages: Int) async {
        guard let loaded else { return }
        let progress = PendingProgress(
            chapterId: loaded.chapterId, volumeId: loaded.info.volumeId, seriesId: loaded.info.seriesId,
            libraryId: loaded.info.libraryId, page: pages, scrollId: nil,
        )
        let onDevice = app.downloads.completed(progress.chapterId) != nil
        if onDevice {
            // save locally first so the position survives an unreachable server; a place kept in the queue is older
            app.downloads.recordProgress(progress.chapterId, pagesRead: pages, pendingSync: true)
            services.progressQueue.discard { $0.chapterId == progress.chapterId }
            let sent = (try? await app.reader.saveProgress(ProgressDto(volumeId: progress.volumeId, chapterId: progress.chapterId, pageNum: pages, seriesId: progress.seriesId, libraryId: progress.libraryId))) != nil
            if sent { app.downloads.recordProgress(progress.chapterId, pagesRead: pages, pendingSync: false) }
        } else {
            await services.progressQueue.enqueueOrSend(progress, replacing: { $0.chapterId == progress.chapterId })
        }
    }

    // Leaving the reader sends the place right away.
    func flush() {
        saveTask?.cancel()
        guard let loaded, !incognito else { return }
        let pages = pagesRead(lastVisibleIndex: currentIndex, pageCount: loaded.pageCount)
        stopSession()
        Task { await send(pages); app.downloads.sweepRead() }
        services.flush()
    }

    // MARK: finished chapters

    func noteFinished(_ loaded: Loaded) {
        finishedNoted = true
        chapterFinished = true
        let info = loaded.info
        // reaching the last page isn't reading: skimmed chapters are listed in history but grow no clover
        let read = wasReadProperly(spentSeconds: Double(spentAtOpen + spentThisOpen + liveSeconds), expectedSeconds: expectedReadSeconds(loaded))
        if read { services.stats.addChapter() }
        services.history.add(HistoryEntry(
            chapterId: loaded.chapterId, seriesId: info.seriesId, seriesName: info.seriesName ?? "", title: titleOf(info),
            at: Int64(Date().timeIntervalSince1970 * 1000), pages: info.pages, read: read,
        ))
        services.badges.check()
        if !info.isSpecial {
            services.tracker.note(seriesId: info.seriesId, titles: [info.seriesName].compactMap { $0 }, point: readPoint(volumeNumber: info.volumeNumber, chapterNumber: info.chapterNumber))
        }
    }

    func expectedReadSeconds(_ loaded: Loaded) -> Double? {
        let kind = paceKind(for: loaded.format)
        // a habitual flicker drags their own pace down, so floor it at half the default
        let perUnit = max(secondsPerUnit(for: kind), kind.defaultSecondsPerUnit * 0.5)
        let alreadyRead = spentAtOpen == 0 ? openedAtPage : 0
        if kind == .strips { return Double(stripUnits(strips, from: alreadyRead, until: loaded.info.pages) * perUnit) }
        return Double(Float(max(loaded.info.pages - alreadyRead, 0)) * perUnit)
    }

    // MARK: time and pace

    var liveSeconds: Int { sessionSince.map { Int(Date().timeIntervalSince($0)) } ?? 0 }

    func startSession() { if sessionSince == nil { sessionSince = Date() } }

    func stopSession() {
        guard let since = sessionSince else { return }
        noteReadingTime(min(Int(Date().timeIntervalSince(since)), 3600))
        sessionSince = nil
        leftTheApp = true
    }

    func noteReadingTime(_ seconds: Int) {
        spentThisOpen += seconds
        guard !incognito, let loaded else { return }
        services.stats.addSeconds(Int64(seconds))
        services.accuracy.addSpent(loaded.chapterId, seconds: seconds)
    }

    func noteActivity() {
        let now = Date()
        if now.timeIntervalSince(lastTouchAt) > 1 { touches += 1; lastTouchAt = now }
    }

    func paceKind(for format: ContentFormat) -> PaceKind {
        let library = loaded.map { LibraryKind(raw: $0.info.libraryType) }
        if format == .epub { return library == .lightNovel ? .novel : .text }
        if prefs.readingStyle == .webtoon || layout == .webtoon { return .strips }
        if format == .pdf {
            switch library { case .manga: return .manga; case .comic, .comicVine: return .pages; default: return .pdf }
        }
        return library == .manga ? .manga : .pages
    }

    func secondsPerUnit(for kind: PaceKind) -> Float {
        let seriesId = loaded?.info.seriesId
        let all = services.pace.samples
        return estimatePace(kind: kind, global: all[kind.key], series: seriesId.flatMap { all[paceKey(kind, seriesId: $0)] }, session: sessionPace[kind.key])
    }

    func notePace(_ kind: PaceKind, seconds: Float, units: Float) {
        // leaving the app mid-page is a pause, not slow reading
        let left = leftTheApp
        let busy = touches >= 3
        leftTheApp = false
        touches = 0
        if left { return }
        if let next = addPace(kind: kind, sample: sessionPace[kind.key], seconds: seconds, units: units, confirmed: busy) { sessionPace[kind.key] = next }
        if !incognito { services.pace.record(kind: kind, seconds: seconds, units: units, seriesId: loaded?.info.seriesId, confirmed: busy) }
    }

    func noteChapterPace(_ kind: PaceKind, seconds: Float, pages: Float) {
        if let next = addPace(kind: kind, sample: sessionPace[kind.key], seconds: seconds, units: pages) { sessionPace[kind.key] = next }
        services.pace.record(kind: kind, seconds: seconds, units: pages, seriesId: loaded?.info.seriesId)
    }

    var calibration: Calibration {
        guard let loaded else { return Calibration() }
        return calibrate(services.accuracy.data.outcomes[paceKind(for: loaded.format).key])
    }

    // the time left in this chapter, smoothed so it counts down steadily; also feeds the accuracy checks
    func noteForecast(_ loaded: Loaded, pages: Int) {
        guard loaded.format != .epub else { return }
        let kind = paceKind(for: loaded.format)
        let unitsLeft: Float = kind == .strips ? stripUnits(strips, from: pages, until: loaded.pageCount) : Float(max(loaded.pageCount - pages, 0))
        let raw = secondsLeft(unitsLeft: unitsLeft, secondsPerUnit: secondsPerUnit(for: kind) * calibration.correction)
        let progress = loaded.pageCount > 0 ? Float(pages) / Float(loaded.pageCount) : 0
        // a jump (slider, contents, going far back) invalidates waiting predictions
        var jumped = false
        if let previous = lastUnitsLeft { jumped = abs(unitsLeft - previous) > 5 }
        lastUnitsLeft = unitsLeft
        if smoothKind != kind || jumped { smoother.reset(); smoothKind = kind }
        smoothedLeft = unitsLeft > 0 ? Int64(smoother.next(unitsLeft: unitsLeft, target: Float(raw))) : nil
        guard !incognito else { return }
        if jumped { services.accuracy.dropChecks(loaded.chapterId) }
        let spentNow = services.accuracy.spent(loaded.chapterId) + liveSeconds
        if jumped || segmentUnits < 0 {
            segmentSpent = spentNow; segmentUnits = unitsLeft; segmentProgress = progress
        } else if unitsLeft <= kind.finishUnits {
            if let (seconds, p) = chapterPace(startUnits: segmentUnits, endUnits: unitsLeft, startProgress: segmentProgress, seconds: Float(spentNow - segmentSpent), usualSecondsPerUnit: secondsPerUnit(for: kind)) {
                noteChapterPace(kind, seconds: seconds, pages: p)
            }
            segmentUnits = -1
        }
        if unitsLeft <= kind.finishUnits { services.accuracy.finish(loaded.chapterId, spentNow: spentNow); return }
        let taken = services.accuracy.taken(loaded.chapterId)
        for (spot, at) in checkSpots.enumerated() where taken & (1 << spot) == 0 && progress >= at && progress < at + checkSpotSlack {
            services.accuracy.check(loaded.chapterId, kind: kind.key, predictedSeconds: Int(raw), spentNow: spentNow, spot: spot, unitsLeft: Int(unitsLeft))
        }
    }

    // the streak as it stands with the time spent in this sitting
    func streak() -> StreakStatus? {
        incognito ? nil : services.stats.streak(liveSeconds: Int64(liveSeconds))
    }

    // MARK: bookmarks

    var bookmarksHere: [Bookmark] { services.bookmarks.items.filter { $0.chapterId == target.chapterId } }
    var isBookmarked: Bool { bookmarksHere.contains { $0.page == currentIndex } }

    // true when the mark was added, so the caller can ask for a note
    @discardableResult
    func toggleBookmark() -> Bool {
        guard let loaded else { return false }
        let mark = Bookmark(
            chapterId: loaded.chapterId, seriesId: loaded.info.seriesId, seriesName: loaded.info.seriesName ?? "",
            title: titleOf(loaded.info), page: currentIndex, note: "", at: Int64(Date().timeIntervalSince1970 * 1000),
        )
        return services.bookmarks.toggle(mark)
    }

    func setBookmarkNote(_ note: String) { services.bookmarks.setNote(chapterId: target.chapterId, page: currentIndex, note: note) }

    // MARK: this series' own choices

    func remember(_ change: (inout SeriesReaderPrefs) -> Void) {
        guard let seriesId = loaded?.info.seriesId else { return }
        services.seriesPrefs.update(seriesId, change)
    }

    func forgetSeriesPrefs() { if let id = loaded?.info.seriesId { services.seriesPrefs.clear(id) } }

    // MARK: sleep timer

    func startSleep(minutes: Int) {
        cancelSleep()
        let until = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                let left = until.timeIntervalSinceNow
                if left <= 0 { self?.sleepLeft = nil; self?.sleepDone = true; return }
                self?.sleepLeft = left
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func sleepAtEndOfChapter() {
        cancelSleep()
        sleepAtChapterEnd = true
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                if self?.chapterFinished == true { self?.sleepAtChapterEnd = false; self?.sleepDone = true; return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func cancelSleep() {
        sleepTask?.cancel(); sleepTask = nil
        sleepLeft = nil; sleepAtChapterEnd = false; sleepDone = false
    }

}
