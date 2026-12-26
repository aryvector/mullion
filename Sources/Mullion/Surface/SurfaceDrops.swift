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

extension Surface {
    /// The nearest part around a point that takes this, and what letting go there will do.
    private func taker(of what: Dragged, at point: CGPoint) -> (node: Node, hint: String)? {
        guard let start = node(at: point) else { return nil }
        for node in sequence(first: start, next: \.parent) {
            if let hint = node.dropHint(Drop(what, at: local(point, in: node), held: held)) { return (node, hint) }
        }
        return nil
    }

    /// Something is dragged to this point of the surface. True where a part takes it.
    @discardableResult func carry(_ what: Dragged, to point: CGPoint) -> Bool {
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
        carried = nil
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
        if let carried { carry(carried.what, to: carried.point) } else { (pressed as? CustomNode)?.heldChanged() }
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
