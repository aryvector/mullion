import Foundation

/// A number, with or without a unit, set in three ways (CONTROLS, "Number field").
///
/// ```swift
/// let height = Value(30.0)
/// NumberField("Height", number: height, unit: "pt", range: 0...400, step: 1)
/// ```
///
/// Type a number or a simple sum such as `30+12` and press return. Or press the up and down arrows: one step,
/// ten with shift, a tenth with option. Or drag sideways on the field. A number outside the range is held at the
/// nearest one the range has as it is taken, and the field shows that one. Escape puts back the old number, while typing and while
/// dragging. A screen reader says the label, the number with its unit and "stepper".
///
/// Cost: one node. Only the field with the focus holds a text view.
public struct NumberField: BuiltIn {
    let label: String
    /// False where `labelled()` draws the label beside the field.
    var showsLabel = true
    private(set) var spokenName: String?
    private(set) var reset: (@MainActor () -> Void)?
    private(set) var held: (@MainActor (Double) -> Void)?
    let number: Value<Double>
    let unit: String
    let unitSpoken: String
    let range: ClosedRange<Double>?
    let step: Double
    let digits: Int
    let align: Align
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?
    let refused: Value<Bool>?
    let dragged: Value<Bool>?
    let reads: (@MainActor (String) -> Double?)?

    /// A field that reads and writes `number`.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown over the field and spoken as its name.
    ///   - unit: shown at the end of the field as it is written, such as "pt" or "dB". It may be typed along.
    ///   - unitSpoken: what a screen reader says for the unit, such as "points". The unit itself when empty.
    ///   - range: the numbers it takes. One outside is held at the nearest end. Nil takes any.
    ///   - step: what one arrow key or a short drag changes.
    ///   - digits: how many digits are shown after the decimal sign.
    ///   - align: where the number stands in its box: `.end` puts it before the unit, so that those of several fields one
    ///     over the other line up.
    ///   - mixed: true while the things it sets differ. It then reads "mixed", and the first number sets all.
    ///   - enabled: while it reads false the field is off.
    ///   - refused: set by the field: true while it shows something that it does not take as it stands, and the value is
    ///     still the one before. It is true too for the rest of the press, the key or the command that held a typed number
    ///     at the end of the range, so that this one does not go to work with a number the user has not seen. A button that
    ///     uses the value is off then: `when: refused.map { !$0 }`; a command that uses it asks `refused` first.
    ///   - dragged: set by the field: true from the start of a drag until the button is let go, or escape puts back the
    ///     number from before. An app that keeps its own undo makes one step of all the numbers it gets meanwhile.
    ///   - reads: another way to write the number, such as a time: asked for what was typed when it is neither a number
    ///     nor a sum. Nil for a text that is not that either.
    public init(
        _ label: String, number: Value<Double>, unit: String = "", unitSpoken: String = "",
        range: ClosedRange<Double>? = nil, step: Double = 1, digits: Int = 0, align: Align = .start,
        mixed: Reading<Bool>? = nil, when enabled: Reading<Bool>? = nil, refused: Value<Bool>? = nil,
        dragged: Value<Bool>? = nil, reads: (@MainActor (String) -> Double?)? = nil
    ) {
        self.label = label
        self.number = number
        self.unit = unit
        self.unitSpoken = unitSpoken
        self.range = range
        self.step = step
        self.digits = digits
        self.align = align
        self.mixed = mixed
        self.enabled = enabled
        self.refused = refused
        self.dragged = dragged
        self.reads = reads
    }

    /// The field with another name for a screen reader, where the drawn label is short because of what stands around it.
    ///
    /// ```swift
    /// NumberField("X", number: x).spoken("Place, from the left")
    /// ```
    ///
    /// Cost: a few bytes.
    public func spoken(_ name: String) -> NumberField {
        var new = self
        new.spokenName = name
        return new
    }

