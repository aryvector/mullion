import AppKit
import CoreText

/// The system's own text view, which a surface puts into the box of the field that has the focus (spec
/// section 19: "Text entry … use the system's own machinery. Mullion draws around them; it does not rebuild
/// them"). Editing keys, selection, undo, input methods and the pointer inside the text are the system's.
@MainActor final class FieldEditor: NSTextView, @preconcurrency NSTextStorageDelegate {
    weak var surface: Surface?
    /// How the paragraphs of the text area look that it is lent to. Nil where all look alike.
    var dress: Dress? { didSet { textStorage?.delegate = dress == nil ? nil : self } }
    /// Told after each change the user makes.
    var typed: ((String) -> Void)?
    /// The line box it was given, as the painter would draw a line of text there.
    var line = CGRect.zero

    // "A text field has its own undo while you type in it" (spec section 6): every text view has a list of its
    // own, so that leaving one takes no step from another and the window's undo reaches into none.
    // Made when first asked for: the system's text view runs through two of its own ways of making it, and a
    // list made at the first would be lost at the second.
    private lazy var ownUndo = UndoManager()
    /// The list of the text area the view is lent to, which the area keeps while another part is typed in.
    var steps: UndoManager?
    private var undoList: UndoManager { steps ?? ownUndo }
    override var undoManager: UndoManager? { undoList }

    // A text put here by code is no step of the typing. The steps before it speak of a text that is gone, and
    // one of them undone would cut where nothing is: they are forgotten.
    override var string: String {
        get { super.string }
        set {
            super.string = newValue
            readAsDrawn()
            undoList.removeAllActions()
            settled = newValue
            surface?.fitEditor(self)
        }
    }

    /// The text it held when it last agreed with its part: the last one put here by code, or one the part took.
    var settled = ""
    /// True while the text is another than that: something was typed and is not taken yet. A text that is typed
    /// back, by undo or by deleting, is no change.
    var isEdited: Bool { text != settled }

    /// Forgets the steps of the typing so far: undo does not go back past this point.
    func forgetSteps() { undoList.removeAllActions() }

    /// The edit menu's undo and redo, which the system would send on to the window's list.
    @objc func undo(_ sender: Any?) { undoList.undo() }
    @objc func redo(_ sender: Any?) { undoList.redo() }

