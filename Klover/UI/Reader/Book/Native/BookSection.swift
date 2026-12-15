import UIKit
import CoreText

nonisolated struct LinkInfo {
    var page: Int?
    var anchor: String?
    var url: String?
    var noteref = false
}

// A section turned into text that can be laid out: one attributed string, and the places in it that the reader needs.
// Offsets the rest of the app uses ("plain" offsets) count the text without the soft hyphens put in to break long words.
nonisolated final class BookSection: @unchecked Sendable {
    let attributed: NSAttributedString
    let text: String
    let nsText: NSString
    let shy: [Int]                              // where the soft hyphens are, in the laid-out string
    let links: [LinkInfo]
    let anchors: [String: Range<Int>]           // by plain offsets
    let breakpoints: [(offset: Int, path: String)]
    let pathOffsets: [String: Int]
    let imageSources: [String]                  // every picture in the section, in order
    let breaks: [Int]                           // where the book asks for a new page, in the laid-out string
    let shifted: Bool                           // whether a run is raised or lowered (superscripts and subscripts)
    let hasFloats: Bool                         // whether the text flows round a picture or a big first letter
    let vertical: Bool                          // laid out in columns from the right: a horizontal page turned a quarter turn
    let english: VerticalEnglish

    init(attributed: NSAttributedString, shy: [Int], links: [LinkInfo], anchors: [String: Range<Int>], breakpoints: [(offset: Int, path: String)],
         pathOffsets: [String: Int], imageSources: [String], breaks: [Int] = [], vertical: Bool = false, english: VerticalEnglish = .letters) {
        self.attributed = attributed
        self.breaks = breaks
        self.vertical = vertical
        self.english = english
        shifted = FrameDraw.hasRise(attributed)
        var floating = false
        attributed.enumerateAttribute(.klAttachment, in: NSRange(location: 0, length: attributed.length), options: []) { v, _, stop in
            if let att = v as? BookAttachment, att.float != nil { floating = true; stop.pointee = true }
        }
        hasFloats = floating
        self.shy = shy
        self.links = links
        self.anchors = anchors
        self.breakpoints = breakpoints
        self.pathOffsets = pathOffsets
        self.imageSources = imageSources
        let laid = attributed.string as NSString
        if shy.isEmpty { nsText = laid } else {
            var out = [unichar](repeating: 0, count: laid.length - shy.count)
            var o = 0, k = 0
            for i in 0..<laid.length {
                if k < shy.count, shy[k] == i { k += 1; continue }
                out[o] = laid.character(at: i); o += 1
            }
            nsText = NSString(characters: out, length: out.count)
        }
        text = nsText as String
    }

    var length: Int { nsText.length }

    // the soft hyphens before a place in the laid-out string
    func plain(fromLayout i: Int) -> Int {
        var lo = 0, hi = shy.count
        while lo < hi { let mid = (lo + hi) / 2; if shy[mid] < i { lo = mid + 1 } else { hi = mid } }
        return i - lo
    }

    func layout(fromPlain o: Int) -> Int {
        var i = o
        for p in shy { if p <= i { i += 1 } else { break } }
        return i
    }

    // the place in Kavita's form for the text at an offset
    func scrollId(at offset: Int) -> String? {
        var lo = 0, hi = breakpoints.count - 1, found: Int?
        while lo <= hi { let mid = (lo + hi) / 2; if breakpoints[mid].offset <= offset { found = mid; lo = mid + 1 } else { hi = mid - 1 } }
        return found.map { breakpoints[$0].path }
    }

    func offset(ofScrollId path: String) -> Int? {
        if let o = pathOffsets[path] { return o }
        if path.hasPrefix("id(\""), let end = path.dropFirst(4).firstIndex(of: "\""), let a = anchors[String(path.dropFirst(4)[..<end])] { return a.lowerBound }
        if path.hasPrefix("//*[@id=\""), let end = path.dropFirst(9).firstIndex(of: "\""), let a = anchors[String(path.dropFirst(9)[..<end])] { return a.lowerBound }
        return nil
    }

    // the paragraph round an offset: a footnote's text when the note is only an anchor
    func paragraph(around offset: Int) -> Range<Int> {
        var a = min(max(offset, 0), length), b = a
        while a > 0, nsText.character(at: a - 1) != 10 { a -= 1 }
        while b < length, nsText.character(at: b) != 10 { b += 1 }
        return a..<b
    }
}

// MARK: building

