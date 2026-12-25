# Collections

What you will have at the end: a list, a tree and a table side by side, with rows selected by the pointer and the
keyboard, a table sorted by a heading and edited in its cells, rows that the user moves, and an empty state that
takes rows dragged onto it.

## A complete window

```swift
import Foundation
import Mullion

struct Clip: Equatable {
    let name: String
    let seconds: Int
    var length: String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
}

@main
struct Library: App {
    let kinds = ListValue(["window", "label", "card"])
    let kind = Value(IndexSet(integer: 0))
    let roots = ListValue(["window", "status line"])
    let inside = ["window": ListValue(["title bar", "body"]), "body": ListValue(["list", "stage"])]
    let noRows = ListValue<String>([])
    let open = Value<Set<String>>(["window"])
    let part = Value<String?>(nil)
    let clips = ListValue([Clip(name: "interview", seconds: 252), Clip(name: "intro take 3", seconds: 48)])
    let clip = Value<Int?>(nil)
    let sortedBy = Value<TableSort?>(TableSort("Name"))
    let timeline = ListValue<String>([])
    let placed = Value<Int?>(nil)
    let said = Value("")

    var commands: [Command] {
        [
            Command("kinds.add", name: "Add a kind", key: .command("n"), hint: "Puts a new kind at the end.") {
                kinds.append("kind \(kinds.rows.count + 1)")
            }
        ]
    }

    var columns: [TableColumn<Clip>] {
        let rename = CellEdit<Clip>(
            text: { $0.name },
            take: { clip, typed in typed.isEmpty ? nil : Clip(name: typed, seconds: clip.seconds) })
        return [
            TableColumn("Name", sorts: { $0.name < $1.name }, edit: rename, cell: { Text($0.name, verbatim: true) }),
            TableColumn(
                "Length", align: .end, width: .fixed(72), sorts: { $0.seconds < $1.seconds },
                cell: { Text($0.length, verbatim: true) }),
        ]
    }

    var window: Window {
        Window("library", width: 760, height: 460) {
            Row(gap: .space8, align: .start) {
                List(kinds, selected: kind, named: "Kinds", typeToJump: { $0 }, reorder: true) {
                    Text($0, verbatim: true)
                }
                .menu(Menu(["edit.rowsUp", "edit.rowsDown"]))
                Tree(
                    roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? noRows }, open: open,
                    selected: part, named: "Parts", row: { Text($0, verbatim: true) })
                Table(
                    clips, columns: columns, selected: clip, sortedBy: sortedBy, named: "Clips",
                    onOpen: { said.value = "opened \(clips.rows[$0].name)" }
                )
                .width(.fixed(300))
            }
            .height(.fixed(200))
            List(timeline, selected: placed, named: "Timeline") {
                Text($0, verbatim: true)
            } empty: {
                EmptyState("Nothing on the timeline", "Drag kinds here, or add the selected ones.") {
                    Button("Add the selected kinds") {
                        for row in kind.value { timeline.append(kinds.rows[row]) }
                    }
                }
                .takesRows(hint: "Let go to put the kinds on the timeline.") { collection, rows in
                    guard collection == "Kinds" else { return }
                    for row in rows { timeline.append(kinds.rows[row]) }
                }
            }
        } status: {
            Hint(said)
        }
    }
}
```

Click a kind, then shift-click another: both are selected. Drag a kind to another place, or press ⌥⌘↑ and ⌥⌘↓; ⌘Z
puts it back. Type a letter while the list has the focus: it jumps to the first kind that starts with it. In the
tree, the right and left arrows unfold and fold. Click the table's "Length" heading to sort by length, and again to
turn the order round; press return on a name to edit it. Drag a kind onto the empty timeline: it is put there.

## True of all three

- **Only the rows in view exist.** 100,000 rows cost what 100 cost. Scrolling reuses the rows.
- **Rows are `size.row` tall** unless `rowHeight:` names another size token. All rows of one collection have one
  height.
