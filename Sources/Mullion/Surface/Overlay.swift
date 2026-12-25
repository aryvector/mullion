import AppKit

// What lies over the other parts of a surface for a while: a menu (CONTROLS, "Menu").
// shortcut: an overlay is drawn on the surface of its own window, so it cannot reach past the window's edge;
// it is moved inside, `space.2` off the edge, and where it is larger than that, shows a part of itself. A window of its own for
// it comes when a menu must be larger than its window (a tool window with a long select).

extension Surface {
    /// Shows `node` over the other parts, for the part that opened it. `place` is asked at each layout for
    /// the box the overlay would like, given the size it needs and the room there is for it; the surface moves
    /// that box into the room. A press outside the overlay closes it and presses nothing; on a drawn frame's
    /// edge it also resizes the window.
    func open(_ node: Node, for owner: Node, place: @escaping (CGSize, CGRect) -> CGRect) {
        closeOverlay()
        // A tooltip never lies over the menu its part opened.
        endTip()
        // It is worked by keys: a window without the keyboard, as a tool window whose button was pressed, takes it for
        // as long as this is open. What nobody pressed for takes it from no window.
        if answering > 0, let window, !window.hasKeyboard {
            hadKeyboard = NSApplication.shared.windows.first(where: \.hasKeyboard)
            window.makeKey()
        }
        overlay = node
        overlayOwner = owner
        overlayPlace = place
        node.surface = self
        // CONTROLS, "Dialog": nothing behind it takes input, a hosted view that has the keyboard neither.
        if node.isModal { responderChanged(window?.firstResponder) }
        layoutIsStale()
    }

    /// True while the overlay lies over this part itself, as a select's menu does: the ring of a part that
    /// is covered is not drawn.
    func covers(_ node: Node) -> Bool {
        guard let overlay, overlayOwner === node else { return false }
        let ring = node.onSurface(node.ringBox)
        return overlay.covering.contains { $0.intersects(ring) }
    }

    /// What lies over the window's content now, for the tests: of "menu", "dialog", "search", "tooltip"
    /// and "drop" each that shows, and a word for anything else that got there: a window of the window's own, a
    /// view that is no text field's, a layer beside the one the tiles are in.
    var layersOver: [String] {
        var found: [String] = []
        switch overlay {
        case nil: break
        case is MenuStack: found.append("menu")
        case is DialogNode: found.append("dialog")
        case is CommandSearchNode: found.append("search")
        case let other?: found.append("overlay of \(type(of: other))")
        }
        if tip != nil { found.append("tooltip") }
        if desk?.aim != nil { found.append("drop") }
        if window?.childWindows?.isEmpty == false { found.append("window") }
        if subviews.contains(where: { !($0 is EditorHost) && !hosting.contains($0) }) { found.append("view") }
        // The tiles' layer is the surface's own, and a text field's view has one: any other was laid over.
        let known = [sheet, lifted] + subviews.compactMap(\.layer)
        if layer?.sublayers?.contains(where: { layer in !known.contains { $0 === layer } }) == true {
            found.append("layer")
        }
        return found
    }

    /// Closes a menu, as a press outside it does. Command search stays, and so does a dialog, which is answered.
    func closeMenu() {
        if let overlay, !overlay.isModal, !(overlay is CommandSearchNode) { closeOverlay() }
    }

    func closeOverlay() {
        guard let old = overlay else { return }
        // The keyboard was inside it: it goes back to the part the overlay was opened for.
        if focused?.isInside(old) == true { focus(overlayOwner?.takesFocus == true ? overlayOwner : nil) }
        overlay = nil
        overlayOwner = nil
        overlayPlace = nil
        if over === old || over?.surface == nil { over = nil }
        if pressed === old { pressed = nil }
        old.surface = nil
        redraw(old.frame)
        coverAreas()
        layoutIsStale()
        // Not to a window that was minimised or closed meanwhile.
        if window?.hasKeyboard == true, focused?.needsKeys != true, hadKeyboard?.isVisible == true {
            hadKeyboard?.makeKey()
        }
        hadKeyboard = nil
        old.closedAsOverlay(on: self)
    }

    /// A text area's own view lies over everything the surface draws. One that the overlay covers is hidden
    /// while the overlay is open, and the surface draws its lines itself, under the overlay.
    // The text view of the field that has the focus is not hidden, since hiding it would take the keyboard
    // from it: a menu that belongs to such a field asks for a place beside the field, never over it.
    private func coverAreas() {
        for case let host as EditorHost in subviews {
            guard let area = host.scroll?.documentView as? FieldEditor, !area.isFieldEditor else { continue }
            // Behind a dialog every text area is the surface's own drawing: none takes a click or a key.
            let covered = overlay.map { $0.isModal || host.frame.intersects($0.frame) } ?? false
            guard covered != host.isHidden else { continue }
            // The system takes the keyboard from a view that is hidden. The surface has it meanwhile, and gives it
            // back to the area once it shows.
            if covered, window?.firstResponder === area { window?.makeFirstResponder(self) }
            host.isHidden = covered
            if !covered, area === editor, window?.firstResponder === self { window?.makeFirstResponder(area) }
            redraw(host.frame)
        }
    }

    /// Command search's field and the line under its rows are never cut: while it is open they count toward
    /// the content's smallest height, and a low window grows with it (spec section 4). The search is measured
    /// first.
    func holdingSearch(_ request: Request, _ theme: Theme) -> Request {
        guard let search = overlay as? CommandSearchNode else { return request }
        var held = request
        held.least.height = max(held.least.height, search.leastTall(theme) + 2 * theme[.space2])
        held.wanted.height = max(held.wanted.height, held.least.height)
        return held
    }

    /// Lays the overlay out, after the tree under it. An overlay whose owner left the tree goes with it.
    func placeOverlay(_ pass: LayoutPass) {
        guard let overlay, let overlayPlace else { return }
        guard overlayOwner?.surface === self else { return closeOverlay() }
        let wanted = overlay.measure(pass).wanted
        // Off the window's edge, so that the overlay's own edge shows all round.
        let room = bounds.insetBy(dx: pass.theme[.space2], dy: pass.theme[.space2])
        var box = overlayPlace(wanted, room)
        box.size = CGSize(width: min(box.width, room.width), height: min(box.height, room.height))
        box.origin.x = min(max(box.minX, room.minX), room.maxX - box.width)
        box.origin.y = min(max(box.minY, room.minY), room.maxY - box.height)
        overlay.place(in: box, pass)
        coverAreas()
    }
}