    /// False for the undo or the redo key while the typing has no such step: the key is the window's then.
    func keeps(_ key: Key) -> Bool {
        switch key {
        case .command("z"): undoList.canUndo
        case Key.command("z").holding(.shift): undoList.canRedo
        default: true
        }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): undoList.canUndo
        case #selector(redo(_:)): undoList.canRedo
        default: super.validateUserInterfaceItem(item)
        }
    }

    // F5 and ⌥escape open the system's list of words, which waits until a person closes it. A window that a test drives
    // has nobody to: it opens none (spec section 23).
    override func complete(_ sender: Any?) {
        if surface?.showsPanels == true { super.complete(sender) }
    }

    // One line is as wide as its text, and at the edge of a text wider than the box the cursor stood just past what shows.
    // So the view is wider than the text by the cursor, and the cursor's own width is brought into view: at the right end
    // of what shows, or at the left in a text that is read from the right.
    var cursorRoom: Double { max(2, surface?.look.theme[.lineThin] ?? 0) }

    override func setConstrainedFrameSize(_ desiredSize: NSSize) {
        let room = isFieldEditor ? cursorRoom : 0
        super.setConstrainedFrameSize(NSSize(width: desiredSize.width + room, height: desiredSize.height))
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        super.scrollRangeToVisible(range)
        guard isFieldEditor, range.length == 0, let layout = textLayoutManager, let text = layout.textContentManager,
            let place = text.location(text.documentRange.location, offsetBy: range.location)
        else { return }
        let room = cursorRoom
        layout.enumerateTextSegments(in: NSTextRange(location: place), type: .standard) { _, cursor, _, _ in
            // Behind a space at the end of a text that is read from the right it is told outside the view.
            scrollToVisible(CGRect(x: max(cursor.minX, 0), y: 0, width: room, height: 1))
            return false
        }
    }

    /// The view of the surface it lies in.
    var host: EditorHost? { enclosingScrollView?.superview as? EditorHost }

    // With "reduce motion" on "nothing slides, fades or blinks" (spec section 13): the system's cursor then
    // stands still. The system calls this at every change of the cursor, so a cursor it made new or set
    // to blink again is put right here. A cursor it hid, or one beside a selection, is left to it.
    // shortcut: the cursor is looked for among the views of the text view, where it was not seen in a window
    // that has the keyboard. That the cursor stands still there with "reduce motion" on was not tried.
    override func updateInsertionPointStateAndRestartTimer(_ restart: Bool) {
        super.updateInsertionPointStateAndRestartTimer(restart)
        let still = surface?.look.reducesMotion == true && selectedRange().length == 0
        for cursor in Self.cursors(in: self) {
            if still, cursor.displayMode != .hidden {
                cursor.displayMode = .visible
            } else if !still, wasStill, cursor.displayMode == .visible {
                cursor.displayMode = .automatic
            }
        }
        wasStill = still
    }

    /// True while the cursor was made to stand still here.
    private var wasStill = false

    private static func cursors(in view: NSView) -> [NSTextInsertionIndicator] {
        ((view as? NSTextInsertionIndicator).map { [$0] } ?? []) + view.subviews.flatMap(cursors)
    }

    /// The field it is lent to now.
    private var lentTo: EntryNode? { surface?.editor === self ? surface?.editing as? EntryNode : nil }

    // While it is lent to a number or a colour field it is spoken as that field is: "height, 30 points,
    // stepper" (CONTROLS, "Number field"). Its role stays a text field's, so that the typing is read.
    override func accessibilityValueDescription() -> String? {
        lentTo?.spoken(typed: string) ?? super.accessibilityValueDescription()
    }

    override func accessibilityRoleDescription() -> String? {
        switch lentTo {
        case is NumberFieldNode: NSAccessibility.Role.incrementor.description(with: nil)
        case is ColorFieldNode: NSAccessibility.Role.colorWell.description(with: nil)
        default: super.accessibilityRoleDescription()
        }
    }

    // A screen reader that asks by an attribute's name gets the system's text view's own role, its own words for
    // it and no name, whatever the methods above say: a test read "AXTextArea", "text field" and no
    // description. So these four come from the methods, and a screen reader hears what the tree shows.
    @available(macOS, deprecated: 10.10, message: "the system's text view is still asked this way")
    nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        // A screen reader asks on the main thread; anywhere else the system's answer stands. The system's own
        // methods may ask the attribute in turn: then too its answer stands.
        guard Thread.isMainThread, Self.fromMethods.contains(attribute) else {
            return super.accessibilityAttributeValue(attribute)
        }
        let said = MainActor.assumeIsolated { () -> String? in
            guard !asking else { return nil }
            asking = true
            defer { asking = false }
            switch attribute {
            case .role: return accessibilityRole()?.rawValue
            case .roleDescription: return accessibilityRoleDescription()
            case .valueDescription: return accessibilityValueDescription()
            default: return accessibilityLabel()
            }
        }
        return said ?? super.accessibilityAttributeValue(attribute)
    }

    /// True while an attribute is answered from the methods.
    private var asking = false

    private nonisolated static let fromMethods: [NSAccessibility.Attribute] = [
        .role, .roleDescription, .valueDescription, .description,
    ]

    // A screen reader is told the box that shows: of a long text that scrolls in its box, not the whole text,
    // most of which is cut off.
    override func accessibilityFrame() -> NSRect {
        guard let host, let window, let surface else { return super.accessibilityFrame() }
        // A short text at the end of its box has a view as wide as the text: the whole line is told.
        let box = isFieldEditor ? host.frame.union(line.intersection(host.shows)) : host.frame
        return window.convertToScreen(surface.convert(box, to: nil))
    }

    // A text area scrolls with the keyboard as it does without it: the surface hands it the distance.
    override func scrollWheel(with event: NSEvent) {
        guard !isFieldEditor, let surface else { return super.scrollWheel(with: event) }
        surface.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        surface?.count(\.down)
        track(event)
    }

    /// Puts the cursor where the pointer is and follows the pointer until the button is let go. The system's
    /// text view takes that "button up" itself, so it is counted here.
    func track(_ event: NSEvent) {
        super.mouseDown(with: event)
        surface?.count(\.up)
    }

    override func keyDown(with event: NSEvent) {
        surface?.count(\.keys)
        // While an input method composes, every key is its own.
        guard !hasMarkedText(), let key = Key(event), let surface else { return super.keyDown(with: event) }
        if surface.keyPressed(key) { return }
        // In one line, a return or an escape that nothing took does nothing: it writes no line and opens no
        // list of the system's.
        if isFieldEditor, key.endsEntry { return }
        // The key of a command that cannot run now does nothing (spec section 7): with ⌃ and ⌥ held the system would write
        // a sign, as Ω for an undo too many, and the redo would be gone.
        let endsLine = [.return, .keypadEnter, .escape].contains(key)
        let isText = key.writes || key.edits || endsLine || key.held.contains(.command)
        if !isText, surface.commands?.has(key, on: surface) == true { return }
        super.keyDown(with: event)
    }

    /// The text it holds, as a string of Swift's own, copied over in one piece. The one the system hands out
    /// is read through the system a unit at a time, and to compare two of those is a walk over the whole text:
    /// 9.8 ms a key press in a text of 10,000 lines, measured.
    var text: String {
        guard let held = textStorage?.mutableString else { return string }
        let utf8 = String.Encoding.utf8.rawValue
        let most = held.maximumLengthOfBytes(using: utf8)
        return withUnsafeTemporaryAllocation(byteCount: most, alignment: 1) { bytes in
            var used = 0
            held.getBytes(
                bytes.baseAddress, maxLength: most, usedLength: &used, encoding: utf8, options: .allowLossy,
                range: NSRange(location: 0, length: held.length), remaining: nil)
            return String(decoding: UnsafeRawBufferPointer(rebasing: bytes[..<used]), as: UTF8.self)
        }
    }

    override func didChangeText() {
        super.didChangeText()
        readAsDrawn()
        surface?.fitEditor(self)
        typed?(text)
    }

    // The painter draws a line without a letter from left to right (`Mark.string`), and so the line that is typed in reads:
    // left to itself the system turns "-5" into "5-" in a window that reads from the right, with the cursor at the other
    // end. What an input method is still composing is left alone.
    private func readAsDrawn() {
        guard isFieldEditor, !hasMarkedText() else { return }
        let direction: NSWritingDirection = Mark.hasLetter(string) ? .natural : .leftToRight
        guard baseWritingDirection != direction else { return }
        baseWritingDirection = direction
        // Turned round, the cursor stands elsewhere in the line.
        scrollRangeToVisible(selectedRange())
    }

    // An undo or a redo changes the text without the call above. The undo list says when one ran; the view
    // has its list only once it is typed in, so every list is heard and the view's own is told apart.
    @objc private func undone(_ notice: Notification) {
        guard (notice.object as AnyObject?) === undoManager else { return }
        readAsDrawn()
        surface?.fitEditor(self)
        typed?(text)
        // The view brings its cursor into view after typing, and not after these. Last, as the value may change the text.
        scrollRangeToVisible(selectedRange())
    }

    /// Starts to hear of undo and redo. Called once, when the view is made.
    func hearUndo() {
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(undone), name: name, object: nil)
        }
    }

    /// A press in a window that is not the front one counts, as it does on the surface around the text.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension Key {
    /// True for a key that a part that takes text keeps for itself (spec section 7): one that writes a
    /// character or works on the text. Return, escape, the function keys and any key with ⌘ or ⌃ held write
    /// nothing, and are offered to the rest of the window.
    var writes: Bool {
        guard held.isDisjoint(with: [.command, .control]) else { return false }
        switch base {
        case .character: return true
        case .function: return false
        case .named(let named): return ![.return, .keypadEnter, .tab, .escape].contains(named)
        }
    }

    /// True for a key the system's text view works on its text with: select all, copy, cut, paste, undo and
    /// redo, those of `movesText`, and the letters that move the cursor and delete with ⌃ held, as the system's
    /// `StandardKeyBinding.dict` has them.
    // shortcut: the keys a user bound for themselves in the system's text views are not known here.
    var edits: Bool {
        guard case .character(let letter) = base else { return movesText }
        if held == .control { return "abdefhklnoptvy".contains(letter) }
        if held == [.control, .shift] { return "abefnpv".contains(letter) }
        return held == .command && "acvxz".contains(letter) || held == [.command, .shift] && letter == "z"
    }

    /// True for a key with ⌘ that the text view has by itself, and no line of the menu bar: an arrow goes to the end of
    /// the line or of the text, and selects on the way with shift; delete takes the line's start away (the system's
    /// `StandardKeyBinding.dict`).
    var movesText: Bool {
        switch base {
        case .named(.left), .named(.right), .named(.up), .named(.down):
            held == .command || held == [.command, .shift]
        case .named(.delete): held == .command
        default: false
        }
    }

    var endsEntry: Bool { [.named(.return), .named(.keypadEnter), .named(.escape)].contains(base) }
}

