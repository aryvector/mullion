# Windows and workspaces

What you will have at the end: a window of panels in two workspaces with the switch between them in the title bar,
panels that fold, stack as tabs, move, float and hide, a layout menu, a second window that opens and closes with a
value, a status line with the hint, inline messages, an empty state and a dialog.

## A complete app

```swift
import Mullion

@main
struct Panels: App {
    let current = Value("edit", undo: false)
    let notes = ListValue(["intro", "middle", "end"])
    let note = Value<Int?>(nil)
    let inspecting = Value(false, undo: false)
    let asking = Value(false, undo: false)
    let said = Value("ready")
    let draft = Value("draft")

    var commands: [Command] {
        [
            Command("notes.add", name: "Add a note", key: .command("n"), hint: "Puts a new note at the end.") {
                notes.append("note \(notes.rows.count + 1)")
                said.value = "a note was added"
            },
            Command("notes.clear", name: "Remove every note…", hint: "Asks first: this cannot be undone.",
                    when: notes.count.map { $0 > 0 }) {
                asking.value = true
            },
        ]
    }

    var window: Window {
        Window("panels", width: 760, height: 480, note: draft) {
            Workspaces(current: current) {
                Workspace("edit", key: Key("1", [.option, .shift])) {
                    Split {
                        Area("notes", smallest: 180, folds: true) {
                            Panel("notes", count: notes.count) {
                                List(notes, selected: note, named: "Notes") { Text($0, verbatim: true) }
                                Dialog(
                                    "Remove every note?", body: "The notes of this draft are removed. This cannot be undone.",
                                    safe: "Keep the notes", act: "Remove the notes", destroys: true, shown: asking
                                ) {
                                    notes.set([])
                                    said.value = "the notes were removed"
                                }
                            } actions: {
                                Button(command: "notes.add", style: .bare, icon: .add)
                            }
                        }
                        Area("stage", share: 3) {
                            Tabs {
                                Panel("stage") { Text("What is being worked on.") }
                                Panel("history") { Text("What was done before.") }
                            }
                        }
                    }
                }
                Workspace("review", key: Key("2", [.option, .shift])) {
                    Panel("checks") {
                        EmptyState("Nothing to review", "Add notes in edit, then come back.") {
                            Button("Go to edit") { current.value = "edit" }
                        }
                    }
                }
            }
        } bar: {
            ToggleButton("Inspector", on: inspecting).hint("Opens a small window beside this one.")
        } status: {
            Hint(said)
        }
    }

    var windows: [Window] {
        [
            Window("inspector", width: 240, height: 160, kind: .tool, shown: inspecting) {
                Text("Nothing is selected.")
                Button(command: "notes.add")
            }
        ]
    }
}
```

The title bar shows the title, the note "draft", the inspector button, the layout button and the two workspace
tabs, "edit" and "review". ⌥⇧1 and ⌥⇧2 switch between them, as a click on a tab does. Fold "notes" by its arrow;
drag "history" by its title onto the edge of "notes"; right-click a title for "move to", "float" and "hide"; open
the layout menu to bring a hidden panel back or to reset the workspace. The inspector button opens a tool window,
and closing that window turns the button off. "Remove every note…" (in the menu bar's "notes" menu and in command
search, ⇧⌘P) asks first, with a dialog over the window.

## Further windows

`App.windows` lists the windows beside the first one. A window with a `shown` value is open while the value reads
true; when the user closes it, the value reads false. One without `shown` is open from the start. They share the
app's theme and commands; each has its own focus and its own undo history.

There is no call that opens a window from code other than this: set its `shown` value. The first window
(`App.window`) is open at the start and cannot be opened or closed from code; when it is closed and
`quitsWithLastWindow` is false, a click on the app's Dock icon opens it again.

## Panel

```swift
Panel("tasks", count: tasks.count) {
    List(tasks, selected: selected, named: "Tasks") { Text($0, verbatim: true) }
} actions: {
    Button(command: "task.remove")
}
```