    /// The field with a double click on its name that runs this block, as to put back the default. It is for the name that the
    /// field draws, over it or beside it with `labelled()`, and is written before `labelled()`. What was typed and not yet
    /// taken goes. The name does not say so: say it in the field's hint, and give a menu or a button for the keyboard.
    ///
    /// ```swift
    /// NumberField("Scale", number: scale, unit: "%").resets { scale.value = 100 }.labelled()
    /// ```
    ///
    /// Cost: a few bytes.
    public func resets(_ reset: @escaping @MainActor () -> Void) -> NumberField {
        var new = self
        new.reset = reset
        return new
    }

    /// The field with a block that runs when a typed number was outside the range and another was taken, as to say so. It
    /// is given the number that was typed; the value holds the one that was taken.
    ///
    /// ```swift
    /// NumberField("Width", number: width, range: 16...8192).onHeld { typed in tell(typed, became: width.value) }
    /// ```
    ///
    /// Cost: a few bytes.
    public func onHeld(_ run: @escaping @MainActor (_ typed: Double) -> Void) -> NumberField {
        var new = self
        new.held = run
        return new
    }

    func node() -> Node { NumberFieldNode(self) }
}

@MainActor final class NumberFieldNode: EntryNode {
    private let field: NumberField
    override var showsLabel: Bool { field.showsLabel }
    override var spokenGiven: String? { field.spokenName }
    override var reset: (@MainActor () -> Void)? { field.reset }
    override var align: Align { field.align }
    /// A press that may become a drag: the number and the place it started from, whether it moved, and what it
    /// changed, which escape puts back.
    private var drag: (from: Double, at: Double, moved: Bool, changes: History.Recording)? {
        didSet { tellDragged() }
    }
    /// True after escape ended a drag, until the button is let go.
    private var isCalledOff = false {
        didSet { tellDragged() }
    }
    private var unit = ""

    // A field that is gone, as with a panel that folds, is dragged no more.
    override weak var surface: Surface? { didSet { if surface == nil, drag != nil { drag = nil } } }

    // Taken, not set: it is no step of undo's, whatever command is running.
    private func tellDragged() { field.dragged?.take(isDragged) }

    init(_ field: NumberField) {
        self.field = field
        super.init(label: field.label, placeholder: "", mixed: field.mixed, when: field.enabled)
        refusing = field.refused
        follow(field.number)
    }

    private var decimal: Character { Sum.decimal }
    /// The number with the field's digits, and one more only for a tenth of a step that they would not show
    /// (CONTROLS, "Number field": "With option: a tenth of a step").
    private func written(_ number: Double) -> String {
        let shown = pow(10, -Double(max(field.digits, 0)))
        let tenth = Sum.isWhole(number, of: field.step * Self.fine) && Sum.isWhole(number, of: shown / 10)
        let fine = tenth && !Sum.isWhole(number, of: shown)
        return Sum.written(number, digits: field.digits + (fine ? 1 : 0))
    }

    override func valueText() -> String { written(field.number.value) }
    override var suffix: String { unit }

