import CoreGraphics

/// An action (CONTROLS, "Button").
///
/// ```swift
/// Button("Greet", style: .main, key: .return) {
///     line.value = "hello, \(name.value)"
/// }
/// ```
///
/// It acts when the pointer's button is let go inside it, on space or return while it has the focus, and on
/// its own key from anywhere in the window. A screen reader says its name, "button" and its key.
///
/// A button whose action takes time becomes "stop" while it runs, in the same spot and at the same size:
///
/// ```swift
/// Button("Export", style: .main, running: export.isRunning) {
///     export.cancel()
/// } action: {
///     export.start()
/// }
/// ```
///
/// Cost: one node; a change of state draws the button again and nothing else.
public struct Button: BuiltIn {
    /// How a button is drawn.
    ///
    /// ```swift
    /// Button("Close", style: .bare) { close() }
    /// ```
    ///
    /// Cost: one byte.
    public enum Style: Sendable {
        /// An outline around the name.
        case plain
        /// Filled: the one action a window is for. One for each window or dialog at most.
        case main
        /// No outline, for a title bar or a strip of tools.
        case bare
    }

    let name: String
    let style: Style
    let icon: Icon.Name?
    let key: Key?
    let enabled: Reading<Bool>?
    let running: Reading<Bool>?
    let stop: (@MainActor () -> Void)?
    let action: @MainActor () -> Void
    /// The id of the command it is made from: its name, key and action are that command's.
    private(set) var command: String?
    /// The menu it opens in place of an action.
    private(set) var menu: Menu?

    /// A button with a name and what it does.
    /// - Parameters:
    ///   - name: looked up in the app's strings table and shown in the theme's case.
    ///   - icon: an icon in front of the name.
    ///   - key: the key that presses it from anywhere in the window, shown after the name.
    ///   - enabled: while it reads false the button is off.
    ///   - running: while it reads true the button reads "stop" and a press calls `stop`. Its own key does
    ///     nothing then; escape stops while the button has the focus.
    ///   - stop: what a press does while the action runs. `running` without it is a mistake: a single block after
    ///     `running:` is the action, and a button that reads "stop" would then do nothing.
    public init(
        _ name: String, style: Style = .plain, icon: Icon.Name? = nil, key: Key? = nil,
        when enabled: Reading<Bool>? = nil, running: Reading<Bool>? = nil, stop: (@MainActor () -> Void)? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.name = name
        self.style = style
        self.icon = icon
        self.key = key
        self.enabled = enabled
        self.running = running
        self.stop = stop
        self.action = action
        if running != nil, stop == nil { Mistake.found(Words.buttonWithoutStop(name)) }
    }

    /// A button made from a command (spec section 7): the command gives its name, its key, whether it can
    /// be pressed and what it does. A command the app does not have leaves the button off.
    ///
    /// ```swift
    /// Button(command: "task.remove")
    /// ```
    ///
    /// Cost: as a button; it watches the app's commands, so a key that is changed shows at once.
    public init(command id: String, style: Style = .plain, icon: Icon.Name? = nil) {
        self.init(id, style: style, icon: icon) {}
        command = id
    }

    /// A button that opens a menu of commands under itself, such as a "more" button (CONTROLS, "Menu").
    ///
    /// ```swift
    /// Button("More", icon: .more, menu: Menu(["task.rename", "task.remove"]))
    /// ```
    ///
    /// With no picture of its own it shows a small arrow after its name, the sign of a menu. A screen reader
    /// says "menu button".
    ///
    /// Cost: as a button; the menu is built when it opens.
    public init(_ name: String, style: Style = .plain, icon: Icon.Name? = nil, menu: Menu) {
        self.init(name, style: style, icon: icon) {}
        self.menu = menu
    }

    /// The same button as its command is now.
    func made(from found: Command, key: Key?, run: @escaping @MainActor () -> Void) -> Button {
        var new = Button(found.name, style: style, icon: icon ?? found.icon, key: key, action: run)
        new.command = command
        return new
    }

    func node() -> Node { ButtonNode(self) }
}

@MainActor final class ButtonNode: ControlNode {
    private var button: Button
    private var bound: Watch?
    /// The name as it is spoken and as it is shown, and the height of the drawn box, from the last layout.
    private var written = ""
    private var shown = ""
    private var stopShown = ""
    private var tall = 0.0
    /// False for a main button that return does not press, as a dialog's that destroys something: it is then no
    /// default button to a screen reader.
    var returnPresses = true

    init(_ button: Button) {
        self.button = button
        super.init(when: button.enabled)
        if let running = button.running { follow(running) }
    }

    override func joined() {
        guard button.command != nil, let book = surface?.commands else { return }
        bound = book.watch { [weak self] in self?.bind() }
        bind()
    }

    /// Takes the name, the key and the "can run" of its command, as they are now.
    private func bind() {
        guard let id = button.command, let surface, let book = surface.commands else { return }
        if let found = book.find(id) {
            button = button.made(from: found, key: book.keys(of: id).first) { [weak surface] in
                surface?.commands?.run(id, on: surface)
            }
            (hintLine, offHintLine) = (found.hint, found.offHint)
            obey(found.enabled)
        } else {
            obey(Reading(false))
        }
        resized()
        changed()
    }

