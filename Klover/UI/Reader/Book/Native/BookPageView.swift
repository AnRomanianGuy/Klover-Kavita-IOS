import UIKit
import CoreText
import NaturalLanguage

struct BookMark: Equatable {
    enum Kind: Equatable { case highlight(color: Int, id: Int64), search, searchActive, speech }
    var kind: Kind
    var range: Range<Int>
}

// What a page asks of the reader around it.
@MainActor
protocol BookPageHost: AnyObject {
    var background: UIColor { get }
    var accent: UIColor { get }
    func marks(forSection section: Int) -> [BookMark]
    func image(src: String, maxPixel: CGFloat, ready: @escaping () -> Void) -> UIImage?
    func tapped(x: CGFloat, y: CGFloat)
    func linked(_ link: LinkInfo, in section: BookSection)
    func openImage(src: String)
    func tappedHighlight(_ id: Int64)
    func selectionChanged(_ info: SelectionInfo?)
    func menuActions() -> [UIMenuElement]
    func setPaging(_ on: Bool)
    var selectionToken: Int { get }
}

// One page of text, drawn by Core Text. It also knows where every character sits, which is what taps, links, selection
// and the marks behind the text need.
@MainActor
final class BookPageView: UIView, UIEditMenuInteractionDelegate, UIGestureRecognizerDelegate {
    private(set) var layout: SectionLayout?
    private(set) var sectionIndex = 0
    private(set) var pageIndex = 0
    weak var host: BookPageHost?

