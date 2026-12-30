import CoreGraphics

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
/// ```swift
/// Panel("media") { files } actions: {
///     SearchField("Search media", text: query, short: true).takesKeyboard(when: finds)
/// }
/// ```
///
/// `short` is for a title bar: the field is its search icon alone until it gets the keyboard, by a press, by the tab key
/// or by `takesKeyboard(when:)` from the app's find command, and again when it is left empty. Opening it takes the free
/// room of the bar and makes no panel wider. Where hardly any is free, it lies over the title or the tabs until it shuts.
///
/// Cost: one node. Only the field with the focus holds a text view.
public struct SearchField: BuiltIn {
    let label: String
    let text: Value<String>
    let results: Reading<Int>?
    let enabled: Reading<Bool>?
    let short: Bool
    /// True for a field whose value follows every key at once, with no pause: command search.
    var atOnce = false
    /// A key the field leaves, offered to the part it stands in: true when that part took it.
    var then: (@MainActor (Key) -> Bool)?

    /// A search field that reads and writes `text`.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown inside the empty field and spoken as its name.
    ///   - results: how many things the search found, for a screen reader.
    ///   - short: true shows it as an icon while it is empty and has no keyboard.
    ///   - enabled: while it reads false the field is off.
    public init(
        _ label: String, text: Value<String>, results: Reading<Int>? = nil, short: Bool = false,
        when enabled: Reading<Bool>? = nil
    ) {
        self.label = label
        self.text = text
        self.results = results
        self.short = short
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

    /// Data, not look: how many `size.target` wide a short field is while it is open.
    private static let openWide = 6.25

    /// True for a short field that is its icon alone.
    private var isShut: Bool { field.short && !hasFocus && kept == nil && field.text.value.isEmpty }
    private var wasShut = false

    /// A short field is as wide as what it shows now.
    private func fit() { if field.short, isShut != wasShut { resized() } }

    override func focusChanged() {
        super.focusChanged()
        fit()
    }

    override func ownWish() -> Pair<Wish.Kind> { field.short ? Pair(width: .hug, height: .hug) : super.ownWish() }

    override func ask(_ pass: LayoutPass) -> Request {
        var request = super.ask(pass)
        guard field.short else { return request }
        wasShut = isShut
        shutWide = max(pass.theme[.sizeControl], pass.theme[.sizeTarget])
        request.wanted.width = isShut ? shutWide : Self.openWide * pass.theme[.sizeTarget]
        request.least.width = shutWide
        return request
    }

    private var shutWide = 0.0
    override var gives: Double { field.short ? request.wanted.width - shutWide : super.gives }
    override func narrowest(_ theme: Theme) -> Double { field.short ? shutWide : super.narrowest(theme) }

    // Its label shows nowhere while it is an icon.
    override func told(at point: CGPoint?) -> Told? {
        guard isShut, let look = surface?.look else { return super.told(at: point) }
        return super.told(at: point) ?? Told(name: look.written(field.label), key: nil, line: "")
    }

    override func draw(_ painter: Painter) {
        guard isShut else { return super.draw(painter) }
        let side = painter.theme[.sizeIcon]
        if isOver, !isOff { painter.fill(box, .tint, rounded: true) }
        painter.stroke(
            Icon.Name.search.strokes, grid: IconShapes.grid,
            in: CGRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side), isOff ? .off : .ink)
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
        fit()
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
