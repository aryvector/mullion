import AppKit

// What is dragged over the window: rows, something out of a custom part, and files of another app. All three go this
// one way, so that a part that takes one takes the others.

/// Something that is dragged over a surface now.
struct Carried {
    var what: Dragged
    /// Where the pointer was last, on the surface.
    var point: CGPoint
    /// The part that takes it where the pointer is, and what letting go there will do.
    weak var over: Node?
    var hint = ""
}

/// An area with something dragged at its edge: it scrolls that way, a row at a time, for as long as that rests there.
struct EdgeScroll {
    weak var area: Node?
    var point: CGPoint
    /// What the drag does at the same point once other things stand there.
    var again: @MainActor () -> Void
    var next: Beat
}

extension Surface {
    // MARK: At the edge of an area that scrolls

    /// Something dragged is at this point. Where that is by the edge of an area with more to show that way, the area
    /// scrolls after a rest, so that a drag that only passes the edge moves nothing. `own` is the area the drag came
    /// from, which scrolls also for a point beyond its edge.
    func dragIsAt(_ point: CGPoint, own: RowsNode? = nil, again: @escaping @MainActor () -> Void) {
        func can(_ node: Node, _ point: CGPoint) -> Bool { node.scrollAtEdge(point, moves: false) }
        let found = node(at: point).flatMap { start in
            sequence(first: start, next: \.parent).first { can($0, point) }.map { ($0, point) }
        }
        let beyond = own.flatMap { own -> (Node, CGPoint)? in
            let shows = own.frame.intersection(view(of: own))
            guard !shows.isEmpty else { return nil }
            let near = CGPoint(
                x: min(max(point.x, shows.minX), shows.maxX), y: min(max(point.y, shows.minY), shows.maxY))
            return can(own, near) ? (own, near) : nil
        }
        guard let (area, near) = found ?? beyond else {
            atEdge = nil
            return
        }
        let isNew = atEdge?.area !== area
        let next = isNew ? beats.after(look.theme[.motionSlow]) { [weak self] in self?.scrollAtEdge() } : atEdge?.next
        guard let next else { return }
        atEdge = EdgeScroll(area: area, point: near, again: again, next: next)
    }

    private func scrollAtEdge() {
        // The part it came from is gone, and no button of its own will end it. The system ends a drag of files.
        if pressed == nil, let carried {
            guard case .files = carried.what else { return callOffCarry() }
        }
        guard let now = atEdge, let area = now.area, area.surface === self, area.scrollAtEdge(now.point, moves: true)
        else {
            atEdge = nil
            return
        }
        atEdge?.next = beats.after(look.theme[.motionFast]) { [weak self] in self?.scrollAtEdge() }
        // The parts are where they are now before the drag asks what is under it.
        layoutSubtreeIfNeeded()
        now.again()
    }

    /// How far an area is to scroll for a point by one of its edges, along its axis: a row back or on, or not at all.
    func edgeStep(at point: CGPoint, of area: Node, _ axis: Axis) -> Double {
        let shows = area.frame.intersection(view(of: area))
        // Its far edges count too, where a point from beyond them is brought to.
        guard !shows.isEmpty, (shows.minX...shows.maxX).contains(point.x), (shows.minY...shows.maxY).contains(point.y)
        else { return 0 }
        let (at, start, end) = axis == .down ? (point.y, shows.minY, shows.maxY) : (point.x, shows.minX, shows.maxX)
        // A low area keeps a middle where a drag rests and nothing moves.
        let near = min(look.theme[.sizeTarget], (end - start) / 4)
        let step = look.theme[.sizeRow]
        return at - start < near ? -step : (end - at < near ? step : 0)
    }

    /// The nearest part around a point that takes this, and what letting go there will do.
    private func taker(of what: Dragged, at point: CGPoint) -> (node: Node, hint: String)? {
        guard let start = node(at: point) else { return nil }
        for node in sequence(first: start, next: \.parent) {
            if let hint = node.dropHint(Drop(what, at: local(point, in: node), held: held)) { return (node, hint) }
        }
        return nil
    }

