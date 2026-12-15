import SwiftUI

// The Library and Want to Read tabs share one screen, as on Android: a search field, a filter bar, a row to pick the
// library, and the grid.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var library: LibraryModel
    @State private var showFilters = false
    @Namespace private var namespace

    init(wantToRead: Bool = false) {
        _library = State(initialValue: LibraryModel(wantToRead: wantToRead))
    }


    var body: some View {
        NavigationStack {
            content
                .environment(\.coverNamespace, namespace)
                .navigationTitle(library.wantToRead ? "Want to Read" : "Library")
                .navigationDestination(for: SeriesRoute.self) { SeriesView(route: $0) }
                .searchable(text: $library.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Series")
                .searchSuggestions {
                    if !library.suggestions.isEmpty {
                        Section("Also Matches") {
                            ForEach(library.suggestions) { ref in
                                Button { library.apply(ref); reload() } label: {
                                    Label("\(ref.kindLabel) · \(ref.label)", systemImage: icon(ref))
                                }
                            }
                        }
                    }
                }
                .task(id: library.query) {
                    // typing settles for a moment before asking the server
                    if !library.query.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
                    if Task.isCancelled { return }
                    async let suggest: Void = library.suggest(model.library)
                    await library.reload(model.library)
                    await suggest
                }
                .refreshable { await library.reload(model.library) }
                .onChange(of: model.revision) { reload() }
                .onChange(of: model.reading == nil) { _, closed in if closed { reload() } }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { ProfileButton() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Sort By", selection: $library.sort) {
                                ForEach(LibrarySort.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }
                        .onChange(of: library.sort) { reload() }
                    }
                }
                .sheet(isPresented: $showFilters) {
                    FilterSheet(library: library) { reload() }
                }
                .task {
                    library.sort = settings.v.librarySort.sort
                    await library.start(model.library)
                }
        }
    }

    // The chip rows live inside the one vertical scroll view. As a separate horizontal scroll view above the grid they were
    // taken for the screen's main scroll view and left a blank band under the search field.
    private var content: some View {
        ScrollView {
            VStack(spacing: 0) {
                FilterBar(library: library, showFilters: $showFilters) { reload() }
                if library.libraries.count > 1 && !library.wantToRead { libraryRow }
                Group {
                    switch library.state {
                    case .loading:
                        SkeletonGrid()
                    case .failed(let error):
                        SectionFailure(error: error) { reload() }.frame(maxWidth: .infinity, minHeight: 360)
                    case .ready:
                        if library.items.isEmpty { empty.frame(maxWidth: .infinity, minHeight: 420) } else { grid }
                    }
                }
                .transition(.opacity)
            }
        }
        .tabBarScroll()
        .scrollDismissesKeyboard(.interactively)
        .animation(.smooth(duration: 0.3), value: library.resultToken)
    }

    private var grid: some View {
        VStack(spacing: 0) {
            LazyVGrid(columns: settings.gridColumns, spacing: settings.v.gridSpacing.points + 6) {
                ForEach(library.items) { series in
                    SeriesCard(series: series)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .task { await library.loadMore(model.library, after: series) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if library.loadingMore { ProgressView().padding() }
        }
    }

    @ViewBuilder
    private var empty: some View {
        if !library.filters.isEmpty {
            ContentUnavailableView("No Matches", systemImage: "line.3.horizontal.decrease.circle",
                                   description: Text("No series match these filters."))
        } else if !library.query.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: library.query)
        } else if library.wantToRead {
            ContentUnavailableView("Nothing to Read Yet", systemImage: "bookmark",
                                   description: Text("Touch and hold any series and choose Add to Want to Read."))
        } else {
            ContentUnavailableView("No Series", systemImage: "books.vertical", description: Text("Nothing here yet."))
        }
    }

    // "All" plus one button per library, like the choice row on Android
    private var libraryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", selected: library.libraryId == nil) { library.libraryId = nil; reload() }
                ForEach(library.libraries) { lib in
                    chip(LocalizedStringKey(lib.name ?? ""), selected: library.libraryId == lib.id) { library.libraryId = lib.id; reload() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    private func chip(_ title: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Chip(title: title, isOn: selected, action: action)
    }

    private func icon(_ ref: FilterRef) -> String {
        switch ref.field {
        case SeriesFilterField.genres: "theatermasks"
        case SeriesFilterField.tags: "tag"
        default: "person"
        }
    }

    private func reload() { Task { await library.reload(model.library) } }
}

// Filters, the unread toggle and whatever is active, as a row of capsule buttons.
struct FilterBar: View {
    @Bindable var library: LibraryModel
    @Binding var showFilters: Bool
    let changed: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: library.filters.isEmpty ? "Filters" : "Filters (\(library.filters.activeCount))",
                     symbol: "line.3.horizontal.decrease", isOn: !library.filters.isEmpty) { showFilters = true }

                toggle("Unread Only", on: library.filters.unreadOnly) { library.filters.unreadOnly.toggle() }
                ForEach(publicationStatuses.filter { library.filters.statuses.contains($0.id) }, id: \.id) { status in
                    toggle(LocalizedStringKey(status.label), on: true) { library.filters.toggleStatus(status.id) }
                }
                if library.filters.minRating > 0 {
                    toggle("\(library.filters.minRating)+ Stars", on: true) { library.filters.minRating = 0 }
                }
                ForEach(Array(library.filters.refs).sorted { $0.label < $1.label }) { ref in
                    toggle(LocalizedStringKey(ref.label), on: true) { library.filters.toggle(ref) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    private func toggle(_ title: LocalizedStringKey, on: Bool, action: @escaping () -> Void) -> some View {
        Chip(title: title, isOn: on) { action(); changed() }
    }
}

struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var library: LibraryModel
    let changed: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
                    ForEach(publicationStatuses, id: \.id) { status in
                        row(status.label, on: library.filters.statuses.contains(status.id)) { library.filters.toggleStatus(status.id) }
                    }
                }
                Section("Genre") {
                    if library.genres.isEmpty {
                        Text("No genres on this server.").foregroundStyle(.secondary)
                    } else {
                        ForEach(library.genres) { genre in
                            let ref = FilterRef.genre(genre.id, genre.title)
                            row(genre.title, on: library.filters.refs.contains(ref)) { library.filters.toggle(ref) }
                        }
                    }
                }
                Section("Reading") {
                    Toggle("Unread Only", isOn: $library.filters.unreadOnly)
                }
                Section("Rating") {
                    Picker("Minimum Rating", selection: $library.filters.minRating) {
                        ForEach(ratingSteps, id: \.self) { stars in
                            Text(stars == 0 ? "Any" : "\(stars)+ Stars").tag(stars)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear All") { library.filters = LibraryFilters(); changed() }
                        .disabled(library.filters.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton { dismiss() }
                }
            }
            .onChange(of: library.filters) { changed() }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemGroupedBackground))
    }

    private func row(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
            }
        }
    }
}
