import CoreGraphics

/// One yes-or-no setting, or one of several that do not exclude each other (CONTROLS, "Tick box").
///
/// ```swift
/// TickBox("Source region", on: showsRegion)
/// ```
///
/// Space or a click flips it; the name is part of the click area. With `mixed` reading true it shows a dash,
/// for a parent whose children differ, and the first change ticks it. A screen reader says its name, "tick
/// box" and whether it is ticked.
///
/// Cost: one node; a flip draws it again and nothing else.
public struct TickBox: BuiltIn {
    let name: String
    let on: Value<Bool>
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?

    /// A tick box that reads and writes `on`.
    /// - Parameters:
    ///   - mixed: true while the things it stands for differ.
    ///   - enabled: while it reads false the tick box is off.
    public init(_ name: String, on: Value<Bool>, mixed: Reading<Bool>? = nil, when enabled: Reading<Bool>? = nil) {
        self.name = name
        self.on = on
        self.mixed = mixed
        self.enabled = enabled
    }

    func node() -> Node { TickBoxNode(self) }
}

@MainActor final class TickBoxNode: ControlNode {
    private let box: TickBox
    private var written = ""
    private var shown = ""
    private var side = 0.0

    init(_ box: TickBox) {
        self.box = box
        super.init(when: box.enabled)
        follow(box.on)
        if let mixed = box.mixed { follow(mixed) }
    }

    private var isMixed: Bool { box.mixed?.value == true }

    override func act() { box.on.set(isMixed || !box.on.value, forAll: isMixed) }

    // Space flips a tick box. Return is not its key.
    override func key(_ key: Key) -> Bool { key == .space && super.key(key) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(box.name)
        shown = look.shown(written)
        side = theme[.sizeTick]
        let size = CGSize(
            width: max(side + theme[.space4] + width(shown, theme), theme[.sizeTarget]),
            height: max(side, theme[.sizeTarget]))
        return Request(least: size, wanted: size)
    }

    override var ringBox: CGRect { CGRect(x: 0, y: (frame.height - side) / 2, width: side, height: side) }

    /// The square is so small that a ring inside it would lie on the tick.
    override var takesRingInside: Bool { false }

    override func draw(_ painter: Painter) {
        let square = ringBox
        if box.on.value || isMixed {
            painter.fill(square, isOff ? .track : .solid)
            let mark = isMixed ? Icon.Name.dash : .tick
            painter.stroke(mark.strokes, grid: IconShapes.grid, in: square, isOff ? .off : .onSolid)
        } else {
            if !isOff, isPressed { painter.fill(square, .track) }
            painter.outline(square, isOff ? .line : (isPressed || isOver ? .ink : .edge))
        }
        let start = side + painter.theme[.space4]
        painter.text(
            shown, at: CGPoint(x: start, y: (frame.height - painter.lineHeight()) / 2), isOff ? .off : .ink)
    }

    override var items: [Item] { [item(.tick(on: isMixed ? nil : box.on.value), name: written)] }
}

/// Turns a feature on or off, at once: word wrap, snap to grid (CONTROLS, "Switch").
///
/// ```swift
/// Switch("Word wrap", on: wraps)
/// ```
///
/// A track with a square knob at its start (off) or its end (on), the name, and the word "off" or "on", so
/// the state never rests on colour or place alone. Space or a click flips it. A screen reader says its name,
/// "switch" and its state.
///
/// Cost: one node; a flip draws it again and nothing else.
public struct Switch: BuiltIn {
    let name: String
    let on: Reading<Bool>
    /// Turns it to a side, for all the things it sets where they differ.
    let turn: @MainActor (_ on: Bool, _ forAll: Bool) -> Void
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?
    /// The id of the command it is made from.
    let command: String?

