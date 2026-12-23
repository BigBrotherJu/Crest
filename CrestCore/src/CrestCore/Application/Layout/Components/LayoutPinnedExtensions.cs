using CrestCore.Contracts;

namespace CrestCore.Application;

/// The extensions the Space pinned, a cell each, which leave the row with
/// nothing in their place where it runs out of room. A Space with fewer pins
/// than its size holds takes only their cells, unless the piece keeps its
/// room. Every pin past that size shows too, until the person sizes the
/// piece: from then on it takes no more, the rest behind a button in its
/// last cell.
internal sealed class LayoutPinnedExtensions(LayoutPiece piece) : LayoutComponent(piece) {
    #region Actions - Sizing

    protected override bool CountsCells => true;

    #endregion

    #region Actions - Standing Its Pins

    /// How it stands `pins` of them in `form`: down a wide side in rows of
    /// `columns` cells, across a bar in `lines` of its rows, and down a rail
    /// one above another. A Space that pins none takes no room.
    internal LayoutPinnedCells Fit(LayoutForm form, int columns, int lines, int pins) {
        var perUnit = Math.Max(1, form.IsRail ? 1 : form.IsAcross ? lines : columns);
        var room = UnitsHolding(pins, perUnit) * perUnit;
        if (pins <= 0) return new(Shown: 0, Cells: 0, room);
        return new(pins <= room ? pins : room - 1, Piece.KeepsRoom ? room : Math.Min(pins, room), room);
    }

    /// The units it stands at for `pins` of them, `perUnit` to each: its
    /// size, and as many as they fill where that is more and it limits none.
    private int UnitsHolding(int pins, int perUnit) {
        var units = Math.Max(1, Piece.Units);
        return Piece.LimitsPins ? units : Math.Max(units, (pins + perUnit - 1) / perUnit);
    }

    #endregion

    #region Actions - Standing Down a Side

    /// As tall as an editor stands it: down a rail its cells one above the
    /// other, and down a wide side its rows of cells, the columns' gap apart.
    protected override double StandingHeight(bool inRail, int columns, LayoutColumnFacts facts) {
        var units = UnitsHolding(facts.ExtensionPins, inRail ? 1 : Math.Max(1, columns));
        return inRail ? LayoutPieceKind.Span(units) : units * LayoutPieceKind.UnitPoints + (units - 1) * facts.ColumnGap;
    }

    #endregion

    #region Actions - Measuring Across

    /// A cell for each pinned extension, until its size limits them.
    protected override int CellsAcross(int pinCount, int extensionPins) => Piece.LimitsPins ? 0 : extensionPins;

    #endregion

    #region Actions - Reaching Along Its Line

    /// How far `cells` pinned extensions reach as they measure themselves:
    /// nowhere for none; across a bar or a row, over the columns they take
    /// in its lines; down a rail, a cell each.
    public override double Reach(LayoutForm form, LayoutGridFacts grid, int lines, int cells) {
        var taken = Fit(form, columns: 1, lines, cells).Cells;
        if (taken == 0) return 0;
        var rows = Math.Max(1, lines);
        return form.IsAcross ? grid.Span((taken + rows - 1) / rows) : LayoutPieceKind.Span(taken);
    }

    #endregion

    #region Actions - Resizing

    /// Down a wide side, its rows of cells stand the columns' spacing apart.
    protected override LayoutSteps? ColumnSteps(LayoutResizeFacts facts) =>
        facts.Across is { } across ? new(LayoutPieceKind.UnitPoints + across.Gap, across.Gap, 0) : null;

    #endregion
}