`Panel(_ title: String, id: String? = nil, count: Reading<Int>? = nil, note: Reading<String>? = nil, folded:
Value<Bool>? = nil, smallest: Double? = nil, help: String? = nil, _ content, actions: () -> parts = { [] })`: a
titled area the user can fold.

| Parameter | What it does |
|---|---|
| `title` | Shown in bold in its title bar, after the fold arrow. |
| `id` | The name a saved arrangement knows the panel by. Left out, it is the title. Two panels with one id in a workspace are a mistake. One id may stand in more than one workspace: each workspace keeps its own place for it. |
| `count`, `note` | A number or a short text after the title, in the muted colour. A folded panel adds the word "folded" where its bar has room. |
| `folded` | A value of the app's that folds the panel and follows it. |
| `smallest` | The size in points an open panel is never under. |
| `help` | The id of a command that the panel's menu lists as its help. |
| content | The parts between the first braces: a column under the title bar. |
| `actions` | Parts at the end of its title bar; `.bare` buttons sit well there. |

Its title bar is `size.head` tall. From its start: the fold arrow, the title, the count or the note, free room, the
actions. The arrow is in the same spot whether the panel is folded or open; with the focus on the title, space
folds and unfolds it. Folded, only the title bar shows, and the arrow points along the reading direction. A folded
or hidden panel, and a panel behind another tab, does no work: its parts are let go of with what they watched, and
built again when it opens. The app's values and commands go on: a command that acts on the panel's list still
runs while the panel is folded (`docs/commands.md`).

Spoken: "kinds, 3, group, expanded"; the fold arrow, "fold kinds, button".

## Tabs

```swift
Tabs {
    Panel("stage") { Text("the picture") }
    Panel("motion") { Text("the curves") }
}
```

`Tabs(_ panels)`: panels that share one area. Only the one in front shows and only it does work. Their names stand
in a row at the start of the title bar, the front one in bold with a line of `color.accent` under it. A click
brings a tab to the front, left and right change it by keyboard, and a tab is dragged out to stand alone. Spoken:
"stage, tab, 1 of 2, selected".

## Workspaces

```swift
Window("panels") {
    Workspaces(current: current) {
        Workspace("edit", key: Key("1", [.option, .shift])) {
            Split(.down) {
                Panel("stage") { Text("the picture") }
                Panel("timeline") { Text("the clips") }
            }
        }
        Workspace("export") { Panel("queue") { Text("nothing to export") } }
    }
}
```

- `Workspaces(current: Value<String>? = nil, _ spaces)`: the workspaces of a window, named arrangements of panels,
  one of which shows. `current` is the name of the workspace that shows; the app may read and set it. Without it
  the first shows at the start. Between its braces stand only `Workspace` parts; another part is not shown and is a
  mistake.
- `Workspace(_ name: String, key: Key? = nil, _ parts)`: one named arrangement. Between its braces stands the
  arrangement it starts with and goes back to on "reset this workspace": a `Panel`, `Tabs`, or a `Split` of these,
  whose `Area`s give a share, a smallest size and a fold. Another part is not shown and is a mistake. What counts is
  the part itself, not the type it is held as: a property `var levels: any Part { Panel("levels") { … } }` holds a
  panel and may stand there, in as many workspaces as you like. A composed part of your own (a type with a `body`,
  `docs/layout.md`) is another part, even when its body is a panel. `key` is the
  key of the command `view.workspace.<name>` that shows it.

Make `Workspaces` the one part of the window's content: it then fills the window, and the title bar gets the layout
button and, with more than one workspace, the workspace tabs at its end. A workspace that stands inside another
part of its window has no layout button.

