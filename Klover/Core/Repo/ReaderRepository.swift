import Foundation

nonisolated struct TocEntry: Sendable, Hashable {
    let title: String
    let page: Int
    let depth: Int
}

nonisolated func flattenToc(_ items: [BookChapterItem], depth: Int = 0) -> [TocEntry] {
    items.flatMap { [TocEntry(title: $0.title, page: $0.page, depth: depth)] + flattenToc($0.children, depth: depth + 1) }
}

nonisolated struct ReaderRepository: Sendable {
    let client: KavitaClient

    func chapterInfo(_ chapterId: Int) async throws -> ChapterInfoDto {
        try await client.get("api/Reader/chapter-info", ["chapterId": String(chapterId), "includeDimensions": "true"])
    }

    // the genres, tags and language Kavita has for the series; nil when it cannot be asked
    func seriesMetadata(_ seriesId: Int) async -> SeriesMetadataDto? {
        try? await client.get("api/Series/metadata", ["seriesId": String(seriesId)])
    }

    func progress(_ chapterId: Int) async -> ProgressDto? {
        try? await client.get("api/Reader/get-progress", ["chapterId": String(chapterId)])
    }

    // scrollId is the place inside an EPUB section (bookScrollId); without one the server forgets the place it had
    func saveProgress(_ progress: ProgressDto) async throws {
        _ = try await client.post("api/Reader/progress", progress)
    }

    func bookPage(chapterId: Int, page: Int) async throws -> String {
        let reply = try await client.raw(
            "api/Book/\(chapterId)/book-page", ["page": String(page)], accept: "text/html, text/plain, */*",
        )
        let text = String(decoding: reply.data, as: UTF8.self)
        // ASP.NET may JSON-encode a string result depending on content negotiation; undo that if it did
        if text.count >= 2, text.first == "\"", text.last == "\"",
           let decoded = try? KavitaJSON.decoder.decode(String.self, from: reply.data) {
            return decoded
        }
        return text
    }

    func bookChapters(_ chapterId: Int) async throws -> [BookChapterItem] {
        try await client.get("api/Book/\(chapterId)/chapters")
    }

    func bookToc(_ chapterId: Int) async throws -> [TocEntry] { flattenToc(try await bookChapters(chapterId)) }

    // neighbouring chapter ids; nil when there is none (Kavita answers -1)
    func nextChapter(_ info: ChapterInfoDto, from chapterId: Int) async -> Int? {
        await neighbour("api/Reader/next-chapter", info, chapterId)
    }

    func previousChapter(_ info: ChapterInfoDto, from chapterId: Int) async -> Int? {
        await neighbour("api/Reader/prev-chapter", info, chapterId)
    }

    private func neighbour(_ path: String, _ info: ChapterInfoDto, _ chapterId: Int) async -> Int? {
        let id: Int? = try? await client.get(path, [
            "seriesId": String(info.seriesId), "volumeId": String(info.volumeId), "currentChapterId": String(chapterId),
        ])
        return id.flatMap { $0 > 0 ? $0 : nil }
    }
}
