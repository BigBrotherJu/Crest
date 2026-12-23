import SwiftUI

/// A side of a customized layout: its pieces down its column, the Space's own
/// pieces in the middle, and its button rows across it.
///
/// The side the sidebar's card holds keeps the Space pager, so the Space's
/// pinned tabs, title and open tabs slide with it as they always have. The
/// side across the window shows the shown Space's.
struct BrowserLayoutSideContent: View {
    // MARK: - Types

    /// What stands down the side, as the core lines it and leaves room round
    /// it: the lines above the Space's own pieces, those pieces', and those
    /// below, the Space's pieces one block among them.
    private struct Stand {
        let head: [BrowserLayoutPlan.Line]
        let space: [BrowserLayoutPlan.Line]
        let foot: [BrowserLayoutPlan.Line]
        let room: LayoutSideRoom

        /// Whether the Space's pieces stand right under a row's band, or the
        /// title bar's band a side leaves empty, which keeps the room above
        /// them itself.
        var spaceFollowsBand: Bool { head.last?.isBand ?? room.clearsTitle }

        /// The room above the block at `index`, counting down the side.
        func gap(above index: Int) -> CGFloat {
            room.gaps.indices.contains(index - 1) ? CGFloat(room.gaps[index - 1]) : 0
        }
    }

    // MARK: - Variables

    let side: BrowserLayoutPlan.Side
    let context: BrowserLayoutPieceContext
    /// Whether the side holds the Space pager.
    let holdsPager: Bool
    let tabPromotionNamespace: Namespace.ID

    @Environment(\.spacePagerPresentation) private var inheritedPagerPresentation
    @State private var standalonePagerPresentation = SpacePagerPresentation()
    @State private var sidebarBands = SpaceSidebarBands()
    @Environment(\.browserSidebarArrangement) private var arrangement
    @Environment(\.browserSidebarStagedPresentation) private var stagedPresentation
    /// The width the side is given, which may be less than its own.
    @State private var givenWidth: CGFloat?

    private var model: BrowserRootModel { context.model }
    private var spacePagerPresentation: SpacePagerPresentation {
        inheritedPagerPresentation ?? standalonePagerPresentation
    }

    /// The side as it draws at the width it is given.
    private var shown: BrowserLayoutPlan.Side {
        givenWidth.map { context.plan.side(side, drawn: $0) } ?? side
    }

    /// Whether the side reaches the window's top under its title bar.
    private var reachesTop: Bool {
        !floatsBelowBar && context.plan.insets(of: shown).top == 0
    }

    /// Whether the side floats over the page below the top bar, which runs
    /// over its place while it is hidden.
    private var floatsBelowBar: Bool {
        guard let stagedPresentation, stagedPresentation.showsSidebar, !stagedPresentation.reservesSidebarWidth
        else { return false }
        return context.plan.floatingSidebarTop != nil
    }

    /// What stands down the side now.
    private var stand: Stand {
        let shown = shown
        let core = model.browser.core
        let lines = { (items: [LayoutItem]) in
            BrowserLayoutPlan.lines(
                of: items, columns: shown.isRail ? 1 : grid.count, inRail: shown.isRail, core: core)
        }
        // A row the window's corner left with no pieces, as it holds what the
        // row held, takes no room while the side floats below the top bar,
        // which stands for it.
        let head = lines(
            floatsBelowBar
                ? shown.head.filter { BrowserLayoutPlan.row($0).map(BrowserLayoutPlan.holdsPieces) ?? true }
                : shown.head)
        let foot = lines(shown.foot)
        let space = shown.spacePieces.isEmpty ? [] : [holdsPager && shown.mountsPager]
        return Stand(
            head: head, space: lines(shown.spaceItems), foot: foot,
            room: BrowserLayoutPlan.room(
                around: head.map(\.isBand) + space + foot.map(\.isBand), down: shown, reachesTop: reachesTop,
                gap: BrowserLayoutPlan.blockGap, core: core))
    }

    /// The columns the side stands on at the width it is given.
    private var grid: BrowserLayoutGrid {
        BrowserLayoutGrid(width: givenWidth ?? CGFloat(side.region.extent))
    }

    // MARK: - Actions - Presentation

