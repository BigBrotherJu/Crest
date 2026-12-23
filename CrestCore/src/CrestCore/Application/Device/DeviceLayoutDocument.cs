using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

using CrestCore.Contracts;

namespace CrestCore.Application;

#region Types

/// What the device store held for each layout item when the device read it,
/// by identity: `Kept`, every item this build does not know, and `Records`,
/// every row and piece it does, as stored, with whatever a later build added
/// to them. The device holds both while it runs, so an item a save left out
/// and a later save gives back is written as it was.
internal sealed record DeviceLayoutItems(IReadOnlyDictionary<Guid, string> Kept, IReadOnlyDictionary<Guid, string> Records) {
    public static DeviceLayoutItems None { get; } = new(new Dictionary<Guid, string>(), new Dictionary<Guid, string>());
}

/// The layout the device store holds, as this build reads it, and its items.
internal sealed record StoredDeviceLayout(DeviceLayout? Layout, DeviceLayoutItems Items) {
    public static StoredDeviceLayout None { get; } = new(null, DeviceLayoutItems.None);
}

#endregion

/// This device's layout as the device store keeps it: one JSON document that
/// names every edge and piece kind by its name.
///
/// The document is read once, inside one guard: nothing in it can throw out
/// of reading. Its schema is read first, and a document of a later shape is
/// read no further than its schema and revision, as read-only, and never
/// written over. A document that breaks this shape anywhere, or that repeats
/// an edge or an identity, is damaged: it reads as no layout, and the next
/// save keeps its bytes under `replaced`. A customized layout that breaks
/// this build's rules, as one another build made may, is repaired instead.
///
/// An item whose kind this build does not know is read as a kept item. Each
/// stored edge, row and piece a save keeps holds what a later build added to
/// it, and so does one a save left out and a later one gives back. An edge
/// this build does not know stays as the store held it. A layout that follows
/// today's settings leaves the stored edges alone, so a reset can be taken
/// back. A corner a layout gives away from its side is kept the same way,
/// under `corners`.
internal static class DeviceLayoutDocument {
    #region Static Variables

    private const string SchemaKey = "schema";
    private const string RevisionKey = "revision";
    private const string CustomizedKey = "customized";
    private const string RegionsKey = "regions";
    private const string EdgeKey = "edge";
    private const string ExtentKey = "extent";
    private const string AutoHidesKey = "autoHides";
    private const string HidesWithSidebarKey = "hidesWithSidebar";
    private const string ItemsKey = "items";
    private const string IdKey = "id";
    private const string KindKey = "kind";
    private const string UnitsKey = "units";
    private const string GrowsKey = "grows";
    private const string BreadthKey = "breadth";
    private const string LeadKey = "lead";
    private const string StartsLineKey = "startsLine";
    private const string HidesTitleKey = "hidesTitle";
    private const string KeepsRoomKey = "keepsRoom";
    private const string LimitsPinsKey = "limitsPins";
    private const string IconSizeKey = "iconSize";
    private const string WeightKey = "weight";
    private const string RowKey = "row";
    private const string ReplacedKey = "replaced";
    private const string CornersKey = "corners";
    private const string CornerKey = "corner";
    private const string OwnerKey = "owner";
    private const string HoldsKey = "holds";
    private const string LeadsKey = "leads";
    private const string OnHoverKey = "onHover";

    /// The deepest a document of this build's shape may nest.
    private const int MaximumDepth = 512;

    /// The deepest one stored item may nest within itself: what is left of
    /// `MaximumDepth` once the item stands in a row, the deepest place this
    /// build moves an item to, so no move takes the document past what it
    /// reads.
    private const int MaximumItemDepth = MaximumDepth - 8;

    #endregion

    #region Actions - Reading

    /// The layout `document` holds and its items, or none when there is no
    /// document or it is damaged.
    public static StoredDeviceLayout Read(string? document) => document is null ? StoredDeviceLayout.None : Decode(document).Stored;

