import Foundation

// Wire models. Every field has a default and enums are raw ints, so slightly different server versions still decode.
// `lenient(_:)` returns the default for a missing key or a value of the wrong type (the Android app's coerceInputValues).

extension KeyedDecodingContainer {
    nonisolated func lenient<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }

    nonisolated func lenient<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

nonisolated struct LoginRequest: Codable, Sendable {
    var username = ""
    var password = ""
    var apiKey: String?
}

nonisolated struct UserDto: Codable, Sendable {
    var id = 0
    var username = ""
    var email: String?
    var token = ""
    var refreshToken: String?
    var apiKey: String?
    var kavitaVersion: String?

    init(token: String = "", refreshToken: String? = nil) {
        self.token = token
        self.refreshToken = refreshToken
    }

    private enum K: String, CodingKey { case id, username, email, token, refreshToken, apiKey, kavitaVersion }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        username = c.lenient(.username, "")
        email = c.lenient(.email)
        token = c.lenient(.token, "")
        refreshToken = c.lenient(.refreshToken)
        apiKey = c.lenient(.apiKey)
        kavitaVersion = c.lenient(.kavitaVersion)
    }
}

nonisolated struct ServerInfoDto: Codable, Sendable {
    var kavitaVersion: String?
    var installId: String?
}

nonisolated struct TokenRequest: Codable, Sendable {
    var token: String
    var refreshToken: String
}

nonisolated struct LibraryDto: Codable, Sendable, Identifiable, Hashable {
    var id = 0
    var name: String?
    var type = 0
    var coverImage: String?

    private enum K: String, CodingKey { case id, name, type, coverImage }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        name = c.lenient(.name)
        type = c.lenient(.type, 0)
        coverImage = c.lenient(.coverImage)
    }

    var kind: LibraryKind { LibraryKind(raw: type) }
}

nonisolated struct SeriesDto: Codable, Sendable, Identifiable, Hashable {
    var id = 0
    var name: String?
    var originalName: String?
    var localizedName: String?
    var sortName: String?
    var pages = 0
    var pagesRead = 0
    var format = 0
    var libraryId = 0
    var libraryName: String?
    var userRating: Double = 0
    var primaryColor: String?
    var secondaryColor: String?
    // when the newest chapter came in; how a new chapter on the Want to read shelf is noticed
    var lastChapterAdded: String?
    var lastChapterAddedUtc: String?

    private enum K: String, CodingKey {
        case id, name, originalName, localizedName, sortName, pages, pagesRead, format, libraryId, libraryName
        case userRating, primaryColor, secondaryColor, lastChapterAdded, lastChapterAddedUtc
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        name = c.lenient(.name)
        originalName = c.lenient(.originalName)
        localizedName = c.lenient(.localizedName)
        sortName = c.lenient(.sortName)
        pages = c.lenient(.pages, 0)
        pagesRead = c.lenient(.pagesRead, 0)
        format = c.lenient(.format, 0)
        libraryId = c.lenient(.libraryId, 0)
        libraryName = c.lenient(.libraryName)
        userRating = c.lenient(.userRating, 0)
        primaryColor = c.lenient(.primaryColor)
        secondaryColor = c.lenient(.secondaryColor)
        lastChapterAdded = c.lenient(.lastChapterAdded)
        lastChapterAddedUtc = c.lenient(.lastChapterAddedUtc)
    }

    var title: String { name?.nonEmpty ?? localizedName?.nonEmpty ?? originalName?.nonEmpty ?? "" }
    var contentFormat: ContentFormat { ContentFormat(raw: format) }
    var progress: Double { pages > 0 ? min(1, Double(pagesRead) / Double(pages)) : 0 }
}

nonisolated struct GroupedSeriesDto: Codable, Sendable, Identifiable, Hashable {
    var seriesName = ""
    var localizedSeriesName: String?
    var seriesId = 0
    var libraryId = 0
    var libraryType = 0
    var chapterId = 0
    var volumeId = 0
    var entryId = 0
    var format = 0
    var count = 0

    private enum K: String, CodingKey {
        case seriesName, localizedSeriesName, seriesId, libraryId, libraryType, chapterId, volumeId, id, format, count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        seriesName = c.lenient(.seriesName, "")
        localizedSeriesName = c.lenient(.localizedSeriesName)
        seriesId = c.lenient(.seriesId, 0)
        libraryId = c.lenient(.libraryId, 0)
        libraryType = c.lenient(.libraryType, 0)
        chapterId = c.lenient(.chapterId, 0)
        volumeId = c.lenient(.volumeId, 0)
        entryId = c.lenient(.id, 0)
        format = c.lenient(.format, 0)
        count = c.lenient(.count, 0)
    }

    // a stable identity for lists: the same series can appear once per updated chapter
    var id: String { "\(seriesId)-\(chapterId)-\(volumeId)-\(entryId)" }
}

