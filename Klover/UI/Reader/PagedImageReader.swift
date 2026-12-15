import SwiftUI
import UIKit

// Everything the pager needs to know, from the reader settings and the series.
struct PagerProps {
    var spreads: [Spread]
    var rightToLeft: Bool
    var startPage: Int
    var treatment: ImageTreatment
    var doubleTapScale: Double
    var keepZoom: Bool
    var tapZones: Bool
    var tapEdge: Double
    var invertTapZones: Bool
    var turn: PageTurn
    var background: UIColor
    var haptics: Bool
    var url: (Int) -> URL?
    var aspect: (Int) -> CGFloat?
    // a page asked for from outside (the slider); the token makes repeated requests to the same page count
    var jump: PageJump?
    var onPage: (Int) -> Void
    var onCenterTap: () -> Void
    var onZoom: (Bool) -> Void

    // what decides how the pages are laid out and drawn; when it is the same nothing is redone
    struct Config: Equatable {
        var spreads: [Spread]
        var rightToLeft: Bool
        var treatment: ImageTreatment
        var doubleTapScale: Double
        var keepZoom: Bool
        var tapZones: Bool
        var tapEdge: Double
        var invertTapZones: Bool
        var turn: PageTurn
        var background: UIColor
        var haptics: Bool
    }

    var config: Config {
        Config(spreads: spreads, rightToLeft: rightToLeft, treatment: treatment, doubleTapScale: doubleTapScale, keepZoom: keepZoom,
               tapZones: tapZones, tapEdge: tapEdge, invertTapZones: invertTapZones, turn: turn, background: background, haptics: haptics)
    }

    struct PageJump: Equatable {
        let page: Int
        let token: Int
    }
}

// The comic/manga pager. A paging UICollectionView of zoomable spreads (or UIPageViewController for the curl): UIKit gives
// exact control over paging, pinch zoom hand-off and prefetch, none of which SwiftUI's TabView offers.
struct PagedImageReader: UIViewControllerRepresentable {
    let props: PagerProps

    func makeUIViewController(context: Context) -> PagerHost {
        let host = PagerHost()
        host.apply(props)
        return host
    }

    func updateUIViewController(_ host: PagerHost, context: Context) { host.apply(props) }
}

// Holds the slide pager or the curl pager, whichever the Page turn setting asks for.
final class PagerHost: UIViewController {
    private var slide: SlidePager?
    private var curl: CurlPager?
    private var props: PagerProps?

    func apply(_ new: PagerProps) {
        let old = props
        props = new
        if old?.config != new.config { view.backgroundColor = new.background }
        if new.turn == .flip {
            if slide != nil { remove(slide); slide = nil }
            if curl == nil {
                let c = CurlPager()
                add(c)
                curl = c
            }
            curl?.apply(new, from: old)
        } else {
            if curl != nil { remove(curl); curl = nil }
            if slide == nil {
                let s = SlidePager()
                add(s)
                slide = s
            }
            slide?.apply(new, from: old)
        }
    }

    private func add(_ child: UIViewController) {
        addChild(child)
        child.view.frame = view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(child.view)
        child.didMove(toParent: self)
    }

    private func remove(_ child: UIViewController?) {
        guard let child else { return }
        child.willMove(toParent: nil)
        child.view.removeFromSuperview()
        child.removeFromParent()
    }
}

// MARK: slide, fade and instant

