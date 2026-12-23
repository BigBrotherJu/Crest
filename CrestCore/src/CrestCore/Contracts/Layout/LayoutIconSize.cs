namespace CrestCore.Contracts;

/// How large a piece that stands for Spaces draws their icons: at its own
/// size, or a step smaller or larger. The device store spells a size as its
/// `Name`, so a name never changes, and a size travels as its index in
/// `All`, so `All` is append-only.
public sealed class LayoutIconSize {
    #region Static Variables

    public static readonly LayoutIconSize Small = new(name: "small", title: "Small", scale: 0.75);

    /// The piece's own size, which every piece starts at.
    public static readonly LayoutIconSize Standard = new(name: "standard", title: "Default", scale: 1);

    public static readonly LayoutIconSize Large = new(name: "large", title: "Large", scale: 1.25);

    public static IReadOnlyList<LayoutIconSize> All { get; } = [Small, Standard, Large];

    #endregion

    #region Variables

    public string Name { get; }

    /// What the layout editor calls the size.
    [Localized]
    public string Title { get; }

    /// How many times the piece's own size the icons draw.
    public double Scale { get; }

    #endregion

    #region Constructors

    private LayoutIconSize(string name, string title, double scale) {
        Name = name;
        Title = title;
        Scale = scale;
    }

    #endregion

    #region Actions - Lookup

    public static LayoutIconSize? Named(string? name) => All.FirstOrDefault(size => size.Name == name);

    #endregion
}
