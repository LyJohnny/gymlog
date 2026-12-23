import SwiftUI
import UIKit

extension EnvironmentValues {
    /// The page a screen sits on (nil outside the pager). An object that never changes, not a Bool: a changed environment
    /// value at a page's root made every view on the page check itself again (~35 ms) in the frame of each tab tap.
    /// Use it through `onTabShown`.
    @Entry var pageState: PageState?
}

extension View {
    /// Runs `action` each time this screen's tab has been chosen, once the change has been drawn. Pages stay alive side by
    /// side (`TabPager`) and never disappear, so they get no onAppear for that. The screen's own body does not re-run.
    func onTabShown(_ action: @escaping @MainActor () async -> Void) -> some View {
        background { TabShownObserver(action: action) }
    }
}

private struct TabShownObserver: View {
    @Environment(\.pageState) private var page
    let action: @MainActor () async -> Void

    var body: some View {
        Color.clear
            .task(id: page?.active) {
                guard page?.active == true else { return }
                // Past the bar's lens glide (0.3 s): what comes back may redraw the page.
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { await action() }
            }
    }
}

/// Sideways position of the pages, in points from the selected page (0 = at rest, negative = the page on the right is
/// coming in). Observable so the bar's pill follows it; the pages themselves are moved by `onOffset` in UIKit, so a
/// drag frame never re-renders a screen. Settling is a hand-run spring (not a SwiftUI animation) so a new drag can
/// pick the pages up mid-flight.
@Observable @MainActor final class TabPagerModel {
    var offset: CGFloat = 0 {
        didSet { if offset != oldValue { onOffset?(offset) } }
    }

    /// The floating bar is shrunk (pass 9): set by `PagerController` from the touched page's vertical scrolling.
    var barShrunk = false

    /// Shrinks or restores the bar; no change notification when it already is.
    func setBarShrunk(_ shrunk: Bool) {
        if barShrunk != shrunk { barShrunk = shrunk }
    }

    /// The bar's button of the tab that is already showing was tapped (`PagerController.goHome`).
    @ObservationIgnored var onReselect: (() -> Void)?

    @ObservationIgnored var onOffset: ((CGFloat) -> Void)?
    @ObservationIgnored var onSettled: (() -> Void)?
    @ObservationIgnored private var velocity: CGFloat = 0
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval = 0

    /// Springs `offset` to 0, starting at `velocity` (points per second, finger velocity at release).
    func settle(velocity v: CGFloat) {
        velocity = v
        last = 0
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) // ProMotion
        l.add(to: .main, forMode: .common)
        link = l
    }

    /// Stops a settle where it is (a new drag grabs the pages).
    func stop() {
        link?.invalidate()
        link = nil
    }

    /// Stops and puts the pages at rest at once (tab tapped, Reduce Motion).
    func jump() {
        stop()
        offset = 0
        onSettled?()
    }

    /// Spring with response 0.34 s and damping 0.92: no visible overshoot, quick settle.
    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = last == 0 ? 1.0 / 120 : min(now - last, 1.0 / 30)
        last = now
        let response = 0.34, damping = 0.92
        let k = pow(2 * .pi / response, 2), c = 4 * .pi * damping / response
        var x = Double(offset), v = Double(velocity)
        let steps = max(1, Int((dt * 480).rounded(.up)))
        let h = dt / Double(steps)
        for _ in 0..<steps {
            v += (-k * x - c * v) * h
            x += v * h
        }
        if abs(x) < 0.4 && abs(v) < 8 {
            velocity = 0
            stop()
            offset = 0
            onSettled?()
        } else {
            velocity = CGFloat(v)
            offset = CGFloat(x)
        }
    }

    /// iOS-style rubber band: resistance grows with distance, never past half a page.
    static func rubberBand(_ x: CGFloat, _ d: CGFloat) -> CGFloat {
        let r = (1 - 1 / (abs(x) * 0.55 / d + 1)) * d * 0.5
        return x < 0 ? -r : r
    }
}

