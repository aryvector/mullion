import CoreGraphics

/// A setting that is on or off and takes effect at once, in a bar: snap, loop, mute (CONTROLS, "Toggle
/// button").
///
/// ```swift
/// ToggleButton("Snap", on: snap)
/// ```
///
/// On, it shows a tick before its name and wears the accent colour. The room for the tick is always kept, so
/// the button is as wide off as on and nothing beside it moves. Space, return or a click flips it. Made from a
/// command, it shows the command's key after its name. A screen reader says its name, "toggle button" and its
/// state.
///
/// Cost: one node; a flip draws the button again and nothing else.
public struct ToggleButton: BuiltIn {
    let name: String
    let on: Reading<Bool>
    let flip: @MainActor () -> Void
    let enabled: Reading<Bool>?
    /// The id of the command it is made from.
    let command: String?
    /// Shown alone, with the name in the tooltip.
    private(set) var icon: Icon.Name?
    /// Small letters, and filled while it is on.
    private(set) var isSmall = false

    /// A toggle button that reads and writes `on`.
    /// - Parameter enabled: while it reads false the button is off.
    public init(_ name: String, on: Value<Bool>, when enabled: Reading<Bool>? = nil) {
        self.init(name, on: on, flip: { on.value.toggle() }, when: enabled, command: nil)
    }

    /// A toggle button made from a command that toggles (spec section 7): the command gives its name, whether
    /// it is on, whether it can be pressed and what a press does.
    ///
    /// ```swift
    /// ToggleButton(command: "view.snap")
    /// ```
    ///
    /// Cost: as a toggle button; it watches the app's commands.
    public init(command id: String) { self.init(id, on: Reading(false), flip: {}, when: nil, command: id) }

    /// A toggle button that shows an icon and no word. Its name is spoken, and stands in its tooltip.
    ///
    /// ```swift
    /// ToggleButton(icon: .loop, name: "Loop", on: loops)
    /// ```
    ///
    /// On, it is filled, as the active tool of a strip is. For a setting whose picture everybody knows: a word is
    /// plainer wherever there is room for it.
    ///
    /// Cost: as a toggle button.
    /// - Parameters:
    ///   - icon: the picture.
    ///   - name: looked up in the app's strings table.
    ///   - on: the value it reads and writes.
    ///   - enabled: while it reads false the button is off.
    public init(icon: Icon.Name, name: String, on: Value<Bool>, when enabled: Reading<Bool>? = nil) {
        self.init(name, on: on, when: enabled)
        self.icon = icon
    }

    /// A toggle button of a command that shows an icon and no word. The command's name and key stand in its tooltip.
    ///
    /// ```swift
    /// ToggleButton(icon: .loop, command: "play.loop")
    /// ```
    ///
    /// Cost: as a toggle button; it watches the app's commands.
    public init(icon: Icon.Name, command id: String) {
        self.init(command: id)
        self.icon = icon
    }

    init(
        _ name: String, on: Reading<Bool>, flip: @escaping @MainActor () -> Void, when enabled: Reading<Bool>?,
        command: String?
    ) {
        self.name = name
        self.on = on
        self.flip = flip
        self.enabled = enabled
        self.command = command
    }

    /// The button as narrow as its word, in small letters, for a row that has several: "mute" and "solo" of each track.
    ///
    /// ```swift
    /// ToggleButton("Mute", on: muted).small()
    /// ```
    ///
    /// On, it is filled, as one with an icon is, in place of the tick. Its key stands in its tooltip.
    ///
    /// Cost: as a toggle button.
    public func small() -> ToggleButton {
        var new = self
        new.isSmall = icon == nil
        return new
    }

    func node() -> Node { ToggleButtonNode(self) }
}

@MainActor final class ToggleButtonNode: ControlNode {
    private var button: ToggleButton
    private let icon: Icon.Name?
    private let isSmall: Bool
    private var bound: Watch?
    private var onWatch: Watch?
    private var written = ""
    private var shown = ""
    private var tall = 0.0
    /// The key of its command, drawn after the name.
    private(set) var shownKey: Key?