    /// What was typed without the unit that may stand after it, in capitals or small letters.
    private func withoutUnit(_ typed: String) -> String {
        var text = typed.trimmingCharacters(in: .whitespaces)
        for end in [unit, field.unit] where !end.isEmpty {
            guard let found = text.range(of: end, options: [.caseInsensitive, .anchored, .backwards]) else { continue }
            text.removeSubrange(found)
            break
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// The number that was typed. The unit may stand after it.
    private func number(in typed: String) -> Double? {
        let text = withoutUnit(typed)
        return Sum.value(of: text, decimal: decimal) ?? field.reads?(text).flatMap { $0.isFinite ? $0 : nil }
    }

    /// The number itself, or the end of the range that is nearest to it.
    private func held(_ number: Double) -> Double {
        field.range.map { min(max(number, $0.lowerBound), $0.upperBound) } ?? number
    }

    // A number is taken when it is done, never half typed.
    override func take(_ typed: String, done: Bool) {
        guard done, let number = number(in: typed) else { return }
        field.number.set(held(number), forAll: isMixed)
        guard held(number) != number else { return }
        // The field now shows another number than the one that was typed: that is told too.
        tookAnother()
        surface?.say(spoken)
        field.held?(number)
    }

    // A number is taken as it is held, and stands as the value is written.
    override func standing(for typed: String) -> String { number(in: typed) == nil ? typed : valueText() }

    override var refuses: Bool { true }

    override func problem(in typed: String) -> String? {
        guard let number = number(in: typed) else { return Words.needsNumber }
        guard let range = field.range, held(number) != number else { return nil }
        return Words.needsNumber(from: written(range.lowerBound), to: written(range.upperBound))
    }

    /// How many steps a key or a drag makes of one, with the keys held now.
    private func pace(_ held: Key.Held) -> Double {
        field.step * Self.pace(held)
    }

    private func set(_ number: Double) {
        guard !isOff, number.isFinite else { return }
        step {
            field.number.set(held(number), forAll: isMixed)
            surface?.say(spoken)
        }
    }

    /// The number and its unit as a screen reader says them: the unit in words where the app gave them, and
    /// as it is written, not as the theme's case shows it (spec section 10).
    private var spoken: String { said(valueText()) }

    private func said(_ number: String) -> String {
        let unit = surface?.look.written(field.unitSpoken.isEmpty ? field.unit : field.unitSpoken) ?? ""
        return unit.isEmpty || number.isEmpty ? number : Words.amount(number, of: unit)
    }

    // While it is typed in, what was typed with the unit in words: "41 points".
    override func said(typed text: String) -> String? { said(withoutUnit(text)) }

    /// The number that was typed and is not yet taken.
    private var untaken: Double? { editor.flatMap { $0.isEdited ? number(in: $0.text) : nil } }

    /// The number a step starts from: what was typed and not yet taken, held in the range, or the one the field holds.
    private var from: Double { untaken.map(held) ?? field.number.value }

    override func key(_ key: Key) -> Bool {
        guard !isOff else { return false }
        guard let steps = Self.steps(of: key) else {
            // A return that puts another number in place of the typed one ends here, so that the user sees it before the
            // window's main button goes to work with it.
            let isHeld = (key == .return || key == .keypadEnter) && untaken.map { held($0) != $0 } ?? false
            return super.key(key) || isHeld
        }
        set(from + steps * field.step)
        return true
    }

    // A press on a number field may become a drag, so the focus waits for the button to be let go.
    override var focusesOnPress: Bool { false }
    override var pointer: Pointer { editor == nil ? .sideways : .arrow }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        super.pointerDown(at: point, clicks: clicks)
        drag = isOff ? nil : (from, point.x, false, History.Recording(ofField: true))
        isCalledOff = false
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        super.pointerDragged(to: point, inside: true)
        guard !isCalledOff, let start = drag, let surface else { return }
        // How far the pointer goes for one step. A theme file may set it to nought: then a drag steps nothing.
        let apart = surface.look.theme[.space2]
        guard apart > 0 else { return }
        let steps = ((point.x - start.at) / apart).rounded(.towardZero)
        guard steps != 0 || start.moved else { return }
        drag?.moved = true
        // A drag is a step, as an arrow key is: also in a field that is typed in.
        History.$recording.withValue(start.changes) { set(start.from + steps * pace(surface.held)) }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        let moved = drag?.moved == true || isCalledOff
        drag = nil
        isCalledOff = false
        if moved { changed() }
        // A drag is not a click: only a click puts the cursor in.
        super.pointerUp(at: point, inside: inside && !moved)
    }

    override var isDragged: Bool { drag?.moved == true && !isCalledOff }

    override func windowCloses() { drag = nil }

    override func cancelPress() -> Bool {
        guard let start = drag, start.moved else { return false }
        step { start.changes.putBack() }
        isCalledOff = true
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        // As it is written, whatever the theme's case: a unit in other letters is another unit, as "dB" is no "db".
        if let look = surface?.look { unit = look.written(field.unit) }
        return super.ask(pass)
    }

    override var items: [Item] {
        // The field's own item is the first while no text view speaks for it; a problem line follows.
        var items = super.items
        guard case .textField = items.first?.role else { return items }
        items[0].role = .stepper
        // A text that was kept is said as it stands.
        if !isMixed, kept == nil { items[0].value = spoken }
        if !isOff { items[0].adjust = { [weak self] steps in self?.adjust(by: steps) } }
        return items
    }

    private func adjust(by steps: Int) { set(field.number.value + Double(steps) * field.step) }
}
