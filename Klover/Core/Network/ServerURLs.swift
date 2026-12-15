import Foundation

// Candidate base URLs, most likely first: an explicit scheme is kept, public hosts try https then http, LAN ones the
// other way round.
nonisolated func candidateServerURLs(_ input: String) -> [String] {
    var trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    while trimmed.hasSuffix("/") { trimmed.removeLast() }
    guard !trimmed.isEmpty else { return [] }
    let lower = trimmed.lowercased()
    let withScheme: [String]
    if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
        withScheme = [trimmed]
    } else if isLikelyLocalHost(trimmed) {
        // home servers are usually plain http, public ones https: try the likelier one first (a wrong https guess costs a timeout)
        withScheme = ["http://\(trimmed)", "https://\(trimmed)"]
    } else {
        withScheme = ["https://\(trimmed)", "http://\(trimmed)"]
    }
    return withScheme.compactMap { URL(string: $0) }.map { $0.absoluteString.trimmingTrailingSlashes() }
}

nonisolated func isLikelyLocalHost(_ input: String) -> Bool {
    let host = input.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)[0]
        .split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)[0].lowercased()
    if host.isEmpty { return false }
    if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan") || host.hasSuffix(".home") { return true }
    if !host.contains(".") { return true }
    let octets = host.split(separator: ".").compactMap { Int($0) }
    guard octets.count == 4 else { return false }
    let (a, b) = (octets[0], octets[1])
    return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || a == 127
}

extension String {
    nonisolated func trimmingTrailingSlashes() -> String {
        var s = self
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

// Absolute URLs for image endpoints. The API key is part of the URL, so they load without an Authorization header,
// straight into AsyncImage or an image pipeline.
nonisolated struct ServerURLs: Sendable {
    let session: Session

    func seriesCover(_ seriesId: Int) -> URL? { image("series-cover", "seriesId", seriesId) }
    func volumeCover(_ volumeId: Int) -> URL? { image("volume-cover", "volumeId", volumeId) }
    func chapterCover(_ chapterId: Int) -> URL? { image("chapter-cover", "chapterId", chapterId) }

    func readerPage(chapterId: Int, page: Int) -> URL? {
        URL(string: "\(session.serverUrl)/api/Reader/image?chapterId=\(chapterId)&page=\(page)&apiKey=\(session.apiKey.urlEncoded)")
    }

    func pdf(chapterId: Int) -> URL? {
        URL(string: "\(session.serverUrl)/api/Reader/pdf?chapterId=\(chapterId)&apiKey=\(session.apiKey.urlEncoded)")
    }

    func bookResource(chapterId: Int, file: String) -> URL? {
        URL(string: "\(session.serverUrl)/api/book/\(chapterId)/book-resources?file=\(file.urlEncoded)&apiKey=\(session.apiKey.urlEncoded)")
    }

    private func image(_ endpoint: String, _ idName: String, _ id: Int) -> URL? {
        URL(string: "\(session.serverUrl)/api/Image/\(endpoint)?\(idName)=\(id)&apiKey=\(session.apiKey.urlEncoded)")
    }

    func isSameServer(as url: URL) -> Bool {
        guard let base = URL(string: session.serverUrl) else { return false }
        return url.scheme == base.scheme && url.host == base.host && url.port == base.port
    }
}

extension String {
    nonisolated var urlEncoded: String {
        addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? self
    }
}

extension CharacterSet {
    nonisolated static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}
