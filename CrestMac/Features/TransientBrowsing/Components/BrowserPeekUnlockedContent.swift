import AppKit
import SwiftUI

private enum BrowserPeekExpandExperimentMode: String {
    case curtain
    case threePhase
    case snapshot
    case liveResize

    static let defaultsKey = "neocrest.peekExpandMode"

    static var current: Self {
        let raw = UserDefaults.standard.string(forKey: defaultsKey) ?? Self.snapshot.rawValue
        return Self(rawValue: raw) ?? .snapshot
    }
}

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
    @State private var isPreparingExpand = false
    @State private var expandMode: BrowserPeekExpandExperimentMode = .snapshot
    @State private var expandContentMode: BrowserTransientExpandContentMode = .none
    @State private var expandSnapshot: NSImage?
    @State private var expandCardOpacity: Double = 1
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
        .allowsHitTesting(
            !model.isPullStaged && model.motionState?.returnsToSource != true
                && expandingDestination == nil && !isPreparingExpand
        )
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
            await runExpandSequence(to: destination)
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
    /// shared surface. When snapshot-mode expansion is active, a captured image
    /// stands in so the live page can move to the formal tab underneath.
    @ViewBuilder
    private var webContent: some View {
        if let snapshot = expandSnapshot {
            Image(nsImage: snapshot)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
        } else if let page = model.page, let pages = model.pages {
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
            expandContentMode: expandContentMode,
            expandCardOpacity: expandCardOpacity,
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
            hasPage: expandSnapshot != nil || (model.page != nil && model.pages != nil),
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
        guard expandingDestination == nil, !isPreparingExpand else { return }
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
        guard expandingDestination == nil, !isPreparingExpand else { return }
        guard !reduceMotion, let page = model.page else {
            _ = model.promote(to: assignment)
            return
        }
        let chosen = BrowserPeekExpandExperimentMode.current
        if chosen == .snapshot, assignment == model.request.assignment {
            isPreparingExpand = true
            page.captureViewport(width: nil) { image in
                guard expandingDestination == nil else { return }
                isPreparingExpand = false
                if let image {
                    expandSnapshot = image
                    expandMode = .snapshot
                    expandContentMode = .frozenAtRestingSize
                    expandingDestination = assignment
                } else {
                    // Fallback cleanly if snapshot capture returns nil.
                    expandMode = .threePhase
                    expandContentMode = .frozenAtRestingSize
                    expandingDestination = assignment
                }
            }
            return
        }
        expandMode = chosen == .snapshot ? .threePhase : chosen
        switch expandMode {
        case .curtain:
            expandContentMode = .preResizedToTarget
        case .threePhase, .snapshot:
            expandContentMode = .frozenAtRestingSize
        case .liveResize:
            expandContentMode = .liveResize
        }
        expandingDestination = assignment
    }

    private func runExpandSequence(to destination: BrowserSpaceRuntimeAssignment) async {
        switch expandMode {
        case .snapshot:
            // Wait one frame so SwiftUI swaps webContent to the static snapshot
            // before transferring the live BrowserPage to the formal tab underneath.
            await BrowserNextFrameCommit.wait()
            guard !Task.isCancelled else { return }
            _ = model.promoteKeepingOverlay(to: destination)
            try? await Task.sleep(for: .seconds(CrestMotion.peekExpandTransition))
            guard !Task.isCancelled else { return }
            expandCardOpacity = 0
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            model.finishPromotedOverlay()
        case .curtain, .liveResize:
            try? await Task.sleep(for: .seconds(CrestMotion.peekExpandTransition))
            guard !Task.isCancelled else { return }
            _ = model.promote(to: destination)
        case .threePhase:
            try? await Task.sleep(for: .seconds(CrestMotion.peekExpandTransition))
            guard !Task.isCancelled else { return }
            expandContentMode = .liveResize
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            _ = model.promote(to: destination)
        }
    }

    private var dismissAnimation: Animation? {
        CrestMotion.peekDismissal.unlessReducingMotion(reduceMotion)
    }
}
