import CoreGraphics

/// What every field that takes text is: a label, a box, the text at rest, and the system's text view in the
/// box while it has the focus (CONTROLS, "Entering").
@MainActor class EntryNode: ControlNode {
    // shortcut: a field keeps its label, its icon and its buttons where they are in a left-to-right window;
    // turn it with the text view's own direction when a right-to-left language is shipped.
    override var mirrorsInside: Bool { false }

    /// Data, not look: how many `motion.slow` without a key make a pause in typing.
    private static let pause = 3.0

    private let labelGiven: String
    private let placeholderGiven: String
    private let mixed: Reading<Bool>?
    private var label = (written: "", shown: "")
    /// What a screen reader says in place of the label, where that is another name.
    var spokenGiven: String? { nil }
    private var spoken: String {
        spokenGiven.map { surface?.look.written($0) ?? $0 } ?? label.written
    }
    private var placeholder = ""
    /// The box of the field, counted from the node's corner.
    private(set) var box = CGRect.zero
    /// What is wrong with the text, as the app's check said it. Nil while nothing is, or nothing is shown yet.
    private(set) var problem: String?
    /// The same, for what is drawn and spoken: a field that is off can not be put right, and shows none.
    private var shownProblem: String? { isOff ? nil : problem }
    /// Where the app is told that the field shows something it does not take.
    var refusing: Value<Bool>?
    /// The text of the mark, which escape puts back also past a return. The mark is set as the focus comes and at
    /// each change from elsewhere after it. Nil for a field that goes back to what stood before the typing.
    private var before: String?
    /// True for a field whose things differed at the mark.
    private var differed = false
    /// What the returns in a field of things that differed changed since the mark: escape puts it back.
    private var taken: History.Recording?
    /// What the field last knew of its value, to tell a change of it. Nil until it first heard of one: the first
    /// is a change, whatever the text.
    private var seen: (text: String, isMixed: Bool)?
    /// True while the field changes its value itself: what the app makes of that is no change from elsewhere.
    private var isChanging = false
    /// A text that was left with a problem the user had not been shown yet: the field keeps it, at rest and
    /// when the focus comes back, with its message. Nil for every other field.
    private(set) var kept: String?
    private var isChecked = false
    private var waiting: Beat?
    private var top = 0.0
    private var line = 0.0
    private var boxHeight = 0.0
    private var fitted = FittedText()
    private var fittedLabel = FittedText()
    private var inset = 0.0
    /// The room of what stands before and after the text, with the space between.
    private var lead = 0.0
    private var trail = 0.0
    private var icon = 0.0
    private var target = 0.0
    /// The lines of the problem's message, as wide as the field lets them be.
    private var lines = ProblemLines()
    /// The width the message was measured at, and the lines it made there.
    private var laid = (width: 0.0, rows: 0)
    var message: [String] { lines.rows }

    init(label: String, placeholder: String, mixed: Reading<Bool>?, when enabled: Reading<Bool>?) {
        labelGiven = label
        placeholderGiven = placeholder
        self.mixed = mixed
        super.init(when: enabled)
        if let mixed { follow(mixed) }
    }

    // MARK: Steps

    /// Data, not look: the part of a step that option gives.
    static let fine = 0.1

    /// How many steps the keys held now make of one.
    static func pace(_ held: Key.Held) -> Double {
        held.contains(.shift) ? leap : (held.contains(.option) ? fine : 1)
    }

    /// The steps an arrow key asks a value for: up is one, down is one back. Nil for every other key.
    static func steps(of key: Key) -> Double? {
        let plain = Key(key.base)
        guard plain == .up || plain == .down, key.held.isDisjoint(with: [.command, .control]) else { return nil }
        return (plain == .up ? 1 : -1) * pace(key.held)
    }

    // MARK: What a kind of field answers

    /// The value as the text the field shows.
    func valueText() -> String { "" }

    /// Takes what was typed: after a key, or with `done` on return and on leaving the field.
    func take(_ typed: String, done: Bool) {}

    /// True for a field whose escape goes back to the text it had when the focus came, past a return: a text
    /// field and a text area. A number field goes back to the number before the typing.
    var keepsTextOfFocus: Bool { false }

    /// What stands in the field once this text was taken: itself, where nothing else is said.
    func standing(for typed: String) -> String { typed }

