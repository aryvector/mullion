import CoreGraphics

/// A choice that cannot be undone, asked over the window (spec section 14; CONTROLS, "Dialog"). It is for
/// nothing else: never for news, and never for a form.
///
/// ```swift
/// Dialog(
///     "Delete 3 saved elements?", body: "They cannot be brought back.", safe: "Keep", act: "Delete",
///     destroys: true, shown: asking
/// ) { deleteThem() }
/// ```
///
/// It takes no room where it stands among the parts. Set `shown` to true in the action of a button or of a
/// command, or in a window's `onClose`: a dialog opens only while a press or a key of the user is handled or a window
/// is asked to close, and at any other moment the value reads false again. While `shown` reads true it lies over
/// its window: the
/// title asks the question, the body says what will happen, and two buttons end it, the safe one first and
/// the acting one as the main button. Name the acting one by what it does. Escape is the safe choice;
/// return is the main button, unless the choice `destroys` something: then return presses the button the
/// keyboard is on, which is the safe one until the user moves it. The window behind is dimmed and takes no
/// input. Either answer sets `shown` to false, and the keyboard is back where it was.
///
/// Cost: one node while it is not shown. Shown, a title, a body and two buttons.
public struct Dialog: BuiltIn {
    let title: String
    let text: String
    let safe: String
    let act: String
    let destroys: Bool
    let shown: Value<Bool>
    let action: @MainActor @Sendable () -> Void

    /// A dialog that runs `action` when the user chooses the acting button.
    public init(
        _ title: String, body: String, safe: String, act: String, destroys: Bool = false, shown: Value<Bool>,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.title = title
        text = body
        self.safe = safe
        self.act = act
        self.destroys = destroys
        self.shown = shown
        self.action = action
    }

    func node() -> Node { DialogOpener(self) }
}

/// Where a dialog stands among the parts: it opens the dialog over the window when its value says so.
@MainActor final class DialogOpener: Node {
    private let dialog: Dialog
    private var watching: Watch?

    init(_ dialog: Dialog) {
        self.dialog = dialog
        super.init()
        watching = dialog.shown.watch { [weak self] in self?.follow() }
    }

    override func joined() { follow() }

    private func follow() {
        guard let surface else { return }
        let open = (surface.overlay as? DialogNode).flatMap { $0.opener === self ? $0 : nil }
        guard dialog.shown.value else {
            if open != nil { surface.closeOverlay() }
            return
        }
        guard open == nil else { return }
        // "Each appears only after the user's pointer or key": a value that turns true at another moment
        // opens nothing, and reads false again.
        guard surface.answering > 0 else {
            dialog.shown.value = false
            return Mistake.found(Words.dialogUnasked)
        }
        let node = DialogNode(dialog, opener: self, back: surface.focused)
        // In the middle of the window. It is this part's: it stays when the part that had the keyboard leaves
        // the window meanwhile.
        surface.open(node, for: self) { size, room in
            CGRect(
                x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
        }
        // The keyboard starts on the safe button.
        surface.focus(node.buttons.first)
        surface.redraw(surface.bounds)
        // "Delete 3 saved elements? dialog", then the body.
        let look = surface.look
        surface.say(Words.listed(Words.listed(look.written(dialog.title), Words.dialog), look.written(dialog.text)))
    }
}

@MainActor final class DialogNode: Node {
    /// Data, not look: how many `size.target` a dialog is wide.
    private static let targetsWide = 14.0

    private let dialog: Dialog
    /// The question it asks, as it was given.
    var title: String { dialog.title }
    private(set) weak var opener: DialogOpener?
    /// The part that had the keyboard, which has it again when the dialog closes.
    private weak var back: Node?
    /// The safe button, then the acting one.
    private(set) var buttons: [Node] = []

    init(_ dialog: Dialog, opener: DialogOpener, back: Node?) {
        self.dialog = dialog
        self.opener = opener
        self.back = back
        super.init()
        // Escape presses the safe button, and the button shows it.
        let safe = Button(dialog.safe, key: .escape) { [weak self] in self?.answer(acts: false) }.build()
        let act = Button(dialog.act, style: .main) { [weak self] in self?.answer(acts: true) }.build()
        // "Return is the main button, except where it destroys something."
        (act as? ButtonNode)?.returnPresses = !dialog.destroys
        buttons = [safe, act]
        let end = LineNode(.across, gap: .space3, align: .center)
        end.wish.width = .fill
        end.adopt([Spacer().build(), safe, act])
        let content = LineNode(.down, gap: .space4, align: .start, pad: .space6)
        content.adopt([
            TextNode(.fixed(dialog.title), size: .textTitle, lines: .wrap, bold: true),
            TextNode(.fixed(dialog.text), face: .prose, lines: .wrap), end,
        ])
        adopt([content])
    }

    override var paints: Bool { true }
    override var keepsKeys: Bool { true }
    override var isModal: Bool { true }

    private func answer(acts: Bool) {
        // Closed first: the keyboard is back where it was before the action runs.
        surface?.closeOverlay()
        if acts { dialog.action() }
    }

    override func closedAsOverlay(on surface: Surface) {
        dialog.shown.value = false
        if let back, back.surface === surface { surface.focus(back) }
        surface.redraw(surface.bounds)
    }

    // Every key is the dialog's while it is open: "tab stays inside the dialog".
    override func key(_ key: Key) -> Bool {
        guard let surface else { return true }
        if key == .escape {
            answer(acts: false)
        } else if key == .tab || key == Key.tab.holding(.shift) {
            let now = buttons.firstIndex { $0 === surface.focused } ?? 0
            surface.focus(buttons[(now + 1) % buttons.count])
        } else if key == .return || key == .keypadEnter, !dialog.destroys {
            // "Return is the main button, except where it destroys something."
            answer(acts: true)
        } else {
            _ = surface.focused?.key(key)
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
        painter.fill(whole, .raised)
        painter.outline(whole, .muted)
    }
}
