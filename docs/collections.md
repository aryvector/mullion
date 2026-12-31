# Collections

A list, a tree and a table show the rows of a [`ListValue`](values.md#listvalue). The user selects, sorts, edits and moves
them with the pointer or the keyboard.

```swift
let tasks = ListValue(["write the spec", "measure on the mac"])
let selected = Value<Int?>(nil)

List(tasks, selected: selected, named: "Tasks") { task in
    Text(task, verbatim: true)
} empty: {
    Text("No tasks yet. Add one below.", rank: .muted)
}
```

## List

`List(_ rows: ListValue<T>, selected: Value<Int?>, named: String, rowHeight: Token<Double> = .sizeRow,
columns: Token<Double>? = nil, typeToJump: ((T) -> String)? = nil, onOpen: ((Int) -> Void)? = nil, reorder: Bool = false,
onMove: ((IndexSet, Int) -> Void)? = nil, dragsOut: Bool = false,
row: (T) -> parts, empty: () -> parts = { [] })`, and the same with `selected: Value<IndexSet>`. `T` is `Equatable`.

A list shows things in one column. A row is usually a text, with an icon at its start or a note at its end:

```swift
List(kinds, selected: kind, named: "Kinds") { kind in
    Icon(.folder)
    Text(kind.name, verbatim: true)
    Spacer()
    Text("\(kind.count)", rank: .muted, verbatim: true)
}
```

A screen reader says "kinds, list, 4 items", then each row with its place and whether it is selected.

**Things side by side.** With `columns`, the least width of one thing, a list shows as many side by side as its width has room
for. Use it for small pictures of presets:

```swift
List(presets, selected: preset, named: "Presets", rowHeight: Token("app.size.preset.tall"),
     columns: Token("app.size.preset.wide")) { preset in
    Column {
        Picture(preset.small)
        Text(preset.name, verbatim: true)
    }
}
```

The two sizes are [names of your own](tokens-and-themes.md#add-names-of-your-own). The things of a line share its width
equally. Left and right go from one to the next, up and down from line to line. All else is as in any list.

### Names typed in their rows

`List.takesNames(asks: Value<Int?>? = nil, _ take: (Int, String) -> Void)` lets the user type the name of a thing in its row.
In the row, `RowName(_ name: String, rank: Rank = .ink, bold: Bool = false, cut: Text.Cut = .end)` marks where the name stands:

```swift
let asksForName = Value<Int?>(nil, undo: false)

List(folders, selected: folder, named: "Folders") { folder in
    Icon(.folder)
    RowName(folder.name)
    Text("\(folder.files)", rank: .muted, verbatim: true)
}
.takesNames(asks: asksForName) { row, name in folders.replace(at: row, with: Folder(name)) }

// in the command "new folder":
folders.append(Folder("New folder"))
asksForName.value = folders.rows.count - 1
```

- Return begins the typing, and so does a click on the name of the one row that is selected. The name is selected whole.
- `asks` begins it from the app. The row is selected and brought into view, and the value goes back to nil by itself.
- Return takes the new name, and so does leaving the row. Escape keeps the old one. Tab takes it and leaves the list. `take` gets
  the row's place and the name; what it changes is one step of undo, "Rename". It does not get an empty name, or the one the row
  had. Whether two rows may have one name is for the app to say.
- With `onOpen`, a double click opens the row and return types the name; ⌘↓ opens the row from the keyboard. The click on the
  name then waits as long as a double click may take. A row without a `RowName` is opened by return.
- A `RowName` takes the room the other parts of the row leave. Without `takesNames` it is a text.

Write `takesNames` directly after the list, before `width`, `menu` and the like. A screen reader is offered "Rename" for the row.

A tree does the same with things in place of places: `Tree.takesNames(asks: Value<T?>? = nil, _ take: (T, String) -> Void)`.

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
((T) -> Void)? = nil, reorder: Bool = false, onMove: (([T], Int, T?) -> Void)? = nil, row: (T) -> parts, empty: () -> parts = { [] })`, and the same with
`selected: Value<Set<T>>`. `T` is `Hashable`.

A tree shows things inside things, such as folders.

- `holds` says whether a row has rows inside it, and so a fold arrow. It is asked for every row that could show: keep it cheap.
- `children` gives the rows inside a row, or an empty list. It is asked only when the row is unfolded. Keep each row's
  children in a list of the app's, as in the dictionary above, so that a change to it shows.
- `open` holds the rows that are unfolded. You may set it, and the tree follows.

Each level is indented by one step. The fold arrow stays at the row's start. It points down when open, and along the reading
direction when folded.

A click on the arrow folds, a click on the row selects. The right key unfolds a row or goes to its first child, the left key
folds it or goes to its parent. With option, they do the same for everything below.

A screen reader says "title bar, level 2, expanded, 2 of 3".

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
Void)? = nil, reorder: Bool = false, onMove: ((IndexSet, Int) -> Void)? = nil, dragsOut: Bool = false, empty: () -> parts =
{ [] })`, and the same with `selected: Value<IndexSet>`.
`T` is `Equatable`.

A table compares things by several properties. A screen reader says "clips, table, 3 rows, 2 columns", then
"intro take 3, 0:48, row 2 of 3", and for a heading "name, sorted ascending, column heading".

### Columns

`TableColumn(_ title: String, id: String? = nil, align: Align = .start, width: Wish = .fill, smallest: Double? = nil,
sorts: ((T, T) -> Bool)? = nil, edit: CellEdit<T>? = nil, cell: (T) -> parts)`

| Parameter | What it does |
|---|---|
| `title` | Shown in the heading row and spoken as the column's name. |
| `id` | The name a `TableSort` knows the column by. Left out, it is the title. |
| `align` | `.end` puts the title and the cells at the end of the column, as numbers stand. |
| `width` | `.fixed(…)` for a width of its own. `.fill` shares the room that is left with the other columns that fill. |
| `smallest` | The smallest width in points, also when the user drags its edge. Never under `size.target`. |
| `sorts` | True when the first row stands before the second, smallest first. Given, a click on the heading sorts by this column. |
| `edit` | Given, the cells of this column can be edited. |
| `cell` | The parts of a row's cell. |

The heading row stays in place while the rows scroll. It is one stop of the tab key.

| To | With the pointer | With the focus on the heading row |
|---|---|---|
| go from heading to heading | | left and right |
| sort | click a heading | space or return |
| size a column | drag the heading's edge | option with an arrow |
| move a column | drag the heading | option and shift with an arrow |
| show or hide columns | right-click the heading row for a list of them with ticks | the down arrow opens the list |

Escape while a heading is dragged puts the columns back. The last column that shows cannot be hidden. The order, the
widths and what is hidden last as long as the table does. They are not kept in the settings.

### Sorting

A click on the heading of a column with `sorts` sorts the rows by it, and a second click turns the order round. The sorted
column shows an arrow. Your list stays as it is. `selected` still holds places in it, and rows that compare equal keep its order.

`sortedBy` holds the column the table is sorted by, or nil for the list's own order. You may read and set it, and the table
follows. Left out, the table keeps it itself.

`TableSort(_ column: String, ascending: Bool = true)` names the column by its `id` (or title). `ascending` is true for the
smallest first. Both members, `column` and `ascending`, can be read and set.

### Editing

```swift
let rename = CellEdit<Clip>(
    text: { $0.name },
    take: { clip, typed in typed.isEmpty ? nil : Clip(name: typed, seconds: clip.seconds) })
```

`CellEdit(text: (T) -> String, take: (T, String) -> T?)` goes into a column's `edit`.

- `text` is the text of the cell as it is typed, which need not be how the cell shows it.
- `take` gives the row with what was typed, or nil to leave the row as it is. The table puts the new row in the place of the
  old one in the list, as one step of undo.

In a table with such a column, the keyboard is on one cell of the row, with an outline.

| Key or click | What it does |
|---|---|
| left, right | go from cell to cell |
| return or a double click | starts to edit. On a cell that cannot be edited, it opens the row (`onOpen`). |
| return while editing | takes what was typed. So do leaving the table, a press elsewhere in it, a scroll, and the row leaving the view. |
| escape | leaves the cell as it was |
| tab | goes to the next cell that can be edited, also in the next row |

## Rows

- **Only the rows in view exist.** 100,000 rows cost what 100 cost. A row put in or taken out builds that row at most.
- **What a row shows** comes from the closure `row:` in a list or a tree, and from each column's `cell:` in a table. A `Text`
  in a row shows its value as given, not looked up and not re-cased, unless it says `verbatim: false`.
- **Height.** All rows of a collection are `size.row` tall, or as tall as the size token you give as `rowHeight:`.
- **Name.** `named:` is what a screen reader calls the collection, and what an empty state that takes rows is told. It has no
  default. For no name, write `named: ""`.
- **Empty.** `empty:` gives what shows while there are no rows, usually an
  [`EmptyState`](windows-and-workspaces.md#empty-state). Left out, the collection shows a dashed outline and "nothing here
  yet".
- **Edge.** A collection has no outline of its own. Its focus ring goes round the rows, while no selected row shows. A selected row
  is filled and says where the keyboard is. With "more contrast" on there is always a ring.
- **Scrolling.** A collection scrolls by itself, with scroll bars in the theme. A table whose columns need more room than it
  has also scrolls sideways. Inside a `Scroll`, the area moves to show the row the keyboard walks to.
- **Opening.** `onOpen` is called on return and on a double click, with the row's place in a list and a table, and with the
  thing in a tree.

## Selecting

The type of the `selected` value says how much can be selected:

| | One row at most | Any number |
|---|---|---|
| List, table | `Value<Int?>` | `Value<IndexSet>` |
| Tree | `Value<T?>` | `Value<Set<T>>` |

A click selects. ⌘-click adds or removes one row, shift-click selects the range, and ⌘A selects all. The up and down arrows
move the selection, and with shift they extend it. Where rows can be dragged, ⌘-click selects when the button is let go: a
drag that starts with ⌘ held takes the row under the pointer, and the selected ones too if it is one of them.

**A list and a table hold places** in your list, counted from 0. The places follow their things when rows are put in or taken
out, and whatever the table is sorted by. After `set(_:)` the same places stay selected, whatever things are there now. A
place under 0 is a mistake in app code. Use nil for no row.

To show the chosen thing beside the list, use [`tasks.row(at: picked)`](values.md#the-row-that-is-chosen), which follows the list
as well as the choice.

**A tree holds things**, as `open` does, because a place in a tree changes with every fold. A thing stands in a tree once: two
rows that are equal fold and are selected together. A row that a fold takes out of view is no longer selected.

A row that you select from code is brought into view, so set the value to the last place to show the end of a log. Inside a
`Scroll`, only the collection itself scrolls then: the areas around it move for the keyboard alone.

A selected row is bold and filled with `color.solid` while the collection has the focus. Without the focus it is filled with
`color.tint` and has accent text. A screen reader is told when the selection changes, and when a row of a tree is folded or
unfolded.

### Typing to jump

`typeToJump: (T) -> String` says how a row reads. Typing then jumps to the first row that starts with what was typed. After a
pause a new word starts, and before it delete takes the last letter back. While the collection has the focus, keys that write
no longer reach the window's commands: letters, digits and signs, also with shift. Without `typeToJump`, the default, they do.

### Right-click menus

`.menu(Menu([...]))` on a collection gives its rows a [menu](controls.md#menu). A right click selects the row under the pointer
first, so the menu's commands act on it. With no row under the pointer, the menu is for the selected rows.

## Moving rows

With `reorder: true` the user moves rows by dragging them, or moves the selected rows with the library's commands "move up"
(`edit.rowsUp`, ⌥⌘↑) and "move down" (`edit.rowsDown`, ⌥⌘↓). A move changes the `ListValue` and is one step of undo.

- A drag that starts on one of several selected rows moves them all, in their order.
- A table moves rows only while it shows the list's own order (`sortedBy` nil).
- A tree moves a row among the rows beside it, inside the same parent.
- A row that is dragged to the edge of its list and rests there scrolls the list a row at a time. A list that cannot move
  its rows now, as a table that is sorted, stands still.

### Moves the app makes

`onMove` is for an app that makes the change itself, as a step of its own undo. It is called in place of the move, and the list
stays as it is until the app changes it. The user can move rows then, with `reorder` or without.

```swift
List(clips, selected: picked, named: "Clips", onMove: { places, gap in project.move(places, before: gap) }) { Text($0.name) }
```

- A list and a table give the places of the rows and the gap: the place, as it is now, of the row they go before, or the count for
  the end. `(IndexSet, Int) -> Void`.
- A tree gives the rows, the gap among the rows beside them, and the row they are all in, or nil at the first level.
  `([T], Int, T?) -> Void`.
- A move that changes nothing is not told. Select the rows at their new places in the same call: the list then shows them, and a
  screen reader hears where they are.

### Drops

Rows of a list or a table can be dragged onto a part that takes them, with `reorder: true` or with `dragsOut: true`, which
allows only this. A drag that starts on one of several selected rows takes them all. With `dragsOut: true` alone the part can
be in another row of the same list, such as a folder, and the list scrolls while the rows rest at its edge.

An `EmptyState` takes rows like this:

```swift
EmptyState("No clips on the timeline", "Drag clips here, or add them.") {
    Button("Add the selected clips") { addSelected() }
}
.takesRows(hint: "Let go to put the clip on the timeline.") { collection, rows in add(rows) }
```

`takesRows(hint: String, _ take: (String, IndexSet) -> Void) -> EmptyState`

While rows are over it, the whole area takes them: its outline turns to `color.accent`, and the status line's hint says `hint`.
Letting go off the area drops nothing.

On letting go, `take` is told the `named:` of the collection the rows came from and their places in its list, also for a sorted
table. The rows stay where they were, and your code does the rest.

A drag is never the only way: give the area a button too. An area that takes rows without a button is a mistake.

**Any part** becomes an area that takes drops with `takesDrops`. It also takes files from the Finder and what is dragged out of
a [custom part](custom-parts.md#drag-and-drop):

```swift
mediaList.takesDrops { dragged in
    guard case .files(let files) = dragged else { return nil }
    return "Let go to add \(files.count) files."
} drop: { dragged in
    if case .files(let files) = dragged { add(files) }
}
```

`takesDrops(hint: (Dragged) -> String?, drop: (Dragged) -> Void) -> any Part`

The hint is asked while something is over the area: nil means that the area does not take it. The part under the pointer is asked
first, then the parts around it.

| `Dragged` | What it is |
|---|---|
| `.rows(IndexSet, of: String)` | Rows of the list or table with that name, at these places in its `ListValue`. |
| `.part(String)` | Something out of a custom part, by the name the part gave it. |
| `.files([URL])` | Files and folders of another app. They are known while they are still over the window. |

Cases may be added: a `switch` over it that names them all needs a line more then.

What the drop changes in values and lists is one step of undo, "Drop". Where `drop` runs a command, it is that command's step.

In a workspace, put `takesDrops` on what stands in the panel, not on the `Panel`: a workspace holds panels and nothing else. A
folded panel shows none of it, and takes no drop.

Not there: rows of a tree are not dragged out, nothing is dragged out to another app, and rows stay inside their own window, so
a floating panel's rows do not reach the main window.

## A whole program

A list, a tree and a table side by side, and an empty timeline that takes rows dragged onto it:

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

- Click a kind, then shift-click another: both are selected.
- Drag a kind to another place, or press ⌥⌘↑ and ⌥⌘↓. ⌘Z puts it back.
- Type a letter while the list has the focus. It jumps to the first kind that starts with it.
- Click the "Length" heading to sort by length. Press return on a name to edit it.
- Drag a kind onto the empty timeline. It is put there.

## Types on this page

`List`, `RowName`, `Tree`, `Table`, `TableColumn`, `TableSort`, `CellEdit`, `Dragged`, `Part.takesDrops(hint:drop:)` and
`EmptyState.takesRows(hint:_:)`.

[Resources](resources.md) says what each part costs.
