import SwiftUI

/// The room the editor draws the pinned extensions in: every cell the core
/// gives their piece, those the shown Space's pins leave empty included. A
/// line across a bar, rows down a side as wide as it is given, and one cell
/// under another down a rail, as the window stands them.
struct BrowserLayoutExtensionRoom: Layout {
    // MARK: - Variables

    /// How the pins stand in room as wide as given, all its cells kept.
    let arrangement: (CGFloat?) -> BrowserPinnedExtensionArrangement

    // MARK: - Actions - Layout

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let arrangement = arrangement(proposal.width)
        return arrangement.size(of: arrangement.cells, width: proposal.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}
