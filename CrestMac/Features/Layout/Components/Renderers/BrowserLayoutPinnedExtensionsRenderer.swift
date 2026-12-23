import SwiftUI

/// The Space's pinned extensions, a cell each, which slide with their Space
/// and run on the page of its shown tab. A piece the person sized shows no
/// more than its size takes, the rest behind a button in its last cell. The
/// editor draws the shown Space's own and a place in each other cell of the
/// piece's room.
struct BrowserLayoutPinnedExtensionsRenderer: BrowserLayoutComponentRenderer {
    // MARK: - Variables

    let slot: BrowserLayoutComponentSlot

    private var model: BrowserRootModel { slot.context.model }
    private var context: BrowserLayoutPieceContext { slot.context }
    private var piece: LayoutPiece { slot.piece }
    private var kind: LayoutPieceKind { slot.piece.kind }
    private var form: BrowserLayoutPieceForm { slot.form }
    private var grid: BrowserLayoutGrid { slot.grid }
    private var lines: Int { slot.lines }

    // MARK: - Actions - Presentation

    var body: some View {
        if context.isInEditor {
            extensionPlaces
        } else {
            pinnedExtensions
        }
    }

    /// The Space's pinned extensions, which slide with their Space: down a
    /// wide side, those of the Space whose page the piece stands on, or the
    /// shown Space's; across a bar or a row and down a rail, those of each
    /// Space a swipe has in view, paging as pinned tabs do.
    @ViewBuilder private var pinnedExtensions: some View {
        if form == .column {
            if let space = context.space {
                extensions(of: space)
            }
        } else {
            BrowserLayoutExtensionPages(pieces: context, form: form, reach: extensionReach(of:), pins: extensions(of:))
        }
    }

    /// `space`'s pinned extensions, which a locked Space hides. Each runs on
    /// the page of the Space's own shown tab, and only while the Space is
    /// still shown, unlocked, in its own profile, with that page in front.
    @ViewBuilder private func extensions(of space: SpaceModel) -> some View {
        if !context.sidebar.spaceAccess.isLocked(space) {
            let page = context.page(shownIn: space)
            BrowserEngineLayoutExtensions(
                space: space, page: page, browser: model.browser,
                arrangement: arrangement(of: pinCount(in: space), on: grid, columns: slot.columns),
                mayAct: mayAct(in: space, on: page))
        }
    }

    /// How far `space`'s pinned extensions reach as they measure
    /// themselves, as the core measures them; nowhere while the Space is
    /// locked.
    private func extensionReach(of space: SpaceModel) -> CGFloat {
        guard !context.sidebar.spaceAccess.isLocked(space) else { return 0 }
        let reach = try? model.browser.core.query(
            MeasureReach(
                piece: piece, form: form.layoutForm, grid: grid.facts, lines: lines, cells: pinCount(in: space)))
        return CGFloat(reach ?? 0)
    }

    /// How many extensions `space` has pinned.
    private func pinCount(in space: SpaceModel) -> Int {
        BrowserEngineLayoutExtensions.pinCount(in: space, page: context.page(shownIn: space), browser: model.browser)
    }

    /// The editor's picture of the pinned extensions: the shown Space's own
    /// where the window shows them, and a place in each cell of the piece's
    /// room that none of them takes.
    private var extensionPlaces: some View {
        let pins = context.extensionPins
        return BrowserLayoutExtensionRoom(arrangement: { editorArrangement(of: pins, width: $0) }) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let arrangement = editorArrangement(of: pins, width: width)
                let cells = arrangement.cells
                let drawn = min(pins, (arrangement.shown ?? pins) + 1)
                let taken = (0..<drawn).map {
                    arrangement.frame(ofSlot: $0, count: drawn, width: width, from: .zero).insetBy(dx: 1, dy: 1)
                }
                ForEach(0..<cells, id: \.self) { index in
                    let frame = arrangement.frame(ofSlot: index, count: cells, width: width, from: .zero)
                    if !taken.contains(where: { $0.intersects(frame) }) {
                        BrowserPinnedTabPlace(cornerRadius: BrowserLayoutPlan.plateRadius)
                            .overlay {
                                Image(systemName: kind.symbol)
                                    .font(CrestTypography.placeGlyph)
                                    .foregroundStyle(.tertiary)
                            }
                            .frame(width: frame.width, height: frame.height)
                            .offset(x: frame.minX, y: frame.minY)
                    }
                }
                if pins > 0, let space = model.browser.shownSpace {
                    BrowserEngineLayoutExtensions(
                        space: space, page: context.page(shownIn: space), browser: model.browser,
                        arrangement: arrangement, mayAct: { false }
                    )
                    .frame(width: width, alignment: .topLeading)
                    .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(kind.title))
    }

