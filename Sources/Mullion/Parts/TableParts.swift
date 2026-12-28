import CoreGraphics
import Foundation

/// The cells of one row of a table, each in the place of its column.
@MainActor final class TableCellsNode: Node {
    private let columns: TableColumns
    private let make: @MainActor (Int) -> [Node]
    /// The cells that were made, by column. A column that is hidden has none.
    private var cells: [Int: LineNode] = [:]
    /// The cell, counted among the columns that show, whose content gives way to the text view while it is
    /// typed in.
    var blanked: Int? {
        didSet { if blanked != oldValue { changed() } }
    }

    init(_ columns: TableColumns, make: @escaping @MainActor (Int) -> [Node]) {
        self.columns = columns
        self.make = make
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func ask(_ pass: LayoutPass) -> Request {
        let theme = pass.theme
        let shown = columns.boxes.enumerated().filter { $0.offset != blanked }.map(\.element)
        for column in cells.keys where !shown.contains(where: { $0.column == column }) { cells[column] = nil }
        for box in shown where cells[box.column] == nil {
            // A cell's one text takes the cell's width, so that it is cut with "…" at its column's edge;
            // whatever else a cell holds is clipped there. Nothing lies over the next column.
            let made = make(box.column)
            let text = made.count == 1 ? made[0] as? TextNode : nil
            if let text, text.wish.width == nil { text.wish.width = .fill }
            let cell = LineNode(.across, gap: .space2, align: .center)
            cell.cuts = text == nil
            cell.hold(made)
            cells[box.column] = cell
        }
        // The cells are in the tree before they are measured: a text is measured with the look of its surface.
        let held = shown.compactMap { cells[$0.column] }
        if held.count != children.count || !zip(held, children).allSatisfy({ $0 === $1 }) { hold(held) }
        var tall = 0.0
        let offered = pass.room
        for box in shown {
            pass.room = max(box.width - theme[RowNode.inset] - theme[RowNode.inset], 0)
            tall = max(tall, cells[box.column]?.measure(pass).wanted.height ?? 0)
        }
        pass.room = offered
        return Request(least: CGSize(width: 0, height: tall), wanted: CGSize(width: 0, height: tall))
    }

    // "Its alignment (numbers to the end)."
    override func arrange(_ pass: LayoutPass) {
        let pad = pass.theme[RowNode.inset]
        for box in columns.boxes {
            guard let cell = cells[box.column], children.contains(where: { $0 === cell }) else { continue }
            let room = max(box.width - pad - pad, 0)
            let wide = min(cell.request.wanted.width, room)
            let start = columns.left + box.start + pad
            let atRight = (columns.all[box.column].align == .end) != pass.mirrored
            let x = atRight ? start + room - wide : start
            cell.place(in: CGRect(x: x, y: frame.minY, width: wide, height: frame.height), pass)
        }
    }
}

/// A table: its heading row, which stays in place, over its rows, which scroll (CONTROLS, "Table").
@MainActor final class TableNode: Node {
    let columns: TableColumns
    let head: TableHeadNode
    let rows: RowsNode
    /// The bar of columns that need more room than the table has.
    private lazy var bar = ScrollBarNode(.across) { [weak self] in self?.slide(to: $0) }
    /// How much of the columns lies before the table's left edge, whichever side the first column stands at.
    private var hidden: Double {
        columns.mirrored ? max(columns.total - columns.room, 0) - columns.shift : columns.shift
    }
    /// What makes the rows and keeps their order, which lives as long as the table does.
    var keeps: AnyObject?

    init(_ columns: TableColumns, head: TableHeadNode, rows: RowsNode) {
        self.columns = columns
        self.head = head
        self.rows = rows
        super.init()
        hold([head, rows, bar])
        columns.changed = { [weak self] in self?.placeColumns() }
    }

    // The heading row and the rows each cut what is theirs; the table cuts nothing, so that the focus ring of
    // either shows whole.
    override func ownWish() -> Pair<Wish.Kind> {
        Pair(width: .fill, height: surface?.laysOutABlock == true ? .hug : .fill)
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let (top, under) = (head.measure(pass), rows.measure(pass))
        return Request(
            least: CGSize(
                width: max(top.least.width, under.least.width), height: top.least.height + under.least.height),
            wanted: CGSize(
                width: max(top.wanted.width, under.wanted.width), height: top.wanted.height + under.wanted.height))
    }

    override func arrange(_ pass: LayoutPass) {
        let before = columns.boxes
        columns.settle(width: frame.width, left: frame.minX, pass)
        // The titles move with the columns, also where the heading row keeps its box.
        if columns.boxes != before { head.changed() }
        let tall = min(head.request.wanted.height, frame.height)
        head.place(in: CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: tall), pass)
        rows.place(
            in: CGRect(x: frame.minX, y: frame.minY + tall, width: frame.width, height: frame.height - tall), pass)
        bar.fit(in: frame, content: columns.total, offset: hidden, pass)
    }

