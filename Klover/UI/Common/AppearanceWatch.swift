import SwiftUI

// Tells the screens that resolve colours against the app's appearance themselves (the reader forces its own dark scheme, so its
// environment can't) that the system switched between Light and Dark. Anything that reads `revision` is redrawn when it changes.
@Observable
final class AppearanceWatch {
    static let shared = AppearanceWatch()
    private(set) var revision = 0
    func changed() { revision += 1 }
}
