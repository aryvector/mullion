import CoreGraphics

/// A value in a range, where feel matters more than the exact number: volume, zoom, opacity (CONTROLS,
/// "Slider").
///
/// ```swift
/// Slider("Opacity", number: opacity, range: 0...1, step: 0.05) { "\(Int($0 * 100))%" }
/// ```
///
/// A line with a knob, as wide as the room it is given, and the number at its end when `shows` says how to
/// write it. Left and right change it by a step, with shift by ten; home and end jump to the ends. Drag the
/// knob, or click the line to move the knob there; a double click puts back its default, or the number it had
/// when it was built where none was given. Escape while it is dragged puts back the number from before. Near a mark the knob snaps to it. A screen reader says its name, its
/// number and "slider", and can step it.
///
/// Cost: one node; a change draws the slider again and nothing else.
public struct Slider: BuiltIn {
    let name: String
    let number: Value<Double>
    let range: ClosedRange<Double>
    let step: Double?
    let marks: [Double]
    let usual: Double?
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?
    let dragged: Value<Bool>?
    let shows: (@MainActor (Double) -> String)?

    /// A slider that reads and writes `number`.
    /// - Parameters:
    ///   - name: what a screen reader calls it. `labelled()` draws it before the slider.
    ///   - step: what one arrow key changes, and what a drag lands on. A hundredth of the range when nil.
    ///   - marks: numbers that are ticked on the line. The knob snaps to one when the pointer is near it.
    ///   - usual: the default, which a double click puts back. The number the slider starts with when nil.
    ///   - mixed: true while the things it sets differ. It then reads "mixed", and the first change sets all.
    ///   - enabled: while it reads false the slider is off.
    ///   - dragged: set by the slider: true from the start of a drag until the button is let go, or escape puts back the
    ///     number from before. An app that keeps its own undo makes one step of all the numbers it gets meanwhile.
    ///   - shows: the number as it is written at the end and spoken. A percentage of the range when nil,
    ///     spoken only. A click on the written number lets the user type one, as it is shown: 75 for "75%".
    ///     The number this block and the app get is rounded to the digits of the low end and of half a step,
    ///     a billionth at the finest: in 0 to 100 by 1, "33.33" typed is 33.3, and a step of 0.1 gives 0.3,
    ///     not 0.30000000000000004. A number the app sets is kept as it is.
    public init(
        _ name: String, number: Value<Double>, range: ClosedRange<Double> = 0...1, step: Double? = nil,
        marks: [Double] = [], default usual: Double? = nil, mixed: Reading<Bool>? = nil,
        when enabled: Reading<Bool>? = nil, dragged: Value<Bool>? = nil,
        shows: (@MainActor (Double) -> String)? = nil
    ) {
        self.name = name
        self.number = number
        self.range = range
        self.step = step
        self.marks = marks
        self.usual = usual
        self.mixed = mixed
        self.enabled = enabled
        self.dragged = dragged
        self.shows = shows
    }

    func node() -> Node { SliderNode(self) }
}

@MainActor final class SliderNode: ControlNode {
    /// Data, not look: how many steps a range has when the app names no step.
    private static let steps = 100.0
    /// Data, not look: how many steps are written to learn the room of the number, when a range has more.
    private static let mostWritten = 20.0

    private let slider: Slider
    /// The default, which a double click puts back.
    private let usual: Double
    private var written = ""
    /// The line the knob runs on, counted from the node's corner. Its ends are the ends of the range.
    private(set) var track = CGRect.zero
    private var knob = CGSize.zero
    private var snap = 0.0
    /// The room of the number at the end, with the space before it.
    private var room = 0.0
    /// The widest word it has measured: a number wider than any of `shapes`, as 12.25 in 0 to 100 by 1, makes
    /// the room grow, and the room never shrinks after it.
    private var widest = ""
    /// The ways the number is written while the slider is worked, each digit as a 0: every step, the half
    /// step after it (as 87.5, which a value set from elsewhere or typed may be), the ends, the marks and the
    /// default, which a double click puts back. A digit
    /// has one width (SPEC 10), so the room of the widest of these few is known before the knob moves, and the
    /// line's ends stay where they are. Written once; measured at each layout, as the theme may change.
    private lazy var shapes: [String] = {
        guard let shows = slider.shows else { return [] }
        // shortcut: past `mostWritten` steps only every so many are written; a number of a shape that only
        // the skipped steps have makes room when it first shows, as before.
        let count = step > 0 ? min(((high - low) / step).rounded(.up), Self.mostWritten) : 0
        let each = count > 0 ? ((high - low) / step / count).rounded(.up) * step : 0
        var worked = [high, usual] + slider.marks
        for place in 0...Int(count) {
            let number = low + Double(place) * each
            worked += [kept(number), kept(min(number + step / 2, high))]
        }
        return Array(Set(worked.map { Self.shape(of: shows(min($0, high))) }))
    }()
    /// The room between the line and the number.
    private var gap = 0.0
    /// How much wider the knob is on each side while it is held.
    private var grown = 0.0
    /// True from a double click until the button is let go: the pointer does not drag the knob off again.
    private var isPutBack = false
    /// What the drag changed so far, which escape puts back. Nil while the button is up, and after escape.
    private var changes: History.Recording? {
        // Taken, not set: it is no step of undo's, whatever command is running.
        didSet { slider.dragged?.take(changes != nil) }
    }
    /// A slider that is gone, as with a panel that folds, is dragged no more.
    override weak var surface: Surface? { didSet { if surface == nil, changes != nil { changes = nil } } }
    /// True from a press on the number at the end until the button is let go.
    private var isOnNumber = false

