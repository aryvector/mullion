import AppKit

// What the parts of a surface say of themselves: the status line's hint and the tooltip (spec section 14).

extension Surface {
    /// What the status line's hint says now: what letting go will do, while a part is dragged; else what a row of the open
    /// menu says; else why the key pressed last did nothing; else what the part under the pointer says of itself; else the
    /// part with the focus. Nil when none says anything, and while the app's own line is news. A hint says its own line
    /// again in its tooltip alone: it never listens to itself.
    var toldNow: Told? {
        if let said = carriedTold ?? pressed?.toldWhileHeld ?? (overlay as? MenuStack)?.toldOfRow ?? refused {
            return said
        }
        return ownLineIsNews ? nil : (pointedBy is HintNode ? nil : pointedTold) ?? focused?.told(at: nil)
    }

    /// The user went on: the hint speaks of the part under the pointer or with the focus again.
    func ownLineIsRead() {
        refused = nil
        guard ownLineIsNews else { return }
        ownLineIsNews = false
        hintMayHaveChanged()
    }

    /// What letting go of something dragged will do, where a part takes it.
    private var carriedTold: Told? {
        guard let carried, carried.over != nil else { return nil }
        return Told(name: "", key: nil, line: look.written(carried.hint), isVerbatim: true)
    }

    /// Tells `tell` whenever the hint may say something else, until the watch is let go of.
    func watchHints(_ tell: @escaping @MainActor () -> Void) -> Watch {
        let key = hintWatchers.add { _ in tell() }
        return Watch { [weak self] in self?.hintWatchers.remove(key) }
    }

    func hintMayHaveChanged() { hintWatchers.tell(()) }

    /// What this part shows changed. Where the hint or the tooltip may speak of it, they are asked again before the
    /// next frame, once, when all that changed with it has.
    func shownChanged(on node: Node) {
        guard node === tipOwner || node === focused || pointedAt.map(node.frame.contains) == true else { return }
        toldStale = true
        needsLayout = true
    }

    /// The hint and the tooltip say what the part under the pointer, which has not moved, says of itself now, and a
    /// tooltip that shows has the words its part has now.
    func followWhatIsTold() {
        toldStale = false
        // A part that is held may move others to where the press was: the pointer is looked for as it is let go.
        // The hint is that of the held part, which may have called its drag off.
        guard pressed == nil else { return hintMayHaveChanged() }
        let now = teller(at: pointedAt)
        let isNew = now?.node !== pointedBy
        (pointedBy, pointedTold) = (now?.node, now?.told)
        // A tooltip that the pointer has, or waits for, becomes that of the new part. None comes by itself: not
        // after a key ended it, and none ends that the keyboard brought.
        if isNew, resting != nil || (tip != nil && tipPoint != nil) {
            endTip()
            if let now { rest(on: now.node, at: now.inside) }
        }
        if let tip, let owner = tipOwner {
            // The pointer's own was asked above, and is not asked twice: a custom part makes all its items to answer.
            let (told, point) = tipPoint == nil ? (owner.told(at: nil), nil) : (now?.told, now?.inside)
            if let told, told != tip.told { showTip(told, for: owner, at: point) } else if told == nil { endTip() }
        }
        hintMayHaveChanged()
    }

    /// The nearest part around this point that says something of itself, what it says, and where in it the point is.
    private func teller(at point: CGPoint?) -> (node: Node, told: Told, inside: CGPoint)? {
        guard let point else { return nil }
        var by = node(at: point)
        while let node = by {
            let inside = local(point, in: node)
            if let told = node.told(at: inside) { return (node, told, inside) }
            by = node.parent
        }
        return nil
    }

    /// A part left the window: its tooltip goes with it, and the hint names it no longer. Told here and not found at
    /// the next layout: a list that fills its room changes its rows without one.
    func partLeft(_ node: Node) {
        if tipOwner === node { endTip() }
        if let carried, carried.over === node {
            self.carried?.over = nil
            node.dropLeft()
            outlineDrop()
        }
        guard pointedBy === node else { return }
        (pointedBy, pointedTold) = (nil, nil)
        hintMayHaveChanged()
    }

    /// The pointer is at this point now, or left the surface: the nearest part around it that says something
    /// of itself is the one the hint and the tooltip speak for.
    func point(at point: CGPoint?) {
        pointedAt = point
        let now = teller(at: point)
        guard now?.node !== pointedBy || now?.told != pointedTold else {
            // Still on the same thing: a tooltip that is to come waits until the pointer rests.
            if tip == nil, let now { rest(on: now.node, at: now.inside) }
            return
        }
        (pointedBy, pointedTold) = (now?.node, now?.told)
        // Along a row of controls the first tooltip waits for the pointer to rest, and the next ones show at once, also
        // after a gap between two of them. The things of a custom part, such as clips, each wait.
        let goesOn = tip != nil && tipPoint != nil || tipsGoOnUntil.map { $0 > .now } ?? false
        endTip()
        if goesOn { tipsGoOnUntil = .now + .milliseconds(look.theme[.motionBlink]) }
        if let now {
            if goesOn, !(now.node is CustomNode) {
                showTip(now.told, for: now.node, at: now.inside)
            } else {
                rest(on: now.node, at: now.inside)
            }
        }
        hintMayHaveChanged()
    }

