/// One line of text that the user types (CONTROLS, "Text field").
///
/// ```swift
/// let name = Value("")
/// TextField("Your name", text: name, placeholder: "As on your badge") {
///     $0.contains("/") ? "A name cannot hold a slash. Remove it." : nil
/// }
/// ```
///
/// The label stands over a box as wide as the room it is given. While the field has the focus, the box holds
/// the system's own text view: its editing keys, selection, undo and input methods are the system's. Return
/// takes the text and then presses the window's main button; escape puts back the text the field had when it
/// got the focus. A problem that `check` reports never blocks typing: it is shown under the field once the
/// user stops typing or leaves the field. A screen reader says the label, "text field" and the text.
///
/// A field for a value that is written in words, such as `50% - 12px`, gives `onStep` and then works as a number field
/// does: the up and down arrows step the value, and a click selects all of it, so that typing replaces it.
///
/// Cost: one node. Only the field with the focus holds a text view.
public struct TextField: BuiltIn {
    /// When what is typed is written into the value.
    ///
    /// ```swift
    /// TextField("Title", text: title, commit: .whenDone)
    /// ```
    ///
    /// Cost: one byte.
    public enum Commit: Sendable {
        /// After every key.
        case everyKey
        /// On return and on leaving the field.
        case whenDone
    }

    let label: String
    /// False where `labelled()` draws the label beside the field.
    var showsLabel = true
    private(set) var spokenName: String?
    private(set) var reset: (@MainActor () -> Void)?
    private(set) var short: (@MainActor (String) -> String)?
    private(set) var saves: (@MainActor () -> Void)?
    let text: Value<String>
    let placeholder: String
    let align: Align
    let commit: Commit
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?
    let onStep: (@MainActor (String, Double) -> String?)?
    let check: (@MainActor (String) -> String?)?

    /// A field that reads and writes `text`.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown over the field and spoken as its name.
    ///   - placeholder: shown in the empty field.
    ///   - align: where the text stands in its box: `.end` for a time or another figure, as numbers stand.
    ///   - mixed: true while the things it sets differ. It then reads "mixed", and what is typed sets all.
    ///   - enabled: while it reads false the field is off.
    ///   - check: what is wrong with the text and how to fix it, or nil when nothing is.
    ///   - onStep: for a value that the up and down arrows step: asked with what stands in the field and the steps, one
    ///     for a key, ten with shift, a tenth with option, and less than nought for down. It answers the text with the
    ///     value after them, or nil to leave the text.
    public init(
        _ label: String, text: Value<String>, placeholder: String = "", align: Align = .start,
        commit: Commit = .everyKey, mixed: Reading<Bool>? = nil, when enabled: Reading<Bool>? = nil,
        check: (@MainActor (String) -> String?)? = nil,
        onStep: (@MainActor (_ typed: String, _ steps: Double) -> String?)? = nil
    ) {
        self.label = label
        self.text = text
        self.placeholder = placeholder
        self.align = align
        self.commit = commit
        self.mixed = mixed
        self.enabled = enabled
        self.onStep = onStep
        self.check = check
    }

    /// The field with another name for a screen reader, where the drawn label is short because of what stands around it.
    ///
    /// ```swift
    /// TextField("To blue", text: blue).spoken("Middles, to blue")
    /// ```
    ///
    /// Cost: a few bytes.
    public func spoken(_ name: String) -> TextField {
        var new = self
        new.spokenName = name
        return new
    }

    /// The field with a double click on its name that runs this block, as to put back the default. It is for the name that the
    /// field draws, over it or beside it with `labelled()`, and is written before `labelled()`. What was typed and not yet
    /// taken goes. The name does not say so: say it in the field's hint, and give a menu or a button for the keyboard.
    ///
    /// ```swift
    /// TextField("Width", text: width).resets { width.value = "1920" }.labelled()
    /// ```
    ///
    /// Cost: a few bytes.
    public func resets(_ reset: @escaping @MainActor () -> Void) -> TextField {
        var new = self
        new.reset = reset
        return new
    }

    /// The field with a shorter text while it is not typed in, for a value in words that is exact: "28.7 px" for "28.667 px".
    /// The block is given the text and answers what is drawn. All else goes by the whole text: it stands in the field as soon as
    /// the keyboard is there, `check` and `onStep` are asked with it, and the tooltip and a screen reader say it.
    ///
    /// ```swift
    /// TextField("Width", text: width, commit: .whenDone).resting { rounded($0) }
    /// ```
    ///
    /// Cost: a few bytes. The block runs each time the field is drawn.
    public func resting(_ short: @escaping @MainActor (_ text: String) -> String) -> TextField {
        var new = self
        new.short = short
        return new
    }

    /// The field with a block that return runs, as to save under the name that was typed. The text is taken first, then the
    /// block runs, and the window's main button is not pressed. While `check` finds a problem return shows it, and the block
    /// does not run. Leaving the field does not run it either.
    ///
    /// ```swift
    /// TextField("Name", text: name).onReturn { save() }
    /// ```
    ///
    /// Cost: a few bytes.
    public func onReturn(_ run: @escaping @MainActor () -> Void) -> TextField {
        var new = self
        new.saves = run
        return new
    }

    func node() -> Node { TextFieldNode(self) }
}

@MainActor final class TextFieldNode: EntryNode {
    override var keepsTextOfFocus: Bool { true }

    private let field: TextField
    override var showsLabel: Bool { field.showsLabel }
    override var spokenGiven: String? { field.spokenName }
    override var reset: (@MainActor () -> Void)? { field.reset }
    override var align: Align { field.align }

    init(_ field: TextField) {
        self.field = field
        super.init(label: field.label, placeholder: field.placeholder, mixed: field.mixed, when: field.enabled)
        follow(field.text)
    }

    override func valueText() -> String { field.text.value }
    override var shortText: String { field.short?(valueText()) ?? valueText() }

    override func take(_ typed: String, done: Bool) {
        // Things that differ are set when the typing is done: until then escape can leave each its own text.
        if done || (field.commit == .everyKey && !isMixed) { field.text.set(typed, forAll: isMixed) }
    }

    override func problem(in typed: String) -> String? { field.check?(typed) }

    // MARK: A value that steps

    // A click on it selects all, as one on a number field: the focus then comes as the button is let go.
    override var focusesOnPress: Bool { field.onStep == nil }

    override func key(_ key: Key) -> Bool {
        if let saves = field.saves, !isOff, editor != nil, key == .return || key == .keypadEnter {
            _ = super.key(key)
            if problem == nil { saves() }
            return true
        }
        guard !isOff, field.onStep != nil, let steps = Self.steps(of: key) else { return super.key(key) }
        self.step(by: steps)
        return true
    }

    private func step(by steps: Double) {
        guard let new = field.onStep?(editor?.text ?? kept ?? (isMixed ? "" : valueText()), steps) else { return }
        step {
            field.text.set(new, forAll: isMixed)
            surface?.say(valueText())
        }
    }

    override var items: [Item] {
        var items = super.items
        guard field.onStep != nil, !isOff, case .textField = items.first?.role else { return items }
        items[0].adjust = { [weak self] steps in self?.step(by: Double(steps)) }
        return items
    }
}
