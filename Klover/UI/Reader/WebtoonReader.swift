import SwiftUI
import UIKit

// Vertical strip. Every piece is laid out at its real aspect ratio (Kavita sends the sizes up front), so the scroll height is
// known before a single picture has loaded and the place never jumps. A UIKit collection view: rows are reused, pictures are
// decoded off the main thread to the width they are shown at, the next ones are fetched ahead, and a very tall piece is
// shown in slices, since a single texture cannot be taller than the GPU allows.
struct WebtoonReader: UIViewControllerRepresentable {
    let pages: [FileDimensionDto]
    let count: Int
    let startIndex: Int
    let background: Color
    let treatment: ImageTreatment
    // points per second, nil when auto-scroll is off
    let autoScrollSpeed: Double?
    let url: (Int) -> URL?
    let onPage: (Int) -> Void
    let onTap: () -> Void
    var onAutoScrollEnd: () -> Void = {}
    let ui: ReaderUI

    func makeUIViewController(context: Context) -> WebtoonController {
        let c = WebtoonController()
        c.configure(self, first: true)
        return c
    }

    func updateUIViewController(_ c: WebtoonController, context: Context) { c.configure(self, first: false) }
}

final class StripLayout: UICollectionViewLayout {
    var aspects: [CGFloat] = []      // height over width, per row
    var zoom: CGFloat = 1
    private var offsets: [CGFloat] = []
    private var heights: [CGFloat] = []
    private var width: CGFloat = 0
    private var total: CGFloat = 0

    override func prepare() {
        guard let collection = collectionView else { return }
        width = collection.bounds.width * zoom
        offsets.removeAll(keepingCapacity: true)
        heights.removeAll(keepingCapacity: true)
        var y: CGFloat = 0
        for a in aspects {
            offsets.append(y)
            let h = (width * a).rounded()
            heights.append(h)
            y += h
        }
        total = y
    }

    override var collectionViewContentSize: CGSize { CGSize(width: width, height: total) }

    func top(of row: Int) -> CGFloat { row < offsets.count ? offsets[row] : 0 }

    // the row that holds a vertical position
    func row(at y: CGFloat) -> Int {
        guard !offsets.isEmpty else { return 0 }
        var lo = 0, hi = offsets.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if offsets[mid] <= y { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard !offsets.isEmpty else { return [] }
        var out: [UICollectionViewLayoutAttributes] = []
        var i = row(at: max(rect.minY, 0))
        while i < offsets.count, offsets[i] < rect.maxY {
            out.append(attributes(i))
            i += 1
        }
        return out
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        indexPath.item < offsets.count ? attributes(indexPath.item) : nil
    }

    private func attributes(_ i: Int) -> UICollectionViewLayoutAttributes {
        let a = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: i, section: 0))
        a.frame = CGRect(x: 0, y: offsets[i], width: width, height: heights[i])
        return a
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != (collectionView?.bounds.width ?? 0)
    }
}

