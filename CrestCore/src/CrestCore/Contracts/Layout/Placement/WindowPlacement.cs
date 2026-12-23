namespace CrestCore.Contracts;

#region Types

/// What a window tells the core about itself before the core places its
/// layout: its size, the sidebar's kept width and how it shows, whether it
/// shows its page only, and how far its columns stand apart.
public sealed record WindowFacts(
    double Width, double Height, double SidebarWidth, bool SidebarShown, bool SidebarDocked, bool PageOnly, double ColumnGap);

/// How an open edge of the window stands: its rows as they stand (a bar's
/// one row in two where the window is too narrow for it, the sidebar's
/// without the pieces it gives the top bar), the pieces a top bar holds in
/// the window's corner for the sidebar that leads with them, the pieces the
/// sidebar gives the top bar whenever it hides, whether it hides until the
/// pointer reveals it, and whether it does so for now, with the sidebar or
/// for the page only, whatever its region says.
public sealed record LayoutEdgePlacement(
    LayoutEdge Edge, IReadOnlyList<LayoutRow> Rows, IReadOnlyList<LayoutPiece> Lead, IReadOnlyList<LayoutPiece> Lends, bool Hides,
    bool IsConcealed);

/// How wide a piece of a row stands as the platform measures it: its least,
/// its full, and whether it grows into whatever room the row leaves.
public sealed record LayoutMeasure(Guid ComponentId, double Least, double Full, bool Grows);

/// How wide each of a row's pieces stands across it.
public sealed record LayoutAcrossMeasures(IReadOnlyList<LayoutMeasure> Measures);

/// Where a piece stands along its row: how far from the row's start, how
/// wide, and whether it shows, folded into the row's More menu, or has
/// nothing to show and takes no room.
public sealed record LayoutRowSpot(Guid ComponentId, double X, double Width, bool IsFolded, bool IsHidden);

/// Where a row's pieces stand along it, and where its More menu stands, from
/// the row's start, while anything is folded into it.
public sealed record LayoutRowPlacement(IReadOnlyList<LayoutRowSpot> Spots, double? MoreX);

/// How tall a block down a side stands as the platform measures it: while
/// its side has room, the least it shrinks to where its side runs short,
/// whether it grows into what its side leaves, and its share of that beside
/// the other blocks that grow.
public sealed record LayoutBlockMeasure(double Height, double Least, bool Grows, int Weight);

/// What placing the pieces down a side needs that only the platform knows:
/// the gap its columns stand apart, how far apart a list's tab rows stand,
/// how tall the shown Space's pinned grid stands and the room round it, how
/// tall the widget deck stands, how many pins and pinned extensions the
/// shown Space has, while an editor sizes one, the piece `StretchId` that
/// stands `StretchLength` long, and how many Spaces the window switches
/// between.
public sealed record LayoutColumnFacts(double ColumnGap, double TabRowPitch, double PinnedHeight, double TileInset,
    double WidgetsHeight, int PinCount, int ExtensionPins, Guid? StretchId, double StretchLength, int SpaceCount);

/// An item down a side over the columns it takes: the first of a wide
/// side's columns it stands over, counting from zero, and how many, how
/// tall it stands there, and whether it grows into what its line is given.
public sealed record LayoutColumnPlace(Guid ItemId, int First, int Columns, double Height, bool Grows);

/// Something down a side: a row, or a line of pieces standing side by side,
/// as tall as its tallest, growing where one of them does, no shorter than
/// the least any of them takes, a row's band across a wide side keeping the
/// room round its cells itself, and its share of what the side leaves
/// beside the other blocks that grow.
public sealed record LayoutColumnBlock(IReadOnlyList<LayoutColumnPlace> Places, bool IsRow, double Height, double Least,
    bool Grows, bool IsBand, int Weight);

/// The blocks down a side, in order.
public sealed record LayoutColumnBlocks(IReadOnlyList<LayoutColumnBlock> Blocks);

/// An item of a line down a side: the first of the side's columns it stands
/// over, counting from zero, and how many it takes.
public sealed record LayoutLinePlace(Guid ItemId, int First, int Columns);

/// A line down a side, the share of what the side has left it takes beside
/// the other lines that grow, and whether it is a row's band across a wide
/// side, which keeps the room round its cells itself.
public sealed record LayoutSideLine(IReadOnlyList<LayoutLinePlace> Places, int Weight, bool IsBand);

/// The lines down a side, in order.
public sealed record LayoutSideLines(IReadOnlyList<LayoutSideLine> Lines);

/// The room round the blocks down a side: above the first, between each and
/// the next, and below the last. `ClearsTitle` where the first stands under
/// the empty band of the window's title bar.
public sealed record LayoutSideRoom(double Top, IReadOnlyList<double> Gaps, double Bottom, bool ClearsTitle);

/// How tall each block down a side stands, in order, and what is left of
/// the side that nothing grows into, which stands before the side's foot.
public sealed record LayoutColumnPlacement(IReadOnlyList<double> Heights, double Leftover);

