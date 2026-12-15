import AuthenticationServices
import Foundation
import Observation

// the AniList entry a Kavita series is linked to; the counts are what AniList said when it was linked
nonisolated struct TrackLink: Codable, Equatable, Sendable {
    var mediaId: Int
    var title: String
    var cover: String?
    var chapters: Int?
    var volumes: Int?
    // found by Klover from the title, not picked by the person
    var auto = false
}

// a finished chapter AniList has not been told about yet
nonisolated struct PendingTrack: Codable, Equatable, Sendable {
    var seriesId: Int
    var titles: [String]
    var volume: Int?
    var chapter: Int?
    var at: Int64 = 0
    var point: ReadPoint { ReadPoint(volume: volume, chapter: chapter) }
}

// everything tracking keeps for one account. The token itself lives in the Keychain, so a backup that carries this file
// carries nothing anyone can use.
nonisolated struct TrackState: Codable, Equatable, Sendable {
    var connected = false
    var userId = 0
    var userName = ""
    var autoLink = true
    var links: [Int: TrackLink] = [:]
    var pending: [PendingTrack] = []
}

@MainActor
@Observable
final class Tracker: NSObject, ASWebAuthenticationPresentationContextProviding {
    enum SignIn { case idle, working, failed }

    let store: AccountStore<TrackState>
    private(set) var signIn = SignIn.idle
    private let api = AniListAPI()
    private let storage: AccountStorage
    private var worker: Task<Void, Never>?
    private var missed = Set<Int>()
    private var authSession: ASWebAuthenticationSession?

    // the AniList client id of this build, from the Info.plist; tracking is off without one
    static var clientId: String { (Bundle.main.object(forInfoDictionaryKey: "AniListClientID") as? String)?.trimmingCharacters(in: .whitespaces) ?? "" }
    static var available: Bool { !clientId.isEmpty && !clientId.hasPrefix("$(") }

    init(storage: AccountStorage) {
        self.storage = storage
        store = AccountStore(storage, file: "tracking.json", initial: TrackState())
        super.init()
        if !store.value.pending.isEmpty { kick() }
    }

    var state: TrackState { store.value }
    private var tokenKey: String? { storage.key.map { "anilist-\($0)" } }
    private var token: String? { tokenKey.flatMap { Keychain.read($0) }.flatMap { String(data: $0, encoding: .utf8) } }

    // MARK: sign in

    func connect() {
        guard Self.available, let url = URL(string: "https://anilist.co/api/v2/oauth/authorize?client_id=\(Self.clientId)&response_type=token") else { return }
        signIn = .working
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme("klover")) { [weak self] callback, error in
            Task { @MainActor in
                guard let self else { return }
                guard error == nil, let callback, let token = AniListAPI.tokenFromRedirect(callback.fragment) else { self.signIn = .idle; return }
                await self.finish(token)
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        authSession = session
        session.start()
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor() }
    }

    private func finish(_ token: String) async {
        signIn = .working
        guard let user = try? await api.viewer(token), let key = tokenKey else { signIn = .failed; return }
        Keychain.write(key, Data(token.utf8))
        store.update { $0.connected = true; $0.userId = user.id; $0.userName = user.name; $0.pending = [] }
        signIn = .idle
    }

    func dismissSignIn() { signIn = .idle }

    // forgets the token and what waits to be sent; the links stay, so signing in again picks up where it was
    func disconnect() {
        if let key = tokenKey { Keychain.delete(key) }
        store.update { $0.connected = false; $0.userId = 0; $0.userName = ""; $0.pending = [] }
    }

    func setAutoLink(_ on: Bool) { store.update { $0.autoLink = on } }
    func link(_ seriesId: Int) -> TrackLink? { state.links[seriesId] }

    // MARK: reading