    /// What is wrong with this text and how to fix it. Nil when nothing is.
    func problem(in typed: String) -> String? { nil }

    /// False for a field whose label is spoken and not drawn.
    var showsLabel: Bool { true }
    /// What a double click on its name does (`resets`).
    var reset: (@MainActor () -> Void)? { nil }
    /// Where the text stands in its box.
    var align: Align { .start }

    /// What stands at the end of the box after the text, such as a unit.
    var suffix: String { "" }

    /// An icon at the start of the box.
    var leadIcon: Icon.Name? { nil }

    /// True for a field that starts with a square of a colour.
    var hasSwatch: Bool { false }

    /// The colour of that square. Nil leaves it empty.
    var swatch: Color? { nil }

    /// A button at the end of the box: its icon, its spoken name and what a press does. Room is kept for it
    /// also while it does not show.
    var endButton: (icon: Icon.Name, name: String, press: () -> Void)? { nil }

    /// False while the end button does not show: a clear button in an empty field.
    var showsEndButton: Bool { true }

    /// True for a field that a screen reader calls a search field.
    var isSearch: Bool { false }

    /// True for a text area: several lines, which it shows itself while another part has the keyboard.
    var hasLines: Bool { false }

    /// Puts the system's text view into the box, for the typing that starts now. A field is lent the view of
    /// the surface's fields, on the line where its text stands at rest, holding its text all selected.
    func startTyping(on surface: Surface) {
        let text = kept ?? untyped
        surface.edit(text, for: self, named: surface.look.written(spokenGiven ?? labelGiven), search: isSearch) {
            [weak self] in
            self?.typed($0)
        }
        surface.placeEditor(in: textLine.offsetBy(dx: frame.minX, dy: frame.minY))
    }

    /// A text area shows this text, set by the app while the area is not typed in.
    func rest(_ text: String) {}

    /// A text area's lines stand in this box of the node, of which `view`, on the surface, shows.
    func place(area box: CGRect, showing view: CGRect) {}

    /// The face of what is typed: a text area may have the one a paragraph is read in.
    var face: Text.Face { .mono }

    /// Draws a text area's lines, and the placeholder in the box `placeholder` is given while it has no text.
    func drawLines(_ painter: Painter, placeholder: (CGRect) -> Void) {}

    /// The value's text as it is drawn while the field is not typed in: what the app shortens it to. Nothing else reads it.
    var shortText: String { valueText() }

    /// What a screen reader is told the field holds while it is not typed in.
    var restingValue: String { kept.map { said(typed: $0) ?? $0 } ?? (isMixed ? Words.mixed : valueText()) }

    /// What a screen reader is told the field holds while this text is typed in it, where that is more than
    /// the text: a number with its unit, a colour in words. Nil leaves the text.
    func said(typed text: String) -> String? { nil }

    /// The same, for the system's text view that is lent to the field: things that differ while nothing is
    /// typed are "mixed", as the field shows.
    final func spoken(typed text: String) -> String? { isMixed && text.isEmpty ? Words.mixed : said(typed: text) }

    /// How tall the box is when the field is this wide.
    func boxTall(_ theme: Theme, width: Double) -> Double { theme[.sizeControl] }

    // MARK: Editing

    final var isMixed: Bool { mixed?.value == true }
    /// The system's text view, while this field has it.
    final var editor: FieldEditor? { surface?.editing === self ? surface?.editor : nil }
    /// What stands in the text view while nothing is typed: the value, and no text for things that differ.
    private var untyped: String { isMixed ? "" : valueText() }

    /// What escape goes back to from here on: what the field holds now.
    private func mark() {
        // Things that differ have no one text to go back to once a return gives them all one.
        before = keepsTextOfFocus && !isMixed ? valueText() : nil
        differed = isMixed
        taken = nil
    }

    /// The field changes its value itself.
    private func change(_ work: () -> Void) {
        isChanging = true
        work()
        isChanging = false
        seen = (valueText(), isMixed)
    }

    override var takesText: Bool { true }

    // A message under the field is as tall as the field's width makes it.
    override var wrapsItself: Bool { true }

    // A click, the field's own key and a screen reader's "press" all put the cursor into it.
    override func act() { surface?.focus(self) }

