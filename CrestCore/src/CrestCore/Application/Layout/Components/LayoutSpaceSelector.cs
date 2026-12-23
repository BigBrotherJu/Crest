using CrestCore.Contracts;

namespace CrestCore.Application;

/// The shown Space as a field that grows into a list of every Space, or a
/// crest in a cell down a rail.
///
/// The field shows the Space's name beside its crest from three columns
/// wide. It opens a list of every Space (`LayoutSpacesList`).
internal sealed class LayoutSpaceSelector(LayoutPiece piece) : LayoutComponent(piece) {
    #region Static Variables

    /// How many columns wide the field stands before it shows the Space's
    /// name beside its crest.
    private const int NamedColumns = 3;

    #endregion

    #region Variables

    public override bool DrawsSpaceIcons => true;

    #endregion

    #region Actions - Showing the Space

    /// Whether the field shows the Space's name beside its crest, standing
    /// `width` wide in `form`: from three columns, and never down a rail.
    internal static bool ShowsName(LayoutForm form, double width) =>
        !form.IsRail && width >= LayoutPieceKind.Span(NamedColumns);

    #endregion
}
