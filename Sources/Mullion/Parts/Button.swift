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

    private(set) var name: String
    let style: Style
    private(set) var icon: Icon.Name?
    fileprivate(set) var key: Key?
    let enabled: Reading<Bool>?
    private(set) var running: Reading<Bool>?
    private(set) var stop: (@MainActor () -> Void)?
    private(set) var stopHint = ""
    private(set) var action: @MainActor () -> Void
    /// The id of the command it is made from: its name, key and action are that command's.
    private(set) var command: String?
    /// Whether return presses it as the main button.
    private(set) var takesReturn = true
    /// What it does while it is held down, in place of the action: `whileHeld(_:)`.
    private(set) var held: (@MainActor (Bool) -> Void)?
    /// True for one that is held as the key of its command is.
    private(set) var isHeldAsKey = false
    /// The menu it opens in place of an action.
    private(set) var menu: Menu?
    /// The name as it is now, for a button whose name follows a value.
    private(set) var naming: Reading<String>?
    /// What is shown in place of the name: a shorter word, or nothing beside the icon.
    private(set) var label: String?
    var isIconOnly: Bool { label?.isEmpty == true }
    /// The word it shows where its row has too little room for its name.
    private(set) var brief: Reading<String>?

    /// A button with a name and what it does.
    /// - Parameters:
    ///   - name: looked up in the app's strings table and shown in the theme's case.
    ///   - icon: an icon in front of the name.
    ///   - key: the key that presses it from anywhere in the window, shown after the name.
    ///   - enabled: while it reads false the button is off.
    ///   - running: while it reads true the button reads "stop" and a press calls `stop`. Its own key does
    ///     nothing then; escape stops while the button has the focus.
    ///   - stopHint: one line on what a press does then, in place of the button's own hint, which tells of the start.
    ///   - stop: what a press does while the action runs. `running` without it is a mistake: a single block after
    ///     `running:` is the action, and a button that reads "stop" would then do nothing.
    public init(
        _ name: String, style: Style = .plain, icon: Icon.Name? = nil, key: Key? = nil,
        when enabled: Reading<Bool>? = nil, running: Reading<Bool>? = nil, stopHint: String = "",
        stop: (@MainActor () -> Void)? = nil, action: @escaping @MainActor () -> Void
    ) {
        self.name = name
        self.style = style
        self.icon = icon
        self.key = key
        self.enabled = enabled
        self.running = running
        self.stopHint = stopHint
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
    /// With a `label` it shows this shorter word in place of the command's name, and still its key. A screen reader
    /// and the tooltip say the name:
    ///
    /// ```swift
    /// Button(command: "view.zoomToFit", label: "fit")
    /// ```
    ///
    /// A main button takes return wherever the keyboard is in its panel or window and nothing nearer has a use for it. With
    /// `takesReturn: false` it does not, where return is another command's: as in a list of files beside a "new" button.
    ///
    /// Cost: as a button; it watches the app's commands, so a key that is changed shows at once.
    public init(
        command id: String, style: Style = .plain, icon: Icon.Name? = nil, label: String? = nil,
        takesReturn: Bool = true
    ) {
        self.init(id, style: style, icon: icon) {}
        command = id
        self.takesReturn = takesReturn
        self.label = label.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A button of a command whose work takes time. While `running` reads true it reads "stop", and a press calls `stop`,
    /// also while the command itself is off. The command's key stays the command's, and may start one more meanwhile.
    ///
    /// ```swift
    /// Button(command: "file.export", style: .main, running: export.isRunning, stopHint: "Ends the export.") {
    ///     export.cancel()
    /// }
    /// ```
    ///
    /// While it reads "stop", `stopHint` stands in place of the command's hint, which tells of the start.
    ///
    /// Cost: as a button; it watches the app's commands.
    public init(
        command id: String, style: Style = .plain, icon: Icon.Name? = nil, label: String? = nil,
        takesReturn: Bool = true, running: Reading<Bool>, stopHint: String = "",
        stop: @escaping @MainActor () -> Void
    ) {
        self.init(command: id, style: style, icon: icon, label: label, takesReturn: takesReturn)
        (self.running, self.stopHint, self.stop) = (running, stopHint, stop)
    }

    /// A button that shows an icon and no word. Its name is spoken, and stands in its tooltip with its key.
    ///
    /// ```swift
    /// Button(icon: .stepForward, name: "Next frame") { step(1) }
    /// ```
    ///
    /// For an action whose picture everybody knows. A word is plainer wherever there is room for it.
    ///
    /// Cost: as a button.
    /// - Parameters:
    ///   - icon: the picture.
    ///   - name: looked up in the app's strings table.
    ///   - key: the key that presses it from anywhere in the window.
    ///   - enabled: while it reads false the button is off.
    public init(
        icon: Icon.Name, name: String, style: Style = .plain, key: Key? = nil, when enabled: Reading<Bool>? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.init(name, style: style, icon: icon, key: key, when: enabled, action: action)
        label = ""
    }

    /// A button of a command that shows an icon and no word.
    ///
    /// ```swift
    /// Button(icon: .stepForward, command: "play.nextFrame")
    /// ```
    ///
    /// Cost: as a button; it watches the app's commands.
    public init(icon: Icon.Name, command id: String, style: Style = .plain) {
        self.init(command: id, style: style, icon: icon)
        label = ""
    }

    /// A button whose name follows a value.
    ///
    /// ```swift
    /// Button(count.map { "Remove \($0) clips" }, icon: .remove) { remove() }
    /// ```
    ///
    /// Cost: as a button; it is laid out again when the name changes.
    public init(
        _ name: Reading<String>, style: Style = .plain, icon: Icon.Name? = nil, key: Key? = nil,
        when enabled: Reading<Bool>? = nil, action: @escaping @MainActor () -> Void
    ) {
        self.init(name.value, style: style, icon: icon, key: key, when: enabled, action: action)
        naming = name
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

    /// A button that opens a menu of commands under itself, and whose name follows a value.
    ///
    /// ```swift
    /// Button(preset.map { "Preset: \($0)" }, menu: Menu(["preset.small", "preset.large"]))
    /// ```
    ///
    /// Cost: as a button; it is laid out again when the name changes, and the menu is built when it opens.
    public init(_ name: Reading<String>, style: Style = .plain, icon: Icon.Name? = nil, menu: Menu) {
        self.init(name.value, style: style, icon: icon, menu: menu)
        naming = name
    }

    /// A button that shows an icon and no word, and opens a menu of commands under itself.
    ///
    /// ```swift
    /// Button(icon: .more, name: "More", menu: Menu(["task.rename", "task.remove"]))
    /// ```
    ///
    /// Cost: as a button; the menu is built when it opens.
    public init(icon: Icon.Name, name: String, style: Style = .plain, menu: Menu) {
        self.init(name, style: style, icon: icon, menu: menu)
        label = ""
    }

    /// The button gives way in a row that has too little room: first it leaves its key out, and then it shows this shorter
    /// word. A screen reader and the tooltip still say its name and its key.
    ///
    /// ```swift
    /// Row {
    ///     Button(command: "play.toggle", label: "Play").short("Play")
    ///     Button(quality.map { "Preview: \($0)" }, menu: sizes).short(quality)
    /// }
    /// ```
    ///
    /// The word follows its value. With the word it shows already, only the key goes.
    ///
    /// Cost: as a button, with one or two more measures of a word in a layout.
    public func short(_ word: Reading<String>) -> Button {
        var new = self
        new.brief = word
        return new
    }

    /// Whether the main button takes return from the rest of its panel and window, as it does unless this says no. A field that
    /// takes what was typed hands return on: leave it alone where the button does more than close what the fields are for.
    /// With the keyboard on the button, return presses it all the same.
    ///
    /// ```swift
    /// Button("Export", style: .main) { export() }.takesReturn(false)
    /// ```
    ///
    /// Cost: as a button.
    public func takesReturn(_ takes: Bool) -> Button {
        var new = self
        new.takesReturn = takes
        return new
    }

    /// The button acts for as long as it is held, as one that shows a picture without its effects or winds through a video:
    ///
    /// ```swift
    /// Button("Before") { isBefore.value.toggle() }
    ///     .whileHeld { isDown in isBefore.value = isDown }
    /// ```
    ///
    /// A press then runs `changed` in place of the action: with true as the button goes down, and with false as it comes up or
    /// the pointer leaves it. Space, return and its own key do the same while they are down. True is always followed by false,
    /// also where the button goes off or is gone meanwhile. A screen reader's press has no end, so it runs the action.
    ///
    /// Give the value that it changes `undo: false`.
    ///
    /// Cost: as a button.
    public func whileHeld(_ changed: @escaping @MainActor (_ isDown: Bool) -> Void) -> Button {
        var new = self
        new.held = changed
        return new
    }

    /// The button of a command acts for as long as it is held, as the key of a command with `Command.whileHeld(_:)` does. Without
    /// this it runs the command's action.
    ///
    /// ```swift
    /// Button(command: "view.before").whileHeld()
    /// ```
    ///
    /// Cost: as a button.
    public func whileHeld() -> Button {
        var new = self
        new.isHeldAsKey = true
        return new
    }

    /// The button gives way in a row that has too little room, with a word that stays the same.
    ///
    /// ```swift
    /// Button("Add at the end", key: .command("e")) { add() }.short("Add")
    /// ```
    ///
    /// Cost: as a button, with one or two more measures of a word in a layout.
    public func short(_ word: String) -> Button { short(Reading(word)) }

    /// The same button as its command is now.
    func made(from found: Command, key: Key?, run: @escaping @MainActor () -> Void) -> Button {
        var new = self
        (new.name, new.icon, new.key, new.action) = (found.name, icon ?? found.icon, key, run)
        if isHeldAsKey { new.held = found.held }
        return new
    }

    func node() -> Node { ButtonNode(self) }
}

@MainActor final class ButtonNode: ControlNode {
    private var button: Button
    private var bound: Watch?
    private var watching: [Watch] = []
    private var canWatch: [Watch] = []
    /// The name as it is spoken and as it is shown, and the height of the drawn box, from the last layout.
    private var written = ""
    private var shown = ""
    /// How it may be drawn, the widest first: with its key, without it, and with its shorter word.
    private var forms: [(shown: String, hasKey: Bool, wide: Double)] = []
    private var stopShown = ""
    private var tall = 0.0
    /// False for a main button that return does not press, as a dialog's that destroys something: it is then no
    /// default button to a screen reader.
    var returnPresses = true

    init(_ button: Button) {
        self.button = button
        super.init(when: button.enabled)
        returnPresses = button.takesReturn
        if let running = button.running { follow(running) }
        for word in [button.naming, button.brief].compactMap(\.self) {
            watching.append(
                word.watch { [weak self] in
                    self?.resized()
                    self?.valueChanged()
                })
        }
    }

    override func joined() {
        guard let id = button.command, let book = surface?.commands else { return }
        bound = book.watch([id]) { [weak self] in self?.bind() }
        bind()
        resized()
    }

    /// Takes the name, the key and the "can run" of its command, as they are now.
    private func bind() {
        guard let id = button.command, let surface, let book = surface.commands else { return }
        let was = (button.name, button.icon, button.key)
        if let found = book.find(id) {
            button = button.made(from: found, key: book.keys(of: id).first) { [weak surface] in
                surface?.commands?.run(id, on: surface)
            }
            obey(found, reads: canPress)
        } else {
            button.key = nil
            loseCommand()
        }
        // A command of a list that follows a selection often does another thing under the same name.
        if was != (button.name, button.icon, button.key) { resized() }
        changed()
    }

    /// A command may be off while its work runs: that work can be stopped all the same.
    private func canPress(_ enabled: Reading<Bool>) -> Reading<Bool> {
        guard let running = button.running else { return enabled }
        let either = Reading(enabled.value || running.value)
        canWatch = [enabled, running].map {
            $0.watch { [weak either] in either?.take(enabled.value || running.value) }
        }
        return either
    }

    // The button's own hint tells of the start.
    override var hintLine: String {
        get { isRunning ? button.stopHint : super.hintLine }
        set { super.hintLine = newValue }
    }

    override var hintNow: (@MainActor () -> String)? {
        get { isRunning ? nil : super.hintNow }
        set { super.hintNow = newValue }
    }

    override func told(at point: CGPoint?) -> Told? {
        var told = super.told(at: point)
        if isRunning { return told }
        // What the button does not show in full is read here.
        if told == nil, button.label != nil || forms.first.map({ fitting.wide < $0.wide }) == true {
            told = Told(name: spoken, key: nil, line: "")
        }
        told?.key = button.key
        return told
    }

    /// The whole name, as a screen reader says it.
    private var spoken: String {
        let name = button.naming?.value ?? button.name
        return surface?.look.written(name) ?? name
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
        !isOff && !isRunning
            && ((key == button.key && button.command == nil) || (isMain && button.takesReturn && key == .return))
    }

    // CONTROLS: "A press leaves the keyboard where it was." A menu has the keyboard while it is open, and escape stops a
    // running action from its button.
    override var leavesKeyboard: Bool { button.menu == nil && button.running == nil }

    override var hasMenu: Bool { button.menu != nil || super.hasMenu }

    override func openMenu() {
        guard button.menu != nil else { return super.openMenu() }
        if !isOff { act() }
    }

    override func act() {
        if let menu = button.menu {
            guard surface?.hasLines(menu) == true else { return }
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
        if isHeldDown, !isOff, key == .space || key == .return {
            hold(by: key)
            return true
        }
        return super.key(key)
    }

    // MARK: Held down

    /// True for a button that acts for as long as it is held.
    private var isHeldDown: Bool { button.held != nil && button.menu == nil && !isRunning }
    /// What ends what a press on it began. Nil while it is not held.
    private var letGo: (@MainActor () -> Void)?
    /// True once escape called the press off: it does not begin again where the pointer goes out and comes back.
    private var isCalledOff = false

    /// Does what the button does while it is held, and answers what ends that. Nil where its command cannot run now.
    private func begin() -> (@MainActor () -> Void)? {
        guard let held = button.held, let surface else { return nil }
        if let id = button.command, let book = surface.commands, let command = book.find(id) {
            guard book.run(id, on: surface, held: true) else { return nil }
            return { [weak surface] in CommandBook.letGo(command, on: surface) }
        }
        held(true)
        return { held(false) }
    }

    private func end() {
        // Once: what it does may itself take the button away.
        let work = letGo
        letGo = nil
        work?()
    }

    /// The key repeats while it is down, and says so when it comes up.
    private func hold(by key: Key) {
        guard let surface else { return }
        let id = button.command ?? "button \(ObjectIdentifier(self))"
        guard surface.heldKey?.id != id else { return }
        surface.heldKey?.end()
        guard let end = begin() else { return }
        surface.heldKey = HeldKey(key, of: id, in: surface.window) { [weak surface] in
            surface?.heldKey = nil
            end()
        }
    }

    override func pressedChanged() {
        if !isPressed { return end() }
        if isHeldDown, !isCalledOff, letGo == nil { letGo = begin() }
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        isCalledOff = false
        super.pointerDown(at: point, clicks: clicks)
    }

    // What it did ended as the button came up: that is no press on it.
    override func pointerUp(at point: CGPoint, inside: Bool) {
        super.pointerUp(at: point, inside: inside && !isHeldDown)
    }

    override func cancelPress() -> Bool {
        guard letGo != nil else { return super.cancelPress() }
        isCalledOff = true
        end()
        return true
    }

    override func ownKeyPressed(_ key: Key) {
        if isHeldDown, !isOff { hold(by: key) } else { super.ownKeyPressed(key) }
    }

    override weak var surface: Surface? { didSet { if surface == nil { end() } } }

    isolated deinit { end() }

    /// The key drawn after the name. While it reads "stop" that is escape, and only while the button has the
    /// focus: escape stops it from nowhere else.
    var shownKey: Key? { isRunning ? (hasFocus ? .escape : nil) : button.key }

    override func focusChanged() {
        if isRunning { changed() }
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = spoken
        shown = look.shown(button.label.map { look.written($0) } ?? written)
        tall = theme[isMain ? .sizeMain : .sizeControl]
        if button.isIconOnly {
            // Square, unless the theme has large icons.
            let side = max(tall, theme[.sizeIcon] + 2 * theme[.space1], theme[.sizeTarget])
            let size = CGSize(width: side, height: max(tall, theme[.sizeTarget]))
            return Request(least: size, wanted: size)
        }
        if button.running != nil { stopShown = look.shown(Words.stop) }
        func form(_ shown: String, _ key: Key?) -> (shown: String, hasKey: Bool, wide: Double) {
            var wide = width(shown, theme, bold: isMain)
            if button.icon != nil { wide += theme[.sizeIcon] + theme[.space3] }
            if let key { wide += theme[.space4] + width(key.onButton(look), theme, size: .textSmall) }
            if hasArrow { wide += theme[.space3] + theme[.sizeIcon] }
            if button.running != nil {
                // As wide as the wider of its two names, so that nothing moves when the action starts or ends.
                let escape = theme[.space4] + width(Key.escape.onButton(look), theme, size: .textSmall)
                wide = max(wide, width(stopShown, theme, bold: true) + escape)
            }
            return (shown, key != nil, max(wide + 2 * theme[.space6], theme[.sizeTarget]))
        }
        forms = [form(shown, button.key)]
        if let brief = button.brief {
            forms += [form(shown, nil), form(look.shown(look.written(brief.value)), nil)]
        }
        let high = max(tall, theme[.sizeTarget])
        return Request(
            least: CGSize(width: narrow, height: high), wanted: CGSize(width: forms[0].wide, height: high))
    }

    private var narrow: Double { forms.map(\.wide).min() ?? 0 }

    /// The widest form that has room. A point less is only an edge that went to a whole pixel.
    private var fitting: (shown: String, hasKey: Bool, wide: Double) {
        forms.first { $0.wide <= frame.width + 1 } ?? forms.last ?? (shown, true, 0)
    }

    #if DEBUG
        /// What it draws at rest, for the tests.
        var drawnForm: String {
            let key = fitting.hasKey ? surface.flatMap { button.key?.onButton($0.look) } : nil
            return [fitting.shown, key].compactMap(\.self).joined(separator: " ")
        }
    #endif

    override func narrowest(_ theme: Theme) -> Double {
        button.brief != nil && held.width == .hug ? narrow : super.narrowest(theme)
    }

    /// The box that is drawn: as tall as the theme makes a control, in the middle of the click area.
    override var ringBox: CGRect {
        CGRect(x: 0, y: (frame.height - tall) / 2, width: frame.width, height: tall)
    }

    override var filled: CGRect? { isMain && !isRunning && !isPressed && !isOff ? ringBox : nil }

    override func draw(_ painter: Painter) {
        let (theme, box) = (painter.theme, ringBox)
        // "Stop" is an outline around a bold word, whatever the button is at rest.
        let running = isRunning
        let isFilled = isMain && !running
        if isOff {
            if isFilled { painter.fill(box, .track, rounded: true) }
        } else if isPressed {
            painter.fill(box, .track, rounded: true)
        } else if isFilled {
            painter.fill(box, .solid, rounded: true)
        } else if isOver {
            painter.fill(box, .tint, rounded: true)
        }
        if isOff {
            if button.style == .plain || running { painter.outline(box, .line, rounded: true) }
        } else if isPressed || isOver || running {
            painter.outline(box, .ink, rounded: true)
        } else if button.style == .plain {
            painter.outline(box, .edge, rounded: true)
        }
        let onFill = isFilled && !isPressed
        let ink: Token<Color> = isOff ? .off : (onFill ? .onSolid : .ink)
        var x = theme[.space6]
        // Held, its name stands a thin line lower: a state is never shown by colour alone.
        let middle = box.midY + (isPressed && !isOff ? theme[.lineThin] : 0)
        if button.isIconOnly, let icon = button.icon {
            let side = theme[.sizeIcon]
            painter.stroke(
                icon.strokes, grid: IconShapes.grid,
                in: CGRect(x: box.midX - side / 2, y: middle - side / 2, width: side, height: side), ink)
            return
        }
        let form = fitting
        let key = running || form.hasKey ? shownKey : nil
        let (shown, isBold) = (running ? stopShown : form.shown, running || isMain)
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
        guard let key, let look = surface?.look else { return }
        // One without an outline that is given its width is a line of a list: its key stands at the end, as in a menu.
        let atEnd = button.style == .bare && held.width.fills
        x =
            atEnd
            ? box.maxX - theme[.space6] - painter.width(of: key.onButton(look), size: .textSmall)
            : x + painter.width(of: shown, bold: isBold) + theme[.space4]
        painter.text(
            key.onButton(look), at: CGPoint(x: x, y: middle - painter.lineHeight(.textSmall) / 2), size: .textSmall,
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
