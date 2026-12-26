import CoreGraphics

/// Something the user should know, placed beside what it concerns (spec section 14; CONTROLS, "Inline
/// message").
///
/// ```swift
/// Message(.problem, "Export stopped, the disk is full.") {
///     Link("Free up space") { showDisk() }
/// }
/// ```
///
/// An outline, a mark and the kind as a word in bold, then the text, and one next step at its end: a link
/// or a button. Given a value, it follows it: while the value is empty the message is not there and takes
/// no room. It stays until its cause is gone or the user dismisses it, and never goes by itself after a
/// time. A screen reader is told when it appears.
///
/// Cost: one node and the next step. Nothing while it is not shown.
public struct Message: BuiltIn {
    /// What kind of thing a message says. The kind is shown as a mark and a word, never by colour alone.
    ///
    /// ```swift
    /// Message(.warning, "Two clips have no sound.")
    /// ```
    ///
    /// Cost: one byte.
    public enum Kind: Sendable {
        /// Something to know. Outlined in `color.line`.
        case note
        /// Something to look at before going on. Outlined in `color.warn`.
        case warning
        /// Something went wrong. Outlined in `color.bad`.
        case problem
    }

    let kind: Kind
    let text: Reading<String>
    let dismissible: Bool
    let next: [any Part]

    /// A message that says what `text` reads, and is gone while it reads nothing.
    /// - Parameters:
    ///   - dismissible: true gives it a button that takes it away until it says something else.
    ///   - next: the one next step, at its end: a link or a button.
    public init(
        _ kind: Kind, _ text: Reading<String>, dismissible: Bool = false, @Parts next: () -> [any Part] = { [] }
    ) {
        self.kind = kind
        self.text = text
        self.dismissible = dismissible
        self.next = next()
    }

    /// A message with a text that stays as it is.
    public init(_ kind: Kind, _ text: String, dismissible: Bool = false, @Parts next: () -> [any Part] = { [] }) {
        self.init(kind, Reading(text), dismissible: dismissible, next: next)
    }

    func node() -> Node { MessageNode(self) }
}

extension Message.Kind {
    var word: String {
        switch self {
        case .note: Words.note
        case .warning: Words.check
        case .problem: Words.problem
        }
    }

    /// The kind and the message as a screen reader says them: "problem: export stopped, the disk is full."
    func said(_ message: String) -> String {
        switch self {
        case .note: Words.note(message)
        case .warning: Words.check(message)
        case .problem: Words.problem(message)
        }
    }

    var mark: Icon.Name {
        switch self {
        case .note: .noteMark
        case .warning: .warningMark
        case .problem: .problemMark
        }
    }

    /// The colour of the outline, and of the mark and the word, which must be read on the window's ground.
    var colors: (outline: Token<Color>, ink: Token<Color>) {
        switch self {
        case .note: (.line, .ink)
        case .warning: (.warn, .warn)
        case .problem: (.bad, .bad)
        }
    }
}

@MainActor final class MessageNode: Node {
    private let message: Message
    private var lines: ProblemLines
    private var watching: Watch?
    /// The text the user took away. It is not shown again until the message says something else.
    private var dismissed: String?
    /// The room the next step takes at the end, with the gap before it.
    private var tail = 0.0

    var kindShown: String { lines.word.shown }

    init(_ message: Message) {
        self.message = message
        let colors = message.kind.colors
        lines = ProblemLines(kind: message.kind.word, mark: message.kind.mark, outline: colors.outline, ink: colors.ink)
        super.init()
        watching = message.text.watch { [weak self] in self?.textChanged() }
        settle()
    }

    private var text: String { message.text.value }
    private var isShown: Bool { !text.isEmpty && text != dismissed }
    private var spoken: String { message.kind.said(surface?.look.written(text) ?? text) }

    /// Holds the next step and the button that dismisses while the message shows, and nothing otherwise: a
    /// message that is not there does no work.
    private func settle() {
        guard isShown else {
            releaseFocus()
            return hold([])
        }
        guard children.isEmpty else { return }
        var parts = message.next
        if message.dismissible {
            parts.append(Button(Words.dismiss, style: .bare, icon: .close) { [weak self] in self?.dismiss() })
        }
        guard !parts.isEmpty else { return }
        let end = LineNode(.across, gap: .space3, align: .center)
        end.adopt(parts.build())
        hold([end])
    }

    // "Announced when it appears."
    private func textChanged() {
        if text != dismissed { dismissed = nil }
        if isShown { surface?.say(spoken) }
        show()
    }

    private func dismiss() {
        dismissed = text
        show()
    }

    private func show() {
        settle()
        resized()
        changed()
    }

    override var paints: Bool { true }
    override var mirrorsInside: Bool { true }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }
    // It is as tall as the lines its width makes of the text.
    override var wrapsItself: Bool { true }

    override func ask(_ pass: LayoutPass) -> Request {
        guard isShown, let look = surface?.look else { return Request() }
        let theme = pass.theme
        let offered = pass.room
        pass.turnsOnRoom = true
        let end = children.first.map { $0.measure(pass).wanted } ?? .zero
        tail = end.width > 0 ? end.width + theme[.space4] : 0
        let least = ControlNode.targetsWide * theme[.sizeTarget] + tail
        // Measured on a copy: the lines that are drawn are those of the width the part is given.
        var measured = lines
        measured.lay(
            text, width: pass.placed(offered.isFinite ? max(offered, least) : least), tail: tail, theme, look)
        let tall = max(measured.height(theme), end.height + 2 * theme[.space2])
        return Request(least: CGSize(width: least, height: tall), wanted: CGSize(width: least, height: tall))
    }

    override func arrange(_ pass: LayoutPass) {
        guard isShown else { return }
        lines.lay(text, width: frame.width, tail: tail, pass.theme, surface?.look)
        guard let end = children.first else { return }
        let size = end.request.wanted
        let box = CGRect(
            x: frame.width - pass.theme[.space4] - size.width, y: (frame.height - size.height) / 2,
            width: size.width, height: size.height)
        end.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
    }

    override func draw(_ painter: Painter) {
        if isShown { lines.draw(painter, bottom: frame.height, tall: frame.height) }
    }

    override var items: [Item] {
        isShown ? [Item(.text, name: spoken, box: CGRect(origin: .zero, size: frame.size))] : []
    }
}
