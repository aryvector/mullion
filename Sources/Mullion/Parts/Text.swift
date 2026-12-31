import AppKit

/// How much a text or an icon stands out (CONTROLS, "Text").
///
/// ```swift
/// Text("saved a moment ago", rank: .muted)
/// ```
///
/// Cost: one byte.
public enum Rank: Sendable {
    /// The colour of plain text, `color.ink`.
    case ink
    /// Quieter, for what explains or counts: `color.muted`.
    case muted
    /// The accent colour, `color.accent`.
    case accent
    /// The colour of a warning, `color.warn`. Always with words that say what is wrong, never colour alone.
    case warning
    /// The colour of a problem, `color.bad`. With words, as a warning.
    case problem

    var color: Token<Color> {
        switch self {
        case .ink: .ink
        case .muted: .muted
        case .accent: .accent
        case .warning: .warn
        case .problem: .bad
        }
    }
}

/// Words the user reads but does not change (CONTROLS, "Text", and spec section 10).
///
/// ```swift
/// let saved = Value("not saved yet")
///
/// Column {
///     Text("Your name")
///     Text(saved, rank: .muted)
///     Text("A longer note that is meant to be read.", face: .prose, lines: .wrap)
///     Text("/Users/you/Movies/clip.mov", cut: .middle, verbatim: true)
///     Text("ProRes 422 LT, 2560 × 1440", verbatim: true, selectable: true)
/// }
/// ```
///
/// The text is its own key in the app's strings table, and is shown in the case the theme asks for. A screen
/// reader is given it as written. `verbatim: true` is for text the user typed or opened: it is never looked up
/// and never re-cased. A text in a row of a list, tree or table is verbatim unless it is given `verbatim: false`.
/// `selectable: true` makes it a stop of the tab key: a press or the tab key selects the
/// whole text, ⌘C or the Edit menu's "Copy" copies it as written, and escape lets go of it.
///
/// Cost: one node, and its lines laid out once and kept until the text, the face or the width changes.
public struct Text: BuiltIn {
    /// Which of the theme's two faces a text is set in (spec section 10, "Two faces").
    ///
    /// ```swift
    /// Text("This cannot be undone.", face: .prose)
    /// ```
    ///
    /// Cost: one byte.
    public enum Face: Sendable {
        /// `font.mono`: controls, labels and data.
        case mono
        /// `font.prose` at `text.prose`, shown as written: a paragraph meant to be read.
        case prose

        var family: Token<String> { self == .prose ? .fontProse : .fontMono }
        /// The size a text of this face has where none is asked for.
        var size: Token<Double> { self == .prose ? .textProse : .textBody }
        /// True for every face but the one a paragraph is read in: data has digits of one width.
        var isData: Bool { self != .prose }
    }

    /// What a text does when it is wider than its room.
    ///
    /// ```swift
    /// Text("A paragraph that goes on for a while.", lines: .wrap)
    /// ```
    ///
    /// Cost: one byte.
    public enum Lines: Sendable {
        /// One line, cut with "…" where it does not fit.
        case one
        /// As many lines as the width on offer asks for.
        case wrap
    }

    /// Where a line that does not fit is cut.
    ///
    /// ```swift
    /// Text(path, cut: .middle, verbatim: true)
    /// ```
    ///
    /// Cost: one byte.
    public enum Cut: Sendable {
        /// At the end.
        case end
        /// In the middle, so that both ends show: for a file path.
        case middle
    }

    let make: @MainActor () -> TextNode

    /// A fixed text.
    /// - Parameters:
    ///   - size: a `text` token; left out, it is `text.body`, or `text.prose` in the prose face.
    ///   - bold: for the one word or name of a line that counts most. The title of a section is a `Heading`.
    ///   - verbatim: true shows the text as given: not looked up in the strings table, not re-cased. Left
    ///     out, it is true in a row of a list, tree or table, which shows a value, and false elsewhere.
    ///   - selectable: true lets the user select the text and copy it.
    public init(
        _ text: String, rank: Rank = .ink, size: Token<Double>? = nil, face: Face = .mono, bold: Bool = false,
        lines: Lines = .one, cut: Cut = .end, verbatim: Bool? = nil, selectable: Bool = false
    ) {
        make = {
            TextNode(
                .fixed(text), rank: rank, size: size, face: face, lines: lines, cut: cut, verbatim: verbatim,
                selectable: selectable, bold: bold)
        }
    }

