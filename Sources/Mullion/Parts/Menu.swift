import CoreGraphics

/// One line of a menu: an item, or a divider between items.
struct MenuRow {
    /// As it is spoken: after the app's strings table.
    var name = ""
    var isTicked = false
    var key: Key?
    var isOff = false
    var isDivider = false
    /// A square of this colour before the name, for a row that stands for a colour.
    var swatch: Color?
    /// The row opens a menu of its own: an arrow stands at its end.
    var opens = false
    /// A dash where the tick would be: there, but not all of it (the layout menu's folded panel).
    var isDashed = false
    /// A word at the row's end, where a key would stand.
    var note = ""
    /// What a screen reader says after the name, where the tick and the key do not say it.
    var said: String?
    /// What it will do or, while it is off, why it cannot: asked when the row is told of.
    var line: (@MainActor () -> String)?

    static let divider = MenuRow(isDivider: true)
}

/// A menu as it lies over the other parts of a surface (CONTROLS, "Menu"): on `color.raised` with an outline
/// in `color.muted`. The item under the pointer or the arrow keys is filled; a ticked item has a tick at its
/// start; a key stands at the end.
///
/// The part that opened it keeps the focus and hands it the keys.
// One open menu. A select and a table's heading open one of plain names; a menu of commands, with its
// submenus, is a `MenuStack` of these.
@MainActor final class MenuNode: Node {
    /// Data, not look: how many `motion.slow` without a letter end the name that is being typed.
    static let pause = 3.0

    let rows: [MenuRow]
    private let name: String
    private let least: Double
    private let choose: (Int) -> Void
    private let close: () -> Void
    /// The row the pointer or the arrow keys are on.
    private(set) var highlighted: Int?
    /// The row under the pointer, one that is off too, until a key is pressed.
    var pointed: Int? {
        didSet { if pointed != oldValue { surface?.hintMayHaveChanged() } }
    }
    /// Told the row at each move to another one, and nil once the menu is gone.
    var lit: ((Int?) -> Void)?
    private var shown: [String] = []
    /// The rows from the top of the whole menu, of which a window that is too low shows a part.
    private var boxes: [CGRect] = []
    private var scrolled = 0.0
    private var content = CGSize.zero
    private var mark = 0.0
    private var inset = 0.0
    /// The room of the squares of colour before the names, in a menu that has any.
    private var squares = 0.0
    private var typed = ""
    private var forgets: Beat?

    init(
        _ rows: [MenuRow], named name: String, least: Double, highlighted: Int?, choose: @escaping (Int) -> Void,
        close: @escaping () -> Void
    ) {
        self.rows = rows
        self.name = name
        self.least = least
        self.highlighted = highlighted
        self.choose = choose
        self.close = close
        super.init()
    }

    override weak var surface: Surface? {
        didSet { if surface == nil, oldValue != nil { lit?(nil) } }
    }

    override var paints: Bool { true }
    override var mirrorsInside: Bool { true }
    override var clips: Bool { true }
    override var takesPointer: Bool { true }

    /// The box of a row, counted from the menu's corner.
    func row(_ index: Int) -> CGRect {
        boxes.indices.contains(index) ? boxes[index].offsetBy(dx: 0, dy: -scrolled) : .zero
    }

    private func takes(_ index: Int) -> Bool {
        rows.indices.contains(index) && !rows[index].isDivider && !rows[index].isOff
    }

    private func highlight(_ index: Int?) {
        guard index != highlighted else { return }
        highlighted = index
        reveal()
        changed()
        surface?.hintMayHaveChanged()
        lit?(index)
    }

    /// What the status line says of the row under the pointer or, while the keys are used, of the lit one. Not `told(at:)`:
    /// no tooltip lies over a menu.
    var toldOfRow: Told? {
        guard let index = pointed ?? highlighted, rows.indices.contains(index), let line = rows[index].line?(),
            !line.isEmpty
        else { return nil }
        return Told(name: rows[index].name, key: rows[index].key, line: line)
    }

