import CoreGraphics

/// Records a shortcut (CONTROLS, "Key field").
///
/// ```swift
/// let split = Value<Key?>(.command("k"))
/// KeyField("Shortcut for split clip", key: split) { key in
///     key == .command("q") ? "macOS keeps ⌘Q for itself. Choose another key." : nil
/// }
/// ```
///
/// It shows its key. Return, space or a click starts recording, and the next key, with whatever is held, is
/// the new shortcut. Escape, a second click and leaving the field call the recording off. Delete removes
/// the shortcut. Tab is never taken: it moves on, as everywhere. The field is as wide while it records as at
/// rest, so nothing beside it moves.
///
/// A key macOS keeps for itself is refused with the reason, whatever `check` says; `check` adds the app's own.
///
/// With a `clash`, a key that another command has is shown and not taken: the field says whose it is, and
/// return takes it over while escape keeps the old one. The app then takes the key from the other command.
/// Without one, a key that a command of the window or the app has is refused with the command's name. A
/// panel's commands do not count: the field cannot know which place its key is for, and a panel's command may
/// share a key with the window's (spec section 7). An app that records the keys of a panel's commands gives a
/// `clash`.
///
/// Cost: one node; a change draws the field again and nothing else.
public struct KeyField: BuiltIn {
    let name: String
    let key: Value<Key?>
    let enabled: Reading<Bool>?
    let check: (@MainActor (Key) -> String?)?
    let clash: (@MainActor (Key) -> String?)?

    /// A field that records a shortcut.
    /// - Parameters:
    ///   - name: what the shortcut is for, for a screen reader: "Shortcut for split clip". `labelled()`
    ///     draws it before the field.
    ///   - key: the shortcut, or nil for none.
    ///   - enabled: while it reads false the field is off.
    ///   - check: why this key cannot be the shortcut, and what to do, or nil when it can. A refused key is
    ///     not taken, and the reason shows under the field.
    ///   - clash: the name of the command that has this key now, or nil when none has. The field then asks
    ///     before it takes the key.
    public init(
        _ name: String, key: Value<Key?>, when enabled: Reading<Bool>? = nil,
        check: (@MainActor (Key) -> String?)? = nil, clash: (@MainActor (Key) -> String?)? = nil
    ) {
        self.name = name
        self.key = key
        self.enabled = enabled
        self.check = check
        self.clash = clash
    }

    func node() -> Node { KeyFieldNode(self) }
}

@MainActor final class KeyFieldNode: ControlNode {
    override var needsKeys: Bool { true }
    private let field: KeyField
    private(set) var isRecording = false
    /// Why the key pressed last was refused. Nil once the next recording starts.
    private(set) var problem: String?
    /// A key that another command has, shown until the user takes it over or keeps the old one.
    private var asked: Key?
    /// The click areas of "take it over" and "keep the old one", and the two as the theme shows them.
    private var choices: [CGRect] = []
    private var choiceWords: [String] = []
    private var lines = ProblemLines()
    private var written = ""
    private var words = (press: "", none: "")
    private var inset = 0.0
    private var tall = 0.0
    private var area = 0.0

    init(_ field: KeyField) {
        self.field = field
        super.init(when: field.enabled)
        follow(field.key)
    }

    /// What the field shows.
    var resting: String { isRecording ? words.press : ((asked ?? field.key.value)?.signs ?? words.none) }

    // A click, space and return: recording starts, or is called off.
    override func act() {
        surface?.focus(self)
        record(!isRecording)
        if isRecording { surface?.say(Words.pressKeys) }
    }

    private func record(_ on: Bool) {
        if on { asked = nil }
        guard on != isRecording else { return }
        isRecording = on
        show(problem: nil)
        changed()
    }

    /// Ends the question about a key that another command has: it is taken, or the old one stays.
    private func answer(take: Bool) {
        guard let key = asked else { return }
        (asked, choices) = (nil, [])
        show(problem: nil)
        resized()
        changed()
        guard take else { return }
        field.key.value = key
        surface?.say(key.spoken)
    }

    private func show(problem new: String?) {
        guard new != problem else { return }
        problem = new
        resized()
        changed()
    }

    override func focusChanged() {
        if !hasFocus { takeTyped() }
    }

    /// Nothing is recorded any more, and the old key stays.
    override func takeTyped() {
        record(false)
        answer(take: false)
        show(problem: nil)
    }

    override func valueChanged() {
        if isOff { record(false) }
        super.valueChanged()
    }

    override func key(_ key: Key) -> Bool {
        // A control's left and right are turned in a right-to-left window; a shortcut is the key on the keyboard.
        let key = isTurned ? key.turned : key
        guard !isOff else { return false }
        if asked != nil, [.return, .keypadEnter, .escape].contains(key) {
            answer(take: key != .escape)
            return true
        }
        guard isRecording else {
            if key == .delete || key == .forwardDelete, field.key.value != nil {
                field.key.value = nil
                show(problem: nil)
                return true
            }
            return super.key(key)
        }
        if key != .escape, let reason = refusal(of: key) {
            // The reason asks for another key, so the field goes on listening for it.
            show(problem: reason)
            if let surface { surface.say(surface.look.written(reason)) }
            return true
        }
        record(false)
        show(problem: nil)
        if key != .escape, key != field.key.value, let other = field.clash?(key), let surface {
            // Another command has the key: it is shown, and taken only when the user says so.
            asked = key
            show(problem: Words.keyOf(key.signs, surface.look.written(other)))
            surface.say(Words.keyOfSaid(key.signs, surface.look.written(other)))
        } else if key != .escape {
            field.key.value = key
            surface?.say(key.spoken)
        }
        return true
    }

