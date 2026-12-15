import Foundation
import Observation

// With data saver on, a cover is only fetched when asked for (hold the cover, Load Cover).
@MainActor
@Observable
final class CoverReveal {
    static let shared = CoverReveal()
    private(set) var revealed: Set<URL> = []

    func reveal(_ url: URL?) { if let url { revealed.insert(url) } }
    func isRevealed(_ url: URL?) -> Bool { url.map(revealed.contains) ?? false }
}