    /// `document` read once: its tree, when it is one this build may save
    /// over, and what it holds. A damaged document has no tree.
    private static (JsonObject? Value, StoredDeviceLayout Stored) Decode(string document) {
        try {
            // A later shape is known from its envelope alone, however its
            // body reads, and is never read further.
            if (Envelope(document) is { Schema: > DeviceLayout.CurrentSchema } later) {
                var seen = later.Revision is { } stored and >= 0 and <= DeviceLayout.MaximumRevision ? stored : 0;
                var schema = (int)Math.Min(later.Schema.Value, int.MaxValue);
                return (null, new(new(schema, seen, IsCustomized: false, IsReadOnly: true, [], []), DeviceLayoutItems.None));
            }
            var value = Parse(document) ?? throw new DamagedLayoutException();
            if (value[SchemaKey] is not null && Integer(value[SchemaKey]) is not (>= 1 and <= DeviceLayout.CurrentSchema))
                throw new DamagedLayoutException();
            var revision = value[RevisionKey] is null ? 0 : Integer(value[RevisionKey]) ?? throw new DamagedLayoutException();
            if (revision is < 0 or > DeviceLayout.MaximumRevision) throw new DamagedLayoutException();
            var customized = value[CustomizedKey] is null ? false : Boolean(value[CustomizedKey]) ?? throw new DamagedLayoutException();
            Dictionary<Guid, string> kept = [];
            Dictionary<Guid, string> records = [];
            HashSet<Guid> identities = [];
            var regions = Regions(value, identities, kept, records);
            var corners = Corners(value, identities, kept, records);
            var layout = new DeviceLayout(DeviceLayout.CurrentSchema, revision, customized, IsReadOnly: false, regions, corners);
            // A layout made under another build's rules is brought up to this
            // one's; one that holds nothing, or nothing can bring there, is
            // damaged.
            if (customized && layout.Pieces().Any()) layout = layout.Repaired();
            if (customized && layout.Problem() is not null) throw new DamagedLayoutException();
            return (value, new(layout, new(kept, records)));
        } catch (Exception error) when (error is DamagedLayoutException or JsonException or ArgumentException or InvalidOperationException
            or FormatException or OverflowException) {
            return (null, StoredDeviceLayout.None);
        }
    }

    private static List<LayoutRegion> Regions(JsonObject value, HashSet<Guid> identities, Dictionary<Guid, string> kept,
        Dictionary<Guid, string> records) {
        List<LayoutRegion> regions = [];
        if (value[RegionsKey] is null) return regions;
        if (value[RegionsKey] is not JsonArray stored) throw new DamagedLayoutException();
        foreach (var node in stored) {
            if (node is not JsonObject region || Text(region[EdgeKey]) is not { } name) throw new DamagedLayoutException();
            if (LayoutEdge.Named(name) is not { } edge) continue;
            if (regions.Any(read => read.Edge == edge)) throw new DamagedLayoutException();
            var extent = region[ExtentKey] is null ? 0 : Number(region[ExtentKey]) ?? throw new DamagedLayoutException();
            if (!double.IsFinite(extent) || extent < 0) throw new DamagedLayoutException();
            var autoHides = region[AutoHidesKey] is null ? false : Boolean(region[AutoHidesKey]) ?? throw new DamagedLayoutException();
            var hidesWithSidebar = region[HidesWithSidebarKey] is null
                ? false
                : Boolean(region[HidesWithSidebarKey]) ?? throw new DamagedLayoutException();
            regions.Add(new(edge, extent, autoHides, Items(region[ItemsKey], identities, kept, records), hidesWithSidebar));
        }
        return regions;
    }

    /// The corners the document gives away from their sides. A corner or an
    /// owner this build does not know leaves the corner to its side, and the
    /// store keeps what it held for it.
    private static List<LayoutCornerRegion> Corners(JsonObject value, HashSet<Guid> identities, Dictionary<Guid, string> kept,
        Dictionary<Guid, string> records) {
        List<LayoutCornerRegion> corners = [];
        if (value[CornersKey] is null) return corners;
        if (value[CornersKey] is not JsonArray stored) throw new DamagedLayoutException();
        foreach (var node in stored) {
            if (node is not JsonObject held || Text(held[CornerKey]) is not { } name || Text(held[OwnerKey]) is not { } ownerName)
                throw new DamagedLayoutException();
            if (LayoutCorner.Named(name) is not { } corner || LayoutCornerOwner.Named(ownerName) is not { } owner) continue;
            if (corners.Any(read => read.Corner == corner)) throw new DamagedLayoutException();
            corners.Add(new(corner, owner, Items(held[ItemsKey], identities, kept, records)));
        }
        return corners;
    }