extension Surface {
    /// Puts the system's text view on the surface, holding `text` with all of it selected, for the part that
    /// has the focus. `placeEditor` gives it its box.
    func edit(
        _ text: String, for node: Node, named label: String, search: Bool = false, typed: @escaping (String) -> Void
    ) {
        endEditing()
        let (host, editor) = lent ?? lentEditor()
        lent = (host, editor)
        // The box of the field before is forgotten, so that the text of this one is fitted to its own box.
        _ = host.put(in: .zero, showing: .infinite)
        editor.setAccessibilitySubrole(search ? .searchField : nil)
        editor.setAccessibilityLabel(label)
        editor.setAccessibilityHelp(node.hintLine.isEmpty ? nil : look.written(node.hintLine))
        addSubview(host)
        self.editor = editor
        editing = node
        // The line of the field before is not this one's.
        editor.line = .zero
        editor.string = text
        editor.selectAll(nil)
        editor.typed = typed
        window?.makeFirstResponder(editor)
        itemsChanged()
    }

    /// Gives the text view the box of a line of text, as the painter would draw that line there, and the look
    /// of the theme worn now.
    func placeEditor(in line: CGRect) {
        guard let editor, let editing, let host = editor.host else { return }
        editor.line = line
        let font = wear(editor, ink: .ink)
        // The text stands where it stands at rest: on the painter's baseline.
        let layout = NSLayoutManager()
        let baseline = Painter.baseline(of: font, inLineAt: line.minY, tall: line.height, scale: scale)
        let top = baseline - layout.defaultBaselineOffset(for: font as NSFont)
        let tall = layout.defaultLineHeight(for: font as NSFont)
        var frame = CGRect(x: line.minX, y: top, width: line.width, height: tall)
        // A text that stands at the end or in the middle: the view is as wide as the text and the cursor behind it, and
        // stands there itself. One wider than its box fills it and scrolls, as every other does.
        // shortcut: a space typed last in Hebrew or Arabic at the end moves the text by its width once a letter follows; ask
        // the layout for the widths of both ends when somebody writes much of that in such a field.
        let align = (editing as? EntryNode)?.align ?? .start
        let wide = align == .start ? line.width : widthTyped(in: editor)
        let fits = wide < line.width
        if fits {
            frame.origin.x += align.before(line.width - wide)
            frame.size.width = wide + editor.cursorRoom
        }
        guard host.put(in: frame, showing: view(of: editing)) else { return }
        // As tall as the line, and as wide as the box or its text, whichever is more.
        editor.minSize = frame.size
        editor.setFrameSize(CGSize(width: max(editor.frame.width, frame.width), height: tall))
        editor.sizeToFit()
        // The view scrolled for the letter that is new, before it was given the room for it.
        if fits { host.scroll?.contentView.scroll(to: .zero) }
        editor.scrollRangeToVisible(editor.selectedRange())
    }