    /// Something is dragged to this point of the surface. True where a part takes it.
    /// `scrolls`: false for a caller that says itself what scrolls at an edge.
    @discardableResult func carry(_ what: Dragged, to point: CGPoint, scrolls: Bool = true) -> Bool {
        endTip()
        let found = taker(of: what, at: point)
        let old = carried?.over
        carried = Carried(what: what, point: point, over: found?.node, hint: found?.hint ?? "")
        if old !== found?.node {
            old?.dropLeft()
            found?.node.dropEntered()
        }
        outlineDrop()
        show(found == nil ? .carrying : .taking)
        hintMayHaveChanged()
        if scrolls {
            dragIsAt(point) { [weak self] in
                guard let self, let carried else { return }
                carry(carried.what, to: carried.point)
            }
        }
        return found != nil
    }

    /// The button came up, or the other app's drag ended here. True when a part took what was dragged.
    @discardableResult func letGo() -> Bool {
        guard let carried else { return false }
        // The part is asked once more: what it takes may have changed since the pointer moved.
        let found = taker(of: carried.what, at: carried.point)
        if carried.over !== found?.node { carried.over?.dropLeft() }
        endCarry()
        guard let node = found?.node else { return false }
        answering += 1
        defer { answering -= 1 }
        // One step of undo, as rows that are moved are. A drop that runs a command is that command's step.
        node.step(Words.drop) { node.dropped(Drop(carried.what, at: local(carried.point, in: node), held: held)) }
        return true
    }

    /// The drag was called off, or went back to where nothing takes it: the part it was over hears that it left.
    func callOffCarry() {
        guard let carried else { return }
        carried.over?.dropLeft()
        endCarry()
    }

    private func endCarry() {
        (carried, atEdge) = (nil, nil)
        outlineDrop()
        show(over?.pointer ?? .arrow)
        hintMayHaveChanged()
    }

    /// The outline around a whole area that takes the drop. A custom part and an empty state show it themselves.
    func outlineDrop() {
        let new = carried?.over.flatMap { node in
            node.outlinesDrop ? node.frame.intersection(view(of: node)) : nil
        }
        guard new != dropBox else { return }
        let old = dropBox
        dropBox = new
        for box in [old, new] { if let box { redraw(box) } }
        // It lies over what is on layers of its own, as the mark of a dragged panel does.
        if (old == nil) != (new == nil) { coverChanged() }
    }

    /// The held keys changed while the pointer rested: what is dragged is asked about again with them.
    package override func flagsChanged(with event: NSEvent) {
        heldChanged(to: Key.Held(event.modifierFlags))
        super.flagsChanged(with: event)
    }

    func heldChanged(to new: Key.Held) {
        guard new != held else { return }
        held = new
        if let carried {
            carry(carried.what, to: carried.point, scrolls: false)
        } else {
            (pressed as? CustomNode)?.heldChanged()
        }
    }

    // MARK: Files of another app (NSDraggingInfo.h, NSDragging.h)

    /// The files of the system's drag. A drag of anything else holds none.
    private func files(of drag: any NSDraggingInfo) -> [URL] {
        let found = drag.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        // The Finder may name a file by its number: the app is given the path.
        return (found as? [NSURL] ?? []).compactMap { $0.filePathURL }
    }

    private func filesMoved(_ files: [URL], _ drag: any NSDraggingInfo) -> NSDragOperation {
        // The system sends no key press to a window of an app that is not the front one.
        held = Key.Held(NSEvent.modifierFlags)
        // With ⌘ or ⌃ held the system offers another word for it than "copy". The files stay where they are all the same.
        // A drag that offers none of these is no drop, and no hint speaks of one.
        let offered = [NSDragOperation.copy, .generic, .link].first(where: drag.draggingSourceOperationMask.contains)
        guard let offered else {
            callOffCarry()
            return []
        }
        // The pointer is the other app's to draw while it drags.
        return carry(.files(files), to: convert(drag.draggingLocation, from: nil)) ? offered : []
    }

    package override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let files = files(of: sender)
        return files.isEmpty ? [] : filesMoved(files, sender)
    }

    package override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        // Read once, as they came in: the system calls this some times a second, also while the pointer rests.
        guard case .files(let files) = carried?.what else { return [] }
        return filesMoved(files, sender)
    }

    package override func draggingExited(_ sender: (any NSDraggingInfo)?) { callOffCarry() }
    package override func draggingEnded(_ sender: any NSDraggingInfo) { callOffCarry() }
    package override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { letGo() }
}