- **The rows come from a `ListValue`** (`docs/values.md`). A row put in or taken out builds that row at most.
- **A row's parts** come from the closure `row:` (a list or a tree) or from each column's `cell:` (a table). A
  `Text` in a row shows its value as given, not looked up and not re-cased, unless it says `verbatim: false`. The
  examples here write `verbatim: true` all the same; it does no harm.
- **The name** (`named:`) is what a screen reader calls the collection, and what an empty state that takes rows is
  told. There is no default: a collection that is to have no name says `named: ""`.
- **Empty.** `empty:` gives what shows while there are no rows, usually an `EmptyState`. Left out, the collection
  shows a dashed outline and "nothing here yet". Never a blank box.
- **No outline.** The page or the panel round a collection is its edge. Its focus ring goes round the rows.
- **Scrolling.** A collection scrolls by itself, with scroll bars in the theme; a table whose columns need more
  room than it has also scrolls sideways. Inside a `Scroll`, the area moves to show the row the keyboard walks to.
- **A screen reader** is told when the selection changes and when a row of a tree is folded or unfolded.

### Selecting

`selected` is a value. With `Value<Int?>` (a list, a table) or `Value<T?>` (a tree), one row at most is selected;
with `Value<IndexSet>` or `Value<Set<T>>`, any number.

- A click selects. ⌘-click adds or removes one row. Shift-click selects the range. The up and down arrows move;
  with shift they extend. ⌘A selects all.
- A list and a table hold **places** in the app's list, counted from 0. They follow their things when rows are put
  in or taken out, and whatever the table is sorted by. A list that is set anew with `set(_:)` keeps the places
  that were selected, not the things.
- A tree holds **things**, as `open` does: a place in a tree changes with every fold. A thing stands in a tree
  once; two rows that are equal fold and are selected together. A row that a fold takes out of view is no longer
  selected.
- A selected row is filled with `color.solid` and bold while the collection has the focus, and `color.tint` with
  accent text while it does not.
- A row that the app selects is brought into view: set the value to the last place to show the end of a log.
- A selected place under 0 is a mistake in app code; use nil for no row.

`onOpen` is called on return and on a double click: with the row's place in a list and a table, with the thing in a
tree.

### Typing to jump

`typeToJump: (T) -> String` says how a row reads. Given, typing jumps to the first row that starts with what was
typed; after a pause a new word starts. While the collection has the focus, letter keys then no longer reach the
window's commands. Left out, as by default, letters reach the commands.

### Right-click menus

`.menu(Menu([...]))` on a collection gives its rows a menu (`docs/controls.md`, "Menu"). A right click selects the
row under the pointer first, so the menu's commands act on it; with no row under the pointer the menu is for the
selected rows.

### Moving rows

`reorder: true` lets the user move rows: by dragging one, and with the library's commands "move up" (`edit.rowsUp`,
⌥⌘↑) and "move down" (`edit.rowsDown`, ⌥⌘↓) for the rows that are selected. A move changes the `ListValue` and is
one step of undo. A drag moves the row that was pressed; several rows move together with the commands. A table
moves rows only while it shows the list's own order (`sortedBy` nil); a tree moves a row among the rows beside it,
inside the same parent. Known limit: a list does not scroll under a row dragged to its edge; the wheel scrolls it
meanwhile.

### Drops

A drag of rows lands in one of two places: another place in the same collection (`reorder: true`), or an
`EmptyState` that takes rows:

```swift
EmptyState("No clips on the timeline", "Drag clips here, or add them.") {
    Button("Add the selected clips") { addSelected() }
}
.takesRows(hint: "Let go to put the clip on the timeline.") { collection, rows in add(rows) }
```

