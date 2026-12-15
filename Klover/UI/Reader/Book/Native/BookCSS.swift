import UIKit

// The part of CSS a book needs for reading: selectors by tag, class, id and attribute with descendant and child combinators,
// and the properties that change how text looks (not where boxes go on a canvas).
nonisolated struct CSSDecl { var name: String; var value: String; var important: Bool }

nonisolated struct SimpleSelector {
    var tag: String?
    var id: String?
    var classes: [String] = []
    var attrs: [(name: String, op: String, value: String)] = []
    var firstChild = false
    var lastChild = false

    func matches(_ n: HNode) -> Bool {
        if let tag, tag != n.tag { return false }
        if let id, n.id != id { return false }
        if !classes.isEmpty { let c = n.classes; for k in classes where !c.contains(k) { return false } }
        for a in attrs {
            guard let v = n.attrs[a.name] else { return false }
            switch a.op {
            case "=": if v != a.value { return false }
            case "~=": if !v.split(separator: " ").contains(Substring(a.value)) { return false }
            case "^=": if !v.hasPrefix(a.value) { return false }
            case "$=": if !v.hasSuffix(a.value) { return false }
            case "*=": if !v.contains(a.value) { return false }
            case "|=": if v != a.value && !v.hasPrefix(a.value + "-") { return false }
            default: break
            }
        }
        if firstChild || lastChild, let p = n.parent {
            let el = p.elementChildren
            if firstChild, el.first !== n { return false }
            if lastChild, el.last !== n { return false }
        }
        return true
    }
}

nonisolated struct CSSRule {
    var parts: [(comb: Character, sel: SimpleSelector)]   // left to right; comb is how it relates to the one before: " " or ">" or "+"
    var decls: [CSSDecl]
    var specificity: Int
    var order: Int
    // "before", "after" or "first-letter" when the rule is for generated text and not for the element itself
    var pseudo: String?

    func matches(_ n: HNode) -> Bool { match(parts.count - 1, n) }

    private func match(_ index: Int, _ n: HNode) -> Bool {
        guard parts[index].sel.matches(n) else { return false }
        if index == 0 { return true }
        switch parts[index].comb {
        case ">": if let p = n.parent, !p.tag.hasPrefix("#") { return match(index - 1, p) }; return false
        case "+":
            guard let p = n.parent, let at = p.children.firstIndex(where: { $0 === n }) else { return false }
            var k = at - 1
            while k >= 0, p.children[k].isText { k -= 1 }
            return k >= 0 && match(index - 1, p.children[k])
        default:
            var p = n.parent
            while let q = p, !q.tag.hasPrefix("#") { if match(index - 1, q) { return true }; p = q.parent }
            return false
        }
    }
}

