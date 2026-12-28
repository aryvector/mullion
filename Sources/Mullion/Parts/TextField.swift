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
    let text: Value<String>
    let placeholder: String
    let align: Align
    let commit: Commit
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?
    let check: (@MainActor (String) -> String?)?

    /// A field that reads and writes `text`.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown over the field and spoken as its name.
    ///   - placeholder: shown in the empty field.
    ///   - align: where the text stands in its box: `.end` for a time or another figure, as numbers stand.
    ///   - mixed: true while the things it sets differ. It then reads "mixed", and what is typed sets all.
    ///   - enabled: while it reads false the field is off.
    ///   - check: what is wrong with the text and how to fix it, or nil when nothing is.
    public init(
        _ label: String, text: Value<String>, placeholder: String = "", align: Align = .start,
        commit: Commit = .everyKey, mixed: Reading<Bool>? = nil, when enabled: Reading<Bool>? = nil,
        check: (@MainActor (String) -> String?)? = nil
    ) {
        self.label = label
        self.text = text
        self.placeholder = placeholder
        self.align = align
        self.commit = commit
        self.mixed = mixed
        self.enabled = enabled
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

    func node() -> Node { TextFieldNode(self) }
}

@MainActor final class TextFieldNode: EntryNode {
    override var keepsTextOfFocus: Bool { true }

    private let field: TextField
    override var showsLabel: Bool { field.showsLabel }
    override var spokenGiven: String? { field.spokenName }
    override var align: Align { field.align }

    init(_ field: TextField) {
        self.field = field
        super.init(label: field.label, placeholder: field.placeholder, mixed: field.mixed, when: field.enabled)
        follow(field.text)
    }

    override func valueText() -> String { field.text.value }

    override func take(_ typed: String, done: Bool) {
        // Things that differ are set when the typing is done: until then escape can leave each its own text.
        if done || (field.commit == .everyKey && !isMixed) { field.text.set(typed, forAll: isMixed) }
    }

    override func problem(in typed: String) -> String? { field.check?(typed) }
}
