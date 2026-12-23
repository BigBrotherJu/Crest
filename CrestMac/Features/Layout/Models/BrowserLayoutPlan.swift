import SwiftUI

/// The window's chrome as the core's device layout gives it: the side the
/// sidebar's card holds, the side across the window from it, the bars along
/// the page's top and bottom, and what holds each corner where a side and a
/// bar meet. The window draws every piece of its chrome from it, the
/// person's own layout and the one their settings describe alike.
@MainActor
struct BrowserLayoutPlan {
    // MARK: - Static Variables

    /// The width and height of one cell of the layout's grid: a button's,
    /// as today's sidebar draws its buttons.
    nonisolated static let unit = CGFloat(LayoutPieceKind.unitPoints)
    /// The room between two cells side by side in a row, and between two
    /// cells one above the other in a rail.
    nonisolated static let gutter = CGFloat(LayoutPieceKind.gapPoints)
    /// The band a row of chrome takes: as tall as the window's title bar.
    nonisolated static let rowHeight = CGFloat(LayoutPieceKind.rowPoints)
    /// How tall a field stands in its row, its cells centred on it: the
    /// address field and the Space switcher's capsule.
    nonisolated static let fieldHeight = CGFloat(LayoutPieceKind.fieldPoints)
    /// The room from a wide side's full-width pieces to its edges, and
    /// between two rows of a bar's cells.
    nonisolated static let sideInset = CGFloat(LayoutPieceKind.sideInsetPoints)
    /// The room down a side between two of its pieces, and between them and
    /// the side's top and bottom: the gap today's sidebar keeps between the
    /// address field and the pinned tabs, at the person's spacing.
    static var blockGap: CGFloat { BrowserSidebarMetrics.topSectionGap }
    /// The band of a bar's first row: one unit deep, as tall as the window's
    /// title bar, whose middle the window's own buttons stand on, so the
    /// bar's row has as much room above it as below, and as deep as a rail
    /// is wide.
    nonisolated static let titleBarHeight = CGFloat(LayoutEdge.unitDepth)
    /// The room above and below a row's fields in its band.
    nonisolated static var rowInset: CGFloat { (rowHeight - fieldHeight) / 2 }
    /// The room between two rows' fields in a bar, which sets their cells a
    /// side's inset apart.
    nonisolated static var rowGap: CGFloat { sideInset - (fieldHeight - unit) }
    /// Where the window's own buttons stand from the window's leading edge,
    /// as AppKit lays them out.
    nonisolated static let windowButtonsStart: CGFloat = 19
    /// The narrowest the page gets: the window keeps the sides and this much
    /// between them, and in full screen, where the window can't grow, the
    /// side across from the sidebar gives way to keep it.
    nonisolated static let minimumPageWidth = CGFloat(LayoutMeasures.leastPageWidth)
    /// The strip along the window's edge that shows a bar hidden until
    /// pointed at.
    nonisolated static let revealStrip: CGFloat = 5
    /// How large a Space's crest draws in its cell down a rail, or alone.
    nonisolated static let railCrest: CGFloat = 18
    /// How tall the Widgets piece stands down a wide side in the editor: the
    /// deck's front widget in the look the person chose.
    static var widgetsHeight: CGFloat {
        CGFloat(BrowserDeviceAppearanceStore.shared.widgetLook.points)
    }
    /// The corners of a piece's plate in the layout editor.
    static var plateRadius: CGFloat { CrestRadius.compact + 2 }
    /// The corners of the tab strip's chips across a bar and down a rail,
    /// and of their selection, a split's outline and an open folder's band
    /// around them: the person's corner setting, as a tab in a sidebar
    /// folder wears it, up to a capsule.
    static var chipRadius: CGFloat {
        min(CGFloat(BrowserDeviceAppearanceStore.shared.sidebarCornerRadius), BrowserLayoutGrid.plateHeight / 2)
    }
    /// How far the layout editor's plate under the pinned tabs holds their
    /// tiles in from its edge, as a container holds what it contains.
    static var tileInset: CGFloat { BrowserSidebarMetrics.containerPadding }
    /// How far `units` grid units reach, with the gutters between them.
    nonisolated static func span(_ units: Int) -> CGFloat {
        CGFloat(units) * unit + CGFloat(max(0, units - 1)) * gutter
    }

