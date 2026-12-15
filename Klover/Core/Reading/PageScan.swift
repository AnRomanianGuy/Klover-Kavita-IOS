import CoreGraphics
import CoreImage
import UIKit

// Where a scanned page's content lies, as shares of the page, and the tones that should become black and white.
nonisolated struct PageScan: Sendable {
    var left: Float = 0
    var top: Float = 0
    var right: Float = 1
    var bottom: Float = 1
    var black: Float = 0
    var white: Float = 1

    var trims: Bool { left > 0 || top > 0 || right < 1 || bottom < 1 }
    var stretches: Bool { black > 0 || white < 1 }
}

// ink is anything this far from the paper tone
nonisolated let inkDifference: Float = 0.12
// a line counts as content with this share of it inked (and at least two pixels), so a speck of dust does not
private nonisolated let inkShare: Float = 0.008
// breathing room left round the content
private nonisolated let padding: Float = 0.012
// not worth cropping when the margins add up to less than this of the page, and a crop to less than this of it is a
// page that is mostly empty or a cover, not a margin
private nonisolated let worthTrimming: Float = 0.97
private nonisolated let leastKept: Float = 0.3
// the tones are only stretched when the page has that much range to start with
private nonisolated let leastRange: Float = 0.3
private nonisolated let scanEdge = 200

// [luma] is the page as a w x h grid of tones from 0 (black) to 1 (white)
nonisolated func scanPage(_ luma: [Float], w: Int, h: Int) -> PageScan {
    guard w >= 8, h >= 8, luma.count >= w * h else { return PageScan() }
    let paper = paperTone(luma, w: w, h: h)
    var rowInk = [Int](repeating: 0, count: h)
    var columnInk = [Int](repeating: 0, count: w)
    for y in 0..<h {
        for x in 0..<w where abs(luma[y * w + x] - paper) > inkDifference {
            rowInk[y] += 1
            columnInk[x] += 1
        }
    }
    let rowLeast = max(2, Int(Float(w) * inkShare))
    let columnLeast = max(2, Int(Float(h) * inkShare))
    guard let top = rowInk.firstIndex(where: { $0 >= rowLeast }), let bottom = rowInk.lastIndex(where: { $0 >= rowLeast }),
          let left = columnInk.firstIndex(where: { $0 >= columnLeast }), let right = columnInk.lastIndex(where: { $0 >= columnLeast })
    else { return PageScan() } // nothing on it

    let l = max(Float(left) / Float(w) - padding, 0)
    let t = max(Float(top) / Float(h) - padding, 0)
    let r = min((Float(right) + 1) / Float(w) + padding, 1)
    let b = min((Float(bottom) + 1) / Float(h) + padding, 1)
    let kept = (r - l) * (b - t)
    let worth = kept < worthTrimming && kept >= leastKept
    let (black, white) = toneRange(luma, w: w, h: h, from: worth ? (l, t) : (0, 0), to: worth ? (r, b) : (1, 1), paper: paper)
    return worth ? PageScan(left: l, top: t, right: r, bottom: b, black: black, white: white) : PageScan(black: black, white: white)
}

// the paper is what the page edge is mostly made of
nonisolated func paperTone(_ luma: [Float], w: Int, h: Int) -> Float {
    let ring = max(1, Int(Float(min(w, h)) * 0.02))
    var edge: [Float] = []
    for y in 0..<h {
        for x in 0..<w where x < ring || x >= w - ring || y < ring || y >= h - ring { edge.append(luma[y * w + x]) }
    }
    edge.sort()
    return edge[edge.count / 2]
}

// ink darker than the page's darkest 1% becomes black, the paper becomes white. A dark page has no paper to take, so its
// own brightest 1% is the white
private nonisolated func toneRange(_ luma: [Float], w: Int, h: Int, from: (Float, Float), to: (Float, Float), paper: Float) -> (Float, Float) {
    let x0 = Int(from.0 * Float(w)), y0 = Int(from.1 * Float(h))
    let x1 = min(Int(to.0 * Float(w)), w), y1 = min(Int(to.1 * Float(h)), h)
    var bins = [Int](repeating: 0, count: 256)
    var total = 0
    if y1 > y0, x1 > x0 {
        for y in y0..<y1 { for x in x0..<x1 { bins[min(max(Int(luma[y * w + x] * 255), 0), 255)] += 1; total += 1 } }
    }
    if total == 0 { return (0, 1) }
    func percentile(_ share: Float) -> Float {
        let target = Int(Float(total) * share)
        var seen = 0
        for i in 0..<256 { seen += bins[i]; if seen > target { return Float(i) / 255 } }
        return 1
    }
    let black = percentile(0.01)
    let white = paper >= 0.6 ? paper : percentile(0.99)
    return (white - black < leastRange || (black < 0.03 && white > 0.97)) ? (0, 1) : (black, white)
}

