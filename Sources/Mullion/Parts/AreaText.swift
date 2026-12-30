import AppKit

/// What a text area shows while another part has the keyboard (CONTROLS, "Text area"), drawn with the painter's
/// own calls: its text, what of it is selected, and the row it is scrolled to. The row is kept by its first
/// character, so that the text view lent to the area next shows the same lines, and so that a row is found
/// by looking at the rows that show, never at all the rows before them.
struct AreaText {
    var text: String { didSet { (pieces, broken, paragraph, unknown) = ([], nil, nil, []) } }
    /// The words the system's spelling checker marked while the text was typed in.
    private(set) var unknown: [NSRange] = []
    /// Where the pieces start in which the paragraph of the row last looked back to was broken into rows: one number
    /// for some two thousand characters.
    private var pieces: [Int] = []
    /// The piece last broken into rows for a scroll, whose rows mostly stand in one piece.
    private var broken: (rows: [NSRange], next: Int?)?
    /// The family, size and width that both were broken for.
    private var brokenFor: (family: String, size: Double, width: Double)?
    /// The paragraph last looked back in. The system reads all of a paragraph to find its ends.
    private var paragraph: NSRange?
    /// What is selected, in the UTF-16 units the system's text view counts in.
    private(set) var selected = NSRange(location: 0, length: 0)
    /// The first character of the row at the top of the box, and how far that row is scrolled up out of it.
    private(set) var top = 0
    private(set) var shift = 0.0

    init(_ text: String) { self.text = text }

    /// Shows the text from its first row, with nothing selected.
    mutating func showStart() { (selected, top, shift) = (NSRange(location: 0, length: 0), 0, 0) }

    /// Takes up what the system's text view shows: `text`, which it holds, its selection and its top row.
    @MainActor mutating func take(_ view: FieldEditor, text: String, _ rows: AreaRows) {
        self.text = text
        fit(rows)
        (selected, unknown) = (view.selectedRange(), view.unknownWords)
        (top, shift) = (0, 0)
        guard let (character, fragment, y) = Self.topRow(of: view), y > 0, !text.isEmpty else { return }
        // The painter's row that holds that character: its rows may break where the system's do not.
        let whole = text as NSString
        let paragraph = whole.paragraphRange(for: NSRange(location: min(character, whole.length), length: 0))
        top = lastRow(of: paragraph.location, before: character + 1, in: whole, rows)
        shift = min(max(y - fragment, 0), rows.pitch)
    }

    /// The first character of the row at the top of the text view's box, the top of that row, and how far down
    /// the view is scrolled. Only the lines that show are laid out, and those before them stand where the
    /// system guesses from their length: what shows is laid out first, so that the rows stand where they are
    /// drawn.
    @MainActor static func topRow(of view: FieldEditor) -> (character: Int, top: Double, y: Double)? {
        guard let layout = view.layoutManager, let container = view.textContainer,
            let visible = view.enclosingScrollView?.documentVisibleRect, view.textStorage?.length != 0
        else { return nil }
        layout.ensureLayout(forBoundingRect: visible, in: container)
        let glyph = layout.glyphIndex(for: CGPoint(x: 0, y: visible.minY), in: container)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        return (layout.characterIndexForGlyph(at: glyph), fragment.minY, visible.minY)
    }