    /// Whether `piece` grows down a wide side into what the side has left.
    nonisolated static func growsDownSide(_ piece: LayoutPiece) -> Bool {
        piece.kind.controlUnits == nil && piece.grows && piece.kind.side?.grows == true
    }

    /// How tall `piece` stands down a wide side at the rows it is given,
    /// for a piece that may grow there but doesn't; nil for one that grows
    /// or draws its own height, as pins do, their grid as tall as they are.
    static func rowsHeight(of piece: LayoutPiece) -> CGFloat? {
        guard piece.kind.controlUnits == nil, !piece.grows, piece.kind.side?.grows == true,
            !piece.kind.role.holdsPins
        else { return nil }
        let rows = max(1, Int(piece.units))
        return rowPitch(of: piece.kind).map { CGFloat(rows) * $0 } ?? span(rows)
    }

    /// How far apart the rows of a piece of `kind` stand down a wide side,
    /// where its rows are what it lists rather than grid cells: tab rows,
    /// the Space's title the first, at the person's tab size and spacing.
    /// Nil for a kind whose rows are grid cells.
    static func rowPitch(of kind: LayoutPieceKind) -> CGFloat? {
        guard kind.role.countsTabRows else { return nil }
        let density = BrowserSidebarDensity.current
        let separation = density.rowSeparation(hasBorders: BrowserDeviceAppearanceStore.shared.tabs.borders == .all)
        return density.rowHeight(base: CrestLayout.sidebarRowHeight, touch: false) + CGFloat(separation)
    }

    /// The room above and below a bar's fields in its first row's band,
    /// along the window's top and bottom alike.
    nonisolated static var barRowInset: CGFloat { (titleBarHeight - fieldHeight) / 2 }

    /// How tall a bar of `rows` rows stands: its first row's band, one unit
    /// deep, and a field and the room between rows for each further row.
    nonisolated static func barHeight(rows: Int) -> CGFloat {
        rows <= 0 ? 0 : titleBarHeight + CGFloat(rows - 1) * CGFloat(LayoutEdge.barRowPitch)
    }

    /// The room between a bar's two rows of cells, which what stands in
    /// both rows' cells keeps between its own: from one row's cells to the
    /// next's.
    nonisolated static var barLineSpacing: CGFloat { CGFloat(LayoutEdge.barRowPitch) - unit }

    /// How tall a piece that takes both rows of a two-row bar stands: two
    /// fields and the room between them.
    nonisolated static var spanningHeight: CGFloat {
        CGFloat(LayoutEdge.maximumBarRows) * fieldHeight + CGFloat(LayoutEdge.maximumBarRows - 1) * rowGap
    }

    /// Whether `piece` takes both rows of a two-row bar, as a piece with a
    /// form for that does at that breadth.
    nonisolated static func spansRows(_ piece: LayoutPiece) -> Bool {
        piece.kind.spansBarRows && piece.breadth == LayoutEdge.maximumBarRows
    }

    // MARK: - Variables

