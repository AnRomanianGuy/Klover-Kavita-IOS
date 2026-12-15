import SwiftUI

@MainActor
@Observable
final class HomeModel {
    var onDeck: Loadable<[SeriesDto]> = .loading
    var updated: Loadable<[GroupedSeriesDto]> = .loading
    var added: Loadable<[SeriesDto]> = .loading

    func load(_ repo: LibraryRepository) async {
        // each rail loads and fails on its own, so one slow endpoint never blanks the whole screen
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in await self.fill(\.onDeck) { try await repo.onDeck() } }
            group.addTask { @MainActor in await self.fill(\.updated) { try await repo.recentlyUpdated() } }
            group.addTask { @MainActor in await self.fill(\.added) { try await repo.recentlyAdded() } }
        }
    }

    private func fill<T>(_ keyPath: ReferenceWritableKeyPath<HomeModel, Loadable<T>>, _ work: @Sendable () async throws -> T) async {
        if let result = try? await loadable(work) { self[keyPath: keyPath] = result }
    }
}

// Where the links on Home lead. They are values on the stack's path, not "destination" links: a screen pushed by a destination
// link is not part of the path, and the series links inside it would silently do nothing.
enum HomeRoute: Hashable { case onDeck, updated, added, stats, garden, history }

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Namespace private var namespace
    @State private var home = HomeModel()

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.homePath) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    if settings.v.incognito { incognitoBanner }
                    topCard
                    // Continue reading: big cards with the title and progress on the art, like the carousel on Android
                    if settings.v.homeContinue {
                        section("Continue Reading", home.onDeck, route: .onDeck) { items in
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(items) { OnDeckCard(series: $0) }
                                }
                                .scrollTargetLayout()
                                .padding(.horizontal, 16)
                            }
                            .scrollTargetBehavior(.viewAligned)
                        }
                    }

                    if settings.v.homeUpdated {
                        section("Recently Updated", home.updated, route: .updated) { items in
                            rail(items) { group in
                                SeriesCard(
                                    id: group.seriesId, title: group.seriesName,
                                    subtitle: group.count == 1 ? String(localized: "1 new chapter") : String(localized: "\(group.count) new chapters"),
                                    origin: "updated",
                                )
                            }
                        }
                    }

                    if settings.v.homeAdded {
                        section("Recently Added", home.added, route: .added) { items in
                            rail(items) { SeriesCard(series: $0, origin: "added") }
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            .tabBarScroll()
            .environment(\.coverNamespace, namespace)
            .navigationTitle("Home")
            .titleSubtitle(key: "Pick up where you left off")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if settings.v.garden {
                        NavigationLink(value: HomeRoute.garden) { CloverGlyph().frame(width: 28, height: 28) }.accessibilityLabel("Garden")
                    }
                    NavigationLink(value: HomeRoute.history) { Label("History", systemImage: "clock.arrow.circlepath") }
                    ProfileButton()
                }
            }
            .navigationDestination(for: SeriesRoute.self) { SeriesView(route: $0) }
            .navigationDestination(for: HomeRoute.self) { route in
                switch route {
                case .onDeck: StaticSeriesGrid(title: "Continue Reading", items: home.onDeck.value ?? [])
                case .updated: SortedSeriesGrid(title: "Recently Updated", sort: .recentlyUpdated)
                case .added: SortedSeriesGrid(title: "Recently Added", sort: .recentlyAdded)
                case .stats: StatsView()
                case .garden: GardenView()
                case .history: HistoryView()
                }
            }
            .refreshable { await home.load(model.library) }
            .task { await home.load(model.library) }
            .onChange(of: model.reading == nil) { _, closed in
                // back from the reader: refresh the shelves in place so progress is current
                if closed { Task { await home.load(model.library) } }
            }
            .onChange(of: model.revision) { Task { await home.load(model.library) } }
            .overlay {
                if case .failed(let error) = home.onDeck, case .failed = home.updated, case .failed = home.added {
                    SectionFailure(error: error) { Task { await home.load(model.library) } }
                        .background(.background)
                }
            }
        }
    }

    private var incognitoBanner: some View {
        Label("Incognito is on: reading leaves no trace.", systemImage: "eyeglasses")
            .font(.subheadline)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.indigo.opacity(0.16), in: .rect(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
    }

    // The reading stats with a way back into the last book, or just the way back when there are no stats yet.
    @ViewBuilder
    private var topCard: some View {
        let services = model.services
        let summary = services.stats.summary()
        let last = services.lastRead.value
        if settings.v.homeStats, summary.hasData {
            StatsCard(summary: summary, last: last.exists && !settings.v.incognito ? last : nil)
                .padding(.horizontal, 16)
        } else if last.exists, !settings.v.incognito {
            ContinueCard(last: last).padding(.horizontal, 16)
        }
    }

    private func rail<T: Identifiable, Card: View>(_ items: [T], @ViewBuilder card: @escaping (T) -> Card) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(items) { card($0).frame(width: 128) }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    // a failed shelf stays hidden and pull to refresh retries it, as on Android
    @ViewBuilder
    private func section<T, Content: View>(
        _ title: LocalizedStringKey, _ state: Loadable<[T]>,
        route: HomeRoute, @ViewBuilder content: @escaping ([T]) -> Content,
    ) -> some View {
        switch state {
        case .loading:
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.title2.bold()).padding(.horizontal, 16)
                SkeletonRail()
            }
        case .failed:
            EmptyView()
        case .ready(let items):
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ShelfHeader(title: title, route: route).padding(.horizontal, 16)
                    content(items)
                }
            }
        }
    }
}