    /// How far down the system's text view is scrolled when it shows the same top row.
    @MainActor func offset(in view: FieldEditor) -> Double {
        guard top > 0 || shift > 0, let layout = view.layoutManager else { return 0 }
        let length = (text as NSString).length
        // The empty row after a last line break has no character: it starts where the row before it ends.
        if top >= length, length > 0 {
            return layout.lineFragmentRect(
                forGlyphAt: layout.glyphIndexForCharacter(at: length - 1), effectiveRange: nil
            )
            .maxY + shift
        }
        return layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: top), effectiveRange: nil).minY
            + shift
    }

    /// Draws the rows that show in `box`, what is selected on `color.tint`.
    @MainActor func draw(_ painter: Painter, in box: CGRect, _ rows: AreaRows, _ ink: Token<Color>) {
        let whole = text as NSString
        var (place, row): (Int?, Int) = (top, 0)
        painter.clipped(to: box) {
            while let start = place, Double(row) * rows.pitch - shift < box.height {
                let (found, next) = rows.rows(of: whole, from: start)
                let look = rows.look(of: whole, at: start)
                @MainActor func wide(_ text: String) -> Double {
                    painter.width(of: text, size: rows.face.size, face: rows.face, bold: look.bold)
                }
                /// Where a part of a row stands in it, from side to side.
                @MainActor func span(_ part: NSRange, in range: NSRange) -> (start: Double, width: Double) {
                    let before = NSRange(location: range.location, length: part.location - range.location)
                    return (box.minX + wide(whole.substring(with: before)), wide(whole.substring(with: part)))
                }
                for range in found {
                    let y = box.minY + Double(row) * rows.pitch - shift
                    guard y < box.maxY else { break }
                    let marked = NSIntersectionRange(selected, range)
                    if marked.length > 0 {
                        let (start, width) = span(marked, in: range)
                        painter.fill(CGRect(x: start, y: y, width: width, height: rows.pitch), .tint)
                    }
                    painter.text(
                        whole.substring(with: range).trimmingCharacters(in: .newlines),
                        at: CGPoint(x: box.minX, y: y + rows.lift), size: rows.face.size,
                        ink == .off ? ink : look.rank.color, face: rows.face, bold: look.bold)
                    for word in unknown {
                        let part = NSIntersectionRange(word, range)
                        guard part.length > 0 else { continue }
                        let (start, width) = span(part, in: range)
                        Self.dots(painter, from: start, width: width, under: y + rows.pitch)
                    }
                    row += 1
                }
                place = next
            }
        }
    }

    /// The marks under a word that is not known, as the system draws them while the text is typed in: dots, so that the
    /// colour is not their only sign.
    @MainActor private static func dots(_ painter: Painter, from start: Double, width: Double, under bottom: Double) {
        let side = painter.theme[.lineFocus]
        var x = start
        while side > 0, x + side <= start + width {
            painter.fill(CGRect(x: x, y: bottom - side, width: side, height: side), .bad)
            x += side + side
        }
    }

    /// Scrolls by this many points, down for more than nothing, from the first row at the top of a box `tall`
    /// points high to the last row at its bottom. False when the rows did not move.
    @MainActor mutating func scroll(by distance: Double, tall: Double, _ rows: AreaRows) -> Bool {
        let whole = text as NSString
        fit(rows)
        let was = (top, shift)
        shift += distance
        while shift >= rows.pitch, let after = row(after: top, in: whole, rows) {
            (top, shift) = (after, shift - rows.pitch)
        }
        // No further than the last row at the bottom of the box.
        let shown = count(from: top, most: Int((tall / rows.pitch).rounded(.up)) + 1, in: whole, rows)
        shift = min(shift, Double(shown) * rows.pitch - tall)
        while shift < 0 {
            guard let before = row(before: top, in: whole, rows) else {
                shift = 0
                break
            }
            (top, shift) = (before, shift + rows.pitch)
        }
        return was != (top, shift)
    }

    /// Nothing that was broken into rows for another face, size or width is used again.
    @MainActor private mutating func fit(_ rows: AreaRows) {
        let now = (rows.family, rows.size, rows.width)
        if brokenFor.map({ $0 == now }) != true { (pieces, broken, brokenFor) = ([], nil, now) }
    }

    /// The rows from the one that starts at `start` on, as far as its piece goes, and where the next one starts.
    @MainActor private mutating func piece(
        from start: Int, in whole: NSString, _ rows: AreaRows
    ) -> (rows: ArraySlice<NSRange>, next: Int?) {
        if let broken, let row = broken.rows.firstIndex(where: { $0.location == start }) {
            return (broken.rows[row...], broken.next)
        }
        let found = rows.rows(of: whole, from: start)
        broken = found
        return (found.rows[...], found.next)
    }

    @MainActor private mutating func row(after start: Int, in whole: NSString, _ rows: AreaRows) -> Int? {
        let (found, next) = piece(from: start, in: whole, rows)
        return found.dropFirst().first?.location ?? next
    }

    @MainActor private mutating func row(before start: Int, in whole: NSString, _ rows: AreaRows) -> Int? {
        let first = startOfParagraph(at: start, in: whole)
        if start > first { return lastRow(of: first, before: start, in: whole, rows) }
        guard first > 0 else { return nil }
        return lastRow(of: startOfParagraph(at: first - 1, in: whole), before: first, in: whole, rows)
    }

    private mutating func startOfParagraph(at place: Int, in whole: NSString) -> Int {
        if let paragraph, NSLocationInRange(place, paragraph) { return paragraph.location }
        let found = whole.paragraphRange(for: NSRange(location: place, length: 0))
        paragraph = found
        return found.location
    }

    /// Where the last row before `end` starts in the paragraph that starts at `paragraph`. Rows are found from the
    /// start of their paragraph on; the pieces passed on the way are kept, so that the row before is near one.
    @MainActor private mutating func lastRow(
        of paragraph: Int, before end: Int, in whole: NSString, _ rows: AreaRows
    ) -> Int {
        if pieces.first != paragraph { pieces = [paragraph] }
        while pieces.count > 1, let last = pieces.last, last >= end { pieces.removeLast() }
        while true {
            let from = pieces.last ?? paragraph
            let (found, next) = piece(from: from, in: whole, rows)
            guard let next, next < end else { return found.last { $0.location < end }?.location ?? from }
            pieces.append(next)
        }
    }

    @MainActor private func count(from start: Int, most: Int, in whole: NSString, _ rows: AreaRows) -> Int {
        var (place, count): (Int?, Int) = (start, 0)
        while let at = place, count < most {
            let (found, next) = rows.rows(of: whole, from: at)
            count += found.count
            place = next
        }
        return min(count, most)
    }
}