final class StripCell: UICollectionViewCell {
    static let id = "strip"
    private var slices: [UIImageView] = []
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var task: Task<Void, Never>?
    private(set) var loadedWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        spinner.color = .gray
        contentView.addSubview(spinner)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        spinner.center = CGPoint(x: bounds.midX, y: min(bounds.midY, 200))
        layoutSlices()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        slices.forEach { $0.image = nil; $0.isHidden = true }
        loadedWidth = 0
    }

    private var current: UIImage?

    func load(url: URL?, widthPx: CGFloat, treatment: ImageTreatment, report: @escaping (CGFloat) -> Void) {
        guard let url else { return }
        // already decoded wide enough: on screen at once
        if let hit = ImagePipeline.shared.cached(url, target: .width(widthPx)), !treatment.touchesUp {
            show(hit); loadedWidth = widthPx; spinner.stopAnimating(); return
        }
        spinner.startAnimating()
        task?.cancel()
        task = Task { @MainActor [weak self] in
            guard var image = await ImagePipeline.shared.strip(for: url, width: widthPx), !Task.isCancelled else { return }
            if treatment.touchesUp {
                let t = treatment
                image = await Task.detached(priority: .userInitiated) { PageProcessor.touchUp(image, contrast: t.contrast, brightness: t.brightness) }.value
                if Task.isCancelled { return }
            }
            guard let self else { return }
            self.spinner.stopAnimating()
            self.loadedWidth = widthPx
            self.show(image)
            if image.size.width > 0 { report(image.size.height / image.size.width) }
        }
    }

    private func show(_ image: UIImage) {
        current = image
        layoutSlices()
    }

    // a picture taller than a texture can be goes in as several, cut without copying its pixels
    private func layoutSlices() {
        guard let image = current, let cg = image.cgImage, bounds.width > 0 else { return }
        let sliceHeight = 4096
        let count = max(1, Int((CGFloat(cg.height) / CGFloat(sliceHeight)).rounded(.up)))
        while slices.count < count {
            let v = UIImageView()
            v.contentMode = .scaleToFill
            contentView.insertSubview(v, belowSubview: spinner)
            slices.append(v)
        }
        let scale = bounds.height / CGFloat(cg.height)
        for i in 0..<slices.count {
            guard i < count else { slices[i].isHidden = true; continue }
            let y = i * sliceHeight
            let h = min(sliceHeight, cg.height - y)
            if slices[i].image == nil || slices[i].tag != cg.width * 100000 + y, let piece = cg.cropping(to: CGRect(x: 0, y: y, width: cg.width, height: h)) {
                slices[i].image = UIImage(cgImage: piece)
                slices[i].tag = cg.width * 100000 + y
            }
            slices[i].isHidden = false
            slices[i].frame = CGRect(x: 0, y: CGFloat(y) * scale, width: bounds.width, height: (CGFloat(h) * scale).rounded(.up) + (i < count - 1 ? 1 : 0))
        }
    }
}