    override func told(at point: CGPoint?) -> Told? {
        guard var told = super.told(at: point) else { return nil }
        told.key = button.key
        return told
    }

    var isMain: Bool { button.style == .main }
    /// True for a menu button that has no picture: it gets the arrow that says "this opens a menu".
    private var hasArrow: Bool { button.menu != nil && button.icon == nil }
    private var isRunning: Bool { button.running?.value == true }

    // While it runs its own key does nothing: the key starts the action, it does not stop it.
    // "Return presses it while the focus is inside the panel or workspace that shows it": the main button has
    // return, beside a key of its own if it was given one. The part with the focus is asked first, so a text
    // area keeps it.
    override func isOwnKey(_ key: Key) -> Bool {
        // The key of a command's button is the command's: the command runs from it, button or no button.
        !isOff && !isRunning && ((key == button.key && button.command == nil) || (isMain && key == .return))
    }

    override func act() {
        if let menu = button.menu {
            surface?.open(menu, at: onSurface(ringBox), for: self)
        } else if isRunning {
            button.stop?()
        } else {
            button.action()
        }
    }

    override func key(_ key: Key) -> Bool {
        if isRunning, !isOff, key == .escape {
            act()
            return true
        }
        return super.key(key)
    }

    /// The key drawn after the name. While it reads "stop" that is escape, and only while the button has the
    /// focus: escape stops it from nowhere else.
    var shownKey: Key? { isRunning ? (hasFocus ? .escape : nil) : button.key }

    override func focusChanged() {
        if isRunning { changed() }
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(button.name)
        shown = look.shown(written)
        tall = theme[isMain ? .sizeMain : .sizeControl]
        var wide = width(shown, theme, bold: isMain)
        if button.icon != nil { wide += theme[.sizeIcon] + theme[.space3] }
        if let key = button.key { wide += theme[.space4] + width(key.signs, theme, size: .textSmall) }
        if hasArrow { wide += theme[.space3] + theme[.sizeIcon] }
        if button.running != nil {
            // As wide as the wider of its two names, so that nothing moves when the action starts or ends.
            stopShown = look.shown(Words.stop)
            let escape = theme[.space4] + width(Key.escape.signs, theme, size: .textSmall)
            wide = max(wide, width(stopShown, theme, bold: true) + escape)
        }
        wide += 2 * theme[.space6]
        let size = CGSize(width: max(wide, theme[.sizeTarget]), height: max(tall, theme[.sizeTarget]))
        return Request(least: size, wanted: size)
    }

    /// The box that is drawn: as tall as the theme makes a control, in the middle of the click area.
    override var ringBox: CGRect {
        CGRect(x: 0, y: (frame.height - tall) / 2, width: frame.width, height: tall)
    }

    override func draw(_ painter: Painter) {
        let (theme, box) = (painter.theme, ringBox)
        // "Stop" is an outline around a bold word, whatever the button is at rest.
        let running = isRunning
        let isFilled = isMain && !running
        if isOff {
            if isFilled { painter.fill(box, .track) }
        } else if isPressed {
            painter.fill(box, .track)
        } else if isFilled {
            painter.fill(box, .solid)
        } else if isOver {
            painter.fill(box, .tint)
        }
        if isOff {
            if button.style == .plain || running { painter.outline(box, .line) }
        } else if isPressed || isOver || running {
            painter.outline(box, .ink)
        } else if button.style == .plain {
            painter.outline(box, .edge)
        }
        let onFill = isFilled && !isPressed
        let ink: Token<Color> = isOff ? .off : (onFill ? .onSolid : .ink)
        var x = theme[.space6]
        // Held, its name stands a thin line lower: a state is never shown by colour alone.
        let middle = box.midY + (isPressed && !isOff ? theme[.lineThin] : 0)
        let (shown, key, isBold) = (running ? stopShown : shown, shownKey, running || isMain)
        if !running, let icon = button.icon {
            let side = theme[.sizeIcon]
            painter.stroke(
                icon.strokes, grid: IconShapes.grid,
                in: CGRect(x: x, y: middle - side / 2, width: side, height: side),
                ink)
            x += side + theme[.space3]
        }
        painter.text(shown, at: CGPoint(x: x, y: middle - painter.lineHeight() / 2), ink, bold: isBold)
        if hasArrow {
            let side = theme[.sizeIcon]
            let place = CGRect(x: box.maxX - theme[.space6] - side, y: middle - side / 2, width: side, height: side)
            painter.stroke(Icon.Name.foldArrow.strokes, grid: IconShapes.grid, in: place, ink)
        }
        guard let key else { return }
        x += painter.width(of: shown, bold: isBold) + theme[.space4]
        painter.text(
            key.signs, at: CGPoint(x: x, y: middle - painter.lineHeight(.textSmall) / 2), size: .textSmall,
            isOff ? .off : (onFill ? .onSolid : .muted))
    }

    override var items: [Item] {
        guard !isRunning else { return [item(.button, name: Words.stop)] }
        if button.menu != nil {
            // CONTROLS, "Menu": a button that opens one is a menu button, open or not.
            return [item(.menuButton(open: surface?.overlayOwner === self), name: written)]
        }
        var item = item(.button, name: written, value: button.key?.spoken ?? "")
        // The one action its window is for: a screen reader calls it the default button.
        item.isDefault = isMain && !isOff && returnPresses
        return [item]
    }
}
