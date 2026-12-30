import CoreGraphics

/// The message of a control whose value is wrong: a mark, then the words on as many lines as the control's
/// width makes of them (CONTROLS, "Text field": "a message under the field with a mark"). With a `kind` it is
/// an inline message (CONTROLS, "Inline message": "an outline …; a mark and the kind as a word in bold; the
/// text"), as a bar that failed shows one in its place.
@MainActor struct ProblemLines {
    private(set) var rows: [String] = []
    /// The kind of an inline message as a word, as written. Nil for the message under a field.
    private let kind: String?
    /// The kind as the theme shows it, and the room it takes at the start of the first line.
    private(set) var word = (shown: "", room: 0.0)
    private var wide = 0.0
    private let mark: Icon.Name
    /// The colour of the outline, and of the mark and the kind.
    private let colors: (outline: Token<Color>, ink: Token<Color>)

    init(kind: String? = nil, mark: Icon.Name = .problemMark, outline: Token<Color> = .bad, ink: Token<Color> = .bad) {
        self.kind = kind
        self.mark = mark
        colors = (outline, ink)
    }

    private var size: Token<Double> { kind == nil ? .textSmall : .textBody }
    /// The room between the outline of an inline message and what it holds: across, and down.
    private func pad(_ theme: Theme) -> CGSize {
        kind == nil ? .zero : CGSize(width: theme[.space4], height: theme[.space3])
    }

    /// Where the words start, counted from the leading edge.
    func start(_ theme: Theme) -> Double { pad(theme).width + theme.lineHeight(size) + theme[.space2] }

    /// The room between a field and the message under it, which the focus ring of the field takes.
    private func above(_ theme: Theme) -> Double { kind == nil ? Node.ringReach(theme) : 0 }

    /// Breaks the message into lines for a control this wide. No problem, no lines. `tail` is the room at
    /// the end that the text leaves free, for the next step of an inline message.
    mutating func lay(_ problem: String?, width: Double, tail: Double = 0, _ theme: Theme, _ look: Look?) {
        guard let problem, let look else {
            rows = []
            return
        }
        wide = width
        let taken = theme.lineHeight(size) + theme[.space2] + 2 * pad(theme).width + tail
        func broken(_ text: String) -> [String] {
            look.fonts.rows(
                of: text, family: theme[.fontMono], size: theme[size], bold: false, width: max(width - taken, 0))
        }
        guard let kind else {
            rows = broken(look.written(problem))
            return
        }
        // The kind stands at the start of the first line and the text runs on after it, as one paragraph.
        // It is broken with the kind in it, held to the text's first word by a space that does not break.
        word.shown = look.shown(kind)
        let start = word.shown + "\u{A0}"
        rows = broken(start + look.written(problem))
        guard let first = rows.first, first.hasPrefix(start) else { return }
        rows[0] = String(first.dropFirst(start.count))
        func drawn(_ text: String, bold: Bool) -> Double {
            look.fonts.width(of: text, family: theme[.fontMono], size: theme[size], bold: bold)
        }
        // shortcut: the line is broken for the kind in the plain face; in a face whose bold is much wider the
        // first line runs past the end by that much. When a theme has such a face, break with a first indent.
        word.room = max(drawn(word.shown, bold: true) + theme[.space2], drawn(start, bold: false))
    }

    /// How tall the message is.
    func height(_ theme: Theme) -> Double {
        rows.isEmpty ? 0 : above(theme) + Double(rows.count) * theme.lineHeight(size) + 2 * pad(theme).height
    }

    /// Draws the message at the bottom of a control this tall. The mark and the outline say that something
    /// is wrong; the words say what, and are read as text.
    /// `whole` is the height of the outline where that is more than the lines need, and `under` the room in it that
    /// they leave free under them.
    func draw(_ painter: Painter, bottom: Double, tall whole: Double? = nil, under: Double = 0) {
        guard !rows.isEmpty else { return }
        let (theme, tall) = (painter.theme, painter.lineHeight(size))
        let pad = pad(theme)
        let top = bottom - (whole ?? height(theme))
        if kind != nil {
            painter.outline(CGRect(x: 0, y: top, width: wide, height: bottom - top), colors.outline, rounded: true)
        }
        // In an outline taller than the lines need, they stand in its middle, level with what is at its end.
        let spare = max((bottom - top - under - height(theme)) / 2, 0)
        let mark = CGRect(x: pad.width, y: top + above(theme) + pad.height + spare, width: tall, height: tall)
        painter.stroke(self.mark.strokes, grid: IconShapes.grid, in: mark, colors.ink)
        let start = mark.maxX + theme[.space2]
        if kind != nil {
            painter.text(word.shown, at: CGPoint(x: start, y: mark.minY), size: size, colors.ink, bold: true)
        }
        for (index, row) in rows.enumerated() {
            let lead = index == 0 && kind != nil ? word.room : 0
            painter.text(row, at: CGPoint(x: start + lead, y: mark.minY + Double(index) * tall), size: size, .ink)
        }
    }

    /// The message as text of its own after the control, for a reader who comes to it later.
    static func item(_ problem: String, under box: CGRect, in frame: CGRect, _ look: Look) -> Item {
        let under = CGRect(x: 0, y: box.maxY, width: frame.width, height: max(frame.height - box.maxY, 0))
        return Item(.text, name: look.written(problem), box: under)
    }
}
