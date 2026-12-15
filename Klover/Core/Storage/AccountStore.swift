import Foundation
import Observation
import CryptoKit

// What is kept per account lives in its own folder, so another account on the same phone never sees it.
// The key is a hash of the server and the user.
@MainActor
@Observable
final class AccountStorage {
    private(set) var key: String?

    func use(_ session: Session?) {
        guard let session else { key = nil; return }
        key = Self.key(server: session.serverUrl, username: session.username)
    }

    func use(key: String?) { self.key = key }

    nonisolated static func key(server: String, username: String) -> String {
        let digest = SHA256.hash(data: Data("\(server.lowercased())|\(username.lowercased())".utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    func directory(for key: String? = nil) -> URL? {
        guard let key = key ?? self.key else { return nil }
        let base = URL.applicationSupportDirectory.appendingPathComponent("accounts/\(key)", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    func url(_ file: String) -> URL? { directory()?.appendingPathComponent(file) }
}

// One JSON file per account holding a value. It reloads when the account changes, and saves a moment after each change.
@MainActor
@Observable
final class AccountStore<Value: Codable & Equatable & Sendable> {
    private(set) var value: Value
    // moves whenever the value is replaced from outside (an account change, a restore); cached results key on it
    private(set) var revisionStamp = 0
    private let file: String
    private let initial: Value
    private let storage: AccountStorage
    private var loadedFor: String?
    private var saveTask: Task<Void, Never>?

    init(_ storage: AccountStorage, file: String, initial: Value) {
        self.storage = storage
        self.file = file
        self.initial = initial
        value = initial
        sync()
    }

    // Loads the file of the current account when it is not the one already held.
    func sync() {
        let key = storage.key
        guard key != loadedFor else { return }
        flush()
        loadedFor = key
        revisionStamp += 1
        guard let url = storage.url(file), let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(Value.self, from: data) else { value = initial; return }
        value = decoded
    }

    func set(_ new: Value) {
        guard new != value else { return }
        revisionStamp += 1
        value = new
        scheduleSave()
    }

    func update(_ change: (inout Value) -> Void) {
        var copy = value
        change(&copy)
        set(copy)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let target = storage.url(file)
        let snapshot = value
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if Task.isCancelled { return }
            self?.write(snapshot, to: target)
        }
    }

    func flush() {
        guard saveTask != nil, let url = storage.url(file) else { saveTask = nil; return }
        saveTask?.cancel()
        saveTask = nil
        if loadedFor == storage.key, let data = try? JSONEncoder().encode(value) { storeQueue.sync { try? data.write(to: url, options: .atomic) } }
    }

    // one serial queue for every store: the encoding and the disk are never the main thread's business, and the saves of one
    // file stay in order

    private func write(_ snapshot: Value, to url: URL?) {
        guard let url else { return }
        storeQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}

// the one queue every store saves on
private let storeQueue = DispatchQueue(label: "klover.stores", qos: .utility)
