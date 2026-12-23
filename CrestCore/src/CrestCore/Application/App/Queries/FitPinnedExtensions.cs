using CrestCore.Application;

namespace CrestCore.Contracts;

/// How the pinned extensions `Piece`, drawn in `Form`, stands `Pins` of them:
/// down a wide side in rows of `Columns` cells, and across a bar in `Lines`
/// of its rows.
public sealed record FitPinnedExtensions(LayoutPiece Piece, LayoutForm Form, int Columns, int Lines, int Pins)
    : Query<LayoutPinnedCells> {
    #region Variables

    internal override bool AnsweredUnderLock => false;

    #endregion

    #region Actions - Answering

    internal override LayoutPinnedCells Answer(CrestApp app) => new LayoutPinnedExtensions(Piece).Fit(Form, Columns, Lines, Pins);

    #endregion
}
