import Foundation

// One file with everything Klover keeps for an account: the settings today, and the other stores as they are ported.
// Each store adds its own section, so a backup from a newer build still restores what this one knows.
@MainActor
final class BackupManager {
    private let settings: AppSettings
    private var sections: [String: (export: () -> Data?, restore: (Data) -> Void)] = [:]

    init(settings: AppSettings) { self.settings = settings }

    func register(_ name: String, export: @escaping () -> Data?, restore: @escaping (Data) -> Void) {
        sections[name] = (export, restore)
    }

    func export() -> Data {
        var out: [String: Any] = ["format": 1, "app": "Klover"]
        if let data = try? JSONEncoder().encode(settings.v), let json = try? JSONSerialization.jsonObject(with: data) { out["settings"] = json }
        for (name, section) in sections {
            if let data = section.export(), let json = try? JSONSerialization.jsonObject(with: data) { out[name] = json }
        }
        return (try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    func restore(_ data: Data) -> Bool {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], root["app"] as? String == "Klover" else { return false }
        if let raw = root["settings"], let json = try? JSONSerialization.data(withJSONObject: raw) {
            let keepIncognito = settings.v.incognito
            settings.v = SettingsValues.decode(json)
            settings.v.incognito = keepIncognito
        }
        for (name, section) in sections {
            if let raw = root[name], let json = try? JSONSerialization.data(withJSONObject: raw) { section.restore(json) }
        }
        return true
    }
}
