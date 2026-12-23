using System.Text.Json.Nodes;

using CrestCore.Application;
using CrestCore.Contracts;

using Xunit;

namespace CrestCore.Tests;

/// What an editor's named changes keep, and that a layout kept under other
/// rules survives this build's.
public sealed partial class BrowserContractsTests {
    private static readonly LayoutEditFacts LayoutFacts = new(ColumnGap: LayoutGrid.DesignedGap,
        new LayoutPinRows(Requested: 4, MinimumTileWidth: 48, TileSpacing: 8, TileInset: 0));

    private static LayoutPiece Piece(DeviceLayout layout, LayoutPieceKind kind) => layout.Pieces().Single(piece => piece.Kind == kind);

    /// Changes the layout `app` holds by `edit`, over the one it shows.
    private static DeviceLayout Changed(CrestCore.Application.CrestApp app, DeviceLayout shown, LayoutEdit edit) =>
        Layout(app.Send(new ChangeDeviceLayout(edit, LayoutFacts, shown.Revision)));

    [Fact]
    public void ALayoutKeptUnderOtherRulesIsRepairedAndNeverThrownAway() {
        using var directory = new StorageDirectory();
        DeviceLayout made;
        {
            var (app, _, _) = DeviceApp(directory);
            using var disposal = app;
            var shown = Layout(app.Send(new AdoptDeviceLayout()));
            made = Changed(app, shown, new SetLayoutEdgeAutoHides(LayoutEdge.Leading, AutoHides: true));
        }
        var stored = JsonNode.Parse(StoredLayout(directory))!.AsObject();
        var regions = stored["regions"]!.AsArray();
        // An edge this build added since, a side and a piece at sizes it no
        // longer allows, and a piece every layout must now keep.
        regions.Remove(regions.Single(region => (string?)region!["edge"] == "bottom"));
        var side = regions.Single(region => (string?)region!["edge"] == "leading")!.AsObject();
        side["extent"] = 520;
        var items = side["items"]!.AsArray();
        items.Remove(items.Single(item => (string?)item!["kind"] == "widgets"));
        items.Single(item => (string?)item!["kind"] == "pinnedTabs")!["units"] = 60;
        StoreLayout(directory, stored.ToJsonString());
        {
            var (relaunched, _, _) = DeviceApp(directory);
            using var disposal = relaunched;
            var kept = Layout(relaunched.Send(new AdoptDeviceLayout()));
            Assert.True(kept.IsCustomized);
            Assert.Null(kept.Problem());
            Assert.True(kept.Region(LayoutEdge.Leading).AutoHides);
            Assert.Equal(Piece(made, LayoutPieceKind.OpenTabs).Id, Piece(kept, LayoutPieceKind.OpenTabs).Id);
            Assert.Contains(kept.Pieces(), piece => piece.Kind == LayoutPieceKind.Widgets);
        }
    }

