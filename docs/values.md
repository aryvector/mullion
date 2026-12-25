# Values

What you will have at the end: state held in values that the screen follows, a list that tells what changed by row,
readings worked out from other values, and undo that puts back what a command changed.

A value is a box with one piece of state in it. It is the only way state reaches the screen: a part that shows a
value redraws when it changes, and nothing else redraws.

## A complete app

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

Press ⌘U a few times: the text, the list and the status line follow. Press ⌘Z: the last step is put back, the count
and the list together, because one command changed both. ⇧⌘Z applies it again. "Clear" is off while the list is
empty, and its button greys out by itself. What is typed in the filter is never part of an undo step.

## The three kinds

| Kind | Holds | Example |
|---|---|---|
| `Value<T>` | One thing: a text, a number, a choice, nothing. It can be set. | `Value("")`, `Value<Int?>(nil)` |
| `ListValue<T>` | An ordered list that reports what changed, by row. | `ListValue(["a", "b"])` |
| `Reading<T>` | A value worked out from others. It can be read and watched, not set. | `selected.map { $0 != nil }`, `tasks.count` |

`Value` is a `Reading` that can be set, so a `Value` can be given wherever a `Reading` is asked for. A `Reading`
has no public initialiser: it is made by `map` on another reading, or is a list's `count`. For a fixed reading,
such as a control that is always off, give a value: `when: Value(false)`.

### Value

```swift
let name = Value("")
name.value = "world"                    // what shows `name` is drawn again on the next frame
let search = Value("", undo: false)     // kept out of the undo history
let picked = Value<Int?>(nil)           // a value that may hold nothing
```

- `Value(_ value: T, undo: Bool = true)` where `T: Equatable`.
- `value`: what it holds now. Setting it tells whatever shows it.
- Setting the value it holds already does nothing: no redraw, no event.
- Setting ten values in one go causes one redraw, on the next frame.

Swift works out `T` from the first value. Where a part asks for another kind, say it: `Progress(done:)` takes a
`Reading<Double?>`, so a stored value for it is `Value<Double?>(0)`, not `Value(0.0)`. Written in place,
`Progress(done: Value(0.42))` is worked out as a `Value<Double?>` by itself.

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

- `ListValue(_ rows: [T] = [], undo: Bool = true)` where `T: Equatable`.
- `rows`: the rows now, in order. It cannot be set directly; use the calls below.
- `count`: how many rows there are, as a `Reading<Int>` that follows the list.
- `append(_:)` puts a row at the end. `insert(_:at:)` puts one in at a place from 0 to the count.
- `remove(at:)` takes the row at that place out. `replace(at:with:)` puts a row in the place of another.
- `set(_:)` sets the whole list. The same rows again do nothing.
- A place that holds no row does nothing: no crash, no change.

A list part with 100,000 rows that gets one new row draws one row. The list tells each part that shows it which
rows it touched and nothing about the others.

### Reading and map

```swift
let selected = Value<Int?>(nil)
let canRemove = selected.map { $0 != nil }           // Reading<Bool>
let title = tasks.count.map { "\($0) tasks" }        // Reading<String>
```

- `value`: what it holds now.
- `map(_ work: (T) -> U) -> Reading<U>` where `U: Equatable`: a reading worked out from this one. Its block runs
  once now and once after each change of this one. It tells its watchers only when the result differs from the one
  before.
- A reading is made from readings that exist already, so none can depend on itself.

The block of `map` is `@MainActor @Sendable`: what it captures must be `Sendable`. Values, lists and the app's own
struct are; a class of your own that is not on the main actor is not.

There is no public way to run code when a value changes, other than a part that shows it, a command or a button. To
act on a change, do the work where the change is made. A control that sets a value by itself, as a slider, runs no
code of the app's in between: to show something made from that value, a block for instance, use a custom part that
follows it (`docs/custom-parts.md`, "Follow").

`map` makes a reading from one value. There is no call that makes one reading from two, such as a command's `when`
that needs both a selection and an open panel.

## The rules

- **Main thread only.** Values are read and set on the main thread; they are `@MainActor`, so the compiler refuses
  any other. Background work finishes, then hands its result to the main thread, which sets the value.
- **Only watchers redraw.** A part redraws when a value it shows changed, and only that part.
- **A folded or hidden panel watches nothing**: its parts are let go of with what they watched.
- **Values hold no look.** A colour or a size is a token (`docs/tokens-and-themes.md`), not a value.

## Undo

While a command runs, Mullion notes each value it changes and what it held before. Those notes are one undo step,
named after the command. ⌘Z puts the old values back; ⇧⌘Z applies them again. A command's block that changes no
value leaves no step.

Every value the command changes is in the step, also those that are not the app's data: the text of a field that
the command empties, and a selection that changes because a row went away. So ⌘Z after "add task" puts the typed
text back into the field, and ⌘Z after "remove" selects the row again. Make such a value with `undo: false` to keep
it out of the step.

These are steps too: a row moved by the user in a list, tree or table (`reorder: true`), a cell edited in a table,
a key changed in the shortcuts editor.

These are no step:

- A change made outside a command: a plain `Button("…") { … }`'s action, a tick box or a switch that is flipped,
  typing in a field. A text field has its own undo while it is typed in. To make an action undoable, make it a
  command and use `Button(command:)`. There is no other way today, so such a command also gets a line in the menu
  bar and a row in command search, whether the app wants them or not.
- A value or a list made with `undo: false`, such as a search box or a value that says which panel shows.

Mullion undoes values only. What a command does outside values, such as writing a file, is not put back. Such a
command says so in its hint, or the app keeps its own history.

Each window has its own history. Its length comes from the app:

```swift
import Mullion

@main
struct Tasks: App {
    var undo: Undo { .builtIn(steps: 50) }
    var window: Window { Window("tasks") { Text("ready") } }
}
```

- `Undo.builtIn`: Mullion keeps 200 steps for each window. The oldest step goes first.
- `Undo.builtIn(steps:)`: another number of steps, 1 or more.
- `Undo.own`: the app keeps its own history and gives its own undo and redo commands, under ids of its own. Mullion
  then records nothing. To give ⌘Z and ⇧⌘Z to those commands, take the library's two away with
  `Command.remove("edit.undo")` and `Command.remove("edit.redo")` (`docs/commands.md`).

Cost: a value is one small object and one entry for each part that shows it; a set compares the two values once and
tells each watcher once. A reading is one small object. An undo step holds the values a command changed, with what
each held before and after.