    private static List<LayoutItem> Items(JsonNode? node, HashSet<Guid> identities, Dictionary<Guid, string> kept,
        Dictionary<Guid, string> records) {
        List<LayoutItem> items = [];
        if (node is null) return items;
        if (node is not JsonArray array) throw new DamagedLayoutException();
        foreach (var entry in array) {
            if (entry is not JsonObject item || !Guid.TryParse(Text(item[IdKey]), out var id) || !identities.Add(id))
                throw new DamagedLayoutException();
            items.Add(Item(id, item, identities, kept, records));
        }
        return items;
    }

    /// One stored item: a row, which holds a row and no kind, a piece of a
    /// kind this build knows, or a kept item, which is noted with what the
    /// store holds for it. A piece or kept item nested too deep to move into
    /// a row is damaged.
    private static LayoutItem Item(Guid id, JsonObject item, HashSet<Guid> identities, Dictionary<Guid, string> kept,
        Dictionary<Guid, string> records) {
        if (item.ContainsKey(RowKey)) {
            if (item.ContainsKey(KindKey) || item[RowKey] is not JsonArray members) throw new DamagedLayoutException();
            var row = new LayoutRow(id, Items(members, identities, kept, records));
            records[id] = item.ToJsonString();
            return row;
        }
        if (Text(item[KindKey]) is not { } name || Depth(item) > MaximumItemDepth) throw new DamagedLayoutException();
        if (LayoutPieceKind.Named(name) is not { } kind) {
            kept[id] = item.ToJsonString();
            return new LayoutKeptItem(id);
        }
        var units = item[UnitsKey] is null ? 1 : Integer(item[UnitsKey]) ?? throw new DamagedLayoutException();
        if (units is < 1 or > LayoutPiece.MaximumUnits) throw new DamagedLayoutException();
        var grows = item[GrowsKey] is null ? false : Boolean(item[GrowsKey]) ?? throw new DamagedLayoutException();
        var breadth = item[BreadthKey] is null ? 0 : Integer(item[BreadthKey]) ?? throw new DamagedLayoutException();
        if (breadth is < 0 or > LayoutPiece.MaximumBreadth) throw new DamagedLayoutException();
        var lead = item[LeadKey] is null ? 0 : Integer(item[LeadKey]) ?? throw new DamagedLayoutException();
        if (lead is < 0 or >= LayoutPiece.MaximumBreadth) throw new DamagedLayoutException();
        var startsLine = item[StartsLineKey] is null ? false : Boolean(item[StartsLineKey]) ?? throw new DamagedLayoutException();
        var hidesTitle = item[HidesTitleKey] is null ? false : Boolean(item[HidesTitleKey]) ?? throw new DamagedLayoutException();
        var keepsRoom = item[KeepsRoomKey] is null ? false : Boolean(item[KeepsRoomKey]) ?? throw new DamagedLayoutException();
        var limitsPins = item[LimitsPinsKey] is null ? false : Boolean(item[LimitsPinsKey]) ?? throw new DamagedLayoutException();
        var iconSize = LayoutIconSize.Named(Text(item[IconSizeKey]));
        var weight = item[WeightKey] is null ? 1 : Integer(item[WeightKey]) ?? throw new DamagedLayoutException();
        if (weight is < 1 or > LayoutPiece.MaximumWeight) throw new DamagedLayoutException();
        var holds = item[HoldsKey] is null ? null : Held(item[HoldsKey], identities);
        records[id] = item.ToJsonString();
        return new LayoutPiece(id, kind, (int)units, grows, (int)breadth, (int)weight, holds, (int)lead, startsLine, hidesTitle, keepsRoom,
            limitsPins, iconSize);
    }

    /// The buttons a stored piece holds. A button whose kind this build does
    /// not know is left out, and the piece's record keeps it.
    private static List<LayoutHeldButton> Held(JsonNode? node, HashSet<Guid> identities) {
        if (node is not JsonArray array) throw new DamagedLayoutException();
        List<LayoutHeldButton> held = [];
        foreach (var entry in array) {
            if (entry is not JsonObject button || !Guid.TryParse(Text(button[IdKey]), out var id) || !identities.Add(id)
                || Text(button[KindKey]) is not { } name)
                throw new DamagedLayoutException();
            var leads = button[LeadsKey] is null ? false : Boolean(button[LeadsKey]) ?? throw new DamagedLayoutException();
            var onHover = button[OnHoverKey] is null ? false : Boolean(button[OnHoverKey]) ?? throw new DamagedLayoutException();
            if (LayoutPieceKind.Named(name) is { } kind) held.Add(new(id, kind, leads, onHover));
        }
        return held;
    }

