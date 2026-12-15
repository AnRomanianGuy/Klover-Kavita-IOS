import UIKit
import CoreText

// A table laid out as a grid and drawn as a picture: the page treats each group of rows as one line of a given height, and this draws
// what is in it. The cells hold ordinary book text (bold headers, links, pictures), laid out by Core Text in the width of their column.
nonisolated final class TableSlice: @unchecked Sendable {
    struct Cell {
        let rect: CGRect                // the whole cell, in the coordinates of its group of rows
        let text: NSAttributedString
        let frame: CTFrame
        let content: CGRect             // where the text sits inside the cell
        let background: UIColor?
        let border: UIColor?
    }

    let cells: [Cell]
    let width: CGFloat
    let height: CGFloat                 // of this slice
    let offsetY: CGFloat                // how far down the group this slice starts
    let groupHeight: CGFloat
    let grid: Bool

    init(cells: [Cell], width: CGFloat, height: CGFloat, offsetY: CGFloat, groupHeight: CGFloat, grid: Bool) {
        self.cells = cells; self.width = width; self.height = height; self.offsetY = offsetY; self.groupHeight = groupHeight; self.grid = grid
    }

    func slice(from y: CGFloat, height h: CGFloat) -> TableSlice {
        TableSlice(cells: cells, width: width, height: h, offsetY: y, groupHeight: groupHeight, grid: grid)
    }

    // the picture provider gives a book picture for a source, at a size in pixels
    func draw(in rect: CGRect, color: UIColor, scale: CGFloat, image: (String, CGFloat) -> UIImage?) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.translateBy(x: rect.minX, y: rect.minY - offsetY)
        for cell in cells where cell.rect.maxY > offsetY && cell.rect.minY < offsetY + height {
            if let bg = cell.background { bg.setFill(); UIBezierPath(rect: cell.rect).fill() }
            if grid {
                (cell.border ?? color.withAlphaComponent(0.45)).setStroke()
                let path = UIBezierPath(rect: cell.rect.insetBy(dx: 0.25, dy: 0.25))
                path.lineWidth = 0.7
                path.stroke()
            }
            drawText(cell, ctx, scale, image)
        }
        if !grid {
            // no lines asked for: a light rule under the rows keeps a table readable
            color.withAlphaComponent(0.22).setFill()
            var seen = Set<Int>()
            for cell in cells {
                let bottom = Int(cell.rect.maxY.rounded())
                if seen.insert(bottom).inserted { UIBezierPath(rect: CGRect(x: 0, y: CGFloat(bottom) - 0.5, width: width, height: 0.5)).fill() }
            }
        }
        ctx.restoreGState()
    }

    // a line that ends where a long word was cut gets its hyphen: Core Text breaks there but draws none
    private func drawHyphens(_ cell: Cell, _ ctx: CGContext) {
        guard cell.text.string.contains("\u{00AD}"), let lines = CTFrameGetLines(cell.frame) as? [CTLine] else { return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(cell.frame, CFRange(location: 0, length: 0), &origins)
        let ns = cell.text.string as NSString
        for (i, line) in lines.enumerated() {
            let r = CTLineGetStringRange(line)
            guard r.length > 0, ns.character(at: r.location + r.length - 1) == 0x00AD else { continue }
            var attrs = cell.text.attributes(at: r.location + r.length - 1, effectiveRange: nil)
            attrs[.klLink] = nil
            let hyphen = CTLineCreateWithAttributedString(NSAttributedString(string: "-", attributes: attrs))
            ctx.textPosition = CGPoint(x: origins[i].x + CTLineGetTypographicBounds(line, nil, nil, nil), y: origins[i].y)
            CTLineDraw(hyphen, ctx)
        }
    }

    private func drawText(_ cell: Cell, _ ctx: CGContext, _ scale: CGFloat, _ image: (String, CGFloat) -> UIImage?) {
        ctx.saveGState()
        // Core Text draws upward from the baseline, in a plane whose y points up
        ctx.translateBy(x: cell.content.minX, y: cell.content.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        FrameDraw.draw(cell.frame, in: ctx, shifted: FrameDraw.hasRise(cell.text))
        drawHyphens(cell, ctx)
        ctx.restoreGState()

        guard cell.text.string.contains("\u{FFFC}"), let lines = CTFrameGetLines(cell.frame) as? [CTLine] else { return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(cell.frame, CFRange(location: 0, length: 0), &origins)
        for (i, line) in lines.enumerated() {
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { continue }
            for run in runs {
                guard let att = (CTRunGetAttributes(run) as NSDictionary)[NSAttributedString.Key.klAttachment] as? BookAttachment else { continue }
                var p = CGPoint.zero
                CTRunGetPositions(run, CFRange(location: 0, length: 1), &p)
                let baselineY = cell.content.maxY - origins[i].y
                let r = CGRect(x: cell.content.minX + origins[i].x + p.x, y: baselineY - att.size.height, width: att.size.width, height: att.size.height)
                switch att.kind {
                case .image(let src): if let img = image(src, max(r.width, r.height) * scale) { img.draw(in: r) }
                case .vector(let doc): doc.image(size: r.size, scale: scale).draw(in: r)
                case .rule: break
                case .table, .letter: break
                }
            }
        }
    }
}

nonisolated enum TableMeasure {
    // the narrowest a cell can be made: its longest unbreakable piece
    static func least(_ a: NSAttributedString) -> CGFloat {
        let ns = a.string as NSString
        var widest: CGFloat = 0
        var start = 0
        func close(_ end: Int) {
            if end > start {
                let line = CTLineCreateWithAttributedString(a.attributedSubstring(from: NSRange(location: start, length: end - start)))
                widest = max(widest, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            }
        }
        for i in 0..<ns.length {
            let c = ns.character(at: i)
            if c == 32 || c == 10 || c == 9 || c == 0x00A0 { close(i); start = i + 1 }
        }
        close(ns.length)
        return widest
    }

    // the widest it wants to be: all on one line
    static func most(_ a: NSAttributedString) -> CGFloat {
        guard a.length > 0 else { return 0 }
        let setter = CTFramesetterCreateWithAttributedString(a)
        return CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil, CGSize(width: 100_000, height: 100_000), nil).width
    }

    static func height(_ a: NSAttributedString, width: CGFloat) -> CGFloat {
        guard a.length > 0 else { return 0 }
        let setter = CTFramesetterCreateWithAttributedString(a)
        return CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil, CGSize(width: width, height: 100_000), nil).height.rounded(.up)
    }
}
