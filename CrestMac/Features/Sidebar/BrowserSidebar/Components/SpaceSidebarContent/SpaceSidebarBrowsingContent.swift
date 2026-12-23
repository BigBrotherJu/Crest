import SwiftUI

/// One Space's moving sidebar content: the pinned grid, the Space header, and
/// the scrolling tab list. Address and navigation controls stay outside it.
///
/// Everything here is composition and binding. The sections and the list are the
/// shared ones; this shell supplies scrolling chrome and the page-facing
/// closures that need the windowed card pool.
struct SpaceSidebarBrowsingContent: View {
    @Environment(BrowserSidebarInteractionState.self) private var sidebarInteraction
    @Environment(\.sidebarSpaceActsAsShown) private var actsAsShown
    /// The Space's own pieces a customized layout shows here; nil shows all.
    @Environment(\.browserLayoutSpaceParts) private var layoutParts
    @Environment(\.browserLayoutIsPicture) private var isPicture
    /// The columns the side stands on, which pieces narrower than it share.
    @Environment(\.browserLayoutGrid) private var grid
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let space: SpaceModel
    let browser: BrowserStore
    let pages: BrowserPagePool
    let spaceAccess: BrowserSpaceAccessController
    let capabilities: BrowserInteractionCapabilities
    @Binding var isSavedTabsExpanded: Bool
    let toggleSavedTabs: () -> Void
    let openNewTab: () -> Void
    let beginCreatingFolder: () -> Void
    let showHistory: () -> Void
    let tabPromotionNamespace: Namespace.ID
    let editSpace: () -> Void
    let createSpace: (() -> Void)?

    /// The clear-current-tabs control appears while a pointer rests anywhere
    /// over the list. Kept in an observable leaf box so pointer entry/exit
    /// updates only the seam rather than rebuilding the whole Space column.
    @State private var tabListHover = BrowserSidebarTabListHover()
    /// What the pinned tiles and the list's rows draw of the selection the
    /// list moves between them.
    @State private var selectionStage = BrowserSidebarSelectionStage()

    /// Whether the list lends its selection to the layout's pinned tabs,
    /// which it moves to and from them wherever they stand: in a customized
    /// side of the window, never in the layout editor's picture of one.
    private var lendsSelection: Bool {
        guard let layoutParts, layoutParts.side != nil else { return false }
        return !layoutParts.isPicture && !isPicture
    }

    var body: some View {
        if let listContext {
            content(listContext)
                .onChange(of: lendsSelection, initial: true) { _, lends in
                    if lends {
                        sidebarInteraction.lend(selectionStage, for: space.id)
                    } else {
                        sidebarInteraction.takeBack(selectionStage, for: space.id)
                    }
                }
                .onDisappear { sidebarInteraction.takeBack(selectionStage, for: space.id) }
        }
    }

    @ViewBuilder
    private func content(_ listContext: BrowserSidebarListContext) -> some View {
        let hasPinnedTabs = !listContext.space.pinSource.sidebar.section(.pinned).isEmpty
        if let layoutParts {
            // A customized layout's order, with what it places among the
            // Space's own pieces standing between them, and those narrower
            // than the side side by side over their columns.
            ForEach(layoutParts.lines(columns: grid.count)) { line in
                if line.isWhole(of: grid.count) {
                    item(line.places[0].item, layoutParts, listContext, hasPinnedTabs: hasPinnedTabs)
                } else {
                    BrowserLayoutLineFit(line: line, grid: grid) {
                        ForEach(line.places) { place in
                            VStack(spacing: 0) {
                                item(place.item, layoutParts, listContext, hasPinnedTabs: hasPinnedTabs)
                            }
                            .environment(\.browserLayoutColumns, place.columns)
                        }
                    }
                }
            }
            if !layoutParts.growsDown {
                Spacer(minLength: 0)
            }
        } else {
            pinnedSection(listContext, hasPinnedTabs: hasPinnedTabs)
            titledList(listContext)
        }
    }

    /// The Space's tabs under its title, which folds the saved ones away, or
    /// alone where the layout hides it.
    @ViewBuilder private func titledList(_ listContext: BrowserSidebarListContext) -> some View {
        if showsTitle {
            header.fixedSize(horizontal: false, vertical: true)
                .modifier(SpaceSidebarBandPart(id: .title, sharing: .none, space: space))
        }
        list(listContext)
            .modifier(SpaceSidebarBandPart(id: .tabs, sharing: .none, space: space))
    }

    /// Whether the tabs stand under the Space's title: always, unless the
    /// layout hides it.
    private var showsTitle: Bool { layoutParts?.context.plan.showsSpaceTitle ?? true }

