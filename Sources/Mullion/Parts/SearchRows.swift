import CoreGraphics

/// One thing command search found: a command, or a row the app added.
@MainActor struct Found {
    enum Run {
        case command(String)
        /// A command that is hidden, and what gives it back.
        case elsewhere(String, @MainActor () -> Void)
        case action(@MainActor () -> Void)
    }

    /// The name as it is spoken and as it is shown, and the group the same two ways.
    var name: String
    var shown: String
    var group: String
    var groupShown: String
    var key: Key?
    var hint: String
    /// Why it cannot run, where it says so.
    var offHint = ""
    var isOff = false
    /// The line under the rows: what it does, or for one that cannot run, the reason.
    var told: String { isOff && !offHint.isEmpty ? offHint : hint }
    /// What is said of it as the keys reach it: the name, and the line under the rows.
    var spoken: String { told.isEmpty ? name : Words.listed(name, told) }
    /// The places of the letters in `shown` that matched what was typed.
    var marks: [Int] = []
    var run: Run
}

/// The rows command search found, of which a few show at a time, with the hint of the row the keys are on
/// under them (CONTROLS, "Command search").
@MainActor final class SearchRowsNode: Node {
    /// The name stands at the leading edge, the group and the key at the far one (spec section 5).
    override var mirrorsInside: Bool { true }

    private(set) var found: [Found] = []
    private(set) var lit = 0
    /// The texts as they were cut to their room: searched for once, not at every draw (spec section 15).
    private var cut = (none: FittedText(), names: [FittedText]())
    /// The hint, broken into the lines it takes at the width and the text size it was broken for: it is never
    /// cut (spec section 5, "Nothing ever overlaps or is cut without a way to reach it").
    private var said: (text: String, width: Double, points: Double, lines: [String])?
    /// The first row that shows.
    private var top = 0
    /// How many rows it shows at most, how many it has room for in its frame, and what it says where
    /// nothing matched.
    private let most: Int
    private var room: Int
    private var none = ""
    private var rowTall = 0.0
    /// How far the wheel has turned since the last row it moved.
    private var turned = 0.0
    private let chose: (Int) -> Void

    init(room: Int, chose: @escaping (Int) -> Void) {
        (most, self.room) = (room, room)
        self.chose = chose
    }

    override var paints: Bool { true }
    override var takesPointer: Bool { true }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    /// The hint of the row the keys are on: for one that cannot run, the reason.
    var hint: String { found.indices.contains(lit) ? found[lit].told : "" }

    /// Shows other rows, with the first one lit. `none` is said in their place where there are none.
    func show(_ rows: [Found], none: String) {
        (found, self.none, lit, top) = (rows, none, 0, 0)
        hintChanged()
    }

    /// Moves to the row this many further down, as far as there are rows. True when it moved.
    @discardableResult func move(by steps: Int) -> Bool {
        let new = min(max(lit + steps, 0), max(found.count - 1, 0))
        guard new != lit else { return false }
        light(new)
        return true
    }

    private func light(_ row: Int) {
        lit = row
        top = min(max(top, lit - room + 1), lit)
        hintChanged()
    }

    /// Another hint may take another number of lines, and the search another height.
    private func hintChanged() {
        if let width = said?.width, wrap(to: width, noRow: room == 0) { resized() }
        changed()
    }

    /// Breaks the hint into lines no wider than `width`. True when it now takes another number of lines.
    @discardableResult private func wrap(to width: Double, noRow: Bool) -> Bool {
        guard width >= 0, let look = surface?.look else { return false }
        let (theme, count, told) = (look.theme, said?.lines.count, told(at: width, look, noRow: noRow))
        let size = theme[.textSmall]
        guard said?.text != told || said?.width != width || said?.points != size else { return false }
        let family = theme[.fontMono]
        let lines = told.isEmpty ? [] : look.fonts.rows(of: told, family: family, size: size, bold: false, width: width)
        said = (told, width, size, lines)
        return lines.count != (count ?? 0)
    }

    /// What the line under the rows says: the hint, and before it the whole name of the row the keys are on
    /// where no row shows or its row cuts it, so that the keyboard reaches that name too (spec section 5).
    private func told(at width: Double, _ look: Look, noRow: Bool) -> String {
        guard found.indices.contains(lit), noRow || isCut(found[lit], width, look) else { return hint }
        return hint.isEmpty ? found[lit].shown : found[lit].shown + "\n" + hint
    }

