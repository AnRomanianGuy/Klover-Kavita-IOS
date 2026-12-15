import Foundation

nonisolated enum TrackStatus: String, Codable, CaseIterable, Sendable {
    case reading = "CURRENT", planning = "PLANNING", completed = "COMPLETED", paused = "PAUSED", dropped = "DROPPED", repeating = "REPEATING"
    var label: String {
        switch self {
        case .reading: String(localized: "Reading")
        case .planning: String(localized: "Planning")
        case .completed: String(localized: "Completed")
        case .paused: String(localized: "Paused")
        case .dropped: String(localized: "Dropped")
        case .repeating: String(localized: "Re-reading")
        }
    }
}

// a manga or novel on AniList; chapters and volumes are only known once the series is finished
nonisolated struct TrackMedia: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: Int
    var title: String
    var synonyms: [String] = []
    var cover: String?
    var chapters: Int?
    var volumes: Int?
    var format: String?
    var names: [String] { [title] + synonyms }
}

// the person's own entry for a media; score is out of 100 whatever scoring the person picked on AniList
nonisolated struct TrackEntry: Equatable, Sendable {
    var entryId: Int
    var status: TrackStatus?
    var progress: Int
    var progressVolumes: Int
    var score: Int
}

nonisolated struct TrackedMedia: Sendable { var media: TrackMedia; var entry: TrackEntry? }
nonisolated struct TrackUser: Sendable { var id: Int; var name: String }
nonisolated struct FuzzyDate: Equatable, Sendable { var year: Int; var month: Int; var day: Int }

// what is written to an entry; a field that is nil is left as it is
nonisolated struct EntryChange: Equatable, Sendable {
    var status: TrackStatus?
    var progress: Int?
    var progressVolumes: Int?
    var score: Int?
    var startedAt: FuzzyDate?
    var completedAt: FuzzyDate?
    var isEmpty: Bool { status == nil && progress == nil && progressVolumes == nil && score == nil && startedAt == nil && completedAt == nil }
}

nonisolated struct TrackAuthError: Error {}
nonisolated struct TrackBusyError: Error {}

private nonisolated let mediaFields = "id title{romaji english native} synonyms coverImage{large} chapters volumes format"
private nonisolated let entryFields = "id status progress progressVolumes score(format:POINT_100)"

