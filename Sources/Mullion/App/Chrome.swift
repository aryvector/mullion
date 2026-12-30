import AppKit

/// What every window has around its content (spec section 4): the title bar, the content as a column, and the
/// status line when the window has one.
@MainActor enum Chrome {
    static func node(for window: Window) -> Node { made(for: window).frame }

    /// The title bar, and what it holds in each frame (spec section 4, `window.frame`): the system's buttons
    /// lie in its room at the start, or Mullion's three end it.
    @MainActor struct Bar {
        let line: LineNode
        let system: [Node]
        let drawn: [Node]

        func wear(drawn isDrawn: Bool) { line.adopt(isDrawn ? drawn : system) }
    }

    /// The frame of a window and its bar, which holds the system's frame until it is told otherwise.
    /// - Parameter buttons: the three buttons that end the bar of a drawn frame.
    static func made(for window: Window, buttons: [Node] = []) -> (frame: Node, bar: Bar?) {
        if window.kind == .screen {
            // A problem of the settings file is said in the window it came from.
            let content = LineNode(.down, gap: .space4, align: .start)
            content.wish = Pair(width: .fill, height: .fill)
            content.adopt(window.content.build())
            let frame = LineNode(.down, gap: .space0, align: .start)
            frame.adopt([CameraStrip(), content])
            return (frame, nil)
        }
        // A press on the bar's free room moves the window; a part in the bar takes its own press first.
        let bar = LineNode(bar: .sizeBar, edge: .bottom)
        bar.movesWindow = true
        // The title is spoken as the window's own name, so the text in the bar is not told a second time.
        let title = TextNode(window.follows.map { .value($0) } ?? .fixed(window.title), size: .textTitle, bold: true)
        title.isSpoken = false
        var held: [Node] = [window.titleCommand.map { TitleNode(title, command: $0) } ?? title]
        // "An optional note in `color.muted`", which is spoken, as the title is not.
        if let note = window.note { held.append(TextNode(.value(note), rank: .muted)) }
        // The layout button is in the title bar, right before the workspace tabs, which end the bar.
        // A workspace or tabs that stand alone among the window's parts are its one workspace.
        let parts = window.content.map { Workspaces(alone: $0) ?? $0 }
        let desk = parts.lazy.compactMap { desk(of: $0) }.first
        let pushed = !window.bar.isEmpty || desk != nil
        if pushed { held += [Spacer().build()] + window.bar.build() }
        if let desk {
            desk.hasLayoutMenu = true
            held.append(shown(for: desk) { LayoutButtonNode(desk) })
            // One workspace needs a tab only to come back to from a page.
            if desk.names.count > 1 { held.append(shown(for: desk) { WorkspaceTabsNode(desk) }) }
        }
        // A drawn frame has no room for the system's buttons, and its own come after everything else.
        let made = Bar(
            line: bar, system: [ButtonsRoom()] + held, drawn: held + (pushed ? [] : [Spacer().build()]) + buttons)
        made.wear(drawn: false)

        // Workspaces that are all of the content reach the window's edges: their panels have lines of
        // their own.
        let fills = !window.padded || desk != nil && parts.count == 1
        let content = LineNode(.down, gap: .space4, align: .start, pad: fills ? .space0 : .space6)
        content.wish = Pair(width: .fill, height: .fill)
        let inside = parts.build()
        content.adopt(inside)

        var rows: [Node] = [bar, content]
        let said = window.status.build()
        if !said.isEmpty {
            let status = LineNode(bar: .sizeStatus, edge: .top)
            status.adopt(said)
            rows.append(status)
        }
        // A problem of the settings file is said in every window: where no hint of the app's would say it,
        // the kit's own line does.
        if !NoticeLine.isHeard(in: inside + said) { rows.append(NoticeLine()) }
        let frame = LineNode(.down, gap: .space0, align: .start)
        frame.adopt(rows)
        return (frame, made)
    }

    /// The workspaces a part of the window is, also with something laid on them, such as `takesDrops`.
    private static func desk(of part: any Part) -> Desk? {
        (part as? Workspaces)?.desk ?? (part as? Shaped).flatMap { desk(of: $0.part) }
    }

    /// A part of the bar that is there while the desk's workspaces can be used.
    private static func shown(for desk: Desk, _ make: @escaping @MainActor () -> Node) -> Node {
        guard let opens = desk.opens else { return make() }
        return Switcher(opens) { opens in if opens { Made(make: make) } }.node()
    }

    /// What a double-click on the free room of a title bar does (CONTROLS, "Title bar": "what the system
    /// setting says").
    enum BarAction: Equatable {
        case zoom, minimise, nothing

