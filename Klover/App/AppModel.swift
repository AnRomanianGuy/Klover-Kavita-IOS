import Foundation
import Observation
import SwiftUI

enum SignInError: Error {
    case invalidUrl, badCredentials, unreachable, notKavita, unknown

    var message: LocalizedStringResource {
        switch self {
        case .invalidUrl: "That doesn't look like a server address."
        case .badCredentials: "Wrong username or password."
        case .unreachable: "Couldn't reach the server. Check the address and your connection."
        case .notKavita: "That address answered, but it isn't a Kavita server."
        case .unknown: "Something went wrong signing in."
        }
    }
}

// Root state: who is signed in, and the repositories that talk to their server.
@MainActor
@Observable
final class AppModel {
    enum Phase { case loading, signedOut, signedIn(Session) }

    private(set) var phase: Phase = .loading
    let client = KavitaClient()
    let library: LibraryRepository
    let reader: ReaderRepository
    let settings = AppSettings()
    let backup: BackupManager
    let services: Services
    let profiles = ProfileStore()
    let fold = FoldState()
    private(set) var downloads: DownloadManager!

    private(set) var urls: ServerURLs?

    // the chapter open in the reader, if any
    var reading: ReaderTarget?

    var tab = AppTab.home
    var homePath = NavigationPath()

    // bumped after a change made from a card's menu, so the lists on screen reload
    private(set) var revision = 0
    func changed() {
        revision += 1
        Task { await refreshWantToRead() }
    }

    // ids on the Want to Read shelf, so every card's menu offers Add or Remove correctly
    private(set) var wantToRead: Set<Int> = []

    func refreshWantToRead() async {
        var ids = Set<Int>()
        var page = 1
        while let result = try? await library.series(libraryId: nil, page: page, pageSize: 100, wantToRead: true) {
            ids.formUnion(result.items.map(\.id))
            guard result.hasMore, page < 20 else { break }
            page += 1
        }
        wantToRead = ids
    }

    // Marks go through the queue: while the server is away they are kept (if the setting allows) and sent later.
    @discardableResult
    func mark(_ kind: MarkKind, seriesId: Int, id: Int = 0, read: Bool) async -> RetryQueue<PendingMark>.SendResult {
        let mark = PendingMark(kind: kind, seriesId: seriesId, id: id, read: read, at: Date().timeIntervalSince1970 * 1000)
        let result = await services.markQueue.enqueueOrSend(
            mark, replacing: { old in
                // marking a whole series makes everything queued for it pointless
                kind == .series ? old.seriesId == seriesId : (old.kind == kind && old.seriesId == seriesId && old.id == id)
            },
            keep: settings.v.queueMarks,
        )
        changed()
        return result
    }

    func setWantToRead(_ id: Int, add: Bool) async {
        if add { wantToRead.insert(id) } else { wantToRead.remove(id) }
        do { try await library.setWantToRead(id, add: add) } catch {
            if add { wantToRead.remove(id) } else { wantToRead.insert(id) }
        }
    }

    init() {
        library = LibraryRepository(client: client)
        reader = ReaderRepository(client: client)
        backup = BackupManager(settings: settings)
        services = Services(reader: reader, library: library, settings: settings)
        ProblemLog.shared.install()
        registerBackups()
        downloads = DownloadManager(
            storage: services.storage, settings: settings, client: client, reader: reader, library: library,
            session: { [unowned self] in self.session },
        )
        tab = settings.v.startTab.appTab
        Task { await restore() }
        // if finding the saved login ever stalls, the sign-in screen is shown rather than an empty one; a login found later still wins
        Task {
            try? await Task.sleep(for: .seconds(3))
            if case .loading = phase { phase = .signedOut }
        }
    }

    var session: Session? {
        if case .signedIn(let session) = phase { return session }
        return nil
    }

    private func restore() async {
        await client.observeSession { [weak self] session in
            Task { @MainActor [weak self] in self?.apply(session, persist: true) }
        }
        if let saved = SessionVault.load() {
            await client.setSession(saved)
            apply(saved, persist: false)
        } else {
            apply(nil, persist: false)
        }
    }

    private func apply(_ session: Session?, persist: Bool) {
        if let session {
            if persist { SessionVault.save(session) }
            profiles.remember(session)
            urls = ServerURLs(session: session)
            if services.storage.key != AccountStorage.key(server: session.serverUrl, username: session.username) {
                services.accountChanged(session)
                downloads.reload()
            }
            phase = .signedIn(session)
            Task { await refreshWantToRead() }
        } else {
            if persist { SessionVault.clear() }
            profiles.clearActive()
            urls = nil
            services.accountChanged(nil)
            downloads.reload()
            phase = .signedOut
        }
    }

    // MARK: sign in

    func signIn(server: String, username: String, password: String) async throws {
        try await signIn(server: server) { base in
            try await self.client.login(base: base, username: username.trimmingCharacters(in: .whitespaces), password: password, timeout: 8)
        }
    }

    func signIn(server: String, apiKey: String) async throws {
        try await signIn(server: server) { base in
            try await self.client.pluginAuthenticate(base: base, apiKey: apiKey.trimmingCharacters(in: .whitespaces), timeout: 8)
        }
    }

