import Foundation

// where an EPUB was left inside its section, as a share of the section's screens. Kavita only keeps the section.
// speech is the position in the section's text, which stays right when the font or the screen size changes; -1 when unknown.
// pushed is the place in the page that was last sent to the server (bookScrollId), to tell if another device moved it since
nonisolated struct BookPlace: Codable, Equatable, Sendable {
    var chapterId: Int
    var section: Int
    var fraction: Double
    var speech = -1
    var pushed = ""
}

@MainActor
final class BookPlaces {
    let store: AccountStore<[BookPlace]>
    private static let maxPlaces = 200
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "book-places.json", initial: []) }

    // 0 (the top of the section) when the saved place is in another section, e.g. after reading on another device
    func fraction(_ chapterId: Int, _ section: Int) -> Double {
        min(max(store.value.first { $0.chapterId == chapterId && $0.section == section }?.fraction ?? 0, 0), 1)
    }

    func speech(_ chapterId: Int, _ section: Int) -> Int { store.value.first { $0.chapterId == chapterId && $0.section == section }?.speech ?? -1 }

    func set(_ chapterId: Int, section: Int, fraction: Double, speech: Int = -1) {
        store.update { list in
            let before = list.first { $0.chapterId == chapterId }
            let pushed = before?.section == section ? (before?.pushed ?? "") : ""
            list.removeAll { $0.chapterId == chapterId }
            list.append(BookPlace(chapterId: chapterId, section: section, fraction: fraction, speech: speech, pushed: pushed))
            if list.count > Self.maxPlaces { list.removeFirst(list.count - Self.maxPlaces) }
        }
    }

    // what was last sent to the server for this section, empty when nothing was
    func pushed(_ chapterId: Int, _ section: Int) -> String { store.value.first { $0.chapterId == chapterId && $0.section == section }?.pushed ?? "" }

    func markPushed(_ chapterId: Int, section: Int, id: String) {
        store.update { list in if let i = list.firstIndex(where: { $0.chapterId == chapterId }) { list[i].section = section; list[i].pushed = id } }
    }
}

// A stretch of an EPUB section the reader marked, with an optional note. from..<until are positions in the section's text,
// which stay put when the font or the screen changes; the words themselves are kept as well, so the mark can be found again
// if the book's text moves a little.
nonisolated struct BookHighlight: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: Int64
    var chapterId: Int
    var seriesId: Int
    var seriesName: String
    var title: String
    var section: Int
    var from: Int
    var until: Int
    var text: String
    var color = 0
    var note = ""
    var at: Int64 = 0
}

nonisolated let highlightColors: [(name: String, hex: String)] = [("Yellow", "#FFD84D"), ("Green", "#7BD88F"), ("Blue", "#6CB6FF"), ("Pink", "#FF8FB1")]

nonisolated func looseText(_ s: String) -> (text: [Character], origin: [Int]) {
    var out: [Character] = [], origin: [Int] = []
    var space = true
    for (i, c) in s.enumerated() {
        let like: Character
        if c.isWhitespace || c == "\u{00A0}" || c == "\u{202F}" { like = " " }
        else if c == "\u{2018}" || c == "\u{2019}" { like = "'" }
        else if c == "\u{201C}" || c == "\u{201D}" { like = "\"" }
        else { like = Character(String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)) }
        if like == " " { if space { continue }; space = true } else { space = false }
        out.append(like); origin.append(i)
    }
    origin.append(s.count)
    return (out, origin)
}

extension BookHighlight {
    // where the highlight stands in the text now: the place it was made at if the words are still there, else the nearest
    // place where they are, else nowhere
    func anchored(in speech: String) -> Range<Int>? {
        let kept = String(text.prefix(600))
        guard !kept.isEmpty, until > from else { return nil }
        let chars = Array(speech), wanted = Array(kept)
        let length = min(until - from, wanted.count)
        if from >= 0, from + length <= chars.count, Array(chars[from..<from + length]) == Array(wanted[0..<length]) {
            return from..<(from + min(until - from, chars.count - from))
        }
        var best = -1
        var i = 0
        while i + wanted.count <= chars.count {
            if chars[i] == wanted[0], Array(chars[i..<i + wanted.count]) == wanted, best < 0 || abs(i - from) < abs(best - from) { best = i }
            i += 1
        }
        if best >= 0 { return best..<(best + min(until - from, chars.count - best)) }
        // the book's text may have changed a little: look for the words ignoring case, accents and the kind of space
        let book = looseText(speech), needle = looseText(kept).text
        guard needle.count >= 12 else { return nil }
        var found: Int?
        var j = 0
        while j + needle.count <= book.text.count {
            if book.text[j] == needle[0], Array(book.text[j..<j + needle.count]) == needle {
                if found == nil || abs(book.origin[j] - from) < abs(book.origin[found!] - from) { found = j }
            }
            j += 1
        }
        guard let start = found else { return nil }
        let s = book.origin[start]
        let e = until - from > kept.count ? min(s + (until - from), chars.count) : book.origin[min(start + needle.count, book.origin.count - 1)]
        return s..<e
    }
}

@MainActor
final class Highlights {
    let store: AccountStore<[BookHighlight]>
    init(_ storage: AccountStorage) { store = AccountStore(storage, file: "highlights.json", initial: []) }
    var items: [BookHighlight] { store.value }

    @discardableResult
    func add(_ item: BookHighlight) -> BookHighlight {
        var made = item
        store.update { list in
            while list.contains(where: { $0.id == made.id }) { made.id += 1 }
            list.append(made)
            if list.count > 3000 { list.removeFirst(list.count - 3000) }
        }
        return made
    }

    func recolor(_ id: Int64, _ color: Int) { store.update { for i in $0.indices where $0[i].id == id { $0[i].color = color } } }
    func setNote(_ id: Int64, _ note: String) { store.update { for i in $0.indices where $0[i].id == id { $0[i].note = String(note.prefix(600)) } } }
    func remove(_ id: Int64) { store.update { $0.removeAll { $0.id == id } } }
}
