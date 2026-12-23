import SwiftUI

/// Lays a Space's pinned extension tiles out by slot, as the pinned tab grid
/// lays out its tiles: in the sidebar's strip one row of small tiles, in a
/// layout piece a button's cell each, in rows. While a tile is carried, the
/// others close up around a gap where it would land. The carried tile keeps
/// its own slot out of sight rather than leaving the view tree, which would
/// end its drag.
struct BrowserPinnedExtensionSlotLayout: Layout {
    // MARK: - Types

    enum Slot: Equatable {
        case tile(String)
        case gap
    }

    // MARK: - Variables

    /// The tiles, in the order their views come.
    let ids: [String]
    var arrangement = BrowserPinnedExtensionArrangement.strip
    /// The carried tile, which takes no slot of its own.
    var liftedID: String?
    /// The slot the gap holds open for the carried tile.
    var gapIndex = 0
    /// Whether the button for the pins past the last tile stands in the slot
    /// after it.
    var overflows = false

    /// How many slots the row takes: its tiles', and the button's.
    private var count: Int { ids.count + (overflows ? 1 : 0) }

    /// The row's slots: every tile but the carried one, and the gap it would
    /// land in.
    var slots: [Slot] {
        guard let liftedID, ids.contains(liftedID) else { return ids.map(Slot.tile) }
        var slots = ids.filter { $0 != liftedID }.map(Slot.tile)
        slots.insert(.gap, at: min(max(gapIndex, 0), slots.count))
        return slots
    }

    // MARK: - Actions - Geometry

    /// The frame of the slot at `index` in room `width` wide whose first
    /// slot starts at `origin`.
    func frame(ofSlot index: Int, width: CGFloat, from origin: CGPoint) -> CGRect {
        arrangement.frame(ofSlot: index, count: count, width: width, from: origin)
    }

    /// The slot a tile whose top leading corner is at `corner` lands in, in
    /// room `width` wide whose first slot starts at `origin`.
    func slot(at corner: CGPoint, width: CGFloat, from origin: CGPoint) -> Int {
        arrangement.slot(at: corner, among: ids.count, of: count, width: width, from: origin)
    }

    // MARK: - Actions - Layout

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = arrangement.size(of: count, width: proposal.width.flatMap { $0.isFinite ? $0 : nil })
        // The strip keeps its row of tiles' room even with none in it.
        return arrangement.isOnCells
            ? size : CGSize(width: size.width, height: arrangement.tile.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let slots = slots
        let tile = ProposedViewSize(arrangement.tile)
        // The button for the rest comes after the tiles, and keeps its slot.
        for (index, subview) in subviews.enumerated() where index < count {
            let slot = ids.indices.contains(index) ? slots.firstIndex(of: .tile(ids[index])) ?? index : index
            subview.place(
                at: frame(ofSlot: slot, width: bounds.width, from: bounds.origin).origin, anchor: .topLeading,
                proposal: tile)
        }
    }
}
