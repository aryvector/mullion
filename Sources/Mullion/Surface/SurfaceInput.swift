import AppKit

// The input of a surface: the pointer, the keyboard and the focus (spec sections 7 and 13).

extension Key.Named {
    /// The character the system reports for this key: what a menu item holds for it.
    var code: Int {
        switch self {
        case .return: NSCarriageReturnCharacter
        case .keypadEnter: NSEnterCharacter
        case .tab: NSTabCharacter
        case .space: 0x20
        case .delete: NSBackspaceCharacter
        case .forwardDelete: NSDeleteFunctionKey
        case .escape: 0x1B
        case .left: NSLeftArrowFunctionKey
        case .right: NSRightArrowFunctionKey
        case .up: NSUpArrowFunctionKey
        case .down: NSDownArrowFunctionKey
        case .home: NSHomeFunctionKey
        case .end: NSEndFunctionKey
        case .pageUp: NSPageUpFunctionKey
        case .pageDown: NSPageDownFunctionKey
        }
    }
}

extension Key {
    /// The keys that have a name, by the character the system reports for each.
    private static let byCode: [Int: Named] = [
        NSCarriageReturnCharacter: .return, NSEnterCharacter: .keypadEnter, NSTabCharacter: .tab,
        NSBackTabCharacter: .tab, 0x20: .space, NSDeleteCharacter: .delete, NSBackspaceCharacter: .delete,
        NSDeleteFunctionKey: .forwardDelete, 0x1B: .escape, NSLeftArrowFunctionKey: .left,
        NSRightArrowFunctionKey: .right, NSUpArrowFunctionKey: .up, NSDownArrowFunctionKey: .down,
        NSHomeFunctionKey: .home, NSEndFunctionKey: .end, NSPageUpFunctionKey: .pageUp,
        NSPageDownFunctionKey: .pageDown,
    ]

    /// The key of a key press, as the system reports it. Nil for a press that names no key.
    init?(_ event: NSEvent) {
        guard let first = event.charactersIgnoringModifiers?.unicodeScalars.first else { return nil }
        let held = Held(event.modifierFlags)
        let code = Int(first.value)
        if let key = Self.byCode[code] {
            self.init(.named(key), held)
        } else if (NSF1FunctionKey...NSF12FunctionKey).contains(code) {
            self.init(.function(code - NSF1FunctionKey + 1), held)
        } else if held.contains(.shift), let alone = event.characters(byApplyingModifiers: [])?.first {
            // With shift held the system reports what the key writes then, "!" for ⇧1: a key that writes is
            // asked for again as it writes alone.
            self.init(alone, held)
        } else {
            self.init(Character(first), held)
        }
    }
}

extension Key.Held {
    /// The held keys of an event.
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.command) { insert(.command) }
    }
}

