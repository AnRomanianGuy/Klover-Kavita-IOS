import Foundation

nonisolated enum LibrarySort: CaseIterable, Sendable {
    case name, recentlyAdded, recentlyUpdated, releaseYear

    var field: Int {
        switch self {
        case .name: SeriesSortField.sortName
        case .recentlyAdded: SeriesSortField.createdDate
        case .recentlyUpdated: SeriesSortField.lastChapterAdded
        case .releaseYear: SeriesSortField.releaseYear
        }
    }

    var ascending: Bool { self == .name }

    var label: String {
        switch self {
        case .name: String(localized: "Name")
        case .recentlyAdded: String(localized: "Recently added")
        case .recentlyUpdated: String(localized: "Recently updated")
        case .releaseYear: String(localized: "Release year")
        }
    }
}

private nonisolated struct PaginationHeader: Decodable {
    var currentPage = 1
    var totalItems = 0
    var totalPages = 1

    enum K: String, CodingKey { case currentPage, totalItems, totalPages }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        currentPage = c.lenient(.currentPage, 1)
        totalItems = c.lenient(.totalItems, 0)
        totalPages = c.lenient(.totalPages, 1)
    }
}

nonisolated struct LibraryRepository: Sendable {
    let client: KavitaClient

    func libraries() async throws -> [LibraryDto] { try await client.get("api/Library/libraries") }

    func onDeck() async throws -> [SeriesDto] {
        try await client.postQuery("api/Series/on-deck", ["pageNumber": "1", "pageSize": "20", "libraryId": "0"]).decoded()
    }

    func recentlyUpdated() async throws -> [GroupedSeriesDto] {
        try await client.postQuery("api/Series/recently-updated-series", ["pageNumber": "1", "pageSize": "20"]).decoded()
    }

    func recentlyAdded() async throws -> [SeriesDto] {
        try await client.post("api/Series/recently-added-v2", SeriesFilter(), ["pageNumber": "1", "pageSize": "20"]).decoded()
    }

    // libraryId of nil means "all libraries"; query filters by series name
    func series(
        libraryId: Int?, query: String = "", sort: LibrarySort = .name, page: Int = 1, pageSize: Int = 30,
        wantToRead: Bool = false, filters: LibraryFilters = LibraryFilters(),
    ) async throws -> PagedResult<SeriesDto> {
        var statements = filters.toStatements()
        if let libraryId {
            statements.append(FilterStatement(comparison: FilterComparison.equal, field: SeriesFilterField.libraries, value: String(libraryId)))
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            statements.append(FilterStatement(comparison: FilterComparison.contains, field: SeriesFilterField.seriesName, value: trimmed))
        }
        let filter = SeriesFilter(statements: statements, sortOptions: SeriesSortOptions(sortField: sort.field, isAscending: sort.ascending))
        let path = wantToRead ? "api/want-to-read/v2" : "api/Series/all-v2"
        let reply = try await client.post(path, filter, ["pageNumber": String(page), "pageSize": String(pageSize)])
        let items: [SeriesDto] = try reply.decoded()
        let header = reply.response.value(forHTTPHeaderField: "Pagination")
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? KavitaJSON.decoder.decode(PaginationHeader.self, from: $0) }
        return PagedResult(
            items: items,
            currentPage: header?.currentPage ?? page,
            totalPages: header?.totalPages ?? page,
            totalItems: header?.totalItems ?? items.count,
        )
    }

    func genres() async throws -> [TagItem] { try await client.get("api/Metadata/genres") }

    func search(_ query: String) async throws -> SearchResultGroupDto {
        try await client.get("api/Search/search", ["queryString": query.trimmingCharacters(in: .whitespacesAndNewlines), "includeChapterAndFiles": "false"])
    }

    func isWantToRead(_ seriesId: Int) async throws -> Bool {
        let reply = try await client.raw("api/want-to-read", ["seriesId": String(seriesId)])
        return String(data: reply.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true"
    }

    func setWantToRead(_ seriesId: Int, add: Bool) async throws {
        _ = try await client.post(add ? "api/want-to-read/add-series" : "api/want-to-read/remove-series", WantToReadRequest(seriesIds: [seriesId]))
    }

    func series(_ seriesId: Int) async throws -> SeriesDto { try await client.get("api/Series/\(seriesId)") }

    func seriesMetadata(_ seriesId: Int) async throws -> SeriesMetadataDto {
        try await client.get("api/Series/metadata", ["seriesId": String(seriesId)])
    }

    func seriesDetail(_ seriesId: Int) async throws -> SeriesDetailDto {
        try await client.get("api/Series/series-detail", ["seriesId": String(seriesId)])
    }

    func markSeries(_ seriesId: Int, read: Bool) async throws {
        _ = try await client.post(read ? "api/Reader/mark-read" : "api/Reader/mark-unread", MarkSeriesRequest(seriesId: seriesId))
    }

    func markVolume(seriesId: Int, volumeId: Int, read: Bool) async throws {
        _ = try await client.post(read ? "api/Reader/mark-volume-read" : "api/Reader/mark-volume-unread", MarkVolumeRequest(seriesId: seriesId, volumeId: volumeId))
    }

    func markChapter(seriesId: Int, chapterId: Int, read: Bool) async throws {
        if read {
            _ = try await client.post("api/Reader/mark-chapter-read", MarkChapterRequest(seriesId: seriesId, chapterId: chapterId))
        } else {
            _ = try await client.post("api/Reader/mark-multiple-unread", MarkMultipleRequest(seriesId: seriesId, chapterIds: [chapterId]))
        }
    }

    func chapter(_ chapterId: Int) async throws -> ChapterDto { try await client.get("api/Series/chapter", ["chapterId": String(chapterId)]) }

    func continuePoint(_ seriesId: Int) async throws -> ChapterDto {
        try await client.get("api/Reader/continue-point", ["seriesId": String(seriesId)])
    }
}

extension KavitaClient.Reply {
    nonisolated func decoded<T: Decodable>() throws -> T {
        // an empty body is "nothing", which for the list endpoints is an empty list
        if data.isEmpty, let empty = try? KavitaJSON.decoder.decode(T.self, from: Data("[]".utf8)) { return empty }
        do { return try KavitaJSON.decoder.decode(T.self, from: data) } catch { throw KavitaError.decoding }
    }
}
