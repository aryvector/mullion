import Foundation

/// Several lines of text that the user types (CONTROLS, "Text area").
///
/// ```swift
/// let notes = Value("")
/// TextArea("Notes", text: notes, placeholder: "Say what changed", lines: 3...8)
/// ```
///
/// A text field with several lines. While it has the keyboard its box holds the system's own text view, which
/// wraps and scrolls; at rest Mullion draws its lines, its selection and how far it is scrolled. The box is as
/// tall as its text, from the least to the most lines it was given; beyond that the text scrolls.
/// Return makes a new line; command-return takes the text. Escape puts back the text the area had when it got
/// the focus. A screen reader says the label, "text area" and the text.
///
/// For a text that is written to be read, such as a script, take the prose face, and give single paragraphs a look of their
/// own:
///
/// ```swift
/// TextArea("Script", text: script, face: .prose, spelling: true) { paragraph in
///     paragraph.hasPrefix("#") ? TextArea.Paragraph(bold: true) : TextArea.Paragraph()
/// }
/// ```
///
/// Cost: one node and its text. The window has one text view for all its areas, lent to the one that has the
/// keyboard. Only the lines that show are laid out and drawn, however long the text is. With `paragraphs`, every
/// paragraph is asked once as the area gets the keyboard, and then only the one that is typed in.
public struct TextArea: BuiltIn {
    /// How one paragraph of a text area looks.
    ///
    /// ```swift
    /// TextArea.Paragraph(rank: .muted)
    /// ```
    ///
    /// Cost: two bytes.
    public struct Paragraph: Equatable, Sendable {
        let rank: Rank
        let bold: Bool

        /// A paragraph of this rank, bold or not.
        public init(rank: Rank = .ink, bold: Bool = false) { (self.rank, self.bold) = (rank, bold) }
    }

    let label: String
    /// False where `labelled()` draws the label beside the area.
    var showsLabel = true
    let text: Value<String>
    let placeholder: String
    let lines: ClosedRange<Int>
    let commit: TextField.Commit
    let enabled: Reading<Bool>?
    let check: (@MainActor (String) -> String?)?
    let face: Text.Face
    let spelling: Bool
    let paragraphs: (@MainActor (String) -> Paragraph)?

    /// An area that reads and writes `text`.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown over the area and spoken as its name.
    ///   - placeholder: shown in the empty area.
    ///   - lines: how many lines the box shows at least and at most.
    ///   - commit: after every key, or on command-return and on leaving the area.
    ///   - enabled: while it reads false the area is off.
    ///   - check: what is wrong with the text and how to fix it, or nil when nothing is.
    ///   - face: `.prose` for a text that is written to be read, in `text.prose`.
    ///   - spelling: true has the system mark the words its spelling checker does not know, while the area has the keyboard.
    ///     The marks stay when the keyboard leaves. A right-click on such a word offers others.
    ///   - paragraphs: how a paragraph looks, asked with its text: no more than its first 1,000 characters, without the line
    ///     break. Keep it cheap, and let the text alone decide.
    public init(
        _ label: String, text: Value<String>, placeholder: String = "", lines: ClosedRange<Int> = 3...8,
        commit: TextField.Commit = .everyKey, when enabled: Reading<Bool>? = nil,
        check: (@MainActor (String) -> String?)? = nil, face: Text.Face = .mono, spelling: Bool = false,
        paragraphs: (@MainActor (String) -> Paragraph)? = nil
    ) {
        self.label = label
        self.text = text
        self.placeholder = placeholder
        self.lines = lines
        self.commit = commit
        self.enabled = enabled
        self.check = check
        self.face = face
        self.spelling = spelling
        self.paragraphs = paragraphs
    }

    func node() -> Node { TextAreaNode(self) }
}

@MainActor final class TextAreaNode: EntryNode {
    override var keepsTextOfFocus: Bool { true }
    override var hasLines: Bool { true }

    /// Data, not look: the most letters of one paragraph that are measured to count its lines. A longer
    /// paragraph is taken to fill the box, which it does.
    private static let mostMeasured = 4096

    private let area: TextArea
    override var showsLabel: Bool { area.showsLabel }
    override var face: Text.Face { area.face }
    var spelling: Bool { area.spelling }
    var paragraphs: (@MainActor (String) -> TextArea.Paragraph)? { area.paragraphs }
    /// What the area shows while another part has the keyboard.
    private(set) var shown: AreaText
    /// The steps of its typing, kept while another part has the keyboard. Made when it is first typed in.
    private var steps: UndoManager?
    /// The lines the box was last laid out for, and the width its text had then.
    private var laid = (rows: 0, width: 0.0)
    /// The box the text stands in, counted from the node's corner.
    private var inner = CGRect.zero

    init(_ area: TextArea) {
        self.area = area
        shown = AreaText(area.text.value)
        super.init(label: area.label, placeholder: area.placeholder, mixed: nil, when: area.enabled)
        follow(area.text)
    }

    /// The system's text view, while this area has it.
    private var lent: FieldEditor? { surface?.editing === self ? surface?.editor : nil }