`takesRows(hint: String, _ take: (String, IndexSet) -> Void) -> EmptyState`. Only rows of a collection made with
`reorder: true` can be dragged out. While they are over it, the whole area takes them, its outline turns to
`color.accent`, and the status line's hint says `hint`. On letting go, `take` is told the `named:` of the
collection the rows came from and their places in its list, also for a sorted table. The rows stay where they
were: the app does the rest. Rows dragged back off the area leave it, and letting go there drops nothing. Rows of a
tree are not taken. A drag is never the only way: give the area a button too; an area that takes rows without a
button is a mistake. There is no drag between apps, no drop of files, and no other part that takes a drop.

## List

```swift
let tasks = ListValue(["write the spec", "measure on the mac"])
let selected = Value<Int?>(nil)

List(tasks, selected: selected, named: "Tasks") { task in
    Text(task, verbatim: true)
} empty: {
    Text("No tasks yet. Add one below.", rank: .muted)
}
```

`List(_ rows: ListValue<T>, selected: Value<Int?>, named: String, rowHeight: Token<Double> = .sizeRow,
typeToJump: ((T) -> String)? = nil, onOpen: ((Int) -> Void)? = nil, reorder: Bool = false, row: (T) -> parts,
empty: () -> parts = { [] })`, and the same with `selected: Value<IndexSet>`. `T` is `Equatable`. A set of things
in one column; a row is usually a text, a note at its end, an icon at its start:

```swift
List(kinds, selected: kind, named: "Kinds") { kind in
    Icon(.folder)
    Text(kind.name, verbatim: true)
    Spacer()
    Text("\(kind.count)", rank: .muted, verbatim: true)
}
```

Spoken: "kinds, list, 4 items", then each row with its place and whether it is selected.

## Tree

```swift
let roots = ListValue(["window", "status line"])
let inside = ["window": ListValue(["title bar", "body"])]
let noRows = ListValue<String>([])
let open = Value<Set<String>>(["window"])
let selected = Value<String?>(nil)

Tree(roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? noRows }, open: open, selected: selected,
     named: "Parts", row: { Text($0, verbatim: true) })
```

`Tree(_ roots: ListValue<T>, holds: (T) -> Bool, children: (T) -> ListValue<T>, open: Value<Set<T>>, selected:
Value<T?>, named: String, rowHeight: Token<Double> = .sizeRow, typeToJump: ((T) -> String)? = nil, onOpen:
((T) -> Void)? = nil, reorder: Bool = false, row: (T) -> parts, empty: () -> parts = { [] })`, and the same with
`selected: Value<Set<T>>`. `T` is `Hashable`. Things inside things: folders, the parts of an element.

- `holds` says whether a row has rows inside it, and so a fold arrow. It is asked for every row that could show and
  should cost nothing.
- `children` gives the rows inside a row, as a `ListValue`. It is asked when the row is unfolded, never before.
  Keep each row's children in a list of the app's (as the dictionary above), so that a change to it shows; return
  an empty list for a row with none.
- `open` holds the rows that are unfolded. The app may set it; the tree follows.
- Each level is indented by one step. The fold arrow is at the row's start, in the same spot folded or open;
  folded, it points along the reading direction, open, down. A
  click on the arrow folds; a click on the row selects. Right unfolds a row or goes to its first child; left folds
  it or goes to its parent. With option, the arrow does the same for everything below.

Spoken: "title bar, level 2, expanded, 2 of 3".

## Table

```swift
let sortedBy = Value<TableSort?>(TableSort("Length", ascending: false))

Table(clips, columns: [
    TableColumn("Name", sorts: { $0.name < $1.name }, cell: { Text($0.name, verbatim: true) }),
    TableColumn("Length", align: .end, width: .fixed(72), sorts: { $0.seconds < $1.seconds },
                cell: { Text($0.length, verbatim: true) }),
], selected: clip, sortedBy: sortedBy, named: "Clips")
```

