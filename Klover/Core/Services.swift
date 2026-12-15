import Foundation

// Everything that is kept per account, in one place, so the screens and the reader share the same stores.
@MainActor
final class Services {
    let storage = AccountStorage()
    let bookmarks: Bookmarks
    let history: ReadingHistory
    let lastRead: AccountStore<LastRead>
    let stats: ReadingStats
    let pace: ReadingPace
    let accuracy: ReadingAccuracy
    let seriesPrefs: SeriesReaderStore
    let progressQueue: RetryQueue<PendingProgress>
    let markQueue: RetryQueue<PendingMark>
    private(set) var badges: BadgeTracker!
    let tracker: Tracker
    let places: BookPlaces
    let highlights: Highlights

    init(reader: ReaderRepository, library: LibraryRepository, settings: AppSettings) {
        let storage = self.storage
        bookmarks = Bookmarks(storage)
        history = ReadingHistory(storage)
        lastRead = AccountStore(storage, file: "last-read.json", initial: LastRead())
        stats = ReadingStats(storage)
        pace = ReadingPace(storage)
        accuracy = ReadingAccuracy(storage)
        seriesPrefs = SeriesReaderStore(storage)
        tracker = Tracker(storage: storage)
        places = BookPlaces(storage)
        highlights = Highlights(storage)
        progressQueue = RetryQueue(
            store: AccountStore(storage, file: "progress-queue.json", initial: []), group: \.chapterId,
            accountKey: { storage.key },
            send: { p in
                try await reader.saveProgress(ProgressDto(volumeId: p.volumeId, chapterId: p.chapterId, pageNum: p.page, seriesId: p.seriesId, libraryId: p.libraryId, bookScrollId: p.scrollId))
            },
        )
        markQueue = RetryQueue(
            store: AccountStore(storage, file: "mark-queue.json", initial: []), group: \.seriesId,
            accountKey: { storage.key },
            send: { m in
                switch m.kind {
                case .series: try await library.markSeries(m.seriesId, read: m.read)
                case .volume: try await library.markVolume(seriesId: m.seriesId, volumeId: m.id, read: m.read)
                case .chapter: try await library.markChapter(seriesId: m.seriesId, chapterId: m.id, read: m.read)
                }
            },
        )
        badges = BadgeTracker(storage: storage, services: self, settings: settings)
    }

    // called when the signed-in account changes: every store loads that account's file
    func accountChanged(_ session: Session?) {
        storage.use(session)
        bookmarks.store.sync(); history.store.sync(); lastRead.sync(); stats.store.sync(); pace.store.sync()
        accuracy.store.sync(); seriesPrefs.store.sync(); progressQueue.store.sync(); markQueue.store.sync()
        badges.seen.sync(); badges.recapNotice.sync(); places.store.sync(); highlights.store.sync(); tracker.store.sync()
        progressQueue.start()
        markQueue.start()
    }

    func flush() {
        bookmarks.store.flush(); history.store.flush(); lastRead.flush(); stats.store.flush(); pace.store.flush()
        accuracy.store.flush(); seriesPrefs.store.flush(); progressQueue.store.flush(); markQueue.store.flush()
        badges.seen.flush(); badges.recapNotice.flush(); places.store.flush(); highlights.store.flush(); tracker.store.flush()
    }
}
