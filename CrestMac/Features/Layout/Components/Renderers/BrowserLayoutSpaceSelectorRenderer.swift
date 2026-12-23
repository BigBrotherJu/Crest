import SwiftUI

/// The shown Space as a field that grows into a list of every Space to pick
/// from.
struct BrowserLayoutSpaceSelectorRenderer: BrowserLayoutComponentRenderer {
    // MARK: - Variables

    let slot: BrowserLayoutComponentSlot

    // MARK: - Actions - Presentation

    var body: some View {
        let context = slot.context
        BrowserLayoutSpaceSelector(
            browser: context.model.browser, space: context.space, form: slot.form,
            presentation: context.spaceSelector, selectSpace: context.sidebar.selectSpace, swipe: context.swipe,
            cellCrest: slot.piece.crestSize(from: BrowserLayoutPlan.railCrest),
            isStill: context.isInEditor || context.isBeside)
    }

    // MARK: - Actions - Outside a Piece

    /// How large the icon draws where the piece shows it alone.
    @ViewBuilder static func settings(_ editing: BrowserLayoutPieceSettings) -> some View {
        if let placement = editing.placement,
            !BrowserLayoutSpaceSelector.showsName(
                in: placement.form, width: placement.frame.width, core: editing.session.core)
        {
            BrowserLayoutIconSizeSetting(editing: editing)
        }
    }

    /// Every Space, switching to the one chosen.
    static func foldedItem(_ folded: BrowserLayoutFoldedPiece) -> BrowserLayoutSpacesMenu {
        BrowserLayoutSpacesMenu(folded: folded)
    }
}