    // called when a chapter was finished in the reader. Nothing happens when tracking is not set up
    func note(seriesId: Int, titles: [String], point: ReadPoint) {
        guard state.connected, point.usable else { return }
        let names = Array(NSOrderedSet(array: titles.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })) as? [String] ?? []
        store.update { s in
            let old = s.pending.first { $0.seriesId == seriesId }
            let furthest = old?.point.furthest(point) ?? point
            s.pending.removeAll { $0.seriesId == seriesId }
            s.pending.append(PendingTrack(seriesId: seriesId, titles: names, volume: furthest.volume, chapter: furthest.chapter, at: Int64(Date().timeIntervalSince1970 * 1000)))
        }
        kick()
    }

    func nudge() { if !state.pending.isEmpty { kick() } }

    // MARK: the series sheet

    func search(_ text: String) async -> [TrackMedia] { (try? await api.search(text, token: token)) ?? [] }

    func tracked(_ seriesId: Int) async throws -> TrackedMedia? {
        guard let link = link(seriesId) else { return nil }
        return try await guarded { try await self.api.media($0, id: link.mediaId) }
    }

    func linkTo(_ seriesId: Int, _ media: TrackMedia) async throws -> TrackedMedia? {
        store.update { $0.links[seriesId] = TrackLink(mediaId: media.id, title: media.title, cover: media.cover, chapters: media.chapters, volumes: media.volumes) }
        return try await tracked(seriesId)
    }

    func unlink(_ seriesId: Int) { store.update { $0.links[seriesId] = nil; $0.pending.removeAll { $0.seriesId == seriesId } } }

    func edit(_ seriesId: Int, _ change: EntryChange) async throws -> TrackEntry? {
        guard let link = link(seriesId), !change.isEmpty else { return nil }
        return try await guarded { try await self.api.save($0, mediaId: link.mediaId, change: change) }
    }

    func removeEntry(_ entryId: Int) async throws { try await guarded { try await self.api.remove($0, entryId: entryId) } }

    // a token AniList no longer takes signs out, so the person is asked to sign in again instead of failing quietly
    private func guarded<T>(_ call: (String) async throws -> T) async throws -> T {
        guard let token else { throw TrackAuthError() }
        do { return try await call(token) } catch is TrackAuthError { disconnect(); throw TrackAuthError() }
    }

    // MARK: sending

    private func kick() {
        guard worker == nil else { return }
        worker = Task { [weak self] in await self?.drain(); self?.worker = nil }
    }

    private func drain() async {
        // chapters that follow each other quickly are sent as one
        try? await Task.sleep(for: .seconds(3))
        var failures = 0
        while !Task.isCancelled {
            let items = state.pending
            if items.isEmpty { return }
            var waiting = false
            for item in items {
                var done: Bool
                if Int64(Date().timeIntervalSince1970 * 1000) - item.at > 3 * 24 * 60 * 60 * 1000 { done = true }
                else {
                    do { done = try await perform(item) } catch is TrackAuthError { disconnect(); done = true } catch { done = false }
                }
                if done { store.update { $0.pending.removeAll { $0 == item } } } else { waiting = true }
            }
            if waiting { failures += 1; try? await Task.sleep(for: .seconds(min(300, 20 << min(failures, 4)))) } else { failures = 0 }
        }
    }

    // true when there is nothing more to do for this item, whether it was sent or cannot be
    private func perform(_ item: PendingTrack) async throws -> Bool {
        guard let token else { return true }
        let account = storage.key
        var link = link(item.seriesId)
        if link == nil { link = try await autoLink(item, token: token, account: account) }
        guard let link, let tracked = try await api.media(token, id: link.mediaId) else { return true }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: .now)
        guard let change = changeFor(entry: tracked.entry, media: tracked.media, point: item.point, today: FuzzyDate(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0)) else { return true }
        _ = try await api.save(token, mediaId: link.mediaId, change: change)
        return true
    }

    private func autoLink(_ item: PendingTrack, token: String, account: String?) async throws -> TrackLink? {
        guard state.autoLink, !missed.contains(item.seriesId) else { return nil }
        var found: [TrackMedia] = []
        for title in item.titles.prefix(2) { found += try await api.search(title, token: token) }
        guard let media = exactMatch(titles: item.titles, found: found) else { missed.insert(item.seriesId); return nil }
        // the person may have switched account while AniList was being asked
        guard storage.key == account else { return nil }
        let link = TrackLink(mediaId: media.id, title: media.title, cover: media.cover, chapters: media.chapters, volumes: media.volumes, auto: true)
        store.update { $0.links[item.seriesId] = link }
        return link
    }
}
