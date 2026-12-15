import SwiftUI
import UIKit

// A place in the book: a section and a page of it (-1 is its last page, before the section is known)
struct PageSlot: Equatable {
    var section: Int
    var page: Int
}

// One page on its way to the screen. Until its section is laid out it shows a spinner, and fills in the moment it can. When a foldable
// is held open like a book each page is half the screen, and the pager turns them in pairs like the pages of a book.
@MainActor
final class BookPageController: UIViewController {
    var slot: PageSlot
    unowned let book: BookModel
    private let pageView = BookPageView()
    private let spinner = UIActivityIndicatorView(style: .medium)

    init(slot: PageSlot, book: BookModel) {
        self.slot = slot
        self.book = book
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = pageView
        pageView.backgroundColor = book.background
        spinner.hidesWhenStopped = true
        spinner.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        spinner.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        view.addSubview(spinner)
        resolve()
    }

    var resolved: Bool { book.layout(for: slot.section) != nil }

    @discardableResult
    func resolve() -> Bool {
        guard isViewLoaded else { return false }
        guard let layout = book.layout(for: slot.section) else {
            spinner.color = UIColor(book.style?.palette.text ?? .gray)
            spinner.startAnimating()
            book.build(slot.section)
            return false
        }
        // in a book of two pages a section has an even number of them: the one that fills it out is blank
        let count = book.spread ? layout.pageCount + layout.pageCount % 2 : layout.pageCount
        if slot.page < 0 { slot.page = count - 1 }
        slot.page = min(slot.page, count - 1)
        spinner.stopAnimating()
        pageView.configure(layout: slot.page < layout.pageCount ? layout : nil, section: slot.section, page: slot.page, host: book)
        return true
    }

    func refresh() { if resolved { pageView.refresh() } }
    func select(_ range: Range<Int>) { pageView.select(plain: range) }
    func clearSelection() { pageView.clearSelection(notify: false) }
}

