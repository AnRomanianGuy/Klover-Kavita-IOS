import Foundation

private nonisolated let wordAndNumber = try! NSRegularExpression(pattern: #"^(?:volume|vol|chapter|chap|ch|v|c)\.?\s*(\d.*)$"#, options: [.caseInsensitive])

// "Volume 3" from a label and a value; a name that already starts with the label ("Vol. 3", "v03") isn't doubled
nonisolated func numberedTitle(_ label: String, _ value: String?) -> String {
    let v = (value ?? "").trimmingCharacters(in: .whitespaces)
    let word = label.trimmingCharacters(in: .whitespaces)
    if v.isEmpty { return word }
    // whole word only: "Volumes of Dusk" is a name, not "Volume" plus an s
    if !word.isEmpty, v.lowercased().hasPrefix(word.lowercased()) {
        let next = v.dropFirst(word.count).first
        if next == nil || !(next!.isLetter) { return word + v.dropFirst(word.count) }
    }
    let range = NSRange(v.startIndex..., in: v)
    if let m = wordAndNumber.firstMatch(in: v, range: range), m.range == range, let r = Range(m.range(at: 1), in: v) {
        return "\(word) \(v[r])".trimmingCharacters(in: .whitespaces)
    }
    return "\(word) \(v)".trimmingCharacters(in: .whitespaces)
}