    [Fact]
    public void AnEditorsChangeKeepsEverythingItSetsAndUndoRedoAndTurningTheLayoutRoundTakeItBackWhole() {
        using var directory = new StorageDirectory();
        var (app, _, _) = DeviceApp(directory);
        using var disposal = app;
        var shown = Layout(app.Send(new AdoptDeviceLayout()));
        var pins = Piece(shown, LayoutPieceKind.PinnedTabs);
        // Only the columns left empty before it change.
        var narrowed = Changed(app, shown, new SizeLayoutPiece(pins.Id, pins.Units, pins.Grows, Breadth: 2, Lead: 0));
        // The columns it gives up stay free, and nothing below it moves up.
        Assert.Equal([(pins.Id, 0, 2)], Lines(narrowed).Single(line => line.Any(place => place.Id == pins.Id)));
        var moved = Changed(app, narrowed, new SizeLayoutPiece(pins.Id, pins.Units, pins.Grows, Breadth: 2, Lead: 1));
        Assert.Equal(1, Piece(moved, LayoutPieceKind.PinnedTabs).Lead);

        var undone = Layout(app.Send(new UndoLayoutChange(moved.Revision)));
        Assert.Equal(narrowed.Regions, undone.Regions);
        var redone = Layout(app.Send(new RedoLayoutChange(undone.Revision)));
        Assert.Equal(moved.Regions, redone.Regions);

        var turned = Layout(app.Send(new MirrorDeviceLayout(redone.Revision)));
        Assert.Equal(redone.Region(LayoutEdge.Leading).Items, turned.Region(LayoutEdge.Trailing).Items);
        var back = Layout(app.Send(new UndoLayoutChange(turned.Revision)));
        Assert.Equal(redone.Regions, back.Regions);

        // A place the layout no longer has leaves the piece where it stands.
        var aimed = new MoveLayoutPiece(pins, new LayoutRowTarget(LayoutEdge.Leading, Guid.NewGuid(), 0));
        Assert.Empty(app.Send(new ChangeDeviceLayout(aimed, LayoutFacts, back.Revision)).OfType<DeviceLayoutChanged>());
    }

    /// The items down the leading side of `layout`, each line as the first
    /// column and the columns of each of its pieces.
    private static List<List<(Guid Id, int First, int Columns)>> Lines(DeviceLayout layout) {
        var side = layout.Region(LayoutEdge.Leading);
        return [.. new CrestCore.Application.LayoutSideColumn(side.Items, LayoutFacts.Columns(side.Extent), inRail: false).Lines().Lines
            .Select(line => line.Places.Select(place => (place.ItemId, place.First, place.Columns)).ToList())];
    }

    [Fact]
    public void APieceKeepsItsWidthAndTheColumnItIsPutOnAndMovesNothingOnAnotherLine() {
        using var directory = new StorageDirectory();
        DeviceLayout kept;
        Guid space, selector;
        {
            var (app, _, _) = DeviceApp(directory);
            using var disposal = app;
            var shown = Layout(app.Send(new AdoptDeviceLayout()));
            (space, selector) = (Guid.NewGuid(), Guid.NewGuid());
            var end = shown.Region(LayoutEdge.Leading).Items.Count;
            LayoutPiece New(Guid id, LayoutPieceKind kind) => new(id, kind, Units: 0, Grows: false);
            shown = Changed(app, shown, new MoveLayoutPiece(New(space, LayoutPieceKind.FlexibleSpace), new LayoutColumnTarget(LayoutEdge.Leading, end, 0)));
            shown = Changed(app, shown, new SizeLayoutPiece(space, Units: 1, Grows: true, Breadth: 2, Lead: 0));
            var others = Lines(shown).SkipLast(1).ToList();
            // Beside the room, it takes the columns the room leaves it.
            shown = Changed(app, shown, new MoveLayoutPiece(New(selector, LayoutPieceKind.SpaceSelector),
                new LayoutLineTarget(LayoutEdge.Leading, space, end, Column: 3, Over: 4)));
            Assert.Equal([(space, 0, 2), (selector, 2, 4)], Lines(shown)[^1]);
            // What the room gives up stays empty beside it, and is what it
            // takes back before it pushes anything along.
            shown = Changed(app, shown, new SizeLayoutPiece(space, Units: 1, Grows: true, Breadth: 1, Lead: 0));
            Assert.Equal([(space, 0, 1), (selector, 2, 4)], Lines(shown)[^1]);
            shown = Changed(app, shown, new SizeLayoutPiece(space, Units: 1, Grows: true, Breadth: 3, Lead: 0));
            Assert.Equal([(space, 0, 3), (selector, 3, 3)], Lines(shown)[^1]);
            shown = Changed(app, shown, new SizeLayoutPiece(space, Units: 1, Grows: true, Breadth: 2, Lead: 0));
            Assert.Equal([(space, 0, 2), (selector, 3, 3)], Lines(shown)[^1]);
            shown = Changed(app, shown, new SizeLayoutPiece(selector, Units: 1, Grows: false, Breadth: 0, Lead: 0));
            Assert.Equal([(space, 0, 2), (selector, 2, 4)], Lines(shown)[^1]);
            // Narrowed, then put on a line of its own, it keeps its width
            // and the column it was put on, and the room stays where it was.
            shown = Changed(app, shown, new SizeLayoutPiece(selector, Units: 1, Grows: false, Breadth: 2, Lead: 0));
            shown = Changed(app, shown, new MoveLayoutPiece(Piece(shown, LayoutPieceKind.SpaceSelector),
                new LayoutColumnTarget(LayoutEdge.Leading, end + 1, Column: 2)));
            Assert.Equal([(space, 0, 2)], Lines(shown)[^2]);
            Assert.Equal([(selector, 2, 2)], Lines(shown)[^1]);
            Assert.Equal(others, Lines(shown).SkipLast(2));
            kept = shown;
        }
        {
            var (relaunched, _, _) = DeviceApp(directory);
            using var disposal = relaunched;
            var shown = Layout(relaunched.Send(new AdoptDeviceLayout()));
            Assert.Equal(Lines(kept), Lines(shown));
            // Beside a button the two make a row, and the room stays before it.
            shown = Changed(relaunched, shown, new MoveLayoutPiece(new(Guid.NewGuid(), LayoutPieceKind.History, Units: 0, Grows: false),
                new LayoutLineTarget(LayoutEdge.Leading, space, 0, Column: 4, Over: 4)));
            var row = Assert.Single(shown.Region(LayoutEdge.Leading).Items.OfType<LayoutRow>(), row => row.Pieces().Any(piece => piece.Id == space));
            Assert.Equal([LayoutPieceKind.FlexibleSpace, LayoutPieceKind.History], row.Pieces().Select(piece => piece.Kind));
            Assert.Equal([(selector, 2, 2)], Lines(shown)[^1]);
        }
    }

