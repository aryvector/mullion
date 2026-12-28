import CoreGraphics

/// The heading row of a table (CONTROLS, "Table"): "Click a heading to sort by it; click again to turn the
/// order around. The sorted column shows an arrow. Drag a heading's edge to size it, drag the heading to move
/// the column, right-click the heading row to show or hide columns."
///
/// By keyboard, with the focus on the row: left and right go from heading to heading, space or return sorts,
/// option with an arrow makes the column narrower or wider, option and shift with an arrow move it, and the
/// down arrow opens the menu of the columns.
@MainActor final class TableHeadNode: Node {
    /// The texts as they were cut to their room: searched for once, not at every draw (spec section 15).
    private var cut: [FittedText] = []
    private enum Drag {
        case size(column: Int, from: Double, at: Double)
        case move(column: Int, at: Double, moved: Bool)
    }

    private let columns: TableColumns
    private let sortedBy: Value<TableSort?>
    private var titles: [(written: String, shown: String)] = []
    /// The column the keyboard is on.
    private var lit: Int
    private var drag: Drag?
    /// The arrangement before a drag, which escape puts back.
    private var before: TableColumns.Kept?
    private var overEdge = false
    private weak var menu: MenuNode?
    private var watching: [Watch] = []

    init(_ columns: TableColumns, sort: Value<TableSort?>) {
        self.columns = columns
        sortedBy = sort
        lit = columns.shown.first ?? 0
        super.init()
        watching.append(
            sortedBy.watch { [weak self] in
                self?.changed()
            })
    }

    override var paints: Bool { true }
    override var takesFocus: Bool { true }
    override var takesPointer: Bool { true }
    // A press may start a drag: the focus comes when it ends as a click.
    override var focusesOnPress: Bool { false }
    override var pointer: Pointer { overEdge ? .sideways : .arrow }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    private var isOpen: Bool { menu != nil && surface?.overlay === menu }
    private var current: Int { columns.shown.contains(lit) ? lit : (columns.shown.first ?? 0) }

    /// How the column is sorted now: true for ascending. Nil for a column the table is not sorted by.
    private func sorted(_ column: Int) -> Bool? {
        guard let now = sortedBy.value, columns.all[column].sorts, now.column == columns.all[column].id else {
            return nil
        }
        return now.ascending
    }

    override func ask(_ pass: LayoutPass) -> Request {
        if let look = surface?.look {
            titles = columns.all.map {
                let written = look.written($0.title)
                return (written, look.shown(written))
            }
            let theme = pass.theme
            for (column, words) in columns.words {
                let arrow = columns.all[column].sorts ? theme[.space2] + theme[.sizeIcon] : 0
                func wide(_ text: String) -> Double {
                    look.fonts.width(of: text, family: theme[.fontMono], size: theme[.textBody], bold: false)
                }
                let words = words(look)
                if words?.isEmpty == true { columns.bare.insert(column) } else { columns.bare.remove(column) }
                columns.needs[column] = words.map {
                    2 * theme[RowNode.inset] + max(wide(titles[column].shown) + arrow, $0.map(wide).max() ?? 0)
                }
            }
        }
        // A heading is pressed: it is never lower than the smallest target.
        let target = pass.theme[.sizeTarget]
        let size = CGSize(width: target, height: max(pass.theme[.sizeRow], target))
        return Request(least: size, wanted: size)
    }

    override var ringBox: CGRect {
        columns.box(of: current).flatMap(shown) ?? CGRect(origin: .zero, size: frame.size)
    }

    /// What shows of a heading: columns that need more room than the table has end with the table. Nil for one
    /// that is scrolled out of it.
    private func shown(_ box: TableColumns.Box) -> CGRect? {
        let shown = CGRect(x: box.start, y: 0, width: box.width, height: frame.height)
            .intersection(CGRect(origin: .zero, size: frame.size))
        return shown.isEmpty ? nil : shown
    }

