import SwiftUI

/// Everything the lists of one Space's sidebar draw from and act through, the
/// same for every row of that Space: the Space and the window as the read
/// model keeps them, the images tabs wear, and the collaborators a row acts
/// through. A row reads what it shows from its own objects, so the context
/// never changes while the Space stays on screen.
///
/// Two contexts are equal when they name the same objects. The actions a
/// context carries reach only those objects and the Space's identity, which
/// is why comparing them is not needed: SwiftUI leaves a row alone when its
/// parent hands it the same objects again.
struct BrowserSidebarListContext {
    // MARK: - Variables

    let space: SpaceModel
    let window: WindowStateModel
    let favicons: FaviconAssets
    let browser: BrowserStore
    let spaceAccess: BrowserSpaceAccessController
    let pageAccess: BrowserSidebarPageAccess
    let tabActions: BrowserSidebarTabActions
    /// What the rows answer; a copy drawn elsewhere, as in a folder's preview
    /// card, can answer less.
    var capabilities: BrowserInteractionCapabilities
    /// The namespace each section's rows anchor the page they open in, where
    /// the shell anchors that section's rows at all.
    var promotionNamespaces: [TabPlacement: Namespace.ID] = [:]
    /// What opening a tab means to the host. The rows decide *whether*; the
    /// host decides what appears.
    let select: (UUID) -> Void
    /// How a saved or pinned tab gets back to the page it was saved from, where
    /// the host offers it.
    var restoreSavedLocation: ((UUID) -> Void)? = nil
    /// Whether the rows stand for the Space as its sidebar would with the
    /// window showing it, while the window shows another: they act on it, and
    /// show the tab it would show. The Space manager draws every Space so.
    var actsAsShown = false
    /// Whether the saved tabs show though the Space keeps them folded: where
    /// the list stands without the Space's title, the one thing that unfolds
    /// them.
    var alwaysShowsSavedTabs = false
    /// What the Space's title offers, where the list stands without it and
    /// the seam over the open tabs offers it instead.
    var titleActions: BrowserSpaceHeaderActions?

    /// The Space as the actions name it. A Space keeps its profile while it is
    /// on screen; a new profile is a new page.
    @MainActor var assignment: BrowserSpaceRuntimeAssignment {
        BrowserSpaceRuntimeAssignment(spaceID: space.id, profileID: space.profileID)
    }

    @MainActor var profileID: UUID { space.profileID }

    // MARK: - Actions - Reading

    /// Whether the list shows the Space's saved tabs: unfolded, or where
    /// nothing folds them. Reading it observes the Space's settings.
    @MainActor var showsSavedTabs: Bool { alwaysShowsSavedTabs || space.settings.isSavedTabsExpanded }

    /// The namespace the rows of `section` anchor their pages in.
    func promotionNamespace(for section: TabPlacement) -> Namespace.ID? {
        promotionNamespaces[section]
    }

    /// Whether the tab holds a resident page in this window. Reading it
    /// observes the page layer's residency.
    @MainActor func isLoaded(_ tabID: UUID) -> Bool {
        pageAccess.containsResidentPage(tabID)
    }

    /// Whether another page shares the tab's page as a tab. Reading it
    /// observes the page's sharing.
    @MainActor func isSharedAsTab(_ tabID: UUID) -> Bool {
        pageAccess.isSharedAsTab(runtimeAssignment(of: tabID))
    }

    /// Whether the tab's page shares another tab. Reading it observes the
    /// page's sharing.
    @MainActor func isSharingTab(_ tabID: UUID) -> Bool {
        pageAccess.isSharingTab(runtimeAssignment(of: tabID))
    }

    /// Whether the tab's page takes part in tab sharing: shared by another
    /// page, or sharing another tab with the site it shows.
    @MainActor func takesPartInTabSharing(_ tabID: UUID) -> Bool {
        let assignment = runtimeAssignment(of: tabID)
        return pageAccess.isSharedAsTab(assignment) || pageAccess.isSharingTab(assignment)
    }

    /// Whether the window shows this Space, unlocked, so its rows may act.
    @MainActor var isCurrentAndUnlocked: Bool {
        isCurrent(assignment)
    }

    /// Whether the window shows the Space `assignment` names, or the rows act
    /// as though it did, unlocked, with the same profile, so a row drawn for
    /// it may act. A row captures its assignment when it draws; a profile
    /// replaced since refuses it. Reading it observes which Space the window
    /// shows, the Space's membership and profile, and the Space's lock.
    @MainActor func isCurrent(_ assignment: BrowserSpaceRuntimeAssignment) -> Bool {
        guard window.shownSpaceID == assignment.spaceID || actsAsShown && assignment.spaceID == space.id,
            browser.spaceModel(assignment.spaceID) === space,
            space.profileID == assignment.profileID
        else { return false }
        return !spaceAccess.isLocked(space)
    }