    private func signIn(server: String, call: (String) async throws -> UserDto) async throws {
        let candidates = candidateServerURLs(server)
        guard !candidates.isEmpty else { throw SignInError.invalidUrl }

        var failure = SignInError.unreachable
        for base in candidates {
            do {
                let user = try await call(base)
                guard !user.token.isEmpty else { throw SignInError.notKavita }
                let session = Session(
                    serverUrl: base, token: user.token, refreshToken: user.refreshToken,
                    apiKey: user.apiKey ?? "", username: user.username, userId: user.id,
                )
                await client.setSession(session)
                apply(session, persist: true)
                UserDefaults.standard.set(base, forKey: "lastServer")
                return
            } catch let error as SignInError {
                throw error
            } catch KavitaError.http(let code) {
                switch code {
                case 400, 401, 403: throw SignInError.badCredentials
                case 404, 405: failure = .notKavita
                default: failure = .unknown
                }
            } catch KavitaError.notKavita {
                failure = .notKavita
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = .unreachable
            }
        }
        throw failure
    }

    // Leaving the signed-in profile: it is forgotten, and another saved one takes its place if there is one.
    func signOut() async {
        let key = profiles.activeKey
        if let key { profiles.remove(key) }
        if let next = profiles.profiles.sorted(by: { $0.usedAt > $1.usedAt }).first, await switchTo(next.key) { return }
        await client.setSession(nil)
        apply(nil, persist: true)
    }

    // Another saved profile: its login replaces the current one and everything kept per account follows.
    @discardableResult
    func switchTo(_ key: String) async -> Bool {
        guard let session = profiles.session(key) else { return false }
        await client.setSession(session)
        downloads.pauseAll()
        apply(session, persist: true)
        wantToRead = []
        homePath = NavigationPath()
        changed()
        return true
    }

    // A profile and everything kept for it on this device.
    func removeProfile(_ key: String) async {
        if key == profiles.activeKey { await signOut() } else { profiles.remove(key) }
        if let dir = services.storage.directory(for: key) { try? FileManager.default.removeItem(at: dir) }
    }

    var lastServer: String { UserDefaults.standard.string(forKey: "lastServer") ?? "" }
}

extension StartTab {
    var appTab: AppTab { switch self { case .home: .home; case .library: .library; case .wantToRead: .wantToRead } }
}

enum AppTab: String { case home, library, wantToRead, downloads, settings }

struct ReaderTarget: Identifiable, Hashable {
    let chapterId: Int
    // -1 opens at the place the server has saved
    var startPage = -1
    var id: Int { chapterId }
}

struct SeriesRoute: Hashable {
    let id: Int
    var title = ""
    // which card it was opened from, so the cover can fly from that one
    var origin = ""
}

private struct CoverNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

extension EnvironmentValues {
    var coverNamespace: Namespace.ID? {
        get { self[CoverNamespaceKey.self] }
        set { self[CoverNamespaceKey.self] = newValue }
    }
}

extension AppModel {
    // everything kept per account goes into the backup file, one section each
    func registerBackups() {
        let s = services
        func add<V: Codable & Equatable & Sendable>(_ name: String, _ store: AccountStore<V>) {
            backup.register(name, export: { try? JSONEncoder().encode(store.value) }, restore: { data in
                if let v = try? JSONDecoder().decode(V.self, from: data) { store.set(v) }
            })
        }
        add("bookmarks", s.bookmarks.store)
        add("history", s.history.store)
        add("stats", s.stats.store)
        add("pace", s.pace.store)
        add("accuracy", s.accuracy.store)
        add("seriesReader", s.seriesPrefs.store)
        add("badges", s.badges.seen)
        add("highlights", s.highlights.store)
        add("bookPlaces", s.places.store)
        add("lastRead", s.lastRead)
        add("yearRecapSeen", s.badges.recapNotice)
        // the garden as it stands, to read in the file: it is worked out from the history, so restoring needs nothing from this
        backup.register("garden", export: { [weak self] in
            guard let self else { return nil }
            let leaves = cloverLeaves(s.history.store.value)
            let garden = gardenOf(leaves)
            let pity = pityOf(leaves)
            let status = GardenStatus(
                enabled: settings.v.garden, weeklyGoalMinutes: settings.v.weeklyGoalMinutes,
                clovers: garden.clovers, threeLeaf: garden.threeLeaf, fourLeaf: garden.fourLeaf, fiveLeaf: garden.fiveLeaf,
                chaptersSinceFourLeaf: pity.sinceFour, chaptersSinceFiveLeaf: pity.sinceFive,
                untilFourLeafGuaranteed: garden.untilFourGuaranteed, untilFiveLeafGuaranteed: garden.untilFiveGuaranteed,
                badgesEarned: s.badges.seen.value.filter { !$0.hasPrefix("_") }.sorted(),
            )
            return try? JSONEncoder().encode(status)
        }, restore: { _ in })
    }
}

// what the garden shows, as written into a backup
private struct GardenStatus: Codable {
    var enabled: Bool
    var weeklyGoalMinutes: Int
    var clovers: Int
    var threeLeaf: Int
    var fourLeaf: Int
    var fiveLeaf: Int
    var chaptersSinceFourLeaf: Int
    var chaptersSinceFiveLeaf: Int
    var untilFourLeafGuaranteed: Int
    var untilFiveLeafGuaranteed: Int
    var badgesEarned: [String]
}