/// The four root screens side by side, one page wide each, like a paging scroll view. Each page is its own
/// `UIHostingController` that is never removed (each keeps its scroll position and navigation path), built when it or a
/// neighbour is shown or shortly after launch, and whose root is never replaced (`onTabShown` watches its
/// `PageState`, flipped once the pages are at rest). At rest only the selected page is visible; the others are `isHidden` (out of
/// hit testing, drawing and the status-bar scroll-to-top), and every page but the selected one has
/// `accessibilityElementsHidden`, also while it slides out (VoiceOver and UI tests see one tab; SwiftUI's
/// `accessibilityHidden` and UIKit flags on pages inside ONE SwiftUI tree did not work: they were still listed, so
/// each page is its own hosting controller). A sideways drag (`TabSwipeGuard` decides when) shows both neighbours and moves the pages
/// 1:1 by frame (UIKit only, no SwiftUI update per frame); past the first and last tab it rubber-bands. Release snaps
/// by position + velocity with a spring that keeps the finger's speed. Reduce Motion: nothing follows the finger, the
/// tab changes at once on release. Pages get the bars' height as extra bottom safe area.
struct TabPager: UIViewControllerRepresentable {
    @Binding var selection: AppTab
    let model: TabPagerModel
    /// Height of the floating bars from the screen's bottom edge; pages get what of it lies above the bottom safe area
    /// as extra bottom safe area (content scrolls under the bars, the last row ends above them).
    let bottomInset: CGFloat
    /// A page's SwiftUI root. It must carry the environment it needs: a separate hosting controller does not inherit
    /// RootView's. `pageState` is added by the pager.
    let page: (AppTab) -> AnyView
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> PagerController {
        let c = PagerController()
        c.pan.addTarget(context.coordinator, action: #selector(Coordinator.handle(_:)))
        model.onOffset = { [weak c] x in c?.offset = x }
        model.onReselect = { [weak c] in c?.goHome() }
        c.model = model
        model.onSettled = { [weak c] in
            c?.moving = false
            c?.applyActiveIfResting()
        }
        return c
    }

    func updateUIViewController(_ c: PagerController, context: Context) {
        context.coordinator.parent = self
        c.bottomInset = bottomInset
        c.makePage = page
        // Only the selected page is built here (at launch: Start alone); the others one at a time shortly after
        // (`prewarmNext`), or when a drag begins. A page's root is set once: re-setting it on every tab change re-ran each screen's body
        // (History's month grouping of 1,349 workouts) in the frames right after the finger let go.
        c.build(selection)
        c.index = selection.index
        c.applyActiveIfResting()
        c.layoutPages()
    }

    @MainActor final class Coordinator: NSObject {
        var parent: TabPager
        /// `offset` when the current drag began (non-zero when it caught a settle mid-flight).
        private var base: CGFloat = 0

        init(_ parent: TabPager) { self.parent = parent }

        @objc func handle(_ pan: UIPanGestureRecognizer) {
            guard let c = pan.view?.next as? PagerController else { return }
            let t = pan.translation(in: pan.view).x
            switch pan.state {
            case .began:
                parent.model.stop()
                base = parent.model.offset
                c.moving = true
                changed(t, c)
            case .changed: changed(t, c)
            case .ended: ended(t, pan.velocity(in: pan.view).x, c)
            case .cancelled, .failed: ended(0, 0, c, cancelled: true)
            default: break
            }
        }

        /// Follows the finger, at most one page either way; past the first or last tab it rubber-bands.
        private func changed(_ t: CGFloat, _ c: PagerController) {
            guard !parent.reduceMotion else { return }
            let width = c.pageWidth, tab = parent.selection
            var x = min(max(base + t, -width), width)
            if (x > 0 && tab.neighbour(-1) == nil) || (x < 0 && tab.neighbour(1) == nil) {
                x = TabPagerModel.rubberBand(x, width)
            }
            parent.model.offset = x
        }

        /// Where the pages would coast to (position + velocity x 0.2 s) decides: past half a page moves one tab that
        /// way, otherwise back. The tab changes at release (bar and VoiceOver follow at once); the pages spring from
        /// where they are, carrying the finger's speed.
        private func ended(_ t: CGFloat, _ v: CGFloat, _ c: PagerController, cancelled: Bool = false) {
            let width = c.pageWidth, model = parent.model
            let x = parent.reduceMotion ? t : model.offset
            let projected = x + v * 0.2
            let step = cancelled ? 0 : projected < -width / 2 ? 1 : projected > width / 2 ? -1 : 0
            let next = step == 0 ? nil : parent.selection.neighbour(step)
            guard !parent.reduceMotion else {
                model.jump()
                if let next { parent.selection = next }
                return
            }
            if let next {
                // The same place on screen, now measured from the new page.
                c.index = next.index
                model.offset = x + CGFloat(step) * width
                parent.selection = next
            }
            model.settle(velocity: cancelled ? 0 : v)
        }
    }
}

/// UIKit container for the pages: places them by frame from `index` and `offset`.
final class PagerController: UIViewController {
    let pan = UIPanGestureRecognizer()
    private let swipeGuard = TabSwipeGuard()
    private(set) var hosts: [AppTab: UIHostingController<PageRoot>] = [:]
    /// Each page's `active` flag, observed inside the page (changing it never replaces the page's root).
    private var states: [AppTab: PageState] = [:]
    var makePage: ((AppTab) -> AnyView)?
    private var prewarmed = false
    weak var model: TabPagerModel?
    /// The vertical scroll view the finger last touched; its scrolling shrinks / restores the bar.
    private weak var watched: UIScrollView?
    private var watch: NSKeyValueObservation?
    private var lastY: CGFloat = 0
    /// Scroll distance in the current direction (positive = content moving up, "scrolling down").
    private var travel: CGFloat = 0
    var index = AppTab.start.index { didSet { if index != oldValue { layoutPages() } } }
    var bottomInset: CGFloat = 0
    var pageWidth: CGFloat { max(view.bounds.width, 1) }
    var offset: CGFloat = 0 { didSet { layoutPages() } }
    /// A drag or settle is under way: both neighbours are shown.
    var moving = false {
        didSet {
            guard moving != oldValue else { return }
            // Right after launch the pages next door may not be there yet.
            if moving { for t in AppTab.allCases where abs(t.index - index) == 1 { build(t) } }
            #if DEBUG
            FrameStats.shared.swipeActive = moving
            #endif
            layoutPages()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.bg)
        pan.maximumNumberOfTouches = 1
        pan.delegate = swipeGuard
        swipeGuard.onTouch = { [weak self] v in self?.watchScroll(under: v) }
        view.addGestureRecognizer(pan)
    }