    let layout: DeviceLayout
    /// The pieces no row folds away, as the core names them.
    let keptInView: [UUID]
    /// The bars that always show, whatever their regions say of hiding, as
    /// the core names them.
    let keptShown: [LayoutEdge]
    /// Whether the open tabs stand under the shown Space's title, which
    /// folds its saved tabs away, as the core says.
    let showsSpaceTitle: Bool
    /// The side the sidebar's card holds, as the core names it: the one with
    /// the Space's open tabs, or the first side open.
    private(set) var primary: Side?
    /// The side across the window from the sidebar.
    private(set) var secondary: Side?
    private(set) var top: Bar?
    private(set) var bottom: Bar?
    /// How narrow the page and the sides may stand, as the core measures
    /// them, once the plan is measured.
    private(set) var measures: LayoutMeasures?
    /// The piece a page's prompts ask from, once the core places the
    /// window.
    private(set) var siteRoute: UUID?
    /// The Site Controls the address field holds at its end while a page's
    /// prompts ask from it though it names none, as the core places the
    /// window.
    private(set) var askingSiteControls: LayoutHeldButton?
    /// The address field that turns into the Library's search while the
    /// Library is open, as the core places the window.
    private(set) var librarySearch: UUID?
    /// The button new files pile on, as the core places the window.
    private(set) var newFilesCarrier: UUID?
    /// The window's edge the Library's own sidebar slides in from, as the
    /// core places the window: that of the side or the end of the bar that
    /// holds a button opening it.
    private(set) var libraryEdge = HorizontalEdge.leading
    /// The core that measures the plan.
    private var core: CrestCore?

    // MARK: - Initializers

    /// The plan for `layout`, or one with no chrome before the core gives
    /// the window its layout, which it does before any window opens.
    @MainActor init(_ layout: DeviceLayout?) {
        let none = DeviceLayout(schema: 1, revision: 0, isCustomized: false, isReadOnly: true, regions: [], corners: [])
        self.init(editing: layout ?? none)
    }

    /// The plan for `layout` whatever it follows, as the window and the
    /// layout editor draw it.
    @MainActor init(editing layout: DeviceLayout) {
        self.layout = layout
        let description = try? CrestCore.answer(DescribeLayout(layout: layout))
        keptInView = description?.keptInView ?? []
        keptShown = description?.keptShown ?? []
        showsSpaceTitle = description?.showsSpaceTitle ?? true
        let sides = layout.regions.filter { $0.edge.isSide && $0.extent > 0 }.map { Side(region: $0, core: nil) }
        primary = sides.first { $0.region.edge == description?.sidebar }
        secondary = sides.first { $0.region.edge != description?.sidebar }
        top = Self.bar(in: layout, edge: .top)
        bottom = Self.bar(in: layout, edge: .bottom)
    }

    // MARK: - Actions - Measuring

    /// The plan measured by `core`: how narrow its page and sides may stand.
    @MainActor func measured(by core: CrestCore) -> BrowserLayoutPlan {
        var plan = self
        plan.core = core
        plan.primary?.split(by: core)
        plan.secondary?.split(by: core)
        plan.measure()
        return plan
    }

    /// Asks the core how narrow the page and the sides, as the plan now
    /// stands them, may stand.
    @MainActor private mutating func measure() {
        guard let core else { return }
        var standing = layout
        let sides = [primary, secondary].compactMap { $0?.region }
        standing.regions = layout.regions.map { region in sides.first { $0.edge == region.edge } ?? region }
        measures = try? core.query(MeasureLayout(layout: standing, columnGap: Double(BrowserLayoutGrid.spacedGap)))
    }

    // MARK: - Actions - Sidebar

    /// The sidebar with its rows as the core stands them, without the
    /// pieces it gives a top bar, and with those it gives whenever it hides.
    private mutating func placePrimary(rows: [LayoutRow], lends: [LayoutPiece]) {
        guard let primary else { return }
        var region = primary.region
        region.items = region.items.map { item in
            guard let row = Self.row(item), let placed = rows.first(where: { $0.id == row.id }) else { return item }
            return .layoutRow(placed)
        }
        var side = Side(region: region, core: core)
        if primary.isNarrowed { side = side.narrowed }
        side.lends = lends
        self.primary = side
    }

    /// Whether the sidebar lends the window's buttons to a top bar while it
    /// is hidden.
    private var lendsWindowButtons: Bool {
        primary?.lends.contains { $0.kind == .windowButtons } ?? false
    }