final class SlidePager: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout,
    UICollectionViewDataSourcePrefetching {
    private var props: PagerProps!
    private var collection: UICollectionView!
    private var didStart = false
    private var lastJumpToken = -1
    private var reported = -1
    private var carriedZoom: ZoomState?
    private let feedback = UISelectionFeedbackGenerator()

    private var count: Int { props?.spreads.count ?? 0 }
    private var rtl: Bool { props?.rightToLeft ?? false }

    func apply(_ new: PagerProps, from old: PagerProps?) {
        props = new
        guard isViewLoaded else { return }
        if old?.config != new.config, let old {
            let relayout = old.spreads != new.spreads || old.rightToLeft != new.rightToLeft || old.treatment != new.treatment
            collection.backgroundColor = new.background
            if relayout {
                let page = currentPage
                collection.reloadData()
                if old.spreads != new.spreads || old.rightToLeft != new.rightToLeft { didStart = false; startPage = page; view.setNeedsLayout() }
            } else {
                for case let cell as SpreadCell in collection.visibleCells { cell.configure(new) }
            }
        }
        if let jump = new.jump, jump.token != lastJumpToken {
            lastJumpToken = jump.token
            scroll(toPage: jump.page, animated: false)
        }
    }

    private var startPage = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.backgroundColor = props?.background
        collection.isPagingEnabled = true
        collection.showsHorizontalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.dataSource = self
        collection.delegate = self
        collection.prefetchDataSource = self
        collection.register(SpreadCell.self, forCellWithReuseIdentifier: SpreadCell.id)
        collection.semanticContentAttribute = .forceLeftToRight
        view.semanticContentAttribute = .forceLeftToRight
        view.addSubview(collection)
        startPage = props?.startPage ?? 0
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        collection.collectionViewLayout.invalidateLayout()
        if !didStart, count > 0, view.bounds.width > 0 {
            didStart = true
            scroll(toPage: startPage, animated: false)
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        let page = currentPage
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in
            self.collection.collectionViewLayout.invalidateLayout()
            self.scroll(toPage: page, animated: false)
        })
    }

    // MARK: spread <-> item

    private func item(forSpread spread: Int) -> Int { rtl ? count - 1 - spread : spread }
    private func spread(forItem item: Int) -> Int { rtl ? count - 1 - item : item }

    private var currentSpread: Int {
        guard view.bounds.width > 0, count > 0 else { return 0 }
        let item = Int((collection.contentOffset.x / view.bounds.width).rounded())
        return spread(forItem: min(max(item, 0), count - 1))
    }

    private var currentPage: Int { props.spreads.isEmpty ? 0 : props.spreads[currentSpread].first }

    private func scroll(toPage page: Int, animated: Bool) {
        guard count > 0 else { return }
        let spread = props.spreads.indexOfPage(page)
        collection.setContentOffset(CGPoint(x: CGFloat(item(forSpread: spread)) * view.bounds.width, y: 0), animated: animated)
        report(props.spreads[spread].first)
    }

    private func report(_ page: Int) {
        guard page != reported else { return }
        reported = page
        props.onPage(page)
    }

    // MARK: data source

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SpreadCell.id, for: indexPath) as! SpreadCell
        let spread = props.spreads[spread(forItem: indexPath.item)]
        cell.show(spread: spread, props: props, nextOnRight: !rtl)
        cell.onEdgeTap = { [weak self] onRight in
            guard let self else { return }
            self.turn(forward: onRight == !self.rtl)
        }
        if let carriedZoom, props.keepZoom { cell.restore(carriedZoom) }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize { collectionView.bounds.size }

    func collectionView(_ collectionView: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        warm(indexPaths.map { spread(forItem: $0.item) })
    }

    private func warm(_ spreads: [Int]) {
        let urls = spreads.filter { (0..<count).contains($0) }.flatMap { props.spreads[$0].pages }.compactMap { props.url($0) }
        ImagePipeline.shared.prefetch(urls, maxPixel: SpreadView.maxPixel)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard didStart, scrollView === collection else { return }
        report(currentPage)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        carriedZoom = (collection.visibleCells.compactMap { $0 as? SpreadCell }.first)?.zoomState()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { afterTurn() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { afterTurn() }

    private func afterTurn() {
        // keep the neighbours of the page in view warm
        let s = currentSpread
        warm(Array(max(s - 1, 0)...(s + max(props.treatment.changesPage ? 2 : 3, 1))))
        if props.haptics { feedback.selectionChanged(); feedback.prepare() }
    }

    private func turn(forward: Bool) {
        let target = currentSpread + (forward ? 1 : -1)
        guard (0..<count).contains(target) else { return }
        let x = CGFloat(item(forSpread: target)) * view.bounds.width
        switch props.turn {
        case .slide, .flip:
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { self.collection.contentOffset.x = x } completion: { _ in self.afterTurn() }
        case .fade:
            UIView.transition(with: collection, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.collection.contentOffset.x = x } completion: { _ in self.afterTurn() }
        case .instant:
            collection.contentOffset.x = x
            afterTurn()
        }
    }
}

// MARK: curl

final class CurlPager: UIPageViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    private var props: PagerProps!
    private var lastJumpToken = -1
    private var started = false

    init() {
        super.init(transitionStyle: .pageCurl, navigationOrientation: .horizontal, options: [.spineLocation: UIPageViewController.SpineLocation.min.rawValue])
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(_ new: PagerProps, from old: PagerProps?) {
        props = new
        view.backgroundColor = new.background
        dataSource = self
        delegate = self
        if !started || old?.spreads != new.spreads || old?.rightToLeft != new.rightToLeft || old?.treatment != new.treatment {
            started = true
            show(page: old == nil ? new.startPage : (viewControllers?.first as? CurlPage)?.spread.first ?? new.startPage, animated: false)
        }
        if let jump = new.jump, jump.token != lastJumpToken {
            lastJumpToken = jump.token
            show(page: jump.page, animated: false)
        }
    }

    private func show(page: Int, animated: Bool) {
        guard !props.spreads.isEmpty else { return }
        let spread = props.spreads[props.spreads.indexOfPage(page)]
        setViewControllers([make(spread)], direction: .forward, animated: animated)
        props.onPage(spread.first)
    }

    private func make(_ spread: Spread) -> CurlPage {
        let vc = CurlPage(spread: spread, props: props)
        vc.onEdgeTap = { [weak self] onRight in self?.step(forward: onRight == !(self?.props.rightToLeft ?? false)) }
        return vc
    }

    private func step(forward: Bool) {
        guard let current = viewControllers?.first as? CurlPage else { return }
        let index = props.spreads.indexOfPage(current.spread.first) + (forward ? 1 : -1)
        guard props.spreads.indices.contains(index) else { return }
        // forward in the book is the page curl's forward unless the book reads right to left
        let direction: UIPageViewController.NavigationDirection = (forward != props.rightToLeft) ? .forward : .reverse
        setViewControllers([make(props.spreads[index])], direction: direction, animated: true) { [weak self] _ in
            self?.props.onPage(self?.props.spreads[index].first ?? 0)
        }
    }

    private func neighbour(of vc: UIViewController, by delta: Int) -> UIViewController? {
        guard let current = vc as? CurlPage else { return nil }
        let index = props.spreads.indexOfPage(current.spread.first) + (props.rightToLeft ? -delta : delta)
        return props.spreads.indices.contains(index) ? make(props.spreads[index]) : nil
    }

    func pageViewController(_ p: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? { neighbour(of: vc, by: 1) }
    func pageViewController(_ p: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? { neighbour(of: vc, by: -1) }

    func pageViewController(_ p: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard completed, let page = viewControllers?.first as? CurlPage else { return }
        props.onPage(page.spread.first)
    }
}

final class CurlPage: UIViewController {
    let spread: Spread
    private let props: PagerProps
    var onEdgeTap: ((Bool) -> Void)?
    private let surface = SpreadView()

    init(spread: Spread, props: PagerProps) {
        self.spread = spread
        self.props = props
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        surface.frame = view.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(surface)
        surface.show(spread: spread, props: props, nextOnRight: !props.rightToLeft)
        surface.onEdgeTap = { [weak self] in self?.onEdgeTap?($0) }
    }
}

// MARK: one zoomable surface holding a page or a spread

struct ZoomState {
    var scale: CGFloat
    var center: CGPoint // as shares of the content
}

final class SpreadView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    static var maxPixel: CGFloat { max(UIScreen.main.bounds.width, UIScreen.main.bounds.height) * UIScreen.main.scale * 1.5 }

    private let scroll = UIScrollView()
    private let container = UIView()
    private var views: [UIImageView] = []
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var tasks: [Task<Void, Never>] = []
    private var shown: (spread: Spread, treatment: ImageTreatment, urls: [URL?])?
    private var images: [UIImage?] = []
    private var rawImages: [UIImage?] = []
    private var props: PagerProps?
    private var spreadPages: [Int] = []
    private var reportedZoom = false
    private var doubleTap: UITapGestureRecognizer!
    var onEdgeTap: ((Bool) -> Void)?
    private var nextOnRight = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.delegate = self
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 6
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.bouncesZoom = true
        addSubview(scroll)
        scroll.addSubview(container)
        spinner.color = .gray
        addSubview(spinner)

        doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        scroll.addGestureRecognizer(doubleTap)
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        single.require(toFail: doubleTap)
        scroll.addGestureRecognizer(single)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        if scroll.zoomScale == 1 { container.frame = bounds; layoutImages() }
    }

    func reset() {
        tasks.forEach { $0.cancel() }
        tasks = []
        scroll.zoomScale = 1
        views.forEach { $0.image = nil }
        shown = nil
    }

    func show(spread: Spread, props: PagerProps, nextOnRight: Bool) {
        self.props = props
        self.nextOnRight = nextOnRight
        backgroundColor = props.background
        scroll.maximumZoomScale = max(6, props.doubleTapScale * 2)
        let pages = props.rightToLeft && spread.isDouble ? spread.pages.reversed() : spread.pages
        let urls = pages.map(props.url)
        if let shown, shown.spread == spread, shown.urls == urls {
            // the look changed (contrast, brightness) but not the page
            if shown.treatment != props.treatment { self.shown?.treatment = props.treatment; reload(pages: pages, urls: urls, props: props, keepPixels: shown.treatment.changesPage == props.treatment.changesPage) }
            return
        }
        reset()
        spreadPages = pages
        shown = (spread, props.treatment, urls)
        while views.count < pages.count {
            let v = UIImageView()
            v.contentMode = .scaleToFill
            container.addSubview(v)
            views.append(v)
        }
        for (i, v) in views.enumerated() { v.isHidden = i >= pages.count; v.accessibilityLabel = nil }
        images = Array(repeating: nil, count: pages.count)
        rawImages = Array(repeating: nil, count: pages.count)
        reload(pages: pages, urls: urls, props: props, keepPixels: false)
    }

    private func reload(pages: [Int], urls: [URL?], props: PagerProps, keepPixels: Bool) {
        tasks.forEach { $0.cancel() }
        // a page that is already decoded is on screen before the next frame: no spinner, no flash
        let target = ImagePipeline.Target.longest(Self.maxPixel)
        var missing = false
        for i in pages.indices {
            guard let url = urls[i] else { continue }
            if !props.treatment.touchesUp, let hit = ImagePipeline.shared.cached(url, target: target, treatment: props.treatment) {
                rawImages[i] = hit; images[i] = hit; views[i].image = hit
            } else { missing = true }
        }
        layoutImages()
        if missing { spinner.startAnimating() } else { spinner.stopAnimating(); tasks = []; return }
        tasks = pages.indices.map { i in
            Task { @MainActor [weak self] in
                guard let url = urls[i], self?.images[i] == nil || props.treatment.touchesUp else { return }
                var image = keepPixels ? self?.rawImages[i] : nil
                if image == nil { image = await ImagePipeline.shared.page(for: url, maxPixel: Self.maxPixel, treatment: props.treatment) }
                guard let self, !Task.isCancelled, var shown = image else { return }
                self.rawImages[i] = shown
                if props.treatment.touchesUp {
                    let t = props.treatment
                    shown = await Task.detached(priority: .userInitiated) { PageProcessor.touchUp(shown, contrast: t.contrast, brightness: t.brightness) }.value
                }
                guard !Task.isCancelled else { return }
                self.images[i] = shown
                self.views[i].image = shown
                self.layoutImages()
                if self.images.allSatisfy({ $0 != nil }) { self.spinner.stopAnimating() }
            }
        }
    }

    // each page keeps its own shape; in a spread they sit against the spine
    private func layoutImages() {
        let count = images.count
        guard count > 0 else { return }
        let slot = count == 2 ? CGSize(width: container.bounds.width / 2, height: container.bounds.height) : container.bounds.size
        for i in 0..<count {
            guard let image = images[i] else { views[i].frame = CGRect(x: CGFloat(i) * slot.width, y: 0, width: slot.width, height: slot.height); continue }
            let ratio = image.size.width / max(image.size.height, 1)
            var w = slot.width, h = w / ratio
            if h > slot.height { h = slot.height; w = h * ratio }
            var x = CGFloat(i) * slot.width + (slot.width - w) / 2
            if count == 2 { x = i == 0 ? slot.width - w : slot.width }
            views[i].frame = CGRect(x: x, y: (slot.height - h) / 2, width: w, height: h)
        }
    }

    // MARK: zoom

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { container }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let dx = max((scroll.bounds.width - scroll.contentSize.width) / 2, 0)
        let dy = max((scroll.bounds.height - scroll.contentSize.height) / 2, 0)
        scroll.contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        let zoomed = scroll.zoomScale > 1.01
        if zoomed != reportedZoom { reportedZoom = zoomed; props?.onZoom(zoomed) }
    }

    var isZoomed: Bool { scroll.zoomScale > 1.01 }

    func zoomState() -> ZoomState? {
        guard isZoomed else { return nil }
        let size = scroll.contentSize
        return ZoomState(scale: scroll.zoomScale, center: CGPoint(x: (scroll.contentOffset.x + scroll.bounds.midX) / size.width,
                                                                   y: (scroll.contentOffset.y + scroll.bounds.midY) / size.height))
    }

    func restore(_ state: ZoomState) {
        scroll.setZoomScale(state.scale, animated: false)
        let size = scroll.contentSize
        scroll.contentOffset = CGPoint(x: state.center.x * size.width - scroll.bounds.midX, y: state.center.y * size.height - scroll.bounds.midY)
    }

    // double-tap zoom only claims touches in the middle, so a tap on the edges turns the page without waiting to see
    // whether a second tap follows
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === doubleTap else { return super.gestureRecognizerShouldBegin(g) }
        return zone(of: g.location(in: self)) == .center || isZoomed || props?.tapZones == false
    }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        if isZoomed {
            scroll.setZoomScale(1, animated: true)
        } else {
            let scale = CGFloat(props?.doubleTapScale ?? 2.5)
            let point = g.location(in: container)
            let size = CGSize(width: scroll.bounds.width / scale, height: scroll.bounds.height / scale)
            scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let zone = zone(of: g.location(in: self))
        if isZoomed || zone == .center || props?.tapZones == false { props?.onCenterTap(); return }
        onEdgeTap?(zone == .right)
    }

    private enum Zone { case left, center, right }

    private func zone(of point: CGPoint) -> Zone {
        guard let props, props.tapZones else { return .center }
        let x = point.x / max(bounds.width, 1)
        let edge = props.tapEdge
        let zone: Zone = x < edge ? .left : (x > 1 - edge ? .right : .center)
        return zone
    }
}

final class SpreadCell: UICollectionViewCell {
    static let id = "spread"
    private let surface = SpreadView()
    var onEdgeTap: ((Bool) -> Void)? { didSet { surface.onEdgeTap = onEdgeTap } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        surface.frame = contentView.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(surface)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        surface.reset()
    }

    func show(spread: Spread, props: PagerProps, nextOnRight: Bool) { surface.show(spread: spread, props: props, nextOnRight: nextOnRight) }
    func configure(_ props: PagerProps) { if let s = surface.currentSpread { surface.show(spread: s, props: props, nextOnRight: !props.rightToLeft) } }
    func zoomState() -> ZoomState? { surface.zoomState() }
    func restore(_ state: ZoomState) { DispatchQueue.main.async { self.surface.restore(state) } }
}

extension SpreadView {
    var currentSpread: Spread? { shown?.spread }
}