    #endregion

    #region Actions - Writing

    /// `layout` as its one document, over `kept`, the document the store
    /// holds now, or `kept` itself when a later build wrote it. Each edge,
    /// row and piece `layout` holds keeps what a later build added to it, from
    /// the stored document or else from `items`, a kept item is written as
    /// `items` holds it, and edges this build does not know stay. A layout
    /// that follows today's settings changes only the schema, revision and
    /// flag. A damaged document is kept whole under `replaced`. A layout whose
    /// revision no reader keeps writes nothing new: `kept`, or null to leave
    /// the store as it is.
    public static string? Write(DeviceLayout layout, DeviceLayoutItems items, string? kept) {
        ArgumentNullException.ThrowIfNull(layout);
        ArgumentNullException.ThrowIfNull(items);
        if (layout.Revision is < 0 or > DeviceLayout.MaximumRevision) return kept;
        JsonObject document = [];
        if (kept is not null) {
            var (value, stored) = Decode(kept);
            if (stored.Layout is { IsReadOnly: true }) return kept;
            document = value ?? new JsonObject { [ReplacedKey] = kept };
        }
        document[SchemaKey] = layout.Schema;
        document[RevisionKey] = layout.Revision;
        document[CustomizedKey] = layout.IsCustomized;
        if (!layout.IsCustomized) return document.ToJsonString();

        Dictionary<LayoutEdge, JsonObject> storedRegions = [];
        Dictionary<Guid, JsonObject> storedItems = [];
        List<JsonObject> otherRegions = [];
        if (document[RegionsKey] is JsonArray regionNodes)
            foreach (var node in regionNodes) {
                if (node is not JsonObject region) continue;
                if (LayoutEdge.Named(Text(region[EdgeKey])) is not { } edge) otherRegions.Add((JsonObject)region.DeepClone());
                else if (storedRegions.TryAdd(edge, region)) Visit(region[ItemsKey], (id, item) => storedItems.TryAdd(id, item));
            }
        if (document[CornersKey] is JsonArray cornerNodes)
            foreach (var node in cornerNodes)
                if (node is JsonObject corner) Visit(corner[ItemsKey], (id, item) => storedItems.TryAdd(id, item));
        JsonArray regions = [];
        foreach (var region in layout.Regions) {
            var node = storedRegions.TryGetValue(region.Edge, out var was) ? (JsonObject)was.DeepClone() : [];
            node[EdgeKey] = region.Edge.Name;
            node[ExtentKey] = region.Extent;
            node[AutoHidesKey] = region.AutoHides;
            node[HidesWithSidebarKey] = region.HidesWithSidebar;
            node[ItemsKey] = ItemNodes(region.Items, storedItems, items);
            regions.Add((JsonNode)node);
        }
        foreach (var region in otherRegions) regions.Add((JsonNode)region);
        document[RegionsKey] = regions;
        document[CornersKey] = CornerNodes(layout, document[CornersKey], storedItems, items);
        return document.ToJsonString();
    }

    /// The corners `layout` gives away, each over the stored one of the same
    /// corner, and every stored corner this build does not read, as stored.
    private static JsonArray CornerNodes(DeviceLayout layout, JsonNode? stored, Dictionary<Guid, JsonObject> storedItems,
        DeviceLayoutItems held) {
        Dictionary<LayoutCorner, JsonObject> storedCorners = [];
        JsonArray nodes = [];
        if (stored is JsonArray storedNodes)
            foreach (var node in storedNodes) {
                if (node is not JsonObject corner) continue;
                if (LayoutCorner.Named(Text(corner[CornerKey])) is not { } known || LayoutCornerOwner.Named(Text(corner[OwnerKey])) is null)
                    nodes.Add((JsonNode)corner.DeepClone());
                else storedCorners.TryAdd(known, corner);
            }
        foreach (var corner in layout.Corners) {
            var node = storedCorners.TryGetValue(corner.Corner, out var was) ? (JsonObject)was.DeepClone() : [];
            node[CornerKey] = corner.Corner.Name;
            node[OwnerKey] = corner.Owner.Name;
            node[ItemsKey] = ItemNodes(corner.Items, storedItems, held);
            nodes.Add((JsonNode)node);
        }
        return nodes;
    }