nonisolated final class SectionBuilder {
    private enum Display { case none, inline, block, listItem, row, table }

    private struct Style {
        var size: CGFloat
        var weight: Int
        var italic = false, mono = false, smallCaps = false
        var color: UIColor?
        var underline = false, strike = false
        var upper = false, lower = false, capital = false
        var letterSpacing: CGFloat?
        var preLine = false
        var listType: String?
        var cssWidth: String?, cssHeight: String?, float: String?    // not inherited
        var sup = 0
        var align: CTTextAlignment?
        var indent: CGFloat?
        var rtl = false
        var pre = false
        var link: Int?
    }

    private struct Box { var top: CGFloat = 0, bottom: CGFloat = 0, left: CGFloat = 0, right: CGFloat = 0; var display = Display.inline; var breakBefore = false, breakAfter = false }

    private struct Ctx {
        var align: CTTextAlignment?
        var indent: CGFloat?
        var rtl = false
        var left: CGFloat = 0, right: CGFloat = 0
        var hanging: CGFloat = 0
        var tabs: [CGFloat] = []
        var size: CGFloat
        var center = false
        var plainLine = false        // lines at their natural height: pictures
    }

    private struct PStyle { var ctx: Ctx; var spacing: CGFloat }

    private let typo: BookTypography
    private let sheet: StyleSheet
    private let imageSizes: [String: CGSize]
    private let contentWidth: CGFloat
    private let contentHeight: CGFloat
    private let hyphenation: CFLocale?

    private let out = NSMutableAttributedString()
    private var shyPositions: [Int] = []
    private var links: [LinkInfo] = []
    private var anchors: [String: Range<Int>] = [:]
    private var anchorStarts: [String: Int] = [:]
    private var breakpoints: [(offset: Int, path: String)] = []
    private var pathOffsets: [String: Int] = [:]
    private var imageSources: [String] = []
    private var blockPaths: [(path: String, set: Bool)] = []
    private var lastBreakPath = ""
    private var pageBreaks: [Int] = []
    // pictures the text is to flow round, which stand at the start of the next paragraph
    private var pendingFloats: [BookAttachment] = []
    private var firstLetter: [CSSDecl]?

    private var blocks: [Ctx] = []
    private var paraStart: Int?
    private var paraCtx: Ctx?
    private var pendingSpace = false
    private var atStart = true
    private var marker: String?
    private var carry: CGFloat = 0
    private var pendingTop: CGFloat = 0
    private var last: (range: NSRange, style: PStyle)?

    private var base: HNode?
    private var rootStyle: Style
    private var vertical = false

    static func build(html: String, typography: BookTypography, imageSizes: [String: CGSize]) -> BookSection {
        let parsed = HTMLParser.parse(html)
        // Books are written against Kavita's page, whose content sits inside a ".reading-section": the style sheets say so. The same
        // wrapper is put round the content here, leaving no mark in the places kept for the book
        let wrapper = HNode(tag: "div", attrs: ["class": "reading-section", "data-kl": "wrap"])
        wrapper.children = parsed.children
        for child in wrapper.children { child.parent = wrapper }
        let root = HNode(tag: "#root")
        wrapper.parent = root
        root.children = [wrapper]
        var css: [String] = []
        func gather(_ n: HNode) { if n.tag == "style" { css.append(n.plainText) }; n.children.forEach(gather) }
        if typography.bookStyles { gather(root) }
        let sheet = StyleSheet(css: css)
        // columns down the page: when asked for in settings, or (with "books that ask for it") when the book's own styles say so
        var turned = typography
        let vertical: Bool
        switch typography.vertical {
        case .off: vertical = false
        case .all: vertical = true
        case .books: vertical = typography.bookStyles && Self.asksForVertical(root, sheet)
        }
        // the page is laid out as a horizontal one as wide as the screen is tall, then turned
        if vertical { turned.textRect = CGRect(x: typography.textRect.minX, y: typography.textRect.minY, width: typography.textRect.height, height: typography.textRect.width) }
        let b = SectionBuilder(typography: turned, sheet: sheet, imageSizes: imageSizes)
        b.vertical = vertical
        return b.run(root)
    }

    private static func asksForVertical(_ root: HNode, _ sheet: StyleSheet) -> Bool {
        func vertical(_ decls: [CSSDecl]) -> Bool {
            decls.contains { ($0.name == "writing-mode" || $0.name == "-epub-writing-mode" || $0.name == "-webkit-writing-mode") && ($0.value.lowercased().hasPrefix("vertical") || $0.value.lowercased().hasPrefix("tb")) }
        }
        func visit(_ n: HNode) -> Bool {
            if !n.isText, n.tag != "#root" {
                if let s = n.attrs["style"], vertical(StyleSheet.declarations(s)) { return true }
                if vertical(sheet.declarations(for: n)) { return true }
            }
            return n.children.contains(where: visit)
        }
        return visit(root)
    }

    private init(typography: BookTypography, sheet: StyleSheet, imageSizes: [String: CGSize]) {
        typo = typography
        self.sheet = sheet
        self.imageSizes = imageSizes
        contentWidth = typography.textRect.width
        contentHeight = typography.textRect.height
        rootStyle = Style(size: typography.baseSize, weight: typography.weight)
        let code = typography.language.split(whereSeparator: { "-_".contains($0) }).first.map(String.init) ?? "en"
        let locale = CFLocaleCreate(nil, CFLocaleCreateCanonicalLocaleIdentifierFromString(nil, code as CFString))
        hyphenation = typography.hyphenate && locale.map { CFStringIsHyphenationAvailableForLocale($0) } == true ? locale : nil
    }

    private func run(_ root: HNode) -> BookSection {
        let top = root.elementChildren.first?.elementChildren ?? []
        if top.count == 1, top[0].tag == "div", top[0].classes.contains("body") { base = top[0] } else { base = root }
        blocks = [Ctx(size: typo.baseSize)]
        visit(root, rootStyle, prefix: "//body", isBase: base === root)
        flushParagraph()
        return BookSection(attributed: out, shy: shyPositions, links: links, anchors: anchors, breakpoints: breakpoints, pathOffsets: pathOffsets, imageSources: imageSources,
                           breaks: Array(Set(pageBreaks)).sorted(), vertical: vertical, english: typo.verticalEnglish)
    }

    // MARK: defaults

    nonisolated(unsafe) private static var uaCache: [String: [CSSDecl]] = [:]
    private static let uaLock = NSLock()

    private func defaults(_ tag: String) -> [CSSDecl] {
        Self.uaLock.lock(); defer { Self.uaLock.unlock() }
        let key = tag + (typo.indent ? "i" : "") + "\(typo.paragraphGap)"
        if let hit = Self.uaCache[key] { return hit }
        let gap = "\(typo.paragraphGap)em"
        let css: String
        switch tag {
        case "head", "script", "style", "title", "meta", "link", "noscript", "template", "rt", "rp", "base": css = "display:none"
        case "p": css = "display:block;margin-bottom:\(gap);" + (typo.indent ? "text-indent:1.5em" : "")
        case "div", "section", "article", "aside", "header", "footer", "nav", "main", "form", "fieldset", "address", "body", "html": css = "display:block"
        case "figure": css = "display:block;margin-top:.8em;margin-bottom:.8em"
        case "figcaption", "caption": css = "display:block;font-size:.85em;text-align:center;margin-bottom:.6em"
        case "h1": css = "display:block;font-size:1.7em;font-weight:bold;margin-top:.8em;margin-bottom:.6em;text-indent:0"
        case "h2": css = "display:block;font-size:1.45em;font-weight:bold;margin-top:.8em;margin-bottom:.5em;text-indent:0"
        case "h3": css = "display:block;font-size:1.25em;font-weight:bold;margin-top:.7em;margin-bottom:.45em;text-indent:0"
        case "h4": css = "display:block;font-size:1.1em;font-weight:bold;margin-top:.6em;margin-bottom:.4em;text-indent:0"
        case "h5", "h6": css = "display:block;font-size:1em;font-weight:bold;margin-top:.6em;margin-bottom:.4em;text-indent:0"
        case "blockquote": css = "display:block;margin-left:1.6em;margin-right:.6em;margin-top:.5em;margin-bottom:.5em"
        case "ul", "ol": css = "display:block;margin-left:1.8em;margin-top:.4em;margin-bottom:.4em"
        case "li": css = "display:list-item"
        case "dl": css = "display:block;margin-top:.4em;margin-bottom:.4em"
        case "dt": css = "display:block;font-weight:bold"
        case "dd": css = "display:block;margin-left:1.6em"
        case "pre": css = "display:block;white-space:pre;font-family:monospace;font-size:.88em;margin-top:.6em;margin-bottom:.6em;text-indent:0"
        case "hr": css = "display:block;margin-top:.6em;margin-bottom:.6em"
        case "table": css = "display:table;margin-top:.5em;margin-bottom:.5em"
        case "tr": css = "display:row"
        case "center": css = "display:block;text-align:center"
        case "b", "strong": css = "font-weight:bold"
        case "i", "em", "cite", "dfn", "var": css = "font-style:italic"
        case "u", "ins": css = "text-decoration:underline"
        case "s", "strike", "del": css = "text-decoration:line-through"
        case "small": css = "font-size:.83em"
        case "big": css = "font-size:1.17em"
        case "sup": css = "font-size:.72em;vertical-align:super"
        case "sub": css = "font-size:.72em;vertical-align:sub"
        case "code", "kbd", "samp", "tt": css = "font-family:monospace;font-size:.9em"
        case "th": css = "font-weight:bold;text-align:center"
        default: css = ""
        }
        let decls = StyleSheet.declarations(css)
        Self.uaCache[key] = decls
        return decls
    }

    // MARK: walking

    private static let inline: Set<String> = ["span", "a", "i", "b", "em", "strong", "small", "sup", "sub", "u", "s", "code", "abbr", "cite", "q", "mark", "font", "ruby", "bdi", "bdo", "big", "tt", "kbd", "samp", "var", "del", "ins", "dfn", "time", "label", "wbr", "td", "th", "img", "svg", "br"]

    private func visit(_ node: HNode, _ parent: Style, prefix: String, isBase: Bool) {
        if node.isText { appendText(node.text, parent); return }
        let tag = node.tag
        let idForm = node.id.flatMap { $0.contains("\"") ? nil : "id(\"\($0)\")" }
        let path: String
        let isWrapper = node.attrs["data-kl"] == "wrap"
        if tag == "#root" { path = "//body" }
        else if isWrapper { path = prefix }
        else if node === base { path = idForm ?? "//body" }
        else { path = idForm ?? "\(prefix)/\(tag)[\(node.sameTagIndex)]" }
        var (style, box) = compute(node, parent)
        if box.display == .none { return }
        let isBlockish = !Self.inline.contains(tag) && tag != "#root" && !isWrapper
        if let id = node.id { anchorStarts[id] = plainLength }
        if tag == "a", let name = node.attrs["name"] { anchorStarts[name] = plainLength }

        switch tag {
        case "br": appendBreak(); return
        case "img":
            appendImage(node: node, src: node.attrs["src"], style: style)
            closeAnchors(node); return
        case "svg":
            // a picture wrapped in an SVG (the way cover pages are made) is the picture; anything else is drawn
            if let image = firstDescendant(node, tags: ["image", "img"]) {
                appendImage(node: node, src: image.attrs["xlink:href"] ?? image.attrs["href"] ?? image.attrs["src"], style: style, forceBlock: true)
            } else if let doc = SVGDocument(root: node) {
                appendImage(node: node, vector: doc, style: style)
            }
            closeAnchors(node); return
        case "table" where !vertical:
            appendTable(node, style: style, box: box)
            closeAnchors(node); return
        case "hr":
            flushParagraph()
            noteBlockMargins(box)
            appendBlockAttachment(BookAttachment(kind: .rule, size: CGSize(width: contentWidth, height: 10)), spacing: typo.paragraphGap * typo.baseSize)
            carry = max(carry, box.bottom)
            return
        default: break
        }

        if tag == "a" {
            let href = node.attrs["href"] ?? ""
            let page = node.attrs["kavita-page"].flatMap { $0.isEmpty ? nil : Int($0) }
            let part = (node.attrs["kavita-part"] ?? node.attrs["kavita-scroll-id"] ?? "").replacingOccurrences(of: "#", with: "")
            var info: LinkInfo?
            if let page { info = LinkInfo(page: page, anchor: part.isEmpty ? nil : part) }
            else if href.lowercased().hasPrefix("http") { info = LinkInfo(url: href) }
            else if href.count > 1, href.hasPrefix("#") {
                let epubType = node.attrs["epub:type"] ?? node.attrs["role"] ?? ""
                let inSup = hasAncestor(node, "sup")
                info = LinkInfo(anchor: String(href.dropFirst()), noteref: epubType.contains("noteref") || node.plainText.count <= 4 || inSup)
            }
            if let info { links.append(info); style.link = links.count - 1 }
        }

        if isBlockish { blockPaths.append((path, false)) }
        let ctxBefore = blocks.count
        if box.display == .block || box.display == .listItem || box.display == .table || box.display == .row {
            flushParagraph()
            if box.breakBefore { markPageBreak() }
            firstLetter = nil
            pendingTop = max(pendingTop, box.top)
            var ctx = blocks.last!
            ctx.align = style.align
            ctx.indent = style.indent
            ctx.rtl = style.rtl
            ctx.left += box.left
            ctx.right += box.right
            ctx.size = style.size
            ctx.hanging = 0
            ctx.tabs = []
            if box.display == .listItem {
                let ordered = node.parent?.tag == "ol"
                let items = node.parent?.elementChildren.filter { $0.tag == "li" } ?? []
                let at = items.firstIndex { $0 === node } ?? 0
                var number = (Int(node.parent?.attrs["start"] ?? "") ?? 1) + at
                if let value = node.attrs["value"].flatMap(Int.init) { number = value }
                var depth = 0
                var up = node.parent?.parent
                while let q = up { if q.tag == "ul" || q.tag == "ol" { depth += 1 }; up = q.parent }
                let type = style.listType ?? (ordered ? "decimal" : (depth == 0 ? "disc" : (depth == 1 ? "circle" : "square")))
                marker = Self.markerText(type, number)
                ctx.hanging = marker == nil ? 0 : style.size * 1.5
                ctx.tabs = marker == nil ? [] : [ctx.left]
            }
            if box.display == .row {
                let cells = node.elementChildren.filter { $0.tag == "td" || $0.tag == "th" }.count
                let width = max(contentWidth - ctx.left - ctx.right, 50)
                ctx.tabs = (1..<max(cells, 1)).map { ctx.left + width * CGFloat($0) / CGFloat(max(cells, 1)) }
                ctx.indent = 0
            }
            blocks.append(ctx)
            if sheet.hasPseudo, typo.bookStyles { let fl = sheet.declarations(for: node, pseudo: "first-letter"); if !fl.isEmpty { firstLetter = fl } }
        }
        if sheet.hasPseudo, typo.bookStyles, let before = generated(node, "before") { visit(before, style, prefix: path, isBase: false) }

        let lastCell = tag == "tr" ? node.elementChildren.last { $0.tag == "td" || $0.tag == "th" } : nil
        for child in node.children {
            visit(child, style, prefix: path, isBase: false)
            if tag == "tr", child.tag == "td" || child.tag == "th", child !== lastCell {
                var tab = style; tab.pre = true
                appendText("\t", tab)
            }
        }

        if sheet.hasPseudo, typo.bookStyles, let after = generated(node, "after") { visit(after, style, prefix: path, isBase: false) }
        if blocks.count > ctxBefore {
            flushParagraph()
            blocks.removeLast()
            carry = max(carry, box.bottom)
            if box.breakAfter { markPageBreak() }
        }
        if isBlockish { blockPaths.removeLast() }
        closeAnchors(node)
    }

    private func markPageBreak() { if out.length > 0 { pageBreaks.append(out.length) } }

    // MARK: list markers

    private static func markerText(_ type: String, _ n: Int) -> String? {
        switch type {
        case "none": return nil
        case "disc": return "•"
        case "circle": return "◦"
        case "square": return "▪"
        case "decimal": return "\(n)."
        case "decimal-leading-zero": return String(format: "%02d.", n)
        case "lower-alpha", "lower-latin": return alpha(n).lowercased() + "."
        case "upper-alpha", "upper-latin": return alpha(n) + "."
        case "lower-roman": return roman(n).lowercased() + "."
        case "upper-roman": return roman(n) + "."
        case "lower-greek": return greek(n) + "."
        default: return "•"
        }
    }

    // a, b, ... z, aa, ab, ...
    private static func alpha(_ n: Int) -> String {
        var n = max(n, 1), out = ""
        while n > 0 { n -= 1; out = String(UnicodeScalar(UInt8(65 + n % 26))) + out; n /= 26 }
        return out
    }

    private static func roman(_ n: Int) -> String {
        guard n > 0, n < 4000 else { return "\(n)" }
        var n = n, out = ""
        for (value, symbol) in [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")] {
            while n >= value { out += symbol; n -= value }
        }
        return out
    }

    private static func greek(_ n: Int) -> String {
        let letters = Array("αβγδεζηθικλμνξοπρστυφχψω")
        return String(letters[(max(n, 1) - 1) % letters.count])
    }

    // MARK: generated text

    // the text a ::before or ::after rule puts in, as a node of its own that the rest of the rule styles
    private func generated(_ node: HNode, _ pseudo: String) -> HNode? {
        let decls = sheet.declarations(for: node, pseudo: pseudo)
        guard let content = decls.last(where: { $0.name == "content" }), let text = Self.contentString(content.value, node), !text.isEmpty else { return nil }
        let style = decls.filter { $0.name != "content" }.map { "\($0.name):\($0.value)" }.joined(separator: ";")
        let made = HNode(tag: "span", attrs: ["style": style])
        made.parent = node
        let t = HNode(text: text)
        t.parent = made
        made.children = [t]
        return made
    }

    // "Chapter " attr(data-n) '\2014' and the like
    private static func contentString(_ raw: String, _ node: HNode) -> String? {
        let v = raw.trimmingCharacters(in: .whitespaces)
        if v.isEmpty || v == "none" || v == "normal" { return nil }
        var out = ""
        let s = Array(v)
        var i = 0
        while i < s.count {
            let c = s[i]
            if c == "\"" || c == "'" {
                let quote = c
                i += 1
                while i < s.count, s[i] != quote {
                    if s[i] == "\\", i + 1 < s.count {
                        i += 1
                        var hex = ""
                        while i < s.count, s[i].isHexDigit, hex.count < 6 { hex.append(s[i]); i += 1 }
                        if !hex.isEmpty {
                            if let code = UInt32(hex, radix: 16), let u = Unicode.Scalar(code) { out.unicodeScalars.append(u) }
                            if i < s.count, s[i] == " " { i += 1 }
                        } else if i < s.count { out.append(s[i]); i += 1 }
                    } else { out.append(s[i]); i += 1 }
                }
                i += 1
            } else if v[v.index(v.startIndex, offsetBy: i)...].hasPrefix("attr("), let close = s[i...].firstIndex(of: ")") {
                let name = String(s[(i + 5)..<close]).trimmingCharacters(in: .whitespaces)
                out += node.attrs[name] ?? ""
                i = close + 1
            } else if v[v.index(v.startIndex, offsetBy: i)...].hasPrefix("open-quote") { out += "“"; i += 10 }
            else if v[v.index(v.startIndex, offsetBy: i)...].hasPrefix("close-quote") { out += "”"; i += 11 }
            else { i += 1 }
        }
        return out
    }

    // the first letter of a paragraph with the quote marks before it, which the first-letter rule styles together
    private static func splitFirstLetter(_ text: String) -> (String, String) {
        let chars = Array(text)
        var i = 0
        while i < chars.count, chars[i].isPunctuation || chars[i].isSymbol || chars[i] == "“" || chars[i] == "‘" { i += 1 }
        guard i < chars.count, chars[i].isLetter || chars[i].isNumber else { return ("", text) }
        return (String(chars[...i]), String(chars[(i + 1)...]))
    }

    private func closeAnchors(_ node: HNode) {
        if let id = node.id, let s = anchorStarts.removeValue(forKey: id) { anchors[id] = s..<max(plainLength, s) }
        if node.tag == "a", let name = node.attrs["name"], let s = anchorStarts.removeValue(forKey: name) { anchors[name] = s..<max(plainLength, s) }
    }

    private func noteBlockMargins(_ box: Box) { pendingTop = max(pendingTop, box.top) }

    private func firstDescendant(_ n: HNode, tags: Set<String>) -> HNode? {
        for c in n.children { if tags.contains(c.tag) { return c }; if let d = firstDescendant(c, tags: tags) { return d } }
        return nil
    }

    private func hasAncestor(_ n: HNode, _ tag: String) -> Bool {
        var p = n.parent
        while let q = p { if q.tag == tag { return true }; p = q.parent }
        return false
    }

    private var plainLength: Int { out.length - shyPositions.count }

    // MARK: style

    private func compute(_ node: HNode, _ parent: Style) -> (Style, Box) {
        var st = parent
        st.cssWidth = nil; st.cssHeight = nil; st.float = nil
        var box = Box()
        let tag = node.tag
        var decls = defaults(tag)
        if typo.bookStyles && !tag.hasPrefix("#") {
            decls += sheet.declarations(for: node)
            if let inline = node.attrs["style"] { decls += StyleSheet.declarations(inline) }
        }
        if tag == "center" { st.align = .center }
        decls = decls.filter { !$0.important } + decls.filter(\.important)
        var display: Display = Self.inline.contains(tag) ? .inline : .block
        let parentSize = parent.size
        // the size first: the other lengths are in terms of it
        for d in decls where d.name == "font-size" { if let v = CSSValue.fontSize(d.value, parent: parentSize, root: typo.baseSize) { st.size = max(v, 6) } }
        let em = st.size
        // in columns the layout is a turned page: what the book calls top, right, bottom and left lands on the left, top, right and bottom
        // of the turned frame. Only the book's own margins are meant that way; the defaults here are already about the frame
        let userStart = defaults(tag).count
        enum Edge { case top, right, bottom, left }
        var at = 0
        func place(_ edge: Edge, _ value: CGFloat, _ add: Bool) {
            var e = edge
            if vertical, at >= userStart { e = [.top: .left, .right: .top, .bottom: .right, .left: .bottom][edge] ?? edge }
            switch e {
            case .top: box.top = add ? box.top + value : value
            case .bottom: box.bottom = add ? box.bottom + value : value
            case .left: box.left = add ? box.left + value : value
            case .right: box.right = add ? box.right + value : value
            }
        }
        for (index, d) in decls.enumerated() {
            at = index
            let v = d.value
            switch d.name {
            case "display":
                switch v.lowercased() {
                case "none": display = .none
                case "inline", "inline-block", "inline-flex", "contents": display = .inline
                case "list-item": display = .listItem
                case "table": display = .table
                case "table-row": display = .row
                case "table-cell": display = .inline
                default: display = .block
                }
            case "font-weight":
                switch v.lowercased() { case "bold": st.weight = max(typo.weight + 300, 700); case "bolder": st.weight = max(st.weight + 200, 700); case "normal": st.weight = typo.weight
                case "lighter": st.weight = max(st.weight - 200, 300)
                default: if let n = Int(v) { st.weight = n >= 600 ? max(typo.weight + 300, 700) : typo.weight } }
            case "font-style": st.italic = v.lowercased().hasPrefix("italic") || v.lowercased().hasPrefix("oblique")
            case "font-variant", "font-variant-caps": st.smallCaps = v.lowercased().contains("small-caps")
            case "font-family": st.mono = v.lowercased().contains("mono") || v.lowercased().contains("courier")
            case "text-transform":
                let t = v.lowercased()
                st.upper = t == "uppercase"; st.lower = t == "lowercase"; st.capital = t == "capitalize"
            case "width": st.cssWidth = v
            case "height": st.cssHeight = v
            case "float": st.float = v.lowercased() == "none" ? nil : v.lowercased()
            case "letter-spacing": st.letterSpacing = v.lowercased() == "normal" ? 0 : CSSValue.length(v, em: em, root: typo.baseSize)
            case "list-style-type", "list-style":
                let known: Set<String> = ["disc", "circle", "square", "decimal", "decimal-leading-zero", "lower-alpha", "upper-alpha", "lower-latin", "upper-latin", "lower-roman", "upper-roman", "lower-greek", "none"]
                if let t = v.lowercased().split(separator: " ").map(String.init).first(where: { known.contains($0) }) { st.listType = t }
            case "page-break-before", "break-before": if ["always", "page", "left", "right", "recto", "verso"].contains(v.lowercased()) { box.breakBefore = true }
            case "page-break-after", "break-after": if ["always", "page", "left", "right", "recto", "verso"].contains(v.lowercased()) { box.breakAfter = true }
            case "text-decoration", "text-decoration-line":
                let l = v.lowercased()
                if l.contains("none") { st.underline = false; st.strike = false }
                if l.contains("underline") { st.underline = true }
                if l.contains("line-through") { st.strike = true }
            case "color": if typo.bookStyles, let c = CSSValue.color(v) { st.color = c }
            case "text-align":
                switch v.lowercased() { case "center": st.align = .center; case "right", "end": st.align = .right; case "justify": st.align = .justified; case "left", "start": st.align = .left; default: break }
            case "text-indent": if let l = CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) { st.indent = l }
            case "direction": st.rtl = v.lowercased() == "rtl"
            case "white-space":
                let w = v.lowercased()
                st.pre = w == "pre" || w == "pre-wrap" || w == "break-spaces"
                st.preLine = w == "pre-line"
            case "vertical-align": let l = v.lowercased(); st.sup = l == "super" ? 1 : (l == "sub" ? -1 : 0)
            case "margin":
                let t = v.split(separator: " ").map(String.init)
                func len(_ s: String) -> CGFloat { max(CSSValue.length(s, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0) }
                switch t.count {
                case 1: place(.top, len(t[0]), false); place(.bottom, len(t[0]), false); place(.left, len(t[0]), false); place(.right, len(t[0]), false)
                case 2: place(.top, len(t[0]), false); place(.bottom, len(t[0]), false); place(.left, len(t[1]), false); place(.right, len(t[1]), false)
                case 3: place(.top, len(t[0]), false); place(.left, len(t[1]), false); place(.right, len(t[1]), false); place(.bottom, len(t[2]), false)
                case 4...: place(.top, len(t[0]), false); place(.right, len(t[1]), false); place(.bottom, len(t[2]), false); place(.left, len(t[3]), false)
                default: break
                }
            case "margin-top": place(.top, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), false)
            case "margin-bottom": place(.bottom, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), false)
            case "margin-left": place(.left, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), false)
            case "margin-right": place(.right, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), false)
            case "padding-left": place(.left, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), true)
            case "padding-right": place(.right, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), true)
            case "padding-top": place(.top, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), true)
            case "padding-bottom": place(.bottom, max(CSSValue.length(v, em: em, root: typo.baseSize, percentOf: contentWidth) ?? 0, 0), true)
            default: break
            }
        }
        // the page is only so wide: a margin that asks for more than a third of it is not meant for a phone
        box.left = min(box.left, contentWidth / 3); box.right = min(box.right, contentWidth / 3)
        box.display = display
        return (st, box)
    }

    // MARK: text

    private func attrs(_ st: Style) -> [NSAttributedString.Key: Any] {
        let size = st.size
        let font = FontFactory.font(typo, size: size, weight: st.weight, italic: st.italic, mono: st.mono || st.pre, smallCaps: st.smallCaps)
        var a: [NSAttributedString.Key: Any] = [.font: font]
        let linkColor = st.link != nil ? typo.link : nil
        a[.foregroundColor] = linkColor ?? st.color ?? typo.text
        let spacing = st.letterSpacing ?? typo.letterSpacing * size
        if spacing != 0 { a[.kern] = spacing }
        if st.underline { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if st.strike { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        // raised or lowered by the page when it draws, a third of the size of the text it stands in
        if st.sup != 0 { a[.klRise] = (st.sup > 0 ? 0.36 : -0.14) * st.size / 0.72 }
        if let l = st.link { a[.klLink] = l }
        return a
    }

    private func beginParagraphIfNeeded() {
        if paraStart == nil {
            paraStart = out.length
            paraCtx = blocks.last
            atStart = true
            pendingSpace = false
            for f in pendingFloats { recordPosition(); out.append(floatMark(f)) }
            pendingFloats.removeAll()
            if let m = marker {
                marker = nil
                let size = blocks.last?.size ?? typo.baseSize
                let font = FontFactory.font(typo, size: size, weight: typo.weight, italic: false, mono: false, smallCaps: false)
                out.append(NSAttributedString(string: m + "\t", attributes: [.font: font, .foregroundColor: typo.text]))
                atStart = false
            }
        }
    }

    private func recordPosition() {
        let offset = plainLength
        if let innermost = blockPaths.last, innermost.path != lastBreakPath { breakpoints.append((offset, innermost.path)); lastBreakPath = innermost.path }
        for i in blockPaths.indices where !blockPaths[i].set { blockPaths[i].set = true; if pathOffsets[blockPaths[i].path] == nil { pathOffsets[blockPaths[i].path] = offset } }
    }

    private func appendText(_ raw: String, _ st: Style) {
        guard !raw.isEmpty else { return }
        var s = raw.replacingOccurrences(of: "\u{00AD}", with: "")
        if st.upper { s = s.uppercased() } else if st.lower { s = s.lowercased() } else if st.capital { s = Self.capitalized(s) }
        var chunk = String.UnicodeScalarView()
        if st.pre {
            s = s.replacingOccurrences(of: "\r\n", with: "\n")
            beginParagraphIfNeeded()
            let lines = s.components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                if !line.isEmpty { emit(line, st) }
                if i < lines.count - 1 { appendBreak() }
            }
            return
        }
        for u in s.unicodeScalars {
            if u == "\n", st.preLine {
                // spaces collapse as usual, but the line ends stay
                if !chunk.isEmpty { emit(String(chunk), st); chunk = String.UnicodeScalarView() }
                appendBreak()
            } else if u == " " || u == "\n" || u == "\t" || u == "\r" || u == "\u{0C}" {
                if !atStart { pendingSpace = true }
            } else {
                if pendingSpace { chunk.append(" "); pendingSpace = false }
                if paraStart == nil || atStart { beginParagraphIfNeeded(); atStart = false }
                chunk.append(u)
            }
        }
        if !chunk.isEmpty {
            // the first letter of a block, when a rule styles it
            if let rule = firstLetter {
                firstLetter = nil
                let (head, tail) = Self.splitFirstLetter(String(chunk))
                if !head.isEmpty {
                    let big = firstLetterStyle(st, rule)
                    if !vertical, rule.contains(where: { $0.name == "float" && $0.value.lowercased() == "left" }) {
                        appendDropCap(head, big: big, base: st)
                    } else {
                        emit(head, big)
                    }
                    if !tail.isEmpty { emit(tail, st) }
                    return
                }
            }
            emit(String(chunk), st)
        }
    }

    private func firstLetterStyle(_ st: Style, _ rule: [CSSDecl]) -> Style {
        let made = HNode(tag: "span", attrs: ["style": rule.map { "\($0.name):\($0.value)" }.joined(separator: ";")])
        var s = compute(made, st).0
        if rule.contains(where: { $0.name == "float" }) { s.size = min(s.size, st.size * 4.5) }
        return s
    }

    // a drop cap: the letter stays in the text, taking no room, and the page draws it big at the left with the lines beside it short
    private func appendDropCap(_ head: String, big: Style, base: Style) {
        let bigAttrs = attrs(big)
        let measured = NSAttributedString(string: head, attributes: bigAttrs)
        let font = bigAttrs[.font] as? UIFont ?? UIFont.systemFont(ofSize: big.size)
        let baseFont = attrs(base)[.font] as? UIFont ?? UIFont.systemFont(ofSize: base.size)
        let pad = big.size * 0.1
        let width = ceil(measured.size().width) + pad
        let height = ceil(font.capHeight + (font.ascender - font.capHeight)) + 2
        let attachment = BookAttachment(kind: .letter(measured), size: CGSize(width: width, height: height))
        attachment.float = .left
        attachment.gap = base.size * 0.15
        attachment.letterDrop = (baseFont.ascender - baseFont.capHeight) - (font.ascender - font.capHeight)
        recordPosition()
        out.append(floatMark(attachment, text: head, style: base))
    }

    private static func capitalized(_ s: String) -> String {
        var out = "", startOfWord = true
        for ch in s {
            out += startOfWord && ch.isLetter ? String(ch).uppercased() : String(ch)
            startOfWord = !(ch.isLetter || ch.isNumber || ch == "'" || ch == "’")
        }
        return out
    }

    // the pieces of a run go in with their hyphenation points and their word spacing
    private func emit(_ text: String, _ st: Style) {
        recordPosition()
        let a = attrs(st)
        var run = text
        if let locale = hyphenation, !st.pre, !st.mono, text.count > 6 { run = hyphenated(text, locale) }
        if typo.wordSpacing > 0 && run.contains(" ") {
            var space = a
            space[.kern] = typo.wordSpacing * st.size + (typo.letterSpacing * st.size)
            var piece = ""
            func flush() { if !piece.isEmpty { append(piece, a); piece = "" } }
            for ch in run { if ch == " " { flush(); append(" ", space) } else { piece.append(ch) } }
            flush()
        } else {
            append(run, a)
        }
    }

    private func append(_ text: String, _ a: [NSAttributedString.Key: Any]) {
        let base = out.length
        var i = 0
        for u in text.utf16 { if u == 0x00AD { shyPositions.append(base + i) }; i += 1 }
        if vertical, typo.verticalEnglish == .letters, text.unicodeScalars.contains(where: { $0.isASCII && $0.properties.isAlphabetic }), let font = a[.font] as? UIFont {
            // English letters stand upright one under another, each in a place as wide as a character
            let cell = font.pointSize * 0.62
            let piece = NSMutableAttributedString()
            for ch in text {
                var attrs = a
                if ch.isASCII, ch.isLetter {
                    let width = (String(ch) as NSString).size(withAttributes: [.font: font]).width
                    attrs[.kern] = max(cell - width, 0) + ((a[.kern] as? CGFloat) ?? 0)
                }
                piece.append(NSAttributedString(string: String(ch), attributes: attrs))
            }
            out.append(piece)
            return
        }
        out.append(NSAttributedString(string: text, attributes: a))
    }

    private func hyphenated(_ text: String, _ locale: CFLocale) -> String {
        var result = ""
        var word = ""
        func flush() {
            if word.count >= 7 { result += hyphenate(word, locale) } else { result += word }
            word = ""
        }
        for ch in text { if ch.isLetter { word.append(ch) } else { flush(); result.append(ch) } }
        flush()
        return result
    }

    private func hyphenate(_ word: String, _ locale: CFLocale) -> String {
        let cf = word as CFString
        let n = CFStringGetLength(cf)
        var cuts: [Int] = []
        var at = n
        while at > 2 {
            let loc = CFStringGetHyphenationLocationBeforeIndex(cf, at, CFRange(location: 0, length: n), 0, locale, nil)
            if loc <= 1 { break }
            cuts.append(loc); at = loc
        }
        if cuts.isEmpty { return word }
        var u = Array(word.utf16)
        for c in cuts { u.insert(0x00AD, at: c) }       // already from the end towards the start
        return String(decoding: u, as: UTF16.self)
    }

    private func appendBreak() {
        beginParagraphIfNeeded()
        // a break inside a paragraph is a new line of it
        let font = FontFactory.font(typo, size: blocks.last?.size ?? typo.baseSize, weight: typo.weight, italic: false, mono: false, smallCaps: false)
        recordPosition()
        out.append(NSAttributedString(string: "\n", attributes: [.font: font, .foregroundColor: typo.text, .klSoftBreak: true]))
        pendingSpace = false
        atStart = true
    }

    // MARK: tables

    // the content of one cell as text of its own, laid out in a column of the given width
    private func cellText(_ cell: HNode, parent: Style, width: CGFloat) -> NSAttributedString {
        var t = typo
        t.textRect = CGRect(x: 0, y: 0, width: max(width, 40), height: typo.textRect.height)
        t.justify = false
        let sub = SectionBuilder(typography: t, sheet: sheet, imageSizes: imageSizes)
        // a cell is a block of its own: its alignment and indent are those of its paragraphs
        let own = sub.compute(cell, parent).0
        sub.blocks = [Ctx(align: own.align, indent: own.indent, rtl: own.rtl, size: own.size)]
        sub.visit(cell, parent, prefix: "//body", isBase: false)
        sub.flushParagraph()
        imageSources += sub.imageSources
        return sub.out
    }

    private func borderAndBackground(_ n: HNode) -> (border: Bool, borderColor: UIColor?, background: UIColor?) {
        var border = n.attrs["border"].map { !$0.isEmpty && $0 != "0" } ?? false
        var color: UIColor?, background: UIColor?
        guard typo.bookStyles else { return (border, nil, nil) }
        var decls = sheet.declarations(for: n)
        if let s = n.attrs["style"] { decls += StyleSheet.declarations(s) }
        for d in decls {
            let v = d.value.lowercased()
            let tokens = v.split(whereSeparator: { " ,".contains($0) && !v.contains("rgb") }).map(String.init)
            if d.name == "border" || (d.name.hasPrefix("border-") && !["collapse", "spacing", "radius", "image"].contains(where: d.name.contains)) {
                if v.contains("none") || v == "0" || v.hasPrefix("0 ") || v.hasPrefix("0px") { border = false }
                else { border = true; color = tokens.lazy.compactMap { CSSValue.color($0) }.first ?? color }
            }
            if d.name == "background-color" || d.name == "background" { background = tokens.lazy.compactMap { CSSValue.color($0) }.first ?? background }
        }
        return (border, color, background)
    }

    private func appendTable(_ node: HNode, style: Style, box: Box) {
        var rowNodes: [HNode] = [], captions: [HNode] = []
        func gather(_ n: HNode) {
            for c in n.elementChildren {
                switch c.tag {
                case "tr": rowNodes.append(c)
                case "thead", "tbody", "tfoot": gather(c)
                case "caption": captions.append(c)
                default: break
                }
            }
        }
        gather(node)
        flushParagraph()
        pendingTop = max(pendingTop, box.top)
        for c in captions { visit(c, style, prefix: "//body", isBase: false) }
        defer { carry = max(carry, box.bottom) }
        guard !rowNodes.isEmpty else { return }

        // which cell sits in which row and column, with the cells that reach down over other rows
        struct Spec { var node: HNode; var row: Int; var col: Int; var rs: Int; var cs: Int }
        var occupied: [Set<Int>] = Array(repeating: [], count: rowNodes.count)
        var specs: [Spec] = []
        var columns = 0
        for (r, tr) in rowNodes.enumerated() {
            var c = 0
            for cell in tr.elementChildren where cell.tag == "td" || cell.tag == "th" {
                while occupied[r].contains(c) { c += 1 }
                let cs = min(max(Int(cell.attrs["colspan"] ?? "") ?? 1, 1), 40)
                let rs = min(max(Int(cell.attrs["rowspan"] ?? "") ?? 1, 1), rowNodes.count - r)
                for rr in r..<(r + rs) { for cc in c..<(c + cs) { occupied[rr].insert(cc) } }
                specs.append(Spec(node: cell, row: r, col: c, rs: rs, cs: cs))
                c += cs
                columns = max(columns, c)
            }
        }
        guard columns > 0, !specs.isEmpty else { return }

        let padX = max(typo.baseSize * 0.4, 5), padY = max(typo.baseSize * 0.28, 3)
        let avail = contentWidth

        // the width each column wants (all on a line) and can do with (its longest word)
        let first = specs.map { cellText($0.node, parent: style, width: avail - 2 * padX) }
        var least = [CGFloat](repeating: 2 * padX + typo.baseSize, count: columns)
        var most = least
        for (i, s) in specs.enumerated() where s.cs == 1 {
            least[s.col] = max(least[s.col], TableMeasure.least(first[i]) + 2 * padX)
            most[s.col] = max(most[s.col], TableMeasure.most(first[i]) + 2 * padX)
        }
        for (i, s) in specs.enumerated() where s.cs > 1 {
            let range = s.col..<(s.col + s.cs)
            let lo = TableMeasure.least(first[i]) + 2 * padX, hi = TableMeasure.most(first[i]) + 2 * padX
            let haveLo = range.reduce(0) { $0 + least[$1] }, haveHi = range.reduce(0) { $0 + most[$1] }
            if lo > haveLo { for c in range { least[c] += (lo - haveLo) / CGFloat(s.cs) } }
            if hi > haveHi { for c in range { most[c] += (hi - haveHi) / CGFloat(s.cs) } }
        }
        for c in 0..<columns { most[c] = max(most[c], least[c]) }
        let sumLeast = least.reduce(0, +), sumMost = most.reduce(0, +)
        var widths: [CGFloat]
        if sumMost <= avail { widths = most }
        else if sumLeast <= avail, sumMost > sumLeast { widths = (0..<columns).map { least[$0] + (avail - sumLeast) * (most[$0] - least[$0]) / (sumMost - sumLeast) } }
        else { widths = least.map { $0 * avail / max(sumLeast, 1) } }
        // a table that asks for a width (a percentage of the page, say) is stretched to it
        if let asked = style.cssWidth ?? node.attrs["width"] {
            let t = asked.trimmingCharacters(in: .whitespaces)
            if let target = CSSValue.length(t.allSatisfy { $0.isNumber || $0 == "." } ? t + "px" : t, em: style.size, root: typo.baseSize, percentOf: avail) {
                let want = min(target, avail), have = widths.reduce(0, +)
                if want > have { widths = widths.map { $0 * want / have } }
            }
        }
        var colX = [CGFloat](repeating: 0, count: columns + 1)
        for c in 0..<columns { colX[c + 1] = colX[c] + widths[c] }
        let tableWidth = colX[columns]

        // the cells again, in the width they have been given; then the rows are as tall as their tallest cell
        struct Laid { var spec: Spec; var text: NSAttributedString; var width: CGFloat; var height: CGFloat }
        let laid: [Laid] = specs.map { s in
            let w = colX[s.col + s.cs] - colX[s.col] - 2 * padX
            let text = cellText(s.node, parent: style, width: w)
            return Laid(spec: s, text: text, width: w, height: TableMeasure.height(text, width: w))
        }
        var rowHeight = [CGFloat](repeating: 2 * padY + typo.baseSize, count: rowNodes.count)
        for l in laid where l.spec.rs == 1 { rowHeight[l.spec.row] = max(rowHeight[l.spec.row], l.height + 2 * padY) }
        for l in laid where l.spec.rs > 1 {
            let range = l.spec.row..<(l.spec.row + l.spec.rs)
            let have = range.reduce(0) { $0 + rowHeight[$1] }
            if l.height + 2 * padY > have { rowHeight[l.spec.row + l.spec.rs - 1] += l.height + 2 * padY - have }
        }
        var rowY = [CGFloat](repeating: 0, count: rowNodes.count + 1)
        for r in 0..<rowNodes.count { rowY[r + 1] = rowY[r] + rowHeight[r] }

        // rows that are tied together by a cell reaching down stay together
        var groups: [Range<Int>] = []
        var start = 0, end = 0
        for r in 0..<rowNodes.count {
            end = max(end, r + 1, specs.filter { $0.row == r }.map { $0.row + $0.rs }.max() ?? 0)
            if r + 1 >= end { groups.append(start..<(r + 1)); start = r + 1 }
        }

        let tableStyle = borderAndBackground(node)
        var grid = tableStyle.border
        var info: [(UIColor?, UIColor?)] = []
        for l in laid {
            let b = borderAndBackground(l.spec.node)
            if b.border { grid = true }
            info.append((b.borderColor ?? (tableStyle.border ? tableStyle.borderColor : nil), b.background))
        }
        // a tall group is cut a piece of a page at a time, between lines of text and never through one
        let limit = max(contentHeight * 0.3, 90)
        for group in groups {
            var cells: [TableSlice.Cell] = []
            for (i, l) in laid.enumerated() where group.contains(l.spec.row) {
                let rect = CGRect(x: colX[l.spec.col], y: rowY[l.spec.row] - rowY[group.lowerBound], width: colX[l.spec.col + l.spec.cs] - colX[l.spec.col],
                                  height: rowY[l.spec.row + l.spec.rs] - rowY[l.spec.row])
                let content = CGRect(x: rect.minX + padX, y: rect.minY + padY, width: l.width, height: max(rect.height - 2 * padY, 1))
                let setter = CTFramesetterCreateWithAttributedString(l.text)
                let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: CGRect(origin: .zero, size: content.size), transform: nil), nil)
                cells.append(TableSlice.Cell(rect: rect, text: l.text, frame: frame, content: content, background: info[i].1, border: info[i].0))
            }
            let height = rowY[group.upperBound] - rowY[group.lowerBound]
            let whole = TableSlice(cells: cells, width: tableWidth, height: height, offsetY: 0, groupHeight: height, grid: grid)
            var y: CGFloat = 0
            repeat {
                var h = min(limit, height - y)
                if height - y > limit { h = Self.cut(in: cells, from: y, limit: limit) - y }
                appendBlockAttachment(BookAttachment(kind: .table(whole.slice(from: y, height: h)), size: CGSize(width: tableWidth, height: h)), spacing: 0, align: .left)
                y += h
            } while y < height - 0.5
        }
    }

    // where to cut a tall group of rows: as far down as the limit allows, at the end of a line that no cell is in the middle of
    private static func cut(in cells: [TableSlice.Cell], from y: CGFloat, limit: CGFloat) -> CGFloat {
        var spans: [(top: CGFloat, bottom: CGFloat)] = []
        for cell in cells {
            guard let lines = CTFrameGetLines(cell.frame) as? [CTLine] else { continue }
            var origins = [CGPoint](repeating: .zero, count: lines.count)
            CTFrameGetLineOrigins(cell.frame, CFRange(location: 0, length: 0), &origins)
            for (i, line) in lines.enumerated() {
                var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
                _ = CTLineGetTypographicBounds(line, &a, &d, &l)
                let baseline = cell.content.maxY - origins[i].y
                spans.append((baseline - a, baseline + d + l))
            }
        }
        let target = y + limit
        let candidates = spans.map(\.bottom).filter { $0 <= target && $0 > y + limit * 0.4 }.sorted(by: >)
        for c in candidates where !spans.contains(where: { $0.top + 0.5 < c && $0.bottom - 0.5 > c }) { return c }
        return target
    }

    // MARK: pictures

    // a picture is as the book sizes it (a width or height attribute, or one in CSS), else its own size. A small one, or an icon in the
    // middle of a sentence, stays in its line; a floated one gets a side of the page to itself
    private func appendImage(node: HNode, src: String? = nil, vector: SVGDocument? = nil, style: Style, forceBlock: Bool = false) {
        var natural: CGSize?
        if let vector { natural = vector.size }
        else {
            guard let src, !src.isEmpty, !src.hasPrefix("data:") else { return }
            imageSources.append(src)
            natural = imageSizes[src]
        }
        // a picture's size is that on the page: in columns the layout is turned, so it is handed over turned
        let pageW = vertical ? contentHeight : contentWidth, pageH = vertical ? contentWidth : contentHeight
        func framed(_ w: CGFloat, _ h: CGFloat) -> CGSize { vertical ? CGSize(width: h, height: w) : CGSize(width: w, height: h) }
        var w: CGFloat = natural?.width ?? 0, h: CGFloat = natural?.height ?? 0
        func length(_ raw: String, percentOf: CGFloat) -> CGFloat? {
            let t = raw.trimmingCharacters(in: .whitespaces)
            return CSSValue.length(t.allSatisfy { $0.isNumber || $0 == "." } ? t + "px" : t, em: style.size, root: typo.baseSize, percentOf: percentOf)
        }
        let widthText = style.cssWidth ?? node.attrs["width"]
        let heightText = style.cssHeight ?? node.attrs["height"]
        var explicitWidth = false
        if let a = widthText, a != "auto", let v = length(a, percentOf: pageW), v > 0 {
            if w > 0 { h = h * v / w }; w = v; explicitWidth = true
        }
        if let a = heightText, a != "auto", let v = length(a, percentOf: pageH), v > 0, !explicitWidth {
            if h > 0 { w = w * v / h }; h = v
        }
        if w <= 0 || h <= 0 { w = pageW * 0.8; h = w * 1.4 }

        // in a line of text: an icon (by its class, or its small size), with words on both sides of it or an explicit height
        let hint = Set(node.classes.map { $0.lowercased() }).isDisjoint(with: ["emoji", "icon", "inline", "glyph", "symbol"]) == false
        let smallBySize = h <= style.size * 3 && w <= pageW * 0.45
        let inLine = !forceBlock && style.float == nil && (hint || (smallBySize && (explicitWidth || heightText != nil || max(w, h) <= 96)))
        if inLine {
            let maxH = style.size * 1.5
            let scale = min(1, maxH / h, pageW / w)
            let size = framed((w * scale).rounded(.down), (h * scale).rounded(.down))
            let attachment = BookAttachment(kind: vector.map { .vector($0) } ?? .image(src: src ?? ""), size: size)
            beginParagraphIfNeeded(); atStart = false; pendingSpace = false; recordPosition(); out.append(attachmentString(attachment, style))
            return
        }
        // a floated picture: the text flows round it, so it is no more than 60% of the page
        if !vertical, style.float == "left" || style.float == "right" {
            if !explicitWidth { w = min(w, pageW * 0.4); h = h * (w / max(natural?.width ?? w, 1)) }
            let scale = min(1, pageW * 0.6 / w, (pageH * 0.6) / h)
            let size = CGSize(width: (w * scale).rounded(.down), height: (h * scale).rounded(.down))
            let attachment = BookAttachment(kind: vector.map { .vector($0) } ?? .image(src: src ?? ""), size: size)
            attachment.float = style.float == "left" ? .left : .right
            attachment.gap = style.size * 0.8
            pendingFloats.append(attachment)
            return
        }
        // on a line of its own: never wider than the page, and not so tall that nothing else fits with it
        let scale = min(1, pageW / w, (pageH - 6) / h)
        let size = framed((w * scale).rounded(.down), (h * scale).rounded(.down))
        let attachment = BookAttachment(kind: vector.map { .vector($0) } ?? .image(src: src ?? ""), size: size)
        flushParagraph()
        appendBlockAttachment(attachment, spacing: typo.paragraphGap * typo.baseSize + 4, link: style.link, align: style.align ?? .center)
    }

    // where a floated picture is anchored: a mark in the text that takes no room
    private func floatMark(_ attachment: BookAttachment, text: String = "\u{FFFC}", style: Style? = nil) -> NSAttributedString {
        var callbacks = CTRunDelegateCallbacks(version: kCTRunDelegateVersion1, dealloc: { _ in }, getAscent: { _ in 0 }, getDescent: { _ in 0 }, getWidth: { _ in 0 })
        var a = attrs(style ?? Style(size: typo.baseSize, weight: typo.weight))
        if let delegate = CTRunDelegateCreate(&callbacks, nil) { a[NSAttributedString.Key(rawValue: kCTRunDelegateAttributeName as String)] = delegate }
        a[.klAttachment] = attachment
        return NSAttributedString(string: text, attributes: a)
    }

    private func attachmentString(_ attachment: BookAttachment, _ st: Style) -> NSAttributedString {
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateVersion1,
            dealloc: { _ in },
            getAscent: { Unmanaged<BookAttachment>.fromOpaque($0).takeUnretainedValue().size.height },
            getDescent: { _ in 0 },
            getWidth: { Unmanaged<BookAttachment>.fromOpaque($0).takeUnretainedValue().size.width })
        var a = attrs(st)
        if let delegate = CTRunDelegateCreate(&callbacks, Unmanaged.passUnretained(attachment).toOpaque()) {
            a[NSAttributedString.Key(rawValue: kCTRunDelegateAttributeName as String)] = delegate
        }
        a[.klAttachment] = attachment
        return NSAttributedString(string: "\u{FFFC}", attributes: a)
    }

    // a picture or a rule on a line of its own, in the middle of the page
    private func appendBlockAttachment(_ attachment: BookAttachment, spacing: CGFloat, link: Int? = nil, align: CTTextAlignment = .center) {
        var ctx = blocks.last ?? Ctx(size: typo.baseSize)
        ctx.align = align == .justified ? .center : align
        ctx.indent = 0
        ctx.center = align == .center
        ctx.plainLine = true
        ctx.hanging = 0
        var st = Style(size: typo.baseSize, weight: typo.weight)
        st.link = link
        let start = out.length
        recordPosition()
        out.append(attachmentString(attachment, st))
        out.append(NSAttributedString(string: "\n", attributes: attrs(Style(size: typo.baseSize, weight: typo.weight))))
        finish(range: NSRange(location: start, length: out.length - start), ctx: ctx, spacing: spacing, applyGap: true)
    }

    // MARK: paragraphs

    private func flushParagraph() {
        guard let start = paraStart, let ctx = paraCtx else { paraStart = nil; return }
        paraStart = nil
        pendingSpace = false
        guard out.length > start else { return }
        // a paragraph is only worth keeping if it has something in it
        let text = (out.string as NSString).substring(from: start)
        if text.unicodeScalars.allSatisfy({ $0 == " " || $0 == "\t" }) { out.deleteCharacters(in: NSRange(location: start, length: out.length - start)); atStart = true; return }
        let font = out.attribute(.font, at: out.length - 1, effectiveRange: nil) as? UIFont ?? FontFactory.font(typo, size: ctx.size, weight: typo.weight, italic: false, mono: false, smallCaps: false)
        out.append(NSAttributedString(string: "\n", attributes: [.font: font, .foregroundColor: typo.text]))
        finish(range: NSRange(location: start, length: out.length - start), ctx: ctx, spacing: 0, applyGap: true)
        atStart = true
    }

    private func finish(range: NSRange, ctx: Ctx, spacing: CGFloat, applyGap: Bool) {
        // the gap above this paragraph is shared with the one before it: the larger of the two margins, never both
        if applyGap {
            let gap = max(carry, pendingTop)
            carry = 0; pendingTop = 0
            if gap > 0, let l = last { setStyle(l.range, PStyle(ctx: l.style.ctx, spacing: max(l.style.spacing, gap))); last = (l.range, PStyle(ctx: l.style.ctx, spacing: max(l.style.spacing, gap))) }
        }
        var p = PStyle(ctx: ctx, spacing: spacing)
        // a line break ends a paragraph for Core Text, which keeps the line from being stretched to the margins; the piece after it
        // is set without the first-line indent, and the space below belongs to the last piece
        var cuts: [Int] = []
        out.enumerateAttribute(.klSoftBreak, in: range) { v, r, _ in if v != nil { cuts.append(r.location) } }
        if cuts.isEmpty {
            setStyle(range, p)
            last = (range, p)
            return
        }
        var from = range.location
        var piece = ctx
        for cut in cuts {
            setStyle(NSRange(location: from, length: cut + 1 - from), PStyle(ctx: piece, spacing: 0))
            from = cut + 1
            piece.indent = 0
            piece.hanging = 0
        }
        let rest = NSRange(location: from, length: range.location + range.length - from)
        p = PStyle(ctx: piece, spacing: spacing)
        if rest.length > 0 { setStyle(rest, p); last = (rest, p) } else { last = (NSRange(location: cuts[cuts.count - 1], length: 1), p); setStyle(last!.range, p) }
    }

    private func setStyle(_ range: NSRange, _ p: PStyle) {
        out.addAttribute(NSAttributedString.Key(rawValue: kCTParagraphStyleAttributeName as String), value: paragraphStyle(p), range: range)
    }

    private func paragraphStyle(_ p: PStyle) -> CTParagraphStyle {
        let c = p.ctx
        var raws: [UnsafeMutableRawPointer] = []
        func setting<T>(_ spec: CTParagraphStyleSpecifier, _ value: T) -> CTParagraphStyleSetting {
            let ptr = UnsafeMutablePointer<T>.allocate(capacity: 1)
            ptr.initialize(to: value)
            raws.append(UnsafeMutableRawPointer(ptr))
            return CTParagraphStyleSetting(spec: spec, valueSize: MemoryLayout<T>.size, value: ptr)
        }
        defer { raws.forEach { $0.deallocate() } }
        let align: CTTextAlignment = c.align ?? (typo.justify ? .justified : (c.rtl ? .natural : .left))
        let left = c.left
        let first = c.plainLine ? 0 : max(left - c.hanging + (c.indent ?? 0), 0)
        let tabs = c.tabs.map { CTTextTabCreate(.left, Double($0), nil) } as CFArray
        var s: [CTParagraphStyleSetting] = [
            setting(.alignment, align),
            setting(.firstLineHeadIndent, first),
            setting(.headIndent, c.plainLine ? 0 : left),
            setting(.tailIndent, -(c.plainLine ? 0 : c.right)),
            setting(.paragraphSpacing, p.spacing),
            setting(.lineHeightMultiple, c.plainLine ? 1 : typo.lineHeight),
            setting(.baseWritingDirection, c.rtl ? CTWritingDirection.rightToLeft : CTWritingDirection.natural),
            setting(.lineBreakMode, CTLineBreakMode.byWordWrapping),
        ]
        if !c.tabs.isEmpty { s.append(setting(.tabStops, tabs)) }
        return s.withUnsafeBufferPointer { CTParagraphStyleCreate($0.baseAddress, $0.count) }
    }
}
