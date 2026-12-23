import AppKit
import SwiftUI

/// One window's layout editing, which lasts while the editor shows: the piece
/// being dragged and where it would land, and where each piece was last
/// drawn.
///
/// Every change is a named edit the core makes to the layout it holds, at the
/// revision this session last read, so an edit from another window, the
/// Layout menu or Settings is never overwritten: once the layout changes
/// elsewhere, the session drops its drag and starts over from the new layout.
/// The core keeps the history Undo and Redo walk. The core owns what is legal
/// and how each change is made; the session only names them, and asks the
/// core how one would look while a piece is dragged or sized.
@MainActor
@Observable
final class BrowserLayoutEditorSession {
    // MARK: - Types

    /// Where a dragged piece would land.
    typealias Target = LayoutTarget

    /// What the editor has picked, whose settings its column shows.
    enum Selection: Equatable {
        /// A piece, which the keyboard moves and Delete takes out.
        case piece(UUID)
        /// The side or bar along an edge.
        case region(LayoutEdge)
        /// A corner where a side and a bar meet.
        case corner(LayoutCorner)
    }

    /// The piece being dragged, and where it would land now.
    struct Drag: Equatable {
        let piece: LayoutPiece
        /// The revision the piece was picked up from; the drag ends if the
        /// layout changes elsewhere while it moves.
        let revision: Int64
        /// Where the press that picked the piece up began, which names that
        /// press until it is released.
        let press: CGPoint
        /// Where in the piece it was picked up, which stays under the
        /// pointer as the piece takes the shape of where it would land.
        let grab: UnitPoint
        var target: Target?
        /// The layout with the piece where it would land, when the core
        /// keeps it.
        var candidate: DeviceLayout?
        /// What the core says against landing there.
        var problem: LayoutProblem?

        /// What the editor's handles show of the drag.
        var status: Status {
            Status(piece: piece, target: target, isRefused: problem != nil)
        }
    }

    /// What the editor's handles, grips and tray show of a drag: the piece
    /// carried, where it would land, and whether the core refuses it there.
    /// Only a change of these redraws them, never a move of the pointer.
    struct Status: Equatable {
        let piece: LayoutPiece
        let target: Target?
        let isRefused: Bool

        /// Whether the carried piece would land at `target`, where the core
        /// keeps it.
        func lands(at target: Target) -> Bool {
            !isRefused && self.target == target
        }
    }

    // MARK: - Variables