    /// Why the key cannot be the shortcut: macOS keeps it for itself (spec section 7), the app's check says
    /// so, or a command of the app has it and the field has no `clash` to take it over. Nil when it can.
    private func refusal(of key: Key) -> String? {
        // The app's commands read the system's list as the user set it; without them the fixed list is known.
        let system = surface?.commands?.shortcuts.system ?? SystemKeys(switchedOn: { nil })
        if system.all().contains(key) { return Words.keyKept(key.signs) }
        if let reason = field.check?(key) { return reason }
        // "A clash is never silent" (spec section 7): the command would go on taking the key before the app.
        guard field.clash == nil, key != field.key.value, let look = surface?.look,
            let other = surface?.commands?.command(for: key)
        else { return nil }
        return Words.keyOfRefused(key.signs, other.named(by: look.written))
    }

    // The system keeps its key for a menu and sends no key: a field that listens says why it got none.
    override func menuKeyPressed() -> Bool {
        guard isRecording else { return false }
        show(problem: Words.menuKeyKept)
        surface?.say(Words.menuKeyKept)
        return true
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        if inside, asked != nil, let choice = choices.firstIndex(where: { $0.contains(point) }) {
            return answer(take: choice == 0)
        }
        super.pointerUp(at: point, inside: inside)
    }

    // The reason under the field is as tall as the field's width makes it.
    override var wrapsItself: Bool { true }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(field.name)
        words = (look.shown(Words.pressKeys), look.shown(Words.noKey))
        inset = theme[.space3]
        // As wide as the words it shows while it records: longer than any key, and the same in both states.
        let wide = max(inset + width(words.press, theme) + inset, theme[.sizeTarget])
        lines.lay(problem, width: wide, theme, look)
        var size = CGSize(width: wide, height: max(theme[.sizeControl], theme[.sizeTarget]) + lines.height(theme))
        // The two ways on stand under the message, one under the other: the field is no wider for them.
        choices = []
        if asked != nil {
            choiceWords = [look.shown(Words.takeOver), look.shown(Words.keepOld)]
            let row = max(theme[.sizeControl], theme[.sizeTarget])
            choices = (0..<2).map { CGRect(x: 0, y: size.height + Double($0) * row, width: wide, height: row) }
            size.height += 2 * row
        }
        return Request(least: size, wanted: size)
    }

    override func arrange(_ pass: LayoutPass) {
        (tall, area) = (pass.theme[.sizeControl], max(pass.theme[.sizeControl], pass.theme[.sizeTarget]))
    }

    override var ringBox: CGRect { CGRect(x: 0, y: (area - tall) / 2, width: frame.width, height: tall) }

    override func draw(_ painter: Painter) {
        let box = ringBox
        if !isOff, isPressed { painter.fill(box, .track, rounded: true) }
        painter.outline(
            box, problem != nil ? .bad : (isOff ? .line : (isOver || isRecording ? .ink : .edge)), rounded: true)
        let isWord = isRecording || field.key.value == nil
        painter.text(
            resting, at: CGPoint(x: inset, y: box.midY - painter.lineHeight() / 2),
            isOff ? .off : (isWord ? .muted : .ink))
        lines.draw(painter, bottom: choices.first.map { Double($0.minY) } ?? frame.height)
        for (choice, word) in zip(choices, choiceWords) {
            let drawn = choice.insetBy(dx: 0, dy: (choice.height - tall) / 2)
            painter.outline(drawn, .edge, rounded: true)
            let y = drawn.midY - painter.lineHeight() / 2
            painter.text(word, at: CGPoint(x: inset, y: y), .ink)
            let sign = (choice == choices.first ? Key.return : Key.escape).signs
            painter.text(sign, at: CGPoint(x: drawn.maxX - inset - painter.width(of: sign), y: y), .muted)
        }
    }

    override var items: [Item] {
        let value = isRecording ? Words.pressKeys : ((asked ?? field.key.value)?.spoken ?? Words.noKey)
        var items = [item(.button, name: written, value: value)]
        if let problem, let look = surface?.look {
            var said = ProblemLines.item(problem, under: ringBox, in: frame, look)
            if let first = choices.first { said.box.size.height = first.minY - said.box.minY }
            items.append(said)
        }
        for (place, choice) in choices.enumerated() {
            items.append(
                Item(
                    .button, name: place == 0 ? Words.takeOver : Words.keepOld,
                    value: (place == 0 ? Key.return : Key.escape).spoken, box: choice
                ) { [weak self] in self?.answer(take: place == 0) })
        }
        return items
    }
}
