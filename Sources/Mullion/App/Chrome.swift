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
    static func made(for window: Window, buttons: [Node] = []) -> (frame: Node, bar: Bar) {
        // A press on the bar's free room moves the window; a part in the bar takes its own press first.
        let bar = LineNode(bar: .sizeBar, edge: .bottom)
        bar.movesWindow = true
        // The title is spoken as the window's own name, so the text in the bar is not told a second time.
        let title = TextNode(window.follows.map { .value($0) } ?? .fixed(window.title), size: .textTitle, bold: true)
        title.isSpoken = false
        var held: [Node] = [title]
        // "An optional note in `color.muted`", which is spoken, as the title is not.
        if let note = window.note { held.append(TextNode(.value(note), rank: .muted)) }
        // The layout button is in the title bar, right before the workspace tabs, which end the bar.
        // A workspace or tabs that stand alone among the window's parts are its one workspace.
        let parts = window.content.map { Workspaces(alone: $0) ?? $0 }
        let desk = parts.lazy.compactMap { ($0 as? Workspaces)?.desk }.first
        let pushed = !window.bar.isEmpty || desk != nil
        if pushed { held += [Spacer().build()] + window.bar.build() }
        if let desk {
            held.append(LayoutButtonNode(desk))
            if desk.names.count > 1 { held.append(WorkspaceTabsNode(desk)) }
        }
        // A drawn frame has no room for the system's buttons, and its own come after everything else.
        let made = Bar(
            line: bar, system: [ButtonsRoom()] + held, drawn: held + (pushed ? [] : [Spacer().build()]) + buttons)
        made.wear(drawn: false)

        // Workspaces that are all of the content reach the window's edges: their panels have lines of
        // their own.
        let fills = desk != nil && parts.count == 1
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