    /// The piece carried. The editor's canvas follows it itself, so
    /// carrying a piece lays nothing out in SwiftUI until it lands.
    @ObservationIgnored private(set) var drag: Drag? {
        didSet {
            let status = drag?.status
            if self.status != status { self.status = status }
        }
    }
    /// What the editor's handles show of the drag, which they alone redraw
    /// for.
    private(set) var status: Status?
    /// The layout with a piece at the size its handle is dragged to, while
    /// the core keeps it there. The canvas draws it itself.
    @ObservationIgnored private(set) var sizing: DeviceLayout?
    /// The edit that makes `sizing`, which its handle's release keeps.
    @ObservationIgnored private var sizingEdit: LayoutEdit?
    /// The edge of the window being dragged, by its grabber or its grip.
    private(set) var edgeDrag: BrowserLayoutEdgeDrag?
    /// The layout with that edge at the stop it lays out at, which the editor
    /// draws in full, the page making room for it.
    private(set) var opening: DeviceLayout?
    /// The edge whose drag was cancelled while its button is still down, so
    /// moving on doesn't drag it again until it is let go.
    @ObservationIgnored private var cancelledEdge: LayoutEdge?
    /// What the editor has picked: a piece, a side or bar, or a corner.
    var selected: Selection?
    /// The piece picked, by a click or the keyboard, which the arrow keys
    /// move and Delete takes out.
    var selection: UUID? {
        get {
            guard case .piece(let id) = selected else { return nil }
            return id
        }
        set { selected = newValue.map(Selection.piece) }
    }
    /// Whether the editor asks before the layout goes back to the default.
    var confirmsReset = false
    /// What the tray's commands are narrowed to.
    var commandSearch = ""
    /// What the core last refused, shown until the next change.
    private(set) var message: String?
    /// The revision this session last read, which every change it sends
    /// expects.
    private var revision: Int64?
    /// The press whose drag was cancelled while its button is still down,
    /// by Escape or a change made elsewhere, so moving on doesn't pick the
    /// piece up again until it is released. A new press starts afresh.
    private var cancelledPress: CGPoint?
    /// Where the editor last drew each piece and row.
    @ObservationIgnored var frames = BrowserLayoutEditorFrames()
    /// The layout and the editor's frame the editor last drew, which a
    /// piece lifted out of the tray aims by.
    @ObservationIgnored var drawn: (plan: BrowserLayoutPlan, frame: BrowserLayoutEditorFrame)?
    /// Where the pointer carrying the piece is, which the editor follows
    /// itself, so carrying it lays nothing out again until it would land
    /// somewhere else.
    @ObservationIgnored private(set) var pointer: CGPoint = .zero
    /// Hears each move of the carried piece's pointer.
    @ObservationIgnored var follower: ((CGPoint) -> Void)?
    /// Hears each change of the layout the canvas draws while a piece is
    /// carried or sized: another landing place, a size, the drag's end.
    @ObservationIgnored var drafter: (() -> Void)?
    /// Shakes the pieces it is given where the canvas shows them.
    @ObservationIgnored var shaker: (([UUID]) -> Void)?
    /// Has the canvas let go of a piece's grabber, or the line between two,
    /// answering whether it held one.
    @ObservationIgnored var gripReleaser: (() -> Bool)?
    /// The layout as the editor drew it when the drag began, which the drag
    /// aims by, so the room the pieces make for it never moves its aim.
    @ObservationIgnored private var aim: BrowserLayoutEditorTargeting?
    /// Where the editor stands in its window, and the way that window reads.
    @ObservationIgnored var stage: (frame: CGRect, direction: LayoutDirection) = (.zero, .leftToRight)
    /// Follows the pointer while a piece is carried. The view a drag began
    /// in goes once the piece moves to another region, and its gesture with
    /// it, so the session follows the pointer to the release itself.
    @ObservationIgnored private var pointerMonitor: Any?
    @ObservationIgnored private weak var followedWindow: NSWindow?
    @ObservationIgnored let core: CrestCore
    /// The window the editor lies over, which keeps its sidebar's width.
    @ObservationIgnored private weak var model: BrowserRootModel?
    /// The presets the core offers over the layout they were last asked for.
    @ObservationIgnored private var offered: (layout: DeviceLayout, presets: [LayoutPresetOffer])?

    /// What the core's edits need of this window.
    private var facts: LayoutEditFacts {
        .current(sidebarWidth: model?.sidebarWidth ?? CGFloat(LayoutEdge.standardSideWidth))
    }

    /// Whether the core holds a change to take back, or one to make again.
    var canUndo: Bool { core.state.deviceLayoutHistory.canUndo }
    var canRedo: Bool { core.state.deviceLayoutHistory.canRedo }
    /// Whether the layout is any but the default.
    var canReset: Bool { core.state.deviceLayoutHistory.canReset }

    /// The layout every window wears now.
    var shown: DeviceLayout? {
        core.state.deviceLayout
    }

    /// The layout the editor's canvas draws: while a piece is dragged, with
    /// the piece where it would land, so the pieces around it make room for
    /// it, and while one is sized, at that size.
    var rendered: DeviceLayout? {
        drag?.candidate ?? sizing ?? opening ?? shown
    }

    /// Whether the shown layout takes changes.
    var takesChanges: Bool {
        shown.map(Self.takesChanges) ?? false
    }

    // MARK: - Initializers

    /// A session editing the layout `core` keeps.
    init(core: CrestCore) {
        self.core = core
        revision = core.state.deviceLayout?.revision
    }

    // MARK: - Actions - Lasting

    /// Edits for the window `model` is, which the editor lies over.
    func begin(over model: BrowserRootModel) {
        self.model = model
    }

    /// Ends the session as the editor closes, letting go of whatever the
    /// pointer holds and changing nothing more.
    func end() {
        cancelGesture()
        stopFollowingPointer()
        follower = nil
        drafter = nil
        shaker = nil
        gripReleaser = nil
    }

    /// Puts back whatever the pointer is dragging, as Escape does: a piece, an
    /// edge of the window or a piece's grabber, which it then lets go of until
    /// its button is up. Answers whether it held anything.
    @discardableResult
    func cancelGesture() -> Bool {
        if drag != nil {
            cancelDrag()
            return true
        }
        if edgeDrag != nil {
            cancelEdge()
            return true
        }
        let held = gripReleaser?() ?? false
        let sized = sizing != nil
        cancelSizing()
        return held || sized
    }