    /// Whether a row this wide less its sides cuts the name.
    private func isCut(_ item: Found, _ width: Double, _ look: Look) -> Bool {
        let theme = look.theme
        let measure = { look.fonts.width(of: $0, family: theme[.fontMono], size: theme[.textBody], bold: false) }
        return measure(item.shown) > nameRoom(item, width, theme, measure)
    }

    // SPEC 10: "Text that does not fit is cut … The full text is in the tooltip": for the pointer, under the
    // row it rests on.
    override func told(at point: CGPoint?) -> Told? {
        if found.isEmpty, let point, (0..<rowTall).contains(point.y), let look = surface?.look {
            let (theme, text) = (look.theme, look.shown(none))
            let shown = cut.none(text, to: frame.width - 2 * theme[.space4], size: theme[.textBody]) {
                look.fonts.width(
                    of: $0, family: theme[.fontMono], size: theme[.textBody], bold: false, kept: false)
            }
            return shown == text ? nil : Told(name: "", key: nil, line: text, isVerbatim: true)
        }
        guard let row = point.flatMap(row(at:)), let look = surface?.look,
            isCut(found[row], frame.width - 2 * look.theme[.space4], look)
        else { return nil }
        return Told(name: "", key: nil, line: found[row].shown, isVerbatim: true)
    }

    override var tipMayCoverItsOtherRows: Bool { true }

    override func toldBox(at point: CGPoint?) -> CGRect {
        // Where nothing matched, the line that says so stands in the first row.
        found.isEmpty ? box(top) : point.flatMap(row(at:)).map(box) ?? super.toldBox(at: point)
    }

    /// The room for a row's name in a row this wide less its sides: what its key and its group leave, as
    /// `draw` places them.
    private func nameRoom(_ item: Found, _ width: Double, _ theme: Theme, _ measure: (String) -> Double) -> Double {
        let key = item.key.map { measure($0.signs) + theme[.space6] } ?? 0
        return width - key - measure(item.groupShown) - theme[.space6]
    }

    private var showing: Range<Int> { top..<min(top + room, found.count) }

    private func box(_ row: Int) -> CGRect {
        CGRect(x: 0, y: Double(row - top) * rowTall, width: frame.width, height: rowTall)
    }

    private func row(at point: CGPoint) -> Int? {
        guard rowTall > 0, point.y >= 0 else { return nil }
        let row = top + Int(point.y / rowTall)
        return showing.contains(row) ? row : nil
    }

    override func pointerAt(_ point: CGPoint) {
        if let row = row(at: point), row != lit { light(row) }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        if inside, let row = row(at: point) { chose(row) }
    }

