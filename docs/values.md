# Values

A value is a box that holds one piece of state: a text, a number, a choice. It is the only way state reaches the screen. When
a value changes, the parts that show it are redrawn, and nothing else is.

```swift
let count = Value(0)

Text(count.map { "pressed \($0) times" })
```

After `count.value += 1` the text reads "pressed 1 times".

## The three kinds

| Kind | Holds | Example |
|---|---|---|
| `Value<T>` | One thing. You can set it. | `Value("")`, `Value<Int?>(nil)` |
| `ListValue<T>` | An ordered list that reports what changed, by row. | `ListValue(["a", "b"])` |
| `Reading<T>` | A value worked out from others. You can read and watch it, but not set it. | `selected.map { $0 != nil }`, `tasks.count` |

A `Value` is a `Reading` that can be set, so you can give one wherever a `Reading` is asked for.

### Value

```swift
let name = Value("")
name.value = "world"                    // what shows `name` is drawn again on the next frame
let search = Value("", undo: false)     // kept out of the undo history
let picked = Value<Int?>(nil)           // a value that may hold nothing
```

The full form is `Value(_ value: T, undo: Bool = true)` where `T: Equatable`. Read or set what it holds through `value`.

- Setting what it holds already does nothing: no redraw, no event.
- Setting ten values in one go causes one redraw, on the next frame.

Swift works out `T` from the first value. Where a part asks for another kind, say it. `Progress(done:)` takes a
`Reading<Double?>`, so a stored value for it is `Value<Double?>(0)`, not `Value(0.0)`. Written in place, as in `Progress(done:
Value(0.42))`, Swift works out `Value<Double?>` by itself.

### ListValue

```swift
let tasks = ListValue(["write the spec", "measure on the mac"])
tasks.append("build the small window")   // a list that shows it draws one new row
tasks.insert("first", at: 0)
tasks.replace(at: 1, with: "write the whole spec")
tasks.remove(at: 0)
tasks.set(["only this"])
let howMany = tasks.count                // a Reading<Int>
```

The full form is `ListValue(_ rows: [T] = [], undo: Bool = true)` where `T: Equatable`.