    /// Puts one thing away, as each press of Escape does: whatever the
    /// pointer drags, the question before a reset, the commands' search, then
    /// what is picked. Answers whether there was anything, so Escape closes
    /// the editor only once there is nothing.
    func stepBack() -> Bool {
        if cancelGesture() { return true }
        if confirmsReset {
            withAnimation(CrestMotion.styleChange) { confirmsReset = false }
            return true
        }
        if !commandSearch.isEmpty {
            commandSearch = ""
            return true
        }
        guard selected != nil else { return false }
        selected = nil
        return true
    }

    // MARK: - Actions - Following

    /// Whether `layout` takes changes: not when a later build wrote it, nor
    /// once it reached its last revision, where the core keeps it as it is.
    static func takesChanges(_ layout: DeviceLayout) -> Bool {
        !layout.isReadOnly && layout.revision < DeviceLayout.maximumRevision
    }

    /// Takes in a change made elsewhere: another window's editor, the Layout
    /// menu or Settings. The drag ends, since it was aimed over a layout that
    /// no longer stands.
    func follow() {
        guard let shown, shown.revision != revision else { return }
        revision = shown.revision
        cancelGesture()
    }

    // MARK: - Actions - Dragging

    /// Picks `piece` up at `location`, in the press that began at `press`,
    /// to aim by `aim`.
    func lift(
        _ piece: LayoutPiece, at location: CGPoint, pressedAt press: CGPoint, aim: BrowserLayoutEditorTargeting
    ) {
        follow()
        guard cancelledPress != press, drag?.piece.id != piece.id, let revision else { return }
        cancelledPress = nil
        message = nil
        selection = nil
        sizing = nil
        self.aim = aim
        pointer = location
        let stood = frames.pieces[piece.id] ?? heldFrame(of: piece.id, aim: aim)
        let grab = stood.map {
            UnitPoint(
                x: min(max((press.x - $0.minX) / max($0.width, 1), 0), 1),
                y: min(max((press.y - $0.minY) / max($0.height, 1), 0), 1))
        }
        drag = Drag(piece: piece, revision: revision, press: press, grab: grab ?? .center)
        followPointer()
        drafter?()
    }

    /// Where the dragged piece would land at `point`, aimed by the layout as
    /// it stood when the drag began.
    func target(at point: CGPoint) -> Target? {
        guard let shown, let aim else { return nil }
        return aim.target(at: point, base: shown, dragged: drag?.piece, grab: drag?.grab ?? .center)
    }

    /// Moves the dragged piece to `location`, over `target`. Only another
    /// target changes the layout the editor draws.
    func move(to location: CGPoint, over target: Target?) {
        guard var drag, let shown else { return }
        guard shown.revision == drag.revision else {
            follow()
            return
        }
        pointer = location
        if drag.target != target {
            drag.target = target
            let edited = target.map {
                editing(.moveLayoutPiece(MoveLayoutPiece(piece: drag.piece, target: $0)), in: shown)
            }
            drag.problem = edited?.problem
            drag.candidate = drag.problem == nil ? edited?.layout : nil
            self.drag = drag
            drafter?()
        }
        follower?(location)
    }

    /// Puts the dragged piece down where it would land, if the core keeps it
    /// there.
    func drop() {
        guard let drag else { return }
        self.drag = nil
        aim = nil
        if let target = drag.target, let candidate = drag.candidate, candidate != shown {
            change(.moveLayoutPiece(MoveLayoutPiece(piece: drag.piece, target: target)), expecting: drag.revision)
        } else if let problem = drag.problem {
            message = String(localized: problem.message)
        }
        // The core keeps the change at once, so the canvas settles the piece
        // where it now stands.
        drafter?()
    }

    /// The pointer let go: the drag lands at `location`, over `target`,
    /// unless it was cancelled while the button was down, and the piece
    /// settles into its slot.
    func release(at location: CGPoint, over target: Target?) {
        stopFollowingPointer()
        guard drag != nil else {
            cancelledPress = nil
            return
        }
        move(to: location, over: target)
        drop()
    }

    /// Where the address field `aim` aims by draws the button `id`, which
    /// a drag lifts out of the field.
    private func heldFrame(of id: UUID, aim: BrowserLayoutEditorTargeting) -> CGRect? {
        for field in aim.frames.placements {
            if let held = aim.frames.heldButtons(of: field, in: aim.plan).first(where: { $0.held.id == id }) {
                return held.frame
            }
        }
        return nil
    }