// A big card for the series being read: the cover fills it, the title and progress sit on a gradient at the foot.
private struct OnDeckCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.coverNamespace) private var namespace
    let series: SeriesDto

    var body: some View {
        NavigationLink(value: SeriesRoute(id: series.id, title: series.title, origin: "ondeck-\(series.id)")) {
            CoverFill(url: model.urls?.seriesCover(series.id), title: series.title)
            .frame(width: 220, height: 300)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(series.title)
                        .font(.headline)
                        .lineLimit(2)
                        .foregroundStyle(.white)
                    if series.pages > 0 {
                        ProgressView(value: series.progress).tint(.white)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(.rect(cornerRadius: 22 * settings.v.cornerStyle.scale, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .coverSource(id: "ondeck-\(series.id)", enabled: settings.v.coverFlight, namespace: namespace)
            .scrollTransition(axis: .horizontal) { content, phase in
                content.scaleEffect(phase.isIdentity ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.85)
            }
        }
        .buttonStyle(.plain)
        .seriesMenu(id: series.id, title: series.title, progress: series.pages > 0 && series.pagesRead > 0 ? series.progress : nil,
                    enabled: settings.v.holdToPeek)
        .accessibilityLabel(series.title)
    }
}

struct ContinueCard: View {
    @Environment(AppModel.self) private var model
    let last: LastRead

    var body: some View {
        Button { model.reading = ReaderTarget(chapterId: last.chapterId) } label: {
            HStack(spacing: 14) {
                CoverView(url: model.urls?.seriesCover(last.seriesId), title: last.seriesName, radius: 8, shadow: 4)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Continue").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                    Text(last.label).font(.headline).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "play.fill").foregroundStyle(.tint)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }
}

struct StatsCard: View {
    @Environment(AppModel.self) private var model
    let summary: StatsSummary
    let last: LastRead?

    var body: some View {
        VStack(spacing: 0) {
            NavigationLink(value: HomeRoute.stats) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("This week").font(.caption.weight(.semibold)).foregroundStyle(.tint)
                            Text(formatDuration(summary.weekSeconds)).font(.system(.title, design: .rounded, weight: .bold)).foregroundStyle(.primary)
                        }
                        Spacer()
                        if summary.currentStreak > 0 {
                            Label(summary.currentStreak == 1 ? String(localized: "1 day streak") : String(localized: "\(summary.currentStreak) day streak"), systemImage: "flame.fill")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                        } else {
                            Text("Read a minute to start a streak").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    WeekChart(days: summary.last7, height: 56, labels: false)
                }
            }
            .buttonStyle(.plain)
            if let last {
                Divider().padding(.vertical, 10)
                Button { model.reading = ReaderTarget(chapterId: last.chapterId) } label: {
                    HStack {
                        Label("Continue: \(last.shortLabel)", systemImage: "play.fill").lineLimit(1)
                        Spacer()
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24, style: .continuous))
    }
}