    [Fact]
    public void AHiddenSpaceTitleIsKeptAndLeavesNoSavedTabOutOfReach() {
        using var directory = new StorageDirectory();
        Guid space;
        var saved = Guid.NewGuid();
        {
            var (app, workspace, spaces) = DeviceApp(directory);
            using var disposal = app;
            space = SpaceId(spaces[0]!);
            app.Send(new OpenTab(workspace, Guid.NewGuid(), space, saved, new TabContent("https://example.com/", View: null, "Example"),
                TabPlacement.Saved, AfterTabId: null, Shows: false, TabOpening.Beside));
            app.Send(new ExpandSavedTabs(workspace, space, IsExpanded: false));
            var shown = Layout(app.Send(new AdoptDeviceLayout()));
            Assert.True(app.Query(new DescribeLayout(shown)).ShowsSpaceTitle);
            var folded = app.Workspace(workspace).Current.KnownSpace(space);
            Assert.Equal(folded.Stops(), folded.Drawn(shown).Stops());
            Changed(app, shown, new HideLayoutTitle(Piece(shown, LayoutPieceKind.OpenTabs).Id, Hides: true));
        }
        {
            var (relaunched, workspace, _) = DeviceApp(directory);
            using var disposal = relaunched;
            var shown = Layout(relaunched.Send(new AdoptDeviceLayout()));
            Assert.False(relaunched.Query(new DescribeLayout(shown)).ShowsSpaceTitle);
            // With no title to unfold them, the folded saved tabs are steps too.
            var folded = relaunched.Workspace(workspace).Current.KnownSpace(space);
            Assert.DoesNotContain(folded.Stops(), row => row.Members.Contains(saved));
            Assert.Contains(folded.Drawn(shown).Stops(), row => row.Members.Contains(saved));
        }
    }