    override func focusChanged() {
        guard let surface else { return }
        if hasFocus {
            mark()
            seen = (valueText(), isMixed)
            startTyping(on: surface)
            // A text that was kept is typed in still: escape puts back the value.
            editor?.settled = untyped
            kept = nil
        } else if let editor {
            let shown = problem
            let text = editor.text
            commit()
            let isRefused = editor.isEdited
            taken = nil
            surface.endEditing()
            // A problem the user was not shown yet appears as the field is left, beside the text it speaks of,
            // which the field keeps. One that was shown goes, and the field shows its value again.
            if isRefused, let problem, problem != shown, text != valueText() {
                kept = text
            } else {
                show(problem: isMixed ? nil : problem(in: valueText()))
            }
        }
        changed()
    }

    /// The text the field holds now: what is being typed, or the value.
    private var current: String { editor?.string ?? valueText() }
    final var holdsText: Bool { !current.isEmpty }

    /// Empties the field for good.
    final func clear() {
        waiting = nil
        editor?.string = ""
        change { take("", done: true) }
        kept = nil
        show(problem: nil)
        changed()
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        super.pointerDown(at: point, clicks: clicks)
        if clicks == 2, showsLabel, point.y < top { putBack() }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        super.pointerUp(at: point, inside: inside)
        if inside, !isOff, let end = shownEnd, endArea.contains(point) { end.press() }
    }

    /// What is wrong with the text the view holds. Things that differ and were not given a text have no one
    /// text that could be wrong.
    private func problemNow(in text: String) -> String? {
        isMixed && editor?.isEdited != true ? nil : problem(in: text)
    }

    final func typed(_ text: String) {
        // The view shows this text already: a value that takes it as it is finds nothing to put back.
        seen = (text, isMixed)
        change { take(text, done: false) }
        // The clear button and the placeholder go with the first letter and come back with the last.
        if endButton != nil || hasLines || isMixed || !placeholder.isEmpty { changed() }
        // A problem that is gone goes at once. One that came waits until the user stops typing.
        if problem != nil, problem(in: text) == nil { show(problem: nil) } else { tellRefused() }
        guard let surface else { return }
        waiting = surface.beats.after(Self.pause * surface.look.theme[.motionSlow]) { [weak self] in
            guard let self else { return }
            waiting = nil
            if let text = editor?.text { show(problem: problemNow(in: text)) }
        }
    }

    /// True for a field that keeps its old value while what is typed has a problem.
    var refuses: Bool { false }

    override func takeTyped() { commit() }

    /// Return and leaving the field: the text is taken for good, and a problem shows without a wait.
    final func commit() {
        waiting = nil
        guard let editor else { return }
        let text = editor.text
        // Nothing to take: also where the app wrote the typed text anew, which may have a problem all the same.
        guard text != editor.settled else { return show(problem: problemNow(in: text)) }
        // Things that differed are noted as they are given the text, with what the app sets from it. Within a
        // command, the command's own step notes them.
        if differed, History.recording == nil {
            let recording = taken ?? History.Recording(ofField: true)
            History.$recording.withValue(recording) { change { take(text, done: true) } }
            taken = recording
        } else {
            change { take(text, done: true) }
        }
        show(problem: problem(in: standing(for: text)))
        // A text with a problem stays as it was typed, and escape still puts back the one before it.
        guard problem == nil else { return }
        // Things that differed were given one text. The empty text the field started with is not theirs:
        // undo does not go back to it, as escape does not.
        if differed { editor.forgetSteps() }
        // What was typed may stand for something else: a sum for its result.
        let now = valueText()
        if text != now { editor.string = now }
        // Things that still differ agree with no text but the empty one the field starts with.
        editor.settled = untyped
        tellRefused()
    }

    /// A double click on the name.
    final func putBack() { if !isOff, let reset { step(reset) } }

    /// Sets the value by a step, not by typing: the field shows it, in the text view all of it selected, what was
    /// typed or kept before is forgotten, and the value is checked as it stands.
    final func step(_ set: () -> Void) {
        waiting = nil
        change(set)
        kept = nil
        if let editor {
            editor.string = untyped
            editor.selectAll(nil)
        }
        show(problem: problemNow(in: valueText()))
    }