    /// A text that follows a value: when the value changes, this text is drawn again and nothing else.
    public init(
        _ text: Reading<String>, rank: Rank = .ink, size: Token<Double>? = nil, face: Face = .mono,
        bold: Bool = false, lines: Lines = .one, cut: Cut = .end, verbatim: Bool? = nil, selectable: Bool = false
    ) {
        make = {
            TextNode(
                .value(text), rank: rank, size: size, face: face, lines: lines, cut: cut, verbatim: verbatim,
                selectable: selectable, bold: bold)
        }
    }

    /// A text that is in the user's language already, such as the name of a command: it is not looked up
    /// again, and it is shown in the theme's case.
    init(written text: String, rank: Rank = .ink) {
        make = {
            let node = TextNode(.fixed(text), rank: rank)
            node.isWritten = true
            return node
        }
    }

    /// A key as its signs, such as ⌘K, that the screen reader says in words, such as "command K".
    init(key: Key?) {
        make = {
            let node = TextNode(.fixed(key?.signs ?? ""), verbatim: true)
            node.spokenAs = key?.spoken ?? ""
            return node
        }
    }

    func node() -> Node { make() }
}

extension Theme {
    /// One of the theme's two faces, in the size of a `text` token: for text that a view of the app's own draws
    /// (`Hosted`). It is the face Mullion draws with, also where it is not installed on this Mac.
    ///
    /// ```swift
    /// script.font = theme.font(.textProse, face: .prose)
    /// ```
    ///
    /// Cost: a copy of a face that is held already.
    @MainActor public func font(
        _ size: Token<Double> = .textBody, face: Text.Face = .mono, bold: Bool = false
    ) -> NSFont {
        FontBook(isMedium: scheme == .dark).face(
            family: self[face.family], size: self[size], bold: bold, evenDigits: face.isData) as NSFont
    }

    /// How wide the painter will draw a text, for a part of the app's own that is as wide as its words
    /// (`CustomPart.size`).
    ///
    /// ```swift
    /// func size(in room: CGSize, _ theme: Theme) -> CGSize {
    ///     CGSize(width: theme.width(of: count.value), height: theme[.sizeRow])
    /// }
    /// ```
    ///
    /// Cost: the line is laid out each time. While it draws, a part asks its painter, which keeps it.
    @MainActor public func width(
        of text: String, size: Token<Double> = .textBody, face: Text.Face = .mono, bold: Bool = false
    ) -> Double {
        FontBook().width(
            of: text, family: self[face.family], size: self[size], bold: bold, evenDigits: face.isData, kept: false)
    }
}

/// The title of a section inside a window or a panel (CONTROLS, "Heading").
///
/// ```swift
/// Column {
///     Heading("Say hello")
///     Heading("Details", level: 2)
/// }
/// ```
///
/// Drawn bold in `text.title`, with the theme's `text.heading.prefix` in the accent colour in front. The prefix
/// is decoration: it is not spoken and not part of the text. `prefix: false` is for the title of a box, such as a form of
/// its own: without the prefix, in `text.body`, as a panel's title is. A screen reader says "heading", its level and the
/// text, and its user can jump from heading to heading.
///
/// Cost: one node and two laid-out lines, the prefix and the text.
public struct Heading: BuiltIn {
    let text: String
    let level: Int
    let prefix: Bool

    /// A heading of level 1, or 2 for a part of a section. Another level is taken as the nearer of the two.
    public init(_ text: String, level: Int = 1, prefix: Bool = true) {
        self.text = text
        self.level = min(max(level, 1), 2)
        self.prefix = prefix
    }

