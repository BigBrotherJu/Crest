import SwiftUI

/// A transient overlay's card and the controls that close or keep it.
///
/// One stack serves every arrangement: the arrangement decides which side of
/// the card the controls sit on and how large the card is allowed to be.
/// Everything an arrangement does not use resolves to identity, so all three
/// walk the same chain.
///
/// The card grows out of the link it came from. Where that growth is applied
/// is the one thing the arrangement changes here — the card and its controls
/// together, or the page alone — and the state hands identity to whichever
/// layer is not growing. The growth starts from the card's own frame laid
/// over the link, so the stack measures that frame inside the growth, where
/// the growth never moves it.
struct BrowserTransientCardStack<WebContent: View, LinkMenuAnchor: View, Stage: BrowserTransientStage>: View {
    // MARK: - Static Variables

    /// The stack as laid out, before it grows.
    private nonisolated static var layoutSpaceName: String { "crest-transient-card-stack" }

    // MARK: - Variables

    let state: BrowserTransientPresentationState
    let pageStatus: BrowserTransientPageStatus
    let spaces: [BrowserSpaceIdentity]
    let selectedSpaceID: UUID
    let vocabulary: BrowserTransientOverlayVocabulary
    let availableSize: CGSize
    let safeAreaInsets: EdgeInsets
    let actions: BrowserTransientCardActions
    /// What carries the card and its controls along their motion.
    let stage: Stage
    @ViewBuilder let webContent: () -> WebContent
    /// The shell's control the link menu opens from, under the card.
    @ViewBuilder let linkMenuAnchor: (BrowserPeekLinkMenuPresentation) -> LinkMenuAnchor

    /// Told where the card and its controls stand in the window.
    @Environment(\.browserTransientCardFrameReport) private var reportFrame
    /// Whether the card is the preview above its link menu.
    @State private var showsLinkMenu = false
    /// Counts the times the person opened the link menu.
    @State private var linkMenuRequest = 0
    /// The card's frame in the stack as laid out.
    @State private var cardFrame: CGRect?