    /// Keeps the highlighted row in what shows of a menu that is taller than its window.
    private func reveal() {
        let most = max(content.height - frame.height, 0)
        if let highlighted, boxes.indices.contains(highlighted), frame.height > 0 {
            let box = boxes[highlighted]
            scrolled = min(max(scrolled, box.maxY + inset - frame.height), box.minY - inset)
        }
        scrolled = min(max(scrolled, 0), most)
    }

    // MARK: Keys, handed over by the part that opened it

    override func key(_ key: Key) -> Bool {
        switch key {
        case .down: move(from: (highlighted ?? -1) + 1, by: 1)
        case .up: move(from: (highlighted ?? rows.count) - 1, by: -1)
        case .home: move(from: 0, by: 1)
        case .end: move(from: rows.count - 1, by: -1)
        case .return, .keypadEnter: pick()
        case .right where highlighted.map({ takes($0) && rows[$0].opens }) == true: pick()
        case .space where typed.isEmpty: pick()
        case .escape: close()
        default:
            // A letter, or a space inside a name: typing jumps to a name.
            guard key.writes, key.held.isDisjoint(with: [.option]) else { return false }
            switch key.base {
            case .character(let letter): jump(typed + String(letter))
            case .named(.space): jump(typed + " ")
            default: return false
            }
        }
        return true
    }

    /// False for a sign that starts a name none of the rows has.
    func knows(_ key: Key) -> Bool {
        guard typed.isEmpty, key.writes, case .character(let letter) = key.base else { return true }
        return rows.contains { $0.name.lowercased().hasPrefix(String(letter).lowercased()) }
    }

    private func pick() {
        if let highlighted, takes(highlighted) { choose(highlighted) } else { close() }
    }

    /// The first row from `start` on, in that direction, that can be chosen. None: it stays where it is.
    private func move(from start: Int, by step: Int) {
        var index = start
        while rows.indices.contains(index) {
            if takes(index) { return highlight(index) }
            index += step
        }
    }

    private func jump(_ start: String) {
        typed = start
        if let surface {
            forgets = surface.beats.after(Self.pause * surface.look.theme[.motionSlow]) { [weak self] in
                self?.typed = ""
            }
        }
        let wanted = start.lowercased()
        if let found = rows.indices.first(where: { takes($0) && rows[$0].name.lowercased().hasPrefix(wanted) }) {
            highlight(found)
        }
    }

    // MARK: Pointer

    private func index(at point: CGPoint) -> Int? { row(under: point).flatMap { takes($0) ? $0 : nil } }

    private func row(under point: CGPoint) -> Int? {
        boxes.firstIndex { $0.offsetBy(dx: 0, dy: -scrolled).contains(point) }
    }

    override func pointerOver(_ over: Bool) { if !over { pointed = nil } }

    override func pointerAt(_ point: CGPoint) {
        pointed = row(under: point)
        // The pointer leaves the keys' row lit when it is over no item.
        if let index = index(at: point) { highlight(index) }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        if inside, let index = index(at: point) { choose(index) }
    }

