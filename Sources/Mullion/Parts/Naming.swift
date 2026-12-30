import Foundation

/// A field that asks for a name, beside the line of an open menu that it is for: the name of an arrangement that is kept. It is
/// a part of that menu, which has the keys and closes with it. Return and its button take the name, escape and a press beside
/// it leave everything as it was.
@MainActor final class NamingNode: Node {
    /// Data, not look: how many `size.target` it is wide.
    private static let targetsWide = 10.0

    private let name: Value<String>
    private let check: @MainActor (String) -> String?
    private let done: @MainActor (String) -> Void
    /// The field, then the button.
    private(set) var controls: [Node] = []

    /// `name` stands in the field, selected. `check` says what is wrong with a name, and `done` gets one that is right.
    init(
        _ label: String, name: String, act: String, check: @escaping @MainActor (String) -> String?,
        done: @escaping @MainActor (String) -> Void
    ) {
        self.name = Value(name, undo: false)
        (self.check, self.done) = (check, done)
        super.init()
        let field = TextField(label, text: self.name, check: { check(Self.trimmed($0)) })
            .onReturn { [weak self] in self?.take() }.width(.fill).build()
        let button = Button(act, style: .main) { [weak self] in self?.take() }.build()
        controls = [field, button]
        let end = LineNode(.across, gap: .space3, align: .center)
        end.wish.width = .fill
        end.adopt([Spacer().build(), button])
        let content = LineNode(.down, gap: .space4, align: .start, pad: .space4)
        content.adopt([field, end])
        adopt([content])
    }

    override var paints: Bool { true }
    // A press on its edge is a press on it, and not one beside it, which closes the menu.
    override var takesPointer: Bool { true }

    private static func trimmed(_ name: String) -> String { name.trimmingCharacters(in: .whitespaces) }

    private func take() {
        let name = Self.trimmed(name.value)
        // What is wrong stands under the field by now: there it is mended.
        guard check(name) == nil else { return surface?.focus(controls.first) ?? () }
        surface?.closeOverlay()
        done(name)
    }

    override func key(_ key: Key) -> Bool {
        guard let surface else { return true }
        switch key {
        case .escape: surface.closeOverlay()
        case .tab, Key.tab.holding(.shift):
            surface.focus(controls.first { $0 !== surface.focused })
        default: return surface.focused?.key(key) == true || surface.keyOverWindow(key)
        }
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let content = children.first else { return Request() }
        let wide = min(Self.targetsWide * pass.theme[.sizeTarget], pass.room)
        pass.room = wide
        let size = CGSize(width: wide, height: content.measure(pass).wanted.height)
        return Request(least: size, wanted: size)
    }

    override func arrange(_ pass: LayoutPass) { children.first?.place(in: frame, pass) }

    override func draw(_ painter: Painter) {
        let whole = CGRect(origin: .zero, size: frame.size)
        painter.fill(whole, .raised, rounded: true)
        painter.outline(whole, .muted, rounded: true)
    }
}

extension Surface {
    /// A key pressed while a field over the window is typed in, which the field has not taken. False where the system's text
    /// view is to have it: what writes or works on the text is the field's.
    func keyOverWindow(_ key: Key) -> Bool {
        // No other command runs from its key meanwhile, but the system's own, such as quit: those the menu bar runs. The bar
        // may never be offered a key without ⌘, so such a key is answered here, and what works on a text works on the one typed
        // here. The text's own menu opens by the system's key for it alone (CHANGELOG, "Known").
        if key.writes || key.edits { return false }
        if let book = commands, let command = book.command(for: key), case .system = command.work {
            if key.held.contains(.command) || command.id == Standard.menu { return false }
            if !Standard.edits.contains(command.id) {
                book.run(command.id, on: self)
            } else if let editor {
                book.edit(command, in: editor)
            }
        }
        return true
    }
}
