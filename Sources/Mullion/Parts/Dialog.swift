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
    let question: Question
    private let absent: AbsentDialog

    /// A dialog that runs `action` when the user chooses the acting button.
    public init(
        _ title: String, body: String, safe: String, act: String, destroys: Bool = false, shown: Value<Bool>,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        question = Question(
            title: title, text: body, safe: safe, act: act, destroys: destroys, shown: shown, action: action)
        absent = AbsentDialog(question)
    }

    func node() -> Node {
        let node = DialogOpener(question)
        absent.opener = node
        return node
    }
}

/// What a dialog asks, and what its answers do.
@MainActor struct Question {
    let title: String
    let text: String
    let safe: String
    let act: String
    let destroys: Bool
    let shown: Value<Bool>
    let action: @MainActor @Sendable () -> Void

    /// The node that asks it now, in whichever window.
    var asked: DialogNode? { DialogNode.latest.flatMap { $0.question.shown === shown && $0.surface != nil ? $0 : nil } }

    /// Opens it over the window. It is the owner's: it goes with that part, and stays when the part that had the keyboard
    /// leaves the window meanwhile.
    func open(on surface: Surface, for owner: Node) {
        let node = DialogNode(self, back: surface.focused)
        // In the middle of the window.
        surface.open(node, for: owner) { size, room in
            CGRect(
                x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
        }
        // The keyboard starts on the safe button.
        surface.focus(node.buttons.first)
        surface.redraw(surface.bounds)
        // "Delete 3 saved elements? dialog", then the body.
        let look = surface.look
        surface.say(Words.listed(Words.listed(look.written(title), Words.dialog), look.written(text)))
    }

    func close() { if let asked { asked.surface?.closeOverlay() } }

    /// "Each appears only after the user's pointer or key": a value that turns true at another moment opens nothing, and
    /// reads false again.
    func refuse() {
        shown.value = false
        Mistake.found(Words.dialogUnasked)
    }
}

/// Where a dialog stands among the parts: it opens the dialog over the window when its value says so.
@MainActor final class DialogOpener: Node {
    private let question: Question
    private var watching: Watch?

    init(_ question: Question) {
        self.question = question
        super.init()
        watching = question.shown.watch { [weak self] in self?.follow() }
    }

    override func joined() { follow() }

    private func follow() {
        guard let surface else { return }
        guard question.shown.value else { return question.close() }
        guard question.asked == nil else { return }
        guard surface.answering > 0 else { return question.refuse() }
        question.open(on: surface, for: self)
    }
}

/// Asks for a dialog whose place is in no window: in a panel that is folded, hidden or behind another tab, or in a workspace
/// that does not show. It opens over the window whose key or press asked.
@MainActor private final class AbsentDialog {
    weak var opener: DialogOpener?
    private let question: Question
    private var watching: Watch?

    init(_ question: Question) {
        self.question = question
        watching = question.shown.watch { [weak self] in self?.follow() }
    }

    private func follow() {
        guard opener?.surface == nil else { return }
        guard question.shown.value else { return question.close() }
        guard Surface.answeringAnywhere > 0, let surface = Surface.answeredLast else { return question.refuse() }
        // The app may have written the same dialog in another place too, which is then the one that opens.
        surface.onceInputIsOver { [weak self, weak surface] in
            guard let self, let surface, let root = surface.root, opener?.surface == nil else { return }
            guard question.shown.value, question.asked == nil else { return }
            surface.answer { question.open(on: surface, for: root) }
        }
    }
}

@MainActor final class DialogNode: Node {
    /// Data, not look: how many `size.target` a dialog is wide.
    private static let targetsWide = 14.0

    /// The one that opened last: a press or a key opens one at most.
    private(set) static weak var latest: DialogNode?

    let question: Question
    /// What it asks, as it was given.
    var title: String { question.title }
    /// The part that had the keyboard, which has it again when the dialog closes.
    private weak var back: Node?
    /// The safe button, then the acting one.
    private(set) var buttons: [Node] = []

    init(_ question: Question, back: Node?) {
        self.question = question
        self.back = back
        super.init()
        Self.latest = self
        // Escape presses the safe button, and the button shows it.
        let safe = Button(question.safe, key: .escape) { [weak self] in self?.answer(acts: false) }.build()
        let act = Button(question.act, style: .main) { [weak self] in self?.answer(acts: true) }.build()
        // "Return is the main button, except where it destroys something."
        (act as? ButtonNode)?.returnPresses = !question.destroys
        buttons = [safe, act]
        let end = LineNode(.across, gap: .space3, align: .center)
        end.wish.width = .fill
        end.adopt([Spacer().build(), safe, act])
        let content = LineNode(.down, gap: .space4, align: .start, pad: .space6)
        content.adopt([
            TextNode(.fixed(question.title), size: .textTitle, lines: .wrap, bold: true),
            TextNode(.fixed(question.text), face: .prose, lines: .wrap), end,
        ])
        adopt([content])
    }

    override var paints: Bool { true }
    override var keepsKeys: Bool { true }
    override var isModal: Bool { true }

    private func answer(acts: Bool) {
        // Closed first: the keyboard is back where it was before the action runs.
        surface?.closeOverlay()
        if acts { question.action() }
    }

    override func closedAsOverlay(on surface: Surface) {
        question.shown.value = false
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
        } else if key == .return || key == .keypadEnter, !question.destroys {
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
        painter.fill(whole, .raised, rounded: true)
        painter.outline(whole, .muted, rounded: true)
    }
}
