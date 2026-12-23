import SwiftUI

/// How the layout editor pictures a component as a piece of it starts down
/// a sidebar: the tray's tile shows it, and a piece carried under the
/// pointer shows it wherever it would land down a side or nowhere.
@MainActor
struct BrowserLayoutComponentSamples {
    // MARK: - Static Variables

    /// How wide the sidebar the pictures stand down is: the standard one.
    static let sideWidth = CGFloat(LayoutEdge.standardSideWidth)

    // MARK: - Variables

    /// What the pieces down a side stand by.
    let frames: BrowserLayoutEditorFrames

    // MARK: - Actions - Reading

    /// Whether `kind` stands differently down a sidebar than across a bar,
    /// as every component but a command's button does.
    static func standsInBothForms(_ kind: LayoutPieceKind) -> Bool {
        kind.side != nil && kind.controlUnits == nil
    }

    /// A piece of `kind` as it starts down a sidebar.
    static func columnPiece(of kind: LayoutPieceKind) -> LayoutPiece {
        kind.unsized(id: UUID(uuid: UUID_NULL)).sized(units: max(1, kind.side?.standard ?? 1))
    }

    /// `piece` as a piece of its kind starts down a sidebar, holding what it
    /// holds.
    static func columnPiece(like piece: LayoutPiece) -> LayoutPiece {
        var started = columnPiece(of: piece.kind)
        started.id = piece.id
        started.holds = piece.holds
        return started
    }

    /// How large a piece of `kind` stands down a sidebar as it starts: as
    /// wide as the side's pieces stand, as tall as the core stands it.
    func columnSize(of kind: LayoutPieceKind) -> CGSize {
        let height = frames.standingHeight(of: Self.columnPiece(of: kind), across: Self.sideWidth)
        return CGSize(
            width: Self.sideWidth - 2 * BrowserLayoutPlan.sideInset, height: height ?? BrowserLayoutPlan.unit)
    }
}
