import CoreGraphics

// A release build opens the library to no test, and has no such pages: the budget lines are of a debug build.
#if DEBUG
    @testable import Mullion

    // The collections the budget lines of 100,000 rows are measured on (SPEC section 15), for the tests and for
    // the small program beside this file that shows one of them in a process of its own.

    enum ManyRows {
        static let most = 100_000
        /// The surface a collection is measured on, in points.
        static let size = CGSize(width: 400, height: 600)

        /// The collections that are measured. A sorted table keeps an order of its own beside the app's list.
        static let kinds = ["list", "tree", "table", "sorted table"]

        /// The numbers under 100,000, each once, in no order: what the app holds.
        static func numbers() -> [Int] { (0..<most).map { ($0 * 7919) % most } }

        /// The name of the column a table of numbers sorts by.
        static let sorted = "Number"

        @MainActor private static var columns: [TableColumn<Int>] {
            [
                TableColumn(sorted, sorts: { $0 < $1 }, cell: { Text("\($0)", verbatim: true) }),
                TableColumn("Half", align: .end, cell: { Text("\($0 / 2)", verbatim: true) }),
            ]
        }

        /// A collection of a kind over the app's rows. Every row of the tree is of its first level, so that all of
        /// them show. With `reads`, typing jumps to a row by that text. With `moves`, the rows can be moved, but for
        /// a sorted table's. Three kinds stand beside the four: "list in columns" shows four side by side, each the
        /// size of a small picture, and in "tree of one row" and "tree in its last row" the rows that move stand
        /// inside a row.
        @MainActor static func collection(
            _ kind: String, _ rows: ListValue<Int>, _ sortedBy: Value<TableSort?>?,
            _ reads: (@MainActor (Int) -> String)? = nil, moves: Bool = false
        ) -> any Part {
            switch kind {
            case "list":
                return List(
                    rows, selected: Value<Int?>(nil), named: "Numbers", typeToJump: reads, reorder: moves,
                    row: { Text("\($0)", verbatim: true) })
            case "list in columns":
                return List(
                    rows, selected: Value<Int?>(nil), named: "Numbers", rowHeight: Token("app.size.tall"),
                    columns: Token("app.size.wide"), typeToJump: reads, reorder: moves,
                    row: { Text("\($0)", verbatim: true) })
            case "tree":
                return Tree(
                    rows, holds: { _ in false }, children: { _ in ListValue([]) }, open: Value([]),
                    selected: Value<Int?>(nil), named: "Numbers", typeToJump: reads, reorder: moves,
                    row: { Text("\($0)", verbatim: true) })
            case "tree of one row":
                // Every row stands inside the one row of the first level, which is unfolded.
                let none = ListValue<Int>([])
                return Tree(
                    ListValue([-1]), holds: { $0 < 0 }, children: { $0 < 0 ? rows : none }, open: Value([-1]),
                    selected: Value<Int?>(nil), named: "Numbers", typeToJump: reads, reorder: moves,
                    row: { Text("\($0)", verbatim: true) })
            case "tree in its last row":
                // The last row of the first level is unfolded and holds as many rows as a run of presses moves.
                let (last, none) = (rows.rows.last, ListValue<Int>([]))
                let inside = ListValue((1...121).map { -$0 })
                return Tree(
                    rows, holds: { $0 == last }, children: { $0 == last ? inside : none },
                    open: Value(Set([last].compactMap { $0 })), selected: Value<Int?>(nil), named: "Numbers",
                    typeToJump: reads, reorder: moves, row: { Text("\($0)", verbatim: true) })
            case "sorted table":
                return Table(
                    rows, columns: columns, selected: Value<Int?>(nil),
                    sortedBy: sortedBy ?? Value(TableSort(sorted, ascending: false)), named: "Numbers",
                    typeToJump: reads)
            default:
                return Table(
                    rows, columns: columns, selected: Value<Int?>(nil), sortedBy: sortedBy, named: "Numbers",
                    typeToJump: reads, reorder: moves)
            }
        }

        /// The collection alone on its page, filling it.
        @MainActor static func page(
            _ kind: String, _ rows: ListValue<Int>, sortedBy: Value<TableSort?>? = nil,
            reads: (@MainActor (Int) -> String)? = nil, moves: Bool = false
        ) -> Column {
            Column { collection(kind, rows, sortedBy, reads, moves: moves) }
        }
    }
#endif