    [Fact]
    public void AWindowGoesBackToAFoldedSavedTabOnlyWhileNoSpaceTitleFoldsIt() {
        var fixture = new BatchSpace();
        var tabs = fixture.Session["spaces"]![0]!["tabs"]!.AsArray();
        // A pinned tab always shows, and would be what the Space falls back to.
        tabs.Remove(tabs.Single(tab => tab!["id"]!["rawValue"]!.GetValue<string>() == SwiftId(fixture.Pinned)["rawValue"]!.GetValue<string>()));
        using var device = new TestDevice(fixture.Session);
        var window = device.Open(fixture.Space, (fixture.Space, fixture.Open));
        var elsewhere = device.Open(fixture.Other, (fixture.Other, fixture.Resident));
        device.Send(new ExpandSavedTabs(device.Workspace, fixture.Space, IsExpanded: false));
        Guid? Closing(Guid closed) {
            foreach (var tab in new[] { fixture.Saved, closed }) {
                device.Send(new ShowTab(window, fixture.Space, tab));
                Load(device, window, fixture.Space, tab);
            }
            device.Send(new CloseTab(device.Workspace, window, fixture.Space, closed));
            return device.Tab(window, fixture.Space);
        }
        Guid? Entered() => device.Shown(elsewhere).Cards.SingleOrDefault(cards => cards.SpaceId == fixture.Space)?.TabIds.Single();

        Assert.Null(Closing(fixture.Last));
        var shown = Layout(device.Send(new AdoptDeviceLayout()));
        void Change(LayoutEdit edit) => shown = Layout(device.Send(new ChangeDeviceLayout(edit, LayoutFacts, shown.Revision)));
        Change(new HideLayoutTitle(Piece(shown, LayoutPieceKind.OpenTabs).Id, Hides: true));
        Assert.Equal(fixture.Saved, Closing(fixture.Open));

        // With no open tab left, the saved one is what the Space falls back
        // to and what another window enters it on, until its title is back.
        device.Send(new ShowTab(window, fixture.Space, fixture.Left));
        device.Send(new ClearCurrentTabs(device.Workspace, window, fixture.Space, Guid.NewGuid(), KeepsShownTab: false));
        Assert.Equal(fixture.Saved, device.Tab(window, fixture.Space));
        Assert.Equal(fixture.Saved, Entered());
        shown = Layout(device.Send(new UndoLayoutChange(shown.Revision)));
        Assert.Null(Entered());
        shown = Layout(device.Send(new RedoLayoutChange(shown.Revision)));
        Assert.Equal(fixture.Saved, Entered());
        device.Send(new ShowSpace(elsewhere, fixture.Space));
        Assert.Equal(fixture.Saved, device.Tab(elsewhere, fixture.Space));
        // What the layout shows is never kept as the Space's own choice.
        Assert.False(device.Authority.Current.KnownSpace(fixture.Space).Settings.IsSavedTabsExpanded);
    }

    [Fact]
    public void ResettingALayoutThatFollowsAnAddressBarOnTopReachesTheDefaultAndUndoGoesBack() {
        using var app = new CrestCore.Application.CrestApp();
        app.Send(new ChooseAddressBarPlacement(AddressBarPlacement.Top));
        var kept = Layout(app.Send(new AdoptDeviceLayout()));
        Assert.False(kept.IsCustomized);
        Assert.NotEmpty(kept.Region(LayoutEdge.Top).Items);
        var reset = Layout(app.Send(new ResetDeviceLayout(kept.Revision)));
        Assert.Empty(reset.Region(LayoutEdge.Top).Items);
        var undone = Layout(app.Send(new UndoLayoutChange(reset.Revision)));
        Assert.Equal(kept.Regions, undone.Regions);
    }