    func node() -> Node {
        TextNode(.fixed(text), size: prefix ? .textTitle : .textBody, bold: true, heading: level, prefix: prefix)
    }
}

/// One text on a surface: its words, how they are shown, and the lines they were laid out in.
@MainActor class TextNode: Node {
    /// Its lines start at the far edge in a right-to-left window (spec section 10).
    override var mirrorsInside: Bool { true }

    enum Source {
        case fixed(String)
        case value(Reading<String>)
    }

    private let source: Source
    private let rank: Rank
    let size: Token<Double>
    let face: Text.Face
    private let lines: Text.Lines
    private let cut: Text.Cut
    /// Nil for a text that is verbatim in a row of a list, tree or table and nowhere else.
    private let verbatim: Bool?
    /// True for a text the user can select and copy: the whole of it, while it has the focus.
    // shortcut: no part of a text is selected by a drag or a double click, only all of it; when an app needs
    // that, the text is shown through the system's text view the way a field is.
    private let selectable: Bool
    let bold: Bool
    /// The level of a heading. Nil for plain text.
    let heading: Int?
    private let hasPrefix: Bool
    /// False for a text that something else already says, such as a window's title in its bar.
    var isSpoken = true
    /// What a screen reader says in place of the text, for signs that are not words: a key.
    var spokenAs: String?
    /// True for a text whose lines each stand in the middle of it.
    var isCentred = false
    /// True for a text that is in the user's language already: the strings table is not asked again.
    var isWritten = false
    /// While it reads false the text is drawn in `color.off`: the name `labelled()` draws for a part that is off.
    var enabled: Reading<Bool>? {
        didSet { offWatch = enabled?.watch { [weak self] in self?.changed() } }
    }
    private var offWatch: Watch?
    /// How wide it is as a name of a form, whatever its text: the names are all as wide as the widest. Nil for any other.
    var nameWide: Double?
    /// What it was placed as last: a name is drawn muted.
    private var wasName = false
    /// Held so that the watching ends when this node is freed.
    private var watching: Watch?

    /// The text as it is spoken: as written, after the strings table.
    private(set) var written = ""
    /// The lines as they are drawn: in the theme's case, wrapped or cut to the width.
    private(set) var rows: [String] = []
    /// What `rows` were laid out for. They are kept until one of these changes (spec section 15).
    private var laidFor: Laid?

    private struct Laid: Equatable {
        var shown: String
        var family: String
        var points: Double
        var width: Double
    }

    init(
        _ source: Source, rank: Rank = .ink, size: Token<Double>? = nil, face: Text.Face = .mono,
        lines: Text.Lines = .one, cut: Text.Cut = .end, verbatim: Bool? = false, selectable: Bool = false,
        bold: Bool = false, heading: Int? = nil, prefix: Bool = true
    ) {
        self.source = source
        self.rank = rank
        self.size = size ?? face.size
        self.face = face
        self.lines = lines
        self.cut = cut
        self.verbatim = verbatim
        self.selectable = selectable
        self.bold = bold
        self.heading = heading
        hasPrefix = heading != nil && prefix
        super.init()
        if case .value(let reading) = source {
            watching = reading.watch { [weak self] in self?.follow() }
        }
    }

    /// The value changed. A line that asks for the width the old one asked for is set where it is and drawn
    /// again alone; any other text has the tree laid out again.
    private func follow() {
        changed()
        // "Status line messages … are announced to the screen reader without stealing focus" (SPEC 14).
        if isSpoken, let look = surface?.look, isInStatusLine {
            _ = shown(in: look.theme, look)
            surface?.say(spokenAs ?? written, now: false)
        }
        guard lines == .one, let look = surface?.look, let old = laidFor else { return resized() }
        let theme = look.theme
        let new = shown(in: theme, look)
        guard width(new, theme, look) == width(old.shown, theme, look) else { return resized() }
        // No measure follows: this is the text the next placing lays out, and the one its tooltip is held against.
        asked.shown = new
        lay(new, in: theme, look, width: old.width)
    }

    override var paints: Bool { true }
    override var wrapsItself: Bool { lines == .wrap }