    /// `item` of the layout's parts: the Space's own piece, or what the
    /// layout places among them.
    @ViewBuilder
    private func item(
        _ item: LayoutItem, _ layoutParts: BrowserLayoutSpaceParts, _ listContext: BrowserSidebarListContext,
        hasPinnedTabs: Bool
    ) -> some View {
        if let piece = layoutParts.spacePiece(item), !piece.kind.role.sizesToPins {
            part(piece, listContext, hasPinnedTabs: hasPinnedTabs)
        } else {
            BrowserLayoutSpaceItem(
                space: space, item: item, parts: layoutParts, isShown: browser.shownSpace?.id == space.id)
        }
    }

    /// The Space's own `piece`. The open tabs stand as tall as their rows
    /// where they don't grow.
    @ViewBuilder
    private func part(_ piece: LayoutPiece, _ listContext: BrowserSidebarListContext, hasPinnedTabs: Bool)
        -> some View
    {
        switch BrowserLayoutRole(piece.kind.role) {
        case .pinnedTiles:
            // The pins stand in the sidebar's rows, as many as the piece's
            // rows hold, or every pin while it grows; the layout editor
            // stands it at its whole size.
            pinnedSection(listContext, hasPinnedTabs: hasPinnedTabs)
                .environment(
                    \.browserPinnedTabArrangement,
                    BrowserPinnedTabArrangement(
                        holds: piece.grows ? nil : Int(piece.units),
                        showsPlaces: layoutParts?.context.isInEditor ?? false))
        case .tabList:
            if let height = BrowserLayoutPlan.rowsHeight(of: piece) {
                // The title keeps its row; the list takes the rest and
                // scrolls under it.
                VStack(spacing: 0) {
                    titledList(listContext)
                }
                .frame(height: height, alignment: .top)
            } else {
                titledList(listContext)
            }
        case .windowControls, .command, .addressField, .pinnedCells, .spaceSwitcher, .spaceSelector, .widgetDeck,
            .emptyRoom:
            // The Space's own pins stand in the layout's side, which draws
            // them; nothing else is the Space's own.
            EmptyView()
        }
    }

    private func pinnedSection(_ listContext: BrowserSidebarListContext, hasPinnedTabs: Bool) -> some View {
        // The section keeps its room while it shows anything: its pins, the
        // drop zone a carried tab opens where it has none, or the layout
        // editor's places.
        let standsOpen =
            hasPinnedTabs || layoutParts?.context.isInEditor == true
            || (!capabilities.supportsTouch && sidebarInteraction.carriesTab)
        return BrowserPinnedTabsDropSection(context: listContext)
            .equatable()
            .environment(\.browserSidebarSelectionStage, selectionStage)
            .padding(.horizontal, BrowserSidebarMetrics.layerInset)
            // The selected pin's glow slides under the address field or the
            // pinned extensions above rather than holding space of its own. A
            // row's band right above keeps that room itself.
            .padding(.top, standsOpen && layoutParts?.followsBand != true ? BrowserSidebarMetrics.topSectionGap : 0)
            .padding(.bottom, standsOpen ? BrowserSidebarMetrics.pinnedTabsBottomGap : 0)
            .animation(CrestMotion.dragSource.unlessReducingMotion(reduceMotion), value: standsOpen)
            // A short window takes its height from the tab list below, never
            // from the pinned tabs, which would ride up into the address field.
            .fixedSize(horizontal: false, vertical: true)
            // The pager holds these still while it slides to a Space that
            // shows them alike.
            .modifier(SpaceSidebarBandPart(id: .pinnedTabs, sharing: .pins, space: space))
            // Icons stay above the moving selection and below the extension
            // strip. The Space draws the tile backgrounds behind the list.
            .zIndex(0.5)
    }

    private var header: some View {
        BrowserSpaceHeader(
            space: space,
            isPrivateBrowsing: browser.isPrivateBrowsing,
            isSavedTabsExpanded: $isSavedTabsExpanded,
            capabilities: capabilities,
            actions: titleActions
        )
    }

    /// What the Space's title offers, or the seam over its open tabs where
    /// the title is hidden.
    private var titleActions: BrowserSpaceHeaderActions {
        BrowserSpaceHeaderActions(
            openNewTab: openNewTab,
            createFolder: beginCreatingFolder,
            collapseAllFolders: { _ = tabActions.collapseAllFolders() },
            canCollapseAllFolders: { tabActions.canCollapseAllFolders },
            tidyOpenTabs: { tabActions.startTidying() },
            canTidyOpenTabs: { tabActions.canTidy },
            showHistory: showHistory,
            clearOtherTabs: { _ = tabActions.clearCurrentTabs(keepingShownTab: true) },
            clearAllTabs: { _ = tabActions.clearCurrentTabs(keepingShownTab: false) },
            toggleSavedTabs: toggleSavedTabs
        )
    }