    // shortcut: the pointer rests for one `motion.blink`; a token of its own when a theme wants another time.
    private func rest(on node: Node, at point: CGPoint) {
        resting = beats.after(look.theme[.motionBlink]) { [weak self, weak node] in
            guard let self, let node, node === self.pointedBy, let told = self.pointedTold else { return }
            self.showTip(told, for: node, at: point)
        }
    }

    /// Shows the tooltip of a part: after the pointer rested on it at this point of its box, or at once when
    /// the keyboard came to it.
    func showTip(_ told: Told, for node: Node, at point: CGPoint? = nil) {
        endTip()
        guard look.tooltips?.value != false else { return }
        // While a menu or a dialog is open, only its own parts have a tooltip.
        if let overlay, !node.isInside(overlay) { return }
        let new = TooltipNode(told)
        new.surface = self
        (tip, tipOwner) = (new, node)
        tipPoint = point
        placeOver(placeTip)
    }

    /// The pointer left, or a key or a button went down: no tooltip shows, and none is to come.
    func endTip() {
        (resting, tipsGoOnUntil) = (nil, nil)
        guard let old = tip else { return }
        (tip, tipOwner) = (nil, nil)
        old.surface = nil
        // A tooltip is drawn on the grid alone: the layers of an area under it hold none of it.
        redrawGrid(old.frame)
        itemsChanged()
    }

    /// Lays the tooltip out, after the tree: under its part, over it where there is no room under it, or
    /// beside it where there is none over it either or the part goes on under it, and never on it. A tooltip whose part left the tree goes with it.
    // shortcut: it is drawn on the surface, under the system's text views, so a tooltip that reaches over a
    // text area or over the field that is typed in shows behind it; give it a layer of its own once that
    // hides one from someone.
    func placeTip(_ pass: LayoutPass) {
        guard let tip else { return }
        guard let owner = tipOwner, owner.surface === self else { return endTip() }
        let room = bounds.insetBy(dx: pass.theme[.space2], dy: pass.theme[.space2])
        // A space of the theme wider than half the window leaves no room for one.
        guard !room.isEmpty else { return tip.place(in: .zero, pass) }
        pass.room = room.width
        tip.tall = room.height
        let size = tip.measure(pass).wanted
        // The thing inside its part that the tooltip speaks for, such as one tool of a strip.
        let told = owner.onSurface(owner.toldBox(at: tipPoint))
        // The ring of the part with the keyboard stands outside its edge: the tooltip stands clear of it too.
        let reach = focused === owner ? 2 * pass.theme[.lineFocus] : 0
        let part = told.intersection(view(of: owner)).insetBy(dx: 0, dy: -reach)
        let whole =
            owner.tipMayCoverItsOtherRows
            ? part : owner.frame.intersection(view(of: owner)).insetBy(dx: -reach, dy: -reach)
        let gap = pass.theme[.space1]
        var box = CGRect(
            origin: CGPoint(x: pass.mirrored ? part.maxX - size.width : part.minX, y: part.maxY + gap), size: size)
        if box.maxY > room.maxY { box.origin.y = part.minY - gap - size.height }
        box.origin.x = min(max(box.minX, room.minX), room.maxX - box.width)
        // A part as tall as the window has room neither under it nor over it, and under one tool of a strip
        // that runs down lies the next: the tooltip stands beside the part, on the side with more room, and no
        // wider than that room.
        if box.minY < room.minY || box.intersects(whole) {
            let after = room.maxX - whole.maxX - gap
            let before = whole.minX - gap - room.minX
            pass.room = max(after, before, 0)
            box.size = tip.measure(pass).wanted
            box.origin.x = max(after >= before ? whole.maxX + gap : whole.minX - gap - box.width, room.minX)
            box.origin.y = max(min(part.minY + reach, room.maxY - box.height), room.minY)
            // A long text that is cut there too stands under the part or over it, cut to the room there is: a name
            // and one row at the least.
            let (under, over) = (room.maxY - whole.maxY - gap, whole.minY - gap - room.minY)
            if tip.isCut, max(under, over) >= 2 * (pass.theme.lineHeight(.textBody) + pass.theme[.space2]) {
                pass.room = room.width
                tip.tall = max(under, over)
                box.size = tip.measure(pass).wanted
                box.origin.x = min(
                    max(pass.mirrored ? part.maxX - box.width : part.minX, room.minX), room.maxX - box.width)
                box.origin.y = under >= over ? whole.maxY + gap : whole.minY - gap - box.height
            }
        }
        tip.place(in: box, pass)
    }
}