    // MARK: - Actions - Wrapping

    /// The plan as `placement` stands it: what hides, and each bar's rows, a
    /// one-row bar's in two where the window is too narrow for it, with what
    /// a top bar holds in the window's corner or takes from the sidebar while
    /// it hides, and the sidebar without them. Without one, as the layout
    /// editor draws it, nothing hides and each keeps its own.
    @MainActor func placed(_ placement: WindowPlacement?) -> BrowserLayoutPlan {
        var plan = self
        plan.siteRoute = placement?.siteRoute
        plan.askingSiteControls = placement?.askingSiteControls
        plan.librarySearch = placement?.librarySearch
        plan.newFilesCarrier = placement?.newFilesCarrier
        plan.libraryEdge =
            placement.map { $0.libraryEdge == .trailing ? .trailing : .leading } ?? primary?.edge ?? .leading
        for edge in placement?.edges ?? [] {
            if plan.top?.region.edge == edge.edge {
                if !edge.rows.isEmpty { plan.top?.placedLines = edge.rows }
                plan.top?.lead = edge.lead
            }
            if plan.bottom?.region.edge == edge.edge, !edge.rows.isEmpty { plan.bottom?.placedLines = edge.rows }
            if plan.primary?.region.edge == edge.edge { plan.placePrimary(rows: edge.rows, lends: edge.lends) }
            plan.hide(edge)
        }
        plan.measure()
        return plan
    }

    /// Marks what stands along `placed`'s edge as the core hides it.
    private mutating func hide(_ placed: LayoutEdgePlacement) {
        for side in [\Self.primary, \.secondary] where self[keyPath: side]?.region.edge == placed.edge {
            self[keyPath: side]?.hides = placed.hides
            self[keyPath: side]?.isConcealed = placed.isConcealed
        }
        for bar in [\Self.top, \.bottom] where self[keyPath: bar]?.region.edge == placed.edge {
            self[keyPath: bar]?.hides = placed.hides
            self[keyPath: bar]?.isConcealed = placed.isConcealed
        }
    }

    // MARK: - Actions - Window

    /// What the bars and the side across from the sidebar take from the
    /// page. A bar that hides until pointed at takes none of it, and takes
    /// presses only along the edge until it shows, as `isRevealed` says.
    @MainActor func stageInsets(
        sidebarWidth: CGFloat, isRevealed: (LayoutEdge) -> Bool
    ) -> BrowserShellStageInsets {
        let secondaryHides = secondary?.hides ?? false
        let showsSecondary = secondary.map { isRevealed($0.region.edge) } ?? false
        return BrowserShellStageInsets(
            top: pageDepth(of: top),
            bottom: pageDepth(of: bottom),
            secondaryWidth: secondaryWidth,
            secondaryFloats: secondaryHides,
            secondaryReach: secondaryHides && !showsSecondary ? Self.revealStrip : nil,
            topReach: top.map { $0.reach(revealed: isRevealed($0.region.edge)) } ?? 0,
            bottomReach: bottom.map { $0.reach(revealed: isRevealed($0.region.edge)) } ?? 0,
            pageFloor: pageFloor,
            reach: stageReach,
            topLead: topLeadWidth(on: barGrid(sidebarWidth: sidebarWidth)),
            topLeadDepth: Self.barHeight(rows: 1))
    }

    /// How far along the top bar from the window's leading edge the pieces
    /// its corner holds reach, on `grid`: their columns past the bar's
    /// inset, and the gap before the bar's own, or nothing where it holds
    /// none.
    @MainActor func topLeadWidth(on grid: BrowserLayoutGrid) -> CGFloat {
        guard let lead = top?.lead, !lead.isEmpty else { return 0 }
        let spans = lead.map { grid.span($0.kind.controlUnits ?? max(1, Int($0.units))) }
        return BrowserLayoutGrid.inset + spans.reduce(0, +) + grid.gap * CGFloat(spans.count)
    }