/// How narrow a side may stand: the least a wide side draws at, every
/// row's pieces that never fold in view, and the least a person drags it to,
/// every piece of its widest row on its columns.
public sealed record LayoutSideMeasure(LayoutEdge Edge, double LeastWideWidth, double DragFloor);

/// How narrow a layout's page and sides may stand.
public sealed record LayoutMeasures(double PageFloor, IReadOnlyList<LayoutSideMeasure> Sides) {
    /// The narrowest the page stands between the sides, whatever its bars
    /// hold.
    public const double LeastPageWidth = 320;
}

/// What a layout says of its own pieces whatever window draws it: the side
/// that is the window's sidebar, or none where no side is open, the pieces
/// no row folds away, the bars that always show, whatever their regions say
/// of hiding, and whether the open tabs stand under the shown Space's
/// title, which folds its saved tabs away.
public sealed record LayoutDescription(LayoutEdge? Sidebar, IReadOnlyList<Guid> KeptInView, IReadOnlyList<LayoutEdge> KeptShown,
    bool ShowsSpaceTitle);

/// A run of columns or cells: how many there are, the room between two, and
/// how far one's start stands from the next.
public sealed record LayoutGridFacts(int Count, double Gap, double Pitch) {
    #region Actions - Measuring

    /// How far `columns` of them reach, from the first's start to the last's
    /// end.
    public double Span(int columns) => columns > 0 ? columns * Pitch - Gap : 0;

    #endregion
}

/// What a platform knows of where a piece stands that sizing it needs: how
/// it stands there, whether in a side, how wide it stands, in how many of a
/// bar's rows, the columns of the row it stands across or of the wide side it
/// stands down and the first of those it stands over, the most pins a Space
/// has here, how far one row of the pinned grid stands from the next and the
/// room between, the rows of the open tabs, and how the pinned grid fills
/// its rows.
public sealed record LayoutResizeFacts(
    LayoutForm Form, bool InSide, double Width, int Lines, LayoutGridFacts? Line, LayoutGridFacts? Across,
    int FirstColumn, int MostPins, double PinnedPitch, double PinnedGap, double TabRowPitch, LayoutPinRows PinRows);

/// How a piece sizes where it stands: the units it may take, or none where
/// it draws its own length; how far one unit's start stands from the next
/// along its run and the room between two; the room its plate keeps round
/// them; the fewest and most of a wide side's columns it may take, where it
/// takes some; the earliest and latest of them its leading edge may stand
/// at, its trailing edge kept, where that edge moves; whether its edge
/// follows its grabber, each row it crosses showing as it goes; and how many
/// pins it holds at its size, where it holds the pinned tabs.
public sealed record LayoutResizing(
    LayoutSpan? Span, double Pitch, double Gap, double Margin, int? LeastColumns, int? MostColumns,
    int? EarliestColumn, int? LatestColumn, bool FollowsGrabber, int? PinsHeld);

/// How far one unit's start stands from the next along a piece's run, the
/// room between two, and the room its plate keeps round them.
public sealed record LayoutSteps(double Pitch, double Gap, double Margin);

/// What a platform knows of where a piece draws that sizing it needs: how
/// it stands there, and whether as a button the address field holds; the
/// columns it stands on; whether it takes both rows of a two-row bar;
/// whether the editor draws it; how far its pins reach along a bar, a row or
/// a rail, where it holds the pinned tabs; and the sizes the platform draws
/// a held button, a piece across both rows of a bar, the widget deck down a
/// side, and the open tabs' rows at; and how many Spaces the window
/// switches between.
public sealed record LayoutSizingFacts(
    LayoutForm Form, bool IsHeld, LayoutGridFacts Grid, bool SpansRows, bool InEditor, double? PinReach,
    double HeldWidth, double HeldHeight, double SpanningHeight, double WidgetsHeight, double TabRowPitch, int SpaceCount);

/// How a piece sizes where it draws: the width it stands at, or nothing
/// where its row decides; the width its units reach while its row has room,
/// and the least it narrows to; whether it takes the room its row or its
/// column leaves; and the height it stands at, or the height its units
/// reach while its side has room, and the least it shrinks to.
public sealed record LayoutPieceSizing(
    double? FixedWidth, double? UnitsWidth, double? LeastWidth, bool GrowsAcross, bool GrowsDown, double? FixedHeight,
    double? UnitsHeight, double? LeastHeight);

#endregion

/// How a window's layout stands at its size: each open edge; the component
/// a page's prompts ask from, `SiteRoute`, where any, and the Site Controls
/// it holds at its end to ask from, `AskingSiteControls`, where it is an
/// address field that names none; the window's side the Library's own
/// sidebar slides in from, `LibraryEdge`; the address field that turns into
/// the Library's search while the Library is open, `LibrarySearch`: one
/// standing in the side whose pages slide with the Space; and the button new
/// files pile on, `NewFilesCarrier`.
public sealed record WindowPlacement(
    IReadOnlyList<LayoutEdgePlacement> Edges, Guid? SiteRoute, LayoutHeldButton? AskingSiteControls, LayoutEdge LibraryEdge,
    Guid? LibrarySearch, Guid? NewFilesCarrier);