| Member | What it does |
|---|---|
| `rows` | The rows now, in order. Change them with the calls below. |
| `count` | How many rows there are, as a `Reading<Int>` that follows the list. |
| `row(at:)` | The row at a place that is a value of its own, as a `Reading<T?>`: [the row that is chosen](#the-row-that-is-chosen). |
| `append(_:)` | Puts a row at the end. |
| `insert(_:at:)` | Puts a row in at a place from 0 to the count. |
| `remove(at:)` | Takes the row at that place out. |
| `replace(at:with:)` | Puts a row in the place of another. |
| `set(_:)` | Sets the whole list. The same rows again do nothing. |

A place that holds no row does nothing: no crash, no change.

The list tells each part that shows it which rows changed. A list of 100,000 rows that gets one new row draws one row.

### Reading and map

```swift
let selected = Value<Int?>(nil)
let canRemove = selected.map { $0 != nil }           // Reading<Bool>
let title = tasks.count.map { "\($0) tasks" }        // Reading<String>
```

`map(_ work: (T) -> U) -> Reading<U>`, where `U: Equatable`, makes a reading from this one. The closure runs once now and once
after each change. Whatever shows the new reading is told only when the result differs from the one before. `value` is what
the reading holds now.

You cannot make a `Reading` directly: it comes from `map`, or from a list's `count` or `row(at:)`. For a fixed one, such as a control that is
always off, give a value: `when: Value(false)`. A reading is made from readings that exist already, so none can depend on
itself.

The closure of `map` is `@MainActor @Sendable`, so what it captures must be `Sendable`. Values, lists and your app's own struct
are. A class of your own is `Sendable` only if you mark it `@MainActor`.

**Limits.**

- `map` works from one value, and its closure runs only when that one changes. No call makes one reading from any two, such as a
  `when` that needs both a selection and an open panel. For a list and its selection there is `row(at:)`.
- To show a picture made from a value, use a [custom part that follows it](custom-parts.md#follow).

### The row that is chosen

A list with the chosen thing beside it is a common window. `row(at:)` gives the row at a place, and follows both the place and
the list:

```swift
let jars = ListValue(["Rice", "Oats"])
let picked = Value<Int?>(nil)

List(jars, selected: picked, named: "Jars") { Text($0, verbatim: true) }
Text(jars.row(at: picked).map { $0 ?? "No jar chosen" }, verbatim: true)
```

The text changes when another jar is chosen, and also when the chosen one gets another name. `row(at place: Reading<Int?>) ->
Reading<T?>` is nil where the place is nil or holds no row. A `picked.map { … jars.rows[$0] … }` would follow the choice alone.

When a row before the chosen one goes, the reading can name its neighbour for a moment, until the list has moved the place. No
frame shows that, but an `onChange(of:)` hears it.

### Work when a value changes

```swift
editor.onChange(of: zoom) { zoom in timeline.fit(to: zoom) }
```

`onChange(of: Reading<T>, _ act: (T) -> Void) -> any Part`, on any part, runs your closure after each change, while that part is
in a window. It does not run for the value there is as the part appears. In a panel that is folded, hidden or behind another tab
it does not run, so hang it on a part that always shows. Where a command or a button makes the change, do the work there.

## The rules

- **Main thread only.** Values are `@MainActor`, so the compiler refuses to read or set them anywhere else. Background work
  hands its result to the main thread, which sets the value.
- **A folded or hidden panel watches nothing.** Its parts are let go of, with what they watched.
- **Values hold no look.** A colour or a size is a [token](tokens-and-themes.md).

## Undo

Everything one command changes is one undo step, named after the command. ⌘Z puts the old values back, and ⇧⌘Z applies the
change again. A command that changes no value leaves no step.

**What is a step:**

- the values and lists a command changed
- a row the user moved in a list, tree or table (`reorder: true`)
- what a part did with something that was dropped on it
- a cell edited in a table
- a key changed in the shortcuts editor

**What is not:**

- A change made outside a command: the action of a plain `Button("…") { … }`, a tick box or a switch that is flipped, typing
  in a field. A text field has its own undo while it is typed in.
- A value or a list made with `undo: false`, such as a search box or a value that says which panel shows.
- What a command does outside values, such as writing a file. Say so in the command's hint, or keep a history of your own.

A step holds every value the command changed, not only your data. That includes the text of a field the command empties, and a
selection that changes because a row went away. After "add task", ⌘Z puts the typed text back into the field. After "remove",
it selects the row again. Make such a value with `undo: false` to keep it out.

All the values and lists of a step are back before the first part hears of it, so a closure of `map` or `onChange` never reads
half a step.
Undo puts a value back as it was before the step, also where it was changed outside a command since. Redo then brings back what
stood there, so that the change is not lost.

To make an action undoable, make it a [command](commands.md) and use `Button(command:)`. There is no other way today, so the
action also gets a line in the menu bar and a row in command search.

### How many steps

Each window has its own history. Its length comes from the app:

```swift
import Mullion

@main
struct Tasks: App {
    var undo: Undo { .builtIn(steps: 50) }
    var window: Window { Window("tasks") { Text("ready") } }
}
```

- `Undo.builtIn` keeps 200 steps for each window. When it is full, the oldest step goes first.
- `Undo.builtIn(steps:)` keeps another number of steps, 1 or more.
- `Undo.own` records nothing. Your app keeps its own history and gives its own undo and redo commands, under ids of its own.
  To give those ⌘Z and ⇧⌘Z, take the library's two away with `Command.remove("edit.undo")` and `Command.remove("edit.redo")`.

## What values cost

A value is one small object, and one entry for each part that shows it. Setting it compares the two values once and tells each
part once. A reading is one small object. An undo step holds the values a command changed, each as it was before and after.

## A whole program

Press ⌘U a few times: the text, the list and the status line follow. ⌘Z takes back the last step, the count and the list
together, because one command changed both. ⇧⌘Z applies it again. The "Clear" button greys out by itself while the list is
empty. The "Filter" field
only shows a value kept out of undo: it filters nothing here.

```swift
import Mullion

@main
struct Counter: App {
    let count = Value(0)
    let names = ListValue(["first"])
    let filter = Value("", undo: false)
    let picked = Value<Int?>(nil)

    var commands: [Command] {
        [
            Command("count.up", name: "Count up", key: .command("u"), hint: "Adds one, and a name.") {
                count.value += 1
                names.append("name \(count.value)")
            },
            Command("count.clear", name: "Clear", hint: "Empties the list.", offHint: "The list is empty.",
                    when: names.count.map { $0 > 0 }) {
                names.set([])
            },
        ]
    }

    var window: Window {
        Window("counter", width: 360, height: 320) {
            Row {
                Button(command: "count.up")
                Button(command: "count.clear")
            }
            Text(count.map { "pressed \($0) times" })
            SearchField("Filter", text: filter)
            List(names, selected: picked, named: "Names") { Text($0, verbatim: true) }
        } status: {
            Text(names.count.map { "\($0) names" }, rank: .muted)
        }
    }
}
```