    // The titles are in `color.muted`, the one the table is sorted by in ink with its arrow; a line lies
    // under the row.
    override func draw(_ painter: Painter) {
        // Columns that need more room than the table has end with the table.
        painter.clipped(to: CGRect(origin: .zero, size: frame.size)) { drawTitles(painter) }
        let thin = painter.theme[.lineThin]
        painter.rule(across: CGRect(x: 0, y: frame.height - thin, width: frame.width, height: thin))
    }

    private func drawTitles(_ painter: Painter) {
        let theme = painter.theme
        let (pad, gap, icon, line) = (theme[RowNode.inset], theme[.space2], theme[.sizeIcon], painter.lineHeight())
        if cut.count < titles.count { cut = Array(repeating: FittedText(), count: titles.count) }
        for box in columns.boxes where titles.indices.contains(box.column) {
            let ascending = sorted(box.column)
            let arrow = ascending == nil ? 0 : gap + icon
            let text = cut[box.column](titles[box.column].shown, to: max(box.width - pad - pad - arrow, 0), painter)
            let wide = painter.width(of: text)
            let atRight = (columns.all[box.column].align == .end) != columns.mirrored
            // The arrow follows the title in reading order: on its left where the table reads from the right.
            let (before, after) = columns.mirrored ? (arrow, 0.0) : (0.0, arrow)
            let start = atRight ? box.start + box.width - pad - after - wide : box.start + pad + before
            painter.text(
                text, at: CGPoint(x: start, y: (frame.height - line) / 2), ascending == nil ? .muted : .ink)
            guard let ascending else { continue }
            let place = CGRect(
                x: columns.mirrored ? start - gap - icon : start + wide + gap, y: (frame.height - icon) / 2,
                width: icon, height: icon)
            // The arrow points up for ascending: the fold arrow, which points down, turned over. In a column
            // too narrow for it, it ends with the column.
            painter.clipped(to: CGRect(x: box.start, y: 0, width: box.width, height: frame.height)) {
                let arrow = { painter.stroke(Icon.Name.foldArrow.strokes, grid: IconShapes.grid, in: place, .ink) }
                if ascending { painter.flipped(about: place.midY, arrow) } else { arrow() }
            }
        }
    }

    // MARK: Sorting

    private func sort(by column: Int) {
        guard columns.all.indices.contains(column), columns.all[column].sorts else { return }
        let id = columns.all[column].id
        let now = sortedBy.value
        sortedBy.value = TableSort(id, ascending: now?.column == id ? now?.ascending == false : true)
    }

    // MARK: Pointer

    private func reach(_ theme: Theme) -> Double { theme[.sizeTarget] / 2 }

    override func pointerAt(_ point: CGPoint) {
        guard let theme = surface?.look.theme else { return }
        overEdge = columns.edge(near: point.x, reach: reach(theme)) != nil
    }