    init(_ slider: Slider) {
        self.slider = slider
        usual = slider.usual ?? slider.number.value
        super.init(when: slider.enabled)
        follow(slider.number)
        if let mixed = slider.mixed { follow(mixed) }
    }

    override func valueChanged() {
        super.valueChanged()
        // A number wider than its room is laid out again, never cut.
        if let shows = slider.shows, let theme = surface?.look.theme,
            width(shows(slider.number.value), theme) > room - gap
        {
            resized()
        }
        // As in a field, the text view shows a number that was set from elsewhere.
        if isTyped, let editor = surface?.editor, editor.settled != untyped { editor.string = untyped }
    }

    private var isMixed: Bool { slider.mixed?.value == true }
    private var low: Double { slider.range.lowerBound }
    private var high: Double { slider.range.upperBound }
    private var step: Double { slider.step ?? (high - low) / Self.steps }

    /// The number as it is written: the app's own way, or a percentage of the range.
    private var word: String {
        if isMixed { return Words.mixed }
        let number = slider.number.value
        if let shows = slider.shows { return shows(number) }
        return Words.percent(high > low ? (number - low) / (high - low) : 0)
    }

    /// Takes a number, held inside the range and, unless `exactly`, on a whole step counted from the low end and
    /// `kept`, so that a step of 0.1 never leaves a float's tail that would widen the room of the number.
    private func take(_ raw: Double, exactly: Bool = false) {
        guard !isOff else { return }
        var new = min(max(raw, low), high)
        if !exactly, step > 0, new < high { new = min(kept(low + ((new - low) / step).rounded() * step), high) }
        slider.number.set(new, forAll: isMixed)
    }

    private func place(of number: Double) -> Double {
        guard high > low else { return track.minX }
        return track.minX + (min(max(number, low), high) - low) / (high - low) * track.width
    }

    private func point(at x: Double) {
        guard track.width > 0 else { return }
        if let mark = slider.marks.first(where: { abs(place(of: $0) - x) <= snap }) {
            return take(mark, exactly: true)
        }
        take(low + (x - track.minX) / track.width * (high - low))
    }

    // Left is "less" as the part reads it: in a right-to-left window the surface hands it the right arrow.
    override func key(_ key: Key) -> Bool {
        guard !isOff else { return false }
        if isTyped {
            // Return takes the number and escape leaves it, up and down step it; every other key is the text view's.
            switch key {
            case .up: return stepTyped(by: 1)
            case .down: return stepTyped(by: -1)
            case Key.up.holding(.shift): return stepTyped(by: Self.leap)
            case Key.down.holding(.shift): return stepTyped(by: -Self.leap)
            default: break
            }
            guard key.endsEntry else { return false }
            typed(taken: key != .escape)
            return key == .escape
        }
        let now = slider.number.value
        switch key {
        case .left: take(now - step)
        case .right: take(now + step)
        case Key.left.holding(.shift): take(now - Self.leap * step)
        case Key.right.holding(.shift): take(now + Self.leap * step)
        case .home: take(low, exactly: true)
        case .end: take(high, exactly: true)
        default: return false
        }
        return true
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        // A press on the number at the end is no press on the line: it moves no knob.
        isOnNumber = slider.shows != nil && point.x >= frame.width - room
        guard !isOnNumber else { return }
        // The press sets a number of its own: what is typed gives way to it.
        typed(taken: false)
        super.pointerDown(at: point, clicks: clicks)
        guard !isOff else { return }
        isPutBack = clicks > 1
        let changes = History.Recording(ofField: true)
        self.changes = changes
        History.$recording.withValue(changes) {
            if isPutBack { take(usual, exactly: true) } else { self.point(at: point.x) }
        }
    }