    private static JsonArray ItemNodes(IReadOnlyList<LayoutItem> items, Dictionary<Guid, JsonObject> storedItems,
        DeviceLayoutItems held) {
        JsonArray nodes = [];
        foreach (var item in items)
            if (ItemNode(item, storedItems, held) is { } node) nodes.Add((JsonNode)node);
        return nodes;
    }

    /// One item's node: a piece or a row over the stored one of the same
    /// identity and kind, keeping what a later build added to it, or a kept
    /// item as the device holds it.
    private static JsonObject? ItemNode(LayoutItem item, Dictionary<Guid, JsonObject> storedItems, DeviceLayoutItems held) =>
        item switch {
            LayoutPiece piece => PieceNode(piece, storedItems, held),
            LayoutRow row => RowNode(row, storedItems, held),
            _ => held.Kept.TryGetValue(item.Id, out var payload) ? Parse(payload) : null
        };

    private static JsonObject PieceNode(LayoutPiece piece, Dictionary<Guid, JsonObject> storedItems, DeviceLayoutItems held) {
        var node = Stored(piece.Id, storedItems, held, was => !was.ContainsKey(RowKey) && Text(was[KindKey]) == piece.Kind.Name);
        node[IdKey] = piece.Id.ToString();
        node[KindKey] = piece.Kind.Name;
        node[UnitsKey] = piece.Units;
        node[GrowsKey] = piece.Grows;
        node[BreadthKey] = piece.Breadth;
        if (piece.Lead > 0) node[LeadKey] = piece.Lead;
        else node.Remove(LeadKey);
        if (piece.StartsLine) node[StartsLineKey] = true;
        else node.Remove(StartsLineKey);
        if (piece.HidesTitle) node[HidesTitleKey] = true;
        else node.Remove(HidesTitleKey);
        if (piece.KeepsRoom) node[KeepsRoomKey] = true;
        else node.Remove(KeepsRoomKey);
        if (piece.LimitsPins) node[LimitsPinsKey] = true;
        else node.Remove(LimitsPinsKey);
        if (piece.IconSize is { } iconSize) node[IconSizeKey] = iconSize.Name;
        else node.Remove(IconSizeKey);
        node[WeightKey] = piece.Weight;
        HeldNodes(node, piece.Holds);
        return node;
    }

    /// Writes the buttons a piece holds into its `node`, each over the stored
    /// one of the same identity and kind, after which the stored buttons of
    /// kinds this build does not know stay. A piece that names none leaves
    /// the field as today's settings make it.
    private static void HeldNodes(JsonObject node, IReadOnlyList<LayoutHeldButton>? holds) {
        var stored = node[HoldsKey] is JsonArray was ? was.OfType<JsonObject>().ToList() : [];
        if (holds is null) {
            node.Remove(HoldsKey);
            return;
        }
        JsonArray nodes = [];
        foreach (var held in holds) {
            var match = stored.FirstOrDefault(button => Text(button[IdKey]) == held.Id.ToString() && Text(button[KindKey]) == held.Kind.Name);
            var button = match is null ? [] : (JsonObject)match.DeepClone();
            button[IdKey] = held.Id.ToString();
            button[KindKey] = held.Kind.Name;
            button[LeadsKey] = held.Leads;
            button[OnHoverKey] = held.ShowsOnHover;
            nodes.Add((JsonNode)button);
        }
        foreach (var button in stored.Where(button => LayoutPieceKind.Named(Text(button[KindKey])) is null))
            nodes.Add(button.DeepClone());
        node[HoldsKey] = nodes;
    }

    private static JsonObject RowNode(LayoutRow row, Dictionary<Guid, JsonObject> storedItems, DeviceLayoutItems held) {
        var node = Stored(row.Id, storedItems, held, was => was[RowKey] is JsonArray);
        node[IdKey] = row.Id.ToString();
        node[RowKey] = ItemNodes(row.Items, storedItems, held);
        return node;
    }

    #endregion

    #region Actions - Support

    /// A copy of what was stored for the item `id` when it `matches` what the
    /// item is now: the stored document's, or else what the device read when
    /// it started, as when the identity stood for another kind in between.
    /// An empty object when neither matches.
    private static JsonObject Stored(Guid id, Dictionary<Guid, JsonObject> storedItems, DeviceLayoutItems held,
        Func<JsonObject, bool> matches) {
        if (storedItems.TryGetValue(id, out var was) && matches(was)) return (JsonObject)was.DeepClone();
        if (held.Records.TryGetValue(id, out var record) && Parse(record) is { } read && matches(read)) return read;
        return [];
    }

