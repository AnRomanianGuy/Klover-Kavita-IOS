import Foundation
import Observation

@MainActor
@Observable
final class LibraryModel {
    var libraries: [LibraryDto] = []
    var genres: [TagItem] = []
    var libraryId: Int?
    var sort = LibrarySort.name
    var filters = LibraryFilters()
    var query = ""
    var suggestions: [FilterRef] = []
    var items: [SeriesDto] = []
    var state: Loadable<Void> = .loading
    var loadingMore = false
    // bumped when a new set of results replaces the old, so the grid can fade between them
    private(set) var resultToken = 0

    let wantToRead: Bool
    private var page = 1
    private var hasMore = false
    private var generation = 0
    private var suggestTask: Task<Void, Never>?

    init(wantToRead: Bool = false, sort: LibrarySort = .name) {
        self.wantToRead = wantToRead
        self.sort = sort
    }

    func start(_ repo: LibraryRepository) async {
        async let libs = try? await repo.libraries()
        async let gens = try? await repo.genres()
        libraries = await libs ?? libraries
        genres = await gens ?? genres
        await reload(repo)
    }

    // changing the filter drops whatever is still loading: an older answer arriving last must not replace the newer
    func reload(_ repo: LibraryRepository) async {
        generation += 1
        let mine = generation
        page = 1
        if items.isEmpty { state = .loading }
        do {
            let result = try await repo.series(
                libraryId: libraryId, query: query, sort: sort, page: 1, wantToRead: wantToRead, filters: filters,
            )
            guard mine == generation else { return }
            items = result.items
            resultToken += 1
            hasMore = result.hasMore
            state = .ready(())
        } catch is CancellationError {
        } catch {
            guard mine == generation else { return }
            state = .failed(error)
        }
    }

    func loadMore(_ repo: LibraryRepository, after item: SeriesDto) async {
        guard hasMore, !loadingMore, item.id == items.last?.id else { return }
        loadingMore = true
        defer { loadingMore = false }
        let mine = generation
        let next = page + 1
        guard let result = try? await repo.series(
            libraryId: libraryId, query: query, sort: sort, page: next, wantToRead: wantToRead, filters: filters,
        ), mine == generation else { return }
        page = next
        hasMore = result.hasMore
        let known = Set(items.map(\.id))
        items += result.items.filter { !known.contains($0.id) }
    }

    // asks the server what else the text matches (people, genres, tags) without waiting for the grid
    func suggest(_ repo: LibraryRepository) async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else { suggestions = []; return }
        guard let found = try? await repo.search(text) else { return }
        let per = 3
        var refs: [FilterRef] = []
        refs += found.genres.prefix(per).map { .genre($0.id, $0.title) }
        refs += found.tags.prefix(per).map { .tag($0.id, $0.title) }
        var seen = Set<String>()
        for p in found.persons where seen.insert("\(p.role)-\(p.id)").inserted && seen.count <= per * 2 {
            refs.append(.person(role: p.role, id: p.id, name: p.name))
        }
        suggestions = refs
    }

    func apply(_ ref: FilterRef) {
        query = ""
        suggestions = []
        filters.refs.insert(ref)
    }
}
