import SwiftUI

/// Shared motion roles for Crest-authored transitions.
///
/// Crest names motion by semantic role so chrome, flows, controls, and collection
/// interactions never invent their own pacing. Anything longer belongs to native,
/// system-owned motion.
///
/// Never apply these animations directly. Route every Crest-authored animation
/// through `Animation.unlessReducingMotion(_:)` so the
/// system's Reduce Motion setting can drop the animation entirely:
///
/// ```swift
/// .animation(
///     CrestMotion.pane.unlessReducingMotion(reduceMotion),
///     value: selection
/// )
/// ```
enum CrestMotion {
    /// The deliberate hold that distinguishes a long press from an ordinary
    /// tap: as long as the system waits before it opens a menu.
    static let longPressRecognitionDelay: TimeInterval = 0.5
    /// How large a card, preview or control starts when it appears in
    /// place, as a share of its own size. It grows the rest of the way as it
    /// fades in, a small, quick change rather than growth out of a point.
    static let entranceScale: CGFloat = 0.8
    /// Advancing or retreating a step in a multi-step flow.
    static let stepTransition: TimeInterval = 0.22
    /// A control acknowledging a press.
    static let pressFeedback: TimeInterval = 0.1
    /// A dense developer control acknowledging a press.
    static let developerPressFeedback: TimeInterval = 0.12
    /// Hover and selection changes on compact interactive surfaces.
    static let surfaceTransition: TimeInterval = 0.1
    static let styleChangeTransition: TimeInterval = 0.25
    /// Inserting, removing, or reordering items in a collection.
    static let collectionTransition: TimeInterval = 0.17
    /// Morphing the content represented by an active drag preview.
    static let dragPreviewTransition: TimeInterval = 0.14
    /// Selecting a destination or changing a window's browsing mode.
    static let navigationTransition: TimeInterval = 0.2
    /// Showing or hiding the app's primary browser chrome.
    static let chromeTransition: TimeInterval = 0.2
    /// Handing the sidebar surface between its docked and floating placements.
    static let sidebarMorphTransition: TimeInterval = 0.21
    /// Moving page surfaces aside before a floating sidebar attaches to the row.
    static let sidebarDockApproachTransition: TimeInterval = 0.16
    /// The short final handoff from the floating sidebar card to its docked seat.
    static let sidebarDockAttachmentTransition: TimeInterval = 0.12
    /// Letting the undocked sidebar retreat after pointer interaction ends.
    static let sidebarRetreatTransition: TimeInterval = 0.22
    /// How long a hidden sidebar stays out after a shortcut changes Space.
    static let spaceShortcutSidebarHold: Duration = .seconds(1.2)
    /// Keeps phased sidebar work aligned with the visible geometry handoff.
    static let sidebarMorphCompletionDelay: Duration = .seconds(
        sidebarMorphTransition
    )
    /// Keeps the dock handoff behind the page-surface approach.
    static let sidebarDockApproachCompletionDelay: Duration = .seconds(
        sidebarDockApproachTransition
    )
    /// Keeps the morph alive until the card has finished attaching.
    static let sidebarDockAttachmentCompletionDelay: Duration = .seconds(
        sidebarDockAttachmentTransition
    )
    /// Showing or changing a secondary pane layered over browser chrome.
    static let floatingPaneTransition: TimeInterval = 0.18
    /// Showing or hiding compact toolbars within web content.
    static let toolbarTransition: TimeInterval = 0.18
    /// Removing transient feedback or secondary chrome.
    static let dismissalTransition: TimeInterval = 0.14
    /// Hover feedback for sidebar rows.
    static let hoverTransition: TimeInterval = 0.1
    /// Expanding or collapsing a sidebar disclosure group.
    static let disclosureTransition: TimeInterval = 0.16
    /// Updating an address field's determinate loading fill.
    static let loadingProgressTransition: TimeInterval = 0.18
    /// Selecting a choice within an onboarding flow.
    static let selectionTransition: TimeInterval = 0.15
    /// A color popping into or out of a color well's gradient, and the
    /// others moving to where harmony puts them beside it.
    static let colorPopTransition: TimeInterval = 0.3
    /// Applying or removing the persistent visual state of a drag source.
    static let dragSourceTransition: TimeInterval = 0.15
    /// Shifting neighbouring sidebar rows and gaps to follow a live drag:
    /// long enough that rows still glide the last of the way once the frame
    /// that moves them reaches the screen.
    static let dragReorderTransition: TimeInterval = 0.22
    /// The sidebar's selection moving from the row it left to the row it
    /// took, or into the pill at the list's edge and back: long enough to
    /// follow with the eye.
    static let selectionGlideTransition: TimeInterval = 0.26
    /// Aligning a programmatically selected item within a scrolling picker.
    static let scrollAlignmentTransition: TimeInterval = 0.2
    /// A mouse wheel's tick easing a list to where it scrolls. Ticks that come
    /// sooner run on together as one scroll.
    static let wheelScrollTransition: TimeInterval = 0.18
    /// Handing visible content from the start page to a destination page.
    static let contentNavigationTransition: TimeInterval = 0.3
    /// Settling an interactive horizontal Space swipe.
    static let spaceSwipeTransition: TimeInterval = 0.20
    /// An address field's contents popping out as the field shows another
    /// Space.
    static let addressSwapOutTransition: TimeInterval = 0.1
    /// The next Space's contents popping into the field.
    static let addressSwapInTransition: TimeInterval = 0.28
    /// A control fading between enabled and disabled, or between two of its
    /// symbols, such as reload and stop.
    static let controlStateTransition: TimeInterval = 0.18
    /// How long a load runs before reload turns into stop, so a load that is
    /// over at once, such as one a change of Space starts, never flashes
    /// stop.
    static let stopSymbolDelay: Duration = .milliseconds(200)
    /// How long something loads before its loading cue shows, such as a
    /// page's shimmer, so a load that is over at once never flashes it.
    static let loadingCueDelay: Duration = .milliseconds(180)
    /// Shaking a control to show a swipe has nowhere further to go.
    static let boundaryShakeTransition: TimeInterval = 0.3
    /// Fading a page in where Reduce Motion stills a slide.
    static let reducedMotionFadeTransition: TimeInterval = 0.15
    /// Growing a held link's Peek out of the link.
    static let peekEntranceTransition: TimeInterval = 0.2
    /// Presenting Peek inside a Quick Window, and fading in the ground behind a
    /// Mac Peek.
    static let quickPeekEntranceTransition: TimeInterval = 0.22
    /// Revealing initial Peek web content after its first commit.
    static let contentRevealTransition: TimeInterval = 0.12
    /// Updating a favicon-derived palette or comparable content state.
    static let paletteTransition: TimeInterval = 0.14
    /// Revealing or hiding recovery details after a navigation failure.
    static let recoveryTransition: TimeInterval = 0.14
    /// Updating the loaded state rendered inside a pinned-tab tile, or a
    /// comparable state glyph in browser chrome.
    static let contentStateTransition: TimeInterval = 0.16
    /// Presenting transient confirmation feedback in browser chrome.
    static let feedbackPresentationTransition: TimeInterval = 0.16
    /// Dismissing a Peek card back into browser chrome.
    static let peekDismissalTransition: TimeInterval = 0.16
    /// Expanding a Peek card into a full tab before handing off the page.
    static let peekExpandTransition: TimeInterval = 0.26
    /// Shrinking a Peek's card into the preview above its link menu, and back.
    static let peekLinkMenuTransition: TimeInterval = 0.26
    /// Revealing one destination in the utility fan.
    static let utilityFanRevealTransition: TimeInterval = 0.3
    /// The window crossfading into the Space manager, the window's own view
    /// shrinking away as the Space manager grows in, and back.
    static let spaceManagerCrossfadeTransition: TimeInterval = 0.35
    /// A Space's settings fading from beside its card.
    static let spaceManagerGatherTransition: TimeInterval = 0.12
    /// The Space manager's cards sliding in from the window's trailing edge.
    static let spaceBoardDealTransition: TimeInterval = 0.55
    /// How long after the card before it each of the Space manager's cards
    /// starts to slide in.
    static let spaceBoardDealStagger: TimeInterval = 0.03
    /// How long a Space's card takes to slide to the Space manager's first
    /// place for its settings, as the other cards drop away below the board.
    static let spaceManagerFocusTransition: TimeInterval = 0.45
    /// How long the Space's settings wait to appear beside its card, until
    /// the card is well on its way.
    static let spaceManagerSettingsDelay: TimeInterval = 0.12
    /// One half of the reload feedback cycle.
    static let reloadFeedbackPhaseDuration: Duration = .milliseconds(120)
    /// SwiftUI animation APIs express the reload phase in seconds.
    static let reloadFeedbackPhaseSeconds: TimeInterval = 0.12

