import SwiftUI

/// Where the stage puts the page and the sidebar for one place of the
/// sidebar.
struct BrowserShellStagePlacement: Equatable {
    // MARK: - Variables

    let presentation: BrowserSidebarPresentation
    let width: CGFloat
    let edge: HorizontalEdge

    // MARK: - Actions - Layout

    /// The width the page leaves the sidebar on its side.
    var reserve: CGFloat {
        presentation.reservedWidth(for: width)
    }

    /// The place the sidebar draws itself in here: where it shows, or, put
    /// away, where it last showed, `shown`.
    func drawnPresentation(lastShown shown: BrowserSidebarPresentation) -> BrowserSidebarPresentation {
        presentation.showsSidebar ? presentation : shown
    }

    /// The width of a sidebar drawn as `drawn`, with the margin a floating
    /// card keeps around it.
    func region(drawnAs drawn: BrowserSidebarPresentation) -> CGFloat {
        drawn == .docked ? width : BrowserSidebarPresentation.floatingHoverRegionWidth(sidebarWidth: width)
    }

    /// How far a floating sidebar's shadow reaches past its card edge, so
    /// sliding the sidebar away clears the shadow from the page before the
    /// carrier hides.
    private static var floatingShadowClearance: CGFloat {
        CrestElevation.floatingSidebar.radius * 2 + abs(CrestElevation.floatingSidebar.x)
    }

    /// How far a sidebar drawn as `drawn` moves past its edge when put away:
    /// its whole region, plus the shadow reach when drawn as a floating card.
    func awayDistance(drawnAs drawn: BrowserSidebarPresentation) -> CGFloat {
        let base = region(drawnAs: drawn)
        return drawn == .floating ? base + Self.floatingShadowClearance : base
    }

    /// How far a sidebar drawn as `drawn` stands out past its edge: nothing
    /// while it shows, its whole away distance while it is put away.
    func retreat(drawnAs drawn: BrowserSidebarPresentation) -> CGFloat {
        presentation.showsSidebar ? 0 : awayDistance(drawnAs: drawn)
    }

    /// Whether the sidebar lies along the window's left in `direction`.
    func liesOnLeft(in direction: LayoutDirection) -> Bool {
        (edge == .leading) == (direction == .leftToRight)
    }
}
