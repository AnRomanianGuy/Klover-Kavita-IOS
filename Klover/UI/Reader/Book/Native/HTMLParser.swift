import Foundation

// A small, forgiving HTML reader: books are XHTML that is usually well formed and sometimes not. It builds the tree the
// section is laid out from. Scripts never run; style sheets are kept as text for the CSS reader.
nonisolated final class HNode {
    let tag: String               // lowercased; "" for text
    var attrs: [String: String]
    var children: [HNode] = []
    var text = ""
    weak var parent: HNode?
    var sameTagIndex = 1          // 1-based among the parent's children of this tag, for the places Kavita keeps

    init(tag: String, attrs: [String: String] = [:]) { self.tag = tag; self.attrs = attrs }
    init(text: String) { tag = ""; attrs = [:]; self.text = text }

    var isText: Bool { tag.isEmpty }
    var id: String? { attrs["id"] }
    var classes: [String] { attrs["class"].map { $0.split(whereSeparator: \.isWhitespace).map(String.init) } ?? [] }
    var elementChildren: [HNode] { children.filter { !$0.isText } }

    // everything written inside, as plain text
    var plainText: String { isText ? text : children.map(\.plainText).joined() }
}

nonisolated enum HTMLParser {
    static let voids: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr", "image", "stop", "path", "rect", "circle"]
    private static let blockTags: Set<String> = ["p", "div", "ul", "ol", "li", "table", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "hr", "section", "article", "aside", "figure", "figcaption", "header", "footer", "nav", "dl", "dt", "dd", "tr", "form", "fieldset", "address", "main"]

    static func parse(_ html: String) -> HNode {
        let root = HNode(tag: "#root")
        var stack = [root]
        let s = Array(html.unicodeScalars)
        let n = s.count
        var i = 0
        var buffer = String.UnicodeScalarView()

        func flushText() {
            guard !buffer.isEmpty else { return }
            let node = HNode(text: decode(String(buffer)))
            node.parent = stack.last
            stack.last?.children.append(node)
            buffer = String.UnicodeScalarView()
        }

        func open(_ node: HNode) {
            guard let top = stack.last else { return }
            node.parent = top
            node.sameTagIndex = top.children.filter { $0.tag == node.tag }.count + 1
            top.children.append(node)
        }

        func closeImplied(for tag: String) {
            func pop(to names: Set<String>, stopAt barriers: Set<String>) {
                var j = stack.count - 1
                while j > 0 {
                    if names.contains(stack[j].tag) { stack.removeSubrange(j...); return }
                    if barriers.contains(stack[j].tag) { return }
                    j -= 1
                }
            }
            if blockTags.contains(tag), stack.last?.tag == "p" { stack.removeLast() }
            switch tag {
            case "li": pop(to: ["li"], stopAt: ["ul", "ol"])
            case "dt", "dd": pop(to: ["dt", "dd"], stopAt: ["dl"])
            case "td", "th": pop(to: ["td", "th"], stopAt: ["tr", "table"])
            case "tr": pop(to: ["tr"], stopAt: ["table"])
            default: break
            }
        }

        func isNameStart(_ c: Unicode.Scalar) -> Bool { (c.value >= 65 && c.value <= 90) || (c.value >= 97 && c.value <= 122) }
        func isSpace(_ c: Unicode.Scalar) -> Bool { c == " " || c == "\n" || c == "\t" || c == "\r" || c == "\u{0C}" }

        while i < n {
            let c = s[i]
            guard c == "<", i + 1 < n else { buffer.append(c); i += 1; continue }
            let next = s[i + 1]
            if next == "!" || next == "?" {
                // comment, doctype, CDATA, processing instruction
                if i + 3 < n, s[i + 2] == "-", s[i + 3] == "-" {
                    var j = i + 4
                    while j + 2 < n, !(s[j] == "-" && s[j + 1] == "-" && s[j + 2] == ">") { j += 1 }
                    i = min(j + 3, n)
                } else if i + 8 < n, String(String.UnicodeScalarView(s[(i + 2)..<(i + 9)])) == "[CDATA[" {
                    var j = i + 9
                    while j + 2 < n, !(s[j] == "]" && s[j + 1] == "]" && s[j + 2] == ">") { buffer.append(s[j]); j += 1 }
                    i = min(j + 3, n)
                } else {
                    var j = i + 2
                    while j < n, s[j] != ">" { j += 1 }
                    i = min(j + 1, n)
                }
                continue
            }
            if next == "/" {
                var j = i + 2
                var name = String.UnicodeScalarView()
                while j < n, s[j] != ">", !isSpace(s[j]) { name.append(s[j]); j += 1 }
                while j < n, s[j] != ">" { j += 1 }
                i = min(j + 1, n)
                guard !name.isEmpty else { continue }
                flushText()
                let tag = String(name).lowercased()
                if let at = stack.lastIndex(where: { $0.tag == tag }), at > 0 { stack.removeSubrange(at...) }
                continue
            }
            guard isNameStart(next) else { buffer.append(c); i += 1; continue }

            // an opening tag
            var j = i + 1
            var name = String.UnicodeScalarView()
            while j < n, !isSpace(s[j]), s[j] != ">", s[j] != "/" { name.append(s[j]); j += 1 }
            var attrs: [String: String] = [:]
            var selfClosing = false
            while j < n {
                while j < n, isSpace(s[j]) { j += 1 }
                if j >= n { break }
                if s[j] == ">" { j += 1; break }
                if s[j] == "/" { if j + 1 < n, s[j + 1] == ">" { selfClosing = true; j += 2; break }; j += 1; continue }
                var key = String.UnicodeScalarView()
                while j < n, !isSpace(s[j]), s[j] != "=", s[j] != ">", s[j] != "/" { key.append(s[j]); j += 1 }
                while j < n, isSpace(s[j]) { j += 1 }
                var value = String.UnicodeScalarView()
                if j < n, s[j] == "=" {
                    j += 1
                    while j < n, isSpace(s[j]) { j += 1 }
                    if j < n, s[j] == "\"" || s[j] == "'" {
                        let q = s[j]; j += 1
                        while j < n, s[j] != q { value.append(s[j]); j += 1 }
                        j += 1
                    } else {
                        while j < n, !isSpace(s[j]), s[j] != ">" { value.append(s[j]); j += 1 }
                    }
                }
                if !key.isEmpty { attrs[String(key).lowercased()] = decode(String(value)) }
            }
            i = j
            flushText()
            let tag = String(name).lowercased()
            closeImplied(for: tag)
            let node = HNode(tag: tag, attrs: attrs)
            open(node)
            if tag == "script" || tag == "style" {
                // raw text up to the closing tag
                var raw = String.UnicodeScalarView()
                let close = Array("</\(tag)".unicodeScalars)
                while i < n {
                    if s[i] == "<", i + close.count <= n, (0..<close.count).allSatisfy({ Character(s[i + $0]).lowercased() == Character(close[$0]).lowercased() }) { break }
                    raw.append(s[i]); i += 1
                }
                while i < n, s[i] != ">" { i += 1 }
                i = min(i + 1, n)
                if tag == "style" { let t = HNode(text: String(raw)); t.parent = node; node.children.append(t) }
                continue
            }
            if !(selfClosing || voids.contains(tag)) { stack.append(node) }
        }
        flushText()
        return root
    }

    // MARK: entities

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}",
        "hellip": "…", "mdash": "—", "ndash": "–", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "sbquo": "‚", "bdquo": "„",
        "laquo": "«", "raquo": "»", "copy": "©", "reg": "®", "trade": "™", "deg": "°", "plusmn": "±", "times": "×", "divide": "÷",
        "middot": "·", "bull": "•", "sect": "§", "para": "¶", "dagger": "†", "Dagger": "‡", "prime": "′", "Prime": "″", "euro": "€",
        "pound": "£", "yen": "¥", "cent": "¢", "frac12": "½", "frac14": "¼", "frac34": "¾", "sup1": "¹", "sup2": "²", "sup3": "³",
        "shy": "\u{00AD}", "zwj": "\u{200D}", "zwnj": "\u{200C}", "lrm": "\u{200E}", "rlm": "\u{200F}", "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓",
        "agrave": "à", "aacute": "á", "acirc": "â", "atilde": "ã", "auml": "ä", "aring": "å", "aelig": "æ", "ccedil": "ç", "egrave": "è", "eacute": "é",
        "ecirc": "ê", "euml": "ë", "igrave": "ì", "iacute": "í", "icirc": "î", "iuml": "ï", "ntilde": "ñ", "ograve": "ò", "oacute": "ó", "ocirc": "ô",
        "otilde": "õ", "ouml": "ö", "oslash": "ø", "ugrave": "ù", "uacute": "ú", "ucirc": "û", "uuml": "ü", "yacute": "ý", "szlig": "ß",
        "Agrave": "À", "Aacute": "Á", "Acirc": "Â", "Atilde": "Ã", "Auml": "Ä", "Aring": "Å", "AElig": "Æ", "Ccedil": "Ç", "Egrave": "È", "Eacute": "É",
        "Ecirc": "Ê", "Euml": "Ë", "Igrave": "Ì", "Iacute": "Í", "Icirc": "Î", "Iuml": "Ï", "Ntilde": "Ñ", "Ograve": "Ò", "Oacute": "Ó", "Ocirc": "Ô",
        "Otilde": "Õ", "Ouml": "Ö", "Oslash": "Ø", "Ugrave": "Ù", "Uacute": "Ú", "Ucirc": "Û", "Uuml": "Ü",
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "pi": "π", "mu": "μ", "omega": "ω", "infin": "∞", "ne": "≠", "le": "≤", "ge": "≥",
    ]

    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = String.UnicodeScalarView()
        let u = Array(s.unicodeScalars)
        var i = 0
        while i < u.count {
            if u[i] == "&", let semi = u[(i + 1)..<min(i + 12, u.count)].firstIndex(of: ";") {
                let body = String(String.UnicodeScalarView(u[(i + 1)..<semi]))
                var replacement: String?
                if body.hasPrefix("#x") || body.hasPrefix("#X") { replacement = UInt32(body.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) } }
                else if body.hasPrefix("#") { replacement = UInt32(body.dropFirst(), radix: 10).flatMap(Unicode.Scalar.init).map { String($0) } }
                else { replacement = named[body] }
                if let replacement { out.append(contentsOf: replacement.unicodeScalars); i = semi + 1; continue }
            }
            out.append(u[i]); i += 1
        }
        return String(out)
    }
}