    init(_ button: ToggleButton) {
        self.button = button
        (icon, isSmall) = (button.icon, button.isSmall)
        super.init(when: button.enabled)
        onWatch = button.on.watch { [weak self] in self?.valueChanged() }
    }

    override func joined() {
        guard let id = button.command, let book = surface?.commands else { return }
        bound = book.watch([id]) { [weak self] in self?.bind() }
        bind()
    }

    /// Takes the name, the "on" and the "can run" of its command, as they are now.
    private func bind() {
        guard let id = button.command, let surface, let book = surface.commands else { return }
        if let found = book.find(id) {
            button = ToggleButton(
                found.name, on: found.on ?? Reading(false),
                flip: { [weak surface] in surface?.commands?.run(id, on: surface) }, when: nil, command: id)
            onWatch = button.on.watch { [weak self] in self?.valueChanged() }
            shownKey = book.keys(of: id).first
            obey(found)
        } else {
            shownKey = nil
            loseCommand()
        }
        resized()
        changed()
    }

    override var leavesKeyboard: Bool { true }

    override func act() { button.flip() }

    override func told(at point: CGPoint?) -> Told? {
        // What an icon alone does not show, or a small button of its command's key, is read here.
        let isWhole = icon == nil && (!isSmall || shownKey == nil)
        var told = super.told(at: point) ?? (isWhole ? nil : Told(name: written, key: nil, line: ""))
        told?.key = shownKey
        return told
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(button.name)
        shown = look.shown(written)
        tall = theme[.sizeControl]
        if icon != nil {
            let side = max(tall, theme[.sizeIcon] + 2 * theme[.space1], theme[.sizeTarget])
            return Request(least: CGSize(width: side, height: side), wanted: CGSize(width: side, height: side))
        }
        if isSmall {
            let size = CGSize(
                width: max(2 * theme[.space4] + width(shown, theme, size: .textSmall), theme[.sizeTarget]),
                height: max(tall, theme[.sizeTarget]))
            return Request(least: size, wanted: size)
        }
        var wide = 2 * theme[.space6] + theme[.sizeIcon] + theme[.space3] + width(shown, theme)
        if let shownKey { wide += theme[.space4] + width(shownKey.onButton(look), theme, size: .textSmall) }
        let size = CGSize(width: max(wide, theme[.sizeTarget]), height: max(tall, theme[.sizeTarget]))
        return Request(least: size, wanted: size)
    }

    override var ringBox: CGRect {
        CGRect(x: 0, y: (frame.height - tall) / 2, width: frame.width, height: tall)
    }

    override var filled: CGRect? { (icon != nil || isSmall) && button.on.value && !isPressed && !isOff ? ringBox : nil }

