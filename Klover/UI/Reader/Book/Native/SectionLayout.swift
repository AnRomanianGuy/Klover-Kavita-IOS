import UIKit
import CoreText

// A section cut into pages. Core Text does the line breaking and finds where each page ends; none of it needs the main
// thread, so a section is ready by the time the reader gets to it.
nonisolated final class SectionLayout: @unchecked Sendable {
    let section: BookSection
    let typo: BookTypography
    private let setter: CTFramesetter
    private(set) var starts: [Int] = []
    private let size: CGSize
    private let frames = NSCache<NSNumber, FrameBox>()
    private let images = NSCache<NSNumber, UIImage>()
    private static let queue = DispatchQueue(label: "klover.pages", qos: .userInitiated)

    final class FrameBox { let frame: CTFrame; init(_ f: CTFrame) { frame = f } }

    // a picture or a big letter that the text flows round, where it stands on its page (in the text box's own coordinates, y down)
    struct PlacedFloat { let attachment: BookAttachment; let rect: CGRect; let index: Int }

    private struct PageSpec { var exclusions: [CGRect] = []; var floats: [PlacedFloat] = [] }
    private var specs: [PageSpec] = []
    private let anchors: [(index: Int, attachment: BookAttachment)]

    init(section: BookSection, typography: BookTypography) {
        self.section = section
        typo = typography
        setter = CTFramesetterCreateWithAttributedString(section.attributed)
        // columns are laid out as a horizontal page as wide as the screen is tall, and turned when drawn
        size = section.vertical ? CGSize(width: typography.textRect.height, height: typography.textRect.width) : typography.textRect.size
        var found: [(Int, BookAttachment)] = []
        if section.hasFloats {
            section.attributed.enumerateAttribute(.klAttachment, in: NSRange(location: 0, length: section.attributed.length), options: []) { v, r, _ in
                if let att = v as? BookAttachment, att.float != nil { found.append((r.location, att)) }
            }
        }
        anchors = found
        frames.countLimit = 8
        images.countLimit = 5
        paginate()
    }

    // the text's box with the places the floats stand cut out of it
    private func path(excluding rects: [CGRect]) -> (CGPath, CFDictionary?) {
        let p = CGMutablePath()
        p.addRect(CGRect(origin: .zero, size: size))
        for r in rects { p.addRect(r) }
        let options = rects.isEmpty ? nil : [kCTFramePathFillRuleAttributeName: CTFramePathFillRule.evenOdd.rawValue] as CFDictionary
        return (p, options)
    }

    private func makeFrame(at loc: Int, length: Int, excluding rects: [CGRect]) -> CTFrame {
        let (p, options) = path(excluding: rects)
        return CTFramesetterCreateFrame(setter, CFRange(location: loc, length: length), p, options)
    }

    private func paginate() {
        let n = section.attributed.length
        var loc = 0
        let breaks = section.breaks
        while loc < n {
            var spec = PageSpec()
            var frame = makeFrame(at: loc, length: 0, excluding: [])
            var visible = CTFrameGetVisibleStringRange(frame).length
            // the floats whose place is on this page: each is set where its paragraph begins, and the text is laid out again round it
            var tries = 0
            while tries < 4, let anchor = anchors.first(where: { a in a.index >= loc && a.index < loc + max(visible, 1) && !spec.floats.contains { $0.index == a.index } }) {
                tries += 1
                guard let top = lineTop(of: anchor.index, in: frame) else { break }
                let att = anchor.attachment
                let room = size.height - top
                var w = att.size.width, h = att.size.height
                if h > room, room > 40 { let k = room / h; w *= k; h = room }
                let side = att.float ?? .left
                let rect = CGRect(x: side == .right ? size.width - w : 0, y: top, width: w, height: h)
                let gap = att.gap
                // in Core Text's own plane (y up): the float, and room beside and below it
                let hole = CGRect(x: side == .right ? rect.minX - gap : rect.minX, y: size.height - rect.maxY - gap * 0.5, width: w + gap, height: h + gap * 0.5 + 1)
                spec.exclusions.append(hole)
                spec.floats.append(PlacedFloat(attachment: att, rect: rect, index: anchor.index))
                frame = makeFrame(at: loc, length: 0, excluding: spec.exclusions)
                visible = CTFrameGetVisibleStringRange(frame).length
            }
            // a page the book asks for cuts this one short
            if let cut = breaks.first(where: { $0 > loc && $0 < loc + visible }) { visible = cut - loc }
            specs.append(spec)
            starts.append(loc)
            loc += max(visible, 1)
        }
        if starts.isEmpty { starts = [0]; specs = [PageSpec()] }
        starts.append(n)
    }

    // the top of the line a character is on, measured down from the top of the text's box
    private func lineTop(of index: Int, in frame: CTFrame) -> CGFloat? {
        guard let lines = CTFrameGetLines(frame) as? [CTLine] else { return nil }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        for (i, line) in lines.enumerated() {
            let r = CTLineGetStringRange(line)
            guard index >= r.location, index < r.location + max(r.length, 1) else { continue }
            var ascent: CGFloat = 0, descent: CGFloat = 0
            _ = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            return max(size.height - (origins[i].y + ascent), 0)
        }
        return nil
    }

    func floats(ofPage p: Int) -> [PlacedFloat] { specs.indices.contains(p) ? specs[p].floats : [] }

    var pageCount: Int { starts.count - 1 }

    func range(ofPage p: Int) -> NSRange {
        let i = min(max(p, 0), pageCount - 1)
        return NSRange(location: starts[i], length: starts[i + 1] - starts[i])
    }

    func frame(ofPage p: Int) -> CTFrame {
        let i = min(max(p, 0), pageCount - 1)
        if let hit = frames.object(forKey: NSNumber(value: i)) { return hit.frame }
        // the page's own stretch of text: a forced break must not let the lines run on past it
        let frame = makeFrame(at: starts[i], length: starts[i + 1] - starts[i], excluding: specs[i].exclusions)
        frames.setObject(FrameBox(frame), forKey: NSNumber(value: i))
        return frame
    }

    // the size of the frame the lines are laid out in (the page's text box, or that box turned)
    var frameSize: CGSize { size }

    // where the text bitmap of a page sits on the page: the text's own box and a little more, for a hyphen hung in the margin
    var imageRect: CGRect {
        typo.textRect.insetBy(dx: -24, dy: -10).intersection(CGRect(origin: .zero, size: typo.page))
    }

    func cachedImage(page p: Int) -> UIImage? { images.object(forKey: NSNumber(value: p)) }

    // the text of a page as a picture, made away from the main thread when it can be, so showing the page is only handing it over
    func image(page p: Int, scale: CGFloat) -> UIImage {
        if let hit = cachedImage(page: p) { return hit }
        let area = imageRect
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: area.size, format: format).image { rc in
            let ctx = rc.cgContext
            if section.vertical {
                // the frame is turned a quarter turn clockwise about the top right of the text's box: its lines stack from the right edge
                // towards the left, and the text runs down each one
                ctx.translateBy(x: typo.textRect.maxX - area.minX, y: typo.textRect.minY - area.minY)
                ctx.rotate(by: .pi / 2)
                ctx.translateBy(x: 0, y: size.height)
            } else {
                ctx.translateBy(x: typo.textRect.minX - area.minX, y: typo.textRect.minY - area.minY + typo.textRect.height)
            }
            ctx.scaleBy(x: 1, y: -1)
            ctx.textMatrix = .identity
            let frame = self.frame(ofPage: p)
            FrameDraw.draw(frame, in: ctx, shifted: section.shifted, vertical: section.vertical, english: section.english, text: section.attributed.string as NSString)
            if !section.vertical { self.drawHyphens(frame, in: ctx) }
        }
        images.setObject(image, forKey: NSNumber(value: p))
        return image
    }

    func prerender(page p: Int, scale: CGFloat) {
        guard p >= 0, p < pageCount, cachedImage(page: p) == nil else { return }
        Self.queue.async { [self] in _ = image(page: p, scale: scale) }
    }

    // A line that ends where a long word was cut gets its hyphen, hung just past the margin so the text keeps its edge.
    private func drawHyphens(_ frame: CTFrame, in ctx: CGContext) {
        guard !section.shy.isEmpty, let lines = CTFrameGetLines(frame) as? [CTLine] else { return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        let attributed = section.attributed
        let ns = attributed.string as NSString
        for (i, line) in lines.enumerated() {
            let r = CTLineGetStringRange(line)
            guard r.length > 0, ns.character(at: r.location + r.length - 1) == 0x00AD else { continue }
            var attrs = attributed.attributes(at: r.location + r.length - 1, effectiveRange: nil)
            attrs[.klLink] = nil
            let hyphen = CTLineCreateWithAttributedString(NSAttributedString(string: "-", attributes: attrs))
            ctx.textPosition = CGPoint(x: origins[i].x + CTLineGetTypographicBounds(line, nil, nil, nil), y: origins[i].y)
            CTLineDraw(hyphen, ctx)
        }
    }

    // the page a place in the laid-out string is on
    func page(ofLayout index: Int) -> Int {
        var lo = 0, hi = pageCount - 1, found = 0
        while lo <= hi { let mid = (lo + hi) / 2; if starts[mid] <= index { found = mid; lo = mid + 1 } else { hi = mid - 1 } }
        return found
    }

    func page(ofPlain offset: Int) -> Int { page(ofLayout: section.layout(fromPlain: offset)) }

    // the first character on a page, as the rest of the app counts them
    func plainOffset(ofPage p: Int) -> Int { section.plain(fromLayout: starts[min(max(p, 0), pageCount - 1)]) }
}
