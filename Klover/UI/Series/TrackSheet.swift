import SwiftUI

// Link a series to its AniList entry and set its status, progress and score.
struct TrackSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let seriesId: Int
    let seriesName: String
    @State private var tracked: TrackedMedia?
    @State private var loading = true
    @State private var error: String?
    @State private var query = ""
    @State private var results: [TrackMedia] = []
    @State private var searching = false

    private var tracker: Tracker { app.services.tracker }

    var body: some View {
        NavigationStack {
            Form {
                if !tracker.state.connected {
                    Section { Text("Connect your AniList account in Settings, Account, to track what you read.").foregroundStyle(.secondary) }
                } else if let tracked {
                    linked(tracked)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    search
                }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
            }
            .navigationTitle("Track on AniList").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { ConfirmButton { dismiss() } } }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private func linked(_ t: TrackedMedia) -> some View {
        let entry = t.entry
        return Group {
            Section {
                HStack(spacing: 12) {
                    RemoteImage(url: t.media.cover.flatMap(URL.init), maxPixel: 200) { Rectangle().fill(.quaternary) }
                        .frame(width: 48, height: 72).clipShape(.rect(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading) { Text(t.media.title).font(.headline); if let f = t.media.format { Text(f.capitalized).font(.footnote).foregroundStyle(.secondary) } }
                }
                Button("Change the link", systemImage: "arrow.triangle.2.circlepath") { tracked = nil; query = seriesName; Task { await runSearch() } }
                Button("Unlink", role: .destructive) { tracker.unlink(seriesId); tracked = nil }
            }
            Section {
                Picker("Status", selection: Binding(get: { entry?.status ?? .planning }, set: { save(EntryChange(status: $0)) })) {
                    ForEach(TrackStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Stepper("Chapters: \(entry?.progress ?? 0)\(t.media.chapters.map { " / \($0)" } ?? "")", value: Binding(get: { entry?.progress ?? 0 }, set: { save(EntryChange(progress: $0)) }), in: 0...(t.media.chapters ?? 5000))
                Stepper("Volumes: \(entry?.progressVolumes ?? 0)\(t.media.volumes.map { " / \($0)" } ?? "")", value: Binding(get: { entry?.progressVolumes ?? 0 }, set: { save(EntryChange(progressVolumes: $0)) }), in: 0...(t.media.volumes ?? 500))
                Stepper("Score: \((entry?.score ?? 0) / 10)", value: Binding(get: { (entry?.score ?? 0) / 10 }, set: { save(EntryChange(score: $0 * 10)) }), in: 0...10)
            }
            if let entry {
                Section { Button("Remove from my list", role: .destructive) { Task { try? await tracker.removeEntry(entry.entryId); await load() } } }
            }
        }
    }

    private var search: some View {
        Group {
            Section {
                TextField("Search AniList", text: $query).submitLabel(.search).onSubmit { Task { await runSearch() } }
            }
            Section {
                if searching { ProgressView() }
                ForEach(results) { media in
                    Button { Task { await link(media) } } label: {
                        HStack(spacing: 12) {
                            RemoteImage(url: media.cover.flatMap(URL.init), maxPixel: 160) { Rectangle().fill(.quaternary) }
                                .frame(width: 40, height: 60).clipShape(.rect(cornerRadius: 6, style: .continuous))
                            VStack(alignment: .leading) { Text(media.title).foregroundStyle(.primary); if let f = media.format { Text(f.capitalized).font(.footnote).foregroundStyle(.secondary) } }
                        }
                    }
                }
            }
        }
        .task { if query.isEmpty { query = seriesName; await runSearch() } }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard tracker.state.connected else { return }
        do { tracked = try await tracker.tracked(seriesId) } catch is TrackAuthError { error = String(localized: "AniList asked you to sign in again.") } catch { self.error = String(localized: "AniList can't be reached.") }
    }

    private func runSearch() async {
        searching = true
        results = await tracker.search(query)
        searching = false
    }

    private func link(_ media: TrackMedia) async {
        do { tracked = try await tracker.linkTo(seriesId, media) } catch { self.error = String(localized: "AniList can't be reached.") }
    }

    private func save(_ change: EntryChange) {
        Task {
            do { _ = try await tracker.edit(seriesId, change); tracked = try await tracker.tracked(seriesId) }
            catch is TrackAuthError { error = String(localized: "AniList asked you to sign in again.") }
            catch { self.error = String(localized: "AniList can't be reached.") }
        }
    }
}
