import SwiftUI


// A fixed list of series as a grid: where "See All" on Home's Continue Reading shelf lands.
struct StaticSeriesGrid: View {
    @Environment(AppSettings.self) private var settings
    let title: LocalizedStringKey
    let items: [SeriesDto]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: settings.gridColumns, spacing: settings.v.gridSpacing.points + 6) {
                ForEach(items) { SeriesCard(series: $0) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}

// A server-side sorted, paged view of the whole library: where "See All" on the other shelves lands.
struct SortedSeriesGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    let title: LocalizedStringKey
    let sort: LibrarySort
    @State private var library = LibraryModel()

    var body: some View {
        ScrollView {
            LazyVGrid(columns: settings.gridColumns, spacing: settings.v.gridSpacing.points + 6) {
                ForEach(library.items) { series in
                    SeriesCard(series: series)
                        .task { await library.loadMore(model.library, after: series) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if library.loadingMore { ProgressView().padding() }
        }
        .overlay {
            if case .loading = library.state { ProgressView() }
            if case .failed(let error) = library.state { SectionFailure(error: error) { Task { await library.reload(model.library) } } }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .task {
            library.sort = sort
            await library.reload(model.library)
        }
    }
}
