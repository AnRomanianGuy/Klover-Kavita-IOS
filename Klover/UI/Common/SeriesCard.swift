import SwiftUI

// A cover with its title and a line under it, and the actions Android offers on a long press: here the system context
// menu with a lifted preview. The Appearance settings decide what is drawn.
struct SeriesCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.coverNamespace) private var namespace
    let id: Int
    let title: String
    var subtitle: String?
    var progress: Double?
    var origin = "grid"

    init(series: SeriesDto, origin: String = "grid") {
        id = series.id
        title = series.title
        subtitle = series.libraryName
        progress = series.pages > 0 && series.pagesRead > 0 ? series.progress : nil
        self.origin = origin
    }

    init(id: Int, title: String, subtitle: String?, progress: Double? = nil, origin: String = "grid") {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.progress = progress
        self.origin = origin
    }

    var body: some View {
        NavigationLink(value: SeriesRoute(id: id, title: title, origin: "\(origin)-\(id)")) {
            VStack(alignment: .leading, spacing: 8) {
                CoverView(url: model.urls?.seriesCover(id), title: title)
                    .overlay(alignment: .bottom) {
                        if settings.v.showProgress, let progress, progress < 1 { CoverProgress(value: progress) }
                    }
                    .overlay(alignment: .topTrailing) {
                        if settings.v.showProgress, let progress, progress >= 1 {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .tint)
                                .padding(6)
                                .accessibilityLabel("Read")
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if settings.v.downloadBadges {
                            DownloadBadgeView(badge: seriesDownloadBadge(model.downloads.entries.filter { $0.seriesId == id }, totalPages: 0))
                        }
                    }
                    .coverSource(id: "\(origin)-\(id)", enabled: settings.v.coverFlight, namespace: namespace)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.medium)).lineLimit(1).foregroundStyle(.primary)
                    if settings.v.showSubtitles, let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(PressableStyle())
        .seriesMenu(id: id, title: title, progress: progress, enabled: settings.v.holdToPeek)
    }
}

// a card gives a little under the finger and springs back
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.28, bounce: 0.3), value: configuration.isPressed)
    }
}

extension View {
    @ViewBuilder
    func coverSource(id: String, enabled: Bool, namespace: Namespace.ID?) -> some View {
        if enabled, let namespace { matchedTransitionSource(id: id, in: namespace) } else { self }
    }

    // the quick view: a context menu with a lifted cover and the actions
    @ViewBuilder
    func seriesMenu(id: Int, title: String, progress: Double?, enabled: Bool) -> some View {
        if enabled { modifier(SeriesMenu(id: id, title: title, progress: progress)) } else { self }
    }
}

private struct SeriesMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    let id: Int
    let title: String
    let progress: Double?

    func body(content: Content) -> some View {
        content.contextMenu {
            SeriesActions(id: id, progress: progress)
            if settings.v.dataSaver, !CoverReveal.shared.isRevealed(model.urls?.seriesCover(id)) {
                Button("Load Cover", systemImage: "photo") { CoverReveal.shared.reveal(model.urls?.seriesCover(id)) }
            }
        } preview: {
            CoverPreview(url: model.urls?.seriesCover(id), title: title)
        }
    }
}

// The lifted cover in the quick view. A plain picture of what is already in memory: no loading, no animation and nothing
// that reads the environment, so lifting it is instant and cannot hang.
struct CoverPreview: View {
    let url: URL?
    let title: String

    var body: some View {
        let image = url.flatMap { ImagePipeline.shared.cached($0, target: .longest(900)) ?? ImagePipeline.shared.cached($0, target: .longest(600)) }
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(Color(.secondarySystemFill))
                VStack(spacing: 8) {
                    Image(systemName: "book.closed.fill").font(.largeTitle)
                    Text(title).font(.headline).multilineTextAlignment(.center).lineLimit(4)
                }
                .foregroundStyle(.secondary).padding()
            }
        }
        .frame(width: 240, height: 360)
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
    }
}

// The progress bar along the foot of a cover, as on Android's cards.
struct CoverProgress: View {
    let value: Double

    var body: some View {
        ProgressView(value: value)
            .progressViewStyle(.linear)
            .tint(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
            }
    }
}

// Mark as read or unread and the Want to Read toggle: what Android's quick view offers.
struct SeriesActions: View {
    @Environment(AppModel.self) private var model
    let id: Int
    var progress: Double?

    var body: some View {
        let inWant = model.wantToRead.contains(id)
        if (progress ?? 0) < 1 {
            Button("Mark as Read", systemImage: "checkmark.circle") { Task { await model.mark(.series, seriesId: id, read: true) } }
        }
        if progress != nil {
            Button("Mark as Unread", systemImage: "circle") { Task { await model.mark(.series, seriesId: id, read: false) } }
        }
        Button(inWant ? "Remove from Want to Read" : "Add to Want to Read", systemImage: inWant ? "bookmark.slash" : "bookmark") {
            Task { await model.setWantToRead(id, add: !inWant); model.changed() }
        }
        Menu("Download", systemImage: "arrow.down.circle") {
            Button("Download All", systemImage: "arrow.down.circle") { Task { await model.downloads.enqueueSeries(id: id) } }
            Button("Download Unread", systemImage: "arrow.down.circle.dotted") { Task { await model.downloads.enqueueSeries(id: id, onlyUnread: true) } }
        }
        if model.downloads.entries.contains(where: { $0.seriesId == id }) {
            Button("Remove Downloads", systemImage: "trash", role: .destructive) { model.downloads.removeSeries(id) }
        }
    }
}

struct SectionFailure: View {
    let error: Error
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Can’t Load", systemImage: "wifi.exclamationmark")
        } description: {
            Text(describe(error))
        } actions: {
            Button("Try Again", action: retry).buttonStyle(.bordered)
        }
    }
}

// The header above a shelf: a title that is itself a button with a chevron, as in Books, TV and Music.
struct ShelfHeader: View {
    let title: LocalizedStringKey
    let route: HomeRoute

    var body: some View {
        NavigationLink(value: route) {
            HStack(spacing: 4) {
                Text(title).font(.title2.bold())
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
    }
}
