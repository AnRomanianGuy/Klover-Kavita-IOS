import UIKit
import CoreText

extension NSAttributedString.Key {
    nonisolated static let klLink = NSAttributedString.Key("kl.link")
    nonisolated static let klAttachment = NSAttributedString.Key("kl.attachment")
    // a line break inside a paragraph, which is a paragraph end for the lines but not for the book
    nonisolated static let klSoftBreak = NSAttributedString.Key("kl.softbreak")
}

// Everything about how the text looks, taken from the reader's settings once, so building a section does not touch them.
nonisolated struct BookTypography: @unchecked Sendable {
    var baseSize: CGFloat
    var family: BookFont
    var customFont: String          // file name of a font the reader added, or ""
    var weight: Int
    var lineHeight: CGFloat
    var justify: Bool
    var hyphenate: Bool
    var indent: Bool
    var paragraphGap: CGFloat       // em
    var letterSpacing: CGFloat      // em
    var wordSpacing: CGFloat        // em
    var bookStyles: Bool
    var text: UIColor
    var link: UIColor
    var language: String
    // columns down the page, from the right: off, only for books that ask for it, or all text; and how English stands in them
    var vertical = VerticalText.off
    var verticalEnglish = VerticalEnglish.letters

    // where the text sits on the page, in the page's own points
    var page: CGSize
    var textRect: CGRect
}

// the book's pictures and rules are drawn by the page; the text line only keeps a space of the right size for them
nonisolated final class BookAttachment {
    enum Kind { case image(src: String), rule, vector(SVGDocument), table(TableSlice), letter(NSAttributedString) }
    let kind: Kind
    var size: CGSize
    // set for a picture or a big first letter that the text flows round, on this side of the page
    var float: CTTextAlignment?
    var gap: CGFloat = 0
    // for a big first letter: how far down to draw it so that its capital lines up with those of the first line
    var letterDrop: CGFloat = 0
    init(kind: Kind, size: CGSize) { self.kind = kind; self.size = size }
}

nonisolated enum FontFactory {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: UIFont] = [:]
    nonisolated(unsafe) private static var registered: [String: String] = [:]

    // fonts shipped in the app or added by the reader are registered once; the name they answer to comes from the file itself
    static func register(url: URL) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let name = registered[url.path] { return name }
        guard let provider = CGDataProvider(url: url as CFURL), let cg = CGFont(provider), let name = cg.postScriptName as String? else { return nil }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        registered[url.path] = name
        return name
    }

    private static func cssWeight(_ w: Int) -> UIFont.Weight {
        switch w {
        case ..<150: .ultraLight
        case ..<250: .light
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        case ..<850: .heavy
        default: .black
        }
    }

    static func font(_ t: BookTypography, size: CGFloat, weight: Int, italic: Bool, mono: Bool, smallCaps: Bool) -> UIFont {
        let key = "\(t.family.rawValue)|\(t.customFont)|\(Int(size * 10))|\(weight)|\(italic)|\(mono)|\(smallCaps)"
        lock.lock()
        if let hit = cache[key] { lock.unlock(); return hit }
        lock.unlock()
        let w = cssWeight(weight)
        var base: UIFont
        if mono || t.family == .mono {
            base = UIFont.monospacedSystemFont(ofSize: size, weight: w)
        } else if !t.customFont.isEmpty, let url = Optional(CustomFonts.directory.appendingPathComponent(t.customFont)), let name = register(url: url), let f = UIFont(name: name, size: size) {
            base = f
        } else if t.family == .dyslexic, let f = dyslexic(size: size, bold: weight >= 600, italic: italic) {
            base = f
        } else {
            base = UIFont.systemFont(ofSize: size, weight: w)
            if t.family == .serif, let d = base.fontDescriptor.withDesign(.serif) { base = UIFont(descriptor: d, size: size) }
        }
        if italic, !base.fontDescriptor.symbolicTraits.contains(.traitItalic), let d = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            base = UIFont(descriptor: d, size: size)
        }
        if smallCaps {
            let d = base.fontDescriptor.addingAttributes([.featureSettings: [[UIFontDescriptor.FeatureKey.type: kLowerCaseType, UIFontDescriptor.FeatureKey.selector: kLowerCaseSmallCapsSelector]]])
            base = UIFont(descriptor: d, size: size)
        }
        lock.lock(); cache[key] = base; lock.unlock()
        return base
    }

    private static func dyslexic(size: CGFloat, bold: Bool, italic: Bool) -> UIFont? {
        let file = "opendyslexic_" + (bold ? (italic ? "bold_italic" : "bold") : (italic ? "italic" : "regular"))
        guard let url = Bundle.main.url(forResource: file, withExtension: "otf"), let name = register(url: url) else { return nil }
        return UIFont(name: name, size: size)
    }
}