extension Surface {
    func place(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// True when a press there is on a part that needs the keyboard.
    func needsKeys(at point: CGPoint) -> Bool { control(at: point)?.needsKeys == true }

    /// A tool window takes the keyboard only when a part of it needs it (spec section 4): the part that is
    /// being pressed, or the one that has the focus. A menu or a dialog that is open needs it too.
    /// The system asks at a press, not at a key press (measured on macOS 27, in an app that is not the front one).
    package override var needsPanelToBecomeKey: Bool {
        if overlay != nil { return true }
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown, event.window === window else {
            return focused?.needsKeys == true
        }
        return needsKeys(at: convert(event.locationInWindow, from: nil))
    }

    /// The deepest node at a point, the one drawn last first.
    func node(at point: CGPoint) -> Node? {
        func find(in node: Node) -> Node? {
            guard node.frame.contains(point) else { return nil }
            let over = node.children.last { $0.liesOver && $0.frame.contains(point) }
            for child in node.children.reversed() where !child.liesOver {
                guard let found = find(in: child) else { continue }
                // A scroll bar or a panel's title bar under the line of a split is still taken.
                return over == nil || found is ScrollBarNode || Self.isInTitleBar(found) ? found : over
            }
            return over ?? node
        }
        // What lies over the tree is met first, and behind a dialog nothing is met at all.
        if let overlay, overlay.isModal { return find(in: overlay) }
        return overlay.flatMap(find) ?? root.flatMap(find)
    }

    /// True for what stands in the title bar of a panel: its title or tabs, and its actions.
    private static func isInTitleBar(_ node: Node) -> Bool {
        let inside = sequence(first: node, next: \.parent).first { $0.parent is PanelNode }
        return inside.map { $0 !== ($0.parent as? PanelNode)?.body } ?? false
    }

    /// The part at a point that follows the pointer itself, if one does.
    func control(at point: CGPoint) -> Node? {
        var asked = node(at: point)
        while let node = asked, !node.takesPointer { asked = node.parent }
        return asked
    }

    func local(_ point: CGPoint, in node: Node) -> CGPoint {
        let x = point.x - node.frame.minX
        return CGPoint(x: node.isTurned ? node.frame.width - x : x, y: point.y - node.frame.minY)
    }

    func count(_ what: WritableKeyPath<Counts, Int>) {
        #if DEBUG
            counts[keyPath: what] += 1
        #endif
    }

    // MARK: Pointer

    /// A button goes down, for the second time in a row when `clicks` is 2. True when a control took it.
    @discardableResult func pointerDown(at point: CGPoint, clicks: Int = 1) -> Bool {
        answering += 1
        defer { answering -= 1 }
        // What waited for a second click waits for the end of this one.
        intoView?.waits = nil
        // A drawn frame's edge resizes the window. A menu closes at that press, as at any press outside it
        // (CONTROLS, "Menu"); command search stays, as its size may be changed while it is open, and so does a
        // dialog, which is answered, never clicked away.
        if holdFrame(at: point) {
            closeMenu()
            return true
        }
        // A press inside the window and outside a menu closes it, and presses nothing (CONTROLS, "Menu").
        if let overlay, !overlay.frame.contains(point) {
            // A dialog is answered, never clicked away.
            if !overlay.isModal { closeOverlay() }
            pressed = nil
            return true
        }
        pointerMoved(to: point)
        endTip()
        guard let control = control(at: point) else {
            pressed = node(at: point)
            // A press on the text of a dialog leaves the keyboard on its button.
            if overlay?.isModal == true { return false }
            // A press beside every control lets the focus go, as leaving by tab does: what was typed is
            // taken. A press that takes hold of the window to move it leaves the focus where it is.
            var asked = pressed
            while let node = asked, !node.dragsWindow { asked = node.parent }
            if asked == nil { focus(nil) } else if clicks == 2 { barDoubleClicked?() }
            return false
        }
        pressed = control
        pressMovesFocus(to: control)
        control.pointerDown(at: local(point, in: control), clicks: clicks)
        // A part that is held may say what letting go will do.
        hintMayHaveChanged()
        return true
    }

    /// A press, the pointer's or a screen reader's, gives the keyboard to what it is on, or leaves it where it is with what
    /// was typed there taken.
    func pressMovesFocus(to control: Node) {
        guard control.takesFocus else { return }
        // A panel's own keys come along: a press in another panel than the one the keyboard is in takes it there.
        let panel = sequence(first: control, next: \.parent).lazy.compactMap { $0 as? PanelNode }.first
        let isHere = panel.map { panel in panelsAroundFocus.contains { $0 === panel } } ?? true
        if control.leavesKeyboard, isHere {
            if focused !== control { focused?.takeTyped() }
        } else if control.focusesOnPress {
            focus(control, byPress: true)
        }
    }

    /// A part had no use for the press it got at this point: the part around it that follows the pointer has the press
    /// from here on, as the rows of a list have one on a text in them. False where there is none.
    func passPress(of node: Node, at point: CGPoint, clicks: Int) -> Bool {
        guard let around = sequence(first: node, next: \.parent).dropFirst().first(where: \.takesPointer) else {
            return false
        }
        pressed = around
        pressMovesFocus(to: around)
        around.pointerDown(at: local(point, in: around), clicks: clicks)
        return true
    }

    /// The button came up where it went down, on a part that had no use for the press: it is the click of what holds it.
    func passClick(of node: Node, at point: CGPoint, clicks: Int) {
        if passPress(of: node, at: point, clicks: clicks) { return pointerUp(at: point) }
        _ = sequence(first: node, next: \.parent).dropFirst().contains { $0.press(at: local(point, in: $0)) }
    }

    func pointerDragged(to point: CGPoint) {
        if frameHeld != nil { return resizeFrame(to: point) }
        // What was dragged may be gone, as with a panel that folds.
        guard let pressed else { return callOffCarry() }
        guard pressed.takesPointer else { return }
        pressed.pointerDragged(to: local(point, in: pressed), inside: control(at: point) === pressed)
        hintMayHaveChanged()
    }

    func pointerUp(at point: CGPoint) {
        guard frameHeld == nil else {
            frameHeld = nil
            return
        }
        answering += 1
        defer {
            answering -= 1
            // What is typed into comes into view whole, once the press on it is over.
            if let editing, editing === pressed { editing.revealAround(editing.shownWithFocus) }
            pressIsOver(on: pressed)
            pressed = nil
            // What the press did may have put another part under the pointer, which has not moved.
            self.point(at: bounds.contains(point) ? point : nil)
            pointerRests()
            hintMayHaveChanged()
        }
        // The part a drag came from may be gone meanwhile: nothing is dropped.
        guard let pressed else { return callOffCarry() }
        if pressed.takesPointer {
            return pressed.pointerUp(at: local(point, in: pressed), inside: control(at: point) === pressed)
        }
        // A press is a button going down and coming up on the same thing. The part under the pointer is asked
        // first, then the parts around it.
        var asked = node(at: point) === pressed ? pressed : nil
        while let node = asked, !node.press(at: local(point, in: node)) { asked = node.parent }
    }

    /// The pointer is at this point now, or left the surface.
    func pointerMoved(to point: CGPoint?) {
        if point != pointedAt { ownLineIsRead() }
        self.point(at: point)
        let new = point.flatMap(control(at:))
        // Every area around the pointer shows its bar: the rows of a table and the table that holds them.
        var areas: [Node] = []
        var around = point.flatMap(node(at:))
        while let node = around {
            if node.pointerIsOverArea(true) { areas.append(node) }
            around = node.parent
        }
        for left in overAreas.allObjects where !areas.contains(where: { $0 === left }) {
            left.pointerIsOverArea(false)
        }
        overAreas.removeAllObjects()
        areas.forEach(overAreas.add)
        if new !== over {
            over?.pointerOver(false)
            over = new
            new?.pointerOver(true)
        }
        // shortcut: set where the pointer moves; that the system then keeps the shape was not tried on a screen.
        let edges = point.map(frameEdges(at:)) ?? []
        show(edges.isEmpty ? new?.pointer ?? .arrow : .frame(edges))
        if let point, let new { new.pointerAt(local(point, in: new)) }
    }

    /// Parts stand elsewhere now, with no word from the user: those that ask for it are told.
    func partsMoved() {
        pointerRests()
        lookAtScreen()
    }

    func lookAtScreen() {
        let left = offScreen
        offScreen = []
        for part in left + onScreen.allObjects { part.look() }
    }

    /// The pointer has not moved, and what is under it may have: a custom part that follows it is told where it is on the
    /// part now, or that it is on it no more.
    func pointerRests() {
        guard pressed == nil, let over = over as? CustomNode else { return }
        guard let point = pointedAt, control(at: point) === over else { return over.pointerOver(false) }
        over.pointerAt(local(point, in: over))
    }

    func show(_ shape: Pointer) {
        guard shape != shown else { return }
        shown = shape
        switch shape {
        case .arrow: NSCursor.arrow.set()
        case .sideways: NSCursor.resizeLeftRight.set()
        case .upAndDown: NSCursor.rowResize.set()
        case .text: NSCursor.iBeam.set()
        case .carrying: NSCursor.closedHand.set()
        case .taking: NSCursor.dragCopy.set()
        case .frame(let edges): edges.cursor.set()
        }
    }

    package override func mouseDown(with event: NSEvent) {
        count(\.down)
        held = Key.Held(event.modifierFlags)
        let point = place(of: event)
        // The window got the keyboard after the button went down: by this press.
        pressBroughtWindow = event.timestamp < gotKeyboardAt
        let took = pointerDown(at: point, clicks: event.clickCount)
        // The system made the surface the window's first responder for this press. The keyboard goes back to
        // the text view of the part that has the focus still: after a press on a field's label or its clear
        // button, on a menu, or on the bar that moves the window. A text area under a menu has it again once the
        // menu is closed (`coverAreas`).
        if let editor, editor.host?.isHidden != true, window?.firstResponder !== editor {
            window?.makeFirstResponder(editor)
        }
        // So it does to a hosted view.
        if overlay == nil, focused is HostedNode, window?.firstResponder === self { focused?.focusChanged() }
        guard !took else {
            // A press on a field gave it the focus and the text view. The view takes this press too, to put
            // the cursor where the pointer is, and follows the pointer until the button is let go.
            if let editor,
                // One that was scrolled out of sight has no press where it would stand.
                let host = editor.host,
                host.frame.contains(point)
                    || (pressed === editing && editor.isFieldEditor
                        && editor.line.intersection(host.shows).contains(point))
            {
                pointerUp(at: point)
                // The let-go may have ended the typing or begun another. A view that was taken away is in no
                // window, and one that waits there for the button to be let go waits for ever.
                if self.editor === editor { editor.track(event) }
            }
            return
        }
        var asked = pressed
        while let node = asked {
            if node.dragsWindow {
                // The system moves the window from here on, and sends no "button up" for this press.
                pressed = nil
                count(\.windowDrags)
                // The second press of a double-click zoomed or minimised the window: it moves nothing.
                if movesItsWindow, event.clickCount < 2 { window?.performDrag(with: event) }
                return
            }
            asked = node.parent
        }
    }

    package override func mouseDragged(with event: NSEvent) {
        count(\.dragged)
        held = Key.Held(event.modifierFlags)
        pointerDragged(to: place(of: event))
    }

    package override func mouseUp(with event: NSEvent) {
        count(\.up)
        pointerUp(at: place(of: event))
    }

    package override func mouseMoved(with event: NSEvent) { pointerMoved(to: place(of: event)) }
    package override func mouseExited(with event: NSEvent) { pointerMoved(to: nil) }

    package override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        // The system keeps the area on what shows of the view, and reports while the app is the active one.
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                owner: self, userInfo: nil))
    }

    // "Right-click opens the menu": the part under the pointer is asked first, then the parts around it.
    package override func rightMouseDown(with event: NSEvent) {
        count(\.rightDown)
        menuAsked(at: place(of: event))
    }

    func menuAsked(at point: CGPoint) {
        answering += 1
        defer { answering -= 1 }
        var asked = node(at: point)
        while let node = asked, !node.menu(at: local(point, in: node), byKey: false) { asked = node.parent }
    }

    /// The command "open the menu for this": the right-click menu of the part with the focus, asked for at
    /// the middle of its ring.
    /// False where neither the part nor anything round it has a menu.
    func menuAskedByKey() -> Bool {
        guard let focused else { return false }
        if focused.menuKeyPressed() { return true }
        let spot = focused.keySpot
        let point = focused.onSurface(spot)
        var asked: Node? = focused
        while let node = asked {
            if node.menu(at: local(point, in: node), byKey: true) { return true }
            asked = node.parent
        }
        return false
    }

    /// The system's own call for its context-menu key, ⌃↩ unless the user moved it, and for a screen
    /// reader's "show menu" (read in NSResponder.h): the menu of the part with the focus. Where there is
    /// none the call goes on, as the header asks.
    package override func showContextMenuForSelection(_ sender: Any?) {
        if answer({ menuAskedByKey() }) { return }
        nextResponder?.tryToPerform(#selector(showContextMenuForSelection(_:)), with: sender)
    }

    package override func scrollWheel(with event: NSEvent) {
        count(\.scroll)
        held = Key.Held(event.modifierFlags)
        endTip()
        // The system's header: what is not precise, as the wheel of a plain mouse, is counted in lines.
        let step = event.hasPreciseScrollingDeltas ? 1 : look.theme.lineHeight()
        let distance = CGSize(width: event.scrollingDeltaX * step, height: event.scrollingDeltaY * step)
        let momentum = !event.momentumPhase.isEmpty
        scroll(
            distance, phase: Input.Phase(momentum ? event.momentumPhase : event.phase), momentum: momentum,
            from: node(at: place(of: event)))
    }

    // MARK: Trackpad gestures

    /// A trackpad gesture at a point of the surface: the part under it is asked first, then the parts around
    /// it. This is Mullion's own input layer, where the test driver's gestures enter too: the system gives no
    /// way to make its events up (spec sections 11 and 23). True when a part took it.
    @discardableResult func gesture(_ gesture: Gesture, at point: CGPoint) -> Bool {
        endTip()
        guard let start = node(at: point) else { return false }
        return sequence(first: start, next: \.parent).contains { $0.gesture(gesture, at: local(point, in: $0)) }
    }

    package override func magnify(with event: NSEvent) {
        gesture(.magnify(event.magnification, Input.Phase(event.phase)), at: place(of: event))
    }

    package override func smartMagnify(with event: NSEvent) { gesture(.smart, at: place(of: event)) }

    // The system's header: a deltaX of 1 is a swipe to the left, of -1 one to the right; a deltaY of 1 is a
    // swipe up, of -1 one down.
    package override func swipe(with event: NSEvent) {
        let way: Input.Swipe? =
            event.deltaX != 0
            ? (event.deltaX > 0 ? .left : .right) : event.deltaY != 0 ? (event.deltaY > 0 ? .up : .down) : nil
        guard let way else { return }
        gesture(.swipe(way), at: place(of: event))
    }

    // MARK: Keys

    /// A key press. True when something took it: tab, the part with the focus, or a part that has this key
    /// as its own (spec section 7, "Which command gets a key press").
    @discardableResult func keyPressed(_ key: Key) -> Bool {
        // "It goes when … a key is pressed", and shows at once for the part the key moves the focus to.
        endTip()
        (movesByKey, answering) = (true, answering + 1)
        defer { (movesByKey, answering) = (false, answering - 1) }
        let before = refused
        guard take(key) else {
            refused = refusal(of: key)
            return false
        }
        // What the key did may have said why something else does not run: a command chosen in command search.
        if refused == before { refused = nil }
        // What the key did may have changed what the next press will do, as a fold has.
        followWhatIsTold()
        return true
    }

    /// Why nothing took this key, where it is that of a command that is off. A key that writes in a text is the text's.
    private func refusal(of key: Key) -> Told? {
        guard overlay == nil, focused?.takesText != true || !key.writes else { return nil }
        return commands?.refusal(of: key, on: self)
    }

    private func take(_ key: Key) -> Bool {
        // A menu of commands that is open has every key (CONTROLS, "Menu"), and so has command search.
        if let overlay, overlay.keepsKeys {
            guard (overlay as? MenuStack)?.passesOn(key) == true else { return overlay.key(key) }
            closeOverlay()
        }
        if key == .tab || key == Key.tab.holding(.shift) {
            if let focused, focused.keepsTab, focused.key(key) { return true }
            moveFocus(back: key != .tab)
            return true
        }
        // Escape while a button is down calls off what the press was doing (CONTROLS, "Main button").
        if key == .escape, pressed?.cancelPress() == true { return true }
        // Left is "after" in a part whose inside is turned round (spec section 5).
        if let focused, focused.key(focused.isTurned ? key.turned : key) { return true }
        // The key of a workspace with ⌥ held opens it from a text too, and writes no sign there. The text is taken as by a
        // click elsewhere.
        if let focused, focused.takesText, case .character = key.base, key.held.contains(.option),
            commands?.isWorkspaces(key, on: self) == true
        {
            focused.takeTyped()
            _ = commands?.press(key, on: self)
            return true
        }
        // A part that takes text keeps every key that writes: no other part has such a key while it does. A
        // text view that is typed in keeps its editing keys too (spec section 7).
        // The undo key of a field with no step of its own takes the window's step, as the menu's undo does,
        // and reaches no other part: the field still keeps it from a button that has it.
        if focused?.takesText == true, key.writes || (editing != nil && key.edits) {
            guard editor?.keeps(key) == false, let history else { return false }
            return key == .command("z") ? history.undo() : history.redo()
        }
        if let around = focused?.parent, sequence(first: around, next: \.parent).contains(where: { $0.areaKey(key) }) {
            return true
        }
        func owner(in node: Node) -> Node? {
            node.isOwnKey(key) ? node : node.children.lazy.compactMap(owner).first
        }
        // Spec section 7, "Which command gets a key press": the panel that holds the focus is asked before the
        // window. Its parts that have the key and then its commands are met before a part elsewhere in the window.
        // The key of a button is a press on it: what is typed is taken first, as by a click.
        func press(_ owner: Node) -> Bool {
            if owner is ButtonNode { focused?.takeTyped() }
            owner.ownKeyPressed(key)
            return true
        }
        if let owner = panelsAroundFocus.lazy.compactMap(owner).first { return press(owner) }
        if commands?.press(key, on: self, ofPanels: true) == true { return true }
        if let owner = root.flatMap(owner) { return press(owner) }
        // A person always gets out of a window over the whole screen: no command of the app keeps escape from it.
        if key == .escape, let window, window.fillsScreen {
            window.performClose(nil)
            return true
        }
        // The window's parts had no use for the key: the app's commands are asked, and then the first
        // area that scrolls, so that a text nothing in which takes the keyboard is still read to its end.
        if commands?.press(key, on: self) == true { return true }
        func scrolls(_ node: Node) -> Bool { node.areaKey(key) || node.children.contains(where: scrolls) }
        return root.map(scrolls) ?? false
    }

    // A key that nothing takes does nothing and makes no sound (spec section 7), so it is not passed on.
    package override func keyDown(with event: NSEvent) {
        count(\.keys)
        if let key = Key(event) { keyPressed(key) }
    }

    // The system offers some presses here before they are key presses, and to the menu bar after: those with ⌘ held, and
    // more. Whichever it offers, one that is a command's goes the way every key goes, so that no command depends on
    // whether the menu bar was offered its key; and a key field that records hears it before the bar runs a command.
    package override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, let key = Key(event), key.base != .named(.tab),
            key.held.contains(.command) || (focused as? KeyFieldNode)?.isRecording == true
                || commands?.command(for: key) != nil
        else { return super.performKeyEquivalent(with: event) }
        // A text that is typed in is asked here in the order of a key press: the input method, the text, the window and
        // its commands. The menu bar, which asks no text, is then not offered the key it kept.
        // One with ⌘ goes on, but for those the text view has by itself: undo, copy and the like are the bar's to send.
        if !key.held.contains(.command) || key.movesText, let editor, window?.firstResponder === editor {
            editor.keyDown(with: event)
            return true
        }
        return keyPressed(key) || super.performKeyEquivalent(with: event)
    }

    // MARK: Copy

    /// "Copy" of the Edit menu, and ⌘C: the text of the part with the focus, where it has one to give. A
    /// field's text view has the keyboard itself while it is typed in, and copies by the system's own rules.
    @objc func copy(_ sender: Any?) {
        guard let text = focused?.copied, let pasteboard else { return }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // MARK: Focus

    /// The system gave the keyboard to a view, as at a click. Inside a hosted view Mullion's focus goes to its
    /// part (spec section 11, "keeps it in the focus order"); behind a dialog the surface takes it back.
    func responderChanged(_ responder: NSResponder?) {
        guard let view = responder as? NSView, view !== self, let root else { return }
        func host(_ node: Node) -> Node? {
            if node is HostedNode, let own = node.hostedView as? NSView, view.isDescendant(of: own) { return node }
            return node.children.lazy.compactMap(host).first
        }
        guard let node = host(root) else { return }
        if overlay?.isModal == true { window?.makeFirstResponder(self) } else { focus(node) }
    }

    /// Gives the focus to this part, or to none.
    /// A press gives the focus and scrolls nothing: what it means is what lies under the pointer.
    func focus(_ node: Node?, byPress: Bool = false) {
        // What a press does may build the part it was on anew, as a tab does with its bar: the press counts for the new one.
        focusCameByPress = byPress || (focusCameByPress && answering > 0 && !movesByKey)
        guard node !== focused else { return }
        focusesByPress = byPress
        defer { focusesByPress = false }
        let old = focused
        focused = node
        if let old { (left, leftAt) = (old, old.frame) }
        if old?.leavesOnReturn != true { outside = old }
        old?.focusChanged()
        node?.focusChanged()
        if let node, !byPress { node.revealAround(node.shownWithFocus) }
        ringMoved()
        itemsChanged()
        focusMoved()
        if movesByKey { ownLineIsNews = false }
        hintMayHaveChanged()
        // One that the keyboard brought goes with it: a command may pass this part on its way to another.
        if tip != nil, tipPoint == nil, tipOwner !== node { endTip() }
        if movesByKey, let node, let told = node.told(at: nil) { showTip(told, for: node) }
    }

    /// The keyboard goes back to the part that had it before the fields it is in now. With none it is let go.
    func focusOutside() {
        focus(outside.flatMap { $0.surface === self && $0.takesFocus ? $0 : nil })
    }

    /// Tab and shift-tab: the next stop in reading order, which is the order of the tree, and round again.
    private func moveFocus(back: Bool) {
        var stops: [Node] = []
        func gather(_ node: Node) {
            if node.takesFocus { stops.append(node) }
            node.children.forEach(gather)
        }
        root.map(gather)
        // A part that left the tree with the focus on it, as the button of an empty state that was filled,
        // is no stop any more: the focus is let go, and tab goes on from where the part stood.
        if let gone = focused, gone.surface !== self { focus(nil) }
        guard !stops.isEmpty else { return }
        // With the focus let go, tab moves on from the part that had it last.
        let from = focused ?? left
        let now = stops.firstIndex { $0 === from }
        var next = now.map { ($0 + (back ? stops.count - 1 : 1)) % stops.count } ?? (back ? stops.count - 1 : 0)
        // The part that had the focus left the tree: tab goes to what stands in its place or after it, and
        // shift-tab to the stop before that.
        if now == nil, focused == nil, let spot = leftAt,
            let after = stops.firstIndex(where: { stop in
                stop.frame.intersects(spot) || stop.frame.minY >= spot.maxY
                    || (stop.frame.minY >= spot.minY && stop.frame.minX >= spot.maxX)
            })
        {
            next = back ? (after + stops.count - 1) % stops.count : after
        }
        focus(stops[next])
    }

    /// What of the surface a part may show in: all of it, less what the scrolled areas around the part cut off.
    func view(of node: Node) -> CGRect {
        var view = bounds
        var around = node.parent
        while let parent = around {
            if parent.clips { view = view.intersection(parent.frame) }
            around = parent.parent
        }
        return view
    }

    /// The ring of the part with the focus, and the area it may show in: what a scrolled area cuts off of the
    /// part is cut off of its ring. Round a whole part that lies at the edge of that area, or of the window, it stands just
    /// inside, where nothing cuts it (CONTROLS, "Focus ring at an edge"). A split line has no room inside: its ends are cut.
    /// Neither has a tick box.
    private func ring() -> (box: CGRect, view: CGRect)? {
        guard let focused, focused.surface === self, focused.needsRing, !covers(focused) else { return nil }
        let (outside, inside) = (focused.ring(in: look.theme), focused.onSurface(focused.ringBox))
        let scrolled = sequence(first: focused, next: \.parent).dropFirst().first { $0 is ScrollNode }?.frame
        let hasRoom = focused.takesRingInside && min(inside.width, inside.height) > 2 * Node.ringReach(look.theme)
        let isAtAnEdge = [scrolled ?? bounds, bounds].contains { $0.contains(inside) && !$0.contains(outside) }
        return (hasRoom && isAtAnEdge ? inside : outside, view(of: focused))
    }

    /// Draws the old place of the ring and its new one again, when they differ.
    func ringMoved() {
        let new = ring().map { $0.box.intersection($0.view) }
        guard new != ringDrawn else { return }
        if let ringDrawn { redraw(ringDrawn) }
        // All the room of a ring where the part stands now: one that went along with a scroll and now stands inside, or no
        // longer, is there too.
        if new != nil, let focused { redraw(focused.ring(in: look.theme).intersection(view(of: focused))) }
        ringDrawn = new
    }

    /// The corners of the ring keep the same distance from those of the part as its sides do.
    private func corner(_ ring: CGRect, _ painter: Painter) -> Double {
        guard let part = focused?.ringBox, painter.theme[.radius] > 0 else { return 0 }
        return max(painter.corner(of: part) + (ring.width - part.width) / 2, 0)
    }

    func paintRing(_ painter: Painter) {
        if let dropBox { painter.outline(dropBox, .accent, width: .lineFocus) }
        guard let ring = ring() else { return }
        // On a fill of the accent the accent is not seen: the line takes the colour of the words there, and a rim of the
        // fill stays round it, so that the part does not look smaller instead.
        let thick = painter.theme[.lineFocus]
        let further = ring.box.insetBy(dx: thick, dy: thick)
        let onFill = focused?.filled.flatMap { focused?.onSurface($0) }?.contains(further) == true
        // A menu beside the part lies over a piece of its ring: that piece is not drawn on the menu, and the
        // rest of the ring stays.
        let holes = overlayOwner === focused ? overlay?.covering ?? [] : []
        painter.clipped(to: ring.view) {
            painter.clipped(to: bounds, around: holes) {
                let box = onFill ? further : ring.box
                painter.outline(box, onFill ? .onSolid : .focus, width: .lineFocus, corner: corner(box, painter))
            }
        }
    }
}

