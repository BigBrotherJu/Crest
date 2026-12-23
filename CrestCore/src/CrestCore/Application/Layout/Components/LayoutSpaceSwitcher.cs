using CrestCore.Contracts;

namespace CrestCore.Application;

/// Every Space, to switch to in one click: in a well across a bar or a row,
/// as tall as a row's fields, and down a rail one above the other. Down a
/// wide side its Spaces wrap into as many rows as it takes, the rows sharing
/// the well's padding between them.
internal sealed class LayoutSpaceSwitcher(LayoutPiece piece) : LayoutComponent(piece) {
    #region Static Variables

    /// The room inside the well round its Spaces, which its rows share.
    private const double WellPadding = 3;

    /// The most Spaces a rail's switcher shows before the rest scroll, the
    /// room between two, and how far its ends fade while it scrolls.
    private const int RailSpacesShown = 6;
    private const double RailSpacing = 4;
    private const double RailFade = 16;

    #endregion

    #region Variables

    public override bool DrawsSpaceIcons => true;

    #endregion

    #region Actions - Standing Down a Side

    /// Down a rail, as tall as its column of `facts`' Spaces; down a wide
    /// side, as tall as its well.
    protected override double StandingHeight(bool inRail, int columns, LayoutColumnFacts facts) =>
        inRail ? Column(facts.SpaceCount).Height : WellHeight(facts.SpaceCount);

    /// Down a rail it keeps its column's height.
    public override double LeastColumnHeight(double height, bool inRail, double tabRowPitch) =>
        inRail ? height : base.LeastColumnHeight(height, inRail, tabRowPitch);

    /// Down a wide side, as tall as its well, wherever its side stands it.
    protected override double? FixedHeight(LayoutSizingFacts facts) =>
        facts.Form == LayoutForm.Column && !facts.IsHeld && !facts.SpansRows ? WellHeight(facts.SpaceCount) : base.FixedHeight(facts);

    /// Down a rail, as tall as its column; down a wide side, as its well.
    protected override double UnitsHeight(LayoutSizingFacts facts) {
        if (facts.Form.IsRail) return Column(facts.SpaceCount).Height;
        return facts.Form == LayoutForm.Column ? WellHeight(facts.SpaceCount) : base.UnitsHeight(facts);
    }

    #endregion

    #region Actions - Resizing

    /// Down a wide side, its rows, from its side's fewest to its most.
    protected override LayoutSpan? FormSpan(LayoutResizeFacts facts) =>
        facts.Form == LayoutForm.Column ? Kind.Side : base.FormSpan(facts);

    /// Down a wide side its grabber snaps to its well's rows.
    protected override LayoutSteps? ColumnSteps(LayoutResizeFacts facts) =>
        new(LayoutPieceKind.FieldPoints - WellPadding, 0, WellPadding);

    #endregion

    #region Actions - Standing Its Spaces

    /// How a rail's switcher stands `spaces` Spaces: each in a rail's cell,
    /// `RailSpacing` apart, as many as `RailSpacesShown` before the rest
    /// scroll.
    internal static LayoutSpaceColumn Column(int spaces) {
        var shown = Math.Clamp(spaces, 1, RailSpacesShown);
        return new(shown, LayoutPieceKind.UnitPoints, RailSpacing,
            (shown * (LayoutPieceKind.UnitPoints + RailSpacing)) - RailSpacing, RailFade);
    }

    /// How its well in `form` stands `spaces` Spaces `width` wide as `facts`
    /// draw them: in its rows down a wide side and one across a bar or a
    /// row, no more rows than Spaces, each row its share; at the largest
    /// scale its sizing offers at which a row's Spaces lie side by side
    /// across the well, or where none does, the largest of the narrowest,
    /// its track scrolling.
    internal LayoutSpaceWellFit Fit(LayoutForm form, int spaces, double width, LayoutSpaceWellFacts facts) {
        var rows = Rows(form, spaces);
        var perRow = Math.Max(1, (spaces + rows - 1) / rows);
        var widths = facts.Sizing.Scales(facts.ChosenScale)
            .Select(scale => (Scale: scale, Width: TrackWidth(perRow, scale, facts))).ToList();
        var fitting = widths.Where(each => each.Width <= width).ToList();
        var scale = (fitting.Count > 0 ? fitting[0] : widths.MinBy(each => each.Width)).Scale;
        return new(rows, perRow, scale, facts.Sizing.LargestScale(facts.ChosenScale));
    }

    /// The rows its well stands `spaces` Spaces in, in `form`: its own down
    /// a wide side and one anywhere else, no more than there are Spaces.
    private int Rows(LayoutForm form, int spaces) =>
        Math.Min(form == LayoutForm.Column ? Math.Max(1, Piece.Units) : 1, Math.Max(1, spaces));

    /// How tall its well stands down a wide side with its rows for `spaces`
    /// Spaces: a field's height for the first, and a field's less the
    /// padding for each after it.
    private double WellHeight(int spaces) =>
        (Rows(LayoutForm.Column, spaces) * (LayoutPieceKind.FieldPoints - WellPadding)) + WellPadding;

    /// How wide its track stands with `perRow` Spaces side by side, drawn
    /// `scale` times their usual size as `facts` draw them, each segment
    /// narrowed to an even number of points so the crests centre on the
    /// same point as the controls beside them.
    private static double TrackWidth(int perRow, double scale, LayoutSpaceWellFacts facts) =>
        (2 * facts.TrackPadding) + (perRow * 2 * Math.Round(facts.SegmentWidth * scale / 2, MidpointRounding.AwayFromZero));

    #endregion
}