    [Fact]
    public void TodaysLayoutHoldsEveryPinAndACustomizedOneAsManyAsItsPiece() {
        using var directory = new StorageDirectory();
        var (app, _, _) = DeviceApp(directory);
        using var disposal = app;
        var shown = Layout(app.Send(new AdoptDeviceLayout()));
        Assert.Equal(TabPlacement.PinnedCapacity, app.Query(new CountPinsHeld(shown, LayoutFacts)));
        var pins = Piece(shown, LayoutPieceKind.PinnedTabs);
        var customized = Changed(app, shown, new SizeLayoutPiece(pins.Id, Units: 1, Grows: false, pins.Breadth, pins.Lead));
        Assert.Equal(4, app.Query(new CountPinsHeld(customized, LayoutFacts)));
        var growing = Changed(app, customized, new SizeLayoutPiece(pins.Id, Units: 1, Grows: true, pins.Breadth, pins.Lead));
        Assert.Equal(TabPlacement.PinnedCapacity, app.Query(new CountPinsHeld(growing, LayoutFacts)));
    }

    [Fact]
    public void TheSidebarIsTheSideWithTheOpenTabsEvenInOneOfItsRows() {
        using var app = new CrestCore.Application.CrestApp();
        var adopted = Layout(app.Send(new AdoptDeviceLayout()));
        var shown = Layout(app.Send(new ApplyLayoutPreset(LayoutPreset.TopBar, adopted.Revision)));
        Assert.Equal(LayoutEdge.Leading, app.Query(new DescribeLayout(shown)).Sidebar);
        shown = Changed(app, shown, new OpenLayoutEdge(LayoutEdge.Trailing, LayoutEdge.StandardSideWidth));
        shown = Changed(app, shown, new GiveLayoutCorner(LayoutCorner.TopTrailing, LayoutCornerOwner.Own));
        shown = Changed(app, shown, new MoveLayoutPiece(Piece(shown, LayoutPieceKind.OpenTabs), new LayoutCornerTarget(LayoutCorner.TopTrailing, 0)));
        // The side takes back its corner, and the open tabs in it as a row.
        shown = Changed(app, shown, new GiveLayoutCorner(LayoutCorner.TopTrailing, LayoutCornerOwner.Side));
        var sidebar = app.Query(new DescribeLayout(shown)).Sidebar;
        Assert.Equal(LayoutEdge.Trailing, sidebar);
        // A window that hides its sidebar hides that side and no other.
        var hidden = app.Query(new PlaceWindow(shown, new WindowFacts(1280, 800, LayoutEdge.StandardSideWidth,
            SidebarShown: false, SidebarDocked: true, PageOnly: false, LayoutGrid.DesignedGap)));
        Assert.Equal([sidebar!], hidden.Edges.Where(edge => edge.Edge.IsSide && edge.IsConcealed).Select(edge => edge.Edge));
    }

    [Fact]
    public void ANarrowingRowFoldsItsPiecesInTheirOrderAndNeverOneTheLayoutKeepsInView() {
        using var app = new CrestCore.Application.CrestApp();
        var adopted = Layout(app.Send(new AdoptDeviceLayout()));
        var shown = Layout(app.Send(new ApplyLayoutPreset(LayoutPreset.TabStrip, adopted.Revision)));
        var row = (LayoutRow)shown.Region(LayoutEdge.Top).Items[0];
        var kept = app.Query(new DescribeLayout(shown)).KeptInView;
        var measures = row.Pieces().Select(piece => new LayoutMeasure(piece.Id, 40, 40, Grows: false)).ToList();
        List<LayoutPieceKind> folded = [];
        for (var width = 400; width >= 40; width -= 20) {
            var spots = app.Query(new PlaceRow(row, width, 0, Folds: true, 40, kept, measures, KeepsInReach: false)).Spots;
            var gone = spots.Where(spot => spot.IsFolded).Select(spot => row.Pieces().Single(piece => piece.Id == spot.ComponentId).Kind);
            folded.AddRange(gone.Except(folded).OrderBy(kind => kind.FoldPriority).ToList());
        }
        Assert.Equal([LayoutPieceKind.Library, LayoutPieceKind.Reload, LayoutPieceKind.SpaceSwitcher, LayoutPieceKind.PinnedExtensions,
            LayoutPieceKind.Forward, LayoutPieceKind.Back], folded);
    }