    override func draw(_ painter: Painter) {
        let (theme, box, on) = (painter.theme, ringBox, button.on.value)
        if let icon {
            let (ink, side) = (ground(on: on, painter), theme[.sizeIcon])
            return painter.stroke(
                icon.strokes, grid: IconShapes.grid,
                in: CGRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side), ink ?? .ink)
        }
        if isSmall {
            let (ink, wide) = (ground(on: on, painter), painter.width(of: shown, size: .textSmall))
            let corner = CGPoint(x: (box.width - wide) / 2, y: box.midY - painter.lineHeight(.textSmall) / 2)
            return painter.text(shown, at: corner, size: .textSmall, ink ?? .muted)
        }
        if !isOff, isPressed {
            painter.fill(box, .track, rounded: true)
        } else if !isOff, isOver {
            painter.fill(box, .tint, rounded: true)
        }
        painter.outline(box, isOff ? .line : (on ? .accent : (isPressed || isOver ? .ink : .edge)), rounded: true)
        let ink: Token<Color> = isOff ? .off : (on ? .accent : .ink)
        let side = theme[.sizeIcon]
        if on {
            let mark = CGRect(x: theme[.space6], y: box.midY - side / 2, width: side, height: side)
            painter.stroke(Icon.Name.tick.strokes, grid: IconShapes.grid, in: mark, ink)
        }
        let start = theme[.space6] + side + theme[.space3]
        painter.text(shown, at: CGPoint(x: start, y: box.midY - painter.lineHeight() / 2), ink)
        guard let shownKey, let look = surface?.look else { return }
        painter.text(
            shownKey.onButton(look),
            at: CGPoint(
                x: start + painter.width(of: shown) + theme[.space4],
                y: box.midY - painter.lineHeight(.textSmall) / 2),
            size: .textSmall, isOff ? .off : (on ? .accent : .muted))
    }

    // A state is never shown by colour alone: on, the box is filled. What stands in it has the ink it answers, or its own.
    private func ground(on: Bool, _ painter: Painter) -> Token<Color>? {
        let box = ringBox
        let isHeld = isPressed && !isOff
        if isHeld {
            painter.fill(box, .track, rounded: true)
        } else if on {
            painter.fill(box, isOff ? .track : .solid, rounded: true)
        } else if isOver, !isOff {
            painter.fill(box, .tint, rounded: true)
        }
        painter.outline(box, isOff ? .line : (isHeld || isOver ? .ink : .edge), rounded: true)
        return isOff ? .off : (on && !isHeld ? .onSolid : (isHeld || isOver ? .ink : nil))
    }

    override var items: [Item] { [item(.toggleButton(on: button.on.value), name: written)] }
}

/// Text that leads somewhere: a help page, a file in its folder, another panel (CONTROLS, "Link"). Not for
/// an action on data.
///
/// ```swift
/// Link("Free space") { showDisk() }
/// ```
///
/// Underlined text. Return or a click follows it. A screen reader says its name and "link".
///
/// Cost: one node.
public struct Link: BuiltIn {
    let name: String
    let rank: Rank
    let enabled: Reading<Bool>?
    let action: @MainActor () -> Void

    /// A link with its text and where it leads.
    /// - Parameters:
    ///   - rank: how much it stands out. Under the pointer it is in `color.ink`, whatever its rank.
    ///   - enabled: while it reads false the link is off.
    public init(
        _ name: String, rank: Rank = .ink, when enabled: Reading<Bool>? = nil, action: @escaping @MainActor () -> Void
    ) {
        self.name = name
        self.rank = rank
        self.enabled = enabled
        self.action = action
    }

    func node() -> Node { LinkNode(self) }
}

@MainActor final class LinkNode: ControlNode {
    private let link: Link
    private var written = ""
    private var shown = ""
    private var text = CGSize.zero

    init(_ link: Link) {
        self.link = link
        super.init(when: link.enabled)
    }

    override func act() { link.action() }

    // Return follows a link. Space is not its key.
    override func key(_ key: Key) -> Bool { key == .return && super.key(key) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(link.name)
        shown = look.shown(written)
        text = CGSize(width: width(shown, theme), height: theme.lineHeight())
        let size = CGSize(
            width: max(text.width, theme[.sizeTarget]), height: max(text.height, theme[.sizeTarget]))
        return Request(least: size, wanted: size)
    }

    override var ringBox: CGRect {
        CGRect(x: 0, y: (frame.height - text.height) / 2, width: text.width, height: text.height)
    }

    override func draw(_ painter: Painter) {
        let box = ringBox
        if !isOff, isPressed || isOver { painter.fill(box, isPressed ? .track : .tint) }
        let ink: Token<Color> = isOff ? .off : (isPressed || isOver ? .ink : link.rank.color)
        painter.text(shown, at: box.origin, ink)
        let under = CGRect(x: 0, y: box.maxY - painter.theme[.space1], width: box.width, height: 0)
        painter.rule(across: under, ink)
    }

    override var items: [Item] { [item(.link, name: written)] }
}