    /// How far the page's frame stands in from the window's edge along
    /// `bar`: the bar's depth, less the border the page draws inside its
    /// frame, so the page stands as far from the bar's last row as the
    /// window's edge does from its first, whatever the border.
    @MainActor private func pageDepth(of bar: Bar?) -> CGFloat {
        guard let bar, !bar.hides else { return 0 }
        let border = BrowserChromeAppearance.device(windowCornerRadius: nil)
            .pageInsets(docked: false, direction: .leftToRight).top
        return max(0, bar.height - border)
    }

    /// The narrowest a window keeps the page between its sides: the layout's
    /// floor, or wider where a bar across it needs more columns for what its
    /// rows keep in view. Until the person customizes their layout there is
    /// none, and a window goes as narrow as it always has.
    var pageFloor: CGFloat {
        guard layout.isCustomized else { return 0 }
        return CGFloat(measures?.pageFloor ?? Double(Self.minimumPageWidth))
    }

    /// The width of the side across from the sidebar: the width the layout
    /// gives it, or a wide side's least width when its rows need more.
    @MainActor var secondaryWidth: CGFloat {
        guard let secondary else { return 0 }
        let width = CGFloat(secondary.region.extent)
        return secondary.isRail ? width : max(width, leastWideWidth(of: secondary))
    }

    /// The sidebar's width when it draws as a rail, which keeps the width
    /// the layout gives it; nil for a wide sidebar, whose width each window
    /// keeps.
    var primaryRailWidth: CGFloat? {
        guard let primary, primary.isRail else { return nil }
        return CGFloat(primary.region.extent)
    }

    /// The sidebar's width in a window that keeps `width` for it: a rail's
    /// own, or the window's, though never narrower than its rows need.
    @MainActor func primaryWidth(keeping width: CGFloat) -> CGFloat {
        guard let primary else { return width }
        return primaryRailWidth ?? max(width, leastWideWidth(of: primary))
    }

    /// The columns the bars carry across the page: the sidebar's, in a
    /// window that keeps `sidebarWidth` for it, or a standard sidebar's
    /// where the sidebar is a rail or there is none.
    @MainActor func barGrid(sidebarWidth: CGFloat) -> BrowserLayoutGrid {
        guard let primary, !primary.isRail else { return .standard }
        return BrowserLayoutGrid(width: primaryWidth(keeping: sidebarWidth))
    }

    /// The narrowest a wide side draws with every row's pieces that never
    /// fold in view, each on its columns; narrower, it draws as a rail.
    func leastWideWidth(of side: Side) -> CGFloat {
        CGFloat(
            measures?.sides.first(where: { $0.edge == side.region.edge })?.leastWideWidth
                ?? Double(2 * BrowserLayoutGrid.inset))
    }

    /// `side` as it draws `width` wide: a wide side given too little room
    /// for its rows, as in full screen or a small window's editor, draws as
    /// a rail, so every piece stays in reach.
    func side(_ side: Side, drawn width: CGFloat) -> Side {
        side.isRail || width >= leastWideWidth(of: side) - 0.5 ? side : side.narrowed
    }

    /// The room round the blocks down `side`, `bands` saying in order which
    /// keep the room round themselves, as the core leaves it.
    @MainActor static func room(
        around bands: [Bool], down side: Side, reachesTop: Bool, gap: CGFloat, core: CrestCore?
    ) -> LayoutSideRoom {
        let query = MeasureSideRoom(
            bands: bands, inRail: side.isRail, reachesTop: reachesTop, startsWithRow: side.startsWithRow,
            gap: Double(gap))
        return (try? core?.query(query)) ?? LayoutSideRoom(top: 0, gaps: [], bottom: 0, clearsTitle: false)
    }