    private var selection: Range<Int>?            // laid-out string indices
    private var anchorWord: Range<Int>?
    private var menu: UIEditMenuInteraction!
    private let startHandle = SelectionHandle(start: true)
    private let endHandle = SelectionHandle(start: false)
    private var seenToken = 0
    private let textLayer = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
        textLayer.contentsGravity = .resize
        textLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer.addSublayer(textLayer)
        menu = UIEditMenuInteraction(delegate: self)
        addInteraction(menu)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        addGestureRecognizer(tap)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.32
        hold.delegate = self
        addGestureRecognizer(hold)
        for h in [startHandle, endHandle] {
            h.isHidden = true
            addSubview(h)
            h.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(layout: SectionLayout?, section: Int, page: Int, host: BookPageHost) {
        self.host = host
        self.layout = layout
        sectionIndex = section
        pageIndex = page
        backgroundColor = host.background
        seenToken = host.selectionToken
        cachedLines = nil
        cachedBoxes = nil
        showText()
        clearSelection(notify: false)
        setNeedsDisplay()
    }

    // the page's text, as the picture made ahead of time (or now, if the page was asked for before there was time)
    private func showText() {
        guard let layout else { textLayer.contents = nil; return }
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        textLayer.contentsScale = scale
        textLayer.frame = layout.imageRect
        textLayer.contents = layout.image(page: pageIndex, scale: scale).cgImage
        layout.prerender(page: pageIndex + 1, scale: scale)
        layout.prerender(page: pageIndex - 1, scale: scale)
    }

    func refresh() {
        if let host, host.selectionToken != seenToken { seenToken = host.selectionToken; clearSelection(notify: false) }
        backgroundColor = host?.background
        setNeedsDisplay()
    }

    private var textRect: CGRect { layout?.typo.textRect ?? .zero }

    // In columns the lines are measured in the frame they were laid out in, a page turned a quarter turn: along a line runs down the
    // page, and from one line to the next runs from the right edge to the left. These put a place or a box in the page, and back.
    private var turned: Bool { layout?.section.vertical == true }

    private func viewRect(_ r: CGRect) -> CGRect {
        guard turned else { return r }
        let t = textRect
        return CGRect(x: t.maxX - r.maxY, y: t.minY + r.minX, width: r.height, height: r.width)
    }

    private func framePoint(_ p: CGPoint) -> CGPoint {
        guard turned else { return p }
        let t = textRect
        return CGPoint(x: p.y - t.minY, y: t.maxX - p.x)
    }

    // MARK: geometry

    private struct LineInfo { var line: CTLine; var origin: CGPoint; var range: NSRange; var ascent: CGFloat; var descent: CGFloat; var width: CGFloat }

    private var cachedLines: [LineInfo]?
    private var cachedBoxes: [AttachmentBox]?

    private struct AttachmentBox { var rect: CGRect; var attachment: BookAttachment; var location: Int }

    // the lines of the page in view coordinates, the origin being the left end of the baseline
    private func lines() -> [LineInfo] {
        if let cachedLines { return cachedLines }
        let made = makeLines()
        cachedLines = made
        return made
    }

    // pictures and rules on the page, found once
    private func attachmentBoxes() -> [AttachmentBox] {
        if let cachedBoxes { return cachedBoxes }
        var boxes: [AttachmentBox] = []
        if let layout {
            let r = layout.range(ofPage: pageIndex)
            let has = (layout.section.attributed.string as NSString).range(of: "\u{FFFC}", options: [], range: r).location != NSNotFound
            if has {
                for l in lines() {
                    guard let runs = CTLineGetGlyphRuns(l.line) as? [CTRun] else { continue }
                    for run in runs {
                        guard let att = (CTRunGetAttributes(run) as NSDictionary)[NSAttributedString.Key.klAttachment] as? BookAttachment, att.float == nil else { continue }
                        var position = CGPoint.zero
                        CTRunGetPositions(run, CFRange(location: 0, length: 1), &position)
                        boxes.append(AttachmentBox(rect: viewRect(CGRect(x: l.origin.x + position.x, y: l.origin.y - att.size.height, width: att.size.width, height: att.size.height)),
                                                   attachment: att, location: CTRunGetStringRange(run).location))
                    }
                }
            }
        }
        // what the text flows round stands where the page put it
        if let layout {
            let origin = layout.typo.textRect.origin
            for f in layout.floats(ofPage: pageIndex) {
                boxes.append(AttachmentBox(rect: f.rect.offsetBy(dx: origin.x, dy: origin.y), attachment: f.attachment, location: f.index))
            }
        }
        cachedBoxes = boxes
        return boxes
    }

    private func makeLines() -> [LineInfo] {
        guard let layout else { return [] }
        let frame = layout.frame(ofPage: pageIndex)
        guard let ctLines = CTFrameGetLines(frame) as? [CTLine], !ctLines.isEmpty else { return [] }
        var origins = [CGPoint](repeating: .zero, count: ctLines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        // columns: the frame's own plane, with its top left as the origin
        let r = turned ? CGRect(origin: .zero, size: layout.frameSize) : layout.typo.textRect
        return ctLines.enumerated().map { i, line in
            var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
            let w = CTLineGetTypographicBounds(line, &a, &d, &l)
            let range = CTLineGetStringRange(line)
            return LineInfo(line: line, origin: CGPoint(x: r.minX + origins[i].x, y: r.minY + r.height - origins[i].y), range: NSRange(location: range.location, length: range.length), ascent: a, descent: d, width: w)
        }
    }

    // rectangles covering a stretch of the laid-out string on this page
    private func rects(for range: Range<Int>, lines: [LineInfo]) -> [CGRect] {
        var out: [CGRect] = []
        for l in lines {
            let a = max(range.lowerBound, l.range.location), b = min(range.upperBound, l.range.location + l.range.length)
            guard a < b else { continue }
            var x1 = CTLineGetOffsetForStringIndex(l.line, a, nil), x2 = CTLineGetOffsetForStringIndex(l.line, b, nil)
            if x2 < x1 { swap(&x1, &x2) }
            out.append(viewRect(CGRect(x: l.origin.x + x1, y: l.origin.y - l.ascent, width: max(x2 - x1, 1), height: l.ascent + l.descent)))
        }
        return out
    }

    private func index(at viewPoint: CGPoint, lines: [LineInfo]) -> (index: Int, inside: Bool)? {
        guard !lines.isEmpty else { return nil }
        let point = framePoint(viewPoint)
        var best = lines[0], bestDistance = CGFloat.greatestFiniteMagnitude
        for l in lines {
            let top = l.origin.y - l.ascent, bottom = l.origin.y + l.descent
            let d = point.y < top ? top - point.y : (point.y > bottom ? point.y - bottom : 0)
            if d < bestDistance { bestDistance = d; best = l }
        }
        let i = CTLineGetStringIndexForPosition(best.line, CGPoint(x: point.x - best.origin.x, y: 0))
        let inside = bestDistance == 0 && point.x >= best.origin.x - 4 && point.x <= best.origin.x + best.width + 4
        return (max(min(i, best.range.location + best.range.length), best.range.location), inside)
    }

    // MARK: drawing

    override func draw(_ rect: CGRect) {
        guard UIGraphicsGetCurrentContext() != nil, let layout, let host else { return }
        let lines = lines()
        let section = layout.section
        // marks sit behind the text
        for mark in host.marks(forSection: sectionIndex) {
            let a = section.layout(fromPlain: mark.range.lowerBound), b = section.layout(fromPlain: mark.range.upperBound)
            guard b > a else { continue }
            let color: UIColor
            switch mark.kind {
            case .highlight(let c, _): color = UIColor(hex: highlightColors[min(max(c, 0), highlightColors.count - 1)].hex).withAlphaComponent(0.5)
            case .search: color = UIColor(red: 1, green: 0.84, blue: 0, alpha: 0.45)
            case .searchActive: color = UIColor(red: 1, green: 0.58, blue: 0, alpha: 0.75)
            case .speech: color = UIColor(red: 0.43, green: 0.59, blue: 1, alpha: 0.4)
            }
            color.setFill()
            for r in rects(for: a..<b, lines: lines) { UIBezierPath(roundedRect: r.insetBy(dx: -1, dy: 0), cornerRadius: 3).fill() }
        }
        if let selection {
            host.accent.withAlphaComponent(0.3).setFill()
            for r in rects(for: selection, lines: lines) { UIBezierPath(roundedRect: r, cornerRadius: 2).fill() }
        }
        // pictures and rules
        for box in attachmentBoxes() {
            let r = box.rect
            switch box.attachment.kind {
            case .rule:
                layout.typo.text.withAlphaComponent(0.35).setFill()
                if r.height > r.width {
                    UIBezierPath(rect: CGRect(x: r.midX, y: r.minY + r.height * 0.2, width: 1, height: r.height * 0.6)).fill()
                } else {
                    UIBezierPath(rect: CGRect(x: r.minX + r.width * 0.2, y: r.midY, width: r.width * 0.6, height: 1)).fill()
                }
            case .letter(let letter):
                letter.draw(at: CGPoint(x: r.minX, y: r.minY + box.attachment.letterDrop))
            case .vector(let doc):
                doc.image(size: r.size, scale: window?.screen.scale ?? UIScreen.main.scale).draw(in: r)
            case .table(let slice):
                let scale = window?.screen.scale ?? UIScreen.main.scale
                slice.draw(in: r, color: layout.typo.text, scale: scale) { src, px in host.image(src: src, maxPixel: px, ready: { [weak self] in self?.setNeedsDisplay() }) }
            case .image(let src):
                let px = max(r.width, r.height) * (window?.screen.scale ?? UIScreen.main.scale)
                if let image = host.image(src: src, maxPixel: px, ready: { [weak self] in self?.setNeedsDisplay() }) {
                    image.draw(in: r)
                } else {
                    layout.typo.text.withAlphaComponent(0.08).setFill()
                    UIBezierPath(roundedRect: r, cornerRadius: 4).fill()
                }
            }
        }
    }

    // MARK: taps

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is SelectionHandle)
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let host, let layout else { return }
        let p = g.location(in: self)
        if selection != nil { clearSelection(notify: true); return }
        let lines = lines()
        // a picture or a rule
        for box in attachmentBoxes() where box.rect.contains(p) {
            guard case .image(let src) = box.attachment.kind else { continue }
            if let link = layout.section.attributed.attribute(.klLink, at: box.location, effectiveRange: nil) as? Int { host.linked(layout.section.links[link], in: layout.section); return }
            host.openImage(src: src); return
        }
        if let hit = index(at: p, lines: lines), hit.inside {
            if let link = layout.section.attributed.attribute(.klLink, at: min(hit.index, layout.section.attributed.length - 1), effectiveRange: nil) as? Int {
                host.linked(layout.section.links[link], in: layout.section); return
            }
            let plain = layout.section.plain(fromLayout: hit.index)
            if let mark = host.marks(forSection: sectionIndex).first(where: { if case .highlight = $0.kind { return $0.range.contains(plain) }; return false }),
               case .highlight(_, let id) = mark.kind { host.tappedHighlight(id); return }
        }
        // a page beside another is one half of a spread: the taps are measured over the whole screen
        let whole = max(window?.bounds.width ?? bounds.width, 1)
        let inWindow = convert(p, to: nil).x
        host.tapped(x: inWindow / whole, y: p.y / max(bounds.height, 1))
    }

