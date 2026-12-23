import SwiftUI

/// A Space's pinned extension tiles, in the order the person left them: in
/// the sidebar's strip, or on a layout piece's cells. Where the tiles can be
/// reordered, one dragged among them lifts as a sidebar row does: the window
/// draws it at the pointer, the others close up around the gap where it
/// would land, and letting go settles it there.
struct BrowserPinnedExtensionActionList: View {
    // MARK: - Types

    /// The Space whose strip this is, and how its tiles move.
    struct Reordering {
        let space: BrowserSpaceIdentity
        /// Moves a tile to just before another, or to the end before none.
        let move: (_ extensionID: String, _ beforeID: String?) -> Void
    }

    // MARK: - Variables

    let actions: [BrowserExtensionActionPresentation]
    let perform: (BrowserExtensionActionPresentation, BrowserExtensionPopupAnchor?) -> Void
    var prepare: (BrowserExtensionActionPresentation) -> Void = { _ in }
    var presentMenu:
        (BrowserExtensionActionPresentation, BrowserExtensionPopupAnchor?) ->
            Void = { _, _ in }
    /// How the tiles move, or nil for a strip that keeps its order.
    var reordering: Reordering?
    /// The Space whose strip this is, whether or not it can be reordered.
    var spaceID: UUID?
    var arrangement = BrowserPinnedExtensionArrangement.strip

    @Environment(BrowserExtensionTileLiftState.self) private var tileLift: BrowserExtensionTileLiftState?
    @Environment(\.sidebarSpaceIsSelected) private var isSelectedSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the tiles' room is in the window.
    @State private var room = CGRect.zero

    var body: some View {
        let ordered = orderedActions
        let order = ordered.map(\.id)
        let shown = arrangement.shown ?? ordered.count
        let rest = Array(ordered.dropFirst(shown))
        let layout = slotLayout(for: Array(order.prefix(shown)), overflows: !rest.isEmpty)
        let tiles = ordered.prefix(shown).map { action in
            (
                id: action.id,
                view: BrowserPinnedExtensionActionButton(
                    action: action,
                    perform: { perform(action, $0) },
                    prepare: { prepare(action) },
                    presentMenu: { presentMenu(action, $0) },
                    tile: arrangement.tile,
                    isOnCell: arrangement.isOnCells
                )
                .opacity(hidesTile(action.id) ? 0 : 1)
                .modifier(liftSource(for: action, order: order, layout: layout))
            )
        }
        Group {
            if arrangement.isOnCells {
                // On a layout's cells the piece never scrolls: the pins past
                // its size stand behind the button in its last cell.
                layout {
                    ForEach(tiles, id: \.id) { @Sendable tile in
                        tile.view
                    }
                    if !rest.isEmpty {
                        BrowserPinnedExtensionOverflowButton(
                            actions: rest, prepare: prepare, choose: { _ in false }, perform: perform,
                            presentMenu: presentMenu, cell: arrangement.tile)
                    }
                }
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: BrowserSidebarReorderSpace.globalSpace)
                } action: {
                    room = $0
                }
                .animation(CrestMotion.dragSource.unlessReducingMotion(reduceMotion), value: layout.slots)
                .environment(\.layoutDirection, .leftToRight)
            } else {
                strip(of: tiles, layout: layout)
            }
        }
        .onChange(of: actions.map(\.id), initial: true) { _, ids in
            if let reordering { tileLift?.engineReported(ids, profileID: reordering.space.profileID) }
            if let spaceID { tileLift?.stripChanged(to: ids, in: spaceID, isReorderable: isReorderable) }
        }
        .onChange(of: isReorderable) { _, isReorderable in
            guard let spaceID else { return }
            tileLift?.stripChanged(to: actions.map(\.id), in: spaceID, isReorderable: isReorderable)
        }
        .onDisappear {
            guard let reordering, tileLift?.lift?.spaceID == reordering.space.id else { return }
            tileLift?.abandon()
        }
    }

    /// The sidebar's strip: one row of tiles that scrolls past its width.
    private func strip(
        of tiles: [(id: String, view: some View)], layout: BrowserPinnedExtensionSlotLayout
    ) -> some View {
        GeometryReader { proxy in
            ScrollView(.horizontal) {
                layout {
                    ForEach(tiles, id: \.id) { @Sendable tile in
                        tile.view
                    }
                }
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: BrowserSidebarReorderSpace.globalSpace)
                } action: {
                    room = $0
                }
                .animation(CrestMotion.dragSource.unlessReducingMotion(reduceMotion), value: layout.slots)
                // The slots run left to right in every language, as the drag
                // reads them from the pointer's place in the window.
                .environment(\.layoutDirection, .leftToRight)
                // Size the scroll content in both axes so the buttons stay
                // centered when the viewport is laid out again.
                .frame(
                    minWidth: proxy.size.width,
                    minHeight: proxy.size.height
                )
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(tileLift?.isCarrying == true)
        }
    }

    // MARK: - Actions - Reordering

    /// The tiles in the order the strip shows: the engine's, or the one a
    /// release made while the engine has yet to report it.
    private var orderedActions: [BrowserExtensionActionPresentation] {
        guard let reordering, let tileLift else { return actions }
        let order = tileLift.shownOrder(actions.map(\.id), profileID: reordering.space.profileID)
        let byID = Dictionary(actions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { byID[$0] }
    }

    /// The row's slots for `ids`, with the gap a tile carried from this strip
    /// holds open, and the one of the button for the rest where it `overflows`.
    private func slotLayout(for ids: [String], overflows: Bool) -> BrowserPinnedExtensionSlotLayout {
        var layout = BrowserPinnedExtensionSlotLayout(ids: ids, arrangement: arrangement, overflows: overflows)
        if let reordering, let lift = tileLift?.lift, lift.landing == nil, lift.spaceID == reordering.space.id {
            layout.liftedID = lift.extensionID
            layout.gapIndex = lift.gapIndex
        }
        return layout
    }

    /// Whether the strip's tiles can be dragged now: it moves them, and it is
    /// the selected Space's.
    private var isReorderable: Bool {
        reordering != nil && isSelectedSpace != false
    }

    private func hidesTile(_ id: String) -> Bool {
        guard let reordering, let tileLift else { return false }
        return tileLift.hidesTile(id, in: reordering.space.id)
    }

    private func liftSource(
        for action: BrowserExtensionActionPresentation, order: [String], layout: BrowserPinnedExtensionSlotLayout
    ) -> BrowserPinnedExtensionLiftSource {
        BrowserPinnedExtensionLiftSource(
            action: action, order: order, room: room,
            slots: BrowserPinnedExtensionSlotLayout(
                ids: layout.ids, arrangement: layout.arrangement, overflows: layout.overflows),
            reordering: isReorderable ? reordering : nil, tileLift: tileLift)
    }
}