    @ViewBuilder
    private func list(_ listContext: BrowserSidebarListContext) -> some View {
        SidebarListPane(
            context: listContext, tabListHover: tabListHover, openNewTab: openNewTab, selectionStage: selectionStage
        ) {
            BrowserSidebarBackgroundInteractionView(
                editSpace: editSpace,
                collapseAllFolders: { _ = tabActions.collapseAllFolders() },
                canCollapseAllFolders: { tabActions.canCollapseAllFolders },
                createSpace: createSpace,
                createSubSpace: browser.isPrivateBrowsing
                    ? nil
                    : { [space = listContext.space.id] in
                        do throws(Rejection) {
                            try browser.addSubSpace(after: space)
                            BrowserSpaceGroupUpdateNotice.showIfDue()
                        } catch {
                            BrowserNoticeCenter.shared.post(.failure(error.explanation))
                        }
                    }
            )
            .modifier(
                BrowserSidebarEmptySpaceNewTabGesture(
                    tabActions: tabActions,
                    openNewTab: openNewTab
                )
            )
        }
        // A layout editor's picture of the list takes no input of its own.
        .background {
            if layoutParts?.isPicture != true {
                BrowserSidebarSelectionReconciler(
                    context: listContext, interaction: sidebarInteraction)
            }
        }
        .background {
            if layoutParts?.isPicture != true {
                selectionMonitor(listContext)
            }
        }
        // What the core refused is information, not a decision: it shows in
        // the window's notice capsule and asks nothing of the person.
        .onChange(of: browser.tabMultiSelection.message) { _, message in
            guard let message else { return }
            browser.tabMultiSelection.message = nil
            BrowserNoticeCenter.shared.post(BrowserNotice(message: message, systemImage: "exclamationmark.triangle"))
        }
    }

    private func selectionMonitor(_ listContext: BrowserSidebarListContext) -> some View {
        BrowserTabSelectionMonitor(
            browser: browser, spaceAccess: spaceAccess,
            assignment: BrowserSpaceRuntimeAssignment(space: space), activate: activate,
            auxiliaryClick: { BrowserTabMiddleClickAction.perform(on: $0, in: listContext) }, actsAsShown: actsAsShown,
            ownsFocus: browser.tabMultiSelection.isEngaged && browser.tabMultiSelection.ownsKeyboardFocus)
    }

    /// The Space and this window as the read model keeps them, and what the
    /// rows act through.
    private var listContext: BrowserSidebarListContext? {
        guard let window = browser.windowModel else { return nil }
        return BrowserSidebarListContext(
            space: space, window: window, favicons: browser.core.state.favicons, browser: browser,
            spaceAccess: spaceAccess, pageAccess: pageAccess, tabActions: tabActions, capabilities: capabilities,
            promotionNamespaces: [.current: tabPromotionNamespace], select: activate,
            restoreSavedLocation: restoreSavedLocation, actsAsShown: actsAsShown, alwaysShowsSavedTabs: !showsTitle,
            titleActions: showsTitle ? nil : titleActions)
    }

    private var pageAccess: BrowserSidebarPageAccess {
        BrowserSidebarPageAccess(pages: pages, browser: browser, spaceAccess: spaceAccess)
    }

    private var tabActions: BrowserSidebarTabActions {
        var actions = BrowserSidebarTabActions(
            assignment: BrowserSpaceRuntimeAssignment(space: space),
            browser: browser, reorderState: sidebarInteraction.sidebarReorderState,
            pages: pages,
            spaceAccess: spaceAccess
        )
        actions.actsAsShown = actsAsShown
        return actions
    }

    /// Selection and presentation in the one order that works: the page a
    /// shell brings on screen is whichever one the session now points at.
    private func activate(_ tabID: UUID) {
        guard bringUpSpace() else { return }
        browser.tabMultiSelection.click(
            tabID,
            units: BrowserSidebarSelection.itemUnits(in: browser))
        // Select the tab before presenting its page.
        browser.selectTab(tabID)
        pages.select()
    }

    /// Brings the Space up before the window shows one of its tabs, on a page
    /// that stands for a Space the window doesn't show. Answers whether the
    /// tab may show.
    private func bringUpSpace() -> Bool {
        guard actsAsShown, browser.selectedSpaceID != space.id else { return true }
        browser.selectSpace(space.id)
        return browser.selectedSpaceID == space.id
    }

    private func restoreSavedLocation(_ tabID: UUID) {
        BrowserSavedLocationRestoreAction(
            browser: browser, pages: pages, spaceAccess: spaceAccess,
            show: { assignment in
                guard bringUpSpace() else { return nil }
                browser.selectTab(assignment.tabID)
                pages.select()
                return pages.activePage(matching: assignment)
            }
        ).perform(
            BrowserTabRuntimeAssignment(
                tabID: tabID,
                spaceID: space.id,
                profileID: space.profileID
            )
        )
    }
}
