import AppKit
import QuartzCore
import SwiftUI

/// A view that keeps what stands on it out of the pointer's way for now, as
/// the window's stage does under the layout editor. What reads events outside
/// the views they hit, as the Space pager's wheel does, asks it.
@MainActor
protocol BrowserInertCovering: NSView {
    var isInert: @MainActor () -> Bool { get }
}

/// A view with a layer over everything it shows, which a moving selection
/// rises into to cross from one part of the window to another, as the
/// sidebar's does on its way to pinned tabs in a bar.
@MainActor
protocol BrowserSelectionLifting: NSView {
    var selectionLift: NSView { get }
}

extension NSView {
    /// Whether a view this one stands on keeps it out of the pointer's and
    /// the keyboard's way for now, as the stage does under the layout editor.
    @MainActor var standsUnderInertCovering: Bool {
        sequence(first: self, next: \.superview).contains { ($0 as? BrowserInertCovering)?.isInert() == true }
    }
}

/// The native view behind ``BrowserShellStage``: the page's hosting view, and
/// above it the sidebar's, on a carrier whose layer slides it.
///
/// Core Animation plays the sidebar's slide on the carrier's layer, drawn
/// from the stage's own springs, at the display's full rate; the sidebar's
/// views keep the frames SwiftUI gave them where it shows, so nothing inside
/// it is laid out or redrawn while it moves. Each frame of the stage's clock
/// fits the page to its new width. The window's buttons, which ride on the
/// sidebar's card, wait out the slide and come back where it lands.
@MainActor
final class BrowserShellStageView<Page: View, Sidebar: View, PageBar: View, Secondary: View, Over: View>:
    NSView, BrowserInertCovering, BrowserSelectionLifting
{
    // MARK: - Types

    private typealias SidebarRoot = BrowserShellStageSidebar<Sidebar>
    private typealias PageBarRoot = BrowserShellStagePageBar<PageBar>
    private typealias SecondaryRoot = BrowserShellStageSide<Secondary>

    // MARK: - Static Variables

    /// The key of the sidebar's slide among the carrier layer's animations.
    private static var slideKey: String { "slide" }
    /// The key of a new layout's fade among the chrome layers' animations.
    private static var crossfadeKey: String { "layoutCrossfade" }
    /// How far over the bars a raised side stands, and a moving selection
    /// over them all.
    private static var raisedDepth: CGFloat { 1 }
    private static var liftDepth: CGFloat { 2 }

    // MARK: - Variables

    private let pageHost: NSHostingView<Page>
    /// Carries the sidebar's slide on its layer.
    private let sidebarCarrier = Carrier()
    private let sidebarHost: BrowserShellStageRegionHostingView<SidebarRoot>
    /// The window's bar along the page's top, over the page and the sidebar.
    private let pageBarHost: BrowserShellStageRegionHostingView<PageBarRoot>
    /// The side across the window from the sidebar, in a customized layout.
    private let secondaryHost: BrowserShellStageRegionHostingView<SecondaryRoot>
    private var secondary: Secondary
    /// How wide the side across from the sidebar draws, and whether along the
    /// stage's right edge.
    private var secondaryDrawnWidth: CGFloat = 0
    private var secondaryLiesOnRight = true
    /// Over the page, every side and the bars, for a selection on its way
    /// from one to another.
    let selectionLift: NSView = Lift()
    /// What lies over everything, in the lift, which takes no press.
    private let overHost: BrowserShellStageRegionHostingView<Over>
    /// What a customized layout takes from the page besides the sidebar.
    private(set) var insets = BrowserShellStageInsets.none
    /// The room the bars and the far side take from the page, on their way to
    /// `insets` as a bar or a side hides or shows again.
    private var topRoom = BrowserShellStageSpring(0)
    private var bottomRoom = BrowserShellStageSpring(0)
    private var secondaryRoom = BrowserShellStageSpring(0)
    /// The layout the chrome was last drawn from.
    private var drawnLayout: DeviceLayout?
    /// Where the page and the top bar's own pieces stand from the bars'
    /// leading end, frame by frame.
    private let barRoom = BrowserShellStageBarRoom()
    /// The time of the last frame the stage was arranged for, while the
    /// moves a new layout began wait for the window to lay the new chrome
    /// out; the stage stays as that frame showed it until the next.
    private var layoutFrameTime: TimeInterval?
    /// How the sidebar's pieces move to their places in the layout last
    /// taken: along the chrome's move for a sidebar that keeps its place.
    private var sidebarRearrangement: Spring?
    /// Whether the sidebar's card carries the window's buttons.
    var carriesWindowControls = true {
        didSet {
            guard carriesWindowControls != oldValue else { return }
            if !carriesWindowControls { windowControls?.carry(slide: 0, isSliding: false) }
            raiseSides()
            needsLayout = true
        }
    }
    /// The buttons the sidebar's card carries.
    weak var windowControls: BrowserWindowControlsAnchor?
    /// The window's own minimum content width, before a layout's page floor.
    private var baseMinimumWidth: CGFloat?
    private var isGrowingToPageFloor = false
    /// Whether the stage's views keep out of the pointer's and VoiceOver's
    /// way. The stage turns them away itself: SwiftUI's own modifiers around
    /// it would reach into each hosting view and move its native views.
    var isInert: @MainActor () -> Bool = { false }
    /// Whether the bars take every press over the page for now, as they do
    /// while a flyout of theirs stands over it.
    var barsTakePage: @MainActor () -> Bool {
        get { pageBarHost.takesEveryHit }
        set { pageBarHost.takesEveryHit = newValue }
    }
    /// Which side has a list out over the page: that side stands over the
    /// bars and takes every press over the page until the list goes.
    var sideFlyouts: BrowserShellStageSideFlyouts? {
        didSet {
            guard sideFlyouts !== oldValue else { return }
            oldValue?.changed = nil
            sideFlyouts?.changed = { [weak self] in self?.raiseSides() }
            sidebarHost.takesEveryHit = { [weak sideFlyouts] in sideFlyouts?.showsSidebar ?? false }
            secondaryHost.takesEveryHit = { [weak sideFlyouts] in sideFlyouts?.showsSecondary ?? false }
            raiseSides()
        }
    }
    private var placement: BrowserShellStagePlacement?
    private var liesOnLeft = true
    /// The place the sidebar draws itself in: where it shows, or last showed.
    private var drawn = BrowserSidebarPresentation.floating
    private var edge: HorizontalEdge
    private var sidebar: Sidebar
    /// The widths the page leaves the sidebar along the window's left and
    /// right, on their way to the placement's: one of them, but for a sidebar
    /// crossing the window.
    private var leftReserve = BrowserShellStageSpring(0)
    private var rightReserve = BrowserShellStageSpring(0)
    /// How far the sidebar stands out past its edge, on its way to the
    /// placement's.
    private var retreat = BrowserShellStageSpring(0)
    /// How far the sidebar stands from its place, across the window, while
    /// it crosses to the other side.
    private var crossing = BrowserShellStageSpring(0)
    private var link: CADisplayLink?
    private lazy var frameTarget = FrameTarget(stage: self)

    // MARK: - Initializers

    init(
        page: Page, sidebar: Sidebar, pageBar: @escaping (Anchor<CGRect>?) -> PageBar, secondary: Secondary,
        over: Over, edge: HorizontalEdge
    ) {
        self.sidebar = sidebar
        self.edge = edge
        pageHost = NSHostingView(rootView: page)
        sidebarHost = BrowserShellStageRegionHostingView(
            rootView: SidebarRoot(
                edge: edge, presentation: .floating, look: nil, arrangement: nil, rearrangement: nil, content: sidebar))
        pageBarHost = BrowserShellStageRegionHostingView(rootView: PageBarRoot(content: pageBar, room: barRoom))
        self.secondary = secondary
        secondaryHost = BrowserShellStageRegionHostingView(
            rootView: SecondaryRoot(width: 0, liesOnRight: true, content: secondary))
        overHost = BrowserShellStageRegionHostingView(rootView: over)
        super.init(frame: .zero)
        // The stage sizes each hosting view; none measures itself or keeps
        // out of the window's safe area.
        pageHost.sizingOptions = []
        pageHost.safeAreaRegions = []
        sidebarHost.sizingOptions = []
        sidebarHost.safeAreaRegions = []
        pageBarHost.sizingOptions = []
        pageBarHost.safeAreaRegions = []
        secondaryHost.sizingOptions = []
        secondaryHost.safeAreaRegions = []
        overHost.sizingOptions = []
        overHost.safeAreaRegions = []
        sidebarHost.autoresizingMask = [.width, .height]
        sidebarCarrier.wantsLayer = true
        // A side raised over the bars stands on its layer.
        secondaryHost.wantsLayer = true
        sidebarCarrier.addSubview(sidebarHost)
        addSubview(pageHost)
        addSubview(secondaryHost)
        addSubview(sidebarCarrier)
        addSubview(pageBarHost)
        selectionLift.wantsLayer = true
        selectionLift.layer?.zPosition = Self.liftDepth
        selectionLift.autoresizingMask = [.width, .height]
        addSubview(selectionLift)
        overHost.autoresizingMask = [.width, .height]
        selectionLift.addSubview(overHost)
    }

    required init?(coder: NSCoder) { nil }

    isolated deinit {
        link?.invalidate()
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    // MARK: - Actions - Hits

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isInert() else { return nil }
        // A raised side draws over the bars, and takes the presses before
        // them.
        let local = convert(point, from: superview)
        for side in raisedSides {
            if let hit = side.hitTest(local) { return hit }
        }
        return super.hitTest(point)
    }

    override func accessibilityChildren() -> [Any]? {
        isInert() ? [] : super.accessibilityChildren()
    }

    // MARK: - Actions - Layout

    override func layout() {
        super.layout()
        arrange(at: layoutFrameTime ?? CACurrentMediaTime())
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopClock() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    // MARK: - Actions - Content

    /// Gives the page's, the sidebar's, the page bar's and the lift's hosting
    /// views their views.
    func show(
        page: Page, sidebar: Sidebar, pageBar: @escaping (Anchor<CGRect>?) -> PageBar, secondary: Secondary,
        over: Over
    ) {
        pageHost.rootView = page
        overHost.rootView = over
        pageBarHost.rootView = PageBarRoot(content: pageBar, room: barRoom)
        self.sidebar = sidebar
        self.secondary = secondary
        drawSidebar()
        drawSecondary()
    }

    private func drawSidebar(look: Animation? = nil) {
        sidebarHost.rootView = SidebarRoot(
            edge: edge, presentation: drawn, look: look, arrangement: drawnLayout,
            rearrangement: sidebarRearrangement, content: sidebar)
    }

    /// The sides that stand over the bars: one whose list is out over the
    /// page, and a floating sidebar that carries the window's buttons, which
    /// reaches the window's top where a hidden bar comes out.
    private var raisedSides: [NSView] {
        let raisesSidebar = (sideFlyouts?.showsSidebar ?? false) || (drawn == .floating && carriesWindowControls)
        return (sideFlyouts?.showsSecondary == true ? [secondaryHost] : []) + (raisesSidebar ? [sidebarCarrier] : [])
    }

    /// Raises the sides that stand over the bars above them.
    private func raiseSides() {
        for side in [sidebarCarrier, secondaryHost] as [NSView] {
            let z = raisedSides.contains(side) ? Self.raisedDepth : 0
            if let layer = side.layer, layer.zPosition != z { layer.zPosition = z }
        }
    }

    private func drawSecondary() {
        secondaryHost.rootView = SecondaryRoot(
            width: secondaryDrawnWidth, liesOnRight: secondaryLiesOnRight, content: secondary)
    }

    /// Sends the page and the sidebar to `placement`, along `motion`'s spring
    /// for the move, or there at once without one. The sidebar's view keeps
    /// the place it shows in; its layer carries it away and back.
    func place(
        _ placement: BrowserShellStagePlacement, direction: LayoutDirection, motion: BrowserShellStageMotion?
    ) {
        let now = CACurrentMediaTime()
        let previous = self.placement
        let onLeft = placement.liesOnLeft(in: direction)
        let standing = sidebarOrigin(at: now)
        let slideMoves = (liesOnLeft, retreat.target, retreat.settlesAt, crossing.target, crossing.settlesAt)
        self.placement = placement
        let spring = previous.flatMap { previous in
            previous != placement ? motion?.spring(from: previous, to: placement) : nil
        }
        let crosses = previous != nil && onLeft != liesOnLeft
        liesOnLeft = onLeft
        let drawn = placement.drawnPresentation(lastShown: self.drawn)
        if drawn != self.drawn || edge != placement.edge {
            // A sidebar away past its edge stays all the way out in its new
            // place, so none of it shows before it moves.
            if retreat.target > 0, !retreat.isMoving {
                retreat = BrowserShellStageSpring(placement.awayDistance(drawnAs: drawn))
            }
            // A sidebar in view takes its new look along the move, as it
            // docks or lifts; one out of view takes it at once.
            let staysInView = previous?.presentation.showsSidebar == true && placement.presentation.showsSidebar
            self.drawn = drawn
            edge = placement.edge
            raiseSides()
            drawSidebar(look: staysInView ? spring.map { Animation.spring($0) } : nil)
        }
        leftReserve.move(to: onLeft ? placement.reserve : 0, at: now, along: spring)
        rightReserve.move(to: onLeft ? 0 : placement.reserve, at: now, along: spring)
        retreat.move(to: placement.retreat(drawnAs: drawn), at: now, along: spring)
        if crosses {
            // A sidebar in view crosses the window from where it stands; one
            // put away goes to its new side at once.
            let shows = placement.presentation.showsSidebar
            crossing = BrowserShellStageSpring(
                spring != nil && shows ? standing - placeOrigin - retreatSlide(at: now) : 0)
            crossing.move(to: 0, at: now, along: spring)
        }
        // A slide changes with its springs, and turns around with the side.
        if slideMoves != (liesOnLeft, retreat.target, retreat.settlesAt, crossing.target, crossing.settlesAt) {
            playSlide(from: now)
        }
        // This update reaches the screen a frame from now, already moving.
        arrange(at: spring == nil ? now : now + frameInterval)
        if isMoving { startClock() }
    }

    /// Whether the page or the sidebar is on its way somewhere.
    private var isMoving: Bool {
        leftReserve.isMoving || rightReserve.isMoving || retreat.isMoving || crossing.isMoving || topRoom.isMoving
            || bottomRoom.isMoving || secondaryRoom.isMoving
    }

    /// Takes `insets`, the page moving into the room a bar or a side gives
    /// up, or out of what it takes, along `spring`, or at once without one.
    func set(insets: BrowserShellStageInsets, along spring: Spring?) {
        guard insets != self.insets else { return }
        self.insets = insets
        let now = CACurrentMediaTime()
        topRoom.move(to: insets.top, at: now, along: spring)
        bottomRoom.move(to: insets.bottom, at: now, along: spring)
        secondaryRoom.move(to: insets.secondaryRoom, at: now, along: spring)
        needsLayout = true
        if isMoving { startClock() }
    }

    /// Takes `layout`, and says whether the stage moves into it: for a new
    /// layout, which fades the bars and the sides into their new places
    /// while the page moves to its new edges, and for whatever else changes
    /// before the frame that first shows it, as a side the layout hides.
    /// The moves begin with that frame, so the time the window takes to lay
    /// out the new chrome takes none of them away.
    func takeLayout(_ layout: DeviceLayout?, placement: BrowserShellStagePlacement, animated: Bool) -> Bool {
        defer { drawnLayout = layout }
        guard animated, drawnLayout != nil, drawnLayout != layout else {
            if drawnLayout != layout { sidebarRearrangement = nil }
            return layoutFrameTime != nil
        }
        // A sidebar that stays where it stood, as wide, moves its pieces to
        // their new places; one that comes, goes or changes fades.
        let keepsSidebar =
            self.placement.map {
                $0.edge == placement.edge && $0.width == placement.width && $0.presentation.showsSidebar
                    && placement.presentation.showsSidebar
            } ?? false
        sidebarRearrangement = keepsSidebar ? CrestMotion.chromeSpring : nil
        crossfadeChrome(keepingSidebar: keepsSidebar, over: CrestMotion.chromeTransition)
        layoutFrameTime = CACurrentMediaTime() + frameInterval
        startClock()
        return true
    }

    /// Fades the bars, the other side, the sidebar unless it keeps its
    /// place, and the window's buttons from what they show to what the next
    /// draw gives them, over `duration`, as a new layout moves the chrome
    /// between places. Core Animation plays the fade from the layers as they
    /// stand, so nothing is laid out twice.
    private func crossfadeChrome(keepingSidebar: Bool, over duration: TimeInterval) {
        // The window's buttons, which the window draws apart from the stage,
        // fade into their new place with the rest of the chrome.
        let buttons = window?.standardWindowButton(.closeButton)?.superview
        let fading = [pageBarHost, secondaryHost, buttons] + (keepingSidebar ? [] : [sidebarCarrier])
        for view in fading {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = duration
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            view?.layer?.add(fade, forKey: Self.crossfadeKey)
        }
    }

    /// The left end of the sidebar's place, along the window.
    private var placeOrigin: CGFloat {
        liesOnLeft ? 0 : bounds.width - (placement?.region(drawnAs: drawn) ?? 0)
    }

    /// How far the sidebar stands out past its edge at `time`, across the
    /// window.
    private func retreatSlide(at time: TimeInterval) -> CGFloat {
        retreat.value(at: time) * (liesOnLeft ? -1 : 1)
    }

    /// How far the sidebar stands from its place at `time`, across the
    /// window.
    private func slide(at time: TimeInterval) -> CGFloat {
        retreatSlide(at: time) + crossing.value(at: time)
    }

    /// Where the sidebar's left end stands along the window at `time`.
    private func sidebarOrigin(at time: TimeInterval) -> CGFloat {
        placeOrigin + slide(at: time)
    }

    /// The time between two frames of the window's display.
    private var frameInterval: TimeInterval {
        1 / Double(max(60, window?.screen?.maximumFramesPerSecond ?? 60))
    }

    /// Keeps the window at least as wide as `sides` and the layout's page
    /// floor, growing it when it is narrower, so neither side gives way. A
    /// window in full screen can't grow, and keeps its own minimum.
    private func holdPageFloor(sides: CGFloat) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        let standing = baseMinimumWidth ?? window.contentMinSize.width
        baseMinimumWidth = standing
        let wanted = insets.pageFloor > 0 ? max(standing, (sides + insets.pageFloor).rounded(.up)) : standing
        if wanted != window.contentMinSize.width { window.contentMinSize.width = wanted }
        // A window made narrower than that some other way, by a frame set in
        // code or a tiling, grows to it; the frame changes after this layout
        // pass, not inside it.
        guard bounds.width < wanted - 0.5, !isGrowingToPageFloor else { return }
        isGrowingToPageFloor = true
        DispatchQueue.main.async { [weak self, weak window] in
            self?.isGrowingToPageFloor = false
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            let content = window.contentRect(forFrameRect: window.frame)
            guard content.width < window.contentMinSize.width else { return }
            var frame = window.frame
            frame.size.width += window.contentMinSize.width - content.width
            // A window against the screen's trailing edge grows back into it.
            if let visible = window.screen?.visibleFrame, frame.maxX > visible.maxX {
                frame.origin.x = max(visible.minX, frame.origin.x - (frame.maxX - visible.maxX))
            }
            window.setFrame(frame, display: true, animate: false)
        }
    }

    /// Puts the page and the sidebar where they stand at `time`.
    private func arrange(at time: TimeInterval) {
        let size = bounds.size
        // The side across from the sidebar stands at the window's other edge,
        // giving way so the page keeps its narrowest width, though never
        // narrower than a rail, so what it holds stays on show in a window
        // that can't grow, as in full screen.
        let sidebarReserve = leftReserve.value(at: time) + rightReserve.value(at: time)
        holdPageFloor(sides: CGFloat(leftReserve.target + rightReserve.target) + insets.secondaryRoom)
        let secondaryWidth = min(
            insets.secondaryWidth,
            max(
                CGFloat(LayoutEdge.railMinimumWidth),
                size.width - sidebarReserve - max(BrowserLayoutPlan.minimumPageWidth, insets.pageFloor)))
        // A side that hides slides in over the page, which keeps its room.
        let secondaryRoom = min(self.secondaryRoom.value(at: time), secondaryWidth)
        let left = leftReserve.value(at: time) + (liesOnLeft ? 0 : secondaryRoom)
        let right = rightReserve.value(at: time) + (liesOnLeft ? secondaryRoom : 0)
        let area = NSRect(x: left, y: 0, width: max(0, size.width - left - right), height: size.height)
        // A fractional sidebar width can leave the page and its bar between backing pixels.
        let columnFrame = backingAlignedRect(area, options: .alignAllEdgesNearest)
        // A customized layout's bars stand along the page's top and bottom,
        // between the sides; the page keeps out from under them.
        let top = min(topRoom.value(at: time), columnFrame.height)
        let bottom = min(bottomRoom.value(at: time), columnFrame.height - top)
        let pageFrame = NSRect(
            x: columnFrame.minX, y: columnFrame.minY + bottom, width: columnFrame.width,
            height: columnFrame.height - top - bottom)
        if pageHost.frame != pageFrame { pageHost.frame = pageFrame }
        // A bar that runs across a corner, or a corner of its own beside it,
        // stands over the side there, out to the window's edge.
        let leadingIsLeft = liesOnLeft == (edge == .leading)
        let reach = insets.reach
        let topSpan = span(
            of: columnFrame, left: leadingIsLeft ? reach.topLeading : reach.topTrailing,
            right: leadingIsLeft ? reach.topTrailing : reach.topLeading)
        let bottomSpan = span(
            of: columnFrame, left: leadingIsLeft ? reach.bottomLeading : reach.bottomTrailing,
            right: leadingIsLeft ? reach.bottomTrailing : reach.bottomLeading)
        // The pieces the window's corner holds at the top bar's start stand
        // there wherever the sidebar is.
        let lead = min(insets.topLead, size.width)
        let leadSpan = NSRect(
            x: leadingIsLeft ? 0 : size.width - lead, y: columnFrame.minY, width: lead, height: columnFrame.height)
        let spans = [topSpan, bottomSpan] + (lead > 0 ? [leadSpan] : [])
        let barsMinX = spans.map(\.minX).min() ?? columnFrame.minX
        let barsFrame = NSRect(
            x: barsMinX, y: columnFrame.minY, width: (spans.map(\.maxX).max() ?? columnFrame.maxX) - barsMinX,
            height: columnFrame.height)
        if pageBarHost.frame != barsFrame { pageBarHost.frame = barsFrame }
        // The top bar's own pieces stand past the corner's while the sidebar
        // is hidden, and move to the page's edge along with it as it shows.
        let pageRoom = leadingIsLeft ? columnFrame.minX - barsFrame.minX : barsFrame.maxX - columnFrame.maxX
        let shownRoom = placement?.width ?? 0
        let leadRoom = max(0, lead - BrowserLayoutGrid.inset)
        let shown = shownRoom > 0 ? min(1, pageRoom / shownRoom) : 0
        let topRoom = lead > 0 ? max(pageRoom, leadRoom + (shownRoom - leadRoom) * shown) : pageRoom
        barRoom.set(page: pageRoom, top: topRoom)
        // The side's hosting view fills the stage, as the sidebar's does, so
        // a list that grows out of the side can stand over the page; the side
        // draws along its edge.
        if secondaryHost.frame != bounds { secondaryHost.frame = bounds }
        if secondaryDrawnWidth != secondaryWidth || secondaryLiesOnRight != liesOnLeft {
            secondaryDrawnWidth = secondaryWidth
            secondaryLiesOnRight = liesOnLeft
            drawSecondary()
        }
        if secondaryHost.isHidden != (secondaryWidth == 0) { secondaryHost.isHidden = secondaryWidth == 0 }
        // Presses reach the side from the window's edge as far in as it
        // shows: a strip along the edge while it hides.
        let secondaryReach = min(insets.secondaryReach, secondaryWidth)
        secondaryHost.hitRegion = NSRect(
            x: liesOnLeft ? size.width - secondaryReach : 0, y: 0, width: secondaryReach, height: size.height)
        let barHeight = min(insets.topReach, columnFrame.height)
        let bottomReach = min(insets.bottomReach, columnFrame.height - barHeight)
        pageBarHost.hitRegion = NSRect(
            x: topSpan.minX - barsFrame.minX, y: pageBarHost.isFlipped ? 0 : columnFrame.height - barHeight,
            width: topSpan.width, height: barHeight)
        pageBarHost.lowerHitRegion = NSRect(
            x: bottomSpan.minX - barsFrame.minX, y: pageBarHost.isFlipped ? columnFrame.height - bottomReach : 0,
            width: bottomSpan.width, height: bottomReach)
        // The corner's pieces stand level with the bar's first row; below
        // it, whatever the side holds there takes its own presses.
        let cornerHeight = min(insets.topLeadDepth, barHeight)
        pageBarHost.cornerHitRegion = NSRect(
            x: leadSpan.minX - barsFrame.minX, y: pageBarHost.isFlipped ? 0 : columnFrame.height - cornerHeight,
            width: leadSpan.width, height: cornerHeight)
        if sidebarCarrier.frame != bounds { sidebarCarrier.frame = bounds }
        // The lift, and what lies in it, cover the whole stage.
        if selectionLift.frame != bounds { selectionLift.frame = bounds }
        if overHost.frame != selectionLift.bounds { overHost.frame = selectionLift.bounds }

        let region = placement?.region(drawnAs: drawn) ?? 0
        let isPutAway = retreat.target > 0
        sidebarHost.hitRegion =
            isPutAway
            ? .zero
            : NSRect(x: placeOrigin, y: 0, width: region, height: size.height)
        // A put-away sidebar keeps its place and its laid-out rows, hidden,
        // so it comes out again without building them.
        let isAway = isPutAway && !retreat.isMoving
        if sidebarCarrier.isHidden != isAway { sidebarCarrier.isHidden = isAway }

        let slide = slide(at: time)
        let isSliding = retreat.isMoving || crossing.isMoving
        sidebarCarrier.slidingCard =
            isSliding ? NSRect(x: placeOrigin + slide, y: 0, width: region, height: size.height) : nil
        // The layer rests where the slide ends; the slide plays over it.
        let rest = CATransform3DMakeTranslation(self.slide(at: .infinity), 0, 0)
        if let layer = sidebarCarrier.layer, !CATransform3DEqualToTransform(layer.sublayerTransform, rest) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayerTransform = rest
            CATransaction.commit()
        }
        if carriesWindowControls { windowControls?.carry(slide: slide, isSliding: isSliding) }
    }

    /// Where a bar stands across the window: over `column`, and out to the
    /// window's edge on the `left` or `right` where it reaches over a side.
    private func span(of column: NSRect, left: Bool, right: Bool) -> NSRect {
        let minX = left ? 0 : column.minX
        let maxX = right ? bounds.width : column.maxX
        return NSRect(x: minX, y: column.minY, width: max(0, maxX - minX), height: column.height)
    }

    /// Hands the sidebar's slide to Core Animation, from `time` until it
    /// settles, drawn from the stage's springs a display frame apart. The
    /// render server plays it at the display's full rate, which the system
    /// does not always give a clock in the app, as with a 120 Hz display
    /// beside a 60 Hz one. A new slide starts where the last one stands.
    private func playSlide(from time: TimeInterval) {
        guard let layer = sidebarCarrier.layer else { return }
        guard let end = [retreat.settlesAt, crossing.settlesAt].compactMap({ $0 }).max(), end > time else {
            layer.removeAnimation(forKey: Self.slideKey)
            return
        }
        let step = frameInterval
        let steps = Int(((end - time) / step).rounded(.up))
        let slide = CAKeyframeAnimation(keyPath: "sublayerTransform.translation.x")
        slide.values = (0...steps).map { self.slide(at: min(end, time + Double($0) * step)) }
        slide.duration = Double(steps) * step
        slide.beginTime = layer.convertTime(time, from: nil)
        slide.fillMode = .backwards
        let rate = Float(1 / step)
        slide.preferredFrameRateRange = CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
        layer.add(slide, forKey: Self.slideKey)
    }

    // MARK: - Actions - Clock

    private func startClock() {
        guard link == nil, window != nil else { return }
        let link = displayLink(target: frameTarget, selector: #selector(FrameTarget.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopClock() {
        link?.invalidate()
        link = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        if let shown = layoutFrameTime { holdLayoutMoves(after: shown, until: time) }
        leftReserve.settle(at: time)
        rightReserve.settle(at: time)
        retreat.settle(at: time)
        crossing.settle(at: time)
        topRoom.settle(at: time)
        bottomRoom.settle(at: time)
        secondaryRoom.settle(at: time)
        arrange(at: time)
        if !isMoving, layoutFrameTime == nil { stopClock() }
    }

    /// Holds the moves a new layout began back by however much later than
    /// the next frame after `shown` the frame for `time` comes, as the window
    /// lays the new chrome out, so they go on from where they stood; the
    /// first frame on time ends the wait.
    private func holdLayoutMoves(after shown: TimeInterval, until time: TimeInterval) {
        let late = time - shown - frameInterval
        guard late > frameInterval / 2 else {
            layoutFrameTime = nil
            return
        }
        layoutFrameTime = time
        leftReserve.hold(by: late)
        rightReserve.hold(by: late)
        retreat.hold(by: late)
        crossing.hold(by: late)
        topRoom.hold(by: late)
        bottomRoom.hold(by: late)
        secondaryRoom.hold(by: late)
        if retreat.isMoving || crossing.isMoving { playSlide(from: time) }
    }

    /// Takes no press of its own, only through what rises into it.
    private final class Lift: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            let hit = super.hitTest(point)
            return hit === self ? nil : hit
        }
    }

    /// Holds the sidebar's hosting view and takes no hits of its own, so the
    /// page beside the sidebar gets them.
    ///
    /// While the stage slides the card, the card's views stand where it is
    /// going, not where it shows: the carrier then takes a press on the card
    /// itself and drops it, rather than handing it to a control the card is
    /// not over, and leaves the rest of the window to the page.
    private final class Carrier: NSView {
        // MARK: - Variables

        /// Where the card shows across the stage while it slides; nil at rest.
        var slidingCard: NSRect?

        // MARK: - Actions - Presses

        override var mouseDownCanMoveWindow: Bool { false }

        override func hitTest(_ point: NSPoint) -> NSView? {
            if let slidingCard {
                return slidingCard.contains(point) ? self : nil
            }
            let hit = super.hitTest(point)
            return hit === self ? nil : hit
        }

        override func mouseDown(with event: NSEvent) {}

        override func rightMouseDown(with event: NSEvent) {}
    }

    /// The run loop retains the display link and its target, never the stage.
    @MainActor
    private final class FrameTarget: NSObject {
        weak var stage: BrowserShellStageView?

        init(stage: BrowserShellStageView) { self.stage = stage }

        @objc func tick(_ link: CADisplayLink) {
            stage?.tick(link)
        }
    }
}