    /// A switch that reads and writes `on`.
    /// - Parameters:
    ///   - mixed: true while the things it sets differ. It then reads "mixed", and the first flip turns all on.
    ///   - enabled: while it reads false the switch is off.
    public init(_ name: String, on: Value<Bool>, mixed: Reading<Bool>? = nil, when enabled: Reading<Bool>? = nil) {
        self.init(name, on: on, turn: { on.set($0, forAll: $1) }, mixed: mixed, when: enabled, command: nil)
    }

    /// A switch made from a command that toggles (spec section 7): the command gives its name, whether it is on, whether
    /// it can be flipped and what a flip does. Its key and its hint stand in the tooltip.
    ///
    /// ```swift
    /// Switch(command: "timeline.closeGaps")
    /// ```
    ///
    /// Cost: as a switch; it watches the app's commands.
    public init(command id: String) {
        self.init(id, on: Reading(false), turn: { _, _ in }, mixed: nil, when: nil, command: id)
    }

    init(
        _ name: String, on: Reading<Bool>, turn: @escaping @MainActor (Bool, Bool) -> Void, mixed: Reading<Bool>?,
        when enabled: Reading<Bool>?, command: String?
    ) {
        self.name = name
        self.on = on
        self.turn = turn
        self.mixed = mixed
        self.enabled = enabled
        self.command = command
    }

    func node() -> Node { SwitchNode(self) }
}

@MainActor final class SwitchNode: ControlNode {
    private var part: Switch
    private var bound: Watch?
    private var onWatch: Watch?
    /// The key of its command, read in the tooltip.
    private var key: Key?
    private var written = ""
    private var shown = ""
    /// The words after the name as they are shown, and the case they were shown in: the strings table is
    /// asked again only when the theme's case changes (SPEC 15).
    private var words = (on: "", off: "", mixed: "")
    private var wordsCase: TextCase?
    private var track = CGSize.zero
    /// How wide the name is, measured once for each layout: the word stands after it.
    private var nameWidth = 0.0

    init(_ part: Switch) {
        self.part = part
        super.init(when: part.enabled)
        onWatch = part.on.watch { [weak self] in self?.valueChanged() }
        if let mixed = part.mixed { follow(mixed) }
    }

    override func joined() {
        guard let id = part.command, let book = surface?.commands else { return }
        bound = book.watch([id]) { [weak self] in self?.bind() }
        bind()
    }

    /// Takes the name, the "on" and the "can run" of its command, as they are now.
    private func bind() {
        guard let id = part.command, let surface, let book = surface.commands else { return }
        if let found = book.find(id) {
            part = Switch(
                found.name, on: found.on ?? Reading(false),
                turn: { [weak surface] _, _ in surface?.commands?.run(id, on: surface) }, mixed: nil, when: nil,
                command: id)
            onWatch = part.on.watch { [weak self] in self?.valueChanged() }
            key = book.keys(of: id).first
            (hintLine, hintNow, offHintLine) = (found.hint, found.hintNow, found.offHint)
            obey(found.enabled)
        } else {
            key = nil
            loseCommand()
        }
        resized()
        changed()
    }

    // It draws no key after its name: a switch with one still says it.
    override func told(at point: CGPoint?) -> Told? {
        var told = super.told(at: point) ?? key.map { _ in Told(name: written, key: nil, line: "") }
        told?.key = key
        return told
    }

    private var isMixed: Bool { part.mixed?.value == true }

    /// The word after the name, as written.
    var word: String { isMixed ? Words.mixed : (part.on.value ? Words.on : Words.off) }

    override func act() { part.turn(isMixed || !part.on.value, isMixed) }

    /// A press that may become a drag of the knob: where it went down, and how far the knob went since. Nil
    /// until the pointer moved more than a shaking hand moves it.
    private var drag: (at: Double, by: Double?)?

    /// The knob in the track: at the start, at the end, in the middle while what it sets differs, or where
    /// the drag has taken it.
    private func knob(_ theme: Theme) -> CGRect {
        let (box, inset) = (ringBox, theme[.space1])
        let side = box.height - 2 * inset
        let (low, high) = (box.minX + inset, box.maxX - inset - side)
        var x = isMixed ? box.midX - side / 2 : (part.on.value ? high : low)
        if let by = drag?.by { x = min(max(x + by, low), high) }
        return CGRect(x: x, y: box.minY + inset, width: side, height: side)
    }