    // A drag goes on outside the slider: the knob follows the pointer along the line.
    override func pointerDragged(to point: CGPoint, inside: Bool) {
        guard !isOnNumber, let changes else { return }
        super.pointerDragged(to: point, inside: true)
        if !isPutBack { History.$recording.withValue(changes) { self.point(at: point.x) } }
    }

    override func windowCloses() { changes = nil }

    override func cancelPress() -> Bool {
        guard let changes else { return false }
        super.pointerDragged(to: .zero, inside: false)
        changes.putBack()
        self.changes = nil
        return true
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        if isOnNumber {
            isOnNumber = false
            // A press on a number that is typed in already is the text view's own.
            if inside, point.x >= frame.width - room, !isTyped { type() }
            return
        }
        super.pointerUp(at: point, inside: inside)
        isPutBack = false
        changes = nil
    }

    // MARK: Typing the number ("`shows`: the number at its end, which can be clicked and typed")

    private var isTyped: Bool { surface?.editing === self }
    override var takesText: Bool { isTyped }
    private var decimal: Character { Sum.decimal }

    /// The number a shown word starts with: 60 of "60%", -6 of "-6 dB". Nil when it starts with none.
    private func number(in word: String) -> Double? {
        Sum.value(of: digits(of: word), decimal: decimal)
    }

    private func digits(of word: String) -> String {
        String(word.prefix { $0.isNumber || "+-−.".contains($0) || $0 == decimal })
    }

    /// What stands in the text view while nothing is typed: the number as it is shown, and none for things that
    /// differ.
    private var untyped: String { isMixed ? "" : digits(of: word) }

    /// Puts the cursor into the number. What is typed is read as the number is shown.
    private func type() {
        guard let surface, !isOff, room > 0 else { return }
        surface.focus(self)
        surface.edit(untyped, for: self, named: written) { _ in }
        placeTyped(surface.look.theme)
        changed()
    }

    /// Gives the text view the box the number stands in.
    private func placeTyped(_ theme: Theme) {
        let tall = theme.lineHeight()
        // Where the number stands, turned round with the slider in a right-to-left window.
        surface?.placeEditor(
            in: onSurface(
                CGRect(
                    x: frame.width - room + theme[.space4], y: (frame.height - tall) / 2,
                    width: room - theme[.space4], height: tall)))
    }

    /// Gives the text view back, and takes what was typed in it, when that is a number. A number that was only
    /// looked at is no change.
    private func typed(taken: Bool) {
        guard let surface, isTyped, let editor = surface.editor else { return }
        let (text, isEdited) = (editor.text, editor.isEdited)
        surface.endEditing()
        changed()
        // Read as the number is shown: what stands after the digits ("%", "×") may be typed with them.
        guard taken, isEdited, let shows = slider.shows, let typed = number(in: text) else { return }
        // The app writes the number its own way, which cannot be read backwards. Between the numbers it
        // writes at the two ends a typed one lies as far along as the value does along the range.
        // shortcut: right for a number that is written evenly along the range, as a percentage is; a slider
        // whose written number is not (decibels over a gain) wants a number field beside it instead.
        var number = typed
        if let from = self.number(in: shows(low)), let to = self.number(in: shows(high)), from != to {
            number = low + (typed - from) / (to - from) * (high - low)
        }
        // Rounded to the slider's own digits, not the written number's: so it is written as one of `shapes` is,
        // and the line's ends stay where they are.
        take(kept(number), exactly: true)
    }

    /// Takes what was typed and goes on from it. The new number is open again, to be typed over.
    private func stepTyped(by steps: Double) -> Bool {
        typed(taken: true)
        take(slider.number.value + steps * step)
        type()
        surface?.say(word)
        return true
    }

    /// Data, not look: a number the slider makes is kept to a billionth at the finest.
    private static let finest = 1e9

    /// A number rounded to the digits after the point that the low end and a half step need.
    private func kept(_ number: Double) -> Double { (number * grain).rounded() / grain }

    /// Ten to the power of the digits after the point that the low end and a half step need.
    private lazy var grain: Double = {
        var grain = 1.0
        func whole(_ number: Double) -> Bool {
            let scaled = number * grain
            return abs(scaled - scaled.rounded()) <= 1e-9 * max(abs(scaled), 1)
        }
        while grain < Self.finest, !(whole(low) && whole(step / 2)) { grain *= 10 }
        return grain
    }()