nonisolated struct MangaFileDto: Codable, Sendable, Hashable {
    var id = 0
    var filePath: String?
    var pages = 0
    var bytes: Int64 = 0
    var format = 0

    private enum K: String, CodingKey { case id, filePath, pages, bytes, format }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        filePath = c.lenient(.filePath)
        pages = c.lenient(.pages, 0)
        bytes = c.lenient(.bytes, 0)
        format = c.lenient(.format, 0)
    }
}

nonisolated struct ChapterDto: Codable, Sendable, Identifiable, Hashable {
    var id = 0
    var range: String?
    var number: String?
    var minNumber: Double = 0
    var maxNumber: Double = 0
    var sortOrder: Double = 0
    var pages = 0
    var pagesRead = 0
    var isSpecial = false
    var title: String?
    var titleName: String?
    var summary: String?
    var volumeId = 0
    var files: [MangaFileDto] = []
    var wordCount: Int64 = 0

    private enum K: String, CodingKey {
        case id, range, number, minNumber, maxNumber, sortOrder, pages, pagesRead, isSpecial, title, titleName
        case summary, volumeId, files, wordCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        range = c.lenient(.range)
        number = c.lenient(.number)
        minNumber = c.lenient(.minNumber, 0)
        maxNumber = c.lenient(.maxNumber, 0)
        sortOrder = c.lenient(.sortOrder, 0)
        pages = c.lenient(.pages, 0)
        pagesRead = c.lenient(.pagesRead, 0)
        isSpecial = c.lenient(.isSpecial, false)
        title = c.lenient(.title)
        titleName = c.lenient(.titleName)
        summary = c.lenient(.summary)
        volumeId = c.lenient(.volumeId, 0)
        files = c.lenient(.files, [])
        wordCount = c.lenient(.wordCount, 0)
    }

    var isRead: Bool { pages > 0 && pagesRead >= pages }
    var contentFormat: ContentFormat { ContentFormat(raw: files.first?.format ?? 0) }
}

nonisolated struct VolumeDto: Codable, Sendable, Identifiable, Hashable {
    var id = 0
    var minNumber: Double = 0
    var maxNumber: Double = 0
    var name: String?
    var number = 0
    var pages = 0
    var pagesRead = 0
    var seriesId = 0
    var chapters: [ChapterDto] = []

    private enum K: String, CodingKey { case id, minNumber, maxNumber, name, number, pages, pagesRead, seriesId, chapters }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        minNumber = c.lenient(.minNumber, 0)
        maxNumber = c.lenient(.maxNumber, 0)
        name = c.lenient(.name)
        number = c.lenient(.number, 0)
        pages = c.lenient(.pages, 0)
        pagesRead = c.lenient(.pagesRead, 0)
        seriesId = c.lenient(.seriesId, 0)
        chapters = c.lenient(.chapters, [])
    }

    var isRead: Bool { pages > 0 && pagesRead >= pages }
}

nonisolated struct SeriesDetailDto: Codable, Sendable {
    var specials: [ChapterDto] = []
    var chapters: [ChapterDto] = []
    var volumes: [VolumeDto] = []
    var storylineChapters: [ChapterDto] = []
    var libraryType = 0
    var unreadCount = 0
    var totalCount = 0

    private enum K: String, CodingKey {
        case specials, chapters, volumes, storylineChapters, libraryType, unreadCount, totalCount
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        specials = c.lenient(.specials, [])
        chapters = c.lenient(.chapters, [])
        volumes = c.lenient(.volumes, [])
        storylineChapters = c.lenient(.storylineChapters, [])
        libraryType = c.lenient(.libraryType, 0)
        unreadCount = c.lenient(.unreadCount, 0)
        totalCount = c.lenient(.totalCount, 0)
    }
}

