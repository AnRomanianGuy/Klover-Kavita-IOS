import SwiftUI

// What Klover keeps and where it sends things, in the app itself as well as in the store listing.
struct PrivacyView: View {
    var body: some View {
        List {
            Section("What stays on this device") {
                Text("Your sign-in is kept in the iOS Keychain. Reading progress, history, bookmarks, highlights, notes, statistics and settings stay on this device.")
                Text("Nothing is sent to the developer. Klover has no analytics, no ads and no tracking.")
            }
            Section("Where data goes") {
                Text("Klover talks to the Kavita server you sign in to, to load your library and save your progress. That is the only place it sends anything, unless you connect AniList or turn on the MangaDex lookups.")
                Text("If you connect AniList, Klover sends your reading progress to AniList using the account you sign in with there. It is off until you connect it.")
                Text("If you turn on real volume covers or chapter names, Klover asks MangaDex for them. It sends only the title of the series (and the volume number, for chapter names), never your name, your library or anything about you, and keeps what it is told on this device. They are off while data saver is on.")
                Text("Notifications about new chapters are made on this device. No push service is used.")
                Text("Connections to a server over plain http are not encrypted. Use https when the server is reachable from outside your home.")
            }
            Section("Your control") {
                Text("Removing a profile deletes everything Klover kept for it on this device. Deleting the app removes the rest. A backup is a file you export yourself, and only you decide where it goes.")
            }
            Section {
                if let url = URL(string: "https://anromanianguy.github.io/Klover-Kavita-IOS/privacy-policy.html") {
                    Link(destination: url) { Label("Read the full privacy policy", systemImage: "safari") }
                }
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