    var body: some View {
        // Everything down a side stands on the grid. The side shares its
        // height as the layout editor does, so nothing leaves the window
        // while anything can still give way.
        let stand = stand
        let shown = shown
        let grid = grid
        BrowserLayoutColumnFit(core: model.browser.core) {
            ForEach(Array(stand.head.enumerated()), id: \.element.id) { index, line in
                lineView(line, grid: grid, isTitleRow: reachesTop && index == 0, blendsInk: true)
                    .padding(.top, stand.gap(above: index))
            }
            .zIndex(1)
            spacePieces(stand, grid: grid)
            ForEach(Array(stand.foot.enumerated()), id: \.element.id) { index, line in
                lineView(line, grid: grid, isTitleRow: false, blendsInk: true)
                    .padding(
                        .top, stand.gap(above: stand.head.count + (shown.spacePieces.isEmpty ? 0 : 1) + index))
            }
            .layoutValue(key: BrowserLayoutColumnFit.StandsInFoot.self, value: true)
        }
        .padding(.top, CGFloat(stand.room.top))
        .padding(.bottom, CGFloat(stand.room.bottom))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The room between its pieces moves the window, at any size.
        .background { BrowserLayoutChromeSurface(isInEditor: context.isInEditor) }
        // Drawn as a rail for want of room, the side leads the Spaces' slide
        // with a pager that draws nothing.
        .background {
            if holdsPager, side.mountsPager, !shown.mountsPager {
                BrowserLayoutSpaceLead(context: context.sidebar)
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            givenWidth = $0
        }
        .modifier(SpacePagerColorScheme(spaces: context.sidebar.availableSpaces, shown: model.browser.shownSpace))
        // The side holding the Space's open tabs is where the window's
        // sidebar list stands, whose narrow rows float their parts inward.
        .onChange(of: shown.holdsOpenTabs && !context.isInEditor ? side.region.edge : nil, initial: true) { _, edge in
            guard let edge else { return }
            model.sidebarInteraction.sidebarReorderState.register(holder: nil, edge: edge)
        }
        .environment(\.spacePagerPresentation, spacePagerPresentation)
        .environment(\.spaceSidebarBands, sidebarBands)
        // Its rows stand on the columns its width holds.
        .environment(\.browserLayoutGrid, grid)
        .environment(\.browserLayoutEdge, side.region.edge)
        .environment(\.browserLayoutIsRail, shown.isRail)
        .environment(
            \.browserLayoutSpaceParts,
            BrowserLayoutSpaceParts(side: shown, context: context, followsBand: stand.spaceFollowsBand)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(shown.region.edge.seen.title))
    }

    /// A line down the side: an item across the side's width, or those
    /// that stand side by side over their columns, sharing what the side
    /// has left by their weight where one grows. A line around the Space's
    /// own pieces `blendsInk`: its text and symbols take each Space's ink as
    /// a swipe moves between them. The Space's own pieces wear their Space's.
    @ViewBuilder private func lineView(
        _ line: BrowserLayoutPlan.Line, grid: BrowserLayoutGrid, isTitleRow: Bool, blendsInk: Bool = false
    ) -> some View {
        Group {
            if shown.isRail || line.isWhole(of: grid.count) {
                BrowserLayoutSideItem(item: line.places[0].item, side: shown, isTitleRow: isTitleRow, context: context)
            } else {
                BrowserLayoutLineFit(line: line, grid: grid) {
                    ForEach(line.places) { place in
                        BrowserLayoutSideItem(item: place.item, side: shown, isTitleRow: false, context: context)
                            .environment(\.browserLayoutColumns, place.columns)
                    }
                }
            }
        }
        .modifier(BrowserLayoutSpaceInk(context: context, isOn: blendsInk))
        .layoutValue(
            key: BrowserLayoutColumnFit.Weight.self, value: line.weight)
    }

    /// The Space's own pieces: the pager, or each piece a block of the
    /// side's own.
    @ViewBuilder private func spacePieces(_ stand: Stand, grid: BrowserLayoutGrid) -> some View {
        let gap = stand.gap(above: stand.head.count)
        if shown.spacePieces.isEmpty {
            Spacer(minLength: 0)
        } else if holdsPager, shown.mountsPager {
            BrowserSidebarSpacePager(context: context.sidebar, pagesKey: pagesKey) { space, isSelected in
                BrowserSidebarSpacePage(
                    space: space,
                    isSelected: isSelected,
                    context: context.sidebar,
                    pages: model.pages,
                    openNewTab: model.openNewTab,
                    commandSurfaceNamespace: context.commandSurfaceNamespace,
                    tabPromotionNamespace: tabPromotionNamespace
                )
                .padding(.top, BrowserTabSelectionGlow.outset)
                .coordinateSpace(.named(SpaceSidebarBands.page))
                // Each page stands in a hosting view of its own, which keeps
                // what it inherited when it was made: the side's parts and
                // columns go with every root, so a layout that changes them
                // changes the pages too.
                .environment(\.browserLayoutGrid, grid)
                .environment(\.browserLayoutEdge, side.region.edge)
                .environment(\.browserLayoutIsRail, shown.isRail)
                .environment(
                    \.browserLayoutSpaceParts,
                    BrowserLayoutSpaceParts(
                        side: shown, context: context, followsBand: stand.spaceFollowsBand)
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The pager glides its pages into a new layout itself, from the
            // frame that first shows it, so SwiftUI moves its frame at once.
            .transaction { $0.animation = nil }
            .clipped()
            .padding(.top, -BrowserTabSelectionGlow.outset)
            .padding(.top, gap)
            .layoutValue(
                key: BrowserLayoutColumnFit.Weight.self, value: stand.space.map(\.weight).max() ?? 1)
        } else {
            ForEach(Array(stand.space.enumerated()), id: \.element.id) { index, line in
                lineView(line, grid: grid, isTitleRow: false)
                    .padding(.top, index == 0 ? gap : BrowserLayoutPlan.blockGap)
            }
        }
    }

    /// What every page draws beyond its own Space: the side's Space pieces
    /// and the layout the window stands in. As it changes, every page, those
    /// beside the shown one too, takes a new root, so a swipe never slides in
    /// pages of an old layout.
    private var pagesKey: Int {
        var key = Hasher()
        key.combine(shown.spaceItems.map(BrowserLayoutPlan.identity))
        key.combine(arrangement?.layout?.revision)
        return key.finalize()
    }
}