    static var step: Animation { .snappy(duration: stepTransition) }
    /// Moving from one onboarding step to the next.
    static var onboardingStep: Animation { .snappy(duration: onboardingStepTransition) }
    static let onboardingStepTransition: TimeInterval = 0.26
    /// Uses SwiftUI's native snappy curve for onboarding presentation state.
    static var onboardingPresentation: Animation { .snappy(duration: onboardingPresentationTransition) }
    static let onboardingPresentationTransition: TimeInterval = 0.3
    /// The cross-fade to a field the person's choice changed.
    static var onboardingBackdropChange: Animation { .easeInOut(duration: onboardingBackdropChangeFade) }
    static let onboardingBackdropChangeFade: TimeInterval = 0.25
    /// The welcome's sheet giving way to the steps: sliding from the whole
    /// window to a third of it as the window setup builds comes in beside it.
    static var onboardingSheet: Animation { .smooth(duration: onboardingSheetTransition) }
    static let onboardingSheetTransition: TimeInterval = 0.4
    /// Setup handing over to Crest: a phone's steps sliding away, an iPad's
    /// copy growing to fill the screen.
    static var onboardingHandOver: Animation { .smooth(duration: onboardingHandOverTransition) }
    static let onboardingHandOverTransition: TimeInterval = 0.32
    static var press: Animation { .easeOut(duration: pressFeedback) }
    static var developerPress: Animation { .snappy(duration: developerPressFeedback) }
    static var surface: Animation { .easeInOut(duration: surfaceTransition) }
    static var collection: Animation { .snappy(duration: collectionTransition) }
    static var dragPreview: Animation { .smooth(duration: dragPreviewTransition) }
    static var navigation: Animation { .snappy(duration: navigationTransition) }
    static var chrome: Animation { .smooth(duration: chromeTransition) }
    static var sidebarMorph: Animation {
        .smooth(duration: sidebarMorphTransition)
    }
    static var sidebarDockApproach: Animation {
        .smooth(duration: sidebarDockApproachTransition)
    }
    static var sidebarDockAttachment: Animation {
        .smooth(duration: sidebarDockAttachmentTransition)
    }
    static var sidebarRetreat: Animation {
        .smooth(duration: sidebarRetreatTransition)
    }
    static var floatingPane: Animation { .smooth(duration: floatingPaneTransition) }
    static var toolbar: Animation { .snappy(duration: toolbarTransition) }
    static var dismissal: Animation { .easeOut(duration: dismissalTransition) }
    static var hover: Animation { .easeInOut(duration: hoverTransition) }
    static var disclosure: Animation { .snappy(duration: disclosureTransition) }
    static var loadingProgress: Animation {
        .smooth(duration: loadingProgressTransition)
    }
    static var selection: Animation { .easeInOut(duration: selectionTransition) }
    static var colorPop: Animation { .spring(duration: colorPopTransition, bounce: 0.3) }
    /// A change of customization style or Space icons, cross-fading the
    /// looks and marks it changes.
    static var styleChange: Animation { .easeInOut(duration: styleChangeTransition) }
    static var dragSource: Animation { .snappy(duration: dragSourceTransition) }
    static var scrollAlignment: Animation {
        .snappy(duration: scrollAlignmentTransition, extraBounce: 0)
    }
    /// The sidebar's selection moving between rows and pinned tabs.
    static var selectionGlide: Animation { .spring(selectionGlideSpring) }
    static var contentNavigation: Animation {
        .snappy(duration: contentNavigationTransition, extraBounce: 0.04)
    }
    static var spaceSwipe: Animation {
        .snappy(duration: spaceSwipeTransition, extraBounce: 0)
    }
    /// The change of Space that swaps an address field's contents, moving
    /// what stays, such as the address as the controls beside it come and
    /// go.
    static var addressSwap: Animation { .snappy(duration: addressSwapInTransition) }
    /// The old Space's address and site controls popping out of the field.
    static var addressSwapOut: Animation { .easeIn(duration: addressSwapOutTransition) }
    /// The new Space's popping in, starting as the old ones finish.
    static var addressSwapIn: Animation {
        .spring(duration: addressSwapInTransition, bounce: 0.25).delay(addressSwapOutTransition * 0.7)
    }
    static var controlState: Animation { .easeInOut(duration: controlStateTransition) }
    /// The fade Reduce Motion keeps in place of a slide. Unlike the other
    /// roles it is meant for Reduce Motion, so it is used as it is.
    static var reducedMotionFade: Animation {
        .easeInOut(duration: reducedMotionFadeTransition)
    }
    static var peekEntrance: Animation {
        .spring(duration: peekEntranceTransition, bounce: 0.2)
    }
    static var quickPeekEntrance: Animation {
        .spring(quickPeekEntranceSpring)
    }
    static var contentReveal: Animation {
        .easeOut(duration: contentRevealTransition)
    }
    static var palette: Animation { .easeInOut(duration: paletteTransition) }
    static var recovery: Animation { .easeInOut(duration: recoveryTransition) }
    static var contentState: Animation { .snappy(duration: contentStateTransition) }
    static var feedbackPresentation: Animation {
        .snappy(duration: feedbackPresentationTransition)
    }
    static var peekDismissal: Animation { .snappy(duration: peekDismissalTransition) }
    static var peekExpand: Animation { .timingCurve(0.33, 1, 0.68, 1, duration: peekExpandTransition) }
    static var peekLinkMenu: Animation { .smooth(duration: peekLinkMenuTransition) }
    static var utilityFanReveal: Animation {
        .smooth(duration: utilityFanRevealTransition, extraBounce: 0.05)
    }
    static var spaceManagerFocus: Animation { .spring(spaceManagerFocusSpring) }
    /// The springs under the Peek scrim's fade, the window chrome's move as
    /// the address bar changes place, the Space manager's motions and the
    /// sidebar strip's slide to the Library, for the Mac's stage, which plays
    /// them with Core Animation rather than SwiftUI.
    static var quickPeekEntranceSpring: Spring { .smooth(duration: quickPeekEntranceTransition) }
    static var chromeSpring: Spring { .smooth(duration: chromeTransition) }
    static var spaceSwipeSpring: Spring { .snappy(duration: spaceSwipeTransition, extraBounce: 0) }
    /// The Mac sidebar list's rows coming, going and moving, and folders
    /// opening and closing, and rows making room for a lift, which its native
    /// list plays with Core Animation.
    static var collectionSpring: Spring { .snappy(duration: collectionTransition) }
    static var disclosureSpring: Spring { .snappy(duration: disclosureTransition) }
    static var dragReorderSpring: Spring { .smooth(duration: dragReorderTransition) }
    /// Comes to rest without passing the row or tile it goes to, where the
    /// selection lies still.
    static var selectionGlideSpring: Spring { .smooth(duration: selectionGlideTransition) }
    static var spaceBoardDealSpring: Spring { Spring(duration: spaceBoardDealTransition, bounce: 0.12) }
    static var spaceManagerCrossfadeSpring: Spring { .smooth(duration: spaceManagerCrossfadeTransition) }
    static var spaceManagerFocusSpring: Spring { Spring(duration: spaceManagerFocusTransition, bounce: 0.1) }
    static var reloadTurnOut: Animation {
        .easeOut(duration: reloadFeedbackPhaseSeconds)
    }
    static var reloadTurnIn: Animation {
        .easeIn(duration: reloadFeedbackPhaseSeconds)
    }
}
