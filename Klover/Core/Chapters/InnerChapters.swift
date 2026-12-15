import Foundation

// Kavita counts a volume's file as one chapter; the names of the pages inside it often show the real ones (c012_p004.jpg, or a
// folder per chapter). This reads them, the way the Android app does.

private nonisolated let minPages = 3

private nonisolated func rx(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern) }

private nonisolated func firstGroup(_ regex: NSRegularExpression, in text: String) -> String? {
    guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), match.numberOfRanges > 1,
          let range = Range(match.range(at: 1), in: text) else { return nil }
    return String(text[range])
}

private nonisolated enum Names {
    static let ext = rx(#"\.[A-Za-z0-9]{2,5}$"#)
    static let chapter = rx(#"(?i)(?:^|[^a-z])(?:chapter|chap|ch|episode|ep|c)[\s._-]*0*(\d{1,4}(?:\.\d{1,2})?)(?![a-z0-9])"#)
    static let volume = rx(#"(?i)(?:^|[^a-z])(?:volume|vol|v)[\s._-]*0*(\d{1,3})(?![a-z0-9])"#)
    static let pageTail = rx(#"(?i)[\s._-]*(?:pages?|pg|p|img|image|scan)?[\s._-]*\d+$"#)
    static let numberOnly = rx(#"^\d{1,4}(?:\.\d{1,2})?$"#)

    static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool { regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }

    static func base(_ name: String) -> String {
        replace(ext, in: name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_"), with: "").trimmingCharacters(in: .whitespaces)
    }

    // "007" is 7, "000" is 0, ".5" is 0.5
    static func plain(_ number: String) -> String {
        var trimmed = Substring(number)
        while trimmed.first == "0" { trimmed = trimmed.dropFirst() }
        return trimmed.isEmpty || trimmed.hasPrefix(".") ? "0" + trimmed : String(trimmed)
    }
}

nonisolated func detectInnerChapters(_ info: ChapterInfoDto) -> [InnerChapter] {
    guard info.contentFormat.isPaged else { return [] }
    let pages = (info.pageDimensions ?? []).sorted { $0.pageNumber < $1.pageNumber }
    guard pages.count == info.pages else { return [] }
    return detectInnerChapters(fileNames: pages.map { $0.fileName ?? "" })
}

// a changing chapter number (c012_p004) or name part before the page number; plain 001.jpg says nothing
nonisolated func detectInnerChapters(fileNames: [String]) -> [InnerChapter] {
    guard fileNames.count >= minPages * 2 else { return [] }
    let names = fileNames.map(Names.base)
    return fromNumbers(names) ?? fromPrefixes(names) ?? []
}

private nonisolated func fromNumbers(_ names: [String]) -> [InnerChapter]? {
    // "volume|chapter": one file may restart its chapter numbers in each volume
    let numbers: [String?] = names.map { name in
        guard let chapter = firstGroup(Names.chapter, in: name) else { return nil }
        let volume = firstGroup(Names.volume, in: name).map(Names.plain) ?? ""
        return "\(volume)|\(chapter)"
    }
    // most pages must say a chapter, or the matches are a coincidence (a "c" in a name)
    guard Double(numbers.compactMap { $0 }.count) >= Double(names.count) * 0.8, let firstKnown = numbers.compactMap({ $0 }).first else { return nil }
    // pages that say nothing (a cover first, say) belong to the chapter they sit next to
    var carry = firstKnown
    let keys = numbers.map { number -> String in
        if let number { carry = number }
        return carry
    }
    let volumes = Set(keys.map { String($0.split(separator: "|", omittingEmptySubsequences: false)[0]) }.filter { !$0.isEmpty })
    return build(keys) { key in
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        let volume = String(parts[0])
        return (label: nil, number: Names.plain(String(parts[1])), volume: volumes.count > 1 && !volume.isEmpty ? volume : nil)
    }
}

private nonisolated func fromPrefixes(_ names: [String]) -> [InnerChapter]? {
    let trim = CharacterSet(charactersIn: " _-.")
    let prefixes = names.map { Names.replace(Names.pageTail, in: $0, with: "").trimmingCharacters(in: trim) }
    if prefixes.contains(where: \.isEmpty) { return nil }
    guard Set(prefixes).count >= 2 else { return nil }
    // a folder per chapter named by its number alone ("21", "21.5"), maybe inside one shared parent
    if let numbers = numberedFolders(prefixes), let built = build(numbers, { (label: nil, number: Names.plain($0), volume: nil) }) { return built }
    return build(prefixes) { label in
        let number = (firstGroup(Names.chapter, in: label) ?? (Names.matches(Names.numberOnly, label) ? label : nil)).map(Names.plain)
        let words = label.replacingOccurrences(of: "_", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (label: words, number: number, volume: nil)
    }
}

private nonisolated func numberedFolders(_ labels: [String]) -> [String]? {
    let tokens = labels.map { $0.split(separator: "_").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(String.init) }
    guard let first = tokens.first else { return nil }
    var shared = 0
    while shared < first.count, tokens.allSatisfy({ shared < $0.count && $0[shared] == first[shared] }) { shared += 1 }
    let rest = tokens.map { $0.dropFirst(shared).joined(separator: "_") }
    return rest.allSatisfy({ Names.matches(Names.numberOnly, $0) }) ? rest : nil
}

private nonisolated func build(_ labels: [String], _ describe: (String) -> (label: String?, number: String?, volume: String?)) -> [InnerChapter]? {
    var runs: [(start: Int, label: String)] = []
    for i in labels.indices where i == 0 || labels[i] != labels[i - 1] { runs.append((i, labels[i])) }
    // the same label coming back later means the label does not tell chapters apart
    guard Set(runs.map(\.label)).count == runs.count, runs.count >= 2 else { return nil }
    let chapters = runs.enumerated().map { index, run -> InnerChapter in
        let end = index + 1 < runs.count ? runs[index + 1].start : labels.count
        let d = describe(run.label)
        return InnerChapter(start: run.start, endExclusive: end, number: d.number, volume: d.volume, label: d.label, name: nil)
    }
    // mostly tiny chapters means the names were read wrongly; a few short ones are real
    if chapters.filter({ $0.pages < minPages }).count > max(1, chapters.count / 4) { return nil }
    return chapters
}

nonisolated func innerChapter(at page: Int, in chapters: [InnerChapter]) -> InnerChapter? { chapters.first { page >= $0.start && page < $0.endExclusive } }