    // The wheel moves through a list that is longer than its room, a row for each row's height of turning.
    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        guard rowTall > 0 else { return false }
        turned -= distance.height
        let rows = (turned / rowTall).rounded(.towardZero)
        turned -= rows * rowTall
        if rows != 0 { move(by: Int(rows)) }
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let theme = pass.theme
        rowTall = max(theme[.sizeRow], theme[.sizeTarget], 1)
        pass.turnsOnRoom = true
        wrap(to: pass.room - 2 * theme[.space4], noRow: room == 0)
        let size = CGSize(width: 0, height: rowTall * Double(most) + under(theme))
        return Request(least: size, wanted: size)
    }

    /// The height under the rows: a gap, and the lines of the hint, one at the least.
    func under(_ theme: Theme) -> Double {
        theme[.space2] + theme.lineHeight(.textSmall) * Double(max(said?.lines.count ?? 0, 1))
    }

    /// The same where no row shows: the line then names the row the keys are on, a line more unless it does.
    func leastUnder(_ theme: Theme) -> Double {
        under(theme) + (hint.isEmpty || said?.text != hint ? 0 : theme.lineHeight(.textSmall))
    }

    // A short window gives fewer rows, and the line under them always shows (spec section 5); a point of
    // slack for the frame's rounding to pixels. Whether a row fits is asked of the hint without the name the line
    // gives where none does, so one height always gives the same rows.
    override func arrange(_ pass: LayoutPass) {
        let width = frame.width - 2 * pass.theme[.space4]
        wrap(to: width, noRow: false)
        room = min(most, max(Int(((frame.height - under(pass.theme) + 1) / rowTall).rounded(.down)), 0))
        if room == 0 { wrap(to: width, noRow: true) }
        // A list that grew room shows the rows before the last too, and leaves none of it empty.
        top = min(max(top, lit - room + 1), lit, max(found.count - room, 0))
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let (side, line) = (theme[.space4], painter.lineHeight())
        if found.isEmpty {
            painter.text(
                cut.none(surface?.look.shown(none) ?? none, to: frame.width - 2 * side, painter),
                at: CGPoint(x: side, y: (rowTall - line) / 2), .muted)
        }
        if cut.names.count < showing.count { cut.names = Array(repeating: FittedText(), count: showing.count) }
        for row in showing {
            let (box, item) = (box(row), found[row])
            let isLit = row == lit
            if isLit { painter.fill(box, item.isOff ? .track : .solid) }
            let ink: Token<Color> = item.isOff ? .off : (isLit ? .onSolid : .ink)
            let dim: Token<Color> = item.isOff ? .off : (isLit ? .onSolid : .muted)
            let y = box.midY - line / 2
            if let key = item.key {
                painter.text(key.signs, at: CGPoint(x: box.maxX - side - painter.width(of: key.signs), y: y), dim)
            }
            let room = nameRoom(item, box.width - 2 * side, theme) { painter.width(of: $0) }
            painter.text(item.groupShown, at: CGPoint(x: side + room + theme[.space6], y: y), dim)
            let name = cut.names[row - top](item.shown, to: room, painter)
            draw(item, cutTo: name, from: side, y: y, ink, lit: isLit, painter)
        }
        let under = Double(room) * rowTall
        painter.rule(across: CGRect(x: 0, y: under, width: frame.width, height: 0))
        for (place, text) in (said?.lines ?? []).enumerated() {
            let y = under + theme[.space2] + Double(place) * painter.lineHeight(.textSmall)
            painter.text(text, at: CGPoint(x: side, y: y), size: .textSmall, .muted)
        }
    }

    /// A row's name, with the letters that matched marked: bold, and in the accent colour where the row is
    /// not lit. A name that is too long for its room is cut, and the letters that show keep their marks.
    private func draw(
        _ item: Found, cutTo name: String, from start: Double, y: Double, _ ink: Token<Color>, lit: Bool,
        _ painter: Painter
    ) {
        guard !item.marks.isEmpty else { return painter.text(name, at: CGPoint(x: start, y: y), ink) }
        let letters = Array(name)
        // A cut name is the start of the name and the cut mark after it, which is not marked.
        let kept = name == item.shown ? letters.count : letters.count - Words.cutMark.count
        let marked = Set(item.marks.filter { $0 < kept })
        // One run of letters at a time: a marked run, then a plain one.
        var runs: [(text: String, isMarked: Bool, wide: Double)] = []
        var from = 0
        while from < letters.count {
            let isMarked = marked.contains(from)
            var to = from
            while to < letters.count, marked.contains(to) == isMarked { to += 1 }
            let run = String(letters[from..<to])
            runs.append((run, isMarked, painter.width(of: run, bold: isMarked)))
            from = to
        }
        // Turned round, each run is placed at the far end of the name, and the painter turns it back: the
        // name moves to the right as a whole and its letters keep their order.
        let total = runs.reduce(0) { $0 + $1.wide }
        var x = start
        for run in runs {
            let at = painter.flip == nil ? x : 2 * start + total - x - run.wide
            painter.text(
                run.text, at: CGPoint(x: at, y: y), run.isMarked && !lit && !item.isOff ? .accent : ink,
                bold: run.isMarked)
            x += run.wide
        }
    }

    override var items: [Item] {
        guard !found.isEmpty else {
            return [Item(.text, name: none, box: CGRect(x: 0, y: 0, width: frame.width, height: rowTall))]
        }
        var items = showing.map { row in
            let found = found[row]
            var item = Item(
                .row(place: row, count: self.found.count, selected: row == lit, of: Words.commands, in: .list),
                name: found.name,
                value: found.key.map { Words.listed(found.group, $0.spoken) } ?? found.group, box: box(row),
                press: found.isOff ? nil : { [weak self] in self?.chose(row) })
            item.isOff = found.isOff
            return item
        }
        // The line as it is drawn: where it gives the lit row's name, as the keys say that row.
        if let text = said?.text, !text.isEmpty {
            let under = Double(room) * rowTall
            let line = text != hint && found.indices.contains(lit) ? found[lit].spoken : hint
            items.append(
                Item(.text, name: line, box: CGRect(x: 0, y: under, width: frame.width, height: frame.height - under)))
        }
        return items
    }
}
