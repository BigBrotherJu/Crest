import AppKit
import SwiftUI

extension BrowserLayoutEditorCanvas {
    // MARK: - Actions - Sizing

    /// Sizes `placement`'s piece by `grip` to reach `point` from its
    /// leading or top edge: along its run in whole columns across a row or
    /// cells down a side, growing into what is left once dragged past its
    /// largest size or to the end of its row or column; and across a wide
    /// side in whole columns, taking the width it is left once it reaches
    /// the side's end, or from its trailing edge back, leaving the columns
    /// before it empty. Dragged past its least, its grabber and its chip's
    /// count turn red and the piece shakes; pushed below the pins it holds,
    /// the pins shake. A piece whose edge follows the grabber stands as long
    /// as the pointer reaches, between its least and largest sizes, each
    /// row it crosses showing as far as the edge has reached.
    func size(_ placement: Placement, by grip: BrowserLayoutEditorGrip, to point: CGPoint) {
        var piece = placement.piece
        var kept: LayoutPiece?
        var atLimit = false
        if grip.sizesRun, let span = placement.span {
            let isAcross = placement.form.isAcross
            let extent = (isAcross ? point.x - placement.frame.minX : point.y - placement.frame.minY) - gripOffset
            let reached = placement.units(in: extent)
            let units = min(max(Int(reached.rounded()), span.minimum), span.maximum)
            atLimit = reached < CGFloat(span.minimum) - 0.5
            let end = isAcross ? placement.reach.maxX : placement.reach.maxY
            let reachesEnd = (isAcross ? point.x : point.y) >= end - BrowserLayoutPlan.unit / 2
            let largest = placement.length(of: span.maximum)
            let grows = span.grows && (extent >= largest + BrowserLayoutPlan.unit / 2 || reachesEnd)
            if placement.followsGrabber, !grows {
                // Below its least the edge gives a little, then stops.
                let length = min(max(extent, placement.length(of: span.minimum) - Self.limitGive), largest)
                let shown = min(
                    max(Int((placement.units(in: length) - 0.01).rounded(.up)), span.minimum), span.maximum)
                stretch = .init(id: piece.id, length: length)
                kept = piece.sized(units: units, grows: false)
                piece = piece.sized(units: shown, grows: false)
            } else {
                stretch = nil
                piece = piece.sized(units: units, grows: grows)
            }
        }
        if grip.sizesColumns, grip.isLeading, let leading = placement.leadingColumns, let grid = placement.grid {
            // The leading edge snaps to a column's start, the trailing kept.
            let origin = placement.frame.minX - CGFloat(placement.firstColumn) * grid.pitch
            let reached = (point.x - origin) / grid.pitch
            let first = min(max(Int(reached.rounded()), leading.lowerBound), leading.upperBound)
            atLimit = atLimit || reached > CGFloat(leading.upperBound) + 0.5
            let end = placement.firstColumn + placement.columnCount
            let breadth = piece.breadth == 0 ? 0 : end - first
            let lead = first - leading.lowerBound
            piece = piece.sized(breadth: breadth, lead: lead)
            kept = kept?.sized(breadth: breadth, lead: lead)
        } else if grip.sizesColumns, let columns = placement.columns, let grid = placement.grid {
            let reached = (point.x - placement.frame.minX + grid.gap) / grid.pitch
            let count = min(max(Int(reached.rounded()), columns.lowerBound), columns.upperBound)
            atLimit = atLimit || reached < CGFloat(columns.lowerBound) - 0.5
            // One that reaches the side's far end takes what it is left,
            // as the core keeps it.
            piece = piece.sized(breadth: count)
            kept = kept?.sized(breadth: count)
        }
        // Each new size the grabber snaps to ticks once under the pointer.
        let settled = kept ?? piece
        if let snapped, snapped != settled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        snapped = settled
        draft(piece)
        let heldByPins = !atLimit && grip.sizesRun && isHeldByPins(placement, at: point)
        if (atLimit || heldByPins) != isAtLimit {
            isAtLimit = atLimit || heldByPins
            if isAtLimit {
                shake([piece.id], contents: heldByPins)
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
            placeGrips()
            placeChip()
        }
    }

    /// Splits the room the two pieces either side of `line` share where the
    /// line is dragged to `point`, snapped to quarters and thirds, each new
    /// share ticking once under the pointer.
    func share(along line: BrowserLayoutEditorShareLine, to point: CGPoint) {
        let share = line.share(at: point)
        guard share != snappedShare else { return }
        snappedShare = share
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        session.draftShare(line.first.piece, with: line.second.piece, share: share)
        placeShareLine()
    }

    /// Whether the pins `placement`'s piece holds stand it longer than its
    /// grabber at `point` reaches, as drafted now.
    private func isHeldByPins(_ placement: Placement, at point: CGPoint) -> Bool {
        guard placement.holdsPins, let drafted = measure?.frames.placement(of: placement.piece.id) else {
            return false
        }
        let isAcross = placement.form.isAcross
        let reached = (isAcross ? point.x : point.y) - gripOffset
        let end = isAcross ? drafted.frame.maxX : drafted.frame.maxY
        return reached < end - BrowserLayoutPlan.unit / 2
    }

    /// Has the session draw `piece` at its size, and draws the piece being
    /// sized as long as its edge stands, which the session's draft doesn't
    /// change between sizes.
    func draft(_ piece: LayoutPiece) {
        let drafted = session.sizing
        session.size(piece, alongRun: resizingGrip.sizesRun)
        if session.sizing == drafted, stretch != drawnStretch { place(redraws: false) }
    }

    /// The grabbers `placement`'s piece shows: each edge and corner of it
    /// that moves.
    static func grips(of placement: Placement) -> [BrowserLayoutEditorGrip] {
        BrowserLayoutEditorGrip.all.filter { $0.isOffered(by: placement) }
    }
}