**The workspace tabs** are the switch: the names in a row at the end of the title bar, the current one filled with
`color.solid` and bold. A click, the command of each workspace, "next workspace" (`view.nextWorkspace`), and a
sideways swipe on the title bar with the trackpad switch them. With the keyboard on them, left and right move.
Spoken: "review, tab, 2 of 2, selected".

**What the user does with panels**, inside `Workspaces`:

| The user can | How | How it comes back |
|---|---|---|
| fold a panel | the arrow at the start of its title | the same arrow, in the same spot |
| resize | drag the line between two areas, or tab to it and use the arrow keys | double-click the line |
| move a panel | drag its title to an edge of another panel or of the workspace; or "move to" in its menu (`view.movePanel`) | drag it back, or reset |
| stack panels as tabs | drop one title onto another | drag the tab out |
| float a panel | drag it out of the window, or "float" in its menu; it becomes a tool window of its own | "dock" in its menu, or reset |
| hide a panel | "hide" in its menu | the layout menu lists every panel |

The menu of a panel opens with a right click on its title: "move to", "float", "hide", and its `help` command. ⌃⇥
and ⌃⇧⇥ (next and previous panel) move the keyboard from panel to panel; `view.foldPanel` folds the one with the
keyboard. Closing a floating panel's window hides the panel; the layout menu shows it again, still floating.

