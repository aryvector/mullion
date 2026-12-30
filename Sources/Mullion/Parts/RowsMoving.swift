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
        /// Hands the move to the app, which makes the change itself. False where the rows stand there already.
        var hands: (@MainActor (_ places: IndexSet, _ gap: Int) -> Bool)?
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
        if let hands = moves.hands {
            guard hands(places, gap) else { return false }
            // Only what the app selected by now is known of the change it made.
            if picked.rows != places, let first = picked.rows.first { wentTo(first) }
            return true
        }
        var now: IndexSet?
        func work() {
            now = moves.move(places, gap)
            guard let now else { return }
            (anchor, lead) = (now.first, now.first)
            select(now, lead: now.first)
        }
        step(Words.moveRows) { work() }
        guard let first = now?.first else { return false }
        wentTo(first)
        return true
    }

    private func wentTo(_ place: Int) {
        reveal(place)
        surface?.say(Words.movedTo(source.told?(place).value ?? Words.place(place + 1, of: count)))
    }

    // shortcut: rows are dragged inside their own window: give the drag to the system when a panel that floats has to take
    // them.
    func dragRows(to point: CGPoint) {
        guard var drag, let surface, pitch > 0 else { return }
        let spot = onSurface(point)
        // In a scrolled area the rows reach on under what stands beside it.
        let isInside = frame.intersection(surface.view(of: self)).contains(spot)
        // CONTROLS, "Empty state": "When the area can take a drop, the whole area takes it." Over a part that takes
        // the rows they go to no gap. The rows of a tree are no places in a list of the app's: no part takes them.
        var isTaken = false
        let isUnderWay = drag.gap != nil || surface.carried != nil
        let distance = hypot(point.x - drag.start.x, point.y - drag.start.y)
        let isFar = isUnderWay || distance >= surface.look.theme[.space2]
        // Rows under each other go nowhere by a move aside; things side by side do.
        let gone = hasColumns ? distance : abs(point.y - drag.start.y)
        let hasGone = isInside ? isUnderWay || gone >= surface.look.theme[.space2] : isFar
        // The row under the press is dragged, with the selected ones only where it is one of them.
        if hasGone, let place = pressedOne {
            pressedOne = nil
            if !picked.rows.contains(place) { pick(place, []) }
        }
        // Inside the list they go to a gap. Where they have none, what a row holds may take them, such as a folder.
        if hasGone, !isInside || source.moves == nil, !picked.rows.isEmpty, let held = picked.held {
            let places = carriedRows ?? held(picked.rows)
            carriedRows = places
            isTaken = surface.carry(.rows(places, of: name), to: spot, scrolls: false)
        } else {
            surface.callOffCarry()
        }
        // A press that barely moves is a click, until the rows went somewhere.
        if !isUnderWay, !isTaken, gone < surface.look.theme[.space2] { return }
        drag.gap = isTaken ? nil : source.moves?.gap(picked.rows, gap(at: point), 0)
        self.drag = drag
        showDrop()
        // Its own rows scroll under the drag where they have a place to go to, and so does what the drag is over. Rows that
        // can only be taken out stand still until they are.
        let step = surface.edgeStep(at: spot, of: self, .down)
        if step == 0 || step * (point.y - drag.start.y) > 0 { scrollsUnderDrag = true }
        guard scrollsUnderDrag, drag.gap != nil || surface.carried != nil else {
            surface.atEdge = nil
            return
        }
        surface.dragIsAt(spot, own: isTaken || source.moves == nil ? nil : self) { [weak self] in
            guard let self, self.drag != nil else { return }
            dragRows(to: surface.local(spot, in: self))
        }
    }

    func dropRows() {
        let gap = drag?.gap
        carryAnew()
        (drag, carriedRows) = (nil, nil)
        surface?.atEdge = nil
        showDrop()
        if let place = pressedOne {
            pressedOne = nil
            pick(place, pressedHeld)
        }
        if surface?.letGo() != true, let gap, let moves = source.moves { carry(picked.rows, to: gap, moves) }
    }

    /// The list may have changed since the pointer moved: what is dragged is at other places now, or gone.
    func carryAnew() {
        guard drag != nil, surface?.carried != nil, carriedRows == nil, let held = picked.held else { return }
        if picked.rows.isEmpty { surface?.callOffCarry() }
        surface?.carried?.what = .rows(held(picked.rows), of: name)
    }

    /// Escape while rows are dragged: they stay where they were. False when none was dragged.
    func callOffDrag() -> Bool {
        let wasDragged = drag?.gap != nil || surface?.carried != nil
        (drag, pressedOne, carriedRows) = (nil, nil, nil)
        surface?.atEdge = nil
        surface?.callOffCarry()
        showDrop()
        return wasDragged
    }

    /// A line at the gap the dragged rows would go to: over the row after it, or under the last row. Among columns it stands
    /// before the thing after it, or after the last.
    private func showDrop() {
        let (gap, count) = (drag?.gap, count)
        let aside: (RowNode.Drop, RowNode.Drop) = surface?.mirrored == true ? (.right, .left) : (.left, .right)
        let (before, after) = hasColumns ? aside : (.above, .below)
        for (place, row) in rows {
            row.drop = place == gap ? before : (gap == count && place == count - 1 ? after : nil)
        }
    }
}

extension ListValue {
    /// The moves of a collection that shows this list in its own order. `allowed` is asked each time. With `onMove` the app
    /// makes the change.
    func moves(
        when allowed: @escaping @MainActor () -> Bool = { true }, onMove: (@MainActor (IndexSet, Int) -> Void)? = nil
    ) -> RowsNode.Moves {
        var moves = RowsNode.Moves(
            gap: { [weak self] places, wanted, step in
                guard let self, allowed(), let first = places.first, let last = places.last else { return nil }
                let gap = step < 0 ? first - 1 : (step > 0 ? last + 2 : wanted)
                return (0...rows.count).contains(gap) ? gap : nil
            },
            move: { [weak self] places, gap in self?.move(places, toGap: gap) })
        guard let onMove else { return moves }
        moves.hands = { [weak self] places, gap in
            guard self?.went(places, toGap: gap) != nil else { return false }
            onMove(places, gap)
            return true
        }
        return moves
    }
}