    /// Builds the page for `t` once (later calls do nothing) and lays it out at once, hidden, so its first frame on
    /// screen is not also its first build.
    func build(_ t: AppTab) {
        guard hosts[t] == nil, let makePage else { return }
        let state = PageState(active: t.index == index)
        let host = UIHostingController(rootView: PageRoot(state: state, content: makePage(t)))
        host.view.backgroundColor = UIColor(Theme.bg)
        addChild(host)
        view.addSubview(host.view)
        host.didMove(toParent: self)
        hosts[t] = host
        states[t] = state
        layoutPages()
        #if DEBUG
        LaunchTrace.mark("page \(t.id): made")
        #endif
        host.view.layoutIfNeeded()
        #if DEBUG
        LaunchTrace.mark("page \(t.id): laid out")
        #endif
    }

    /// Flips `PageState.active` to the selected page, only while the pages are at rest: screens refresh when they become
    /// the tab (Profile's stats, Exercises' counts), and that work must not land in the frames of a settle.
    func applyActiveIfResting() {
        guard !moving else { return }
        for (t, state) in states where state.active != (t.index == index) { state.active = t.index == index }
    }

    /// The current tab was tapped again: back to its first screen if something is pushed, otherwise back to the top. The
    /// bar comes back either way.
    func goHome() {
        guard let page = hosts.first(where: { $0.key.index == index })?.value else { return }
        model?.setBarShrunk(false)
        let animated = !UIAccessibility.isReduceMotionEnabled
        if let nav = Self.navigation(in: page), nav.viewControllers.count > 1 {
            nav.popToRootViewController(animated: animated)
            return
        }
        page.view.endEditing(true)
        guard let scroll = Self.mainScroll(in: page.view) else { return }
        let top = -scroll.adjustedContentInset.top
        let bottom = max(top, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let home = scroll.firstSubview(of: ScrollHomeMarker.self) == nil ? top : bottom
        if abs(scroll.contentOffset.y - home) > 1 {
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: home), animated: animated)
        }
    }

    private static func navigation(in c: UIViewController) -> UINavigationController? {
        if let nav = c as? UINavigationController { return nav }
        for child in c.children { if let nav = navigation(in: child) { return nav } }
        return nil
    }

    /// The page's biggest scroll view that is not a sideways chip row.
    private static func mainScroll(in view: UIView) -> UIScrollView? {
        var all: [UIScrollView] = []
        func collect(_ v: UIView) {
            guard !v.isHidden else { return }
            if let s = v as? UIScrollView, scrollsVertically(s) { all.append(s); return }
            v.subviews.forEach(collect)
        }
        collect(view)
        return all.max { $0.bounds.height < $1.bounds.height }
    }

