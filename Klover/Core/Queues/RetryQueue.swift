import Foundation
import Network
import Observation

// Whether a failed send is worth keeping for later: the server or the connection is the problem, not the entry.
nonisolated func isQueueable(_ error: Error) -> Bool {
    switch error {
    case KavitaError.transport: true
    case KavitaError.http(let code): code >= 500 || code == 408 || code == 429
    default: false
    }
}

// an expired sign-in says nothing about the entry itself: keep it and try again later
nonisolated func isAuthExpired(_ error: Error) -> Bool {
    if case KavitaError.http(let code) = error { return code == 401 || code == 403 }
    return false
}

// a server error can be about one entry alone, so the others should still get through
nonisolated func isServerError(_ error: Error) -> Bool {
    if case KavitaError.http(let code) = error { return code >= 500 }
    return false
}

// What Android's MarkQueue and ProgressQueue share: entries kept per account and sent in order, again with growing
// delays and whenever the network returns. A server error on one entry skips its group so the others still go through.
@MainActor
@Observable
final class RetryQueue<Item: Codable & Equatable & Sendable> {
    let store: AccountStore<[Item]>
    private let group: (Item) -> Int
    private let send: (Item) async throws -> Void
    private let accountKey: () -> String?
    private let backoff: (Int) -> Duration
    private var worker: Task<Void, Never>?
    private var nudged = false
    private let monitor = NWPathMonitor()
    var onDelivered: ((Item) -> Void)?

    var pending: [Item] { store.value }

    init(
        store: AccountStore<[Item]>, group: @escaping (Item) -> Int, accountKey: @escaping () -> String?,
        send: @escaping (Item) async throws -> Void,
        backoff: @escaping (Int) -> Duration = { .seconds(min(300, 20 << min($0, 4))) },
    ) {
        self.store = store
        self.group = group
        self.accountKey = accountKey
        self.send = send
        self.backoff = backoff
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor [weak self] in self?.nudge() }
        }
        monitor.start(queue: DispatchQueue(label: "klover.retryqueue"))
    }

    // sends now when nothing is waiting ahead of it; otherwise (or if the server is away) keeps it
    @discardableResult
    func enqueueOrSend(_ item: Item, replacing same: (Item) -> Bool, keep: Bool = true) async -> SendResult {
        let waitingBehind = store.value.contains { group($0) == group(item) }
        if !waitingBehind {
            do {
                try await send(item)
                return .done
            } catch is CancellationError {
                return .failed
            } catch {
                if !isQueueable(error) && !isAuthExpired(error) || !keep { return .failed }
            }
        } else if !keep {
            return .failed
        }
        store.update { list in
            list.removeAll(where: same)
            list.append(item)
        }
        start()
        return .queued
    }

    enum SendResult { case done, queued, failed }

    func discard(where match: (Item) -> Bool) { store.update { $0.removeAll(where: match) } }

    func nudge() {
        guard !store.value.isEmpty else { return }
        nudged = true
        start()
    }

    func start() {
        guard worker == nil, !store.value.isEmpty else { return }
        worker = Task { [weak self] in await self?.drain() }
    }

    private func drain() async {
        var failures = 0
        var skipped = Set<Int>()
        defer { worker = nil }
        while !Task.isCancelled {
            let key = accountKey()
            if key != nil { store.sync() }
            let list = store.value
            guard key != nil, !list.isEmpty else { return }
            guard let first = list.first(where: { !skipped.contains(group($0)) }) else {
                await wait(backoff(failures))
                failures += 1
                skipped.removeAll()
                continue
            }
            do {
                try await send(first)
                failures = 0
                if accountKey() == key, store.value.contains(first) {
                    store.update { $0.removeAll(where: { $0 == first }) }
                    onDelivered?(first)
                }
            } catch is CancellationError {
                return
            } catch {
                if isServerError(error) { skipped.insert(group(first)) }
                else if isQueueable(error) || isAuthExpired(error) { await wait(backoff(failures)); failures += 1 }
                // refused (the series is gone, say): it will never go through, drop it
                else if accountKey() == key { store.update { $0.removeAll(where: { $0 == first }) } }
            }
        }
    }

    // waits out the delay, or until the network comes back
    private func wait(_ delay: Duration) async {
        nudged = false
        let deadline = ContinuousClock.now + delay
        while ContinuousClock.now < deadline, !nudged, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}
