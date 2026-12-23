import CoreGraphics

/// How pinned extension tiles stand: a size each, the room between two,
/// whether they run in one line or wrap at the room's width, and where a row
/// stands in the room it has. The sidebar's own strip runs small tiles in one
/// line from its start; a layout piece gives each a button's cell, one line
/// across a bar and as many to a row as its columns down a side, shows as
/// many as its size takes with the rest behind a button in the cell after
/// them, and lines its rows up where the person chose.
struct BrowserPinnedExtensionArrangement: Equatable {
    // MARK: - Static Variables

    /// A Quick Window's toolbar: 24 pt tiles 6 apart in one line from the
    /// start.
    static let strip = BrowserPinnedExtensionArrangement(
        tile: CGSize(width: 24, height: 24), spacing: 6, wraps: false, alignment: .leading)

    // MARK: - Variables

    let tile: CGSize
    /// The room between two tiles, across and down.
    let spacing: CGFloat
    /// Whether the tiles wrap at the room's width, a row of as many as fit,
    /// rather than running on in one line.
    let wraps: Bool
    let alignment: PinnedExtensionAlignment
    /// How many cells' room the tiles keep while there are any: the piece's
    /// whole size where it keeps it, or else none past the tiles' own.
    var cells = 0
    /// The most tiles that show, the rest behind a button in the cell after
    /// them; nil where every tile does.
    var shown: Int?
    /// How many rows a line that doesn't wrap stands in: both of a bar's
    /// where the piece takes them, the tiles filling the first before the
    /// next.
    var lines = 1
    /// The room between two rows where it isn't the room between two
    /// tiles: a bar's, between its rows' cells.
    var lineSpacing: CGFloat?

    /// Whether the tiles stand on a layout's cells, as its buttons do.
    var isOnCells: Bool { self != .strip }

    // MARK: - Actions - Geometry

    /// How many tiles a row of `count` holds in room `width` wide: a line's
    /// room, or as many of its rows as the most of them need.
    func columns(for count: Int, width: CGFloat?) -> Int {
        guard wraps, let width else { return max(1, (max(cells, count) + lines - 1) / lines) }
        return max(1, Int(((width + spacing) / (tile.width + spacing)).rounded(.down) + 0.001))
    }

    /// The room `count` tiles take in room `width` wide: none for none, else
    /// the room their line keeps, every row of it, or as many rows as they
    /// fill.
    func size(of count: Int, width: CGFloat?) -> CGSize {
        guard count > 0 else { return .zero }
        let kept = max(cells, count)
        let columns = columns(for: count, width: width)
        let rows = wraps ? (kept + columns - 1) / columns : lines
        let across = span(wraps ? min(kept, columns) : columns, of: tile.width)
        return CGSize(
            width: wraps ? max(width ?? across, across) : across,
            height: CGFloat(rows) * tile.height + CGFloat(max(0, rows - 1)) * rowSpacing)
    }

    /// The frame of the slot at `index` among `count`, in room `width` wide
    /// whose first slot stands at `origin`: each row where the alignment
    /// puts it in the room.
    func frame(ofSlot index: Int, count: Int, width: CGFloat, from origin: CGPoint) -> CGRect {
        let columns = columns(for: count, width: width)
        let row = index / columns
        let inRow = max(1, min(columns, count - row * columns))
        let spare = max(0, width - span(inRow, of: tile.width))
        return CGRect(
            x: origin.x + (spare * CGFloat(alignment.fraction)).rounded() + CGFloat(index % columns)
                * (tile.width + spacing),
            y: origin.y + CGFloat(row) * (tile.height + rowSpacing), width: tile.width, height: tile.height)
    }

    /// The slot among the first `tiles` of `count` that a tile whose top
    /// leading corner is at `corner` lands in: the one whose own corner is
    /// nearest.
    func slot(at corner: CGPoint, among tiles: Int, of count: Int, width: CGFloat, from origin: CGPoint) -> Int {
        guard tiles > 0 else { return 0 }
        func distance(to slot: Int) -> CGFloat {
            let other = frame(ofSlot: slot, count: count, width: width, from: origin).origin
            return hypot(corner.x - other.x, corner.y - other.y)
        }
        return (0..<tiles).min { distance(to: $0) < distance(to: $1) } ?? 0
    }

    private func span(_ tiles: Int, of length: CGFloat) -> CGFloat {
        CGFloat(tiles) * length + CGFloat(max(0, tiles - 1)) * spacing
    }

    /// The room between two rows of tiles.
    private var rowSpacing: CGFloat { lineSpacing ?? spacing }
}