nonisolated struct StyleSheet {
    private(set) var rules: [CSSRule] = []
    private var byTag: [String: [Int]] = [:]
    private var byClass: [String: [Int]] = [:]
    private var byId: [String: [Int]] = [:]
    private var universal: [Int] = []

    init(css: [String]) { for text in css { add(text) } }

    private mutating func add(_ raw: String) {
        let text = Self.stripComments(raw)
        var i = text.startIndex
        while i < text.endIndex {
            guard let open = text[i...].firstIndex(of: "{") else { break }
            let head = text[i..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            // the matching close, counting nested braces
            var depth = 1
            var j = text.index(after: open)
            while j < text.endIndex, depth > 0 { if text[j] == "{" { depth += 1 } else if text[j] == "}" { depth -= 1 }; j = text.index(after: j) }
            let body = String(text[text.index(after: open)..<text.index(before: j)])
            i = j
            if head.hasPrefix("@") {
                // media queries and such are taken at their word only when they are for screens
                if head.hasPrefix("@media"), !head.contains("print"), !head.contains("speech") { add(body) }
                continue
            }
            let decls = Self.declarations(body)
            for selectorText in head.split(separator: ",") {
                guard let parsed = Self.parseSelector(String(selectorText)) else { continue }
                let rule = CSSRule(parts: parsed.parts, decls: decls, specificity: parsed.specificity, order: rules.count, pseudo: parsed.pseudo)
                let index = rules.count
                rules.append(rule)
                let last = parsed.parts[parsed.parts.count - 1].sel
                if let id = last.id { byId[id, default: []].append(index) }
                else if let c = last.classes.first { byClass[c, default: []].append(index) }
                else if let t = last.tag { byTag[t, default: []].append(index) }
                else { universal.append(index) }
            }
        }
    }

    // what the sheets say about an element, weakest first so the last wins
    func declarations(for n: HNode, pseudo: String? = nil) -> [CSSDecl] {
        var hits = Set<Int>(universal)
        if let l = byTag[n.tag] { hits.formUnion(l) }
        for c in n.classes { if let l = byClass[c] { hits.formUnion(l) } }
        if let id = n.id, let l = byId[id] { hits.formUnion(l) }
        let matched = hits.map { rules[$0] }.filter { $0.pseudo == pseudo && $0.matches(n) }.sorted { ($0.specificity, $0.order) < ($1.specificity, $1.order) }
        return matched.flatMap(\.decls)
    }

    // whether any rule is for generated text, so the common book does not pay for looking
    var hasPseudo: Bool { rules.contains { $0.pseudo != nil } }

    static func declarations(_ body: String) -> [CSSDecl] {
        var out: [CSSDecl] = []
        for piece in splitDeclarations(body) {
            guard let colon = piece.firstIndex(of: ":") else { continue }
            let name = piece[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            var value = piece[piece.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            var important = false
            if let r = value.range(of: "!important", options: .caseInsensitive) { value = String(value[..<r.lowerBound]).trimmingCharacters(in: .whitespaces); important = true }
            if !name.isEmpty { out.append(CSSDecl(name: name, value: value, important: important)) }
        }
        return out
    }

    // a ';' inside parentheses or quotes (a url) is not the end of a declaration
    private static func splitDeclarations(_ s: String) -> [String] {
        var parts: [String] = [], current = "", depth = 0, quote: Character?
        for c in s {
            if let q = quote { current.append(c); if c == q { quote = nil }; continue }
            if c == "\"" || c == "'" { quote = c; current.append(c); continue }
            if c == "(" { depth += 1 } else if c == ")" { depth = max(depth - 1, 0) }
            if c == ";", depth == 0 { parts.append(current); current = "" } else { current.append(c) }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(current) }
        return parts
    }

    private static func stripComments(_ s: String) -> String {
        guard s.contains("/*") else { return s }
        var out = "", i = s.startIndex
        while i < s.endIndex {
            if s[i...].hasPrefix("/*") {
                if let end = s[i...].range(of: "*/") { i = end.upperBound } else { break }
            } else { out.append(s[i]); i = s.index(after: i) }
        }
        return out
    }

    private static func parseSelector(_ text: String) -> (parts: [(comb: Character, sel: SimpleSelector)], specificity: Int, pseudo: String?)? {
        let s = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !s.isEmpty else { return nil }
        var pseudo: String?
        var parts: [(comb: Character, sel: SimpleSelector)] = []
        var comb: Character = " "
        var current = SimpleSelector()
        var any = false
        var spec = 0
        var i = 0
        func flush() { if any { parts.append((comb, current)); current = SimpleSelector(); any = false; comb = " " } }
        func ident() -> String {
            var r = ""
            while i < s.count, s[i].isLetter || s[i].isNumber || s[i] == "-" || s[i] == "_" { r.append(s[i]); i += 1 }
            return r
        }
        while i < s.count {
            let c = s[i]
            switch c {
            case " ", "\n", "\t":
                flush()
                while i < s.count, s[i] == " " || s[i] == "\n" || s[i] == "\t" { i += 1 }
            case ">", "+", "~":
                flush(); comb = c == "~" ? " " : c; i += 1
                while i < s.count, s[i] == " " { i += 1 }
            case "*": any = true; i += 1
            case ".": i += 1; current.classes.append(ident()); spec += 10; any = true
            case "#": i += 1; current.id = ident(); spec += 100; any = true
            case "[":
                var j = i + 1; var inner = ""
                while j < s.count, s[j] != "]" { inner.append(s[j]); j += 1 }
                i = min(j + 1, s.count)
                let ops = ["~=", "^=", "$=", "*=", "|=", "="]
                if let op = ops.first(where: { inner.contains($0) }), let r = inner.range(of: op) {
                    let name = inner[..<r.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = inner[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    current.attrs.append((name, op, value))
                } else { current.attrs.append((inner.trimmingCharacters(in: .whitespaces).lowercased(), "", "")) }
                spec += 10; any = true
            case ":":
                var j = i + 1
                let double = j < s.count && s[j] == ":"
                if double { j += 1 }
                var name = ""
                while j < s.count, s[j].isLetter || s[j] == "-" { name.append(s[j]); j += 1 }
                if j < s.count, s[j] == "(" { return nil }
                i = j
                // text a rule generates: before and after, and the first letter. Others (marker, selection) draw nothing here
                if ["before", "after", "first-letter"].contains(name) { pseudo = name; spec += 1; any = true; continue }
                if double { return nil }
                switch name {
                case "first-child": current.firstChild = true; spec += 10
                case "last-child": current.lastChild = true; spec += 10
                case "link", "visited", "root": break
                default: return nil
                }
                any = true
            default:
                guard c.isLetter else { return nil }
                current.tag = ident().lowercased(); spec += 1; any = true
            }
        }
        flush()
        if parts.isEmpty { return nil }
        return (parts: parts, specificity: spec, pseudo: pseudo)
    }
}

// MARK: values

nonisolated enum CSSValue {
    // a length in points; em is the size of the font it is written for, root the base size
    static func length(_ raw: String, em: CGFloat, root: CGFloat, percentOf: CGFloat? = nil) -> CGFloat? {
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if v == "0" { return 0 }
        func number(_ suffix: String) -> CGFloat? { v.hasSuffix(suffix) ? Double(v.dropLast(suffix.count)).map { CGFloat($0) } : nil }
        if let x = number("rem") { return x * root }
        if let x = number("em") { return x * em }
        if let x = number("ex") { return x * em * 0.5 }
        if let x = number("px") { return x }
        if let x = number("pt") { return x * 4 / 3 }
        if let x = number("%") { return x / 100 * (percentOf ?? em) }
        if let x = number("vw") { return x }
        return nil
    }

    static func fontSize(_ raw: String, parent: CGFloat, root: CGFloat) -> CGFloat? {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "xx-small": return root * 0.6
        case "x-small": return root * 0.75
        case "small": return root * 0.89
        case "medium": return root
        case "large": return root * 1.2
        case "x-large": return root * 1.5
        case "xx-large": return root * 2
        case "smaller": return parent / 1.2
        case "larger": return parent * 1.2
        default: return length(raw, em: parent, root: root, percentOf: parent)
        }
    }

    static func color(_ raw: String) -> UIColor? {
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if v.hasPrefix("#") {
            var h = String(v.dropFirst())
            if h.count == 3 || h.count == 4 { h = h.map { "\($0)\($0)" }.joined() }
            guard let n = UInt64(h, radix: 16) else { return nil }
            if h.count == 6 { return UIColor(red: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1) }
            if h.count == 8 { return UIColor(red: CGFloat((n >> 24) & 255) / 255, green: CGFloat((n >> 16) & 255) / 255, blue: CGFloat((n >> 8) & 255) / 255, alpha: CGFloat(n & 255) / 255) }
            return nil
        }
        if v.hasPrefix("rgb") {
            let nums = v.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }.split(whereSeparator: { ", /".contains($0) }).compactMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "%"))) }
            guard nums.count >= 3 else { return nil }
            return UIColor(red: nums[0] / 255, green: nums[1] / 255, blue: nums[2] / 255, alpha: nums.count > 3 ? nums[3] : 1)
        }
        switch v {
        case "black": return .black
        case "white": return .white
        case "red": return UIColor(red: 1, green: 0, blue: 0, alpha: 1)
        case "gray", "grey": return UIColor(white: 0.5, alpha: 1)
        case "silver": return UIColor(white: 0.75, alpha: 1)
        case "blue": return UIColor(red: 0, green: 0, blue: 1, alpha: 1)
        case "green": return UIColor(red: 0, green: 0.5, blue: 0, alpha: 1)
        case "maroon": return UIColor(red: 0.5, green: 0, blue: 0, alpha: 1)
        case "navy": return UIColor(red: 0, green: 0, blue: 0.5, alpha: 1)
        case "purple": return UIColor(red: 0.5, green: 0, blue: 0.5, alpha: 1)
        case "brown": return UIColor(red: 0.65, green: 0.16, blue: 0.16, alpha: 1)
        case "orange": return UIColor(red: 1, green: 0.65, blue: 0, alpha: 1)
        default: return nil
        }
    }
}