    // The wheel moves a menu that shows a part of itself.
    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        let new = min(max(scrolled - distance.height, 0), max(content.height - frame.height, 0))
        guard new != scrolled else { return false }
        scrolled = new
        changed()
        return true
    }

    // MARK: Layout and drawing

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        func wide(_ text: String) -> Double {
            look.fonts.width(of: text, family: theme[.fontMono], size: theme[.textBody], bold: false)
        }
        shown = rows.map { look.shown($0.name) }
        (mark, inset) = (theme[.sizeIcon], theme[.space1])
        let side = theme[.space3]
        let names = shown.map(wide).max() ?? 0
        var keys = rows.compactMap { $0.key.map { wide($0.signs) + theme[.space6] } }.max() ?? 0
        keys = max(keys, rows.map { $0.note.isEmpty ? 0 : wide(look.shown($0.note)) + theme[.space6] }.max() ?? 0)
        if rows.contains(where: \.opens) { keys = max(keys, mark + theme[.space6]) }
        squares = rows.contains { $0.swatch != nil } ? mark + theme[.space2] : 0
        let width = max(side + mark + theme[.space2] + squares + names + keys + side, least)
        var top = inset
        boxes = rows.map { row in
            let tall = row.isDivider ? theme[.space2] + theme[.lineThin] : theme[.sizeRow]
            defer { top += tall }
            return CGRect(x: 0, y: top, width: width, height: tall)
        }
        content = CGSize(width: width, height: top + inset)
        return Request(least: content, wanted: content)
    }

    override func arrange(_ pass: LayoutPass) {
        boxes = boxes.map { CGRect(x: 0, y: $0.minY, width: frame.width, height: $0.height) }
        reveal()
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        let side = theme[.space3]
        painter.fill(whole, .raised, rounded: true)
        for (index, row) in rows.enumerated() where index < boxes.count {
            let box = self.row(index)
            guard box.intersects(whole) else { continue }
            if row.isDivider {
                painter.rule(across: CGRect(x: 0, y: box.midY, width: box.width, height: 0))
                continue
            }
            let lit = index == highlighted && !row.isOff
            if lit { painter.rounded(whole) { painter.fill(box, .solid) } }
            let ink: Token<Color> = row.isOff ? .off : (lit ? .onSolid : .ink)
            if row.isTicked || row.isDashed {
                painter.stroke(
                    (row.isTicked ? Icon.Name.tick : .dash).strokes, grid: IconShapes.grid,
                    in: CGRect(x: side, y: box.midY - mark / 2, width: mark, height: mark), ink)
            }
            let top = box.midY - painter.lineHeight() / 2
            let start = side + mark + theme[.space2]
            if let swatch = row.swatch {
                let square = CGRect(x: start, y: box.midY - mark / 2, width: mark, height: mark)
                // On the lit row the square's own zone keeps the menu's ground, the row's whole height: the
                // square stands as on every other row, and a colour like the lit row's is no hole in it.
                if lit {
                    let zone = CGRect(x: start, y: box.minY, width: mark, height: box.height)
                    painter.fill(zone.insetBy(dx: -theme[.space2] / 2, dy: 0), .raised)
                }
                painter.fill(square, color: swatch)
                painter.outline(square, .edge)
            }
            painter.text(shown[index], at: CGPoint(x: start + squares, y: top), ink)
            if row.opens {
                painter.stroke(
                    Icon.Name.foldArrowClosed.strokes, grid: IconShapes.grid,
                    in: CGRect(x: box.maxX - side - mark, y: box.midY - mark / 2, width: mark, height: mark), ink)
            }
            if let signs = row.key?.signs ?? (row.note.isEmpty ? nil : surface?.look.shown(row.note)) {
                painter.text(
                    signs, at: CGPoint(x: box.maxX - side - painter.width(of: signs), y: top),
                    row.isOff ? .off : (lit ? .onSolid : .muted))
            }
        }
        if content.height > whole.height {
            // A menu that shows a part of itself says where the part lies: a thin bar at its far edge, as
            // long as the part is of the whole.
            let (thin, track) = (theme[.lineFocus], whole.height - 2 * inset)
            painter.fill(
                CGRect(
                    x: whole.maxX - inset - thin, y: inset + track * scrolled / content.height, width: thin,
                    height: track * whole.height / content.height), .edge)
        }
        painter.outline(whole, .muted, rounded: true)
    }

    override var items: [Item] {
        let whole = CGRect(origin: .zero, size: frame.size)
        // A divider is no item; an item that is off is one, since it is still read.
        let count = rows.count { !$0.isDivider }
        var place = 0
        return rows.indices.compactMap { index in
            let row = rows[index]
            guard !row.isDivider else { return nil }
            place += 1
            guard index < boxes.count else { return nil }
            // As a screen reader says it after the name: its state, its place, then its key in words.
            let said = [
                row.said ?? (row.isTicked ? Words.ticked : nil), Words.place(place, of: count), row.key?.spoken,
            ]
            var item = Item(
                .menuItem(lit: index == highlighted, of: name, count: count), name: row.name,
                value: said.compactMap { $0 }.reduce("") { $0.isEmpty ? $1 : Words.listed($0, $1) },
                box: self.row(index).intersection(whole),
                press: row.isOff ? nil : { [weak self] in self?.choose(index) })
            item.isOff = row.isOff
            item.hint = row.line?() ?? ""
            return item
        }
    }
}