    // MARK: selection

    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard let layout else { return }
        let p = g.location(in: self)
        switch g.state {
        case .began:
            let lines = lines()
            guard let hit = index(at: p, lines: lines), let word = wordRange(around: hit.index, in: layout) else { return }
            host?.setPaging(false)
            anchorWord = word
            selection = word
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            updateHandles()
            setNeedsDisplay()
        case .changed:
            guard let anchor = anchorWord, let hit = index(at: p, lines: lines()), let word = wordRange(around: hit.index, in: layout) else { return }
            selection = min(anchor.lowerBound, word.lowerBound)..<max(anchor.upperBound, word.upperBound)
            updateHandles()
            setNeedsDisplay()
        case .ended, .cancelled:
            host?.setPaging(true)
            reportSelection(show: true)
        default: break
        }
    }

    private func wordRange(around index: Int, in layout: SectionLayout) -> Range<Int>? {
        let ns = layout.section.attributed.string as NSString
        guard ns.length > 0 else { return nil }
        let i = min(max(index, 0), ns.length - 1)
        let para = ns.paragraphRange(for: NSRange(location: i, length: 0))
        let text = ns.substring(with: para)
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        let rel = String.Index(utf16Offset: i - para.location, in: text)
        var found: Range<Int>?
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { r, _ in
            if r.contains(rel) || r.upperBound == rel {
                found = (para.location + r.lowerBound.utf16Offset(in: text))..<(para.location + r.upperBound.utf16Offset(in: text))
                return false
            }
            return true
        }
        guard var range = found else { return nil }
        // the soft hyphens of a hyphenated word are part of it
        let hyphens = layout.section.shy
        if hyphens.contains(range.upperBound), range.upperBound < ns.length { range = range.lowerBound..<(range.upperBound + 1) }
        return range
    }

    private func updateHandles() {
        guard let selection, let layout else { startHandle.isHidden = true; endHandle.isHidden = true; return }
        _ = layout
        let rs = rects(for: selection, lines: lines())
        guard let first = rs.first, let last = rs.last else { return }
        startHandle.place(x: first.minX, top: first.minY, height: first.height)
        endHandle.place(x: last.maxX, top: last.minY, height: last.height)
        startHandle.isHidden = false
        endHandle.isHidden = false
        startHandle.tintColor = host?.accent
        endHandle.tintColor = host?.accent
    }

    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        guard let handle = g.view as? SelectionHandle, let selection, let layout else { return }
        let p = g.location(in: self)
        // the finger is above the first line or below the last, so the line it means is a little further in
        let probe = CGPoint(x: p.x, y: p.y + handle.lineHeight * (handle.isStart ? 0.6 : -0.6))
        if g.state == .began { menu.dismissMenu(); host?.setPaging(false) }
        guard let hit = index(at: probe, lines: lines()) else { return }
        var a = selection.lowerBound, b = selection.upperBound
        if handle.isStart { a = min(hit.index, b - 1) } else { b = max(hit.index, a + 1) }
        // whole words, as the system's own selection does
        if handle.isStart, let w = wordRange(around: a, in: layout) { a = w.lowerBound }
        if !handle.isStart, let w = wordRange(around: max(b - 1, 0), in: layout) { b = w.upperBound }
        self.selection = a..<max(b, a + 1)
        updateHandles()
        setNeedsDisplay()
        if g.state == .ended || g.state == .cancelled { host?.setPaging(true); reportSelection(show: true) }
    }

    private func reportSelection(show: Bool) {
        guard let selection, let layout, let host else { return }
        let section = layout.section
        let from = section.plain(fromLayout: selection.lowerBound), until = section.plain(fromLayout: selection.upperBound)
        let text = section.nsText.substring(with: NSRange(location: from, length: max(until - from, 0)))
        let rs = rects(for: selection, lines: lines())
        let union = rs.dropFirst().reduce(rs.first ?? .zero) { $0.union($1) }
        host.selectionChanged(SelectionInfo(from: from, until: until, text: text, rect: union))
        if show { menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: CGPoint(x: union.midX, y: union.minY))) }
    }

    func clearSelection(notify: Bool) {
        let had = selection != nil
        selection = nil
        anchorWord = nil
        startHandle.isHidden = true
        endHandle.isHidden = true
        if had { setNeedsDisplay(); menu?.dismissMenu() }
        if notify, had { host?.selectionChanged(nil) }
    }

    // a selection made by the reader's own "wider" buttons, or restored from the model
    func select(plain range: Range<Int>) {
        guard let layout else { return }
        let r = layout.section.layout(fromPlain: range.lowerBound)..<layout.section.layout(fromPlain: range.upperBound)
        let pageRange = layout.range(ofPage: pageIndex)
        let a = max(r.lowerBound, pageRange.location), b = min(r.upperBound, pageRange.location + pageRange.length)
        selection = a < b ? a..<b : nil
        updateHandles()
        setNeedsDisplay()
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let selection, let layout else { return nil }
        let section = layout.section
        let from = section.plain(fromLayout: selection.lowerBound), until = section.plain(fromLayout: selection.upperBound)
        let text = section.nsText.substring(with: NSRange(location: from, length: max(until - from, 0)))
        var items: [UIMenuElement] = host?.menuActions() ?? []
        items.append(UIAction(title: String(localized: "Copy"), image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = text })
        items.append(UIAction(title: String(localized: "Look Up"), image: UIImage(systemName: "character.book.closed")) { [weak self] _ in self?.lookUp(text) })
        items.append(UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.share(text) })
        return UIMenu(children: items)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        guard let selection else { return .zero }
        let rs = rects(for: selection, lines: lines())
        return rs.dropFirst().reduce(rs.first ?? .zero) { $0.union($1) }
    }

    private func lookUp(_ text: String) {
        guard let vc = nearestViewController else { return }
        var top = vc
        while let p = top.presentedViewController { top = p }
        top.present(UIReferenceLibraryViewController(term: text), animated: true)
    }

    private func share(_ text: String) {
        guard let vc = nearestViewController else { return }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = self
        sheet.popoverPresentationController?.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1)
        vc.present(sheet, animated: true)
    }

    private var nearestViewController: UIViewController? {
        var r: UIResponder? = self
        while let n = r?.next { if let vc = n as? UIViewController { return vc }; r = n }
        return nil
    }
}

// the grip at either end of a selection
final class SelectionHandle: UIView {
    let isStart: Bool
    private(set) var lineHeight: CGFloat = 20
    private let stem = UIView()
    private let knob = UIView()

    init(start: Bool) {
        isStart = start
        super.init(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        addSubview(stem)
        addSubview(knob)
        knob.layer.cornerRadius = 5
        isOpaque = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func tintColorDidChange() { stem.backgroundColor = tintColor; knob.backgroundColor = tintColor }

    // the grip is centred on the edge of the selection: a knob above the first line, or below the last one
    func place(x: CGFloat, top: CGFloat, height: CGFloat) {
        lineHeight = height
        frame = CGRect(x: x - 22, y: top - 16, width: 44, height: height + 32)
        stem.frame = CGRect(x: 21, y: 16, width: 2, height: height)
        knob.frame = CGRect(x: 17, y: isStart ? 16 - 8 : 16 + height - 2, width: 10, height: 10)
        tintColorDidChange()
    }
}

extension UIColor {
    convenience init(hex: String) {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