    // MARK: - Actions - Pointer

    private func followPointer() {
        followedWindow = NSApp.currentEvent?.window ?? NSApp.keyWindow
        guard pointerMonitor == nil else { return }
        pointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) {
            [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.drag != nil, let point = self.point(of: event) else { return }
                if event.type == .leftMouseUp {
                    self.release(at: point, over: self.target(at: point))
                } else {
                    self.move(to: point, over: self.target(at: point))
                }
            }
            return event
        }
    }

    private func stopFollowingPointer() {
        if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
        pointerMonitor = nil
        followedWindow = nil
    }

    /// Where `event` happened in the editor, if in its window.
    private func point(of event: NSEvent) -> CGPoint? {
        guard let window = event.window, window === followedWindow else { return nil }
        return point(event.locationInWindow, in: window)
    }

    /// Where `location`, in `window`'s own coordinates, stands in the editor
    /// that window shows.
    func point(_ location: CGPoint, in window: NSWindow) -> CGPoint? {
        guard let view = window.contentView else { return nil }
        let point = view.convert(location, from: nil)
        let y = view.isFlipped ? point.y : view.bounds.height - point.y
        return CGPoint(x: point.x - stage.frame.minX, y: y - stage.frame.minY)
            .mirrored(in: stage.frame.width, reading: stage.direction)
    }

    /// Ends the drag where it began, as Escape does. A drag cancelled with
    /// the button still down stays cancelled until it is released.
    func cancelDrag() {
        stopFollowingPointer()
        guard let drag else { return }
        self.drag = nil
        aim = nil
        cancelledPress = drag.press
        drafter?()
    }

    // MARK: - Actions - Sizing

    /// Shows `piece` at the size it now has, in its run and across its side,
    /// while its handle is dragged, where the core keeps it so: only how
    /// wide it stands unless the handle sizes it `alongRun`.
    func size(_ piece: LayoutPiece, alongRun: Bool) {
        guard let shown, drag == nil else { return }
        let edit = Self.sizing(piece, alongRun: alongRun)
        let edited = editing(edit, in: shown)
        guard edited.problem == nil else { return }
        draftSizing(edit, edited.layout == shown ? nil : edited.layout)
    }

    /// Shows `piece` and `other` splitting the room they share as `share`
    /// says while the line between them is dragged, which `endSizing`
    /// keeps.
    func draftShare(_ piece: LayoutPiece, with other: LayoutPiece, share: LayoutShare) {
        guard let shown, drag == nil else { return }
        let edit = LayoutEdit.shareLayoutRoom(ShareLayoutRoom(id: piece.id, otherID: other.id, share: share))
        let candidate = editing(edit, in: shown).layout
        draftSizing(edit, candidate == shown ? nil : candidate)
    }

    private func draftSizing(_ edit: LayoutEdit, _ draft: DeviceLayout?) {
        guard sizing != draft else { return }
        sizing = draft
        sizingEdit = draft == nil ? nil : edit
        drafter?()
    }

    /// Keeps the size the handle was let go at, as a change Undo takes back.
    func endSizing() {
        guard sizing != nil, let sizingEdit else { return }
        sizing = nil
        self.sizingEdit = nil
        change(sizingEdit)
        drafter?()
    }

    /// Puts the piece back at the size it had before its handle moved.
    func cancelSizing() {
        guard sizing != nil else { return }
        sizing = nil
        sizingEdit = nil
        drafter?()
    }

    /// The edit that sizes the piece `piece` names as it now stands: its
    /// units, whether it grows, and the columns it takes and leaves empty
    /// before it, and nothing else of it. One not sized `alongRun` keeps the
    /// units it has.
    private static func sizing(_ piece: LayoutPiece, alongRun: Bool = true) -> LayoutEdit {
        .sizeLayoutPiece(
            SizeLayoutPiece(
                id: piece.id, units: alongRun ? piece.units : nil, grows: piece.grows, breadth: piece.breadth,
                lead: piece.lead))
    }

    // MARK: - Actions - Edges

    /// Drags the edge of the window along `edge`, which stood `depth` deep as
    /// the drag began, `growth` toward the page: an open one by its grabber,
    /// or a closed one `opens` pulls open by its grip. The edge follows the
    /// pointer, and what stands along it lays out at each stop the core gives
    /// it; pushed past where its pieces keep it, they shake, and the trackpad
    /// taps.
    func dragEdge(_ edge: LayoutEdge, by growth: CGFloat, from depth: CGFloat, opens: Bool = false) {
        guard cancelledEdge != edge, drag == nil, sizing == nil else { return }
        if edgeDrag == nil {
            follow()
            guard let shown, let stops = stops(of: edge, in: shown) else { return }
            message = nil
            edgeDrag = BrowserLayoutEdgeDrag(
                edge: edge, from: depth, opens: opens, stops: stops, revision: shown.revision)
        }
        guard let edgeDrag, edgeDrag.edge == edge else { return }
        let (stop, meetsFloor) = edgeDrag.move(by: growth)
        if let stop {
            withAnimation(Self.settling) {
                edgeDrag.settle(at: stop)
                opening = draft(of: edgeDrag)
            }
            drafter?()
        }
        guard meetsFloor else { return }
        shaker?(edgeDrag.keepers)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    /// Lets the edge along `edge` go: it settles at the stop nearest where the
    /// pointer left it, as a change Undo takes back.
    func endEdge(_ edge: LayoutEdge) {
        cancelledEdge = nil
        guard let edgeDrag, edgeDrag.edge == edge else { return }
        withAnimation(Self.settling) {
            self.edgeDrag = nil
            opening = nil
            keep(edgeDrag.nearest, of: edgeDrag)
        }
        drafter?()
    }

    /// Puts the edge back where it stood before its drag, which then moves
    /// nothing until its button is up.
    private func cancelEdge() {
        guard let edgeDrag else { return }
        cancelledEdge = edgeDrag.edge
        withAnimation(Self.settling) {
            self.edgeDrag = nil
            opening = nil
        }
        drafter?()
    }

    /// The layout with the dragged edge at the stop it lays out at, or nil
    /// where that leaves it as it is.
    private func draft(of edgeDrag: BrowserLayoutEdgeDrag) -> DeviceLayout? {
        guard let shown else { return nil }
        let edited = editing(edit(of: edgeDrag, at: edgeDrag.stop, in: shown), in: shown)
        if let problem = edited.problem { message = String(localized: problem.message) }
        return edited.problem == nil && edited.layout != shown ? edited.layout : nil
    }

    /// The edit that has the dragged edge of `layout` stand at `stop`.
    private func edit(
        of edgeDrag: BrowserLayoutEdgeDrag, at stop: LayoutEdgeStop, in layout: DeviceLayout
    ) -> LayoutEdit {
        let edge = edgeDrag.edge
        guard edge.isSide else {
            return .setLayoutBarRows(SetLayoutBarRows(edge: edge, rows: Int(stop.extent)))
        }
        let isClosed = layout.regions.first { $0.edge == edge }?.extent ?? 0 == 0
        return isClosed && stop.extent > 0
            ? .openLayoutEdge(OpenLayoutEdge(edge: edge, extent: stop.extent))
            : .setLayoutSideWidth(SetLayoutSideWidth(edge: edge, extent: stop.extent))
    }

    /// Keeps the dragged edge at `stop`. A wide sidebar keeps each window's
    /// own width, which its edge sets outside the editor too, so the layout
    /// says only that it is wide.
    private func keep(_ stop: LayoutEdgeStop, of edgeDrag: BrowserLayoutEdgeDrag) {
        guard let shown, shown.revision == edgeDrag.revision else { return }
        let edge = edgeDrag.edge
        guard !edgeDrag.opens, isSidebar(edge, in: shown), stop.extent > Double(LayoutEdge.railMaximumWidth) else {
            change(edit(of: edgeDrag, at: stop, in: shown))
            return
        }
        if BrowserLayoutEdit.isRail(edge, in: shown) {
            change(
                .setLayoutSideWidth(SetLayoutSideWidth(edge: edge, extent: Double(LayoutEdge.standardSideWidth))))
        }
        if let kept = model?.commitSidebarWidth(CGFloat(stop.depth)) {
            BrowserRootSidebarWidthPersistence.write(Double(kept))
        }
    }

    /// The depths the edge along `edge` of `layout` may settle at: a wide
    /// sidebar as wide as a window lets it go, any other wide side as wide as
    /// the core does.
    private func stops(of edge: LayoutEdge, in layout: DeviceLayout) -> LayoutEdgeStops? {
        let range =
            isSidebar(edge, in: layout)
            ? BrowserChromeLayout.sidebarMinimumWidth...BrowserChromeLayout.sidebarMaximumWidth
            : CGFloat(LayoutEdge.wideMinimumWidth)...CGFloat(LayoutEdge.wideMaximumWidth)
        return try? core.query(
            MeasureEdgeStops(
                layout: layout, edge: edge, facts: facts, least: Double(range.lowerBound),
                most: Double(range.upperBound)))
    }

    private func isSidebar(_ edge: LayoutEdge, in layout: DeviceLayout) -> Bool {
        BrowserLayoutPlan(editing: layout).primary?.region.edge == edge
    }

    /// How an edge glides to a stop.
    private static var settling: Animation? {
        CrestMotion.collection.unlessReducingMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Opens the closed region along `edge` at its standard depth, as a
    /// click on its grip does.
    func open(_ edge: LayoutEdge) {
        guard drag == nil, edgeDrag == nil else { return }
        change(.openLayoutEdge(OpenLayoutEdge(edge: edge, extent: Double(LayoutEdge.standardSideWidth))))
    }

    /// Sets the bar along `edge` `rows` rows tall, from its settings, as a
    /// change Undo takes back: it keeps a row for each that holds pieces.
    func setRows(of edge: LayoutEdge, _ rows: Int) {
        change(.setLayoutBarRows(SetLayoutBarRows(edge: edge, rows: rows)))
    }

    /// Steps the edge along `edge`, `depth` deep, to the next stop, or the one
    /// before it when `back`, for a person who drags nothing.
    func stepEdge(_ edge: LayoutEdge, from depth: CGFloat, back: Bool) {
        guard drag == nil, edgeDrag == nil, let shown, let stops = stops(of: edge, in: shown),
            let drag = BrowserLayoutEdgeDrag(
                edge: edge, from: depth, opens: false, stops: stops, revision: shown.revision)
        else { return }
        let depths = stops.stops
        guard let index = depths.firstIndex(of: drag.stop), depths.indices.contains(index + (back ? -1 : 1)) else {
            return
        }
        keep(depths[index + (back ? -1 : 1)], of: drag)
    }

    /// Has the piece `id` in a two-row bar take both its rows, or its own
    /// row again, as a change Undo takes back.
    func setSpansRows(of id: UUID, _ spans: Bool) {
        change(.spanLayoutBarRows(SpanLayoutBarRows(id: id, spans: spans)))
    }

    // MARK: - Actions - Keyboard

    /// Picks the piece after the picked one in reading order, or before it
    /// when `backwards`, coming round at the ends where it `wraps`. Past an
    /// end otherwise it picks none and answers false, as the keyboard goes on
    /// to the editor's controls.
    @discardableResult
    func selectNext(backwards: Bool = false, wraps: Bool = true) -> Bool {
        guard let shown else { return false }
        let ids = BrowserLayoutEdit.readingOrder(of: shown).map(\.id)
        guard !ids.isEmpty else { return false }
        guard let index = selection.flatMap({ ids.firstIndex(of: $0) }) else {
            selection = backwards ? ids.last : ids.first
            return true
        }
        let next = index + (backwards ? -1 : 1)
        guard wraps || ids.indices.contains(next) else {
            selection = nil
            return false
        }
        selection = ids[(next + ids.count) % ids.count]
        return true
    }

    /// Moves the picked piece one place along the run it stands in, toward
    /// its start when `backwards`, when the run lies across and `isAcross`
    /// says so, or down and it doesn't.
    func stepSelection(backwards: Bool, isAcross: Bool) {
        guard let selection, let shown, let place = BrowserLayoutEdit.place(of: selection, in: shown),
            place.isAcross == isAcross
        else { return }
        step(place, backwards: backwards)
    }

    /// Moves `piece` one place along the run it stands in, toward its start
    /// when `backwards`, where the core keeps it there.
    func step(_ piece: LayoutPiece, backwards: Bool) {
        guard let shown, let place = BrowserLayoutEdit.place(of: piece.id, in: shown) else { return }
        step(place, backwards: backwards)
    }

    /// Moves `piece` to the end of the region along `edge`, opening it where
    /// it is closed, for a person who drags nothing.
    func move(_ piece: LayoutPiece, to edge: LayoutEdge) {
        guard let region = shown?.regions.first(where: { $0.edge == edge }) else { return }
        let target: Target =
            if region.extent <= 0 {
                .openEdge(edge)
            } else if !edge.isSide, let row = region.items.compactMap(BrowserLayoutPlan.row).last {
                .row(edge, rowID: row.id, index: row.items.count)
            } else {
                .column(edge, index: region.items.count)
            }
        change(.moveLayoutPiece(MoveLayoutPiece(piece: piece, target: target)))
    }

    /// Takes the picked piece out where the core lets it go, and picks the
    /// one after it.
    func removeSelection() {
        guard let selection, let shown, let place = BrowserLayoutEdit.place(of: selection, in: shown),
            !place.piece.kind.isRequired
        else { return }
        let edit = LayoutEdit.removeLayoutPiece(RemoveLayoutPiece(id: selection))
        if let problem = editing(edit, in: shown).problem {
            message = String(localized: problem.message)
            return
        }
        selectNext()
        if self.selection == selection { self.selection = nil }
        change(edit)
    }

    private func step(_ place: BrowserLayoutEdit.Place, backwards: Bool) {
        let index = place.index + (backwards ? -1 : 1)
        guard (0..<place.count).contains(index) else { return }
        change(.moveLayoutPiece(MoveLayoutPiece(piece: place.piece, target: place.target(index))))
    }

    // MARK: - Actions - Changes

    /// Takes `piece` out of the layout.
    func remove(_ piece: LayoutPiece) {
        remove(id: piece.id)
    }

    /// Takes the piece or the button an address field holds `id` out of the
    /// layout.
    func remove(id: UUID) {
        change(.removeLayoutPiece(RemoveLayoutPiece(id: id)))
    }

    /// Adds a piece of `kind` where it first fits: the top bar, then the
    /// sidebar, then the other edges.
    func add(_ kind: LayoutPieceKind) {
        guard let shown else { return }
        let edit = LayoutEdit.addLayoutPiece(AddLayoutPiece(kind: kind, id: UUID()))
        guard editing(edit, in: shown).layout == shown else {
            change(edit)
            return
        }
        message = String(localized: "There’s no room for \(String(localized: kind.title)).")
    }

    /// Has `field` hold a new button of `kind` at its start when `leads`, or
    /// else at its end, nearest the address.
    func hold(_ kind: LayoutPieceKind, in field: LayoutPiece, leads: Bool) {
        change(.holdLayoutButton(HoldLayoutButton(fieldID: field.id, kind: kind, id: UUID(), leads: leads)))
    }

    /// Stands the button `held` at its field's start when `leads`, or else
    /// at its end, floating over the address when `showsOnHover`.
    func set(_ held: LayoutHeldButton, leads: Bool, showsOnHover: Bool) {
        change(.setLayoutHeldButton(SetLayoutHeldButton(id: held.id, leads: leads, showsOnHover: showsOnHover)))
    }

    /// Stands the open tabs `piece` without the Space's title when `hides`,
    /// or under it again.
    func setHidesTitle(of piece: LayoutPiece, _ hides: Bool) {
        change(.hideLayoutTitle(HideLayoutTitle(id: piece.id, hides: hides)))
    }

    /// Keeps `piece` its whole size in every Space when `keeps`, or lets it
    /// take only the room its pins need.
    func setKeepsRoom(of piece: LayoutPiece, _ keeps: Bool) {
        change(.keepLayoutPieceRoom(KeepLayoutPieceRoom(id: piece.id, keeps: keeps)))
    }

    /// Draws the Space icons in `piece` as large as `size`.
    func setIconSize(of piece: LayoutPiece, _ size: LayoutIconSize) {
        change(.sizeLayoutIcons(SizeLayoutIcons(id: piece.id, size: size)))
    }

    /// Keeps `piece` at the size it now has.
    func resize(_ piece: LayoutPiece) {
        change(Self.sizing(piece))
    }

    /// Puts `piece` back to the size it starts with where it stands.
    func resetSize(_ piece: LayoutPiece) {
        change(.resetLayoutPieceSize(ResetLayoutPieceSize(id: piece.id)))
    }

    /// Whether `piece` stands at another size than it starts with there.
    func canResetSize(_ piece: LayoutPiece) -> Bool {
        guard let shown else { return false }
        return editing(.resetLayoutPieceSize(ResetLayoutPieceSize(id: piece.id)), in: shown).layout != shown
    }

    /// Shares what a side has left between `piece` and `other`, the two
    /// that grow there, as `share` says, in one change.
    func share(_ piece: LayoutPiece, with other: LayoutPiece, share: LayoutShare) {
        change(.shareLayoutRoom(ShareLayoutRoom(id: piece.id, otherID: other.id, share: share)))
    }

    /// Hides the region along `edge` until the pointer reaches it, or keeps
    /// it shown.
    func setAutoHides(_ edge: LayoutEdge, _ autoHides: Bool) {
        change(.setLayoutEdgeAutoHides(SetLayoutEdgeAutoHides(edge: edge, autoHides: autoHides)))
    }

    /// Hides the region along `edge` along with the sidebar, or keeps it
    /// when the sidebar hides.
    func setHidesWithSidebar(_ edge: LayoutEdge, _ hides: Bool) {
        change(.setLayoutEdgeHidesWithSidebar(SetLayoutEdgeHidesWithSidebar(edge: edge, hidesWithSidebar: hides)))
    }

    /// Turns the layout round, each side moving to the window's other side
    /// with its corners, and keeps new layouts and presets on that side.
    func mirror() {
        follow()
        guard let revision else { return }
        // What is picked crosses the window with the layout.
        switch selected {
        case .region(let edge): selected = .region(BrowserLayoutEdit.mirrored(edge))
        case .corner(let corner): selected = .corner(BrowserLayoutEdit.mirrored(corner))
        case .piece, nil: break
        }
        send(MirrorDeviceLayout(expectedRevision: revision))
    }

    /// Gives `corner` to its side, its bar, or to itself.
    func give(_ corner: LayoutCorner, to owner: LayoutCornerOwner) {
        change(.giveLayoutCorner(GiveLayoutCorner(corner: corner, owner: owner)))
    }

    func apply(_ preset: LayoutPreset) {
        follow()
        guard let revision else { return }
        send(ApplyLayoutPreset(preset: preset, expectedRevision: revision))
    }

    /// Returns the layout to the one the person's settings describe.
    func reset() {
        follow()
        guard let revision else { return }
        send(ResetDeviceLayout(expectedRevision: revision))
    }

    /// Takes back the last change to the layout, made in any window.
    func undo() {
        follow()
        guard let revision else { return }
        send(UndoLayoutChange(expectedRevision: revision))
    }

    /// Makes the last change Undo took back again.
    func redo() {
        follow()
        guard let revision else { return }
        send(RedoLayoutChange(expectedRevision: revision))
    }

    // MARK: - Actions - Core

    /// Every preset as it would lay this device out, to draw before one is
    /// chosen, and which the shown layout already is.
    var presets: [LayoutPresetOffer] {
        guard let shown else { return [] }
        if let offered, offered.layout == shown { return offered.presets }
        let presets = (try? core.query(OfferLayoutPresets()))?.presets ?? []
        offered = (shown, presets)
        return presets
    }

    /// `layout` as `edit` leaves it, made by the core, to draw before the
    /// change is kept, and the rule that breaks, if any.
    private func editing(_ edit: LayoutEdit, in layout: DeviceLayout) -> LayoutEdited {
        (try? core.query(EditDeviceLayout(layout: layout, edit: edit, facts: facts)))
            ?? LayoutEdited(layout: layout, problem: nil)
    }

    /// The kinds of button `field` may still take in the shown layout, as
    /// the core offers them: none while there is no layout to show.
    func offers(for field: LayoutPiece) -> [LayoutPieceKind] {
        guard let shown else { return [] }
        return (try? core.query(OfferFieldButtons(layout: shown, fieldID: field.id)))?.kinds ?? []
    }

    /// Has the core make `edit` to the layout this session read, or to the
    /// one at `revision`, as a change Undo takes back.
    private func change(_ edit: LayoutEdit, expecting revision: Int64? = nil) {
        follow()
        guard let revision = revision ?? self.revision else { return }
        send(ChangeDeviceLayout(edit: edit, facts: facts, expectedRevision: revision))
    }

    /// Sends one change made over the layout this session read.
    private func send(_ intent: some Intent) {
        do throws(Rejection) {
            _ = try core.send(intent)
            revision = core.state.deviceLayout?.revision
            message = nil
            // The canvas stands everything where it now is at once, which the
            // settings column reads.
            drafter?()
        } catch {
            refuse(error)
        }
    }

    private func refuse(_ rejection: Rejection) {
        // A layout rule refused says which, in its own words.
        message = rejection.layoutRefused.map { String(localized: $0.problem.message) } ?? rejection.explanation
        // A layout changed elsewhere since this session read it: start over
        // from the one that stands.
        follow()
    }
}