    /// True while a value other than the one that was typed is taken, until the press, the key or the command that took it
    /// is over: it does not go to work with a value that the user has not seen.
    private(set) var isHeld = false

    /// The value that was taken is another one than was typed.
    final func tookAnother() {
        isHeld = true
        // The field itself: it may be gone when the press is over, and tells the app all the same.
        surface?.onceInputIsOver {
            self.isHeld = false
            self.tellRefused()
        }
    }

    /// The app hears of a refused text from the letter on that makes it one, before any message shows.
    private func tellRefused() {
        guard let refusing else { return }
        let refused = !isOff && (isHeld || problemNow(in: editor?.text ?? kept ?? valueText()) != nil)
        if refusing.value != refused { refusing.value = refused }
    }

    override func enabledChanged() {
        super.enabledChanged()
        tellRefused()
    }

    // A field that is gone, as with a panel that folds, refuses nothing: the value holds what it took last.
    override weak var surface: Surface? {
        didSet { if surface == nil, oldValue != nil, refusing?.value == true { refusing?.value = false } }
    }

    private func show(problem new: String?) {
        defer { tellRefused() }
        guard new != problem else { return }
        problem = new
        if let new, let surface { surface.say(surface.look.written(new)) }
        resized()
        changed()
    }

    override func key(_ key: Key) -> Bool {
        guard !isOff, let editor else { return false }
        switch key {
        case .return, .keypadEnter:
            commit()
            if editor.isFieldEditor {
                if problem == nil, leavesOnReturn {
                    surface?.focusOutside()
                    return true
                }
                editor.selectAll(nil)
            }
            // Not taken: the window's main button is pressed next, if it has one. It is not while the value is an older
            // one than the field shows.
            return refuses && problem != nil
        case .escape:
            // A return gave things that differed one text: what it changed goes back. They differ again, or have
            // the one value that a step gave them before the typing.
            if let taken {
                self.taken = nil
                waiting = nil
                change { taken.putBack() }
                editor.string = untyped
                if editor.isFieldEditor { editor.selectAll(nil) }
                show(problem: nil)
                changed()
                return true
            }
            // A return took a text and kept the focus: that text is in the value, and escape takes it back.
            let wasTaken = before != nil && valueText() != before
            guard wasTaken || editor.isEdited else { return false }
            waiting = nil
            let back = before ?? editor.settled
            editor.string = back
            if editor.isFieldEditor { editor.selectAll(nil) }
            change { take(back, done: wasTaken) }
            // The typing has ended: the text that is back is checked as it stands.
            show(problem: problemNow(in: back))
            // An empty text back shows the placeholder again.
            changed()
            return true
        default: return false
        }
    }

    override func valueChanged() {
        let now = (text: valueText(), isMixed: isMixed)
        if seen.map({ $0 != now }) ?? true {
            seen = now
            if let editor {
                let text = isChanging ? now.text : untyped
                if editor.text != text { editor.string = text }
                // What is typed from here on is a change of this value.
                editor.settled = untyped
            } else {
                rest(now.text)
                kept = nil
            }
            // A value set from elsewhere is checked as it stands, and a text that was typed or kept is gone.
            if !isChanging {
                mark()
                waiting = nil
                show(problem: problemNow(in: now.text))
            }
        }
        // While it is typed in, the system's text view tells a screen reader itself.
        if editor == nil { super.valueChanged() } else { changed() }
    }

    // MARK: Layout and drawing

