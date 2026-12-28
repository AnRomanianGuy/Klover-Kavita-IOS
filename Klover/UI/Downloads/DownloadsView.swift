import SwiftUI

// The Downloads tab: what is on the device, and what is on its way.
struct DownloadsView: View {
    @Environment(AppModel.self) private var app
    @State private var filter = Filter.all
    @State private var confirmAll = false
    @State private var removing: Int?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", active = "Downloading", done = "On this device"
        var id: String { rawValue }
    }

    var body: some View {
        let dl = app.downloads!
        let entries = dl.entries
        let active = entries.filter { !$0.isCompleted }
        let done = entries.filter(\.isCompleted)
        NavigationStack {
            List {
                if dl.offline {
                    Label("No connection - your downloads still open", systemImage: "wifi.slash")
                        .font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
                if entries.isEmpty {
                    ContentUnavailableView("Nothing downloaded yet", systemImage: "arrow.down.circle",
                                           description: Text("Hold a volume or chapter and choose Download, or use the menu on a series page. Downloaded books open without a connection."))
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        hero(entries, active: active, dl: dl)
                        Picker("Show", selection: $filter) {
                            Text("All").tag(Filter.all)
                            Text("Downloading (\(active.count))").tag(Filter.active)
                            Text("On this device").tag(Filter.done)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())

                    if filter != .done {
                        if active.isEmpty {
                            if filter == .active { Text("Nothing is downloading right now").foregroundStyle(.secondary) }
                        } else {
                            Section("In progress") { ForEach(active) { row($0, dl: dl) } }
                        }
                    }
                    if filter != .active {
                        let bySeries = Dictionary(grouping: done, by: \.seriesId).sorted { ($0.value.first?.seriesName ?? "") < ($1.value.first?.seriesName ?? "") }
                        if !bySeries.isEmpty {
                            Section("On this device") {
                                ForEach(bySeries, id: \.key) { seriesId, items in
                                    DisclosureGroup {
                                        ForEach(items.sorted { ($0.volumeOrder, $0.order) < ($1.volumeOrder, $1.order) }) { row($0, dl: dl) }
                                    } label: {
                                        seriesLabel(seriesId, items)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .tabBarScroll()
            .navigationTitle("Downloads")
            .navigationDestination(for: SeriesRoute.self) { SeriesView(route: $0) }
            .toolbar {
                if !entries.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if active.contains(where: \.isActive) { Button("Pause all", systemImage: "pause") { dl.pauseAll() } }
                            if active.contains(where: { $0.state == .paused || $0.state == .failed }) { Button("Resume all", systemImage: "play") { dl.resumeAll() } }
                            Button("Delete all downloads", systemImage: "trash", role: .destructive) { confirmAll = true }
                        } label: { Label("More", systemImage: "ellipsis") }
                    }
                }
            }
            .confirmationDialog("Delete all downloads?", isPresented: $confirmAll, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { dl.removeAll() }
            } message: { Text("Everything downloaded to this device is removed. Your reading progress stays on the server.") }
        }
    }

    private func hero(_ entries: [DownloadEntry], active: [DownloadEntry], dl: DownloadManager) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("On this device").font(.footnote.weight(.semibold)).foregroundStyle(.tint)
            Text(ByteCountFormatter.string(fromByteCount: dl.totalBytes, countStyle: .file)).font(.system(.largeTitle, design: .rounded, weight: .bold))
            let series = Set(entries.map(\.seriesId)).count
            Text(series == 1 ? "1 series" : "\(series) series").foregroundStyle(.secondary)
            if !active.isEmpty {
                Text(active.count == 1 ? "Downloading 1 chapter" : "Downloading \(active.count) chapters").font(.footnote)
                if dl.waitingForWifi { Label("Waiting for Wi-Fi", systemImage: "wifi").font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.12), in: .rect(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func seriesLabel(_ id: Int, _ items: [DownloadEntry]) -> some View {
        HStack(spacing: 12) {
            CoverView(url: app.urls?.seriesCover(id), title: items.first?.seriesName ?? "", radius: 6, shadow: 3)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(items.first?.seriesName ?? "").lineLimit(1)
                Text("\(items.count == 1 ? String(localized: "1 chapter") : String(localized: "\(items.count) chapters")) · \(ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.bytes }, countStyle: .file))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .contextMenu {
            NavigationLink(value: SeriesRoute(id: id, title: items.first?.seriesName ?? "")) { Label("Open series", systemImage: "book") }
            Button("Delete download", systemImage: "trash", role: .destructive) { app.downloads.removeSeries(id) }
        }
    }

    private func row(_ e: DownloadEntry, dl: DownloadManager) -> some View {
        Button {
            if e.isCompleted { app.reading = ReaderTarget(chapterId: e.chapterId) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.displayTitle).foregroundStyle(.primary).lineLimit(2)
                    if !e.isCompleted { Text(e.seriesName).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                    status(e, dl: dl)
                    if e.auto { Text("Smart").font(.caption2).padding(.horizontal, 6).padding(.vertical, 1).background(.quaternary, in: .capsule) }
                }
                Spacer(minLength: 8)
                if e.isCompleted, e.pages > 0, e.localPagesRead > 0 {
                    Text(e.localPagesRead == 1 ? "1 / \(e.pages) page" : "\(e.localPagesRead) / \(e.pages) pages").font(.footnote).foregroundStyle(.secondary)
                } else if !e.isCompleted {
                    ProgressRing(progress: e.progress, paused: e.state == .paused, failed: e.state == .failed)
                }
            }
        }
        .swipeActions {
            Button("Delete", role: .destructive) { dl.remove([e.chapterId]) }
            if e.state == .paused || e.state == .failed { Button("Resume") { dl.resume(e.chapterId) }.tint(.accentColor) }
            else if e.isActive { Button("Pause") { dl.pause(e.chapterId) }.tint(.orange) }
        }
        .contextMenu {
            if e.state == .failed { Button("Try again", systemImage: "arrow.clockwise") { dl.resume(e.chapterId) } }
            if e.state == .paused { Button("Resume", systemImage: "play") { dl.resume(e.chapterId) } }
            if e.isActive { Button("Pause", systemImage: "pause") { dl.pause(e.chapterId) } }
            NavigationLink(value: SeriesRoute(id: e.seriesId, title: e.seriesName)) { Label("Open series", systemImage: "book") }
            Button(e.isCompleted ? "Delete download" : "Cancel download", systemImage: "trash", role: .destructive) { dl.remove([e.chapterId]) }
        }
    }

    @ViewBuilder
    private func status(_ e: DownloadEntry, dl: DownloadManager) -> some View {
        switch e.state {
        case .queued:
            Text(dl.offline ? "Waiting for a connection" : (dl.waitingForWifi ? "Waiting for Wi-Fi" : "Waiting in line")).font(.footnote).foregroundStyle(.secondary)
        case .running:
            Text(ByteCountFormatter.string(fromByteCount: e.bytes, countStyle: .file)).font(.footnote).foregroundStyle(.secondary)
        case .paused:
            Text("Paused").font(.footnote).foregroundStyle(.secondary)
        case .failed:
            Text("Failed - \(errorText(e.error))").font(.footnote).foregroundStyle(.red)
        case .completed:
            Text(ByteCountFormatter.string(fromByteCount: e.bytes, countStyle: .file)).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func errorText(_ code: String?) -> String {
        switch code {
        case DownloadError.network: String(localized: "can't reach the server")
        case DownloadError.storage: String(localized: "not enough storage space")
        case DownloadError.auth: String(localized: "not allowed, sign in again")
        case DownloadError.notFound: String(localized: "not found on the server")
        case DownloadError.server: String(localized: "the server had a problem")
        default: String(localized: "something went wrong")
        }
    }
}

struct ProgressRing: View {
    let progress: Double
    var paused = false
    var failed = false

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 3)
            Circle().trim(from: 0, to: max(progress, 0.03)).stroke(failed ? Color.red : .accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: failed ? "exclamationmark" : (paused ? "play.fill" : "pause.fill")).font(.system(size: 9, weight: .bold))
                .foregroundStyle(failed ? Color.red : .accentColor)
        }
        .frame(width: 28, height: 28)
        .accessibilityLabel("\(Int(progress * 100))%")
    }
}

// the small badge on a cover for a series or volume that is on the device
struct DownloadBadgeView: View {
    let badge: DownloadBadge

    var body: some View {
        switch badge {
        case .none: EmptyView()
        case .done: icon("arrow.down.circle.fill", .green, "Downloaded")
        case .partial: icon("arrow.down.circle", .white, "Partly downloaded")
        case .active(_, let paused, let failed): icon(failed ? "exclamationmark.circle.fill" : (paused ? "pause.circle.fill" : "arrow.down.circle"), failed ? .red : .white, "Downloading")
        }
    }

    private func icon(_ name: String, _ color: Color, _ label: LocalizedStringKey) -> some View {
        Image(systemName: name).font(.subheadline).foregroundStyle(color)
            .padding(4).background(.black.opacity(0.5), in: .circle).padding(6).accessibilityLabel(label)
    }
}