        /// The system keeps the user's choice in its own settings under this name. No interface of the SDK
        /// gives it. On macOS 27 the value read was "Fill".
        static let settingName = "AppleActionOnDoubleClick"

        /// "Minimize" and "None" are taken at their word. Every other value, and none, zooms the window, as
        /// the system does when the user chose nothing.
        init(setting: String?) {
            switch setting {
            case "Minimize": self = .minimise
            case "None": self = .nothing
            default: self = .zoom
            }
        }
    }
}

/// The title of a window whose app gave it a command: a button without a box, where the title always stands. While the
/// command is off it is a title like any other, and a press on it moves the window.
@MainActor final class TitleNode: ControlNode {
    private let title: TextNode
    private let command: String
    private var bound: Watch?
    private var said = (name: "", key: Key?.none)

    init(_ title: TextNode, command: String) {
        (self.title, self.command) = (title, command)
        super.init(when: Reading(false))
        adopt([title])
    }

    override func joined() {
        bound = surface?.commands?.watch([command]) { [weak self] in self?.bind() }
        bind()
    }

    private func bind() {
        guard let look = surface?.look, let book = surface?.commands, let found = book.find(command) else {
            return obey(Reading(false))
        }
        said = (found.named { look.written($0) }, book.keys(of: command).first)
        hintLine = found.hint
        obey(found.enabled)
        changed()
    }

    override var takesPointer: Bool { !isOff }
    override func act() { surface?.commands?.run(command, on: surface) }

    override func told(at point: CGPoint?) -> Told? {
        guard !isOff, let look = surface?.look else { return nil }
        return Told(name: said.name, key: said.key, line: look.written(hintLine))
    }

    override func ask(_ pass: LayoutPass) -> Request {
        var request = title.measure(pass)
        request.least.height = max(request.least.height, pass.theme[.sizeTarget])
        request.wanted.height = max(request.wanted.height, request.least.height)
        return request
    }

    private var text = CGRect.zero

    override func arrange(_ pass: LayoutPass) {
        let tall = pass.theme.lineHeight(.textTitle)
        text = CGRect(x: 0, y: pass.onPixels((frame.height - tall) / 2), width: frame.width, height: tall)
        title.place(in: text.offsetBy(dx: frame.minX, dy: frame.minY), pass)
    }

    override func narrowest(_ theme: Theme) -> Double { title.narrowest(theme) }

    // The pointer over it draws a line under the title, and a press a thicker one.
    override func draw(_ painter: Painter) {
        guard !isOff, isOver || isPressed else { return }
        let thick = painter.theme[isPressed ? .lineFocus : .lineThin]
        painter.fill(CGRect(x: 0, y: text.maxY - thick, width: frame.width, height: thick), .ink)
    }

    override var items: [Item] { isOff ? [] : [item(.button, name: said.name, value: said.key?.spoken ?? "")] }
}

/// The room the system's window buttons take at the start of the title bar. The buttons are the system's own
/// and lie where it puts them (spec section 4, `window.frame`: `system`); the title starts after them.
@MainActor final class ButtonsRoom: Node {
    private static let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

    override func ask(_ pass: LayoutPass) -> Request {
        guard let surface, let window = surface.window else { return Request() }
        // In full screen the buttons live in a window of the system's own, and take no room here.
        let boxes = Self.buttons.compactMap { window.standardWindowButton($0) }
            .filter { !$0.isHidden && $0.window === window }.map { $0.convert($0.bounds, to: surface) }
        guard let first = boxes.first else { return Request() }
        let all = boxes.dropFirst().reduce(first) { $0.union($1) }
        let far = pass.mirrored ? surface.bounds.width - all.minX : all.maxX
        // The bar's own padding lies before this room, and its gap after it.
        let width = max(far - pass.theme[.space4], 0)
        return Request(least: .zero, wanted: CGSize(width: width, height: 0))
    }
}

/// The strip beside the camera of the screen a window covers, where nothing of the window's could be seen whole: black, as
/// the system leaves it in full screen. No room on a screen without one.
@MainActor final class CameraStrip: Node {
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .stretch, height: .hug) }

    override func ask(_ pass: LayoutPass) -> Request {
        let window = surface?.window
        let height = NSScreen.screens.first { $0.frame == window?.frame }?.safeAreaInsets.top ?? 0
        return Request(least: CGSize(width: 0, height: height), wanted: CGSize(width: 0, height: height))
    }

    override var paints: Bool { true }

    override func draw(_ painter: Painter) { painter.fill(CGRect(origin: .zero, size: frame.size), color: .black) }
}