    /// Whether a row drawn for the tab `assignment` names may act on it: the
    /// window shows its Space, unlocked, and the Space's sidebar still shows
    /// the tab, as one it holds or a pinned tab its group shares.
    @MainActor func isTabCurrent(_ assignment: BrowserTabRuntimeAssignment) -> Bool {
        isCurrent(BrowserSpaceRuntimeAssignment(spaceID: assignment.spaceID, profileID: assignment.profileID))
            && space.shownTab(assignment.tabID) != nil
    }

    // MARK: - Actions - Tabs

    /// Whether the rows show the tab as the one on show: the window shows it,
    /// or, for rows that act as though the window showed their Space, it is
    /// the tab the Space would show, or with it in a split. Reading it
    /// observes the window's slot for the tab, as rows always did.
    @MainActor func shows(_ tabID: UUID) -> Bool {
        if window.shownTabIDs.contains(tabID) { return true }
        guard actsAsShown, window.shownSpaceID != space.id, let selected = browser.selectedTabID(in: space.id)
        else { return false }
        if selected == tabID { return true }
        guard let group = space.tabs.model(selected)?.splitGroupID else { return false }
        return space.tabs.model(tabID)?.splitGroupID == group
    }

    /// The tab at the other end of the tab sharing the tab's page takes part
    /// in, when Crest knows it and the Space holds it.
    @MainActor func tabSharingCounterpart(of tabID: UUID) -> TabStateModel? {
        pageAccess.tabSharingCounterpartID(runtimeAssignment(of: tabID)).flatMap { space.shownTab($0) }
    }

    /// Stops every tab sharing the tab's page takes part in.
    @MainActor func stopTabSharing(_ tabID: UUID) {
        pageAccess.stopTabSharing(runtimeAssignment(of: tabID))
    }

    /// The media session the tab's page publishes. Reading it observes the
    /// published sessions.
    @MainActor func mediaSession(of tabID: UUID) -> BrowserMediaSessionSnapshot? {
        pageAccess.mediaSession(runtimeAssignment(of: tabID))
    }

    /// Mutes or unmutes the sound the tab's page plays.
    @MainActor func setMuted(_ muted: Bool, of tabID: UUID) {
        pageAccess.setMuted(muted, runtimeAssignment(of: tabID))
    }

    /// The color the tab's page declares for itself, when it declares one.
    /// Reading it observes the page's theme.
    @MainActor func siteThemeAccent(of tabID: UUID) -> BrowserTabIconAccent? {
        pageAccess.siteThemeIconAccent(runtimeAssignment(of: tabID))
    }

    /// The engine's measure of the sound the tab's page plays, where its
    /// engine measures it.
    @MainActor func audioSpectrum(of tabID: UUID) -> BrowserAudioSpectrumFeed? {
        pageAccess.audioSpectrum(runtimeAssignment(of: tabID))
    }

    /// Closes a current tab for the Space this row represents.
    @MainActor func closeTab(_ tabID: UUID, matching assignment: BrowserSpaceRuntimeAssignment) {
        guard isCurrent(assignment) else { return }
        browser.closeTab(tabID, matching: assignment)
    }

    @MainActor func unload(_ tabID: UUID) {
        unload([tabID])
    }

    /// Unloads the tabs together, so their pages are asked once whether they
    /// may go.
    @MainActor func unload(_ tabIDs: [UUID]) {
        pageAccess.unloadPages(tabIDs, assignment) {}
    }

    @MainActor func pullNewIcon(_ tabID: UUID) {
        let actions = tabActions
        Task { await actions.pullNewIcon(for: tabID) }
    }

    /// The tab as the page layer names it: in this Space, with its profile.
    @MainActor private func runtimeAssignment(of tabID: UUID) -> BrowserTabRuntimeAssignment {
        BrowserTabRuntimeAssignment(tabID: tabID, spaceID: space.id, profileID: space.profileID)
    }
}

extension BrowserSidebarListContext: Equatable {
    static func == (lhs: BrowserSidebarListContext, rhs: BrowserSidebarListContext) -> Bool {
        lhs.space === rhs.space && lhs.window === rhs.window && lhs.favicons === rhs.favicons
            && lhs.browser === rhs.browser && lhs.spaceAccess === rhs.spaceAccess
            && lhs.capabilities == rhs.capabilities && lhs.promotionNamespaces == rhs.promotionNamespaces
            && (lhs.restoreSavedLocation == nil) == (rhs.restoreSavedLocation == nil)
            && lhs.actsAsShown == rhs.actsAsShown && lhs.alwaysShowsSavedTabs == rhs.alwaysShowsSavedTabs
            && (lhs.titleActions == nil) == (rhs.titleActions == nil)
    }
}