extension Surface: NSUserInterfaceValidations {
    // The menu asks before it shows "Copy": greyed out where the part with the focus has nothing to copy.
    // "Undo" and "Redo" are off while the window has no step to take back or to do again.
    package func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        // Behind a dialog the window takes no input, from the menu bar neither.
        if overlay?.isModal == true { return false }
        return switch item.action {
        case #selector(copy(_:)): focused?.copied != nil
        case #selector(undo(_:)): history?.undoName != nil
        case #selector(redo(_:)): history?.redoName != nil
        case #selector(selectAll(_:)): focused != nil
        default: true
        }
    }

    /// "Select All" of the menu bar and of command search: the key the part with the keyboard knows it by.
    package override func selectAll(_ sender: Any?) {
        if overlay?.isModal != true { _ = focused?.key(.command("a")) }
    }

    /// "Undo" of the menu bar, while no text view is typed in (that one has its own): the window's last
    /// command is taken back (spec section 6).
    @objc func undo(_ sender: Any?) { if overlay?.isModal != true { history?.undo() } }
    @objc func redo(_ sender: Any?) { if overlay?.isModal != true { history?.redo() } }
}

extension Input.Phase {
    /// The phase of one of the system's events. A mouse wheel has none and only ever goes on; a gesture the
    /// system calls off has ended.
    init(_ phase: NSEvent.Phase) {
        if phase.contains(.began) || phase.contains(.mayBegin) {
            self = .began
        } else if phase.contains(.ended) || phase.contains(.cancelled) {
            self = .ended
        } else {
            self = .changed
        }
    }
}