**The layout menu** opens from the layout button (or `view.layout`). It lists every panel of the workspace with its
state (shown: a tick; folded: a dash and the word "folded"; hidden: no mark), the kept arrangements ("arrangement
1", "arrangement 2"), "save this arrangement" and "reset this workspace". While the arrangement on screen is a kept
one, "save this arrangement" reads "remove arrangement N" and removes it. After a reset, the same line reads "undo
reset" until the layout changes again; that undo is the layout menu's own, apart from the app's history. Spoken:
"layout, menu button", then "history, hidden", "notes, folded", "stage, shown".

Each workspace keeps its own arrangement in the settings file, by panel id: a panel id that no longer exists is
skipped, and a new panel appears at its default place. Workspaces are kept by their name for the app: two windows
with workspaces of one name share their arrangements. Each kept arrangement has a command of its own, "Arrangement
1 in edit", which shows it (`docs/commands.md`, "The library's own commands").

## Tool strip

A set of tools of which one is active, in a panel or along a window's edge: `ToolStrip` in `docs/controls.md`.

## The status line and the hint

The status line is set with `status:` on the window (`docs/starting.md`). Its usual first part is the hint:

```swift
} status: {
    Hint(said)
}
```

`Hint(_ own: Reading<String>? = nil)` shows, in bold, the name of the control under the pointer or with the focus,
and then what it will do: the control's `.hint("…")`, or its command's hint. While the command is off, a button,
a toggle button or a tool made from it shows the command's `offHint` instead, where it has one. The name is shown
in the theme's case, the line as written. While rows are dragged over an empty state that takes them, it says what
letting go will do. With nothing to say it shows the app's own line, `own`; a change of that line is told to a
screen reader without taking the focus. Where `own` is empty, it shows a problem of the settings file: one that
could not be read at the start, a theme it names that is gone, a text size the theme does not have, or a write that
failed. Several problems of the start stand one after the other; the tooltip of the line shows them whole.

A window whose status line has no `Hint`, or that has no status line, still says such a problem: Mullion puts a
status line of its own at the bottom while there is one, and it takes no room otherwise. It is one line high, cuts what does not
fit, and changes without motion.

```swift
Button("Add") { add() }.hint("Puts a new task at the end of the list.")
```

`.hint(_ line: String)` exists on every part. It also gives the part a tooltip: the name in bold, the key, and the
line. The tooltip shows after the pointer rests (one `motion.blink`), and at once when the keyboard moves to the part;
it goes when the pointer leaves or a key is pressed. It never covers its part and never takes a click. A text that is
cut has its full text in its tooltip, and so have a field's label, its placeholder and its text while nobody types in
it. A text longer than the window has room for ends with "…" in the tooltip too. When the part changes under a resting
pointer, as when its command goes off or its text changes, the hint and the open tooltip change with it.

## Messages, empty states and dialogs

There is no toast in Mullion: no part pops up over the work and goes away by itself, and there is no call to make
one. A message appears where the work is:

| To say | Use |
|---|---|
| what the pointer or the focused control will do | the status line's `Hint` |
| that something is running, and how far it is | `Progress`, where it was started |
| that something finished or changed | a `Text` in the status line, or in the row it concerns |
| a warning or a problem | a `Message` next to what it concerns, with a next step |
| that an area has nothing in it yet | an `EmptyState` that says what to do |
| a choice that cannot be undone | a `Dialog`. This is the only use of a dialog. |

Only five things draw over a window's content: a tooltip, a menu, command search, a dialog, and the mark of a thing
being dragged. Each appears only after the user's pointer or key. There is no other layer.

### Message

```swift
let problem = Value("The export stopped: the disk is full.")

Message(.problem, problem) {
    Link("Free up space") { problem.value = "" }
}
Message(.note, "The project is saved as you work.")
Message(.warning, "Two clips have no sound.", dismissible: true)
```

- `Message(_ kind: Message.Kind, _ text: String, dismissible: Bool = false, next: () -> parts = { [] })`.
- `Message(_ kind: Message.Kind, _ text: Reading<String>, dismissible: Bool = false, next: () -> parts = { [] })`:
  while the reading is empty the message is not there and takes no room.
- `Message.Kind`: `.note`, `.warning` or `.problem`: an outline in `color.line`, `color.warn` or `color.bad`, a mark,
  and the kind as a word in bold, so the kind never rests on colour alone.
- `next`: the one next step, at its end: a link or a button.
- `dismissible: true` gives it a button that takes it away until it says something else.

It stays until its cause is gone or the user dismisses it, and never goes by itself after a time. A screen reader
is told when it appears: "problem: the export stopped, the disk is full. Free up space, link."

### Empty state

```swift
EmptyState("No clips yet", "Add video files to start.") {
    Button("Add clips") { addClips() }
}
```

`EmptyState(_ missing: String, _ toDo: String = "", action: () -> parts = { [] })`: what an area shows while it has
nothing in it yet. A dashed outline around the whole area, one bold line that says what is missing, one line that
says what to do, and the button that does it, in the middle. Use it as a panel's content or as the `empty:` of a
list, a tree or a table. `takesRows(hint:_:)` makes it take rows dragged onto it (`docs/collections.md`, "Drops");
such an area needs its button as well, since a drag is never the only way, and one without a button is a mistake.
A line wider than the area is cut and is whole in its tooltip. The button is never cut.

### Dialog

```swift
let asking = Value(false, undo: false)

Button("Delete 3 saved elements…") { asking.value = true }
Dialog(
    "Delete 3 saved elements?", body: "They cannot be brought back.", safe: "Keep", act: "Delete",
    destroys: true, shown: asking
) {
    deleteThem()
}
```

`Dialog(_ title: String, body: String, safe: String, act: String, destroys: Bool = false, shown: Value<Bool>,
action: () -> Void)`: a choice that cannot be undone, asked over the window. It is for nothing else: never for
news, and never for a form (a form opens in the window, in a panel or in a tool window).

- It is a part: put it anywhere among the window's parts. It takes no room there.
- Set `shown` to true in the action of a button or a command. A dialog opens only while a press or a key of the
  user is being handled, or while a window's `onClose` runs; a `shown` that turns true at any other moment opens
  nothing, reads false again, and is a mistake in app code (a debug build stops on it).
- While `shown` reads true it lies over its window, on `color.raised`: the title asks the question, the body (in
  the prose face) says what will happen, and two buttons end it: `safe` first, `act` as the main button. Name the
  acting one by what it does ("delete", never "ok").
- Escape is the safe choice. Return is the main button, unless the choice `destroys` something: then return presses
  the button the keyboard is on, which is the safe one until the user moves it. Tab stays inside the dialog.
- The window behind is dimmed, takes no input and is not offered to a screen reader. Either answer sets `shown` to
  false, `act` runs `action`, and the keyboard goes back to where it was.

Spoken: "delete 3 saved elements? dialog", then the body.

## The title bar

From its start: the system's window buttons, the title in bold, the window's `note` in `color.muted`, free room,
the app's `bar` parts, the layout button and the workspace tabs. It is `size.bar` tall, on `color.card`. The parts
in it are reached by tab like any others.

### The window's frame

The theme's `window.frame` chooses it, for every window of the app (`docs/tokens-and-themes.md`, "The window's
frame"). A theme file that asks for the drawn frame:

```json
{ "format": 1, "name": "square", "parent": "dark", "base": { "window.frame": "drawn" } }
```

| `window.frame` | What the user sees | Who does the work |
|---|---|---|
| `system`, the default | Round outer corners and the system's three round buttons at the start of the bar. | The system. |
| `drawn` | Square corners, and three square line buttons at the end of the bar, after the workspace tabs: minimise, zoom, close. | Mullion draws the buttons and resizes the window; the system does the rest. |

A drawn window does what a window of the system's frame does, from the same keys and menu lines:

- **Moves** by a drag of the bar's free room, and zooms or minimises by a double-click on it, as the system's
  setting says.
- **Resizes** from every edge and corner. Mullion does this: a press within `space.2` of an edge, or within
  `space.6` of a corner along an edge, shows the system's resize pointer. The size stays in whole points, never
  under the window's smallest size and never over the screen's room, and the edges not held stay put, but where a
  narrower text needs more height than the screen has on that side.
- **Minimises** with ⌘M, **zooms**, and **goes to full screen** and back with ⌃⌘F, each from the window menu and
  command search too (`window.minimise`, `window.zoom`, `window.fullScreen`, `docs/commands.md`). It **closes**
  with ⌘W, and asks `onClose` first, as the system's close button does. A main window has the system's
  full-screen behaviour. A window that fills the screen from its start zooms to the size you gave it in code, or to
  a little less than the screen where that is no smaller.
- **Tiles** by the lines the system adds to the window menu ("Fill", "Center", "Move & Resize"), and a main window
  is listed in the window menu.

The buttons have the states of a bare button. Under the pointer and held, they get a bare button's fill and an ink
outline; close's outline and mark turn to `color.bad`. Zoom is off in a window that cannot be resized, and minimise
in full screen, where zoom takes the window out of full screen. They are no stops of tab, as the system's buttons
are not: their keys are ⌘M, ⌘W and the window menu. A screen reader speaks them as "Minimise, button", "Zoom,
button" and "Close, button", and can press each.

What stays the system's: the drag that moves the window, minimising, full screen, tiling and the window menu's
lines. What is Mullion's: the square corners (a window without the system's title bar), the three buttons, the
resize from the edges, and the answers to ⌘M, ⌘W and the menu's close and minimise, which do nothing in such a
window on their own.

This was tried by code on macOS 27, not under a real pointer. The drag that moves the window, the resize from the
edges, the window menu's "Fill", "Center" and "Move & Resize", and tiling by a drag to the screen's edge are still
to be tried by hand; "Full Screen Tile" was not tried.

## Types on this page

`Window`, `Window.Kind`, `Window.Remember`, `Panel`, `Tabs`, `Workspaces`, `Workspace`, `Split`, `Area`, `Hint`,
`Message`, `Message.Kind`, `EmptyState`, `Dialog`.

Cost: a panel is one node for its title bar and its parts; folded or hidden, only the title bar. A workspace that
never showed has built nothing. A message, an empty state and a hint are each one node. A dialog is one node while
it is not shown. `docs/resources.md` has the numbers.
