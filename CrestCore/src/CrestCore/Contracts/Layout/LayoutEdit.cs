namespace CrestCore.Contracts;

#region Types

/// What an editor knows of the person's pinned tabs that a layout edit
/// needs: how many tiles a row of the grid asks for, and how narrow a tile
/// and its spacing stand, at the person's sizes.
public sealed record LayoutPinRows(int Requested, double MinimumTileWidth, double TileSpacing, double TileInset) {
    #region Actions - Counting

    /// How many pinned tiles a row of the grid holds down a wide side
    /// `sideWidth` wide.
    public int PerRow(double sideWidth) {
        var width = Math.Max(0, sideWidth - 2 * LayoutPieceKind.SideInsetPoints - 2 * TileInset);
        var fitting = Math.Max(1, (int)((width + TileSpacing) / (MinimumTileWidth + TileSpacing)));
        return Math.Max(1, Math.Min(Requested, fitting));
    }

    #endregion
}

/// What a layout edit needs of the device beyond the layout: the gap the
/// person's columns stand apart, their pinned tiles' rows, and how wide the
/// window draws a wide sidebar, which each window keeps for itself.
public sealed record LayoutEditFacts(double ColumnGap, LayoutPinRows PinRows, double? SidebarWidth = null) {
    #region Static Variables

    /// What stands for a person's own sizes where none are known, as a kept
    /// layout is repaired before any window opens.
    internal static LayoutEditFacts Designed { get; } = new(LayoutGrid.DesignedGap, new(Requested: 4, MinimumTileWidth: 48,
        TileSpacing: LayoutGrid.DesignedGap, TileInset: 0));

    #endregion

    #region Actions - Counting

    /// How many columns a side `width` wide holds: one down a rail.
    public int Columns(double width) => LayoutEdge.IsRailWidth(width) ? 1 : LayoutGrid.Across(width, ColumnGap).Count;

    /// How wide a side of its own as wide as `breadth` columns of one
    /// `sideWidth` wide would stand, or `sideWidth` where none are named.
    internal double Reach(int breadth, double sideWidth) =>
        breadth > 0 ? Math.Min(sideWidth, LayoutGrid.Across(sideWidth, ColumnGap).Span(breadth) + 2 * LayoutGrid.Inset) : sideWidth;

    /// How wide `region`, a side of `layout`, stands in the window: a wide
    /// sidebar as the window keeps it, and any other as the layout says.
    internal double Width(LayoutRegion region, DeviceLayout layout) =>
        SidebarWidth is { } width && !region.IsRail && region.Edge == layout.Sidebar?.Edge ? width : region.Extent;

    #endregion
}

/// How a piece stood before it moved: in the layout `Before` the move, with
/// the piece still where it was, whether alone down a side's column, and the
/// cells it held where its size counts them. One new to the layout stood
/// nowhere in it.
internal sealed record LayoutStanding(DeviceLayout Before, bool InSideColumn, int? Cells);

/// Where a piece lands, as it sizes itself there: alone down a side's
/// column or in a row, down a rail, holding `Cells` where its size counts
/// them, beside a side `SideWidth` wide where it lands down one, and whether
/// it `StoodInColumn` before, whose columns its breadth counts.
internal sealed record LayoutLanding(bool InSideColumn, bool InRail, int? Cells, double? SideWidth, bool StoodInColumn);

/// A layout as an edit leaves it, and the first rule it breaks, or none
/// where the device may keep it.
public sealed record LayoutEdited(DeviceLayout Layout, LayoutProblem? Problem);

#endregion

/// One change an editor makes to a layout, by name: the core makes it to the
/// layout it holds and checks the result. Each edit makes its change itself.
[ContractUnion]
public abstract record LayoutEdit {
    #region Abstract Methods

    /// `layout` with this edit made, where `facts` say what the device
    /// knows and `check` finds the first rule a candidate breaks.
    internal abstract DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check);

    #endregion
}

/// `Piece` taken from wherever it stands and put at `Target`, sized as it
/// starts there.
public sealed record MoveLayoutPiece(LayoutPiece Piece, LayoutTarget Target) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Moving(Piece, Target, facts);
}

/// A new piece of `Kind`, identified `Id`, where it first fits: the end of
/// the top bar's last row, the sidebar's first row and column, then every
/// other edge. The layout stays as it was where it fits nowhere.
public sealed record AddLayoutPiece(LayoutPieceKind Kind, Guid Id) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) {
        // No size a place allows, so wherever it lands it starts at that
        // place's standard size.
        var piece = new LayoutPiece(Id, Kind, Units: 0, Grows: false);
        return layout.Places(piece).Select(target => layout.Moving(piece, target, facts))
            .FirstOrDefault(candidate => candidate != layout && check(candidate) is null) ?? layout;
    }
}

/// The piece `Id` taken out of the layout; one the address field holds
/// comes out of the field.
public sealed record RemoveLayoutPiece(Guid Id) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Without(Id, facts);
}

