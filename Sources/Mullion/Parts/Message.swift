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
/// or a button. Where the text would need one more line beside it, the next step stands under the text. Given a
/// value, it follows it: while the value is empty the message is not there and takes no room. It stays until its
/// cause is gone or the user dismisses it, and never goes by itself after a time. A screen reader is told when it
/// appears.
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
    ///   - next: the one next step, at its end or under its text: a link or a button.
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
    /// The next step, and the button that dismisses. Nil without one, and while the message does not show.
    private var step: Node?
    private var closer: Node?
    /// The room under the words that the next step stands in. 0 while it stands at their end.
    private var under = 0.0
    /// True while the button that dismisses stands there too.
    private var closesUnder = false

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
            (step, closer) = (nil, nil)
            return hold([])
        }
        guard children.isEmpty else { return }
        if !message.next.isEmpty {
            let row = LineNode(.across, gap: .space3, align: .center)
            row.adopt(message.next.build())
            step = row
        }
        if message.dismissible {
            closer = Button(Words.dismiss, style: .bare, icon: .close) { [weak self] in self?.dismiss() }.node()
        }
        hold([step, closer].compactMap { $0 })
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

    override var isAbsent: Bool { !isShown }
    override var paints: Bool { true }
    override var mirrorsInside: Bool { true }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }
    // It is as tall as the lines its width makes of the text.
    override var wrapsItself: Bool { true }

    private func size(_ part: Node?) -> CGSize { part?.request.wanted ?? .zero }

    /// The words as a message broke them, and the room under them for the next step and the button that dismisses.
    private typealias Laid = (lines: ProblemLines, under: Double, closes: Bool)

    /// How a message this wide is laid out: with the next step and the button that dismisses at the end of the words, or
    /// under them where that is less tall or the words have no room beside them. Where the two have no room beside each
    /// other either, the button stays at the end.
    private func laid(_ width: Double, _ theme: Theme) -> Laid {
        let (step, closer) = (size(step), size(closer))
        func words(besides tail: Double) -> ProblemLines {
            var words = lines
            words.lay(text, width: width, tail: tail > 0 ? tail + theme[.space4] : 0, theme, surface?.look)
            return words
        }
        let whole = words(besides: 0)
        let ends = step.width + closer.width + (step.width > 0 && closer.width > 0 ? theme[.space3] : 0)
        let beside: Laid = (words(besides: ends), 0, false)
        guard beside.lines.rows.count > whole.rows.count else { return beside }
        let below: Laid =
            lines.start(theme) + ends + theme[.space4] <= width
            ? (whole, max(step.height, closer.height), closer.width > 0)
            : (words(besides: closer.width), step.height, false)
        // Beside them no word is cut in two that is whole across the message.
        func parted(_ lines: ProblemLines) -> [Substring] { lines.rows.flatMap { $0.split(separator: " ") } }
        let hasRoom = parted(beside.lines) == parted(whole)
        return hasRoom && tall(beside, theme) <= tall(below, theme) ? beside : below
    }

    private func tall(_ laid: Laid, _ theme: Theme) -> Double {
        let ends = max(laid.under > 0 ? 0 : size(step).height, laid.closes ? 0 : size(closer).height)
        return max(laid.lines.height(theme), ends + 2 * theme[.space2]) + laid.under
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard isShown, surface != nil else { return Request() }
        let theme = pass.theme
        let offered = pass.room
        pass.turnsOnRoom = true
        for child in children { _ = child.measure(pass) }
        let (step, closer) = (size(step), size(closer))
        let least = max(
            ControlNode.targetsWide * theme[.sizeTarget] + (closer.width > 0 ? closer.width + theme[.space4] : 0),
            step.width > 0 ? lines.start(theme) + step.width + theme[.space4] : 0)
        // Measured on a copy: the lines that are drawn are those of the width the part is given.
        let tall = tall(laid(pass.placed(offered.isFinite ? max(offered, least) : least), theme), theme)
        return Request(least: CGSize(width: least, height: tall), wanted: CGSize(width: least, height: tall))
    }

    override func arrange(_ pass: LayoutPass) {
        guard isShown else { return }
        let theme = pass.theme
        (lines, under, closesUnder) = laid(frame.width, theme)
        // The outline keeps the room under the next step that it has under the words.
        let below = frame.height - theme[.space3] - under...frame.height - theme[.space3]
        var end = frame.width - theme[.space4]
        func place(_ part: Node, from start: Double, in room: ClosedRange<Double>) {
            let size = size(part)
            let middle = (room.lowerBound + room.upperBound - size.height) / 2
            let box = CGRect(x: start, y: middle, width: min(size.width, end - start), height: size.height)
            part.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
        }
        if let closer {
            place(closer, from: end - size(closer).width, in: closesUnder ? below : 0...frame.height - under)
            end -= size(closer).width + theme[.space3]
        }
        guard let step else { return }
        if under > 0 {
            if !closesUnder { end = frame.width - theme[.space4] }
            place(step, from: lines.start(theme), in: below)
        } else {
            place(step, from: end - size(step).width, in: 0...frame.height)
        }
    }

    override func draw(_ painter: Painter) {
        if isShown { lines.draw(painter, bottom: frame.height, tall: frame.height, under: under) }
    }

    override var items: [Item] {
        isShown ? [Item(.text, name: spoken, box: CGRect(origin: .zero, size: frame.size))] : []
    }
}
