import Foundation

/// Which column a table is sorted by, and which way round (CONTROLS, "Table": "`sortedBy` value").
///
/// ```swift
/// let sortedBy = Value<TableSort?>(TableSort("length", ascending: false))
/// ```
///
/// Cost: a text and one byte.
public struct TableSort: Equatable, Sendable {
    /// The `id` of the column.
    public var column: String
    /// True for the smallest first.
    public var ascending: Bool

    /// Sorted by the column of this `id`.
    public init(_ column: String, ascending: Bool = true) {
        self.column = column
        self.ascending = ascending
    }
}

/// How the cells of a column are edited: the text the user is given to change, and what a row becomes with
/// the text they typed.
///
/// ```swift
/// CellEdit<Clip>(
///     text: { $0.name },
///     take: { clip, typed in typed.isEmpty ? nil : Clip(name: typed, length: clip.length) })
/// ```
///
/// Cost: two closures, called for the one cell that is edited.
public struct CellEdit<T> {
    let text: @MainActor (T) -> String
    let take: @MainActor (T, String) -> T?

    /// - Parameters:
    ///   - text: the text of a row's cell as it is typed, which need not be how the cell shows it.
    ///   - take: the row with what was typed. Nil leaves the row as it is.
    public init(text: @escaping @MainActor (T) -> String, take: @escaping @MainActor (T, String) -> T?) {
        self.text = text
        self.take = take
    }
}

/// One column of a table: "a title, how its cell is drawn, its alignment (numbers to the end), if it sorts,
/// its smallest width" (CONTROLS, "Table").
///
/// ```swift
/// TableColumn<Clip>(
///     "Length", align: .end, width: .fixed(96), sorts: { $0.length < $1.length },
///     cell: { Text($0.lengthText, verbatim: true) })
/// ```
///
/// Cost: its closures; `cell` is called for the rows in view, `sorts` when the table is sorted by it.
public struct TableColumn<T> {
    let id: String
    let title: String
    let align: Align
    let width: Wish
    let smallest: Double?
    let sorts: (@MainActor (T, T) -> Bool)?
    let edit: CellEdit<T>?
    let cell: @MainActor (T) -> [any Part]

    /// - Parameters:
    ///   - title: looked up in the app's strings table, shown in the heading row and spoken as its name.
    ///   - id: the name `TableSort` knows the column by. Left out, it is the title.
    ///   - align: `.end` puts the title and the cells at the end of the column, as numbers stand.
    ///   - width: `.fixed` for a width of its own; any other shares the room that is left with its like.
    ///   - smallest: the smallest width in points, also when the user drags its edge. Never under `size.target`.
    ///   - sorts: true when the first row stands before the second, smallest first. Given, a click on the
    ///     heading sorts by this column, and a second click turns the order round.
    ///   - edit: given, the cells of this column can be edited.
    ///   - cell: the parts of a row's cell.
    public init(
        _ title: String, id: String? = nil, align: Align = .start, width: Wish = .fill, smallest: Double? = nil,
        sorts: (@MainActor (T, T) -> Bool)? = nil, edit: CellEdit<T>? = nil,
        @Parts cell: @escaping @MainActor (T) -> [any Part]
    ) {
        self.id = id ?? title
        self.title = title
        self.align = align
        self.width = width
        self.smallest = smallest
        self.sorts = sorts
        self.edit = edit
        self.cell = cell
    }
}

/// Things with several properties worth comparing (CONTROLS, "Table").
///
/// ```swift
/// let clips = ListValue([Clip(name: "boat scene", length: 252), Clip(name: "intro take 3", length: 48)])
/// let selected = Value<Int?>(nil)
/// let sortedBy = Value<TableSort?>(nil)
///
/// Table(
///     clips,
///     columns: [
///         TableColumn("Name", sorts: { $0.name < $1.name }, cell: { Text($0.name, verbatim: true) }),
///         TableColumn(
///             "Length", align: .end, sorts: { $0.length < $1.length },
///             cell: { Text($0.lengthText, verbatim: true) }),
///     ], selected: selected, sortedBy: sortedBy, named: "clips")
/// ```
///
/// The heading row stays in place while the rows scroll. A click on a heading sorts by its column and a
/// second click turns the order round; the table shows its rows in that order and leaves the list as it is.
/// `selected` holds places in the list, counted from 0, whatever the order. A heading's edge is dragged to
/// size its column, a heading is dragged to move it, and a right-click on the heading row lists every column
/// with a tick, to show or hide it. With the focus on the heading row, the keyboard does the same: left and
/// right go from heading to heading, space sorts, option with an arrow sizes, option and shift with an arrow
/// move, the down arrow opens the list of columns.
///
/// Where a column has an `edit`, the keyboard is on one cell of the row: left and right go from cell to cell,
/// return or a double click starts to edit, return takes what was typed, escape leaves the cell as it was,
/// and tab goes on to the next cell.
///
/// Cost: nodes for the rows in view and two more at each end, each with the cells of the columns that show.
/// While it is sorted, two numbers a row, and the rows are sorted again when the list changes.
public struct Table<T: Equatable>: BuiltIn {
    private let make: @MainActor () -> Node