/// How a text area breaks its text into rows: in the theme's face, as wide as its box, each row `pitch` tall,
/// its text `lift` points down from the row's top (`Surface.areaLines`).
@MainActor struct AreaRows {
    let fonts: FontBook
    let family: String
    let size: Double
    let width: Double
    let pitch: Double
    let lift: Double
    var face = Text.Face.mono
    /// What the app says of each paragraph's look. Nil where all look alike.
    var looks: (@MainActor (String) -> TextArea.Paragraph)?

    /// Data, not look: the app is asked with no more of a paragraph than this, so that one without an end costs no more.
    static let mostAsked = 1_000

    /// What the app is asked with: the start of the paragraph, without its line break.
    static func asked(of text: NSString, _ paragraph: NSRange) -> String {
        let start = NSRange(location: paragraph.location, length: min(paragraph.length, mostAsked))
        return text.substring(with: start).trimmingCharacters(in: .newlines)
    }

    /// The look of the paragraph that holds this place.
    func look(of text: NSString, at place: Int) -> TextArea.Paragraph {
        guard let looks else { return TextArea.Paragraph() }
        let (paragraph, asked) = (text.paragraphRange(for: NSRange(location: place, length: 0)), Self.asked)
        return looks(asked(text, paragraph))
    }

    /// Data, not look: how many characters are broken into rows at once. One long line is broken in pieces, so
    /// that a draw or a scroll costs what shows of it. No row of a window is nearly as long.
    private static let piece = 2048

    /// The rows of the paragraph that holds `place`, from `place` on, each without the line break, as far as one
    /// piece of it goes; and where the next row or paragraph starts, nil after the last.
    func rows(of text: NSString, from place: Int) -> (rows: [NSRange], next: Int?) {
        var long = Self.piece
        let isBold = look(of: text, at: place).bold
        while true {
            let isCut = long < text.length - place
            let range = NSRange(location: place, length: min(long, text.length - place))
            let part = text.substring(with: range) as NSString
            var (end, body) = (0, 0)
            part.getParagraphStart(nil, end: &end, contentsEnd: &body, for: NSRange(location: 0, length: 0))
            let found = fonts.breaks(
                of: part.substring(to: body), family: family, size: size, bold: isBold, evenDigits: face.isData,
                width: width
            )
            .map { NSRange(location: $0.location + place, length: $0.length) }
            guard isCut, end == part.length else {
                // A line break starts another paragraph, empty after the last one.
                let rows = found.isEmpty ? [NSRange(location: place, length: 0)] : found
                return (rows, end > body ? place + end : nil)
            }
            // The last row may go on past the piece: the next piece starts with it.
            if found.count > 1, let last = found.last { return (found.dropLast(), last.location) }
            long *= 2
        }
    }
}