final class WebtoonController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDataSourcePrefetching,
    UIGestureRecognizerDelegate {
    private var props: WebtoonReader!
    private let layout = StripLayout()
    private var collection: UICollectionView!
    private var didStart = false
    private var reported = -1
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var zoom: CGFloat = 1
    private var pinchBase: CGFloat = 1
    private var treatment = ImageTreatment()
    private var measured: [Int: CGFloat] = [:]
    private var sharpTask: Task<Void, Never>?

    private var screenScale: CGFloat { view.window?.screen.scale ?? UIScreen.main.scale }
    private var targetWidthPx: CGFloat { (view.bounds.width * zoom * screenScale).rounded() }

    func configure(_ new: WebtoonReader, first: Bool) {
        let old = props
        props = new
        guard isViewLoaded else { return }
        let color = UIColor(new.background)
        view.backgroundColor = color
        collection.backgroundColor = color
        if first || old?.count != new.count || old?.pages != new.pages { rebuildAspects(); collection.reloadData() }
        if old?.treatment != new.treatment { treatment = new.treatment; for case let c as StripCell in collection.visibleCells { reload(c) } }
        setAutoScroll(new.autoScrollSpeed)
        new.ui.scrollHandler = { [weak self] fraction in self?.scroll(toFraction: fraction) }
        new.ui.pageHandler = { [weak self] page in self?.scroll(toPage: page) }
    }

    // to a place in the strip given as how far down it is: the same scale as the thumb, a plain share of the way it can be scrolled
    private func scroll(toFraction f: Double) {
        guard props.count > 0, didStart else { return }
        let maxY = max(collection.contentSize.height - collection.bounds.height, 0)
        collection.setContentOffset(CGPoint(x: 0, y: CGFloat(min(max(f, 0), 1)) * maxY), animated: false)
    }

    private func scroll(toPage page: Int) {
        guard props.count > 0, didStart else { return }
        let maxY = max(collection.contentSize.height - collection.bounds.height, 0)
        collection.setContentOffset(CGPoint(x: 0, y: min(layout.top(of: min(max(page, 0), props.count - 1)), maxY)), animated: false)
    }

    // how far down the strip the reader is, and which piece is at the top
    private func reportFraction() {
        let y = collection.contentOffset.y
        let maxY = max(collection.contentSize.height - collection.bounds.height, 0)
        let f = maxY > 0 ? Double(min(max(y / maxY, 0), 1)) : 0
        let page = min(max(layout.row(at: max(y, 0)), 0), max(props.count - 1, 0)) + 1
        if abs(props.ui.scrollFraction - f) > 0.0004 { props.ui.scrollFraction = f }
        if props.ui.scrollPage != page { props.ui.scrollPage = page }
    }

    private func rebuildAspects() {
        var dims: [Int: FileDimensionDto] = [:]
        for d in props.pages { dims[d.pageNumber] = d }
        layout.aspects = (0..<props.count).map { i in
            if let m = measured[i] { return m }
            if let d = dims[i] ?? (i < props.pages.count ? props.pages[i] : nil), d.width > 0, d.height > 0 { return CGFloat(d.height) / CGFloat(d.width) }
            return 1.5
        }
        layout.invalidateLayout()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        layout.zoom = zoom
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.dataSource = self
        collection.delegate = self
        collection.prefetchDataSource = self
        collection.register(StripCell.self, forCellWithReuseIdentifier: StripCell.id)
        // the progress control on the right edge is the indicator: the system one would be drawn over it
        collection.showsVerticalScrollIndicator = false
        collection.showsHorizontalScrollIndicator = false
        collection.contentInsetAdjustmentBehavior = .never
        collection.alwaysBounceVertical = true
        collection.isPrefetchingEnabled = true
        view.addSubview(collection)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pinch.delegate = self
        collection.addGestureRecognizer(pinch)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        collection.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        single.require(toFail: double)
        collection.addGestureRecognizer(single)
        treatment = props.treatment
        rebuildAspects()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !didStart, view.bounds.width > 0, props.count > 0 {
            didStart = true
            collection.layoutIfNeeded()
            collection.contentOffset.y = layout.top(of: min(props.startIndex, props.count - 1))
            reportVisible()
        }
    }

    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); setAutoScroll(nil) }

    // MARK: rows

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int { props.count }

    func collectionView(_ cv: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: StripCell.id, for: indexPath) as! StripCell
        cell.backgroundColor = view.backgroundColor
        load(cell, row: indexPath.item)
        return cell
    }

    private func load(_ cell: StripCell, row: Int) {
        cell.load(url: props.url(row), widthPx: targetWidthPx, treatment: treatment) { [weak self] aspect in self?.measured(row, aspect) }
    }

    private func reload(_ cell: StripCell) {
        if let i = collection.indexPath(for: cell)?.item { load(cell, row: i) }
    }

    // a piece whose size the server did not give: its real shape is taken once it is known
    private func measured(_ row: Int, _ aspect: CGFloat) {
        guard layout.aspects.indices.contains(row), abs(layout.aspects[row] - aspect) > 0.02, measured[row] == nil else { return }
        let hadSize = props.pages.contains { $0.pageNumber == row && $0.width > 0 }
        guard !hadSize else { return }
        measured[row] = aspect
        let anchor = collection.contentOffset.y
        let before = layout.top(of: row + 1) - layout.top(of: row)
        layout.aspects[row] = aspect
        layout.invalidateLayout()
        collection.layoutIfNeeded()
        // rows above the one on screen changing height must not push the page away
        if layout.top(of: row) < anchor { collection.contentOffset.y = anchor + (layout.top(of: row + 1) - layout.top(of: row) - before) }
    }

    func collectionView(_ cv: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        let urls = indexPaths.compactMap { props.url($0.item) }
        ImagePipeline.shared.prefetch(urls, target: .width(targetWidthPx))
    }

    // MARK: place

    func scrollViewDidScroll(_ scrollView: UIScrollView) { if didStart { reportVisible(); reportFraction() } }

    // the last row the reader has had in view
    private func reportVisible() {
        let bottom = collection.contentOffset.y + collection.bounds.height - 1
        let row = min(max(layout.row(at: max(bottom, 0)), 0), props.count - 1)
        if row != reported { reported = row; props.onPage(row) }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if link != nil { props.onAutoScrollEnd() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { warm() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { warm() } }

    // the few rows ahead are fetched while the reader is reading the ones in view
    private func warm() {
        let bottom = collection.contentOffset.y + collection.bounds.height
        let first = layout.row(at: max(bottom, 0))
        let urls = (first...min(first + 3, props.count - 1)).compactMap { props.url($0) }
        ImagePipeline.shared.prefetch(urls, target: .width(targetWidthPx))
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        let row = layout.row(at: collection.contentOffset.y)
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in
            self.layout.invalidateLayout()
            self.collection.layoutIfNeeded()
            self.collection.contentOffset.y = self.layout.top(of: row)
        })
    }

    // MARK: zoom and taps

    @objc private func tapped() { props.onTap() }

    @objc private func doubleTapped(_ g: UITapGestureRecognizer) {
        setZoom(zoom > 1.01 ? 1 : 2, around: g.location(in: collection), animated: true)
    }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began: pinchBase = zoom
        case .changed: setZoom(min(max(pinchBase * g.scale, 1), 4), around: g.location(in: collection), animated: false)
        case .ended, .cancelled:
            if zoom < 1.05 { setZoom(1, around: g.location(in: collection), animated: true) }
            sharpen()
        default: break
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // keeps the point under the fingers where it was while the strip grows or shrinks
    private func setZoom(_ new: CGFloat, around point: CGPoint, animated: Bool) {
        let old = zoom
        guard abs(new - old) > 0.001 else { return }
        let content = collection.contentSize
        let unit = CGPoint(x: content.width > 0 ? point.x / content.width : 0, y: content.height > 0 ? point.y / content.height : 0)
        let screenPoint = CGPoint(x: point.x - collection.contentOffset.x, y: point.y - collection.contentOffset.y)
        let apply = {
            self.zoom = new
            self.layout.zoom = new
            self.layout.invalidateLayout()
            self.collection.layoutIfNeeded()
            let size = self.collection.contentSize
            let maxX = max(size.width - self.collection.bounds.width, 0), maxY = max(size.height - self.collection.bounds.height, 0)
            self.collection.contentOffset = CGPoint(x: min(max(unit.x * size.width - screenPoint.x, 0), maxX), y: min(max(unit.y * size.height - screenPoint.y, 0), maxY))
        }
        if animated { UIView.animate(withDuration: 0.25, animations: apply) { _ in self.sharpen() } } else { apply() }
        collection.alwaysBounceHorizontal = new > 1.01
    }

    // after the zoom settles the rows in view get pictures as sharp as they are shown
    private func sharpen() {
        sharpTask?.cancel()
        sharpTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard let self, !Task.isCancelled else { return }
            for case let cell as StripCell in self.collection.visibleCells where cell.loadedWidth < self.targetWidthPx { self.reload(cell) }
        }
    }

    // MARK: auto-scroll

    private func setAutoScroll(_ speed: Double?) {
        if speed == nil { link?.invalidate(); link = nil; return }
        guard link == nil else { return }
        lastTick = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick(_ l: CADisplayLink) {
        guard let speed = props.autoScrollSpeed else { return }
        let dt = l.timestamp - lastTick
        lastTick = l.timestamp
        let maxY = collection.contentSize.height - collection.bounds.height
        if collection.contentOffset.y >= maxY - 1 { props.onAutoScrollEnd(); return }
        collection.contentOffset.y = min(collection.contentOffset.y + CGFloat(speed * dt), maxY)
    }
}