    private func widthTyped(in editor: FieldEditor) -> Double {
        look.fonts.width(
            of: editor.string, family: look.theme[.fontMono], size: look.theme[.textBody], bold: false, kept: false)
    }

    /// The text of the view changed: one that stands at the end of its box, or in the middle, stands there still.
    func fitEditor(_ changed: FieldEditor) {
        guard changed === editor, changed.isFieldEditor, !changed.line.isEmpty,
            let align = (editing as? EntryNode)?.align, align != .start
        else { return }
        placeEditor(in: changed.line)
    }

    /// The text view that every field of the surface is lent in turn. One is kept rather than one made for
    /// each field typed in: the system keeps records of its own for every scroll view laid out, and a new
    /// one each time grew the long run's footprint past its limit.
    private func lentEditor() -> (host: EditorHost, editor: FieldEditor) {
        let (host, editor) = newEditor()
        editor.isFieldEditor = true
        // One line as long as its text: the view scrolls sideways inside the box.
        editor.textContainer?.widthTracksTextView = false
        editor.textContainer?.size = CGSize(width: Double.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        editor.isHorizontallyResizable = true
        editor.isVerticallyResizable = false
        editor.maxSize = CGSize(width: Double.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        editor.setAccessibilityRole(.textField)
        return (host, editor)
    }

    /// A text view as every part that takes text has it: plain text, its own undo, no ground of its own, in a
    /// scroll view that draws nothing itself.
    func newEditor() -> (host: EditorHost, editor: FieldEditor) {
        let scroll = NSScrollView(frame: .zero)
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        let host = EditorHost(frame: .zero)
        host.clipsToBounds = true
        host.addSubview(scroll)
        let editor = FieldEditor(frame: .zero)
        editor.surface = self
        editor.isRichText = false
        editor.importsGraphics = false
        // What is typed stays as it is typed, whatever macOS is set to: a command with "--" or straight quotes in it, or the
        // name of a file, would be another one. The marks under a misspelt word are the user's to have.
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.inlinePredictionType = .no
        editor.mathExpressionCompletionType = .no
        editor.drawsBackground = false
        editor.allowsUndo = true
        editor.focusRingType = .none
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.setAccessibilityEnabled(true)
        editor.hearUndo()
        scroll.documentView = editor
        return (host, editor)
    }

    /// Gives a text view the face and the colours of the theme worn now, and answers the face.
    @discardableResult func wear(_ editor: FieldEditor, ink: Token<Color>) -> CTFont {
        let theme = look.theme
        let area = editor === self.editor ? editing as? TextAreaNode : nil
        let font = font(area?.face ?? .mono)
        if let area, let looks = area.paragraphs {
            wear(editor, ink, looks, plain: font, bold: self.font(area.face, bold: true))
        } else {
            // Equal, and not the same: the system shares the attributes of texts that look alike.
            if editor.font != font as NSFont { editor.font = font as NSFont }
            editor.textColor = NSColor(cgColor: theme[ink].cgColor)
        }
        editor.insertionPointColor = NSColor(cgColor: theme[.ink].cgColor)
        editor.selectedTextAttributes = [.backgroundColor: NSColor(cgColor: theme[.tint].cgColor) as Any]
        return font
    }

    /// The face that is typed in, in the theme worn now.
    func font(_ face: Text.Face, bold: Bool = false) -> CTFont {
        let theme = look.theme
        return look.fonts.line(
            "", family: theme[face.family], size: theme[face.size], bold: bold, evenDigits: face.isData
        ).font
    }

    /// The same for an area whose paragraphs have looks of their own. A layout that changes none of it dresses nothing.
    private func wear(
        _ editor: FieldEditor, _ ink: Token<Color>, _ looks: @escaping @MainActor (String) -> TextArea.Paragraph,
        plain: CTFont, bold: CTFont
    ) {
        let theme = look.theme
        let isOff = ink == .off
        func color(_ rank: Rank) -> NSColor { NSColor(cgColor: theme[isOff ? .off : rank.color].cgColor) ?? .textColor }
        let was = editor.dress
        let isWorn =
            was?.plain === plain && was?.bold === bold
            && [Rank.ink, .muted, .accent, .warning, .problem].allSatisfy { was?.ink($0) == color($0) }
        guard !isWorn else { return }
        editor.dress = FieldEditor.Dress(plain: plain as NSFont, bold: bold as NSFont, ink: color, looks: looks)
        editor.typingAttributes = [.font: plain as NSFont, .foregroundColor: color(.ink)]
        editor.textStorage?.beginEditing()
        editor.dress(NSRange(location: 0, length: editor.textStorage?.length ?? 0))
        editor.textStorage?.endEditing()
    }

    /// Takes the text view away. The part that had it reads its text before.
    func endEditing() {
        guard let editor else { return }
        let (wasFirst, node) = (window?.firstResponder === editor, editing)
        self.editor = nil
        editing = nil
        // An area keeps what the view showed of it, and the steps of its typing, for when it is lent the view
        // again.
        if !editor.isFieldEditor { (node as? TextAreaNode)?.handedBack(editor) }
        editor.steps = nil
        editor.typed = nil
        editor.dress = nil
        // Neither the text nor the steps of this typing stay in the view lent to the next part.
        editor.string = ""
        editor.host?.removeFromSuperview()
        if wasFirst { window?.makeFirstResponder(self) }
        itemsChanged()
    }

    /// Draws what the text view holds into a picture of the surface, with the painter's own calls: the text
    /// where it stands, what is selected on `color.tint`, and a line where the cursor is. A picture so holds
    /// the same pixels on every Mac; on screen the text, the selection and the cursor are the system's.
    func paintEditor(_ painter: Painter) {
        guard let editor, editor.isFieldEditor, let host = editor.host else { return }
        let (line, selected) = (editor.line, editor.selectedRange())
        let start = host.box.minX - (editor.enclosingScrollView?.documentVisibleRect.minX ?? 0)
        // In a text that is read from the right the end of the selection lies before its start.
        // shortcut: one that takes in text of both directions is drawn as one piece.
        let ends = [selected.location, NSMaxRange(selected)].map { painter.place(of: $0, in: editor.string) }
        let before = min(ends[0], ends[1])
        let wide = selected.length > 0 ? abs(ends[1] - ends[0]) : painter.theme[.lineThin]
        // The cursor of a text at the end of its box stands behind it.
        let room = CGRect(
            x: line.minX, y: line.minY, width: max(line.maxX, host.box.maxX) - line.minX, height: line.height)
        painter.clipped(to: room.intersection(host.shows)) {
            painter.fill(
                CGRect(x: start + before, y: line.minY, width: wide, height: line.height),
                selected.length > 0 ? .tint : .ink)
            painter.text(editor.string, at: CGPoint(x: start, y: line.minY))
        }
    }

    /// Has a screen reader say this: now, for a problem that appeared (CONTROLS, "Text field"); when it has
    /// said what it was saying, for news that can wait, such as how far work has come.
    func say(_ text: String, now: Bool = true) {
        #if DEBUG
            said = text
        #endif
        let priority: NSAccessibilityPriorityLevel = now ? .high : .medium
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: priority.rawValue])
    }
}

/// The box of a surface that one of the system's text views lies in. What a scrolled area cuts off of the
/// part is cut off of this view, so there the text neither shows nor takes a press.
final class EditorHost: NSView {
    /// The whole box, in the surface's points. The frame is what shows of it.
    private(set) var box = CGRect.zero
    /// What of the surface showed when the box was given.
    private(set) var shows = CGRect.infinite

    override var isFlipped: Bool { true }

    var scroll: NSScrollView? { subviews.first as? NSScrollView }

    /// Gives it its box and the part of the surface it may show in. True when the box has another size than
    /// before: then the text in it is fitted again.
    func put(in new: CGRect, showing view: CGRect) -> Bool {
        let shown = new.intersection(view)
        let part = shown.isNull ? CGRect(origin: new.origin, size: .zero) : shown
        if frame != part { frame = part }
        let inner = CGRect(x: new.minX - part.minX, y: new.minY - part.minY, width: new.width, height: new.height)
        if scroll?.frame != inner { scroll?.frame = inner }
        defer { (box, shows) = (new, view) }
        return new.size != box.size
    }
}