@MainActor
final class BookPagerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    let book: BookModel
    private var pageVC: UIPageViewController?
    private var turn: PageTurn
    private var transitioning = false
    private var queued: (PageSlot, Int, Bool)?
    private let live = NSHashTable<BookPageController>.weakObjects()
    private var lookStyle: BookStyle?

    init(book: BookModel) {
        self.book = book
        turn = book.settings.pageTurn
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = book.background
        install()
        book.navigate = { [weak self] slot, direction, animated in self?.show(slot, direction: direction, animated: animated) }
        book.pagesChanged = { [weak self] in self?.live.allObjects.forEach { $0.refresh() } }
        book.layoutArrived = { [weak self] n in self?.layoutArrived(n) }
        book.pagingEnabled = { [weak self] on in self?.pagingScroll?.isScrollEnabled = on }
        book.selectRange = { [weak self] range in self?.visible.forEach { $0.select(range) } }
        if let slot = book.pendingSlot { book.pendingSlot = nil; show(slot, direction: 1, animated: false) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateSpine()
        pushLook()
    }

    // two pages side by side: the pager is built again, as each of its pages is now a pair
    func setSpread(_ on: Bool) {
        guard on != book.spread else { return }
        book.spread = on
        reinstall()
        pushLook()
        updateSpine()
    }

    func apply(style: BookStyle) {
        lookStyle = style
        view.backgroundColor = book.background
        if book.settings.pageTurn.curls != turn.curls { turn = book.settings.pageTurn; reinstall() } else { turn = book.settings.pageTurn }
        pushLook()
    }

    private func pushLook() {
        guard let lookStyle, view.bounds.width > 0 else { return }
        let size = view.bounds.size
        book.updateLook(style: lookStyle, pageSize: book.spread ? CGSize(width: size.width / 2, height: size.height) : size, traits: traitCollection)
    }

    // the spine of a book held open: drawn here, over the pages it divides, so that it stands exactly between them
    private var spine: UIHostingController<BookSpine>?

    private func updateSpine() {
        guard book.spread, let pageVC else { spine?.view.removeFromSuperview(); spine?.removeFromParent(); spine = nil; return }
        let host = spine ?? UIHostingController(rootView: BookSpine(color: book.style?.palette.text ?? .gray))
        host.rootView = BookSpine(color: book.style?.palette.text ?? .gray)
        if spine == nil {
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            host.safeAreaRegions = []
            addChild(host)
            view.addSubview(host.view)
            host.didMove(toParent: self)
            spine = host
        }
        host.view.frame = pageVC.view.frame
        view.bringSubviewToFront(host.view)
    }

    private var pagingScroll: UIScrollView? { pageVC?.view.subviews.compactMap { $0 as? UIScrollView }.first }

    private var visible: [BookPageController] { (pageVC?.viewControllers ?? []).compactMap { $0 as? BookPageController } }

    // MARK: the page controller underneath

    private func install() {
        // held open like a book: two pages, turned with the curl of a real book, the spine in the middle
        let vc: UIPageViewController
        if book.spread && !UIAccessibility.isReduceMotionEnabled {
            vc = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal,
                                      options: [.interPageSpacing: 0, .spineLocation: NSNumber(value: UIPageViewController.SpineLocation.mid.rawValue)])
            vc.isDoubleSided = true
        } else {
            vc = UIPageViewController(transitionStyle: turn.curls ? .pageCurl : .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 0])
            vc.isDoubleSided = false
        }
        vc.dataSource = self
        vc.delegate = self
        addChild(vc)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        vc.view.backgroundColor = book.background
        view.addSubview(vc.view)
        vc.didMove(toParent: self)
        // the page's own taps decide what a tap does; the curl's turn-on-tap would take them first
        vc.gestureRecognizers.filter { $0 is UITapGestureRecognizer }.forEach { $0.isEnabled = false }
        pageVC = vc
    }

    private func reinstall() {
        let here = visible.first?.slot
        pageVC?.willMove(toParent: nil)
        pageVC?.view.removeFromSuperview()
        pageVC?.removeFromParent()
        install()
        if let here { show(here, direction: 1, animated: false) }
    }

    private func makePage(_ slot: PageSlot) -> BookPageController {
        let c = BookPageController(slot: slot, book: book)
        live.add(c)
        return c
    }

    private func layoutArrived(_ n: Int) {
        for c in live.allObjects where c.slot.section == n && !c.resolved {
            c.resolve()
            if visible.contains(where: { $0 === c }) { reportCurrent() }
        }
    }

    // MARK: moving

    private func show(_ slot: PageSlot, direction: Int, animated: Bool) {
        guard let pageVC else { return }
        if transitioning { queued = (slot, direction, animated); return }
        // a spread starts on its left page; the one across from it is the next of the book, or a blank at the end
        var slot = slot
        if book.spread, slot.page > 0 { slot.page -= slot.page % 2 }
        let c = makePage(slot)
        let pair: [UIViewController]
        if book.spread {
            let across = following(slot) ?? PageSlot(section: slot.section, page: 100_000)
            pair = [c, makePage(across)]
        } else {
            pair = [c]
        }
        // a book set in columns is read from the right: the next page is the one to the left, so the pages slide the other way
        let leftward = book.layout(for: slot.section)?.section.vertical == true
        let dir: UIPageViewController.NavigationDirection = (direction >= 0) != leftward ? .forward : .reverse
        let done: (Bool) -> Void = { [weak self] _ in
            guard let self else { return }
            self.transitioning = false
            self.reportCurrent()
            if let q = self.queued { self.queued = nil; self.show(q.0, direction: q.1, animated: q.2) }
        }
        transitioning = true
        if animated, book.spread || turn == .slide || turn == .flip {
            pageVC.setViewControllers(pair, direction: dir, animated: true, completion: done)
        } else if (animated && turn == .fade) || (!animated && book.hasStarted) {
            UIView.transition(with: pageVC.view, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                pageVC.setViewControllers(pair, direction: dir, animated: false)
            } completion: { _ in done(true) }
        } else {
            pageVC.setViewControllers(pair, direction: dir, animated: false)
            done(true)
        }
    }

    private func reportCurrent() {
        guard let c = visible.first, c.resolved else { return }
        book.pageShown(section: c.slot.section, page: c.slot.page)
    }

    // MARK: data source

    // the page after a slot, in a book of two pages: a section's pages come in pairs, the last one made up with a blank if need be
    private func following(_ slot: PageSlot) -> PageSlot? {
        guard let layout = book.layout(for: slot.section) else { return nil }
        let count = layout.pageCount + layout.pageCount % 2
        if slot.page + 1 < count { return PageSlot(section: slot.section, page: slot.page + 1) }
        if slot.section < book.sections - 1 { return PageSlot(section: slot.section + 1, page: 0) }
        return nil
    }

    private func preceding(_ slot: PageSlot) -> PageSlot? {
        guard book.layout(for: slot.section) != nil else { return nil }
        if slot.page > 0 { return PageSlot(section: slot.section, page: slot.page - 1) }
        if slot.section > 0 { return PageSlot(section: slot.section - 1, page: -1) }
        return nil
    }

    private func nextPage(after c: BookPageController) -> UIViewController? {
        if book.spread { return following(c.slot).map(makePage) }
        guard let layout = book.layout(for: c.slot.section) else { return nil }
        if c.slot.page < layout.pageCount - 1 { return makePage(PageSlot(section: c.slot.section, page: c.slot.page + 1)) }
        if c.slot.section < book.sections - 1 { return makePage(PageSlot(section: c.slot.section + 1, page: 0)) }
        return nil
    }

    private func previousPage(before c: BookPageController) -> UIViewController? {
        if book.spread { return preceding(c.slot).map(makePage) }
        guard book.layout(for: c.slot.section) != nil else { return nil }
        if c.slot.page > 0 { return makePage(PageSlot(section: c.slot.section, page: c.slot.page - 1)) }
        if c.slot.section > 0 { return makePage(PageSlot(section: c.slot.section - 1, page: -1)) }
        return nil
    }

    // in columns the book is read from the right, so what lies to the right of a page is the one before it
    func pageViewController(_ p: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
        guard let c = vc as? BookPageController else { return nil }
        return book.layout(for: c.slot.section)?.section.vertical == true ? previousPage(before: c) : nextPage(after: c)
    }

    func pageViewController(_ p: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
        guard let c = vc as? BookPageController else { return nil }
        return book.layout(for: c.slot.section)?.section.vertical == true ? nextPage(after: c) : previousPage(before: c)
    }

    func pageViewController(_ p: UIPageViewController, willTransitionTo pending: [UIViewController]) { transitioning = true }

    func pageViewController(_ p: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        transitioning = false
        if completed { book.clearSelection(); reportCurrent() }
        if let q = queued { queued = nil; show(q.0, direction: q.1, animated: q.2) }
    }
}

extension PageTurn { var curls: Bool { self == .flip } }

struct BookPagerView: UIViewControllerRepresentable {
    let book: BookModel
    let style: BookStyle
    var spread = false

    func makeUIViewController(context: Context) -> BookPagerController {
        book.spread = spread
        let c = BookPagerController(book: book)
        c.apply(style: style)
        return c
    }

    func updateUIViewController(_ c: BookPagerController, context: Context) {
        c.setSpread(spread)
        c.apply(style: style)
    }
}