    [Fact]
    public void PinnedExtensionsShowEveryPinUntilSizedAndThenLeaveNoneOutOfReach() {
        using var directory = new StorageDirectory();
        LayoutPiece Pins(int? sized = null) {
            var (app, _, _) = DeviceApp(directory);
            using var disposal = app;
            var shown = Layout(app.Send(new AdoptDeviceLayout()));
            var pins = Piece(shown, LayoutPieceKind.PinnedExtensions);
            if (sized is { } units) shown = Changed(app, shown, new SizeLayoutPiece(pins.Id, units, Grows: false, pins.Breadth, pins.Lead));
            return Piece(shown, LayoutPieceKind.PinnedExtensions);
        }
        static LayoutPinnedCells Down(LayoutPiece piece, int pins) =>
            new LayoutPinnedExtensions(piece).Fit(LayoutForm.Column, columns: 4, lines: 1, pins);

        // As every layout stands before anyone sizes them, an earlier build's among them.
        var unsized = Pins();
        Assert.Equal(new(Shown: 3, Cells: 3, Room: 4), Down(unsized, 3));
        Assert.Equal(new(Shown: 9, Cells: 9, Room: 12), Down(unsized, 9));

        Pins(sized: 1);
        var sized = Pins();
        Assert.Equal(new(Shown: 4, Cells: 4, Room: 4), Down(sized, 4));
        // The last cell holds the rest.
        Assert.Equal(new(Shown: 3, Cells: 4, Room: 4), Down(sized, 9));
        Assert.Equal(new(Shown: 0, Cells: 1, Room: 1),
            new LayoutPinnedExtensions(sized).Fit(LayoutForm.Rail, columns: 1, lines: 1, pins: 2));
        // One that keeps its room does in every Space that pins any.
        Assert.Equal(new(Shown: 1, Cells: 4, Room: 4), Down(sized with { KeepsRoom = true }, 1));
        Assert.Equal(0, Down(sized with { KeepsRoom = true }, 0).Cells);
    }

    [Fact]
    public void AWiderPieceLimitsNoPinsAndOneAtItsStartingSizeStopsLimitingThem() {
        using var directory = new StorageDirectory();
        DeviceLayout made;
        {
            var (app, _, _) = DeviceApp(directory);
            using var disposal = app;
            var shown = Layout(app.Send(new AdoptDeviceLayout()));
            var pins = Piece(shown, LayoutPieceKind.PinnedExtensions).Id;
            shown = Changed(app, shown, new SizeLayoutPiece(pins, Units: null, Grows: false, Breadth: 3, Lead: 0));
            Assert.False(Piece(shown, LayoutPieceKind.PinnedExtensions).LimitsPins);
            shown = Changed(app, shown, new SizeLayoutPiece(pins, Units: 2, Grows: false, Breadth: 3, Lead: 0));
            Assert.True(Piece(shown, LayoutPieceKind.PinnedExtensions).LimitsPins);
            shown = Changed(app, shown, new ResetLayoutPieceSize(pins));
            Assert.False(Piece(shown, LayoutPieceKind.PinnedExtensions).LimitsPins);

            shown = Changed(app, shown, new KeepLayoutPieceRoom(pins, Keeps: true));
            made = Changed(app, shown, new SizeLayoutIcons(Piece(shown, LayoutPieceKind.SpaceSwitcher).Id, LayoutIconSize.Large));
        }
        var (relaunched, _, _) = DeviceApp(directory);
        using var closing = relaunched;
        var kept = Layout(relaunched.Send(new AdoptDeviceLayout()));
        Assert.Equal(made, kept);
        Assert.True(Piece(kept, LayoutPieceKind.PinnedExtensions).KeepsRoom);
        Assert.Equal(LayoutIconSize.Large, Piece(kept, LayoutPieceKind.SpaceSwitcher).IconSize);
    }
}