nonisolated struct FileDimensionDto: Codable, Sendable, Hashable {
    var width = 0
    var height = 0
    var pageNumber = 0
    var fileName: String?
    var isWide = false

    private enum K: String, CodingKey { case width, height, pageNumber, fileName, isWide }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        width = c.lenient(.width, 0)
        height = c.lenient(.height, 0)
        pageNumber = c.lenient(.pageNumber, 0)
        fileName = c.lenient(.fileName)
        isWide = c.lenient(.isWide, false)
    }
}

nonisolated struct ChapterInfoDto: Codable, Sendable {
    var chapterNumber: String?
    var volumeNumber: String?
    var volumeId = 0
    var seriesName: String?
    var seriesFormat = 0
    var seriesId = 0
    var libraryId = 0
    var libraryType = 0
    var chapterTitle: String?
    var pages = 0
    var fileName: String?
    var isSpecial = false
    var title: String?
    var pageDimensions: [FileDimensionDto]?
    var doublePairs: [String: Int]?

    private enum K: String, CodingKey {
        case chapterNumber, volumeNumber, volumeId, seriesName, seriesFormat, seriesId, libraryId, libraryType
        case chapterTitle, pages, fileName, isSpecial, title, pageDimensions, doublePairs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        chapterNumber = c.lenient(.chapterNumber)
        volumeNumber = c.lenient(.volumeNumber)
        volumeId = c.lenient(.volumeId, 0)
        seriesName = c.lenient(.seriesName)
        seriesFormat = c.lenient(.seriesFormat, 0)
        seriesId = c.lenient(.seriesId, 0)
        libraryId = c.lenient(.libraryId, 0)
        libraryType = c.lenient(.libraryType, 0)
        chapterTitle = c.lenient(.chapterTitle)
        pages = c.lenient(.pages, 0)
        fileName = c.lenient(.fileName)
        isSpecial = c.lenient(.isSpecial, false)
        title = c.lenient(.title)
        pageDimensions = c.lenient(.pageDimensions)
        doublePairs = c.lenient(.doublePairs)
    }

    var contentFormat: ContentFormat { ContentFormat(raw: seriesFormat) }
    var kind: LibraryKind { LibraryKind(raw: libraryType) }
}

nonisolated struct ProgressDto: Codable, Sendable {
    var volumeId: Int
    var chapterId: Int
    var pageNum: Int
    var seriesId: Int
    var libraryId: Int
    var bookScrollId: String?

    private enum K: String, CodingKey { case volumeId, chapterId, pageNum, seriesId, libraryId, bookScrollId }

    init(volumeId: Int, chapterId: Int, pageNum: Int, seriesId: Int, libraryId: Int, bookScrollId: String? = nil) {
        self.volumeId = volumeId
        self.chapterId = chapterId
        self.pageNum = pageNum
        self.seriesId = seriesId
        self.libraryId = libraryId
        self.bookScrollId = bookScrollId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        volumeId = c.lenient(.volumeId, 0)
        chapterId = c.lenient(.chapterId, 0)
        pageNum = c.lenient(.pageNum, 0)
        seriesId = c.lenient(.seriesId, 0)
        libraryId = c.lenient(.libraryId, 0)
        bookScrollId = c.lenient(.bookScrollId)
    }
}

nonisolated struct TagItem: Codable, Sendable, Hashable, Identifiable {
    var id = 0
    var title = ""

    private enum K: String, CodingKey { case id, title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        title = c.lenient(.title, "")
    }
}

nonisolated struct PersonItem: Codable, Sendable, Hashable, Identifiable {
    var name = ""
    var id = 0
    var role = 0

    private enum K: String, CodingKey { case name, id, role }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        name = c.lenient(.name, "")
        id = c.lenient(.id, 0)
        role = c.lenient(.role, 0)
    }
}

nonisolated struct SeriesMetadataDto: Codable, Sendable {
    var summary = ""
    var genres: [TagItem] = []
    var tags: [TagItem] = []
    var writers: [PersonItem] = []
    var releaseYear = 0
    var publicationStatus = 0
    var language = ""

    private enum K: String, CodingKey { case summary, genres, tags, writers, releaseYear, publicationStatus, language }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        summary = c.lenient(.summary, "")
        genres = c.lenient(.genres, [])
        tags = c.lenient(.tags, [])
        writers = c.lenient(.writers, [])
        releaseYear = c.lenient(.releaseYear, 0)
        publicationStatus = c.lenient(.publicationStatus, 0)
        language = c.lenient(.language, "")
    }
}