    /// A table of which one row at most is selected.
    /// - Parameters:
    ///   - columns: the columns, from the first to the last.
    ///   - sortedBy: the column the rows are sorted by. Left out, the table keeps it itself.
    ///   - name: what a screen reader calls the table.
    ///   - rowHeight: a size token for the height of every row; left out, it is `size.row`.
    ///   - typeToJump: how a row reads. Given, typing jumps to the first row that starts with what was typed,
    ///     and letter keys no longer reach the window's commands while the table has the focus.
    ///   - onOpen: called with the row's place in the list on return and on a double click, where the cell
    ///     under them is not edited.
    ///   - reorder: true lets the user move rows while the table is in the list's own order: by dragging
    ///     one, and with the commands "move up" and "move down". A move is one step of undo.
    ///   - onMove: called in place of a move, for an app that makes the change itself, as a step of undo of its own: with the
    ///     places of the rows and the gap they go to, named by the place of the row after it now, from 0 to the count.
    ///     The list is left as it is. The user can move rows then, with `reorder` or without.
    ///   - dragsOut: true lets the user drag rows, in any order of the table, onto a part that takes them
    ///     (`Part.takesDrops`, `CustomPart.dropHint`, `EmptyState.takesRows`). Rows that can be moved can be too.
    ///   - empty: what shows under the heading row while the list holds nothing.
    public init(
        _ rows: ListValue<T>, columns: [TableColumn<T>], selected: Value<Int?>,
        sortedBy: Value<TableSort?>? = nil, named name: String, rowHeight: Token<Double> = .sizeRow,
        typeToJump: (@MainActor (T) -> String)? = nil, onOpen: (@MainActor (Int) -> Void)? = nil,
        reorder: Bool = false, onMove: (@MainActor (IndexSet, Int) -> Void)? = nil, dragsOut: Bool = false,
        @Parts empty: () -> [any Part] = { [] }
    ) {
        let blank = empty()
        make = {
            Self.node(
                rows, .one(selected), sortedBy, name, rowHeight, typeToJump, onOpen, (reorder, dragsOut, onMove),
                columns, blank
            )
        }
    }

    /// A table of which any number of rows can be selected.
    public init(
        _ rows: ListValue<T>, columns: [TableColumn<T>], selected: Value<IndexSet>,
        sortedBy: Value<TableSort?>? = nil, named name: String, rowHeight: Token<Double> = .sizeRow,
        typeToJump: (@MainActor (T) -> String)? = nil, onOpen: (@MainActor (Int) -> Void)? = nil,
        reorder: Bool = false, onMove: (@MainActor (IndexSet, Int) -> Void)? = nil, dragsOut: Bool = false,
        @Parts empty: () -> [any Part] = { [] }
    ) {
        let blank = empty()
        make = {
            Self.node(
                rows, .many(selected), sortedBy, name, rowHeight, typeToJump, onOpen, (reorder, dragsOut, onMove),
                columns,
                blank)
        }
    }

