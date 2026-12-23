import SwiftUI

/// The pinned extension actions that do not fit a Quick Window's toolbar or
/// a layout piece's cells, behind one button that opens them as the same
/// buttons: in a column from a toolbar, and in short rows from a cell.
struct BrowserPinnedExtensionOverflowButton: View {
    // MARK: - Static Variables

    private nonisolated static let spacing: CGFloat = 2
    /// How many buttons stand in a row opened from a layout's cell.
    private static let across = 4

    // MARK: - Variables

    let actions: [BrowserExtensionActionPresentation]
    let prepare: (BrowserExtensionActionPresentation) -> Void
    /// Moves a chosen action out to the toolbar to run there, answering
    /// whether it could.
    let choose: (BrowserExtensionActionPresentation) -> Bool
    let perform: (BrowserExtensionActionPresentation, BrowserExtensionPopupAnchor?) -> Void
    /// Shows an action's menu, as its button in the toolbar does.
    var presentMenu: (BrowserExtensionActionPresentation, BrowserExtensionPopupAnchor?) -> Void = { _, _ in }

    /// The layout's cell the button fills, or nil in a toolbar.
    var cell: CGSize?

    @State private var isPresented = false
    /// Where a cell's button stands, which its buttons open away from.
    @State private var opening = BrowserLayoutAnchor()
    @State private var popupAnchor: BrowserExtensionPopupAnchor?

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "chevron.forward.2")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(CrestChromeButtonStyle(controlSize: cell))
        .background { BrowserExtensionPopupAnchorReader(popupAnchor: $popupAnchor) }
        .background { sites }
        .accessibilityLabel("More Pinned Extensions")
        .help("More Pinned Extensions")
        .crestPopover(isPresented: $isPresented, arrowEdge: cell == nil ? .bottom : opening.openingEdge) {
            overflowContent
        }
    }

    /// Stands the button for each action behind it, so a popup its keyboard
    /// shortcut opens comes out of a layout's cell as a click's does.
    @ViewBuilder private var sites: some View {
        if cell != nil {
            BrowserLayoutAnchorHost(anchor: opening)
            ForEach(actions, id: \.id) { action in
                BrowserExtensionPopupAnchorReader(popupAnchor: .constant(nil), site: .tile(action.id))
            }
        }
    }

    private var overflowContent: some View {
        let buttons = actions.map { action in
            (
                id: action.id,
                view: BrowserPinnedExtensionActionButton(
                    action: action,
                    perform: { _ in run(action) },
                    prepare: { prepare(action) },
                    presentMenu: { _ in showMenu(of: action) }
                )
            )
        }
        let across = cell == nil ? 1 : Self.across
        let rows = stride(from: 0, to: buttons.count, by: across).map { start in
            (id: start, buttons: Array(buttons[start..<min(start + across, buttons.count)]))
        }
        return VStack(alignment: .leading, spacing: Self.spacing) {
            ForEach(rows, id: \.id) { @Sendable row in
                HStack(spacing: Self.spacing) {
                    ForEach(row.buttons, id: \.id) { @Sendable button in
                        button.view
                    }
                }
            }
        }
        .padding(CrestSpacing.small)
    }

    // MARK: - Actions - Extensions

    /// Closes the overflow and runs `action` from the toolbar, or from this
    /// button when the toolbar has no place for it: a popup anchored inside
    /// the overflow would close with it.
    private func run(_ action: BrowserExtensionActionPresentation) {
        isPresented = false
        guard !choose(action) else { return }
        let anchor = popupAnchor
        DispatchQueue.main.async { perform(action, anchor) }
    }

    /// Closes the overflow and shows `action`'s menu from this button, which
    /// stays on screen, as a popup run from here does.
    private func showMenu(of action: BrowserExtensionActionPresentation) {
        isPresented = false
        let anchor = popupAnchor
        DispatchQueue.main.async { presentMenu(action, anchor) }
    }
}