    // A text that can be selected is selected while it has the focus.
    override var takesFocus: Bool { selectable }
    override var takesPointer: Bool { selectable }
    override var pointer: Pointer { selectable ? .text : .arrow }
    override var copied: String? { selectable ? written : nil }
    override func focusChanged() { changed() }

    override func key(_ key: Key) -> Bool {
        switch key {
        case .command("c"): surface?.copy(nil)
        case .escape: surface?.focus(nil)
        default: return false
        }
        return true
    }

    /// The value it follows.
    var follows: Reading<String>? { if case .value(let reading) = source { reading } else { nil } }

    /// What it says now, before a layout too.
    var words: String {
        if let look = surface?.look { _ = shown(in: look.theme, look) }
        return spokenAs ?? written
    }

    /// How wide its widest line is as it is drawn.
    var wide: Double? {
        surface.map { surface in rows.map { width($0, surface.look.theme, surface.look) }.max() ?? 0 }
    }

    /// The text as the last layout showed it, and the width of what stands before it in a heading.
    private var asked = (shown: "", before: 0.0)

    /// The text as it is shown in this theme. The prose face and a verbatim text are shown as written.
    private func shown(in theme: Theme, _ look: Look) -> String {
        let given: String
        switch source {
        case .fixed(let text): given = text
        case .value(let reading): given = reading.value
        }
        let verbatim = self.verbatim ?? isInRow
        written = verbatim || isWritten ? given : look.written(given)
        return verbatim || face == .prose ? written : look.shown(written)
    }

    /// True inside a window's status line: the bar with its divider along its top.
    private var isInStatusLine: Bool {
        sequence(first: self, next: \.parent).contains { ($0 as? LineNode)?.edge == .top }
    }

    /// True inside a row of a list, tree or table.
    private var isInRow: Bool { parent.map { sequence(first: $0, next: \.parent).contains { $0 is RowNode } } ?? false }

    /// What stands in front, with the space after it. A theme that sets no mark has no space for one either.
    private func prefix(in theme: Theme) -> String {
        let mark = theme[.headingPrefix]
        return hasPrefix && !mark.isEmpty ? mark + " " : ""
    }

    /// How wide that text is in this node's face. `kept: false` is for a text that is only tried.
    /// A row is bold while it is selected, so a text in one has the room for both: nothing is cut or moves then.
    private func width(_ text: String, _ theme: Theme, _ look: Look, kept: Bool = true) -> Double {
        let (family, points) = (theme[face.family], theme[size])
        func wide(_ bold: Bool, kept: Bool) -> Double {
            look.fonts.width(of: text, family: family, size: points, bold: bold, evenDigits: face.isData, kept: kept)
        }
        let own = wide(bold, kept: kept)
        guard !bold, !look.fonts.boldIsAsWide(family: family, size: points, evenDigits: face.isData), isInRow
        else { return own }
        return max(own, wide(true, kept: false))
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        // Worked out once for a layout: placing and drawing read them.
        asked = (shown(in: theme, look), width(prefix(in: theme), theme, look))
        let (shown, before) = asked
        let height = theme.lineHeight(size)
        // A text that takes a press is as tall as a target at least, with its lines in the middle.
        let least = selectable ? theme[.sizeTarget] : 0
        guard lines == .wrap else {
            // One line may be given less than it asks for; it is then cut where it is placed.
            return Request(
                least: CGSize(width: 0, height: max(height, least)),
                wanted: CGSize(width: nameWide ?? before + width(shown, theme, look), height: max(height, least)))
        }
        pass.turnsOnRoom = true
        lay(shown, in: theme, look, width: max(pass.room - before, 0))
        let widest = rows.map { width($0, theme, look) }.max() ?? 0
        let whole = CGSize(width: before + widest, height: max(height * Double(rows.count), least))
        return Request(least: whole, wanted: whole)
    }

