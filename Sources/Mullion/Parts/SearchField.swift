/// A field that filters what is shown, as the user types (CONTROLS, "Search field").
///
/// ```swift
/// let query = Value("", undo: false)
/// SearchField("Search commands", text: query, results: found)
/// ```
///
/// A search icon stands at its start and, once it holds text, a clear button at its end. What is typed is
/// written into the value after a short pause, and at once on return. Escape clears the field; a second
/// escape leaves it. The label is shown inside the empty field. A screen reader says the label and "search
/// field", and the number of results when it changes.
///
/// Cost: one node. Only the field with the focus holds a text view.
public struct SearchField: BuiltIn {
    let label: String
    let text: Value<String>
    let results: Reading<Int>?
    let enabled: Reading<Bool>?
    /// True for a field whose value follows every key at once, with no pause: command search.
    var atOnce = false
    /// A key the field leaves, offered to the part it stands in: true when that part took it.
    var then: (@MainActor (Key) -> Bool)?

    /// A search field that reads and writes `text`.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown inside the empty field and spoken as its name.
    ///   - results: how many things the search found, for a screen reader.
    ///   - enabled: while it reads false the field is off.
    public init(_ label: String, text: Value<String>, results: Reading<Int>? = nil, when enabled: Reading<Bool>? = nil)
    {
        self.label = label
        self.text = text
        self.results = results
        self.enabled = enabled
    }

    func node() -> Node { SearchFieldNode(self) }
}

@MainActor final class SearchFieldNode: EntryNode {
    private let field: SearchField
    /// The short pause after the last key, and what will be written when it is over.
    private var pause: Beat?
    private var typed = ""
    private var count: Watch?

    init(_ field: SearchField) {
        self.field = field
        super.init(label: field.label, placeholder: field.label, mixed: nil, when: field.enabled)
        follow(field.text)
        count = field.results?.watch { [weak self] in
            guard let self, let found = field.results?.value else { return }
            surface?.say(Words.results(found))
        }
    }

    override func valueText() -> String { field.text.value }
    override var showsLabel: Bool { false }
    override var leadIcon: Icon.Name? { .search }
    override var endButton: (icon: Icon.Name, name: String, press: () -> Void)? {
        (.clear, Words.clear, { [weak self] in self?.clear() })
    }
    override var showsEndButton: Bool { holdsText }
    override var isSearch: Bool { true }

    override func take(_ typed: String, done: Bool) {
        self.typed = typed
        pause = nil
        guard !done, !field.atOnce, let surface else {
            field.text.value = typed
            return
        }
        pause = surface.beats.after(surface.look.theme[.motionSlow]) { [weak self] in
            guard let self else { return }
            pause = nil
            field.text.value = self.typed
        }
    }

    override func valueChanged() {
        // A pause that still runs has a text to write that this change took the place of.
        pause = nil
        super.valueChanged()
    }

    override func key(_ key: Key) -> Bool {
        guard key == .escape, !isOff, surface?.editing === self else {
            return super.key(key) || (!isOff && field.then?(key) == true)
        }
        // Escape clears it; a second escape leaves it.
        if surface?.editor?.string.isEmpty == false { clear() } else { surface?.focus(nil) }
        return true
    }
}