/// Lifts a pinned extension tile off its strip with the sidebar's own drag:
/// a drag that travels a few points lifts it, so a click still runs it.
private struct BrowserPinnedExtensionLiftSource: ViewModifier {
    // MARK: - Variables

    let action: BrowserExtensionActionPresentation
    /// Every pin, in order, those behind the overflow button among them.
    let order: [String]
    /// Where the tiles' room is in the window.
    let room: CGRect
    /// How the tiles stand in that room, with none carried.
    let slots: BrowserPinnedExtensionSlotLayout
    let reordering: BrowserPinnedExtensionActionList.Reordering?
    let tileLift: BrowserExtensionTileLiftState?

    /// Whether this tile's drag carries the tile now.
    @State private var ownsLift = false
    /// Whether this drag lost its lift, which the rest of it then leaves be.
    @State private var isRejected = false

    // MARK: - Actions - Presentation

    func body(content: Content) -> some View {
        if reordering != nil, tileLift != nil, slots.ids.count > 1 {
            content.modifier(BrowserPlatformSidebarReorderLiftGesture(moved: moved, released: released))
        } else {
            content
        }
    }

    // MARK: - Actions - Lifting

    /// Lifts the tile as the drag first moves, then carries it, holding open
    /// the slot its leading edge is nearest.
    private func moved(from start: CGPoint, to location: CGPoint) {
        guard !isRejected, let reordering, let tileLift else { return }
        if ownsLift {
            guard let lift = tileLift.lift, tileLift.isCarrying, lift.extensionID == action.id else {
                ownsLift = false
                isRejected = true
                return
            }
            tileLift.update(pointer: location, gapIndex: gapIndex(at: location, grabbing: lift.grabOffset))
            return
        }
        guard tileLift.lift == nil, let index = order.firstIndex(of: action.id) else {
            isRejected = true
            return
        }
        tileLift.begin(
            extensionID: action.id, spaceID: reordering.space.id, profileID: reordering.space.profileID,
            icon: action.icon, frame: slots.frame(ofSlot: index, width: room.width, from: room.origin),
            pointer: start, order: order)
        guard let lift = tileLift.lift, lift.extensionID == action.id else {
            isRejected = true
            return
        }
        ownsLift = true
        tileLift.update(pointer: location, gapIndex: gapIndex(at: location, grabbing: lift.grabOffset))
    }

    /// Lets the tile go onto the slot the gap holds, and moves it there.
    private func released() {
        defer {
            ownsLift = false
            isRejected = false
        }
        guard ownsLift, let reordering, let tileLift, tileLift.isCarrying, let lift = tileLift.lift else { return }
        let frame = slots.frame(ofSlot: lift.gapIndex, width: room.width, from: room.origin)
        guard let move = tileLift.drop(landingAt: frame) else { return }
        reordering.move(move.extensionID, move.beforeID)
    }

    private func gapIndex(at location: CGPoint, grabbing grabOffset: CGSize) -> Int {
        slots.slot(
            at: CGPoint(x: location.x - grabOffset.width, y: location.y - grabOffset.height), width: room.width,
            from: room.origin)
    }
}