    var body: some View {
        BrowserTransientExpandableStackLayout(
            placesControlsAboveCard: arrangement.placesControlsAboveCard,
            controlAlignment: arrangement.controlAlignment,
            controlSpacing: arrangement.controlSpacing,
            cardMaxSize: cardSize,
            cardShare: state.cardShare,
            expandOutset: expandOutset,
            layoutDirection: state.layoutDirection,
            expandProgress: state.isExpanding ? 1 : 0
        ) {
            if arrangement.placesControlsAboveCard {
                actionBar.modifier(BrowserTransientStagePartReport(part: .controls))
                pageCard.modifier(BrowserTransientStagePartReport(part: .card))
            } else {
                pageCard.modifier(BrowserTransientStagePartReport(part: .card))
                actionBar.modifier(BrowserTransientStagePartReport(part: .controls))
            }
        }
        .animation(CrestMotion.peekExpand.unlessReducingMotion(state.reduceMotion), value: state.isExpanding)
        // A card the person pulls carries its controls with it as it grows
        // and springs into place.
        .modifier(
            stage.card(
                BrowserTransientStageMotion(
                    state: state.motionState, containerSize: availableSize, reduceMotion: state.reduceMotion,
                    pace: .chosen)
            )
        )
        // Where the card and its controls stand once they settle, for a shell
        // that keeps what lies under them from taking the pointer. Their
        // motion never moves their frame.
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            reportFrame($0)
        }
        // The page's frame is the part of the overlay the scrim dims.
        .padding(stackContentInsets)
        .modifier(BrowserTransientContentRegion(region: contentRegion))
        .coordinateSpace(.named(Self.layoutSpaceName))
        .scaleEffect(
            x: assemblyScale.width,
            y: assemblyScale.height,
            anchor: sourceTransform.anchor
        )
        .opacity(state.opacity(for: .assembly))
    }

    private var arrangement: BrowserTransientCardArrangement {
        state.arrangement
    }

    private var actionBar: some View {
        BrowserPeekActionBar(
            spaces: spaces,
            selectedSpaceID: selectedSpaceID,
            closeAccessibilityLabel: vocabulary.closeAccessibilityLabel,
            closeHelp: vocabulary.closeHelp,
            dismiss: actions.dismiss,
            openInSpace: actions.promote,
            showLinkMenu: linkMenuOpener
        )
        .modifier(BrowserTransientControlBarWidth(arrangement: arrangement))
        .opacity(showsLinkMenu ? 0 : state.controlsOpacity)
        .allowsHitTesting(state.isCardExpanded && !showsLinkMenu)
    }

    /// Opens the link menu, where the shell offers one.
    private var linkMenuOpener: (() -> Void)? {
        guard actions.linkMenu != nil else { return nil }
        return { showLinkMenu() }
    }

    /// The card shrinks to the preview above its link menu as the menu opens.
    private func showLinkMenu() {
        linkMenuRequest += 1
        withAnimation(CrestMotion.peekLinkMenu.unlessReducingMotion(state.reduceMotion)) {
            showsLinkMenu = true
        }
    }

    private func hideLinkMenu() {
        withAnimation(CrestMotion.peekLinkMenu.unlessReducingMotion(state.reduceMotion)) {
            showsLinkMenu = false
        }
    }

    private var pageCard: some View {
        BrowserTransientPageCard(
            arrangement: arrangement,
            pageStatus: pageStatus,
            vocabulary: vocabulary,
            reduceMotion: state.reduceMotion,
            reduceTransparency: state.reduceTransparency,
            isExpanding: state.isExpanding,
            expandContentMode: state.expandContentMode,
            expandTargetSize: expandTargetSize,
            expandedCornerRadius: state.expandedCornerRadius,
            expandFillColor: state.expandFillColor,
            restore: actions.restore,
            webContent: webContent
        )
        .scaleEffect(
            x: pageCardScale.width,
            y: pageCardScale.height,
            anchor: sourceTransform.anchor
        )
        .opacity(state.opacity(for: .pageCard) * state.expandCardOpacity)
        .animation(.easeOut(duration: 0.08), value: state.expandCardOpacity)
        .modifier(
            BrowserPeekLinkMenuPreview(menuSize: actions.linkMenu?.size, isShowing: showsLinkMenu) { width in
                if let menu = actions.linkMenu {
                    linkMenuAnchor(
                        BrowserPeekLinkMenuPresentation(menu: menu, request: linkMenuRequest, didEnd: hideLinkMenu)
                    )
                    .frame(width: min(menu.size.width, width), height: menu.size.height)
                }
            }
        )
        // Measured outside the card's own scales, which leave its frame
        // where it was laid out. A card that follows the shared motion never
        // grows from its frame, so only one that grows is measured.
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(Self.layoutSpaceName))
        } action: { frame in
            guard state.motionState == nil else { return }
            cardFrame = frame
        }
    }

    /// The region the stack is laid out inside, once the shell's own leading
    /// chrome has taken its share. `nil` wherever the overlay owns everything.
    private var contentRegion: CGRect? {
        arrangement.contentFrame(
            in: availableSize,
            reservedLeadingWidth: state.reservedLeadingWidth,
            layoutDirection: state.layoutDirection
        )
    }

    private var stackContentInsets: EdgeInsets {
        arrangement.contentInsets(safeAreaInsets: safeAreaInsets, pageInsets: state.scrimInsets)
    }

    /// How far the card expands past the resting stack bounds to align with
    /// the full tab content area inside `scrimInsets`.
    private var expandOutset: EdgeInsets {
        let insets = stackContentInsets
        return EdgeInsets(
            top: max(0, insets.top - state.scrimInsets.top),
            leading: max(0, insets.leading - state.scrimInsets.leading),
            bottom: max(0, insets.bottom - state.scrimInsets.bottom),
            trailing: max(0, insets.trailing - state.scrimInsets.trailing)
        )
    }

    private var expandTargetSize: CGSize {
        let regionSize = contentRegion?.size ?? availableSize
        return CGSize(
            width: max(0, regionSize.width - state.scrimInsets.leading - state.scrimInsets.trailing),
            height: max(0, regionSize.height - state.scrimInsets.top - state.scrimInsets.bottom)
        )
    }

    private var cardSize: CGSize? {
        arrangement.cardSize(in: contentRegion?.size ?? availableSize)
    }

    /// The transform that starts the card over the link it came from.
    private var sourceTransform: BrowserTransientSourceTransform {
        state.sourceTransform(cardFrame: cardFrame, in: availableSize)
    }

    private var assemblyScale: CGSize {
        state.scale(for: .assembly, from: sourceTransform)
    }

    private var pageCardScale: CGSize {
        state.scale(for: .pageCard, from: sourceTransform)
    }
}

// MARK: - Arrangement-shaped layout

/// Places the action bar and page card at rest, and smoothly interpolates the
/// page card from its resting rect to the full tab content area when promoting.
private struct BrowserTransientExpandableStackLayout: Layout {
    let placesControlsAboveCard: Bool
    let controlAlignment: HorizontalAlignment
    let controlSpacing: CGFloat
    let cardMaxSize: CGSize?
    let cardShare: CGFloat
    let expandOutset: EdgeInsets
    let layoutDirection: LayoutDirection
    nonisolated var expandProgress: CGFloat