    /// True from an escape that called a drag off until the button is let go.
    private var isCalledOff = false

    /// The side a dragged knob is on, which letting go takes. Nil while no knob is dragged.
    private func draggedOn(_ theme: Theme) -> Bool? {
        drag?.by == nil ? nil : knob(theme).midX > ringBox.midX
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        super.pointerDown(at: point, clicks: clicks)
        drag = isOff ? nil : (point.x, nil)
    }

    // A drag goes on outside the switch: the knob follows the pointer along its track.
    override func pointerDragged(to point: CGPoint, inside: Bool) {
        guard let start = drag, let theme = surface?.look.theme,
            start.by != nil || abs(point.x - start.at) > theme[.space1]
        else { return super.pointerDragged(to: point, inside: inside) }
        drag?.by = point.x - start.at
        super.pointerDragged(to: point, inside: true)
        changed()
    }

    // Escape calls a drag off: the knob goes back, and letting go after that is no click.
    override func cancelPress() -> Bool {
        guard drag?.by != nil else { return false }
        (drag, isCalledOff) = (nil, true)
        changed()
        return true
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        if isCalledOff {
            isCalledOff = false
            return super.pointerUp(at: point, inside: false)
        }
        let side = surface.flatMap { draggedOn($0.look.theme) }
        drag = nil
        // A drag is not a click: the side the knob is on is taken, and nothing is told when it is the same.
        super.pointerUp(at: point, inside: inside && side == nil)
        if let side, isMixed || side != part.on.value { part.turn(side, isMixed) }
        changed()
    }

    // Space flips a switch. Return is not its key.
    override func key(_ key: Key) -> Bool { key == .space && super.key(key) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(part.name)
        shown = look.shown(written)
        // Room for the knob at either end.
        let knob = theme[.sizeTick]
        track = CGSize(width: knob + knob + theme[.space1], height: knob)
        // The room of the longest word is kept, so the switch is as wide in every state.
        if wordsCase != look.theme.textCase {
            words = (look.shown(Words.on), look.shown(Words.off), part.mixed == nil ? "" : look.shown(Words.mixed))
            wordsCase = look.theme.textCase
        }
        let word = [words.on, words.off, words.mixed].map { width($0, theme) }.max() ?? 0
        nameWidth = width(shown, theme)
        let wide = track.width + theme[.space4] + nameWidth + theme[.space4] + word
        let size = CGSize(width: max(wide, theme[.sizeTarget]), height: max(track.height, theme[.sizeTarget]))
        return Request(least: size, wanted: size)
    }

    override var ringBox: CGRect {
        CGRect(x: 0, y: (frame.height - track.height) / 2, width: track.width, height: track.height)
    }

    override func draw(_ painter: Painter) {
        let (theme, box) = (painter.theme, ringBox)
        // While the knob is dragged, the switch shows what letting go will do.
        let side = draggedOn(theme)
        let (on, isMixed) = (side ?? (part.on.value && !isMixed), isMixed && side == nil)
        if !isOff, isPressed { painter.fill(box, .track) }
        painter.outline(box, isOff ? .line : (on ? .accent : (isPressed || isOver ? .ink : .edge)))
        painter.fill(knob(theme), isOff ? .off : (on ? .solid : .muted))
        let top = (frame.height - painter.lineHeight()) / 2
        var start = box.maxX + theme[.space4]
        painter.text(shown, at: CGPoint(x: start, y: top), isOff ? .off : .ink)
        start += nameWidth + theme[.space4]
        let word = isMixed ? words.mixed : (on ? words.on : words.off)
        painter.text(word, at: CGPoint(x: start, y: top), isOff ? .off : (on ? .accent : .muted))
    }

    override var items: [Item] { [item(.toggle(on: isMixed ? nil : part.on.value), name: written)] }
}
