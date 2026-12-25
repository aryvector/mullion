import Foundation
import Mullion

/// The demo's page of collections (CONTROLS, "Collections"): a list, a tree and a table side by side, then a
/// list with nothing in it and a list of 100,000 rows.
@MainActor struct ListsPage {
    private let kinds = ListValue(DemoData.kinds)
    private let kind = Value(IndexSet(integer: 1))
    private let roots = ListValue(DemoData.partRoots)
    private let inside = DemoData.partsInside.mapValues { ListValue($0) }
    private let leaf = ListValue<String>([])
    private let open = Value<Set<String>>(DemoData.partsOpen)
    private let part = Value<String?>(DemoData.partSelected)
    private let clips = ListValue(DemoData.clips)
    private let clip = Value<Int?>(1)
    private let sortedBy = Value<TableSort?>(TableSort("Name"))
    private let tasks = ListValue<String>([])
    private let task = Value<Int?>(nil)
    private let many = ListValue(Array(1...DemoData.manyRows))
    private let one = Value<Int?>(nil)

    /// The page's command, for the app to hand to the library: what a command changes, ⌘Z puts back.
    var commands: [Command] {
        [
            Command("task.add", name: "Add a task", hint: "Adds a task to the list.") { [tasks] in
                tasks.append("task \(tasks.rows.count + 1)")
            }
        ]
    }

    private var columns: [TableColumn<DemoData.Clip>] {
        let rename = CellEdit<DemoData.Clip>(
            text: { $0.name },
            take: { clip, typed in
                typed.isEmpty ? nil : DemoData.Clip(name: typed, kind: clip.kind, seconds: clip.seconds)
            })
        return [
            TableColumn(
                "Name", sorts: { $0.name < $1.name }, edit: rename, cell: { Text($0.name, verbatim: true) }),
            TableColumn(
                "Kind", width: .fixed(DemoData.kindWidth), sorts: { $0.kind < $1.kind },
                cell: { Text($0.kind, rank: .muted, verbatim: true) }),
            TableColumn(
                "Length", align: .end, width: .fixed(DemoData.lengthWidth), sorts: { $0.seconds < $1.seconds },
                cell: { Text($0.length, verbatim: true) }),
        ]
    }

    var page: any Part {
        Column {
            Heading("collections")
            // A wide gap: at the largest text each collection is as narrow as its caption, and the three
            // captions must not read as one line.
            Row(gap: .space8, align: .start) {
                Column {
                    Text("List: drag a row to move it", rank: .muted, size: .textSmall)
                    List(
                        kinds, selected: kind, named: "Kinds", typeToJump: { $0.name }, reorder: true,
                        row: { kind in
                            Text(kind.name, verbatim: true)
                            Spacer()
                            Text("\(kind.count)", rank: .muted, verbatim: true)
                        }
                    )
                    .menu(Menu([.command("edit.rowsUp"), .command("edit.rowsDown")]))
                }
                Column {
                    Text("Tree: the arrow stays put", rank: .muted, size: .textSmall)
                    Tree(
                        roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? leaf }, open: open,
                        selected: part, named: "Parts", row: { Text($0, verbatim: true) })
                }
                Column {
                    Text("Table: return edits a name", rank: .muted, size: .textSmall)
                    Table(clips, columns: columns, selected: clip, sortedBy: sortedBy, named: "Clips")
                }
                .width(.fixed(DemoData.tableWidth))
            }
            .height(.fixed(DemoData.collectionHeight))
            Heading("empty, and 100,000 rows", level: 2)
            Row(align: .start) {
                List(tasks, selected: task, named: "Tasks") {
                    Text($0, verbatim: true)
                } empty: {
                    // The empty area takes kinds dragged onto it; its button is the way without a drag.
                    EmptyState("No tasks yet", "Tasks you add show here.") {
                        Button(command: "task.add")
                    }
                    .takesRows(hint: "Let go to add a task for each kind.") { [kinds, tasks] _, places in
                        for place in places where kinds.rows.indices.contains(place) {
                            tasks.append("task for \(kinds.rows[place].name)")
                        }
                    }
                }
                List(many, selected: one, named: "Numbers") { Text("row \($0)", verbatim: true) }
            }
        }
    }
}
