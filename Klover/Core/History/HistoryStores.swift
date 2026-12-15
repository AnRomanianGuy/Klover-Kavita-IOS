import Foundation

nonisolated struct Bookmark: Codable, Equatable, Hashable, Sendable {
    var chapterId: Int
    var seriesId: Int
    var seriesName: String
    var title: String
    var page: Int
    var note = ""
    var at: Int64 = 0
    // for an EPUB, the position in the text of the section; -1 for the others
    var place = -1
}

private nonisolated let maxBookmarks = 400

nonisolated func toggled(_ list: [Bookmark], _ bookmark: Bookmark) -> [Bookmark] {
    let there = list.contains { $0.chapterId == bookmark.chapterId && $0.page == bookmark.page }
    if there { return list.filter { !($0.chapterId == bookmark.chapterId && $0.page == bookmark.page) } }
    return Array((list + [bookmark]).suffix(maxBookmarks))
}

// a mark in an EPUB belongs to one screen: it counts when its place lies in from..<until, and a second tap takes it off
nonisolated func toggledWithin(_ list: [Bookmark], _ bookmark: Bookmark, until: Int) -> [Bookmark] {
    let inside: (Bookmark) -> Bool = { $0.chapterId == bookmark.chapterId && $0.page == bookmark.page && ($0.place >= bookmark.place && $0.place < until) }
    return list.contains(where: inside) ? list.filter { !inside($0) } : Array((list + [bookmark]).suffix(maxBookmarks))
}

@MainActor
final class Bookmarks {
    let store: AccountStore<[Bookmark]>
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "bookmarks.json", initial: []) }

    var items: [Bookmark] { store.value }

    @discardableResult
    func toggle(_ bookmark: Bookmark) -> Bool {
        store.update { $0 = toggled($0, bookmark) }
        return store.value.contains { $0.chapterId == bookmark.chapterId && $0.page == bookmark.page }
    }

    @discardableResult
    func toggleWithin(_ bookmark: Bookmark, until: Int) -> Bool {
        store.update { $0 = toggledWithin($0, bookmark, until: until) }
        return store.value.contains { $0.chapterId == bookmark.chapterId && $0.page == bookmark.page && $0.place >= bookmark.place && $0.place < until }
    }

    func setNote(chapterId: Int, page: Int, note: String, place: Int = -1) {
        store.update { list in
            for i in list.indices where list[i].chapterId == chapterId && list[i].page == page && list[i].place == place {
                list[i].note = String(note.prefix(300))
            }
        }
    }

    func remove(_ bookmark: Bookmark) { store.update { $0.removeAll { $0 == bookmark } } }
}

nonisolated struct LastRead: Codable, Equatable, Sendable {
    var chapterId = 0
    var seriesId = 0
    var seriesName = ""
    var title = ""
    var at: Int64 = 0

    var exists: Bool { chapterId > 0 }

    // "Series · Chapter 4", without repeating words (a book often has its own name as title)
    var label: String {
        let blank = title.trimmingCharacters(in: .whitespaces).isEmpty
        let repeats = blank || seriesName.localizedCaseInsensitiveContains(title) || title.localizedCaseInsensitiveContains(seriesName)
        if repeats { return seriesName.isEmpty ? title : seriesName }
        return [seriesName, title].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var shortLabel: String { seriesName.isEmpty ? title : seriesName }
}

nonisolated struct HistoryEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    var chapterId: Int
    var seriesId: Int
    var seriesName: String
    var title: String
    var at: Int64
    var pages = 0
    var leaves = 0
    // flicked-through chapters don't count for clovers, badges or the recap; old entries do
    var read = true

    var id: String { "\(chapterId)-\(at)" }
}

private nonisolated let maxEntries = 600
nonisolated let sameSittingMillis: Int64 = 12 * 60 * 60 * 1000

nonisolated func withEntry(_ entries: [HistoryEntry], _ entry: HistoryEntry) -> [HistoryEntry] {
    let rest = entries.filter { !($0.chapterId == entry.chapterId && abs(entry.at - $0.at) < sameSittingMillis) }
    return Array((rest + [entry]).sorted { $0.at < $1.at }.suffix(maxEntries))
}

nonisolated func groupByDay(_ entries: [HistoryEntry], calendar: Calendar = .current) -> [(day: Date, entries: [HistoryEntry])] {
    let grouped = Dictionary(grouping: entries) { calendar.startOfDay(for: Date(timeIntervalSince1970: Double($0.at) / 1000)) }
    return grouped.map { ($0.key, $0.value.sorted { $0.at > $1.at }) }.sorted { $0.day > $1.day }
}

@MainActor
final class ReadingHistory {
    let store: AccountStore<[HistoryEntry]>
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "history.json", initial: []) }

    var entries: [HistoryEntry] { store.value }

    // The clover is decided once and kept with the entry; finishing the same chapter again in a sitting replaces the
    // entry and keeps it. A skim is listed but grows nothing and keeps a clover from a moment ago.
    func add(_ entry: HistoryEntry) {
        store.update { entries in
            let replaced = entries.first { $0.chapterId == entry.chapterId && abs(entry.at - $0.at) < sameSittingMillis }
            if !entry.read, replaced?.read == true { return }
            var e = entry
            if !entry.read { e.leaves = 0 }
            else if let kept = replaced, kept.read, kept.leaves > 0 { e.leaves = kept.leaves }
            else { e.leaves = rollFor(entries, entry) }
            entries = withEntry(entries, e)
        }
    }

    func remove(_ entry: HistoryEntry) { store.update { $0.removeAll { $0 == entry } } }
    func clear() { store.set([]) }
}
