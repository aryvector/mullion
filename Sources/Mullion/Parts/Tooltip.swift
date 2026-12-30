import CoreGraphics

/// The tooltip of a control that has a hint (CONTROLS, "Tooltip"): the name in bold, the key, and one line.
/// A line wider than the window goes on in the next rows: it is the full text of a text that is cut (SPEC 10). What
/// is longer than the window can show ends with "…".
/// It lies over the window's parts and takes no press: the surface draws it last and never asks it for the
/// part at a point.
@MainActor final class TooltipNode: Node {
    let told: Told
    /// The name as it was cut to its room: searched for once, not at every draw (spec section 15).
    private var cut = FittedText()
    private var name = ""
    private var signs = ""
    /// The line as it is shown, in the rows the room makes of it: in the theme's case after a control's name, as
    /// the hint shows it.
    private(set) var rows: [String] = []
    /// How tall it may be: the surface says so before it asks for the size.
    var tall = 0.0
    /// True when the rows it may have do not hold the whole line.
    private(set) var isCut = false

    init(_ told: Told) { self.told = told }

    /// The name stands at the leading edge, the key at the far one (spec section 5).
    override var mirrorsInside: Bool { true }

    override var paints: Bool { true }

    private var hasHead: Bool { !name.isEmpty || !signs.isEmpty }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        (name, signs) = (look.shown(told.name), told.key?.signs ?? "")
        let line = told.isVerbatim ? told.line : look.shown(told.line)
        func wide(_ text: String, _ size: Token<Double> = .textBody, bold: Bool = false) -> Double {
            look.fonts.width(of: text, family: theme[.fontMono], size: theme[size], bold: bold)
        }
        let head = wide(name, bold: true) + (signs.isEmpty ? 0 : theme[.space4] + wide(signs, .textSmall))
        // It is never wider than the room it is offered: a line that is longer is broken into rows.
        let room = pass.room - 2 * theme[.space3]
        // A row is never under one point tall: a theme file may give a line of text any height, nought too.
        let fitting = Int((tall - 2 * theme[.space2]) / max(theme.lineHeight(.textBody), 1))
        let most = max(fitting - (hasHead ? 1 : 0), 1)
        // Only what can show is broken into rows: the text of a field may be a million letters long.
        let letters = line.prefix(most * FittedText.mostLetters(in: room, size: theme[.textBody]))
        rows =
            told.line.isEmpty
            ? []
            : look.fonts.rows(
                of: String(letters), family: theme[.fontMono], size: theme[.textBody], bold: false, width: room,
                most: most + 1)
        isCut = rows.count > most || letters.endIndex < line.endIndex
        if isCut {
            rows = Array(rows.prefix(most))
            if let last = rows.popLast() {
                rows.append(TextNode.fitted(last + Words.cutMark, to: room, .end) { wide($0) })
            }
        }
        let count = Double((hasHead ? 1 : 0) + rows.count)
        let size = CGSize(
            width: min(max(head, rows.map { wide($0) }.max() ?? 0) + 2 * theme[.space3], pass.room),
            height: count * theme.lineHeight(.textBody) + 2 * theme[.space2])
        return Request(least: size, wanted: size)
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        let (side, room) = (theme[.space3], frame.width - 2 * theme[.space3])
        painter.fill(whole, .raised, rounded: true)
        var top = theme[.space2]
        if hasHead {
            painter.text(cut(name, to: room, painter), at: CGPoint(x: side, y: top), bold: true)
            let wide = painter.width(of: signs, size: .textSmall)
            let middle = top + (painter.lineHeight() - painter.lineHeight(.textSmall)) / 2
            painter.text(signs, at: CGPoint(x: whole.maxX - side - wide, y: middle), size: .textSmall, .muted)
            top += painter.lineHeight()
        }
        for row in rows {
            painter.text(row, at: CGPoint(x: side, y: top), .muted)
            top += painter.lineHeight()
        }
        painter.outline(whole, .muted, rounded: true)
    }
}