    nonisolated var animatableData: CGFloat {
        get { expandProgress }
        set { expandProgress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let controls = placesControlsAboveCard ? subviews[0] : subviews[1]
        let card = placesControlsAboveCard ? subviews[1] : subviews[0]

        let barSize = controls.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let barX: CGFloat
        switch controlAlignment {
        case .leading:
            barX = layoutDirection == .rightToLeft ? bounds.maxX - barSize.width : bounds.minX
        case .trailing:
            barX = layoutDirection == .rightToLeft ? bounds.minX : bounds.maxX - barSize.width
        default:
            barX = bounds.midX - barSize.width / 2
        }
        let barY = placesControlsAboveCard ? bounds.minY : bounds.maxY - barSize.height
        controls.place(
            at: CGPoint(x: barX, y: barY),
            anchor: .topLeading,
            proposal: ProposedViewSize(barSize)
        )

        let slotY = placesControlsAboveCard ? bounds.minY + barSize.height + controlSpacing : bounds.minY
        let slotHeight = max(0, bounds.height - barSize.height - controlSpacing)
        let boundedWidth = cardMaxSize.map { min(bounds.width, $0.width) } ?? bounds.width
        let boundedHeight = cardMaxSize.map { min(slotHeight, $0.height) } ?? slotHeight
        let restWidth = boundedWidth * cardShare
        let restHeight = boundedHeight * cardShare
        let restRect = CGRect(
            x: bounds.midX - restWidth / 2,
            y: slotY + (slotHeight - restHeight) / 2,
            width: restWidth,
            height: restHeight
        )

        let leftOutset = layoutDirection == .rightToLeft ? expandOutset.trailing : expandOutset.leading
        let rightOutset = layoutDirection == .rightToLeft ? expandOutset.leading : expandOutset.trailing
        let targetRect = CGRect(
            x: bounds.minX - leftOutset,
            y: bounds.minY - expandOutset.top,
            width: bounds.width + leftOutset + rightOutset,
            height: bounds.height + expandOutset.top + expandOutset.bottom
        )

        let t = expandProgress
        let currentRect = CGRect(
            x: restRect.origin.x + (targetRect.origin.x - restRect.origin.x) * t,
            y: restRect.origin.y + (targetRect.origin.y - restRect.origin.y) * t,
            width: max(0, restRect.width + (targetRect.width - restRect.width) * t),
            height: max(0, restRect.height + (targetRect.height - restRect.height) * t)
        )
        card.place(
            at: currentRect.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(currentRect.size)
        )
    }
}

private struct BrowserTransientContentRegion: ViewModifier {
    let region: CGRect?

    func body(content: Content) -> some View {
        if let region {
            content
                .frame(width: region.width, height: region.height)
                .position(x: region.midX, y: region.midY)
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The card as the preview above its link menu: the same card, scaled down
/// from its top as large as leaves the menu room below it, as the system's
/// link preview sits above its menu. The menu opens from beneath the scaled
/// card, lined up with its leading edge.
private struct BrowserPeekLinkMenuPreview<Anchor: View>: ViewModifier {
    private static var largestScale: CGFloat { 0.66 }
    private static var menuGap: CGFloat { 12 }

    let menuSize: CGSize?
    let isShowing: Bool
    /// The menu's control, given the scaled card's width.
    @ViewBuilder let anchor: (CGFloat) -> Anchor

    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                size = newSize
            }
            .scaleEffect(isShowing ? scale : 1, anchor: .top)
            .overlay(alignment: .top) {
                anchor(size.width * scale)
                    .frame(width: size.width * scale, alignment: .leading)
                    .offset(y: size.height * scale + Self.menuGap)
                    .allowsHitTesting(false)
            }
    }

    private var scale: CGFloat {
        guard let menuSize, size.height > 0 else { return 1 }
        return max(0, min(Self.largestScale, (size.height - menuSize.height - 2 * Self.menuGap) / size.height))
    }
}

private struct BrowserTransientControlBarWidth: ViewModifier {
    let arrangement: BrowserTransientCardArrangement

    func body(content: Content) -> some View {
        if arrangement.constrainsControlBarToMaximumWidth {
            content
                .frame(maxWidth: BrowserPeekActionBar.maximumWidth)
                .padding(arrangement.controlBarPadding)
        } else {
            content.frame(width: BrowserPeekActionBar.width)
        }
    }
}

extension EnvironmentValues {
    /// Told where a transient card and its controls stand in the window, in
    /// the global space, whenever they move. It does nothing unless a shell
    /// asks.
    @Entry var browserTransientCardFrameReport: @MainActor (CGRect) -> Void = { _ in }
}
