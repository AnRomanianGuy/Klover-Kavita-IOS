import UIKit

// A small SVG renderer for the pictures books carry: shapes, paths, text, groups, transforms and plain colour fills (a gradient takes
// its first stop). It draws with Core Graphics, so a book's logo or ornament needs no web view.
nonisolated final class SVGDocument: @unchecked Sendable {
    private let root: HNode
    private let ids: [String: HNode]
    let size: CGSize
    private let viewBox: CGRect?
    private let cache = NSCache<NSString, UIImage>()

    init?(root: HNode) {
        guard root.tag == "svg" else { return nil }
        self.root = root
        var found: [String: HNode] = [:]
        func gather(_ n: HNode) { if let id = n.id { found[id] = n }; n.children.forEach(gather) }
        gather(root)
        ids = found
        var box: CGRect?
        if let vb = root.attrs["viewbox"] {
            let v = vb.split(whereSeparator: { " ,".contains($0) }).compactMap { Double($0) }
            if v.count == 4, v[2] > 0, v[3] > 0 { box = CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) }
        }
        viewBox = box
        func dimension(_ s: String?) -> CGFloat? {
            guard let s, !s.contains("%") else { return nil }
            return CSSValue.length(s.trimmingCharacters(in: .whitespaces).allSatisfy { $0.isNumber || $0 == "." } ? s + "px" : s, em: 16, root: 16)
        }
        var w = dimension(root.attrs["width"]), h = dimension(root.attrs["height"])
        if let box {
            if w == nil, h == nil { w = box.width; h = box.height }
            else if w == nil, let h { w = h * box.width / box.height }
            else if h == nil, let w { h = w * box.height / box.width }
        }
        size = CGSize(width: w ?? 300, height: h ?? 150)
    }

    // an SVG file, read with the same forgiving reader the book pages use
    static func parse(_ data: Data) -> SVGDocument? {
        guard data.prefix(4096).range(of: Data("<svg".utf8)) != nil else { return nil }
        let tree = HTMLParser.parse(String(decoding: data, as: UTF8.self))
        func find(_ n: HNode) -> HNode? { if n.tag == "svg" { return n }; for c in n.children { if let f = find(c) { return f } }; return nil }
        return find(tree).flatMap { SVGDocument(root: $0) }
    }

    func image(size target: CGSize, scale: CGFloat) -> UIImage {
        let key = "\(Int(target.width))x\(Int(target.height))@\(scale)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: target, format: format).image { rc in
            let ctx = rc.cgContext
            let box = viewBox ?? CGRect(origin: .zero, size: size)
            // "meet": the whole picture, centred
            let k = min(target.width / box.width, target.height / box.height)
            ctx.translateBy(x: (target.width - box.width * k) / 2, y: (target.height - box.height * k) / 2)
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.clip(to: box)
            draw(root, ctx, Paint())
        }
        cache.setObject(image, forKey: key)
        return image
    }

    // MARK: drawing

    private struct Paint {
        var fill: UIColor? = .black
        var stroke: UIColor?
        var strokeWidth: CGFloat = 1
        var opacity: CGFloat = 1
        var fillOpacity: CGFloat = 1
        var strokeOpacity: CGFloat = 1
        var fontSize: CGFloat = 16
        var anchor = "start"
        var bold = false
        var italic = false
        var evenOdd = false
    }

    private func color(_ raw: String?) -> UIColor?? {
        guard let raw else { return .none }
        let v = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if v == "none" || v == "transparent" { return .some(nil) }
        if v == "currentcolor" { return .some(.black) }
        if v.hasPrefix("url("), let open = v.firstIndex(of: "#"), let close = v.firstIndex(of: ")") {
            let id = String(v[v.index(after: open)..<close])
            if let g = ids[id], let stop = firstStop(g), let c = CSSValue.color(stop.attrs["stop-color"] ?? stopStyle(stop, "stop-color") ?? "") { return .some(c) }
            return .some(.gray)
        }
        if let c = CSSValue.color(v) ?? Self.named[v] { return .some(c) }
        return .none
    }

    private func firstStop(_ n: HNode) -> HNode? {
        for c in n.children { if c.tag == "stop" { return c }; if let s = firstStop(c) { return s } }
        return nil
    }

    private func stopStyle(_ n: HNode, _ name: String) -> String? { property(n, name) }

    private func property(_ n: HNode, _ name: String) -> String? {
        if let style = n.attrs["style"] {
            for d in StyleSheet.declarations(style) where d.name == name { return d.value }
        }
        return n.attrs[name]
    }

    private func number(_ n: HNode, _ name: String, _ fallback: CGFloat = 0) -> CGFloat {
        guard let s = n.attrs[name]?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return fallback }
        let digits = s.prefix { $0.isNumber || $0 == "." || $0 == "-" || $0 == "e" || $0 == "+" }
        return Double(digits).map { CGFloat($0) } ?? fallback
    }

    private func updated(_ p: Paint, _ n: HNode) -> Paint {
        var p = p
        if let c = color(property(n, "fill")) { p.fill = c }
        if let c = color(property(n, "stroke")) { p.stroke = c }
        if let w = property(n, "stroke-width").flatMap({ Double($0.filter { $0.isNumber || $0 == "." }) }) { p.strokeWidth = CGFloat(w) }
        if let o = property(n, "opacity").flatMap(Double.init) { p.opacity *= CGFloat(o) }
        if let o = property(n, "fill-opacity").flatMap(Double.init) { p.fillOpacity = CGFloat(o) }
        if let o = property(n, "stroke-opacity").flatMap(Double.init) { p.strokeOpacity = CGFloat(o) }
        if let s = property(n, "font-size").flatMap({ Double($0.filter { $0.isNumber || $0 == "." }) }) { p.fontSize = CGFloat(s) }
        if let a = property(n, "text-anchor") { p.anchor = a }
        if let w = property(n, "font-weight") { p.bold = w == "bold" || (Int(w) ?? 400) >= 600 }
        if let s = property(n, "font-style") { p.italic = s == "italic" }
        if property(n, "fill-rule") == "evenodd" { p.evenOdd = true }
        return p
    }

    private func draw(_ node: HNode, _ ctx: CGContext, _ inherited: Paint) {
        let paint = updated(inherited, node)
        if property(node, "display") == "none" || ["defs", "symbol", "clippath", "mask", "lineargradient", "radialgradient", "style", "title", "desc", "metadata"].contains(node.tag) { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if let t = node.attrs["transform"] { ctx.concatenate(Self.transform(t)) }
        switch node.tag {
        case "svg", "g", "a", "switch":
            for c in node.children where !c.isText { draw(c, ctx, paint) }
        case "rect":
            let r = CGRect(x: number(node, "x"), y: number(node, "y"), width: number(node, "width"), height: number(node, "height"))
            var rx = number(node, "rx", -1), ry = number(node, "ry", -1)
            if rx < 0 { rx = max(ry, 0) }; if ry < 0 { ry = rx }
            let path = rx > 0 || ry > 0 ? UIBezierPath(roundedRect: r, cornerRadius: min(rx, ry)).cgPath : CGPath(rect: r, transform: nil)
            paintPath(path, ctx, paint)
        case "circle":
            let r = number(node, "r"), cx = number(node, "cx"), cy = number(node, "cy")
            paintPath(CGPath(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r), transform: nil), ctx, paint)
        case "ellipse":
            let rx = number(node, "rx"), ry = number(node, "ry"), cx = number(node, "cx"), cy = number(node, "cy")
            paintPath(CGPath(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: 2 * rx, height: 2 * ry), transform: nil), ctx, paint)
        case "line":
            let p = CGMutablePath()
            p.move(to: CGPoint(x: number(node, "x1"), y: number(node, "y1")))
            p.addLine(to: CGPoint(x: number(node, "x2"), y: number(node, "y2")))
            var open = paint; open.fill = nil
            paintPath(p, ctx, open)
        case "polyline", "polygon":
            let v = (node.attrs["points"] ?? "").split(whereSeparator: { " ,\n\t".contains($0) }).compactMap { Double($0) }
            guard v.count >= 4 else { return }
            let p = CGMutablePath()
            p.move(to: CGPoint(x: v[0], y: v[1]))
            var i = 2
            while i + 1 < v.count { p.addLine(to: CGPoint(x: v[i], y: v[i + 1])); i += 2 }
            if node.tag == "polygon" { p.closeSubpath() }
            paintPath(p, ctx, paint)
        case "path":
            paintPath(Self.path(node.attrs["d"] ?? ""), ctx, paint)
        case "text":
            drawText(node, ctx, paint)
        default:
            break
        }
    }

    private func paintPath(_ path: CGPath, _ ctx: CGContext, _ p: Paint) {
        if let fill = p.fill {
            ctx.setAlpha(p.opacity * p.fillOpacity)
            ctx.addPath(path)
            ctx.setFillColor(fill.cgColor)
            ctx.fillPath(using: p.evenOdd ? .evenOdd : .winding)
        }
        if let stroke = p.stroke {
            ctx.setAlpha(p.opacity * p.strokeOpacity)
            ctx.addPath(path)
            ctx.setStrokeColor(stroke.cgColor)
            ctx.setLineWidth(p.strokeWidth)
            ctx.strokePath()
        }
    }

    private func drawText(_ node: HNode, _ ctx: CGContext, _ p: Paint) {
        let text = node.plainText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, let fill = p.fill ?? .black as UIColor? else { return }
        var traits: UIFontDescriptor.SymbolicTraits = []
        if p.bold { traits.insert(.traitBold) }
        if p.italic { traits.insert(.traitItalic) }
        let base = UIFont.systemFont(ofSize: p.fontSize)
        let font = base.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: p.fontSize) } ?? base
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fill.withAlphaComponent(p.opacity * p.fillOpacity)]
        let width = (text as NSString).size(withAttributes: attrs).width
        var x = number(node, "x"), y = number(node, "y")
        x += number(node, "dx"); y += number(node, "dy")
        if p.anchor == "middle" { x -= width / 2 } else if p.anchor == "end" { x -= width }
        // the SVG point is the baseline; drawing starts at the top of the line
        (text as NSString).draw(at: CGPoint(x: x, y: y - font.ascender), withAttributes: attrs)
    }

    // MARK: transforms and paths

    private static func transform(_ raw: String) -> CGAffineTransform {
        var t = CGAffineTransform.identity
        let s = raw as NSString
        let regex = try! NSRegularExpression(pattern: #"(\w+)\s*\(([^)]*)\)"#)
        for m in regex.matches(in: raw, range: NSRange(location: 0, length: s.length)) {
            let name = s.substring(with: m.range(at: 1))
            let v = s.substring(with: m.range(at: 2)).split(whereSeparator: { " ,".contains($0) }).compactMap { Double($0) }.map { CGFloat($0) }
            var step = CGAffineTransform.identity
            switch name {
            case "translate": step = CGAffineTransform(translationX: v.first ?? 0, y: v.count > 1 ? v[1] : 0)
            case "scale": step = CGAffineTransform(scaleX: v.first ?? 1, y: v.count > 1 ? v[1] : (v.first ?? 1))
            case "rotate":
                let a = (v.first ?? 0) * .pi / 180
                if v.count >= 3 { step = CGAffineTransform(translationX: v[1], y: v[2]).rotated(by: a).translatedBy(x: -v[1], y: -v[2]) } else { step = CGAffineTransform(rotationAngle: a) }
            case "matrix": if v.count == 6 { step = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]) }
            case "skewx": step = CGAffineTransform(a: 1, b: 0, c: tan((v.first ?? 0) * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewy": step = CGAffineTransform(a: 1, b: tan((v.first ?? 0) * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: break
            }
            t = step.concatenating(t)   // each one is applied inside the ones before it
        }
        return t
    }

    static func path(_ d: String) -> CGPath {
        let path = CGMutablePath()
        var tokens: [String] = []
        var current = ""
        for ch in d {
            if ch.isLetter && ch != "e" && ch != "E" {
                if !current.isEmpty { tokens.append(current); current = "" }
                tokens.append(String(ch))
            } else if ch == "," || ch == " " || ch == "\n" || ch == "\t" {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else if ch == "-" , !current.isEmpty, !(current.last == "e" || current.last == "E") {
                tokens.append(current); current = "-"
            } else if ch == ".", current.contains(".") {
                tokens.append(current); current = "."
            } else { current.append(ch) }
        }
        if !current.isEmpty { tokens.append(current) }
        var i = 0
        var cmd: Character = "M"
        var cur = CGPoint.zero, start = CGPoint.zero, lastControl: CGPoint?, lastQuad: CGPoint?
        func num() -> CGFloat { defer { i += 1 }; return i < tokens.count ? CGFloat(Double(tokens[i]) ?? 0) : 0 }
        func hasNumber() -> Bool { i < tokens.count && Double(tokens[i]) != nil }
        while i < tokens.count {
            if let c = tokens[i].first, tokens[i].count == 1, c.isLetter { cmd = c; i += 1 }
            let rel = cmd.isLowercase
            let ox = rel ? cur.x : 0, oy = rel ? cur.y : 0
            switch Character(cmd.uppercased()) {
            case "M":
                cur = CGPoint(x: num() + ox, y: num() + oy); start = cur; path.move(to: cur); lastControl = nil; lastQuad = nil
                cmd = rel ? "l" : "L"
            case "L": cur = CGPoint(x: num() + ox, y: num() + oy); path.addLine(to: cur); lastControl = nil; lastQuad = nil
            case "H": cur = CGPoint(x: num() + ox, y: cur.y); path.addLine(to: cur); lastControl = nil; lastQuad = nil
            case "V": cur = CGPoint(x: cur.x, y: num() + oy); path.addLine(to: cur); lastControl = nil; lastQuad = nil
            case "C":
                let c1 = CGPoint(x: num() + ox, y: num() + oy), c2 = CGPoint(x: num() + ox, y: num() + oy), e = CGPoint(x: num() + ox, y: num() + oy)
                path.addCurve(to: e, control1: c1, control2: c2); lastControl = c2; lastQuad = nil; cur = e
            case "S":
                let c1 = lastControl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let c2 = CGPoint(x: num() + ox, y: num() + oy), e = CGPoint(x: num() + ox, y: num() + oy)
                path.addCurve(to: e, control1: c1, control2: c2); lastControl = c2; lastQuad = nil; cur = e
            case "Q":
                let c = CGPoint(x: num() + ox, y: num() + oy), e = CGPoint(x: num() + ox, y: num() + oy)
                path.addQuadCurve(to: e, control: c); lastQuad = c; lastControl = nil; cur = e
            case "T":
                let c = lastQuad.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let e = CGPoint(x: num() + ox, y: num() + oy)
                path.addQuadCurve(to: e, control: c); lastQuad = c; lastControl = nil; cur = e
            case "A":
                let rx = num(), ry = num(), rot = num(), large = num() != 0, sweep = num() != 0
                let e = CGPoint(x: num() + ox, y: num() + oy)
                addArc(path, from: cur, to: e, rx: rx, ry: ry, rotation: rot, large: large, sweep: sweep)
                cur = e; lastControl = nil; lastQuad = nil
            case "Z": path.closeSubpath(); cur = start; lastControl = nil; lastQuad = nil
            default: i += 1
            }
            if !hasNumber(), i < tokens.count, tokens[i].count == 1, tokens[i].first?.isLetter == true { continue }
        }
        return path
    }

    // an elliptical arc as curves: the endpoint form of SVG turned into a centre and angles, then cut into quarter turns
    private static func addArc(_ path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, rx rx0: CGFloat, ry ry0: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool) {
        var rx = abs(rx0), ry = abs(ry0)
        if rx == 0 || ry == 0 || p0 == p1 { path.addLine(to: p1); return }
        let phi = rotation * .pi / 180, cosP = cos(phi), sinP = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosP * dx + sinP * dy, y1 = -sinP * dx + cosP * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 { rx *= sqrt(lambda); ry *= sqrt(lambda) }
        let num = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let den = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var coef = den == 0 ? 0 : sqrt(max(num / den, 0))
        if large == sweep { coef = -coef }
        let cxp = coef * rx * y1 / ry, cyp = -coef * ry * x1 / rx
        let cx = cosP * cxp - sinP * cyp + (p0.x + p1.x) / 2, cy = sinP * cxp + cosP * cyp + (p0.y + p1.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let a = atan2(ux * vy - uy * vx, ux * vx + uy * vy)
            return a
        }
        let theta1 = angle(1, 0, (x1 - cxp) / rx, (y1 - cyp) / ry)
        var delta = angle((x1 - cxp) / rx, (y1 - cyp) / ry, (-x1 - cxp) / rx, (-y1 - cyp) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi } else if sweep, delta < 0 { delta += 2 * .pi }
        let segments = max(Int(ceil(abs(delta) / (.pi / 2))), 1)
        let step = delta / CGFloat(segments)
        let t = 4 / 3 * tan(step / 4)
        var a = theta1
        for _ in 0..<segments {
            let cosA = cos(a), sinA = sin(a), cosB = cos(a + step), sinB = sin(a + step)
            func map(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cosP * rx * x - sinP * ry * y + cx, y: sinP * rx * x + cosP * ry * y + cy) }
            path.addCurve(to: map(cosB, sinB), control1: map(cosA - t * sinA, sinA + t * cosA), control2: map(cosB + t * sinB, sinB - t * cosB))
            a += step
        }
    }

    private static let named: [String: UIColor] = [
        "yellow": UIColor(red: 1, green: 1, blue: 0, alpha: 1), "cyan": UIColor(red: 0, green: 1, blue: 1, alpha: 1), "magenta": UIColor(red: 1, green: 0, blue: 1, alpha: 1),
        "pink": UIColor(red: 1, green: 0.75, blue: 0.8, alpha: 1), "gold": UIColor(red: 1, green: 0.84, blue: 0, alpha: 1), "teal": UIColor(red: 0, green: 0.5, blue: 0.5, alpha: 1),
        "lime": UIColor(red: 0, green: 1, blue: 0, alpha: 1), "olive": UIColor(red: 0.5, green: 0.5, blue: 0, alpha: 1), "aqua": UIColor(red: 0, green: 1, blue: 1, alpha: 1),
        "fuchsia": UIColor(red: 1, green: 0, blue: 1, alpha: 1), "darkgray": UIColor(white: 0.66, alpha: 1), "lightgray": UIColor(white: 0.83, alpha: 1), "lightgrey": UIColor(white: 0.83, alpha: 1),
        "darkgrey": UIColor(white: 0.66, alpha: 1), "crimson": UIColor(red: 0.86, green: 0.08, blue: 0.24, alpha: 1), "indigo": UIColor(red: 0.29, green: 0, blue: 0.51, alpha: 1),
    ]
}