nonisolated struct BookChapterItem: Codable, Sendable, Hashable {
    var title = ""
    var part = ""
    var page = 0
    var children: [BookChapterItem] = []

    private enum K: String, CodingKey { case title, part, page, children }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        title = c.lenient(.title, "")
        part = c.lenient(.part, "")
        page = c.lenient(.page, 0)
        children = c.lenient(.children, [])
    }
}

/* ---- request bodies ---- */

nonisolated struct MarkSeriesRequest: Codable, Sendable { var seriesId: Int }

nonisolated struct WantToReadRequest: Codable, Sendable { var seriesIds: [Int] }

nonisolated struct MarkVolumeRequest: Codable, Sendable { var seriesId: Int; var volumeId: Int }

nonisolated struct MarkChapterRequest: Codable, Sendable { var seriesId: Int; var chapterId: Int }

nonisolated struct MarkMultipleRequest: Codable, Sendable {
    var seriesId: Int
    var volumeIds: [Int] = []
    var chapterIds: [Int] = []
}

nonisolated struct FilterStatement: Codable, Sendable, Hashable {
    var comparison: Int
    var field: Int
    var value: String
}

nonisolated struct SeriesSortOptions: Codable, Sendable, Hashable {
    var sortField: Int
    var isAscending = true
}

nonisolated struct SeriesFilter: Codable, Sendable {
    var id = 0
    var name: String?
    var statements: [FilterStatement] = []
    var combination = FilterCombination.and
    var sortOptions: SeriesSortOptions?
    var limitTo = 0
}

/* ---- enum values (raw ints on the wire) ---- */

nonisolated enum FilterCombination {
    static let or = 0
    static let and = 1
}

nonisolated enum FilterComparison {
    static let equal = 0
    static let greaterThanEqual = 2
    static let contains = 5
    static let matches = 7
}

nonisolated enum SeriesFilterField {
    static let seriesName = 1
    static let publicationStatus = 2
    static let userRating = 5
    static let tags = 6
    static let translators = 8
    static let characters = 9
    static let publisher = 10
    static let editor = 11
    static let coverArtist = 12
    static let letterer = 13
    static let colorist = 14
    static let inker = 15
    static let penciller = 16
    static let writers = 17
    static let genres = 18
    static let libraries = 19
    static let readProgress = 20
}

nonisolated enum SeriesSortField {
    static let sortName = 1
    static let createdDate = 2
    static let lastChapterAdded = 4
    static let releaseYear = 6
    static let readProgress = 7
}

nonisolated struct SearchResultGroupDto: Codable, Sendable {
    var series: [SearchSeriesDto] = []
    var persons: [SearchPersonDto] = []
    var genres: [TagItem] = []
    var tags: [TagItem] = []

    private enum K: String, CodingKey { case series, persons, genres, tags }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        series = c.lenient(.series, [])
        persons = c.lenient(.persons, [])
        genres = c.lenient(.genres, [])
        tags = c.lenient(.tags, [])
    }
}

nonisolated struct SearchSeriesDto: Codable, Sendable, Hashable, Identifiable {
    var seriesId = 0
    var name: String?
    var libraryId = 0
    var libraryName: String?
    var id: Int { seriesId }

    private enum K: String, CodingKey { case seriesId, name, libraryId, libraryName }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        seriesId = c.lenient(.seriesId, 0)
        name = c.lenient(.name)
        libraryId = c.lenient(.libraryId, 0)
        libraryName = c.lenient(.libraryName)
    }
}

nonisolated struct SearchPersonDto: Codable, Sendable, Hashable, Identifiable {
    var id = 0
    var name = ""
    var role = 0

    private enum K: String, CodingKey { case id, name, role }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        id = c.lenient(.id, 0)
        name = c.lenient(.name, "")
        role = c.lenient(.role, 0)
    }
}

nonisolated enum ContentFormat: Int, Sendable {
    case image, archive, unknown, epub, pdf

    init(raw: Int) { self = ContentFormat(rawValue: raw) ?? .unknown }

    var isPaged: Bool { self == .image || self == .archive || self == .unknown }
}

nonisolated enum LibraryKind: Int, Sendable, CaseIterable {
    case manga, comic, book, image, lightNovel, comicVine

    init(raw: Int) { self = LibraryKind(rawValue: raw) ?? .manga }
}

nonisolated struct PagedResult<T: Sendable>: Sendable {
    var items: [T]
    var currentPage: Int
    var totalPages: Int
    var totalItems: Int

    var hasMore: Bool { currentPage < totalPages }
}

extension String {
    nonisolated var nonEmpty: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}