`Table(_ rows: ListValue<T>, columns: [TableColumn<T>], selected: Value<Int?>, sortedBy: Value<TableSort?>? = nil,
named: String, rowHeight: Token<Double> = .sizeRow, typeToJump: ((T) -> String)? = nil, onOpen: ((Int) ->
Void)? = nil, reorder: Bool = false, empty: () -> parts = { [] })`, and the same with `selected: Value<IndexSet>`.
`T` is `Equatable`. Things with several properties worth comparing.

### Columns

`TableColumn(_ title: String, id: String? = nil, align: Align = .start, width: Wish = .fill, smallest: Double? = nil,
sorts: ((T, T) -> Bool)? = nil, edit: CellEdit<T>? = nil, cell: (T) -> parts)`:

| Parameter | What it does |
|---|---|
| `title` | Shown in the heading row and spoken as the column's name. |
| `id` | The name a `TableSort` knows the column by. Left out, it is the title. |
| `align` | `.end` puts the title and the cells at the end of the column, as numbers stand. |
| `width` | `.fixed(…)` for a width of its own; `.fill` (the default) shares the room that is left with the other columns that fill. |
| `smallest` | The smallest width in points, also when the user drags its edge. Never under `size.target`. |
| `sorts` | True when the first row stands before the second, smallest first. Given, a click on the heading sorts by this column. |
| `edit` | Given, the cells of this column can be edited. |
| `cell` | The parts of a row's cell. |

The heading row stays in place while rows scroll. The user drags a heading's edge to size its column, drags a
heading to move the column, and right-clicks the heading row for a list of every column with a tick, to show or
hide it. The last column that shows cannot be hidden. The order, the widths the user gave and what is hidden last
as long as the table does; they are not kept in the settings.

With the focus on the heading row (it is one stop of the tab key), left and right go from heading to heading, space
or return sorts, option with an arrow sizes the column, option and shift with an arrow moves it, and the down arrow
opens the list of the columns. Escape while a heading is dragged puts the columns back.

### Sorting

A click on a heading whose column `sorts` sorts the rows by it; a second click turns the order round. The sorted
column shows an arrow. The table shows its rows in that order and leaves the app's list as it is; rows that compare
equal keep the list's order. `selected` still holds places in the list.

`sortedBy` is the column it is sorted by: `TableSort(_ column: String, ascending: Bool = true)`, with `column` the
column's `id` (or title) and `ascending` true for the smallest first; nil for the list's own order. Given, the app
reads and sets it, and the table follows; left out, the table keeps it itself. Its two members, `column` and
`ascending`, can be read and set.

### Editing

```swift
let rename = CellEdit<Clip>(
    text: { $0.name },
    take: { clip, typed in typed.isEmpty ? nil : Clip(name: typed, seconds: clip.seconds) })
```

`CellEdit(text: (T) -> String, take: (T, String) -> T?)`: `text` is the text of a row's cell as it is typed, which
need not be how the cell shows it; `take` is the row with what was typed, or nil to leave the row as it is. The
table puts the new row in the place of the old one in the list, as one step of undo.

Where a column has an `edit`, the keyboard is on one cell of the row, with an outline; left and right move from
cell to cell. Return or a double click starts to edit; return takes what was typed, and so do leaving the table, a
press elsewhere in it, a scroll and the row leaving the view; escape leaves the cell as it was. Tab goes to the next
cell that can be edited, also in the next row. Return or a double click on a cell that cannot be edited opens the row
(`onOpen`).

Spoken: "clips, table, 3 rows, 2 columns", then "intro take 3, 0:48, row 2 of 3". A heading: "name, sorted
ascending, column heading".

## Types on this page

`List`, `Tree`, `Table`, `TableColumn`, `TableSort`, `CellEdit`, and `EmptyState.takesRows(hint:_:)`.

Cost: nodes for the rows in view and two more at each end, whatever the collection holds. A tree keeps, for every
row that could be scrolled to, its thing and 2 bytes. A sorted table keeps two numbers a row and sorts again when
the list changes. `docs/resources.md` has the numbers.