    /// The text at rest and its colour: the value, or the placeholder, or the word for things that differ.
    var resting: (text: String, ink: Token<Color>) {
        let look = surface?.look
        if let kept { return (kept, isOff ? .off : .ink) }
        if isMixed { return (look?.shown(Words.mixed) ?? Words.mixed, isOff ? .off : .muted) }
        if valueText().isEmpty { return (placeholder, isOff ? .off : .muted) }
        let short = shortText
        return (short.isEmpty ? valueText() : short, isOff ? .off : .ink)
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        label.written = look.written(labelGiven)
        label.shown = look.shown(label.written)
        placeholder = look.shown(look.written(placeholderGiven))
        // Under the label there is room for the focus ring, which stands off the box.
        top = showsLabel ? theme.lineHeight(.textSmall) + theme[.space2] : 0
        // A value that is wrong when the field first shows says so, without a word spoken.
        if !isChecked {
            isChecked = true
            problem = problem(in: valueText())
            tellRefused()
        }
        line = theme.lineHeight()
        let least = theme[.sizeTarget] + theme[.sizeTarget]
        let wanted = Self.targetsWide * theme[.sizeTarget]
        let wide = pass.room.isFinite ? max(pass.room, least) : wanted
        if shownProblem != nil || hasLines { pass.turnsOnRoom = true }
        // Measured on a copy: the lines that are drawn are those of the width the field was given.
        var measured = lines
        measured.lay(shownProblem, width: pass.placed(wide), theme, look)
        laid = (pass.placed(wide), measured.rows.count)
        boxHeight = boxTall(theme, width: wide)
        let height = top + max(boxHeight, theme[.sizeTarget]) + measured.height(theme)
        return Request(least: CGSize(width: least, height: height), wanted: CGSize(width: wanted, height: height))
    }

    override func arrange(_ pass: LayoutPass) {
        let theme = pass.theme
        let area = max(boxHeight, theme[.sizeTarget])
        box = CGRect(x: 0, y: pass.onPixels(top + (area - boxHeight) / 2), width: frame.width, height: boxHeight)
        lines.lay(shownProblem, width: frame.width, theme, surface?.look)
        // Where the field's width makes another number of lines than it asked room for, they are broken at the
        // width they were measured at: they then fill the room under the box, neither over it nor short of it.
        if lines.rows.count != laid.rows { lines.lay(shownProblem, width: laid.width, theme, surface?.look) }
        inset = theme[.space3]
        icon = theme[.sizeIcon]
        lead = leadIcon == nil && !hasSwatch ? 0 : icon + theme[.space2]
        trail =
            (suffix.isEmpty ? 0 : theme[.space2] + width(suffix, theme))
            + (endButton == nil ? 0 : theme[.space2] + icon)
        target = theme[.sizeTarget]
        if hasLines {
            // Drawn in by more than its size, it is the system's box without a place, which no view takes.
            let inner = box.insetBy(dx: inset, dy: theme[.space2])
            place(area: inner.isNull ? .zero : inner, showing: pass.view)
        } else if surface?.editing === self {
            surface?.placeEditor(in: textLine.offsetBy(dx: frame.minX, dy: frame.minY))
        }
    }

    private var shownEnd: (icon: Icon.Name, name: String, press: () -> Void)? { showsEndButton ? endButton : nil }

    /// Where the end button is drawn, and where a click counts as one on it: at least `size.target` a side.
    private var endBox: CGRect {
        CGRect(x: box.maxX - inset - icon, y: box.midY - icon / 2, width: icon, height: icon)
    }
    private var endArea: CGRect {
        let grow = max(target - icon, 0) / 2
        return endBox.insetBy(dx: -grow, dy: -grow)
    }

    /// Where the line of text stands in the box, counted from the node's corner.
    private var textLine: CGRect {
        CGRect(
            x: box.minX + inset + lead, y: box.midY - line / 2,
            width: max(box.width - inset - inset - lead - trail, 0), height: line)
    }

    override var ringBox: CGRect { box }

    /// The one line of text the field draws itself, whole, and the room it is cut to. Nil while the system's text
    /// view shows a text, which scrolls and is not cut, and for the lines of an area.
    private var ownLine: (text: String, ink: Token<Color>, isPlaceholder: Bool, room: Double)? {
        // Asked of the text's length: reading the text itself copies all of it.
        let isEmpty = editor.map { $0.textStorage?.length == 0 }
        if hasLines {
            guard isEmpty ?? restingValue.isEmpty else { return nil }
            return (placeholder, isOff ? .off : .muted, true, box.width - 2 * inset)
        }
        // While it has the focus the system's text view shows the text. While nothing is typed there, the
        // placeholder stays, as in the system's own fields, and things that differ show "mixed" (CONTROLS:
        // "drawn where the value would be"): the hint of what to type stays until the user types.
        if isEmpty == false { return nil }
        if isEmpty == true, !isMixed { return (placeholder, .muted, true, textLine.width) }
        let isPlaceholder = kept == nil && !isMixed && valueText().isEmpty
        return (resting.text, resting.ink, isPlaceholder, textLine.width)
    }

