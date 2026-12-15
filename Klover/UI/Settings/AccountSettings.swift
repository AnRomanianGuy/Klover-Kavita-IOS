import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct AccountSettings: View {
    @Environment(AppModel.self) private var model
    @State private var confirmSignOut = false
    @State private var confirmReset = false
    @State private var cacheSize = ""
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmImport = false
    @State private var backupMessage: String?
    @State private var notificationsAllowed = true

    var body: some View {
        @Bindable var s = model.settings
        Section("Profile") { ProfileSettingsRow() }
        Section("Account") {
            if let session = model.session {
                LabeledContent {
                    Text(session.serverUrl).lineLimit(1).truncationMode(.middle)
                } label: {
                    SettingsLabel(title: "Server", symbol: "server.rack", color: .gray)
                }
                if !session.username.isEmpty {
                    LabeledContent {
                        Text(session.username)
                    } label: {
                        SettingsLabel(title: "Signed in as", symbol: "person.fill", color: .blue)
                    }
                }
            }
            Button(role: .destructive) { confirmSignOut = true } label: {
                SettingsLabel(title: "Sign Out", symbol: "rectangle.portrait.and.arrow.right", color: .red)
            }
            SwitchRow(title: "Keep marks while the server is away", hint: "Keeps read marks made while the server is unreachable and sends them later.", isOn: $s.v.queueMarks)
            SwitchRow(title: "Garden, badges and weekly goal", hint: "A clover for each finished chapter, with badges and a weekly goal.", isOn: $s.v.garden)
            if s.v.garden {
                Picker("Weekly goal", selection: $s.v.weeklyGoalMinutes) {
                    Text("Off").tag(0)
                    ForEach([60, 120, 300], id: \.self) { Text("\($0) min").tag($0) }
                }
            }
            SwitchRow(title: "Incognito reading", hint: "Reading leaves no trace: no progress sent or kept, and nothing counts for stats or time left.", isOn: $s.v.incognito)
        }
        if Tracker.available {
            Section {
                let t = model.services.tracker
                if t.state.connected {
                    LabeledContent { Text(t.state.userName) } label: { SettingsLabel(title: "AniList", symbol: "chart.line.uptrend.xyaxis", color: .blue) }
                    SwitchRow(title: "Link series by title", hint: "Klover finds a series on AniList when exactly one entry has its title.", isOn: Binding(get: { t.state.autoLink }, set: { t.setAutoLink($0) }))
                    Button("Disconnect", role: .destructive) { t.disconnect() }
                } else {
                    Button { t.connect() } label: { SettingsLabel(title: t.signIn == .working ? "Connecting…" : "Connect AniList", symbol: "link", color: .blue) }
                    if t.signIn == .failed { Text("Signing in to AniList didn't work.").foregroundStyle(.red).font(.footnote) }
                }
            } header: { Text("Tracking") } footer: { Text("Finishing a chapter moves the series forward on your AniList list. Nothing is sent in incognito.") }
        }
        Section("Data") {
            SwitchRow(title: "Data saver", hint: "Shows made-up covers instead of loading them. Hold a cover to load it anyway.", isOn: $s.v.dataSaver)
        }
        Section("Downloads") {
            SwitchRow(title: "Wi-Fi only", hint: "Wait for Wi-Fi so mobile data is not used", isOn: $s.v.downloadWifiOnly)
            Picker("Downloads at once", selection: $s.v.downloadParallel) {
                ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
            }
            SwitchRow(title: "Delete after reading", hint: "Remove a chapter once you have read it to the end", isOn: $s.v.autoDeleteRead)
            SwitchRow(title: "Smart downloads", hint: "Downloads the next chapters while you read, on Wi-Fi only.", isOn: $s.v.smartDownloads)
            if s.v.smartDownloads {
                Picker("Chapters ahead", selection: $s.v.smartAhead) {
                    ForEach([1, 2, 3, 5], id: \.self) { Text("\($0)").tag($0) }
                }
                SwitchRow(title: "Clean up what you have read", hint: "Remove chapters that smart downloads fetched once you have read them.", isOn: $s.v.smartCleanup)
            }
        }
        Section("Notifications") {
            SwitchRow(title: "New chapters", hint: "A quiet notice when a series on Want to read gets a new chapter. Checked a few times a day, with no sound.", isOn: Binding(
                get: { s.v.notifyNewChapters }, set: { s.v.notifyNewChapters = $0; if $0 { askForNotifications() } }))
            SwitchRow(title: "Finished downloads", hint: "A quiet notice when a series has finished downloading and Klover is not open.", isOn: Binding(
                get: { s.v.notifyDownloads }, set: { s.v.notifyDownloads = $0; if $0 { askForNotifications() } }))
            if !notificationsAllowed && (s.v.notifyNewChapters || s.v.notifyDownloads) {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text("Notifications are blocked").foregroundStyle(.primary)
                            Text("Allow them for Klover in Settings.").font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "bell.slash.fill").foregroundStyle(.red)
                    }
                }
            }
        }
        Section("Storage") {
            LabeledContent("Image cache") { Text(cacheSize) }
            Button("Clear image cache") { clearCache() }
        }
        Section("Backup") {
            Button { exporting = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Export").foregroundStyle(.primary)
                    Text("Your streak, clovers, stats, bookmarks and settings in one file.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button { confirmImport = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import").foregroundStyle(.primary)
                    Text("Restore an export into this account.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        Section("About") {
            NavigationLink { AboutView() } label: { SettingsLabel(title: "About Klover", symbol: "info.circle.fill", color: .gray) }
            LabeledContent("Klover") { Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") }
            Button("Reset options", role: .destructive) { confirmReset = true }
            Text("Klover is an unofficial app. It isn’t affiliated with Kavita, and you need a Kavita server to use it.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear { refreshSize(); refreshNotifications() }
        .confirmationDialog("Sign out of this server?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
        } message: { Text("You'll need your server address and credentials to sign in again.") }
        .confirmationDialog("Reset options?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                let keepIncognito = s.v.incognito
                s.reset()
                s.v.incognito = keepIncognito
            }
        } message: { Text("Appearance and reader options return to their defaults. Sign-in and Incognito stay as they are.") }
        .confirmationDialog("Import a backup?", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("Choose File…") { importing = true }
        } message: { Text("This replaces this account's streak, clovers, stats, bookmarks, settings and profile look with the file's. It cannot be undone.") }
        .fileExporter(isPresented: $exporting, document: BackupDocument(data: model.backup.export()), contentType: .json,
                      defaultFilename: "klover-backup-\(Date.now.formatted(.iso8601.year().month().day()))") { result in
            if case .failure = result { backupMessage = String(localized: "The backup could not be saved.") }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), model.backup.restore(data) {
                backupMessage = String(localized: "Your backup was restored.")
            } else {
                backupMessage = String(localized: "That file isn't a Klover backup.")
            }
        }
        .alert(backupMessage ?? "", isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })) {
            Button("OK") {}
        }
    }

    private func refreshSize() {
        cacheSize = ByteCountFormatter.string(fromByteCount: Int64(ImagePipeline.shared.diskUsage), countStyle: .file)
    }

    private func clearCache() {
        ImagePipeline.shared.clear()
        refreshSize()
    }

    private func askForNotifications() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge])
            refreshNotifications()
        }
    }

    private func refreshNotifications() {
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsAllowed = settings.authorizationStatus != .denied
        }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

// the signed-in profile, opening the picker
struct ProfileSettingsRow: View {
    @Environment(AppModel.self) private var app
    @State private var show = false

    var body: some View {
        if let profile = app.profiles.active {
            Button { show = true } label: {
                HStack(spacing: 14) {
                    ProfileAvatar(profile: profile, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName).font(.headline).foregroundStyle(.primary)
                        Text(URL(string: profile.serverUrl)?.host ?? profile.serverUrl).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .sheet(isPresented: $show) { ProfilePicker() }
        }
    }
}