    override func takeTyped() { typed(taken: true) }

    override func focusChanged() {
        if !hasFocus { takeTyped() }
        super.focusChanged()
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(slider.name)
        knob = CGSize(width: theme[.space4], height: theme[.sizeIcon])
        snap = theme[.space2]
        // The room of the longest number is kept, so the line is as long whatever the number.
        var words = slider.shows.map { shapes + [$0(slider.number.value), widest] } ?? []
        if slider.mixed != nil { words.append(look.shown(Words.mixed)) }
        grown = theme[.lineFocus]
        let wide = words.map { (word: $0, width: width($0, theme)) }.max { $0.width < $1.width }
        if slider.shows != nil, let wide { widest = wide.word }
        gap = theme[.space4]
        room = (wide?.width ?? 0) > 0 ? gap + (wide?.width ?? 0) : 0
        // The ring around the knob stays inside the slider's own box, wherever the knob is.
        let ring = 2 * theme[.lineFocus]
        let tall = max(knob.height + ring + ring, theme[.sizeTarget])
        let least = knob.width + ring + ring + theme[.sizeTarget] + room
        return Request(
            least: CGSize(width: least, height: tall),
            wanted: CGSize(width: max(least, Self.targetsWide * theme[.sizeTarget] + room), height: tall))
    }

    /// A word with each digit written as a 0. A byte of a digit is never part of another character in UTF-8.
    private static func shape(of word: String) -> String {
        String(decoding: word.utf8.map { (48...57).contains($0) ? 48 : $0 }, as: UTF8.self)
    }

    override func arrange(_ pass: LayoutPass) {
        let thick = pass.theme[.lineFocus]
        let inset = knob.width / 2 + thick + thick
        track = CGRect(
            x: inset, y: pass.onPixels((frame.height - thick) / 2), width: max(frame.width - room - inset - inset, 0),
            height: thick)
        if isTyped { placeTyped(pass.theme) }
    }

    private var knobBox: CGRect {
        let middle = isMixed ? track.midX : place(of: slider.number.value)
        // Held, the knob is wider: a state is never shown by colour alone.
        let wide = knob.width + (isPressed && !isOff ? 2 * grown : 0)
        return CGRect(x: middle - wide / 2, y: (frame.height - knob.height) / 2, width: wide, height: knob.height)
    }

    // The ring goes where the keys go: round the number while it is typed, round the knob otherwise.
    override var ringBox: CGRect {
        isTyped ? CGRect(x: frame.width - room + gap, y: 0, width: room - gap, height: frame.height) : knobBox
    }

    override func draw(_ painter: Painter) {
        let (theme, box, mixed) = (painter.theme, knobBox, isMixed)
        painter.fill(track, isOff ? .line : .edge)
        if !mixed {
            painter.fill(
                CGRect(x: track.minX, y: track.minY, width: box.midX - track.minX, height: track.height),
                isOff ? .off : .accent)
        }
        // A mark is a short line under the track, so it shows on both sides of the knob.
        for mark in slider.marks where slider.range.contains(mark) {
            painter.fill(
                CGRect(
                    x: (place(of: mark) * painter.scale).rounded() / painter.scale - theme[.lineThin],
                    y: track.maxY + theme[.space1], width: theme[.lineFocus], height: theme[.space2]),
                isOff ? .line : .muted)
        }
        if mixed {
            // No number is true for all the things: the knob is hollow and stands in the middle.
            painter.fill(box, .bg, rounded: true)
            painter.outline(box, isOff ? .off : .muted, rounded: true)
        } else {
            painter.fill(box, isOff ? .off : (isPressed ? .solid : (isOver ? .accent : .ink)), rounded: true)
        }
        // While the number is typed the text view shows it.
        guard mixed || slider.shows != nil, !isTyped else { return }
        let word = mixed ? (surface?.look.shown(word) ?? word) : word
        painter.text(
            word, at: CGPoint(x: frame.width - room + theme[.space4], y: (frame.height - painter.lineHeight()) / 2),
            isOff ? .off : (mixed ? .muted : .ink))
    }

    override var items: [Item] {
        var item = item(.slider(now: slider.number.value, in: slider.range), name: written, value: word)
        // A slider is not pressed. A screen reader steps it.
        item.press = nil
        // While its number is typed the text view has the keyboard, and says so itself.
        if isTyped { item.hasFocus = false }
        if !isOff { item.adjust = { [weak self] steps in self?.adjust(by: steps) } }
        return [item]
    }

    private func adjust(by steps: Int) { take(slider.number.value + Double(steps) * step) }
}
