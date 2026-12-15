import Foundation

nonisolated enum PageLayout: Sendable { case leftToRight, rightToLeft, webtoon }

// What a series is, from what Kavita says about it and what its pages look like. nil means there is no evidence,
// so the library's own default stays.
nonisolated struct ContentGuess: Sendable {
    var rightToLeft: Bool?
    var webtoon = false
}

private nonisolated let verticalPhrases = ["webtoon", "long strip", "longstrip", "vertical scroll"]
private nonisolated let rightToLeftPhrases = ["right to left", "rtl"]
private nonisolated let leftToRightPhrases = ["left to right", "ltr"]
// read right to left only when it is Japanese made; Korean and Chinese comics and western ones go left to right
private nonisolated let leftToRightWords = ["manhwa", "manhua", "western"]
private nonisolated let leftToRightLanguages = ["ko", "zh"]
// a page this much taller than it is wide belongs to a strip, not to a printed page
private nonisolated let stripRatio = 2.0
private nonisolated let stripShare = 0.6

private nonisolated func normal(_ tag: String) -> String {
    tag.lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        .trimmingCharacters(in: .whitespaces)
}

private nonisolated func words(_ tag: String) -> [String] {
    normal(tag).split(whereSeparator: { !($0 >= "a" && $0 <= "z") }).map(String.init)
}

private nonisolated func mention(_ labels: [String], _ phrases: [String]) -> Bool {
    labels.contains { tag in
        let text = normal(tag)
        return phrases.contains { $0.contains(" ") ? text.contains($0) : words(tag).contains($0) }
    }
}

nonisolated func tallPages(_ pages: [FileDimensionDto]?) -> Bool {
    let sized = (pages ?? []).filter { $0.width > 0 && $0.height > 0 }
    guard sized.count >= 2 else { return false }
    return Double(sized.filter { Double($0.height) >= stripRatio * Double($0.width) }.count) >= stripShare * Double(sized.count)
}

nonisolated func detectContent(
    libraryType: Int?, pages: [FileDimensionDto]?, genres: [String], tags: [String], language: String?,
) -> ContentGuess {
    if let libraryType, [LibraryKind.book, .lightNovel].contains(LibraryKind(raw: libraryType)) { return ContentGuess() }
    let labels = genres + tags
    let vertical = mention(labels, verticalPhrases) || tallPages(pages)
    let lang = (language ?? "").lowercased()
    let rtl: Bool?
    if mention(labels, rightToLeftPhrases) { rtl = true }
    else if mention(labels, leftToRightPhrases) { rtl = false }
    else if vertical { rtl = false }
    else if lang.hasPrefix("ja") { rtl = true }
    else if leftToRightLanguages.contains(where: lang.hasPrefix) { rtl = false }
    else if mention(labels, leftToRightWords) { rtl = false }
    else if mention(labels, ["manga"]) { rtl = true }
    else { rtl = nil }
    return ContentGuess(rightToLeft: rtl, webtoon: vertical)
}

// Kavita stores pages read, so the last visible index 5 saves as 6.
nonisolated func pagesRead(lastVisibleIndex: Int, pageCount: Int) -> Int {
    min(max(lastVisibleIndex + 1, 0), max(pageCount, 0))
}

// A finished chapter reopens at the first page, any other at the page last seen.
nonisolated func resumeIndex(savedPagesRead: Int, pageCount: Int) -> Int {
    pageCount <= 0 || savedPagesRead >= pageCount ? 0 : max(savedPagesRead - 1, 0)
}