// AniList's GraphQL, over a session of its own that never sees a Kavita address or token
nonisolated struct AniListAPI: Sendable {
    var url = URL(string: "https://graphql.anilist.co")!

    func viewer(_ token: String) async throws -> TrackUser {
        guard let u = Self.parseViewer(try await post(token, "query{Viewer{id name}}")) else { throw TrackAuthError() }
        return u
    }

    // no sign-in needed to look things up
    func search(_ text: String, token: String?) async throws -> [TrackMedia] {
        Self.parseSearch(try await post(token, "query($s:String){Page(perPage:12){media(search:$s,type:MANGA,sort:SEARCH_MATCH){\(mediaFields)}}}", ["s": text.trimmingCharacters(in: .whitespaces)]))
    }

    func media(_ token: String, id: Int) async throws -> TrackedMedia? {
        Self.parseTracked(try await post(token, "query($m:Int){Media(id:$m,type:MANGA){\(mediaFields) mediaListEntry{\(entryFields)}}}", ["m": id]))
    }

    func save(_ token: String, mediaId: Int, change: EntryChange) async throws -> TrackEntry {
        var vars: [String: Any] = ["m": mediaId]
        var declared = "$m:Int", args = "mediaId:$m"
        func add(_ name: String, _ type: String, _ arg: String, _ value: Any) { declared += ",$\(name):\(type)"; args += ",\(arg):$\(name)"; vars[name] = value }
        if let v = change.status { add("st", "MediaListStatus", "status", v.rawValue) }
        if let v = change.progress { add("p", "Int", "progress", v) }
        if let v = change.progressVolumes { add("pv", "Int", "progressVolumes", v) }
        if let v = change.score { add("sc", "Int", "scoreRaw", v) }
        if let v = change.startedAt { add("sa", "FuzzyDateInput", "startedAt", ["year": v.year, "month": v.month, "day": v.day]) }
        if let v = change.completedAt { add("ca", "FuzzyDateInput", "completedAt", ["year": v.year, "month": v.month, "day": v.day]) }
        let text = try await post(token, "mutation(\(declared)){SaveMediaListEntry(\(args)){\(entryFields)}}", vars)
        guard let e = Self.parseSaved(text) else { throw URLError(.badServerResponse) }
        return e
    }

    func remove(_ token: String, entryId: Int) async throws {
        _ = try await post(token, "mutation($id:Int){DeleteMediaListEntry(id:$id){deleted}}", ["id": entryId])
    }

    private func post(_ token: String?, _ query: String, _ variables: [String: Any] = [:]) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Klover (iOS Kavita client)", forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let (data, response) = try await URLSession.shared.data(for: request)
        let text = String(decoding: data, as: UTF8.self)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw TrackBusyError() }
        if code == 401 || text.contains("Invalid token") { throw TrackAuthError() }
        guard (200..<300).contains(code) else { throw URLError(.badServerResponse) }
        return text
    }

    // MARK: parsing

    private static func root(_ json: String) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] }

    static func parseViewer(_ json: String) -> TrackUser? {
        guard let v = ((root(json)?["data"] as? [String: Any])?["Viewer"]) as? [String: Any], let id = v["id"] as? Int else { return nil }
        return TrackUser(id: id, name: (v["name"] as? String) ?? "")
    }

    private static func mediaOf(_ item: [String: Any]) -> TrackMedia? {
        guard let id = item["id"] as? Int else { return nil }
        let titles = item["title"] as? [String: Any]
        let names = ["english", "romaji", "native"].compactMap { (titles?[$0] as? String)?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let main = names.first else { return nil }
        let synonyms = (item["synonyms"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
        var seen = Set<String>()
        let others = (Array(names.dropFirst()) + synonyms).filter { !$0.isEmpty && seen.insert($0).inserted }
        let chapters = item["chapters"] as? Int, volumes = item["volumes"] as? Int
        return TrackMedia(id: id, title: main, synonyms: others, cover: (item["coverImage"] as? [String: Any])?["large"] as? String,
                          chapters: chapters.flatMap { $0 > 0 ? $0 : nil }, volumes: volumes.flatMap { $0 > 0 ? $0 : nil }, format: item["format"] as? String)
    }

    static func parseSearch(_ json: String) -> [TrackMedia] {
        let items = (((root(json)?["data"] as? [String: Any])?["Page"] as? [String: Any])?["media"]) as? [[String: Any]] ?? []
        return items.compactMap(mediaOf)
    }

    private static func entryOf(_ item: [String: Any]?) -> TrackEntry? {
        guard let item, let id = item["id"] as? Int else { return nil }
        return TrackEntry(entryId: id, status: (item["status"] as? String).flatMap(TrackStatus.init(rawValue:)), progress: item["progress"] as? Int ?? 0,
                          progressVolumes: item["progressVolumes"] as? Int ?? 0, score: item["score"] as? Int ?? 0)
    }

    static func parseTracked(_ json: String) -> TrackedMedia? {
        guard let m = ((root(json)?["data"] as? [String: Any])?["Media"]) as? [String: Any], let media = mediaOf(m) else { return nil }
        return TrackedMedia(media: media, entry: entryOf(m["mediaListEntry"] as? [String: Any]))
    }

    static func parseSaved(_ json: String) -> TrackEntry? {
        entryOf(((root(json)?["data"] as? [String: Any])?["SaveMediaListEntry"]) as? [String: Any])
    }

    // the access token in the address AniList sends the browser to: klover://anilist-auth#access_token=...&token_type=Bearer
    static func tokenFromRedirect(_ fragment: String?) -> String? {
        for pair in (fragment ?? "").split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2, kv[0] == "access_token", !kv[1].trimmingCharacters(in: .whitespaces).isEmpty { return kv[1] }
        }
        return nil
    }
}

// MARK: rules

// where in a series a chapter just finished sits: its volume and chapter number, nil when it has none
nonisolated struct ReadPoint: Codable, Equatable, Sendable {
    var volume: Int?
    var chapter: Int?
    var usable: Bool { volume != nil || chapter != nil }

    // two chapters finished before anything was sent become one update, the furthest of each
    func furthest(_ o: ReadPoint) -> ReadPoint {
        ReadPoint(volume: [volume, o.volume].compactMap { $0 }.max(), chapter: [chapter, o.chapter].compactMap { $0 }.max())
    }
}

// Kavita's numbers come as text and say "no number" with 0 or -100000. 10.5 counts as 10: AniList counts whole chapters
nonisolated func readPoint(volumeNumber: String?, chapterNumber: String?) -> ReadPoint {
    func whole(_ t: String?) -> Int? { t.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0 >= 1 ? Int($0.rounded(.down)) : nil } }
    return ReadPoint(volume: whole(volumeNumber), chapter: whole(chapterNumber))
}

// What to write after a chapter was finished, or nil when AniList already has this or more. Progress only moves forward.
// A series counted in chapters moves the chapter count; one that only has volumes moves the volume count. Reading makes a
// series "Reading" again unless it is being re-read, and passing the last chapter or volume of a finished series completes it.
nonisolated func changeFor(entry: TrackEntry?, media: TrackMedia, point: ReadPoint, today: FuzzyDate) -> EntryChange? {
    let chapter = point.chapter.flatMap { $0 > (entry?.progress ?? 0) ? $0 : nil }
    let volume = point.chapter == nil ? point.volume.flatMap { $0 > (entry?.progressVolumes ?? 0) ? $0 : nil } : nil
    if chapter == nil && volume == nil { return nil }
    let chapters = chapter ?? entry?.progress ?? 0
    let volumes = volume ?? entry?.progressVolumes ?? 0
    let finished = (chapter != nil && media.chapters != nil && chapters >= media.chapters!) || (volume != nil && media.volumes != nil && volumes >= media.volumes!)
    var status: TrackStatus?
    if finished { status = .completed }
    else if entry?.status == .reading || entry?.status == .repeating { status = nil }
    else { status = .reading }
    if status == entry?.status { status = nil }
    return EntryChange(status: status, progress: chapter, progressVolumes: volume,
                       startedAt: (entry == nil || entry?.status == .planning) ? today : nil, completedAt: status == .completed ? today : nil)
}

nonisolated func normalizeTitle(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        .replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
}

// the one series on AniList that has the same title as the Kavita series, ignoring case and punctuation. Two or none is nil:
// a wrong series on someone's list is worse than a series they link by hand
nonisolated func exactMatch(titles: [String], found: [TrackMedia]) -> TrackMedia? {
    let wanted = Set(titles.map(normalizeTitle).filter { !$0.isEmpty })
    if wanted.isEmpty { return nil }
    var seen = Set<Int>()
    let hits = found.filter { $0.names.contains { wanted.contains(normalizeTitle($0)) } }.filter { seen.insert($0.id).inserted }
    return hits.count == 1 ? hits[0] : nil
}
