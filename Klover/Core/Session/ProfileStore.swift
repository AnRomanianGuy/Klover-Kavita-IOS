import Foundation
import UIKit
import Observation

nonisolated let profileTones = 16
nonisolated let profileShapes = 20
nonisolated let maxProfiles = 12

// Kavita won't list other users, so the accounts used here are the profiles. What is secret (token, refresh token, API
// key) is in the Keychain; the rest is in a small file.
nonisolated struct SavedProfile: Codable, Equatable, Identifiable, Sendable {
    var key: String
    var serverUrl: String
    var username: String
    var userId = 0
    var name = ""
    var tone = 0
    var shape = 0
    var photo: String?
    // the event whose border the profile wears while that event is on, like "halloween-2026"
    var seasonal: String?
    var addedAt: Int64 = 0
    var usedAt: Int64 = 0

    var id: String { key }
    var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? username : name }
    var initial: String { displayName.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "?" }
}

private nonisolated struct Secrets: Codable { var token: String; var refreshToken: String?; var apiKey: String }

@MainActor
@Observable
final class ProfileStore {
    private(set) var profiles: [SavedProfile] = []
    private(set) var activeKey: String?
    private let file = URL.applicationSupportDirectory.appendingPathComponent("profiles.json")

    var photoDir: URL {
        let d = URL.applicationSupportDirectory.appendingPathComponent("profile-photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    init() { load() }

    private func load() {
        profiles = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([SavedProfile].self, from: $0) } ?? []
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(profiles) { try? data.write(to: file, options: .atomic) }
    }

    func profile(_ key: String?) -> SavedProfile? { profiles.first { $0.key == key } }
    var active: SavedProfile? { profile(activeKey) }

    // the signed-in session is always one of the saved profiles
    func remember(_ session: Session) {
        let key = AccountStorage.key(server: session.serverUrl, username: session.username)
        activeKey = key
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let i = profiles.firstIndex(where: { $0.key == key }) {
            profiles[i].serverUrl = session.serverUrl
            profiles[i].username = session.username
            profiles[i].userId = session.userId
            profiles[i].usedAt = now
        } else {
            // next colour in turn so a family doesn't share one ring
            profiles.append(SavedProfile(key: key, serverUrl: session.serverUrl, username: session.username, userId: session.userId,
                                         tone: profiles.count % profileTones, shape: profiles.count % profileShapes, addedAt: now, usedAt: now))
            if profiles.count > maxProfiles { profiles.removeFirst(profiles.count - maxProfiles) }
        }
        let secrets = Secrets(token: session.token, refreshToken: session.refreshToken, apiKey: session.apiKey)
        if let data = try? JSONEncoder().encode(secrets) { Keychain.write("profile-\(key)", data) }
        save()
    }

    func session(_ key: String) -> Session? {
        guard let p = profile(key), let data = Keychain.read("profile-\(key)"), let s = try? JSONDecoder().decode(Secrets.self, from: data) else { return nil }
        return Session(serverUrl: p.serverUrl, token: s.token, refreshToken: s.refreshToken, apiKey: s.apiKey, username: p.username, userId: p.userId)
    }

    func update(_ key: String, _ change: (inout SavedProfile) -> Void) {
        guard let i = profiles.firstIndex(where: { $0.key == key }) else { return }
        change(&profiles[i])
        save()
    }

    func setPhoto(_ key: String, jpeg: Data?) {
        let name = "\(key).jpg"
        if let jpeg { try? jpeg.write(to: photoDir.appendingPathComponent(name), options: .atomic) } else { try? FileManager.default.removeItem(at: photoDir.appendingPathComponent(name)) }
        update(key) { $0.photo = jpeg == nil ? nil : name }
    }

    func photo(_ p: SavedProfile) -> UIImage? {
        guard let name = p.photo else { return nil }
        return UIImage(contentsOfFile: photoDir.appendingPathComponent(name).path)
    }

    func remove(_ key: String) {
        profiles.removeAll { $0.key == key }
        Keychain.delete("profile-\(key)")
        try? FileManager.default.removeItem(at: photoDir.appendingPathComponent("\(key).jpg"))
        if activeKey == key { activeKey = nil }
        save()
    }

    func clearActive() { activeKey = nil }
}
