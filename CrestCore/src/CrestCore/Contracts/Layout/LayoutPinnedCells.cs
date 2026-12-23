namespace CrestCore.Contracts;

/// How the pinned extensions stand on their piece's cells: the first `Shown`
/// of the Space's pins, a cell each, with a button for the rest in the cell
/// after them where the piece takes no more, the `Cells` the piece takes,
/// those it keeps empty included, and the `Room` of its whole size, every
/// cell an editor draws.
public sealed record LayoutPinnedCells(int Shown, int Cells, int Room);
