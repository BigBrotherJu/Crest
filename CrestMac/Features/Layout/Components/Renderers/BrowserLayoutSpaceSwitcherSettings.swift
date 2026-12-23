import SwiftUI

/// The Space switcher's own settings in the editor's column.
struct BrowserLayoutSpaceSwitcherSettings: View {
    // MARK: - Variables

    let editing: BrowserLayoutPieceSettings

    private var appearance: BrowserDeviceAppearanceStore { editing.appearance }

    // MARK: - Actions - Presentation

    /// How the Space switcher shows its Spaces, how large its icons draw,
    /// and whether it fits them to its well or keeps the size the person
    /// sets, which then scrolls.
    var body: some View {
        let display = Binding(
            get: { appearance.spaceIcons },
            set: { display in withAnimation(CrestMotion.styleChange) { appearance.chosenSpaceIcons = display } })
        BrowserLayoutSettingsSection(title: "Look") {
            Picker("Look", selection: display) {
                ForEach(BrowserSpaceIconDisplay.all) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        if !appearance.spaceIcons.showsDots || editing.form?.isRail == true {
            BrowserLayoutIconSizeSetting(editing: editing)
        }
        if !appearance.spaceIcons.showsDots {
            let sizing = Binding(
                get: { appearance.spaceIconSizing },
                set: { sizing in withAnimation(CrestMotion.styleChange) { appearance.spaceIconSizing = sizing } })
            let fixed = !appearance.spaceIconSizing.fitsStrip
            BrowserLayoutSettingsSection(
                title: "Spaces",
                readout: fixed ? appearance.spaceIconScale.formatted(.percent.precision(.fractionLength(0))) : nil
            ) {
                Picker("Spaces", selection: sizing) {
                    ForEach(BrowserSpaceIconSizing.all, id: \.self) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if fixed {
                    scaleSlider
                }
            }
        }
    }

    /// The fixed size, over the core's range for it in its steps.
    @ViewBuilder private var scaleSlider: some View {
        let number = AppearanceNumber.spaceIconScale
        let value = Binding(get: { appearance.spaceIconScale }, set: { appearance.spaceIconScale = $0 })
        if let step = number.step {
            Slider(value: value, in: number.minimum...number.maximum, step: step) { Text("Space Size") }
                .labelsHidden()
        } else {
            Slider(value: value, in: number.minimum...number.maximum) { Text("Space Size") }
                .labelsHidden()
        }
    }
}
