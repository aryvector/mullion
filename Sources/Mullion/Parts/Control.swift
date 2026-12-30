import CoreGraphics

/// What every control is (CONTROLS, "True of every control"): it can be turned off, it follows the pointer,
/// the keyboard can stop at it, and its click area is at least `size.target` on each side.
@MainActor class ControlNode: Node {
    /// A control draws and is pressed in reading order: its inside is turned round in a right-to-left window.
    override var mirrorsInside: Bool { true }

    private var enabled: Reading<Bool>?
    private var obeying: Watch?
    private var watching: [Watch] = []
    private(set) var isOver = false
    private(set) var isPressed = false { didSet { if isPressed != oldValue { pressedChanged() } } }
    /// A press on it began, went out of it or came back, or is over.
    func pressedChanged() {}

    init(when enabled: Reading<Bool>?) {
        super.init()
        obey(enabled)
    }

    /// Off, as no command has the id it was made with now: it says no more why that one could not run.
    final func loseCommand() {
        (hintNow, offHintLine, offHintIn) = (nil, "", nil)
        obey(Reading(false))
    }

    /// Takes the hints of the command it is made from, and its "can run", which `reads` may join with something else.
    final func obey(_ command: Command, reads: (Reading<Bool>) -> Reading<Bool> = { $0 }) {
        (hintLine, hintNow) = (command.hint, command.hintNow)
        (offHintLine, offHintIn) = (command.offHint, command.offHintIn)
        obey(surface?.enabled(command).map(reads))
    }

    /// Takes the reading that says whether the control can be used: its own, or that of its command.
    final func obey(_ new: Reading<Bool>?) {
        guard new !== enabled else { return }
        let wasOff = isOff
        enabled = new
        obeying = new?.watch { [weak self] in self?.enabledChanged() }
        if isOff != wasOff { enabledChanged() }
    }

    func enabledChanged() {
        if isOff {
            (isOver, isPressed) = (false, false)
            if hasFocus { surface?.focus(nil) }
        }
        changed()
        // Laid out again, so that there is a layer under the ring of a control that was off.
        resized()
    }

    /// Data, not look: how many `size.target` a field, a gauge and a message ask for across.
    static let targetsWide = 5.0

    /// Data, not look: how many steps shift takes at once, in a slider and in a number field.
    static let leap = 10.0

    /// Tells the control when this reading changes.
    final func follow<T>(_ reading: Reading<T>) {
        watching.append(reading.watch { [weak self] in self?.valueChanged() })
    }

    /// A reading it follows changed: it is drawn again, and a screen reader is told.
    func valueChanged() {
        changed()
        surface?.announce(.value, of: self)
    }

    /// Why it cannot be used now: the `offHint` of its command. Said in place of its hint while it is off.
    var offHintLine = ""
    /// The same, where the reason goes by the window it is in.
    private var offHintIn: (@MainActor (Surface) -> String)?

    override func told(at point: CGPoint?) -> Told? {
        guard isOff, let surface else { return super.told(at: point) }
        let line = offHintIn?(surface) ?? offHintLine
        guard !line.isEmpty else { return super.told(at: point) }
        return Told(name: items.first?.name ?? "", key: nil, line: surface.look.written(line))
    }

    final var isOff: Bool { enabled?.value == false }
    final var hasFocus: Bool { surface?.focused === self }

    override var paints: Bool { true }
    override var takesFocus: Bool { !isOff }
    override var needsKeys: Bool { takesText }
    // Also while it is off: a click on it does nothing, and is not a click on what lies under it.
    override var takesPointer: Bool { true }

    /// What a press does: a click let go inside it, space or return, its own key, a screen reader's "press".
    func act() {}

    override func pointerOver(_ over: Bool) { set(over: over && !isOff, pressed: isPressed) }
    override func pointerDown(at point: CGPoint, clicks: Int) { set(over: isOver, pressed: !isOff) }
    override func pointerDragged(to point: CGPoint, inside: Bool) { set(over: isOver, pressed: inside && !isOff) }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        set(over: isOver, pressed: false)
        if inside, !isOff { act() }
    }

    private func set(over: Bool, pressed: Bool) {
        guard over != isOver || pressed != isPressed else { return }
        (isOver, isPressed) = (over, pressed)
        changed()
    }

    override func key(_ key: Key) -> Bool {
        guard !isOff, key == .space || key == .return else { return false }
        act()
        return true
    }

    override func ownKeyPressed(_ key: Key) { if !isOff { act() } }

    /// How wide a label is in the face of controls.
    final func width(_ text: String, _ theme: Theme, size: Token<Double> = .textBody, bold: Bool = false) -> Double {
        surface?.look.fonts.width(of: text, family: theme[.fontMono], size: theme[size], bold: bold) ?? 0
    }

    /// The item of a control: its box is the whole click area, and it says whether it is off or has the focus.
    final func item(_ role: Item.Role, name: String, value: String = "") -> Item {
        var item = Item(
            role, name: name, value: value, box: CGRect(origin: .zero, size: frame.size),
            press: isOff
                ? nil
                : { [weak self] in
                    guard let self else { return }
                    surface?.pressMovesFocus(to: self)
                    act()
                })
        item.isOff = isOff
        item.hasFocus = hasFocus
        return item
    }
}
