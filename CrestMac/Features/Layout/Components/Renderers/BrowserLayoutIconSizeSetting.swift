import SwiftUI

/// How large a piece draws the Spaces' icons, in the editor's column: at its
/// own size, or a step smaller or larger.
struct BrowserLayoutIconSizeSetting: View {
    // MARK: - Variables

    let editing: BrowserLayoutPieceSettings

    // MARK: - Actions - Presentation

    var body: some View {
        BrowserLayoutSettingsSection(title: "Icon Size") {
            Picker(
                "Icon Size",
                selection: Binding(
                    get: { editing.piece.iconSize ?? .standard },
                    set: { editing.session.setIconSize(of: editing.piece, $0) })
            ) {
                ForEach(LayoutIconSize.all, id: \.self) { size in
                    Text(size.title).tag(size)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}
