import SwiftUI

struct BrowserPeekUnlockedContent: View {
    let model: BrowserPeekModel
    let reservedLeadingWidth: CGFloat
    let layoutDirection: LayoutDirection
    let installsKeyboardMonitor: Bool
    let frameInsets: EdgeInsets

    init(
        model: BrowserPeekModel,
        reservedLeadingWidth: CGFloat,
        layoutDirection: LayoutDirection,
        frameInsets: EdgeInsets,
        installsKeyboardMonitor: Bool = true
    ) {
        self.model = model
        self.reservedLeadingWidth = reservedLeadingWidth
        self.layoutDirection = layoutDirection
        self.frameInsets = frameInsets
        self.installsKeyboardMonitor = installsKeyboardMonitor
        _retainedMotionState = State(initialValue: model.motionState)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var retainedMotionState: BrowserPeekMotionState?
    @State private var expandingDestination: BrowserSpaceRuntimeAssignment?
    /// The stage the card moves on and the scrim fades on.
    @State private var stage = BrowserPeekStage()

    var body: some View {
        BrowserTransientSurface(
            state: presentationState,
            pageStatus: pageStatus,
            spaces: model.availableSpaceModels.map(\.identity),
            selectedSpaceID: model.request.spaceID,
            vocabulary: .peek,
            actions: actions,
            stage: stage
        ) {
            webContent
        }
        .modifier(taskLifecycle)
        // A card on its way back into its link or expanding into a tab takes no more clicks.
        .allowsHitTesting(!model.isPullStaged && model.motionState?.returnsToSource != true && expandingDestination == nil)
        .onChange(of: model.motionState) { _, state in
            if let state { retainedMotionState = state }
        }
        .task(id: model.motionState?.releasedAt) {
            guard model.motionState?.returnsToSource == true else { return }
            try? await Task.sleep(for: .seconds(reduceMotion ? 0 : BrowserPeekPace.chosen.settlingDuration))
            guard !Task.isCancelled else { return }
            model.finishReturningPull()
        }
        .task(id: expandingDestination) {
            guard let destination = expandingDestination else { return }
            try? await Task.sleep(for: .seconds(CrestMotion.peekExpandTransition))
            guard !Task.isCancelled else { return }
            _ = model.promote(to: destination)
        }
        .modifier(
            BrowserPeekInputLifecycleModifier(
                model: model,
                dismiss: dismiss,
                installsKeyboardMonitor: installsKeyboardMonitor
            )
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Peek from \(model.request.sourceTitle)")
    }

    /// The window's own web content, handed to the shared card. The page and
    /// the pool that owns it are macOS types, so they never cross into the
    /// shared surface.
    @ViewBuilder
    private var webContent: some View {
        if let page = model.page, let pages = model.pages {
            BrowserWebContentView(
                page: page,
                browser: model.browser,
                pages: pages,
                spaceAccess: model.spaceAccess
            )
            .environment(\.spaceChromeAccent, model.spaceModel?.settings.look.primaryColor.color)
        }
    }

    private var presentationState: BrowserTransientPresentationState {
        BrowserTransientPresentationState(
            arrangement: .pointer,
            reservedLeadingWidth: reservedLeadingWidth,
            layoutDirection: layoutDirection,
            isCardVisible: true,
            isCardExpanded: !model.isPullStaged,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency,
            presentationPhase: model.isPullStaged ? .staged : .committed,
            sourcePresentation: .resolved(model.request.sourcePresentation),
            // Keep the outgoing card and its presentation intact while
            // the coordinator removes the request and SwiftUI fades it out.
            motionState: model.motionState ?? retainedMotionState,
            dimsBackground: model.browser.linkPreferences.preferences.dimsPageBehindPeek,
            scrimInsets: frameInsets,
            cardShare: CGFloat(BrowserDeviceAppearanceStore.shared.peekSize),
            isExpanding: expandingDestination != nil,
            expandedCornerRadius: BrowserChromeAppearance.device(windowCornerRadius: nil).pageCornerRadius,
            expandFillColor: expandFillColor
        )
    }

    private var expandFillColor: Color {
        if let themeColor = model.page?.themeColor?.usingColorSpace(.sRGB), themeColor.alphaComponent > 0.9 {
            return Color(nsColor: themeColor)
        }
        return colorScheme == .dark ? CrestBrandTheme.canvas : .white
    }

    private var pageStatus: BrowserTransientPageStatus {
        BrowserTransientPageStatus(
            hasPage: model.page != nil && model.pages != nil,
            wasReleasedForMemoryPressure:
                model.pageLease?.wasReleasedForMemoryPressure == true,
            webContentOwnsReveal: true
        )
    }

    private var actions: BrowserTransientCardActions {
        BrowserTransientCardActions(
            dismiss: dismiss,
            promote: promote,
            restore: model.restorePage
        )
    }

    private var taskLifecycle: BrowserPeekTaskLifecycleModifier {
        BrowserPeekTaskLifecycleModifier(requestID: model.request.id, present: presentCard)
    }

    /// Makes the card's page once the card's first frame is on its way to
    /// the screen, so the card grows while its page is made rather than
    /// waiting for it.
    private func presentCard() async {
        await BrowserNextFrameCommit.wait()
        guard !Task.isCancelled else { return }
        _ = model.preparePage(isActive: scenePhase == .active)
    }

    /// Closes the card back into the link it grew out of, as its opening ran
    /// in reverse, while the scrim fades. With Reduce Motion, or where it
    /// cannot, it fades out.
    private func dismiss() {
        guard expandingDestination == nil else { return }
        var closesIntoSource = false
        withAnimation(dismissAnimation) {
            closesIntoSource = !reduceMotion && model.closeIntoSource()
        }
        guard !closesIntoSource else { return }
        withAnimation(dismissAnimation) {
            model.dismiss()
        }
    }

    private func promote(_ assignment: BrowserSpaceRuntimeAssignment) {
        guard expandingDestination == nil else { return }
        guard !reduceMotion, model.page != nil else {
            _ = model.promote(to: assignment)
            return
        }
        expandingDestination = assignment
    }

    private var dismissAnimation: Animation? {
        CrestMotion.peekDismissal.unlessReducingMotion(reduceMotion)
    }
}