    // "Text that does not fit is cut" (spec section 10), and never to less than the pointer can rest on.
    override func narrowest(_ theme: Theme) -> Double {
        if let nameWide { return nameWide }
        // One that wraps is wrapped anew to the width it gets.
        guard held.width == .hug || (lines == .wrap && held.width.fills) else { return super.narrowest(theme) }
        return min(smallest.width ?? theme[.sizeTarget], request.wanted.width)
    }

    override func arrange(_ pass: LayoutPass) {
        guard lines == .one, let look = surface?.look else { return }
        if wasName != (nameWide != nil) {
            wasName.toggle()
            surface?.redraw(frame, of: self)
        }
        lay(asked.shown, in: pass.theme, look, width: max(frame.width - asked.before, 0))
    }

    /// Lays the text out for that width, unless it is laid out for it already.
    private func lay(_ shown: String, in theme: Theme, _ look: Look, width room: Double) {
        let wanted = Laid(shown: shown, family: theme[face.family], points: theme[size], width: room)
        guard wanted != laidFor else { return }
        laidFor = wanted
        if lines == .wrap {
            rows = look.fonts.rows(
                of: shown, family: theme[face.family], size: theme[size], bold: bold, evenDigits: face.isData,
                width: room)
        } else {
            // What is only tried for its width is not kept: a search must not push out the lines that show.
            rows = [Self.fitted(shown, to: room, cut) { width($0, theme, look, kept: $0 == shown) }]
        }
    }

    /// The text, or as much of it as fits with "…" where the rest was (spec section 10).
    static func fitted(_ text: String, to width: Double, _ cut: Text.Cut, measure: (String) -> Double) -> String {
        guard measure(text) > width else { return text }
        let letters = Array(text)
        func kept(_ count: Int) -> String {
            guard cut == .middle else {
                return String(letters.prefix(count)).trimmingCharacters(in: .whitespaces) + Words.cutMark
            }
            return String(letters.prefix((count + 1) / 2)) + Words.cutMark + String(letters.suffix(count / 2))
        }
        // The most letters that fit beside the mark, found by halving.
        var (low, high) = (0, max(letters.count - 1, 0))
        while low < high {
            let middle = (low + high + 1) / 2
            if measure(kept(middle)) <= width { low = middle } else { high = middle - 1 }
        }
        return kept(low)
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let before = prefix(in: theme)
        if selectable, surface?.focused === self { painter.fill(CGRect(origin: .zero, size: frame.size), .tint) }
        let spare = frame.height - painter.lineHeight(size) * Double(rows.count)
        var corner = CGPoint(x: 0, y: selectable ? max((spare / 2).rounded(.down), 0) : 0)
        if !before.isEmpty {
            // Without the space after it, which would stand between the mark and the edge where the window
            // reads from the right.
            let mark = String(before.reversed().drop { $0.isWhitespace }.reversed())
            painter.text(mark, at: corner, size: size, .accent, face: face, bold: bold)
            corner.x = asked.before
        }
        // The names of a form are muted, as its fields are what counts.
        let ink = enabled?.value == false ? Token<Color>.off : (nameWide != nil && rank == .ink ? .muted : rank.color)
        for row in rows {
            if isCentred { corner.x = max((frame.width - painter.width(of: row, size: size, bold: bold)) / 2, 0) }
            painter.text(row, at: corner, size: size, ink, face: face, bold: bold)
            corner.y += painter.lineHeight(size)
        }
    }

    // "Text that does not fit is cut … The full text is in the tooltip."
    override func told(at point: CGPoint?) -> Told? {
        guard lines == .one, let row = rows.first, row != asked.shown else { return super.told(at: point) }
        return Told(name: "", key: nil, line: asked.shown, isVerbatim: true)
    }

    override var items: [Item] {
        // A text that holds nothing now, as the place of a message that is not showing, is nothing to stop on.
        let name = spokenAs ?? written
        guard isSpoken, !name.isEmpty else { return [] }
        let box = CGRect(origin: .zero, size: frame.size)
        var item = Item(heading.map { .heading(level: $0) } ?? .text, name: name, box: box)
        item.hasFocus = surface?.focused === self
        return [item]
    }
}
