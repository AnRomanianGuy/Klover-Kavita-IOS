import CoreGraphics
import UIKit

// Kavita makes book and PDF covers from the first page: white or grey, and shrunk text is only a haze. A real cover has
// colour, dark areas or solid black art. Likewise a black and white page of manga panels is no cover.
// Pixels are 0xAARRGGBB, as on Android.

private nonisolated let sampleW = 64, sampleH = 96
private nonisolated let panelW = 192, panelH = 288
private nonisolated let greySpread = 26
// ink is anything darker than this on a 0-255 scale; a panel border is thin and softened by shrinking the page
private nonisolated let ink = 130
// the shortest line that counts as a panel border, as a share of the page's width or height
private nonisolated let borderAcross = 0.30
private nonisolated let borderDown = 0.15
private nonisolated let maxColourSpread = 20.0

nonisolated func looksLikeTextPage(_ pixels: [UInt32]) -> Bool {
    guard !pixels.isEmpty else { return false }
    var grey = 0, dark = 0, luminance = 0
    for p in pixels {
        let r = Int((p >> 16) & 0xFF), g = Int((p >> 8) & 0xFF), b = Int(p & 0xFF)
        if max(r, g, b) - min(r, g, b) <= greySpread { grey += 1 }
        let lum = (r * 299 + g * 587 + b * 114) / 1000
        luminance += lum
        if lum < 70 { dark += 1 }
    }
    let n = pixels.count
    return grey >= Int(Double(n) * 0.97) && luminance / n >= 190 && dark <= Int(Double(n) * 0.03)
}

// A black and white manga page has no colour of its own, only the paper's tint, which is the same everywhere. A cover's
// colours change across it, so little colour variation means a page (a warm or cool paper tint still counts).
nonisolated func looksLikeBlackAndWhitePage(_ pixels: [UInt32]) -> Bool {
    guard !pixels.isEmpty else { return false }
    var sumA = 0.0, sumB = 0.0, squaresA = 0.0, squaresB = 0.0
    for p in pixels {
        let r = Int((p >> 16) & 0xFF), g = Int((p >> 8) & 0xFF), b = Int(p & 0xFF)
        let a = Double(r - g), c = Double(g - b)
        sumA += a; sumB += c; squaresA += a * a; squaresB += c * c
    }
    let n = Double(pixels.count)
    let spreadA = max(squaresA / n - (sumA / n) * (sumA / n), 0).squareRoot()
    let spreadB = max(squaresB / n - (sumB / n) * (sumB / n), 0).squareRoot()
    return max(spreadA, spreadB) < maxColourSpread
}

// Black and white, with the long straight lines of panel borders both across and down. Art with no frame, a text page
// and a plain dark cover have none, so they are kept.
nonisolated func looksLikeMangaPanels(_ pixels: [UInt32], width: Int, height: Int) -> Bool {
    guard width >= 16, height >= 16, pixels.count >= width * height, looksLikeBlackAndWhitePage(pixels) else { return false }
    let inked: [Bool] = pixels.prefix(width * height).map {
        (Int(($0 >> 16) & 0xFF) * 299 + Int(($0 >> 8) & 0xFF) * 587 + Int($0 & 0xFF) * 114) / 1000 < ink
    }
    let across = borderLines(lines: height, length: width, minRun: Int(Double(width) * borderAcross)) { inked[$0 * width + $1] }
    let down = borderLines(lines: width, length: height, minRun: Int(Double(height) * borderDown)) { inked[$1 * width + $0] }
    return across >= 2 && down >= 2
}

// how many separate lines have a long run of ink (one gap of a pixel is let through); neighbouring lines count as one
private nonisolated func borderLines(lines: Int, length: Int, minRun: Int, ink: (Int, Int) -> Bool) -> Int {
    var found = 0, last = -10
    for line in 0..<lines {
        var run = 0, best = 0, gap = 0
        for i in 0..<length {
            if ink(line, i) {
                run += 1 + gap
                gap = 0
                best = max(best, run)
            } else if run > 0 && gap == 0 {
                gap = 1
            } else {
                run = 0
                gap = 0
            }
        }
        if best >= minRun {
            if line - last > 2 { found += 1 }
            last = line
        }
    }
    return found
}

nonisolated struct CoverVerdict: Sendable {
    let textPage: Bool
    let mangaPage: Bool
}

extension UIImage {
    nonisolated func samples(width: Int, height: Int) -> [UInt32]? {
        guard let cg = cgImage else { return nil }
        var pixels = [UInt32](repeating: 0, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue,
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drew ? pixels : nil
    }

    // the colour the picture leans toward: an average that favours the colourful parts, so a grey page does not wash everything grey
    nonisolated func washColor() -> UIColor? {
        guard let pixels = samples(width: 6, height: 6), !pixels.isEmpty else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, total = 0.0
        for p in pixels {
            let pr = Double((p >> 16) & 0xFF) / 255, pg = Double((p >> 8) & 0xFF) / 255, pb = Double(p & 0xFF) / 255
            let weight = (max(pr, pg, pb) - min(pr, pg, pb)) + 0.08
            r += pr * weight; g += pg * weight; b += pb * weight; total += weight
        }
        guard total > 0 else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        UIColor(red: r / total, green: g / total, blue: b / total, alpha: 1).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return UIColor(hue: hue, saturation: min(saturation * 1.3, 1), brightness: min(max(brightness, 0.4), 0.9), alpha: 1)
    }

    nonisolated func coverVerdict() -> CoverVerdict {
        guard size.width >= 8, size.height >= 8 else { return CoverVerdict(textPage: false, mangaPage: false) }
        let text = samples(width: sampleW, height: sampleH).map(looksLikeTextPage) ?? false
        let manga = samples(width: panelW, height: panelH).map { looksLikeMangaPanels($0, width: panelW, height: panelH) } ?? false
        return CoverVerdict(textPage: text, mangaPage: manga)
    }
}
