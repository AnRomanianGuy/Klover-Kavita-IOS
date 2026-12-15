import UIKit
import CoreText

extension NSAttributedString.Key {
    // how far a run is raised (or lowered, when negative) from its line, in points: superscripts and subscripts
    nonisolated static let klRise = NSAttributedString.Key("kl.rise")
}

// Draws a laid-out frame. Core Text has no way to shift a run off its baseline, so the lines that hold a raised or lowered run are
// drawn run by run, each at its own height; the others are drawn as they are.
nonisolated enum FrameDraw {
    static func hasRise(_ text: NSAttributedString) -> Bool {
        var found = false
        text.enumerateAttribute(.klRise, in: NSRange(location: 0, length: text.length), options: []) { v, _, stop in if v != nil { found = true; stop.pointee = true } }
        return found
    }

    // characters that stand upright in a column (Chinese, Japanese, Korean) and are not turned with the rest of the line
    static func isUpright(_ c: unichar) -> Bool {
        let u = Int(c)
        if u == 0x3099 || u == 0x309A { return false }    // the marks of kana go with their base
        // brackets, dashes and the long vowel mark are the same shapes turned a quarter turn in a column, so the turned page draws them
        if (0x3008...0x3011).contains(u) || (0x3014...0x301B).contains(u) || [0xFF08, 0xFF09, 0xFF3B, 0xFF3D, 0xFF5B, 0xFF5D, 0x30FC, 0x301C, 0xFF5E, 0x2014, 0x2015, 0x2026, 0x2025, 0xFF0D].contains(u) { return false }
        return (0x2E80...0x9FFF).contains(u) || (0xAC00...0xD7AF).contains(u) || (0x1100...0x11FF).contains(u) || (0xF900...0xFAFF).contains(u)
            || (0xFE30...0xFE4F).contains(u) || (0xFF00...0xFFEF).contains(u)
    }

    static func draw(_ frame: CTFrame, in ctx: CGContext, shifted: Bool, vertical: Bool = false, english: VerticalEnglish = .sideways, text: NSString? = nil) {
        if vertical, let text { drawColumns(frame, in: ctx, english: english, text: text); return }
        guard shifted, let lines = CTFrameGetLines(frame) as? [CTLine] else { CTFrameDraw(frame, ctx); return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        for (i, line) in lines.enumerated() {
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { continue }
            let rises = runs.map { run -> CGFloat in
                ((CTRunGetAttributes(run) as NSDictionary)[NSAttributedString.Key.klRise] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            }
            if rises.allSatisfy({ $0 == 0 }) {
                ctx.textPosition = origins[i]
                CTLineDraw(line, ctx)
                continue
            }
            for (run, rise) in zip(runs, rises) {
                var first = CGPoint.zero
                CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
                // the glyph positions of a run are already measured from the start of its line
                ctx.textPosition = CGPoint(x: origins[i].x, y: origins[i].y + rise)
                CTRunDraw(run, ctx, CFRange(location: 0, length: 0))
                // the strokes under and through text are drawn by the line, so they are drawn here for these runs
                let attrs = CTRunGetAttributes(run) as NSDictionary
                let underline = (attrs[NSAttributedString.Key.underlineStyle] as? NSNumber)?.intValue ?? 0
                let strike = (attrs[NSAttributedString.Key.strikethroughStyle] as? NSNumber)?.intValue ?? 0
                guard underline != 0 || strike != 0 else { continue }
                var ascent: CGFloat = 0, descent: CGFloat = 0
                let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &ascent, &descent, nil))
                let color = (attrs[NSAttributedString.Key.foregroundColor] as? UIColor) ?? .white
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(max(ascent * 0.06, 0.6))
                let x0 = origins[i].x + first.x, base = origins[i].y + first.y + rise
                if underline != 0 { ctx.move(to: CGPoint(x: x0, y: base - descent * 0.4)); ctx.addLine(to: CGPoint(x: x0 + width, y: base - descent * 0.4)); ctx.strokePath() }
                if strike != 0 { ctx.move(to: CGPoint(x: x0, y: base + ascent * 0.3)); ctx.addLine(to: CGPoint(x: x0 + width, y: base + ascent * 0.3)); ctx.strokePath() }
            }
        }
    }

    // A turned page: the runs of text that lie on their side are drawn as they are (the turn does the rest), and each upright character is
    // drawn alone, turned back, in the middle of its place in the line.
    private static func drawColumns(_ frame: CTFrame, in ctx: CGContext, english: VerticalEnglish, text: NSString) {
        guard let lines = CTFrameGetLines(frame) as? [CTLine] else { return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        for (i, line) in lines.enumerated() {
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { continue }
            for run in runs {
                let count = CTRunGetGlyphCount(run)
                guard count > 0 else { continue }
                let attrs = CTRunGetAttributes(run) as NSDictionary
                var indices = [CFIndex](repeating: 0, count: count)
                CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
                let rise = (attrs[NSAttributedString.Key.klRise] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
                func stands(_ glyph: Int) -> Bool {
                    let at = indices[glyph]
                    guard at < text.length else { return false }
                    let c = text.character(at: at)
                    if isUpright(c) { return true }
                    // English letters standing one under another, when that is how the reader wants them
                    return english == .letters && ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A))
                }
                var g = 0
                while g < count {
                    if stands(g) {
                        drawUpright(run, glyph: g, attrs: attrs, text: text, index: indices[g], origin: origins[i], in: ctx)
                        g += 1
                    } else {
                        var end = g
                        while end < count, !stands(end) { end += 1 }
                        ctx.textPosition = CGPoint(x: origins[i].x, y: origins[i].y + rise)
                        CTRunDraw(run, ctx, CFRange(location: g, length: end - g))
                        g = end
                    }
                }
            }
        }
    }

    private static func drawUpright(_ run: CTRun, glyph: Int, attrs: NSDictionary, text: NSString, index: Int, origin: CGPoint, in ctx: CGContext) {
        var position = CGPoint.zero
        CTRunGetPositions(run, CFRange(location: glyph, length: 1), &position)
        var advance = CGSize.zero
        CTRunGetAdvances(run, CFRange(location: glyph, length: 1), &advance)
        let range = text.rangeOfComposedCharacterSequence(at: index)
        var drawn: [NSAttributedString.Key: Any] = [:]
        for (k, v) in attrs { if let key = k as? NSAttributedString.Key { drawn[key] = v } }
        // the same letter in its vertical form (the brackets and the full stop stand differently in a column)
        // (no vertical forms here: with them Core Text turns the letter itself)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.substring(with: range), attributes: drawn))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let cell = max(advance.width, 1)
        ctx.saveGState()
        // the middle of the letter's place in the line, and turned back by the quarter turn the whole page is under
        ctx.translateBy(x: origin.x + position.x + cell / 2, y: origin.y + position.y + (ascent - descent) / 2)
        ctx.rotate(by: .pi / 2)
        // the comma and the full stop stand at the top right of their place in a column, not at the bottom left
        if let first = text.substring(with: range).utf16.first, [0x3001, 0x3002, 0xFF0C, 0xFF0E, 0xFF61, 0xFF64].contains(Int(first)) { ctx.translateBy(x: width * 0.5, y: width * 0.5) }
        ctx.textPosition = CGPoint(x: -width / 2, y: -(ascent - descent) / 2)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