    /// The schema and revision `document` names at its top, read without
    /// reading its body, however deep it nests; null for one the document
    /// leaves out or holds as something other than a whole number. A
    /// document that breaks off after naming a later schema still names it.
    /// Throws when the document is not a JSON object.
    private static (long? Schema, long? Revision) Envelope(string document) {
        long? schema = null;
        long? revision = null;
        try {
            var reader = new Utf8JsonReader(Encoding.UTF8.GetBytes(document), new JsonReaderOptions { MaxDepth = int.MaxValue });
            if (!reader.Read() || reader.TokenType != JsonTokenType.StartObject) throw new DamagedLayoutException();
            while (reader.Read() && reader.TokenType == JsonTokenType.PropertyName) {
                var isSchema = Names(ref reader, SchemaKey);
                var isRevision = !isSchema && Names(ref reader, RevisionKey);
                reader.Read();
                long? number = reader.TokenType == JsonTokenType.Number && reader.TryGetInt64(out var whole) ? whole : null;
                if (isSchema) schema = schema is { } first && number is { } next ? Math.Max(first, next) : number ?? schema;
                else if (isRevision) revision = number;
                reader.Skip();
            }
        } catch (Exception error) when (error is JsonException or InvalidOperationException && schema > DeviceLayout.CurrentSchema) {
        }
        return (schema, revision);
    }

    /// Whether the property name `reader` stands on is `name`, compared as
    /// written, so a name that doesn't decode is only some other name.
    private static bool Names(ref Utf8JsonReader reader, string name) {
        try {
            return reader.ValueTextEquals(name);
        } catch (InvalidOperationException) {
            return false;
        }
    }

    /// How deep `node` nests, counting itself.
    private static int Depth(JsonNode? node) => node switch {
        JsonObject value => 1 + value.Select(member => Depth(member.Value)).DefaultIfEmpty(0).Max(),
        JsonArray array => 1 + array.Select(Depth).DefaultIfEmpty(0).Max(),
        _ => 0
    };

    /// Calls `visit` with every item `node` holds, rows' items too, by identity.
    private static void Visit(JsonNode? node, Action<Guid, JsonObject> visit) {
        if (node is not JsonArray array) return;
        foreach (var entry in array) {
            if (entry is not JsonObject item || !Guid.TryParse(Text(item[IdKey]), out var id)) continue;
            visit(id, item);
            Visit(item[RowKey], visit);
        }
    }

    /// `document` as a JSON object, every member and string of it read, or
    /// null when it is not one: not JSON, a repeated key, a string that does
    /// not decode, or nested past `MaximumDepth`.
    private static JsonObject? Parse(string document) {
        try {
            if (JsonNode.Parse(document, documentOptions: new() { MaxDepth = MaximumDepth }) is not JsonObject value) return null;
            Materialize(value);
            return value;
        } catch (Exception error) when (error is JsonException or ArgumentException or InvalidOperationException or FormatException) {
            return null;
        }
    }

    /// Reads every member and string of `node`, so a repeated key or a string
    /// that does not decode throws here, while the document is parsed, rather
    /// than wherever it is first read.
    private static void Materialize(JsonNode? node) {
        switch (node) {
            case JsonObject value:
                foreach (var member in value) Materialize(member.Value);
                break;
            case JsonArray array:
                foreach (var entry in array) Materialize(entry);
                break;
            case JsonValue scalar when scalar.GetValueKind() == JsonValueKind.String:
                _ = scalar.GetValue<string>();
                break;
        }
    }

    private static bool? Boolean(JsonNode? node) => node is JsonValue value && value.TryGetValue(out bool on) ? on : null;

    private static string? Text(JsonNode? node) => node is JsonValue value && value.TryGetValue(out string? text) ? text : null;

    private static long? Integer(JsonNode? node) => node is JsonValue value && value.TryGetValue(out long number) ? number : null;

    private static double? Number(JsonNode? node) => node is JsonValue value && value.TryGetValue(out double number) ? number : null;

    #endregion
}

/// A stored layout document that breaks the shape this build reads, thrown
/// inside the reader's guard only.
internal sealed class DamagedLayoutException : Exception {
    public DamagedLayoutException() : base("The stored layout is damaged.") { }

    public DamagedLayoutException(string message) : base(message) { }

    public DamagedLayoutException(string message, Exception inner) : base(message, inner) { }
}