/// The piece `Id` sized where it stands: `Units` along its run, growing
/// into the room its run leaves when `Grows`, and down a wide side over
/// `Breadth` of its columns after `Lead` it leaves empty, a breadth that
/// reaches the side's end taking the width it is left. A piece that stops
/// growing gives up its share of the room; nothing else of it changes.
/// Null `Units` size only how wide it stands. The pinned extensions show
/// every pin until they are given units, and no more than those hold after.
public sealed record SizeLayoutPiece(Guid Id, int? Units, bool Grows, int Breadth, int Lead) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Sizing(Id, Units, Grows, Breadth, Lead, facts);
}

/// The piece `Id` at the size it starts with where it stands, taking the
/// width it is left and an even share of the room.
public sealed record ResetLayoutPieceSize(Guid Id) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.ResettingSize(Id, facts);
}

/// The pieces `Id` and `OtherId`, which grow side by side, splitting the
/// room they grow into as `Share` says, `Id` taking the first part.
public sealed record ShareLayoutRoom(Guid Id, Guid OtherId, LayoutShare Share) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Weighing(Id, Share.Weight).Weighing(OtherId, Share.OtherWeight);
}

/// A new button of `Kind`, identified `Id`, held by the address field
/// `FieldId` at its start when `Leads`, or else at its end, nearest the
/// address, where it keeps its room.
public sealed record HoldLayoutButton(Guid FieldId, LayoutPieceKind Kind, Guid Id, bool Leads) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Moving(new LayoutPiece(Id, Kind, Units: 1, Grows: false), new LayoutFieldTarget(FieldId, Leads, Leads ? int.MaxValue : 0), facts);
}

/// The button `Id` an address field holds standing at the field's start
/// when `Leads`, or else at its end, and floating over the address while
/// the pointer is over the field when `ShowsOnHover`, or else keeping its
/// room. One moved to the field's other end goes nearest the address.
public sealed record SetLayoutHeldButton(Guid Id, bool Leads, bool ShowsOnHover) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.SettingHeld(Id, Leads, ShowsOnHover);
}

/// The open tabs `Id` standing without the shown Space's title over them
/// when `Hides`, or under it again.
public sealed record HideLayoutTitle(Guid Id, bool Hides) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.HidingTitle(Id, Hides);
}

/// The pinned extensions `Id` holding the room of their whole size in every
/// Space that pins any when `Keeps`, or taking only the room the shown
/// Space's pins need.
public sealed record KeepLayoutPieceRoom(Guid Id, bool Keeps) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.KeepingRoom(Id, Keeps);
}

/// The way between Spaces `Id` drawing their icons at `Size`.
public sealed record SizeLayoutIcons(Guid Id, LayoutIconSize Size) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.SizingIcons(Id, Size);
}

/// The edge along `Edge`, closed, opened `Extent` deep: a side as wide as
/// it settles nearest `Extent`, or a bar one row tall, holding nothing yet,
/// as room to drop pieces in.
public sealed record OpenLayoutEdge(LayoutEdge Edge, double Extent) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Opening(Edge, LayoutGrid.SettledSideWidth(Extent, facts.ColumnGap));
}

/// The side along `Edge` as wide as it settles nearest `Extent`: a rail,
/// or a wide side on a whole number of columns at the person's spacing, or
/// closed, where it holds nothing. Turned from a wide side to a rail or
/// back, its pieces keep what they hold.
public sealed record SetLayoutSideWidth(LayoutEdge Edge, double Extent) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.SettingWidth(Edge, LayoutGrid.SettledSideWidth(Extent, facts.ColumnGap), facts);
}

/// The bar along `Edge` `Rows` rows tall, or closed at none: each new last
/// row holding nothing yet, and only rows of nothing or Flexible Spaces
/// going, the last first.
public sealed record SetLayoutBarRows(LayoutEdge Edge, int Rows) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.SettingRows(Edge, Rows);
}

/// The piece `Id` in a two-row bar taking both its rows when `Spans`, or
/// its own row again.
public sealed record SpanLayoutBarRows(Guid Id, bool Spans) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.SpanningRows(Id, Spans);
}

/// The edge along `Edge` hiding until the pointer reaches it, or shown.
public sealed record SetLayoutEdgeAutoHides(LayoutEdge Edge, bool AutoHides) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Revising(Edge, region => region with { AutoHides = AutoHides });
}

/// The edge along `Edge` hiding with the sidebar, or staying when it hides.
public sealed record SetLayoutEdgeHidesWithSidebar(LayoutEdge Edge, bool HidesWithSidebar) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Revising(Edge, region => region with { HidesWithSidebar = HidesWithSidebar });
}

/// The corner `Corner` given to `Owner`; what a corner of its own held goes
/// to whichever of its side and its bar now holds the corner.
public sealed record GiveLayoutCorner(LayoutCorner Corner, LayoutCornerOwner Owner) : LayoutEdit {
    internal override DeviceLayout Applied(DeviceLayout layout, LayoutEditFacts facts, Func<DeviceLayout, LayoutProblem?> check) =>
        layout.Giving(Corner, Owner);
}