    /// Follows the vertical scroll view under a new touch (the guard sees every touch on the pages). Horizontal chip
    /// rows and non-scrolling views are skipped.
    private func watchScroll(under view: UIView?) {
        var v = view
        while let cur = v, !(cur is UIScrollView && Self.scrollsVertically(cur as! UIScrollView)) { v = cur.superview }
        guard let scroll = v as? UIScrollView, scroll !== watched else { return }
        watched = scroll
        lastY = scroll.contentOffset.y
        travel = 0
        watch = scroll.observe(\.contentOffset, options: [.new]) { [weak self] s, _ in
            MainActor.assumeIsolated { self?.scrolled(s) }
        }
    }

    private static func scrollsVertically(_ s: UIScrollView) -> Bool {
        s.isScrollEnabled && (s.alwaysBounceVertical || s.contentSize.height > s.bounds.height + 1)
            && !(s.contentSize.width > s.bounds.width + 1 && s.contentSize.height <= s.bounds.height + 1)
    }

    /// Instagram-style: 24 pt of scrolling down (finger or momentum) shrinks the bar, 12 pt up or the top restores
    /// it. Programmatic offset changes (content growing, restored positions) and the bounce past the end are ignored.
    private func scrolled(_ s: UIScrollView) {
        let y = s.contentOffset.y, top = -s.adjustedContentInset.top
        let bottom = max(top, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
        defer { lastY = y }
        if y <= top + 1 {
            travel = 0
            model?.setBarShrunk(false)
            return
        }
        guard s.isDragging || s.isDecelerating, y <= bottom, lastY <= bottom else { return }
        let dy = y - lastY
        guard dy != 0 else { return }
        if (dy > 0) != (travel > 0) { travel = 0 }
        travel += dy
        if travel > 24 { model?.setBarShrunk(true) } else if travel < -12 { model?.setBarShrunk(false) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !prewarmed else { return }
        prewarmed = true
        #if DEBUG
        LaunchTrace.mark("tabs on screen")
        #endif
        prewarmNext(after: 0.4)
    }

    /// Builds the pages not yet built, one per main-queue turn, while nothing moves (the first swipe to a far tab
    /// used to build Profile mid-swipe: a 146 ms frame in pass 7).
    private func prewarmNext(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            // The pages next door first: they are one swipe away.
            guard let self, let next = AppTab.allCases.filter({ self.hosts[$0] == nil })
                .min(by: { abs($0.index - self.index) < abs($1.index - self.index) }) else { return }
            // Building a page takes ~100 ms: never while he swipes or scrolls.
            let scrolling = self.watched.map { $0.isTracking || $0.isDecelerating } ?? false
            if self.moving || scrolling { self.prewarmNext(after: 0.5); return }
            self.build(next)
            self.prewarmNext(after: 0.15)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutPages()
    }

    func layoutPages() {
        guard isViewLoaded else { return }
        let w = pageWidth, h = view.bounds.height
        let extra = max(0, bottomInset - (view.window?.safeAreaInsets.bottom ?? 0))
        for (t, host) in hosts {
            let i = t.index
            let frame = CGRect(x: CGFloat(i - index) * w + offset, y: 0, width: w, height: h)
            // Drawn only while some of it is on screen; read by VoiceOver / UI tests only when it is the tab.
            let shown = i == index || (moving && frame.maxX > 1 && frame.minX < w - 1)
            if host.view.isHidden == shown { host.view.isHidden = !shown }
            if host.view.accessibilityElementsHidden != (i != index) { host.view.accessibilityElementsHidden = i != index }
            if host.view.frame != frame { host.view.frame = frame }
            if host.additionalSafeAreaInsets.bottom != extra { host.additionalSafeAreaInsets.bottom = extra }
        }
    }
}

/// Marks scroll content that starts at its end (History's calendar opens on this month, at the bottom): tapping the
/// tab again goes there instead of to the top. Put it in the content's background.
struct ScrollHomeAtBottom: UIViewRepresentable {
    func makeUIView(context: Context) -> ScrollHomeMarker { ScrollHomeMarker() }
    func updateUIView(_ view: ScrollHomeMarker, context: Context) {}
}

final class ScrollHomeMarker: UIView {}

private extension UIView {
    func firstSubview<T: UIView>(of type: T.Type) -> T? {
        for v in subviews {
            if let match = v as? T ?? v.firstSubview(of: type) { return match }
        }
        return nil
    }
}

/// One page's "is the selected tab" flag, observed by `onTabShown`.
@Observable final class PageState {
    var active: Bool
    init(active: Bool) { self.active = active }
}

/// A page's root: the screen with its `PageState`.
struct PageRoot: View {
    let state: PageState
    let content: AnyView

    var body: some View {
        content.environment(\.pageState, state)
    }
}