    // "Text that does not fit is cut … The full text is in the tooltip" (spec section 10): the text in the box, where
    // the pointer is on it, or else the label over it. The keyboard has no point: it is told of the label first.
    override func told(at point: CGPoint?) -> Told? {
        if var told = super.told(at: point) {
            // Its own name, also while the text view speaks for it and is no item of its.
            told.name = spoken
            return told
        }
        guard let look = surface?.look else { return nil }
        let theme = look.theme
        func cutText() -> String? {
            guard let own = ownLine else { return nil }
            let shown = fitted(own.text, to: own.room, size: theme[.textBody]) {
                look.fonts.width(
                    of: $0, family: theme[.fontMono], size: theme[.textBody], bold: false, kept: false)
            }
            let whole = own.isPlaceholder || kept != nil || isMixed ? own.text : valueText()
            return shown == whole ? nil : whole
        }
        let isLabelCut = showsLabel && width(label.shown, theme, size: .textSmall) > frame.width
        let cutLabel = isLabelCut ? label.shown : nil
        let line =
            switch point.map(box.contains) {
            case true?: cutText() ?? cutLabel
            case false?: cutLabel
            case nil: cutLabel ?? cutText()
            }
        return line.map { Told(name: "", key: nil, line: $0, isVerbatim: true) }
    }

    /// True while a drag on the field changes its value: it is then drawn as a control that is held.
    var isDragged: Bool { false }

    override func draw(_ painter: Painter) {
        if showsLabel {
            let shown = fittedLabel(label.shown, to: frame.width, size: .textSmall, painter)
            painter.text(shown, at: .zero, size: .textSmall, isOff ? .off : .muted)
        }
        if isDragged { painter.fill(box, .track, rounded: true) }
        painter.outline(
            box, shownProblem != nil ? .bad : (isOff ? .line : (isOver || isDragged ? .ink : .edge)), rounded: true)
        // A placeholder is slanted as well as muted, so that colour is not its only sign (spec section 13).
        func drawOwnLine(at corner: CGPoint) {
            guard let own = ownLine else { return }
            let shown = fitted(own.text, to: own.room, painter)
            let free = align == .start || hasLines ? 0 : own.room - painter.width(of: shown)
            let at = CGPoint(x: corner.x + align.before(max(free, 0)), y: corner.y)
            painter.text(shown, at: at, size: face.size, own.ink, face: face, italic: own.isPlaceholder)
        }
        if hasLines {
            // An empty area shows the placeholder on its first line.
            drawLines(painter) { inner in
                guard let lift = surface?.areaLines(face).lift else { return }
                drawOwnLine(at: CGPoint(x: inner.minX, y: inner.minY + lift))
            }
        } else {
            drawOwnLine(at: textLine.origin)
        }
        let place = CGRect(x: box.minX + inset, y: box.midY - icon / 2, width: icon, height: icon)
        if let leadIcon { painter.stroke(leadIcon.strokes, grid: IconShapes.grid, in: place, isOff ? .off : .muted) }
        if hasSwatch {
            // The outline keeps a colour that is the window's own in sight.
            if let swatch { painter.fill(place, color: swatch) }
            painter.outline(place, isOff ? .line : .edge)
        }
        if !suffix.isEmpty {
            painter.text(
                suffix, at: CGPoint(x: box.maxX - inset - painter.width(of: suffix), y: textLine.minY),
                isOff ? .off : .muted)
        }
        if let end = shownEnd {
            painter.stroke(end.icon.strokes, grid: IconShapes.grid, in: endBox, isOff ? .off : .muted)
        }
        lines.draw(painter, bottom: frame.height)
    }

    override var items: [Item] {
        var items: [Item] = []
        // While it has the focus the text view speaks for itself.
        if editor == nil {
            items.append(
                item(
                    hasLines ? .textArea : (isSearch ? .searchField : .textField), name: spoken,
                    value: restingValue))
        }
        if let end = shownEnd {
            var button = Item(.button, name: end.name, box: endArea, press: isOff ? nil : end.press)
            button.isOff = isOff
            items.append(button)
        }
        if let problem = shownProblem, let look = surface?.look {
            items.append(ProblemLines.item(problem, under: box, in: frame, look))
        }
        return items
    }
}