    /// The narrowest a person drags a wide side: as narrow as keeps every
    /// piece of its widest row on its columns, room that holds nothing
    /// aside.
    func dragFloor(of side: Side) -> CGFloat {
        guard layout.isCustomized else { return leastWideWidth(of: side) }
        return CGFloat(
            measures?.sides.first(where: { $0.edge == side.region.edge })?.dragFloor ?? Double(leastWideWidth(of: side))
        )
    }

    /// Whether a page's prompts ask from `piece`, as the core places the
    /// window: a Site Controls piece of its own where it shows, else the
    /// address field, else a Site Controls piece wherever it stands. None
    /// does before the core places the window, as in the editor.
    func asksFrom(_ piece: LayoutPiece) -> Bool {
        piece.id == siteRoute
    }

    /// Whether `piece` turns into the Library's search while the Library is
    /// open, as the core places the window.
    func turnsIntoLibrarySearch(_ piece: LayoutPiece) -> Bool {
        piece.id == librarySearch
    }

    /// Whether new files pile on `piece`, as the core places the window.
    func carriesNewFiles(_ piece: LayoutPiece) -> Bool {
        piece.id == newFilesCarrier
    }

    /// Whether the address field stands on screen as a field: in a bar or a
    /// wide side that shows, the sidebar's while `sidebarShown`, or a corner
    /// of its own.
    @MainActor func showsAddressField(sidebarShown: Bool) -> Bool {
        let bars = [top, bottom].compactMap { $0 }.filter { !$0.isConcealed }.map(\.region.items)
        let sides = [sidebarShown ? primary : nil, secondary].compactMap { $0 }.filter { !$0.isRail && !$0.isConcealed }
        let corners = layout.corners.filter(\.owner.holdsPieces).map(\.items)
        return (bars + sides.map(\.region.items) + corners).contains { items in
            items.contains { Self.pieces(in: $0).contains { $0.kind == .addressField } }
        }
    }

    /// Whether the sidebar's card carries the window's buttons as it slides,
    /// which wait off it until it lands. A sidebar that lends them to a top
    /// bar while it hides leaves them where they stand instead, in the
    /// window's corner either way.
    var sidebarCarriesWindowControls: Bool {
        (primary?.holdsWindowButtons ?? false) && !lendsWindowButtons
    }

    /// Whether a page's prompts ask in the sidebar: where the piece they
    /// ask from stands in it.
    var sidebarHoldsSiteRoute: Bool {
        guard let primary, let siteRoute else { return false }
        return primary.region.items.flatMap(Self.pieces).contains { $0.id == siteRoute }
    }

    /// Whether the layout places a piece of `kind` anywhere, a button the
    /// address field holds among them.
    func places(_ kind: LayoutPieceKind) -> Bool {
        let items = layout.regions.flatMap(\.items) + layout.corners.flatMap(\.items)
        return items.contains { item in
            Self.pieces(in: item).contains { piece in
                piece.kind == kind || heldButtons(of: piece).contains { $0.kind == kind }
            }
        }
    }

    // MARK: - Actions - Symbols

    /// The symbol a piece of `kind` draws: the one the core gives it for a
    /// side on the window's right while the side it shows and hides stands
    /// there, so it points at that side, and its own symbol otherwise.
    func symbol(of kind: LayoutPieceKind) -> String {
        primary?.edge == .trailing ? kind.trailingSymbol ?? kind.symbol : kind.symbol
    }

    // MARK: - Actions - Library

    /// Whether the Library opens as a sidebar of its own over the page:
    /// where no wide side holds the Space's pieces for it to cover.
    var libraryStandsAlone: Bool {
        primary?.mountsPager != true
    }
    // MARK: - Actions - Held Buttons

    /// The buttons `field` holds, in order, as the core names them, with
    /// the Site Controls it asks from at its end where it names none.
    nonisolated func heldButtons(of field: LayoutPiece) -> [LayoutHeldButton] {
        let asking = field.id == siteRoute ? askingSiteControls.map { [$0] } ?? [] : []
        return (field.holds ?? []) + asking
    }
}