    /// How the editor stands `pins` pinned extensions in room `width` wide,
    /// every cell of it kept. Down a side its cell is as wide as the piece's
    /// columns, which the piece measures from its own width.
    private func editorArrangement(of pins: Int, width: CGFloat?) -> BrowserPinnedExtensionArrangement {
        guard form == .column, let width else {
            return arrangement(of: pins, on: grid, columns: slot.columns, inEditor: true)
        }
        let grid = BrowserLayoutGrid(width: width + 2 * BrowserLayoutGrid.inset, gap: grid.gap)
        return arrangement(of: pins, on: grid, columns: grid.count, inEditor: true)
    }

    /// How `pins` pinned extensions stand: a cell each, as the line's
    /// buttons are, one line across a bar or a row, down a side as many to a
    /// row as its `columns`, and down a rail one cell under another; as many
    /// of them as the core shows, in the room it keeps, or in the editor
    /// all its room. Where they line up shows only where a row has room to
    /// spare.
    private func arrangement(
        of pins: Int, on grid: BrowserLayoutGrid, columns: Int, inEditor: Bool = false
    ) -> BrowserPinnedExtensionArrangement {
        let unit = BrowserLayoutPlan.unit
        let fit = try? model.browser.core.query(
            FitPinnedExtensions(piece: piece, form: form.layoutForm, columns: columns, lines: lines, pins: pins))
        return BrowserPinnedExtensionArrangement(
            tile: CGSize(width: form.isRail ? unit : grid.column, height: unit),
            spacing: form.isRail ? BrowserLayoutPlan.gutter : grid.gap, wraps: !form.isAcross,
            alignment: Self.aligns(piece, in: form)
                ? BrowserDeviceAppearanceStore.shared.pinnedExtensionAlignment : .leading,
            cells: Int((inEditor ? fit?.room : fit?.cells) ?? 0), shown: fit?.shown, lines: lines,
            lineSpacing: lines > 1 ? BrowserLayoutPlan.barLineSpacing : nil)
    }

    /// Whether `piece` may have more room than its pins take in `form`: down
    /// a side its last row does, and across a bar the room it keeps.
    private static func aligns(_ piece: LayoutPiece, in form: BrowserLayoutPieceForm) -> Bool {
        form == .column || form.isAcross && piece.keepsRoom
    }

    /// Whether an action begun now in `space` may still run: asked at the
    /// press and at a menu's choice, against the Space and profile as they
    /// are now, not the Space model, which follows them.
    private func mayAct(in space: SpaceModel, on page: BrowserPage?) -> () -> Bool {
        let spaceID = space.id
        let profileID = space.profileID
        return { [model, sidebar = context.sidebar] in
            guard let shown = model.browser.shownSpace, shown.id == spaceID, shown.profileID == profileID,
                !sidebar.spaceAccess.isLocked(shown)
            else { return false }
            return page.map { $0 === model.pages.activePage } ?? true
        }
    }

    // MARK: - Actions - Outside a Piece

    /// Whether the piece keeps its whole size, then where the extensions
    /// hold in the room it has to spare: to the middle or to a side.
    @ViewBuilder static func settings(_ editing: BrowserLayoutPieceSettings) -> some View {
        BrowserLayoutSettingsOption(
            title: "Fixed Size", note: "Keeps its whole size in a Space that pins fewer.",
            isOn: Binding(
                get: { editing.piece.keepsRoom },
                set: { editing.session.setKeepsRoom(of: editing.piece, $0) }))
        if let form = editing.form, aligns(editing.piece, in: form) {
            let appearance = editing.appearance
            BrowserLayoutSettingsSection(title: "Alignment") {
                Picker(
                    "Alignment",
                    selection: Binding(
                        get: { appearance.pinnedExtensionAlignment },
                        set: { appearance.pinnedExtensionAlignment = $0 })
                ) {
                    ForEach(PinnedExtensionAlignment.all, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}
