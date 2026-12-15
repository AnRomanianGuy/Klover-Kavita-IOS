import CryptoKit
import Foundation

// MangaDex's public catalogue, asked only when the reader has the features on: real volume covers, and the chapters inside a volume
// that holds several in one file. It has its own session and never touches the Kavita server; only the series title (and, for
// chapters, the volume number) is sent, and every answer is kept on the device.

// MangaDex only knows manga, comics and light novels, so only libraries of those kinds are ever asked about there
nonisolated func asksMangaDex(_ kind: LibraryKind?) -> Bool {
    switch kind {
    case .manga, .comic, .comicVine, .lightNovel: true
    default: false
    }
}

nonisolated struct LookupChapter: Codable, Sendable, Equatable {
    var number: String
    var title: String?
    var pages: Int
}

// a chapter found inside a single file, by the page it starts on
nonisolated struct InnerChapter: Sendable, Identifiable, Equatable {
    var start: Int
    var endExclusive: Int
    var number: String?
    // set when one file holds several volumes: "Vol. 2 · Chapter 3"
    var volume: String?
    // a name read from the page names that is not a number ("Prologue")
    var label: String?
    // the chapter's own name when it has one (from MangaDex)
    var name: String?
    // from a catalogue, so the start is only close
    var estimated = false
    var id: Int { start }
    var pages: Int { endExclusive - start }

    // what to call it, in the reader's language
    var title: String {
        if let label { return label }
        let chapter = String(localized: "Chapter \(number ?? "")")
        return volume.map { String(localized: "Vol. \($0) · \(chapter)") } ?? chapter
    }
}

nonisolated struct MangaCandidate: Sendable {
    var id: String
    var titles: [String]
}

nonisolated enum MangaMatch {
    static func normalize(_ title: String) -> String { String(title.lowercased().filter { $0.isLetter || $0.isNumber }) }

    private static func words(_ title: String) -> Set<String> {
        Set(title.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init))
    }

    // the same title as a query (ignoring case and punctuation) or sharing 80% of its words; unsure is nil, as a wrong match shows wrong chapters
    static func best(queries: [String], candidates: [MangaCandidate]) -> MangaCandidate? {
        let wanted = queries.map(normalize).filter { !$0.isEmpty }
        if let exact = candidates.first(where: { c in c.titles.contains { wanted.contains(normalize($0)) } }) { return exact }
        var best: MangaCandidate?
        var bestScore: Float = 0.8
        for candidate in candidates {
            for title in candidate.titles {
                for query in queries {
                    let a = words(query), b = words(title)
                    if a.isEmpty || b.isEmpty { continue }
                    let score = Float(a.intersection(b).count) / Float(a.union(b).count)
                    if score >= bestScore { best = candidate; bestScore = score }
                }
            }
        }
        return best
    }

    static func parseSearch(_ data: Data) -> [MangaCandidate] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let items = root["data"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let id = item["id"] as? String, let attributes = item["attributes"] as? [String: Any] else { return nil }
            var titles: [String] = []
            titles += (attributes["title"] as? [String: Any])?.values.compactMap { $0 as? String } ?? []
            for alt in attributes["altTitles"] as? [[String: Any]] ?? [] { titles += alt.values.compactMap { $0 as? String } }
            return MangaCandidate(id: id, titles: titles)
        }
    }

    // volume number -> cover URL; the Japanese cover first, then the English one, when a volume has several
    static func parseCovers(_ data: Data, mangaId: String) -> [Int: String] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let items = root["data"] as? [[String: Any]] else { return [:] }
        var best: [Int: (rank: Int, url: String)] = [:]
        for item in items {
            guard let attributes = item["attributes"] as? [String: Any],
                  let volume = (attributes["volume"] as? String).flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }), volume > 0,
                  let file = attributes["fileName"] as? String, !file.isEmpty, !file.contains("/") else { continue }
            let rank: Int
            switch attributes["locale"] as? String { case "ja": rank = 0; case "en": rank = 1; default: rank = 2 }
            if best[volume].map({ rank < $0.rank }) ?? true {
                best[volume] = (rank, "https://uploads.mangadex.org/covers/\(mangaId)/\(file).512.jpg")
            }
        }
        return best.mapValues(\.url)
    }

    static func parseVolumeChapters(_ data: Data) -> [LookupChapter] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let items = root["data"] as? [[String: Any]] else { return [] }
        let all: [LookupChapter] = items.compactMap { item in
            guard let attributes = item["attributes"] as? [String: Any],
                  let number = (attributes["chapter"] as? String)?.trimmingCharacters(in: .whitespaces), !number.isEmpty else { return nil }
            let pages = attributes["pages"] as? Int ?? 0
            if pages <= 0 { return nil }
            let title = (attributes["title"] as? String)?.trimmingCharacters(in: .whitespaces)
            return LookupChapter(number: number, title: title?.isEmpty == false ? title : nil, pages: pages)
        }
        // the same chapter by several groups: the longest copy
        var byNumber: [String: LookupChapter] = [:]
        for chapter in all where chapter.pages > (byNumber[chapter.number]?.pages ?? 0) { byNumber[chapter.number] = chapter }
        return byNumber.values.sorted { (Float($0.number) ?? .greatestFiniteMagnitude) < (Float($1.number) ?? .greatestFiniteMagnitude) }
    }
}

private nonisolated let minPages = 3

