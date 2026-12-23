import SwiftUI

/// Every Space, to switch to in one click: their crests in a well across a
/// bar or a row, and down a rail one above the other, as the core's Space
/// Switcher stands them.
struct BrowserLayoutSpaceSwitcherRenderer: BrowserLayoutComponentRenderer {
    // MARK: - Variables

    let slot: BrowserLayoutComponentSlot

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var model: BrowserRootModel { slot.context.model }
    private var context: BrowserLayoutPieceContext { slot.context }

    // MARK: - Actions - Presentation

    var body: some View {
        if slot.form.isRail {
            spaceColumn
        } else {
            spaceStrip
        }
    }

    /// A rail's Space switcher: each Space's crest in a rail's cell, one
    /// above the other, as many as the core's column shows, the rest a
    /// scroll away with the ends fading, the shown Space kept in view. One
    /// plate travels from the Space that was shown to the new one, straight
    /// there however far.
    private var spaceColumn: some View {
        let spaces = context.sidebar.availableSpaces
        let column = column(of: spaces.count)
        let cell = CGSize(width: column.cell, height: column.cell)
        let spacing = CGFloat(column.spacing)
        let height = CGFloat(column.height)
        let fade = CGFloat(column.fade) / max(1, height)
        let selected = spaces.firstIndex { $0.id == model.browser.selectedSpaceID }
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: spacing) {
                    ForEach(spaces) { space in
                        Button {
                            context.sidebar.selectSpace(space.id)
                        } label: {
                            BrowserSpaceIdentityLabel(
                                space: space, iconSize: slot.piece.crestSize(from: BrowserLayoutPlan.railCrest)
                            )
                            .labelStyle(.iconOnly)
                        }
                        .buttonStyle(CrestChromeButtonStyle(controlSize: cell))
                        .help(Text(verbatim: space.settings.name))
                        .accessibilityAddTraits(space.id == model.browser.selectedSpaceID ? .isSelected : [])
                        .id(space.id)
                    }
                }
                .background(alignment: .top) {
                    if let selected {
                        Color.clear
                            .frame(width: cell.width, height: cell.height)
                            .crestHoverSurface(isSelected: true)
                            .offset(y: CGFloat(selected) * (cell.height + spacing))
                            .animation(CrestMotion.selectionGlide.unlessReducingMotion(reduceMotion), value: selected)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: height)
            .mask {
                if spaces.count > column.shown {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0), .init(color: .black, location: fade),
                            .init(color: .black, location: 1 - fade), .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                } else {
                    Color.black
                }
            }
            .onAppear { proxy.scrollTo(model.browser.selectedSpaceID) }
            .onChange(of: model.browser.selectedSpaceID) { _, selected in
                withAnimation(CrestMotion.navigation.unlessReducingMotion(reduceMotion)) {
                    proxy.scrollTo(selected)
                }
            }
        }
    }

    private var spaceStrip: some View {
        let metrics = context.sidebar.capabilities.spacePickerMetrics
        let scale = slot.piece.crestSize(from: metrics.iconSize) / metrics.iconSize
        return BrowserLayoutSpaceWell(
            browser: model.browser, metrics: metrics.scaled(by: scale),
            selectSpace: context.sidebar.selectSpace, piece: slot.piece, form: slot.form.layoutForm
        )
        .modifier(SpacePagerColorScheme(spaces: context.sidebar.availableSpaces, shown: model.browser.shownSpace))
    }

    /// How the core's Space Switcher stands `count` Spaces down a rail, or
    /// none where the core can't say.
    private func column(of count: Int) -> LayoutSpaceColumn {
        (try? model.browser.core.query(MeasureSpaceColumn(spaces: count)))
            ?? LayoutSpaceColumn(shown: 0, cell: 0, spacing: 0, height: 0, fade: 0)
    }

    // MARK: - Actions - Outside a Piece

    /// How the switcher shows its Spaces, and whether it fits them to its
    /// well or keeps the size the person sets.
    static func settings(_ editing: BrowserLayoutPieceSettings) -> BrowserLayoutSpaceSwitcherSettings {
        BrowserLayoutSpaceSwitcherSettings(editing: editing)
    }

    /// Every Space, switching to the one chosen.
    static func foldedItem(_ folded: BrowserLayoutFoldedPiece) -> BrowserLayoutSpacesMenu {
        BrowserLayoutSpacesMenu(folded: folded)
    }
}
