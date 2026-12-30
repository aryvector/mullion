import Foundation

/// A set of things in one column (CONTROLS, "List").
///
/// ```swift
/// let tasks = ListValue(["write the spec", "measure on the mac"])
/// let selected = Value<Int?>(nil)
///
/// List(tasks, selected: selected, named: "tasks") { task in
///     Text(task, verbatim: true)
/// } empty: {
///     Text("No tasks yet. Add one below.", rank: .muted)
/// }
/// ```
///
/// A click selects a row, the arrow keys move, return or a double click calls `onOpen`. With a
/// `Value<IndexSet>` for `selected` any number of rows can be selected: command-click adds or removes one,
/// shift-click and shift with an arrow select a range, command-A selects all. `selected` holds places in the
/// list, counted from 0, and follows its things when rows are put in or taken out.
///
/// Cost: nodes for the rows in view and two more at each end, whatever the list holds; a scroll places those
/// and draws the list's own area; a row put in or taken out builds that row at most.
public struct List<T: Equatable>: BuiltIn {
    private let make: @MainActor () -> Node

    /// A list of which one row at most is selected.
    /// - Parameters:
    ///   - name: what a screen reader calls the list.
    ///   - rowHeight: a size token for the height of every row; left out, it is `size.row`.
    ///   - columns: a size token for the least width of one thing. Given, as many stand side by side as the width has room
    ///     for, such as presets shown as small pictures, and left and right go from one to the next.
    ///   - typeToJump: how a row reads. Given, typing jumps to the first row that starts with what was typed,
    ///     and letter keys no longer reach the window's commands while the list has the focus.
    ///   - onOpen: called with the row's place on return and on a double click.
    ///   - reorder: true lets the user move rows: by dragging one, and with the commands "move up" and
    ///     "move down" for the rows that are selected. A move is one step of undo.
    ///   - onMove: called in place of a move, for an app that makes the change itself, as a step of undo of its own: with the
    ///     places of the rows and the gap they go to, named by the place of the row after it now, from 0 to the count.
    ///     The list is left as it is. The user can move rows then, with `reorder` or without.
    ///   - dragsOut: true lets the user drag rows onto a part that takes them (`Part.takesDrops`,
    ///     `CustomPart.dropHint`, `EmptyState.takesRows`), also one that another row of the list holds, such as a folder.
    ///     Rows that can be moved can be dragged out of the list too.
    ///   - row: the parts of one row.
    ///   - empty: what shows while the list holds nothing.
    public init(
        _ rows: ListValue<T>, selected: Value<Int?>, named name: String, rowHeight: Token<Double> = .sizeRow,
        columns: Token<Double>? = nil,
        typeToJump: (@MainActor (T) -> String)? = nil, onOpen: (@MainActor (Int) -> Void)? = nil,
        reorder: Bool = false, onMove: (@MainActor (IndexSet, Int) -> Void)? = nil, dragsOut: Bool = false,
        @Parts row: @escaping @MainActor (T) -> [any Part],
        @Parts empty: () -> [any Part] = { [] }
    ) {
        let blank = empty()
        make = {
            Self.node(
                rows, .one(selected), name, (rowHeight, columns), typeToJump, onOpen, (reorder, dragsOut, onMove), row,
                blank)
        }
    }

    /// A list of which any number of rows can be selected.
    public init(
        _ rows: ListValue<T>, selected: Value<IndexSet>, named name: String,
        rowHeight: Token<Double> = .sizeRow, columns: Token<Double>? = nil,
        typeToJump: (@MainActor (T) -> String)? = nil,
        onOpen: (@MainActor (Int) -> Void)? = nil, reorder: Bool = false,
        onMove: (@MainActor (IndexSet, Int) -> Void)? = nil, dragsOut: Bool = false,
        @Parts row: @escaping @MainActor (T) -> [any Part], @Parts empty: () -> [any Part] = { [] }
    ) {
        let blank = empty()
        make = {
            Self.node(
                rows, .many(selected), name, (rowHeight, columns), typeToJump, onOpen, (reorder, dragsOut, onMove), row,
                blank)
        }
    }

    private static func node(
        _ rows: ListValue<T>, _ picked: Picked, _ name: String, _ size: (tall: Token<Double>, least: Token<Double>?),
        _ reads: (@MainActor (T) -> String)?, _ onOpen: (@MainActor (Int) -> Void)?,
        _ moving: (within: Bool, out: Bool, told: (@MainActor (IndexSet, Int) -> Void)?),
        _ row: @escaping @MainActor (T) -> [any Part], _ blank: [any Part]
    ) -> Node {
        // "Empty: an empty state (see Messages), never a blank box."
        let none: [any Part] = [EmptyState(Words.noRows)]
        var source = RowsNode.Source(
            count: { rows.rows.count },
            row: { place in rows.rows.indices.contains(place) ? row(rows.rows[place]).build() : [] })
        if let reads {
            source.reads = { start, take in
                for thing in rows.rows.dropFirst(start) { guard take(reads(thing)) else { return } }
            }
        }
        source.drags = moving.out
        if moving.within || moving.told != nil { source.moves = rows.moves(onMove: moving.told) }
        let empty = (blank.isEmpty ? none : blank).build()
        let node = RowsNode(named: name, source, picked: picked, tall: size.tall, columns: size.least, empty: empty)
        node.onOpen = onOpen
        node.watching.append(
            rows.watch { [weak node] in node?.rowsChanged($0) })
        return node
    }

    /// The same list with something more given to its rows.
    init(from list: List<T>, _ more: @escaping @MainActor (RowsNode) -> Void) {
        make = {
            let node = list.make()
            if let rows = node as? RowsNode { more(rows) }
            return node
        }
    }

    func node() -> Node { make() }
}