// the catalogue's page counts are shared out over the file's pages, so the starts are only estimates
nonisolated func estimateInnerChapters(_ chapters: [LookupChapter], filePages: Int) -> [InnerChapter] {
    guard chapters.count >= 2, filePages >= chapters.count * minPages else { return [] }
    let total = chapters.reduce(0) { $0 + $1.pages }
    guard total > 0 else { return [] }
    // a file holding one chapter of the volume isn't the whole volume: the page counts must be close
    let ratio = Float(filePages) / Float(total)
    guard ratio >= 0.5, ratio <= 2 else { return [] }
    var starts = [Int](repeating: 0, count: chapters.count)
    var cumulative = 0
    for i in chapters.indices {
        starts[i] = i == 0 ? 0 : max(Int((Float(filePages) * Float(cumulative) / Float(total)).rounded()), starts[i - 1] + minPages)
        cumulative += chapters[i].pages
    }
    guard filePages - starts[starts.count - 1] >= minPages else { return [] }
    return chapters.indices.map { i in
        InnerChapter(
            start: starts[i], endExclusive: i + 1 < chapters.count ? starts[i + 1] : filePages,
            number: chapters[i].number, volume: nil, label: nil, name: chapters[i].title, estimated: true,
        )
    }
}

actor MangaDexLookup {
    static let shared = MangaDexLookup()

    private let session: URLSession
    private let dir: URL
    private var matches: [String: String?] = [:]

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.httpAdditionalHeaders = ["User-Agent": "Klover (iOS Kavita client)"]
        session = URLSession(configuration: config)
        dir = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory).appendingPathComponent("MangaDex", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    // MARK: covers

    // volume number -> cover URL, or nil when nothing is known (or, with network off, nothing is kept)
    func volumeCovers(titles: [String], network: Bool) async -> [Int: String]? {
        let usable = Self.usable(titles)
        guard let first = usable.first else { return nil }
        let file = dir.appendingPathComponent("covers-\(Self.key(first)).json")
        if let kept: [String: String] = read(file) { return kept.isEmpty ? nil : Dictionary(uniqueKeysWithValues: kept.compactMap { k, v in Int(k).map { ($0, v) } }) }
        guard network else { return nil }
        guard let found = try? await fetchCovers(usable) else { return nil }
        write(Dictionary(uniqueKeysWithValues: found.map { (String($0.key), $0.value) }), to: file)
        return found.isEmpty ? nil : found
    }

    private func fetchCovers(_ titles: [String]) async throws -> [Int: String] {
        guard let id = try await mangaId(titles) else { return [:] }
        let data = try await get("https://api.mangadex.org/cover", [("manga[]", id), ("limit", "100"), ("order[volume]", "asc")])
        return MangaMatch.parseCovers(data, mangaId: id)
    }

    // MARK: chapters

    func volumeChapters(titles: [String], volume: Int, network: Bool) async -> [LookupChapter]? {
        let usable = Self.usable(titles)
        guard let first = usable.first else { return nil }
        let file = dir.appendingPathComponent("chapters-\(Self.key(first, volume)).json")
        if let kept: [LookupChapter] = read(file) { return kept.isEmpty ? nil : kept }
        guard network else { return nil }
        guard let found = try? await fetchChapters(usable, volume: volume) else { return nil }
        write(found, to: file)
        return found.isEmpty ? nil : found
    }

    private func fetchChapters(_ titles: [String], volume: Int) async throws -> [LookupChapter] {
        guard let id = try await mangaId(titles) else { return [] }
        let data = try await get("https://api.mangadex.org/chapter", [
            ("manga", id), ("volume[]", String(volume)), ("translatedLanguage[]", "en"), ("includeExternalUrl", "0"),
            ("order[chapter]", "asc"), ("limit", "100"),
        ])
        return MangaMatch.parseVolumeChapters(data)
    }

    // MARK: shared

    // the series on MangaDex that the titles name, or nil when none is a sure match; the match is kept for the run
    private func mangaId(_ titles: [String]) async throws -> String? {
        let key = Self.key(titles[0])
        if let known = matches[key] { return known }
        let data = try await get("https://api.mangadex.org/manga", [("title", titles[0]), ("limit", "6"), ("order[relevance]", "desc")])
        let id = MangaMatch.best(queries: titles, candidates: MangaMatch.parseSearch(data))?.id
        matches[key] = id
        return id
    }

    private func get(_ url: String, _ query: [(String, String)]) async throws -> Data {
        var components = URLComponents(string: url)
        components?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = components?.url else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private static func usable(_ titles: [String]) -> [String] {
        var seen = Set<String>()
        return titles.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func key(_ title: String, _ volume: Int? = nil) -> String {
        let digest = SHA256.hash(data: Data("\(MangaMatch.normalize(title))|\(volume.map(String.init) ?? "")".utf8))
        return digest.prefix(10).map { String(format: "%02x", $0) }.joined()
    }

    // answers are kept 60 days, an empty one 3 days; a failed request is not kept, as it may only be the network
    private func read<T: Decodable>(_ file: URL) -> T? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path), let modified = attributes[.modificationDate] as? Date,
              let data = try? Data(contentsOf: file), let value = try? JSONDecoder().decode(T.self, from: data) else { return nil }
        let empty = (value as? [String: String])?.isEmpty == true || (value as? [LookupChapter])?.isEmpty == true
        return Date().timeIntervalSince(modified) < (empty ? 3 : 60) * 86_400 ? value : nil
    }

    private func write<T: Encodable>(_ value: T, to file: URL) {
        if let data = try? JSONEncoder().encode(value) { try? data.write(to: file, options: .atomic) }
    }

    func clear() { try? FileManager.default.removeItem(at: dir); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); matches = [:] }
}