    private static func node(
        _ list: ListValue<T>, _ held: Picked, _ sortedBy: Value<TableSort?>?, _ name: String,
        _ tall: Token<Double>, _ reads: (@MainActor (T) -> String)?, _ onOpen: (@MainActor (Int) -> Void)?,
        _ moving: (within: Bool, out: Bool, told: (@MainActor (IndexSet, Int) -> Void)?), _ listed: [TableColumn<T>],
        _ blank: [any Part]
    ) -> Node {
        // The order of the rows is how the table looks, and no step of the app's undo.
        let sortedBy = sortedBy ?? Value<TableSort?>(nil, undo: false)
        let order = TableOrder(list)
        let columns = TableColumns(
            listed.map {
                TableColumns.Column(
                    id: $0.id, title: $0.title, align: $0.align, width: $0.width.kind, smallest: $0.smallest,
                    sorts: $0.sorts != nil, edits: $0.edit != nil)
            })
        func column(_ cell: Int) -> TableColumn<T>? {
            columns.boxes.indices.contains(cell) ? listed[columns.boxes[cell].column] : nil
        }
        func resort() {
            let now = sortedBy.value
            guard let before = listed.first(where: { $0.id == now?.column })?.sorts, let now else {
                return order.sort(nil)
            }
            order.sort(now.ascending ? before : { before($1, $0) })
        }
        resort()
        let picked = Picked.mapped(held, shown: { order.shown($0) }, held: { order.held($0) })
        var source = RowsNode.Source(
            count: { list.rows.count },
            row: { place in
                guard let thing = order.thing(at: place) else { return [] }
                return [TableCellsNode(columns) { listed[$0].cell(thing).build() }]
            })
        if let reads {
            source.reads = { start, take in order.texts(from: start, reads, take) }
        }
        // "clips, table, 3 rows, 3 columns", then "intro take 3, voice, 00:48, row 2 of 3".
        source.told = { place in
            (.table(columns: columns.boxes.count), Words.row(place + 1, of: list.rows.count))
        }
        let isEdited = listed.contains { $0.edit != nil }
        source.cells = RowsNode.Cells(
            isEdited: { isEdited }, count: { columns.boxes.count },
            span: { cell in
                columns.boxes.indices.contains(cell)
                    ? (columns.left + columns.boxes[cell].start, columns.boxes[cell].width) : nil
            },
            at: { x in
                let found = columns.column(at: x - columns.left)
                return columns.boxes.firstIndex { $0.column == found }
            },
            name: { cell in column(cell)?.title ?? "" },
            text: { place, cell in
                guard let edit = column(cell)?.edit, let thing = order.thing(at: place) else { return nil }
                return edit.text(thing)
            },
            take: { place, cell, typed in
                guard let edit = column(cell)?.edit, let thing = order.thing(at: place),
                    let new = edit.take(thing, typed)
                else { return }
                list.replace(at: order.held(place), with: new)
            },
            reveal: { cell in
                if columns.boxes.indices.contains(cell) { columns.reveal(columns.boxes[cell].column) }
            })
        // Sorted by a column, a row stands where the column puts it: rows move in the list's own order only.
        source.drags = moving.out
        if moving.within || moving.told != nil {
            source.moves = list.moves(when: { !order.isSorted }, onMove: moving.told)
        }
        // "Empty: an empty state (see Messages), never a blank box."
        let none: [any Part] = [EmptyState(Words.noRows)]
        let rows = RowsNode(
            named: name, source, picked: picked, tall: tall, empty: (blank.isEmpty ? none : blank).build())
        if let onOpen { rows.onOpen = { place in onOpen(order.held(place)) } }
        let node = TableNode(columns, head: TableHeadNode(columns, sort: sortedBy), rows: rows)
        node.keeps = order
        rows.watching.append(
            sortedBy.watch { [weak rows] in
                resort()
                rows?.rowsChanged(.all)
            })
        rows.watching.append(
            list.watch { [weak rows] change in
                // The places the app holds are places in its list: they stay on their things, as a list's do.
                var selected = held.rows
                switch change {
                case .added(let range): selected.shift(startingAt: range.lowerBound, by: range.count)
                case .removed(let range):
                    selected.remove(integersIn: range)
                    selected.shift(startingAt: range.upperBound, by: -range.count)
                case .replaced: break
                case .moved(let places, let at):
                    selected = IndexSet(selected.map { ListValue<T>.Change.place($0, after: places, to: at) })
                case .all: selected = selected.filteredIndexSet { $0 < list.rows.count }
                }
                resort()
                // The rows move the keyboard's row with the change themselves.
                if selected != held.rows { rows?.selecting { held.set(selected, lead: nil) } }
                // In an order of its own a changed list stands anew; in the list's order the change is the rows'.
                rows?.rowsChanged(order.isSorted ? .all : change)
            })
        return node
    }

    func node() -> Node { make() }
}
