import ImageIO
import UIKit

// Cover and page loading: one shared URLSession with a big disk cache, an in-memory cache of decoded images and
// in-flight de-duplication. Decoding and downsampling go through ImageIO off the main thread, so a grid of covers
// never holds full-size bitmaps.
nonisolated final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let session: URLSession
    private let memory = NSCache<NSString, UIImage>()
    private let inFlight = InFlight()

    private init() {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 << 20, diskCapacity: 1 << 30)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 60
        config.httpMaximumConnectionsPerHost = 6
        DemoURLProtocol.install(in: config)
        session = URLSession(configuration: config)
        // a share of the memory the phone has, so a big phone keeps more pages decoded
        memory.totalCostLimit = Int(min(max(ProcessInfo.processInfo.physicalMemory / 8, 128 << 20), 640 << 20))
    }

    private actor InFlight {
        var tasks: [String: Task<UIImage?, Never>] = [:]

        func task(for key: String, make: () -> Task<UIImage?, Never>) -> Task<UIImage?, Never> {
            if let existing = tasks[key] { return existing }
            let created = make()
            tasks[key] = created
            return created
        }

        func finish(_ key: String) { tasks[key] = nil }
    }

    // How big a decoded picture needs to be: its longest side, or its width (for a long strip, whose longest side says
    // nothing about how sharp it has to be). A picture is never made bigger than it is.
    enum Target: Hashable, Sendable {
        case longest(CGFloat), width(CGFloat), original
        var key: String { switch self { case .longest(let v): "L\(Int(v))"; case .width(let v): "W\(Int(v))"; case .original: "O" } }
    }

    private func memoryKey(_ url: URL, _ target: Target, _ extra: String = "") -> NSString { "\(url.absoluteString)#\(target.key)\(extra)" as NSString }

    // what is already decoded, at once: no waiting a turn of the run loop for a page that is in memory
    func cached(_ url: URL, target: Target, treatment: ImageTreatment = ImageTreatment()) -> UIImage? {
        memory.object(forKey: memoryKey(url, target, treatment.changesPage ? "#\(treatment.cacheKey)" : ""))
    }

    // maxPixel caps the longest side of the decoded bitmap; nil keeps the original size
    func image(for url: URL, maxPixel: CGFloat?) async -> UIImage? {
        await image(for: url, target: maxPixel.map { .longest($0) } ?? .original)
    }

    func image(for url: URL, target: Target) async -> UIImage? {
        let key = memoryKey(url, target)
        if let hit = memory.object(forKey: key) { return hit }

        let task = await inFlight.task(for: key as String) {
            Task.detached(priority: .userInitiated) { [session, memory] in
                let data: Data
                if url.isFileURL {
                    guard let d = try? Data(contentsOf: url) else { return nil }
                    data = d
                } else {
                    guard let (d, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                    data = d
                }
                guard let image = Self.decode(data, target: target) else { return nil }
                memory.setObject(image, forKey: key, cost: image.cost)
                return image
            }
        }
        let image = await task.value
        await inFlight.finish(key as String)
        return image
    }

    private let verdicts = NSCache<NSString, VerdictBox>()

    // A comic page, with its margins trimmed and tones stretched when asked. The treated page is cached under its own key.
    func page(for url: URL, maxPixel: CGFloat, treatment: ImageTreatment) async -> UIImage? {
        let target = Target.longest(maxPixel)
        guard treatment.changesPage else { return await image(for: url, target: target) }
        let key = memoryKey(url, target, "#\(treatment.cacheKey)")
        if let hit = memory.object(forKey: key) { return hit }
        guard let base = await image(for: url, target: target) else { return nil }
        let processed = await Task.detached(priority: .userInitiated) {
            PageProcessor.process(base, trim: treatment.trim, stretch: treatment.auto)
        }.value
        memory.setObject(processed, forKey: key, cost: processed.cost)
        return processed
    }

    private final class VerdictBox {
        let value: CoverVerdict
        init(_ value: CoverVerdict) { self.value = value }
    }

    // a cover and whether it is a page of text or of manga panels, worked out once per cover
    func cover(for url: URL, maxPixel: CGFloat) async -> (image: UIImage, verdict: CoverVerdict)? {
        guard let image = await image(for: url, maxPixel: maxPixel) else { return nil }
        let key = url.absoluteString as NSString
        if let hit = verdicts.object(forKey: key) { return (image, hit.value) }
        let verdict = await Task.detached(priority: .utility) { image.coverVerdict() }.value
        verdicts.setObject(VerdictBox(verdict), forKey: key)
        return (image, verdict)
    }

    private let sizes = NSCache<NSString, NSValue>()

    // how big a picture is, in pixels, without decoding it
    func dimensions(of url: URL) async -> CGSize? {
        let key = url.absoluteString as NSString
        if let hit = sizes.object(forKey: key) { return hit.cgSizeValue }
        let size: CGSize? = await Task.detached(priority: .userInitiated) { [session] in
            let data: Data
            if url.isFileURL { guard let d = try? Data(contentsOf: url) else { return nil }; data = d }
            else {
                guard let (d, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
                data = d
            }
            // a vector picture has a size of its own to give
            if let svg = SVGDocument.parse(data) { return svg.size }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
            let turned = [5, 6, 7, 8].contains((props[kCGImagePropertyOrientation] as? Int) ?? 1)
            return turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
        }.value
        if let size { sizes.setObject(NSValue(cgSize: size), forKey: key) }
        return size
    }

    var diskUsage: Int { session.configuration.urlCache?.currentDiskUsage ?? 0 }

    func clear() {
        memory.removeAllObjects()
        verdicts.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    func prefetch(_ urls: [URL], maxPixel: CGFloat?) {
        for url in urls { Task(priority: .utility) { _ = await image(for: url, maxPixel: maxPixel) } }
    }

    func prefetch(_ urls: [URL], target: Target) {
        for url in urls where memory.object(forKey: memoryKey(url, target)) == nil { Task(priority: .utility) { _ = await image(for: url, target: target) } }
    }

    // a piece of a long strip, as sharp as its width needs and no more
    func strip(for url: URL, width: CGFloat) async -> UIImage? { await image(for: url, target: .width(width)) }

    private static func decode(_ data: Data, target: Target) -> UIImage? {
        // a vector picture is drawn at the size asked for (never more than a few thousand pixels)
        if let svg = SVGDocument.parse(data) {
            let natural = svg.size
            var longest = max(natural.width, natural.height) * 2
            switch target {
            case .longest(let v): longest = v
            case .width(let v): longest = v * max(natural.height / max(natural.width, 1), 1)
            case .original: break
            }
            longest = min(max(longest, 32), 2400)
            let k = longest / max(natural.width, natural.height)
            return svg.image(size: CGSize(width: max(natural.width * k, 1).rounded(), height: max(natural.height * k, 1).rounded()), scale: 1)
        }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else { return nil }
        var thumbnail: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let w = (props?[kCGImagePropertyPixelWidth] as? CGFloat) ?? 0
        let h = (props?[kCGImagePropertyPixelHeight] as? CGFloat) ?? 0
        let longest = max(w, h)
        // the bitmap is never bigger than the picture: asking ImageIO for more would make it up
        var limit = longest
        switch target {
        case .original: break
        case .longest(let v): limit = longest > 0 ? min(v, longest) : v
        case .width(let v): limit = w > 0 ? min(longest, longest * min(v / w, 1)) : v
        }
        if limit > 0 { thumbnail[kCGImageSourceThumbnailMaxPixelSize] = limit.rounded() }
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnail as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private extension UIImage {
    nonisolated var cost: Int { Int(size.width * size.height * scale * scale * 4) }
}