extension CGImage {
    // the page as a small grid of tones
    nonisolated func grayGrid(edge: Int = scanEdge) -> (luma: [Float], w: Int, h: Int)? {
        let scale = min(1, Double(edge) / Double(max(width, height)))
        let w = max(1, Int(Double(width) * scale)), h = max(1, Int(Double(height) * scale))
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(self, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drew ? (pixels.map { Float($0) / 255 }, w, h) : nil
    }
}

// The look of comic pages: [trim] and [auto] change the decoded page, [contrast] and [brightness] (percent) are applied as
// the page is drawn, so moving them is instant.
nonisolated struct ImageTreatment: Equatable, Sendable {
    var trim = false
    var auto = false
    var contrast = 0
    var brightness = 0

    var changesPage: Bool { trim || auto }
    var touchesUp: Bool { contrast != 0 || brightness != 0 }
    var cacheKey: String { "t\(trim ? 1 : 0)a\(auto ? 1 : 0)" }
}

nonisolated enum PageProcessor {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    // Crops the empty margin of a page and stretches its tones, once, when the page is decoded.
    static func process(_ image: UIImage, trim: Bool, stretch: Bool) -> UIImage {
        guard let cg = image.cgImage, let grid = cg.grayGrid() else { return image }
        let scan = scanPage(grid.luma, w: grid.w, h: grid.h)
        let crop = trim && scan.trims
        let levels = stretch && scan.stretches
        guard crop || levels else { return image }

        var ci = CIImage(cgImage: cg)
        if crop {
            let w = CGFloat(cg.width), h = CGFloat(cg.height)
            // CIImage's origin is bottom-left
            let rect = CGRect(x: CGFloat(scan.left) * w, y: (1 - CGFloat(scan.bottom)) * h,
                              width: CGFloat(scan.right - scan.left) * w, height: CGFloat(scan.bottom - scan.top) * h).integral
            ci = ci.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        }
        if levels { ci = levelsFilter(ci, black: scan.black, white: scan.white) }
        guard let out = context.createCGImage(ci, from: ci.extent) else { return image }
        return UIImage(cgImage: out, scale: image.scale, orientation: image.imageOrientation)
    }

    // the tone [black] becomes black and [white] becomes white, in between stays in proportion
    private static func levelsFilter(_ image: CIImage, black: Float, white: Float) -> CIImage {
        let scale = 1 / (white - black)
        let shift = -black * scale
        let f = CIFilter(name: "CIColorMatrix")!
        f.setValue(image, forKey: kCIInputImageKey)
        f.setValue(CIVector(x: CGFloat(scale), y: 0, z: 0, w: 0), forKey: "inputRVector")
        f.setValue(CIVector(x: 0, y: CGFloat(scale), z: 0, w: 0), forKey: "inputGVector")
        f.setValue(CIVector(x: 0, y: 0, z: CGFloat(scale), w: 0), forKey: "inputBVector")
        f.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        f.setValue(CIVector(x: CGFloat(shift), y: CGFloat(shift), z: CGFloat(shift), w: 0), forKey: "inputBiasVector")
        return f.outputImage ?? image
    }

    // contrast turns round the middle grey, brightness moves everything
    static func touchUp(_ image: UIImage, contrast: Int, brightness: Int) -> UIImage {
        guard contrast != 0 || brightness != 0, let cg = image.cgImage else { return image }
        let factor = 1 + Double(contrast) / 100
        let shift = 0.5 * (1 - factor) + Double(brightness) / 100
        let f = CIFilter(name: "CIColorMatrix")!
        f.setValue(CIImage(cgImage: cg), forKey: kCIInputImageKey)
        f.setValue(CIVector(x: factor, y: 0, z: 0, w: 0), forKey: "inputRVector")
        f.setValue(CIVector(x: 0, y: factor, z: 0, w: 0), forKey: "inputGVector")
        f.setValue(CIVector(x: 0, y: 0, z: factor, w: 0), forKey: "inputBVector")
        f.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        f.setValue(CIVector(x: shift, y: shift, z: shift, w: 0), forKey: "inputBiasVector")
        guard let out = f.outputImage, let result = context.createCGImage(out, from: out.extent) else { return image }
        return UIImage(cgImage: result, scale: image.scale, orientation: image.imageOrientation)
    }
}

// MARK: spreads

nonisolated struct Spread: Equatable, Sendable {
    let pages: [Int]
    var first: Int { pages[0] }
    var last: Int { pages[pages.count - 1] }
    var isDouble: Bool { pages.count == 2 }
}

// Dual mode pairs consecutive pages except: the first (cover) stays alone, a wide page takes a whole screen, a lone
// trailing page stays alone, and a chapter's first page (breaks) never joins the one before. Greedy from the start,
// like printed books.
nonisolated func buildSpreads(pageCount: Int, dual: Bool, coverAlone: Bool = true, breaks: Set<Int> = [], isWide: (Int) -> Bool = { _ in false }) -> [Spread] {
    guard pageCount > 0 else { return [] }
    if !dual { return (0..<pageCount).map { Spread(pages: [$0]) } }
    var spreads: [Spread] = []
    var page = 0
    if coverAlone { spreads.append(Spread(pages: [0])); page = 1 }
    while page < pageCount {
        let next = page + 1
        if isWide(page) || next >= pageCount || isWide(next) || breaks.contains(next) {
            spreads.append(Spread(pages: [page]))
            page = next
        } else {
            spreads.append(Spread(pages: [page, next]))
            page = next + 1
        }
    }
    return spreads
}

extension Array where Element == Spread {
    nonisolated func indexOfPage(_ page: Int) -> Int {
        guard let first else { return 0 }
        if let i = firstIndex(where: { $0.pages.contains(page) }) { return i }
        return page < first.first ? 0 : count - 1
    }
}