    override func startTyping(on surface: Surface) {
        let steps = steps ?? UndoManager()
        self.steps = steps
        surface.lend(
            areaTo: self, named: surface.look.written(area.label), shown, steps: steps,
            in: inner.offsetBy(dx: frame.minX, dy: frame.minY)
        ) { [weak self] in
            self?.typed($0)
        }
    }

    /// The text view goes to another part: the area keeps what it showed.
    func handedBack(_ view: FieldEditor) {
        guard let rows = rows() else { return }
        let text = view.text
        // The value holds the same text most of the time: then the two share one copy.
        shown.take(view, text: text == area.text.value ? area.text.value : text, rows)
        changed()
    }

    override func rest(_ text: String) {
        shown.text = text
        shown.showStart()
        // As in the text view: a text put by code is no step of the typing.
        steps?.removeAllActions()
    }

    override func place(area box: CGRect, showing view: CGRect) {
        // A box of another size breaks the lines elsewhere: at rest the area shows its text from the start.
        if box.size != inner.size, lent == nil { shown.showStart() }
        inner = box
        guard let lent else { return }
        surface?.place(area: lent, in: box.offsetBy(dx: frame.minX, dy: frame.minY), showing: view, isOff: isOff)
    }

    override func drawLines(_ painter: Painter, placeholder: (CGRect) -> Void) {
        guard let surface, let rows = rows() else { return }
        let ink: Token<Color> = isOff ? .off : .ink
        guard let lent else {
            if shown.text.isEmpty { placeholder(inner) }
            return shown.draw(painter, in: inner, rows, ink)
        }
        // Asked of the text's length: reading the text itself copies all of it.
        if lent.textStorage?.length == 0 { placeholder(inner) }
        // On screen the text view shows the text: under a menu, and in a picture, the painter does.
        guard surface.isPictured || lent.host?.isHidden == true else { return }
        var now = AreaText("")
        now.take(lent, text: lent.string, rows)
        now.draw(painter, in: inner, rows, ink)
    }

    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        if let lent { return lent.scroll(by: -distance.height) }
        guard let rows = rows(), shown.scroll(by: -distance.height, tall: inner.height, rows) else { return false }
        changed()
        return true
    }

    /// How the text breaks into rows in the box, in the theme worn now.
    private func rows() -> AreaRows? {
        guard let surface else { return nil }
        let (theme, lines) = (surface.look.theme, surface.areaLines(face))
        return AreaRows(
            fonts: surface.look.fonts, family: theme[face.family], size: theme[face.size], width: inner.width,
            pitch: lines.pitch, lift: lines.lift, face: face, looks: paragraphs)
    }

    override func valueText() -> String { area.text.value }
    override var restingValue: String { shown.text }
    override func problem(in typed: String) -> String? { area.check?(typed) }

    override func take(_ typed: String, done: Bool) {
        // The box follows the number of lines: counted here, or where a new value is heard of, never twice.
        if done || area.commit == .everyKey {
            area.text.value = typed
        } else if rows(of: typed, width: laid.width) != laid.rows {
            resized()
        }
    }

    override func valueChanged() {
        super.valueChanged()
        // The value holds what the view holds here, and reading the view's text would copy all of it again.
        if rows(of: valueText(), width: laid.width) != laid.rows { resized() }
    }

    override func key(_ key: Key) -> Bool {
        guard !isOff, let lent else { return false }
        switch key {
        case .return, .keypadEnter:
            // Return is a key that writes here: no main button is pressed (CONTROLS, "Main button").
            lent.insertNewline(nil)
            return true
        case Key.return.holding(.command):
            commit()
            return true
        default: return super.key(key)
        }
    }

    /// How many lines the text makes at this width, counted no further than the most the box shows.
    private func rows(of text: String, width: Double) -> Int {
        guard let look = surface?.look, width > 0 else { return area.lines.lowerBound }
        let (least, most) = (max(area.lines.lowerBound, 1), max(area.lines.upperBound, 1))
        let theme = look.theme
        let paragraphs = text.split(separator: "\n", maxSplits: most, omittingEmptySubsequences: false)
        // Each makes a line at the least: a text with that many is not measured at all.
        if paragraphs.count >= most { return most }
        var count = 0
        for paragraph in paragraphs {
            guard paragraph.count <= Self.mostMeasured else { return most }
            count +=
                look.fonts.rows(
                    of: String(paragraph), family: theme[face.family], size: theme[face.size],
                    bold: area.paragraphs?(String(paragraph.prefix(AreaRows.mostAsked))).bold == true,
                    evenDigits: face.isData, width: width
                ).count
            if count >= most { return most }
        }
        return min(max(count, least), most)
    }

    override func boxTall(_ theme: Theme, width: Double) -> Double {
        guard let surface else { return theme[.sizeControl] }
        let inner = max(width - theme[.space3] - theme[.space3], 0)
        laid = (rows(of: lent?.string ?? shown.text, width: inner), inner)
        return Double(laid.rows) * surface.areaLines(face).pitch + theme[.space2] + theme[.space2]
    }
}
