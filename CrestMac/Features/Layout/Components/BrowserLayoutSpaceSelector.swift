import SwiftUI

/// The Space Selector piece closed: the shown Space as a field in the address
/// field's shape, its crest, its name and a chevron, which opens the list of
/// Spaces its plate grows into (``BrowserLayoutSpaceSelectorList``). Too
/// narrow for the name, and down a rail, it is a cell with the crest alone.
///
/// A press opens the list and may travel into it to pick the Space it lets
/// go over, as a menu's does. When it shows the name, as where its list
/// opens, is the core's Space Selector's to say. As the shown Space changes,
/// its crest and name roll to the new one, the way the Spaces lie, with the
/// slide of the window's pages.
struct BrowserLayoutSpaceSelector: View {
    // MARK: - Static Variables

    static let crestSize: CGFloat = 20
    /// How far in the crest stands, and the name after it.
    static let crestInset: CGFloat = 10
    static let nameInset: CGFloat = 38
    static let chevronInset: CGFloat = 11

    // MARK: - Variables

    let browser: BrowserStore
    /// The Space it shows: the shown one, or the one whose page it stands
    /// on.
    let space: SpaceModel?
    let form: BrowserLayoutPieceForm
    let presentation: BrowserLayoutPlatePresentation
    let selectSpace: (UUID) -> Void
    /// The slide between Spaces its crest and name roll with, or nil where
    /// it stands still.
    var swipe: BrowserLayoutSpaceSwipe?
    /// How large the crest draws where it stands alone.
    var cellCrest = BrowserLayoutPlan.railCrest
    /// Whether it draws but does nothing: in the layout editor, and on the
    /// page of a Space beside the shown one.
    var isStill = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    /// Where the control stands in the window, which its list grows out of.
    @State private var frame = CGRect.zero

    private var shown: BrowserSpaceIdentity? {
        space.map(BrowserSpaceIdentity.init(space:))
    }

    // MARK: - Actions - Drawing

    var body: some View {
        GeometryReader { geometry in
            let isLabelled = Self.showsName(in: form, width: geometry.size.width, core: browser.core)
            Button {
                presentation.toggle(from: frame, form: form)
            } label: {
                Group {
                    if isLabelled {
                        field
                    } else {
                        cell
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A press opens the list and may travel into it to pick a Space.
            .modifier(
                BrowserLayoutPlatePress(presentation: presentation, frame: frame, form: form, select: selectSpace)
            )
            // Still, it draws as it does live, never dimmed as a disabled
            // control would be, and takes no press.
            .allowsHitTesting(!isStill)
            .onHover { isHovering = $0 }
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: { frame in
            self.frame = frame
            guard !isStill else { return }
            if presentation.controlFrame.size == frame.size { presentation.controlMoved(to: frame) }
        }
        .frame(height: form.isRail ? BrowserLayoutPlan.unit : BrowserLayoutPlan.fieldHeight)
        .accessibilityLabel(Text(LayoutPieceKind.spaceSelector.title))
        .accessibilityValue(Text(shown?.name ?? ""))
        .help(Text(LayoutPieceKind.spaceSelector.title))
    }

    /// The crest and name on the field's surface, with the chevron at the
    /// end. While the list stands open its plate draws them over the field.
    private var field: some View {
        HStack(spacing: 0) {
            identity
            Image(systemName: "chevron.up.chevron.down")
                .font(CrestTypography.compactControlGlyph)
                .imageScale(.small)
                .foregroundStyle(.secondary)
                .padding(.trailing, Self.chevronInset)
        }
        .opacity(presentation.phase.isListed ? 0 : 1)
        .background {
            CrestSurfaceLayer(shape: Self.fieldShape, hoverTint: isHovering ? CrestColor.hover : nil)
        }
        .modifier(SurfaceToneAppearance())
    }

    /// The crest alone in a button's cell.
    private var cell: some View {
        Group {
            if let shown {
                rolling(shown, over: BrowserLayoutPlan.unit) {
                    BrowserSpaceSymbolArtwork(identity: $0, size: cellCrest, lockSize: 5)
                }
            }
        }
        .frame(width: BrowserLayoutPlan.unit, height: BrowserLayoutPlan.unit)
        .background {
            RoundedRectangle(cornerRadius: CrestRadius.compact, style: .continuous)
                .fill(isHovering || presentation.phase.isListed ? CrestColor.hover : .clear)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The shown Space's crest and name, rolling to the next as it changes.
    private var identity: some View {
        ZStack(alignment: .leading) {
            if let shown {
                rolling(shown, over: BrowserLayoutPlan.fieldHeight) { space in
                    HStack(spacing: Self.nameInset - Self.crestInset - Self.crestSize) {
                        BrowserSpaceSymbolArtwork(identity: space, size: Self.crestSize, lockSize: 5)
                            .frame(width: Self.crestSize, height: Self.crestSize)
                        Text(space.name)
                            .font(CrestTypography.label)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.leading, Self.crestInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .clipped()
    }

    /// `content` for `space`, the shown one, or for the two Spaces a slide
    /// has in view, one `height` below the other, as far along as the slide
    /// is.
    private func rolling(
        _ space: BrowserSpaceIdentity, over height: CGFloat,
        @ViewBuilder content: @escaping (BrowserSpaceIdentity) -> some View
    ) -> some View {
        let sample = reduceMotion ? nil : swipe?.sample
        let ids = sample == nil ? [space.id] : swipe?.spaceIDs(shownID: space.id) ?? [space.id]
        return ZStack {
            ForEach(ids, id: \.self) { id in
                if let identity = identity(of: id) {
                    content(identity).offset(y: sample?.offset(of: id, step: height) ?? 0)
                }
            }
        }
        .animation(swipe?.settleAnimation, value: sample)
    }

    /// The Space with `id` as its crest and name show it.
    private func identity(of id: UUID) -> BrowserSpaceIdentity? {
        browser.availableSpaces.first { $0.id == id }.map(BrowserSpaceIdentity.init(space:))
    }

    // MARK: - Static Actions

    /// Whether the piece shows the Space's name beside its crest in `form`,
    /// `width` wide, as the core's Space Selector says.
    static func showsName(in form: BrowserLayoutPieceForm, width: CGFloat, core: CrestCore?) -> Bool {
        (try? core?.query(SpaceSelectorShowsName(form: form.layoutForm, width: width))) ?? false
    }

    /// The field's shape: the address field's, so the plate keeps one radius
    /// as it grows.
    static var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: BrowserSidebarMetrics.layerCornerRadius(), style: .continuous)
    }
}
