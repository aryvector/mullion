import CoreGraphics
import Foundation

// Rows that the user moves (CONTROLS, "Collections": "Dragging rows to reorder or move them is on when the
// app allows it. The same is offered as "move up" and "move down" commands").
extension RowsNode {
    /// How the rows of one collection are moved.
    struct Moves {
        /// The gap these rows can go to that is nearest to `wanted`. A gap is named by the row after it, from
        /// 0 to the count. With a step of -1 or 1 it is the next gap before or after the rows instead. Nil
        /// where there is none.
        var gap: @MainActor (_ places: IndexSet, _ wanted: Int, _ step: Int) -> Int?
        /// Puts the rows before the row at `gap`, and answers where they are then. Nil, and no change, where
        /// they stand there already.
        var move: @MainActor (_ places: IndexSet, _ gap: Int) -> IndexSet?
    }

    /// The commands "move up" and "move down": the selected rows go one place up or down, side by side.
    /// False where they cannot, and then the key is not taken.
    func shift(by step: Int) -> Bool {
        let places = picked.rows
        guard edited == nil, let moves = source.moves, let gap = moves.gap(places, 0, step) else { return false }
        return carry(places, to: gap, moves)
    }

    /// True where "move up" or "move down" has rows to move and a place for them.
    func canShift(by step: Int) -> Bool { edited == nil && source.moves?.gap(picked.rows, 0, step) != nil }

    /// Moves the rows, as one step of undo with what is selected. False for a gap they stand at already.
    @discardableResult private func carry(_ places: IndexSet, to gap: Int, _ moves: Moves) -> Bool {
        var now: IndexSet?
        func work() {
            now = moves.move(places, gap)
            guard let now else { return }
            (anchor, lead) = (now.first, now.first)
            select(now, lead: now.first)
        }
        step(Words.moveRows) { work() }
        guard let first = now?.first else { return false }
        reveal(first)
        surface?.say(Words.movedTo(source.told?(first).value ?? Words.place(first + 1, of: count)))
        return true
    }

    // shortcut: a drag moves the row that was pressed, since a press selects it alone; several rows are
    // moved together with the commands. Hold the selection on a press on a selected row when that is asked for.
    // The rows do not scroll under a drag that reaches an edge: the wheel scrolls them meanwhile.
    func dragRows(to point: CGPoint) {
        guard var drag, let moves = source.moves, let surface, pitch > 0 else { return }
        // CONTROLS, "Empty state": "When the area can take a drop, the whole area takes it, and the outline
        // turns to `color.accent` while something is dragged over." Over such an area the rows go to no gap.
        // The rows of a tree are no places in a list of the app's: no area takes them.
        let pointed = picked.held == nil ? nil : surface.node(at: onSurface(point))
        let under = pointed.flatMap {
            sequence(first: $0, next: \.parent).first { ($0 as? EmptyStateNode)?.drop != nil }
        }
        // A press that barely moves is a click, until the rows went somewhere.
        let started = drag.gap != nil || dropArea != nil || under != nil
        if !started, abs(point.y - drag.start.y) < surface.look.theme[.space2] { return }
        aim(at: under as? EmptyStateNode)
        let wanted = Int(((point.y + offset) / pitch).rounded())
        drag.gap = dropArea == nil ? moves.gap(picked.rows, min(max(wanted, 0), count), 0) : nil
        self.drag = drag
        showDrop()
    }

    private func aim(at area: EmptyStateNode?) {
        guard area !== dropArea else { return }
        dropArea?.isTarget = false
        area?.isTarget = true
        dropArea = area
    }

    func dropRows() {
        let (gap, area) = (drag?.gap, dropArea)
        drag = nil
        aim(at: nil)
        showDrop()
        if let take = area?.drop?.take, let held = picked.held { return take(name, held(picked.rows)) }
        if let gap, let moves = source.moves { carry(picked.rows, to: gap, moves) }
    }

    /// Escape while rows are dragged: they stay where they were. False when none was dragged.
    func callOffDrag() -> Bool {
        let wasDragged = drag?.gap != nil || dropArea != nil
        drag = nil
        aim(at: nil)
        showDrop()
        return wasDragged
    }

    /// A line at the gap the dragged rows would go to: over the row after it, or under the last row.
    private func showDrop() {
        let (gap, count) = (drag?.gap, count)
        for (place, row) in rows {
            row.drop = place == gap ? .above : (gap == count && place == count - 1 ? .below : nil)
        }
    }
}

extension ListValue {
    /// The moves of a collection that shows this list in its own order. `allowed` is asked each time.
    func moves(when allowed: @escaping @MainActor () -> Bool = { true }) -> RowsNode.Moves {
        RowsNode.Moves(
            gap: { [weak self] places, wanted, step in
                guard let self, allowed(), let first = places.first, let last = places.last else { return nil }
                let gap = step < 0 ? first - 1 : (step > 0 ? last + 2 : wanted)
                return (0...rows.count).contains(gap) ? gap : nil
            },
            move: { [weak self] places, gap in self?.move(places, toGap: gap) })
    }
}