    override func pointerOver(_ over: Bool) { if !over { overEdge = false } }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        guard let theme = surface?.look.theme else { return }
        close()
        before = columns.kept
        if let column = columns.edge(near: point.x, reach: reach(theme)) {
            drag = .size(column: column, from: columns.width(of: column), at: point.x)
        } else if let column = columns.column(at: point.x) {
            drag = .move(column: column, at: point.x, moved: false)
        }
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        guard let theme = surface?.look.theme else { return }
        switch drag {
        case .size(let column, let from, let at):
            columns.size(column, to: from + (columns.mirrored ? at - point.x : point.x - at), theme)
        case .move(let column, let at, let moved):
            // A pointer that shakes during a click moves no column.
            guard moved || abs(point.x - at) > theme[.space2] else { return }
            drag = .move(column: column, at: at, moved: true)
            if let other = columns.column(at: point.x) { columns.move(column, to: other) }
        case nil: break
        }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        defer { (drag, before) = (nil, nil) }
        guard case .move(let column, _, false) = drag, inside else { return }
        lit = column
        surface?.focus(self)
        sort(by: column)
        changed()
    }

    // A heading says what a click and a drag will do, and its edge what a drag will do there.
    override func told(at point: CGPoint?) -> Told? {
        guard let theme = surface?.look.theme else { return nil }
        let edge = point.flatMap { columns.edge(near: $0.x, reach: reach(theme)) }
        // With the keyboard on the heading row, the heading it is on.
        let over: Int? = if let point { edge ?? columns.column(at: point.x) } else { lit }
        guard let column = over, titles.indices.contains(column) else { return nil }
        let line =
            edge != nil ? Words.headWidthHint : (columns.all[column].sorts ? Words.headSortHint : Words.headMoveHint)
        return Told(name: titles[column].written, key: nil, line: line)
    }

    // Escape while the button is down puts the columns back as they were.
    override var toldWhileHeld: Told? {
        switch drag {
        case .size: Told(name: "", key: nil, line: Words.dropWidth)
        case .move(_, _, true): Told(name: "", key: nil, line: Words.dropColumn)
        default: nil
        }
    }

    override func cancelPress() -> Bool {
        guard drag != nil, let before else { return false }
        columns.put(back: before)
        (drag, self.before) = (nil, nil)
        return true
    }

    // MARK: The menu of the columns

    // "Right-click the heading row to show or hide columns: every column is listed there with a tick."
    override func menu(at point: CGPoint, byKey: Bool) -> Bool {
        if let column = columns.column(at: point.x) { lit = column }
        open(at: CGPoint(x: frame.minX + point.x, y: frame.minY + point.y))
        return true
    }

    private func open(at corner: CGPoint) {
        guard let surface else { return }
        let shown = columns.shown
        let listed = columns.order
        let rows = listed.map { column in
            MenuRow(
                name: titles.indices.contains(column) ? titles[column].written : columns.all[column].title,
                isTicked: shown.contains(column), isOff: shown == [column])
        }
        let node = MenuNode(rows, named: Words.columns, least: 0, highlighted: nil) { [weak self] index in
            guard let self else { return }
            close()
            guard listed.indices.contains(index) else { return }
            columns.toggle(listed[index])
            // Sorted by a column that no longer shows, the rows would stand in an order no heading explains.
            if let now = sortedBy.value, !columns.shown.contains(where: { columns.all[$0].id == now.column }) {
                sortedBy.value = nil
            }
        } close: { [weak self] in
            self?.close()
        }
        menu = node
        surface.focus(self)
        surface.open(node, for: self) { size, _ in CGRect(origin: corner, size: size) }
    }

    private func close() {
        guard isOpen else { return }
        surface?.closeOverlay()
        menu = nil
    }

    override func focusChanged() {
        if surface?.focused !== self { close() }
        changed()
    }

    // MARK: Keys

    override func key(_ key: Key) -> Bool {
        if isOpen, let menu { return menu.key(key) }
        guard let theme = surface?.look.theme else { return false }
        let shown = columns.shown
        guard let place = shown.firstIndex(of: current) else { return false }
        let column = shown[place]
        let plain = Key(key.base)
        if plain == .left || plain == .right {
            let forward = (plain == .right) != columns.mirrored
            switch key.held {
            case []: lit = shown[min(max(place + (forward ? 1 : -1), 0), shown.count - 1)]
            case .option:
                columns.size(column, to: columns.width(of: column) + (forward ? 1 : -1) * theme[.space4], theme)
            case [.option, .shift]: columns.step(column, forward: forward)
            default: return false
            }
            lit = shown.contains(lit) ? lit : column
            columns.reveal(lit)
            changed()
            return true
        }
        switch key {
        case .space, .return, .keypadEnter: sort(by: column)
        case .down:
            let box = columns.box(of: column)
            open(at: CGPoint(x: frame.minX + (box?.start ?? 0), y: frame.maxY))
        default: return false
        }
        return true
    }

    // MARK: Spoken

    // "name, sorted ascending, column heading".
    override var items: [Item] {
        let focused = surface?.focused === self
        return columns.boxes.compactMap { box in
            guard titles.indices.contains(box.column), let shown = shown(box) else { return nil }
            let column = box.column
            let ascending = sorted(column)
            var item = Item(
                .columnHeading(ascending: ascending), name: titles[column].written,
                value: ascending.map { $0 ? Words.sortedAscending : Words.sortedDescending } ?? "",
                box: shown,
                press: columns.all[column].sorts ? { [weak self] in self?.sort(by: column) } : nil)
            item.hasFocus = focused && column == current
            return item
        }
    }
}
