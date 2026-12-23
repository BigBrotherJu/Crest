import SwiftUI

/// The switch that stands the open tabs down a wide side without the Space's
/// title over them, in the editor's column.
struct BrowserLayoutSpaceTitleSetting: View {
    // MARK: - Variables

    let editing: BrowserLayoutPieceSettings

    // MARK: - Actions - Presentation

    var body: some View {
        BrowserLayoutSettingsOption(
            title: "Hide Space Title",
            note: "Saved tabs stay open, and its menu shows on the line above the open tabs.",
            isOn: Binding(
                get: { editing.piece.hidesTitle },
                set: { editing.session.setHidesTitle(of: editing.piece, $0) }))
    }
}