    @discardableResult private func slide(to left: Double) -> Bool {
        let moved = columns.slide(to: columns.mirrored ? max(columns.total - columns.room, 0) - left : left)
        if moved { bar.scrolled() }
        return moved
    }

    // shortcut: a scroll that moved the rows is used up by them, so one that goes both ways at once moves
    // the rows only; the sideways part is passed on once someone misses it.
    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        distance.width != 0 && slide(to: hidden - distance.width)
    }

    // Left and right, where neither a cell nor a heading took them.
    override func areaKey(_ key: Key) -> Bool {
        guard key == .left || key == .right, let surface else { return false }
        return slide(to: hidden + (key == .right ? 1 : -1) * surface.look.theme[.sizeRow])
    }

    override func pointerIsOverArea(_ over: Bool) -> Bool {
        bar.areaHasPointer(over)
        return true
    }

    /// The columns were sized, moved, shown or hidden: they are placed again, and the cells of the rows in
    /// view with them, without a layout of the window.
    private func placeColumns() {
        guard let surface else { return }
        let pass = LayoutPass(theme: surface.look.theme, scale: surface.scale, mirrored: surface.mirrored, view: frame)
        columns.settle(width: frame.width, left: frame.minX, pass)
        bar.fit(in: frame, content: columns.total, offset: hidden, pass)
        head.changed()
        rows.relay()
        surface.itemsChanged()
    }
}

/// The rows of a table in the order they show: the app's own, or sorted by a column. The app's list is left
/// as it is, and `selected` holds places in that list.
@MainActor final class TableOrder<T: Equatable> {
    let list: ListValue<T>
    /// For each place that shows, the place in the list; and the other way round. Nil while the rows show
    /// in the list's own order.
    private var order: [Int]?
    private var shownAt: [Int]?

    init(_ list: ListValue<T>) { self.list = list }

    var isSorted: Bool { order != nil }

    func held(_ shown: Int) -> Int {
        guard let order, order.indices.contains(shown) else { return shown }
        return order[shown]
    }
    func shown(_ held: Int) -> Int { shownAt.map { $0.indices.contains(held) ? $0[held] : held } ?? held }
    func held(_ shown: IndexSet) -> IndexSet { order == nil ? shown : IndexSet(shown.map { held($0) }) }
    func shown(_ held: IndexSet) -> IndexSet { order == nil ? held : IndexSet(held.map { shown($0) }) }

    func thing(at shown: Int) -> T? {
        let place = held(shown)
        return list.rows.indices.contains(place) ? list.rows[place] : nil
    }

    /// Hands the texts of the things from a place that shows on to `take`, in the order they show, until it
    /// answers false. A place that holds no thing reads as nothing, as `thing(at:)` gives it.
    func texts(from start: Int, _ reads: (T) -> String, _ take: (String) -> Bool) {
        let rows = list.rows
        guard let order else {
            for thing in rows.dropFirst(start) { guard take(reads(thing)) else { return } }
            return
        }
        for place in order.dropFirst(start) {
            guard take(rows.indices.contains(place) ? reads(rows[place]) : "") else { return }
        }
    }

    /// Puts the rows in the order `before` gives, or back in the list's own. Rows that are equal for
    /// `before` keep the order the list has them in.
    func sort(_ before: (@MainActor (T, T) -> Bool)?) {
        guard let before else {
            (order, shownAt) = (nil, nil)
            return
        }
        let rows = list.rows
        let sorted = Self.sorted(rows.count) { before(rows[$0], rows[$1]) }
        var places = [Int](repeating: 0, count: sorted.count)
        for (shown, held) in sorted.enumerated() { places[held] = shown }
        (order, shownAt) = (sorted, places)
    }

    /// The numbers from nought up to `count` in the order `before` gives, and those it calls equal in their
    /// own. A merge that asks `before` once for each pair it holds against each other: the system's sort
    /// gives no word on equal rows, and made to keep them by their places it asked the app twice for most
    /// pairs (measured with 100,000 rows: 53 ms of a click on a heading, in an optimised build).
    private static func sorted(_ count: Int, _ before: (Int, Int) -> Bool) -> [Int] {
        var (from, into) = (Array(0..<count), [Int](repeating: 0, count: count))
        var width = 1
        while width < count {
            from.withUnsafeBufferPointer { from in
                into.withUnsafeMutableBufferPointer { into in
                    var start = 0
                    while start < count {
                        let (middle, end) = (min(start + width, count), min(start + 2 * width, count))
                        var (left, right, place) = (start, middle, start)
                        while left < middle, right < end {
                            // The one from the right goes first only when it is before: equal ones keep
                            // their order.
                            if before(from[right], from[left]) {
                                into[place] = from[right]
                                right += 1
                            } else {
                                into[place] = from[left]
                                left += 1
                            }
                            place += 1
                        }
                        while left < middle {
                            into[place] = from[left]
                            (left, place) = (left + 1, place + 1)
                        }
                        while right < end {
                            into[place] = from[right]
                            (right, place) = (right + 1, place + 1)
                        }
                        start = end
                    }
                }
            }
            swap(&from, &into)
            width *= 2
        }
        return from
    }
}
