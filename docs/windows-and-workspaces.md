# Windows and workspaces

Fill a [window](starting.md#the-window) with panels that the user can fold, move, stack as tabs, float and hide, and tell
the user things with hints, messages, empty states and dialogs.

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

This window has two workspaces. `current` is a `Value<String>` with the name of the one that shows.
[`Split`](layout.md#split-and-area) divides the room between the panels with a line the user can drag.

A window whose panels stay where you put them needs no `Workspaces`: put the `Split` straight into the window. Its panels fold
and its lines move. There is no layout button then, the user cannot move, hide, float or stack a panel, and the next start has
your arrangement again.

## Panel

A panel is a titled area the user can fold.

```swift
Panel("tasks", count: tasks.count) {
    List(tasks, selected: selected, named: "Tasks") { Text($0, verbatim: true) }
} actions: {
    Button(command: "task.remove")
}
```

`Panel(_ title: String, id: String? = nil, count: Reading<Int>? = nil, note: Reading<String>? = nil, folded:
Value<Bool>? = nil, hidden: Bool = false, shown: Value<Bool>? = nil, smallest: Double? = nil, padding: Token<Double> = .space6,
help: String? = nil, _ content, leading: () -> parts = { [] }, actions: () -> parts = { [] })`

| Parameter | What it does |
|---|---|
| `title` | Shown in bold in the title bar, after the fold arrow. It may be a `Reading<String>`, and then follows its value, also in a tab and in a window of its own. Then give the panel an `id`. A title that finds no room is cut, and whole in its tooltip. |
| `id` | The name a saved arrangement knows the panel by. Left out, it is the title. Two panels with one id in a workspace are a mistake. In different workspaces they may share one, and each keeps its own place. |
| `count`, `note` | A number or a short text after the title, in the muted colour. With both, only the count shows. |
| `folded` | A value of yours that folds the panel and follows it. |
| `hidden` | True for a panel that starts hidden in its workspace. The layout menu lists it without a tick, and it comes back by that or by the `front` of its `Tabs`, in the area and at the share you gave it. |
| `shown` | A value of yours that is false while the panel is hidden in its workspace, whoever hid it. Set it to hide the panel, or to bring it to the front. |
| `smallest` | The size in points an open panel is never under. |
| `padding` | The room round its parts. Use `.space0` where a list, a table or `Tabs` goes from edge to edge. |
| `help` | The id of a command that the panel's menu lists as its help. |
| content | The parts between the first braces: a column under the title bar. |
| `leading` | Parts after the title and its count or note, such as what changes the view. In a stack of tabs they stand after the names. |
| `actions` | Parts at the end of the title bar. `.bare` buttons sit well there. They keep to one line: put what has no room in a [menu](controls.md#button) behind `Button(icon: .more, name: "More", menu:)`, or all of them in a `Row(wraps: true)`, which goes on in a line under the first. One with `.width(.fill)`, such as a slider, gives its room to the names, down to its least width. |

The title bar is `size.head` tall, and taller only where its actions wrap: the fold arrow, the title, the count or the note, the leading parts, free
room, the actions. With the focus on
the title, space folds and unfolds the panel. Folded, only the title bar shows, with the word "folded" where there is room and
no note. Outside `Workspaces`, as in a form, a folded panel has no line under it.
The arrow is in the same spot and then points along the reading direction.

A count or a note with too little room is cut. Where fewer than six letters of it would be left, it is not drawn, and the
title's tooltip has it.

A panel that is folded, hidden or behind another tab does no work: its parts are let go of with what they watched, and built
again when it opens. Your values and [commands](commands.md) go on, so a command still runs on a folded panel's list.

A screen reader says "kinds, 3, group, expanded", and for the fold arrow "fold kinds, button".

For a set of tools of which one is active, use a [`ToolStrip`](controls.md#tool-strip), in a panel or along a window's edge.

## Tabs

`Tabs(front: Value<String>? = nil, style: Style = .bar, _ panels)` puts panels in one area. Only the one in front shows and does
work. The names keep their places whatever is in front; those that have no room are in a menu after the others. How many show
follows from the width alone, beside the widest `actions` of the stacked panels, so keep those short.

Inside a panel, `style: .row` draws them as a boxed row without an arrow, `space.6` from the edges. Give the panel around them no
padding: `Panel("inspector", padding: .space0) { Tabs(style: .row) { … } }`. Each tab has its own padding, and with `.space0` a
list in it goes from edge to edge.

```swift
Tabs {
    Panel("stage") { Text("the picture") }
    Panel("motion") { Text("the curves") }
}
```

The names stand in a row at the start of the title bar, the front one in bold with a line of `color.accent` under it. A
click or the left and right keys change the tab in front. A tab is dragged out to stand alone. Where the names have no room, the
longest are cut first and the one in front last; the whole name is in the tooltip.

The arrow at the start folds the stack as one, and so does space. A tab that is brought to the front opens it again.

`front` holds the id of the panel in front. Set it to bring a tab to the front, and read it to know which one is:

```swift
let shown = Value("stage", undo: false)
Tabs(front: shown) {
    Panel("stage") { Text("the picture") }
    Panel("motion") { Text("the curves") }
}
// in a command:
shown.value = "motion"
```

A tab that comes to the front opens the stack if it was folded, and shows again if it was hidden. The keyboard stays where it is;
to move it, see [`takesKeyboard(when:)`](controls.md#takeskeyboardwhen). The value is empty while none of the panels shows: while
the stack is folded, or the user has hidden all of them or put something else in front of them. So setting it always brings the
panel back, also the one that was in front. A panel that floats shows too: the value may name it. In a workspace whose
arrangement was kept, the value starts with the tab that was in front last time. Give each stack a value of its own: one that
two stacks or two windows share says what the last of them did.

A screen reader says "stage, tab, 1 of 2, selected".

## Workspaces

A workspace is a named arrangement of panels. One shows at a time.

- `Workspaces(current: Value<String>? = nil, when: Reading<Bool>? = nil, swipes: Reading<Bool>? = nil, _ spaces)` holds the
  workspaces of a window. You may read and set `current`. Without it, the first workspace shows at the start. `when` is for
  workspaces that [wait for something](#pages), and `swipes` for [switching](#switching-workspaces).
- `Workspace(_ name: String, key: Key? = nil, _ parts)` is one arrangement: the one it starts with and goes back to on
  "reset this workspace". `key` is the key of the command `view.workspace.<name>` that shows it.
- `Workspace(page name: String, key: Key? = nil, _ parts)` is a [page](#pages): any parts, without panels.

Make `Workspaces` the one part of the window's content. It then fills the window, and the title bar gets the layout button
and, with more than one workspace, the workspace tabs. A workspace inside another part of its window has no layout button.

`Workspaces` holds only `Workspace` parts. A `Workspace` holds a `Panel`, `Tabs`, or a `Split` of these, whose `Area`s give a
share, a smallest size and a fold. Any other part is not shown and is a mistake, except in a page.

You can keep a panel in a property, `var levels: any Part { Panel("levels") { … } }`, and use it in as many workspaces as you
like. A
[part of your own with a `body`](layout.md#a-part-of-your-own-made-of-parts) is another part, even when its body is a panel.

### Pages

A page shows any parts as they are, in a column with the padding of a window's content: a start page, for one.

```swift
let current = Value("start", undo: false)
let isOpen = Value(false, undo: false)

Workspaces(current: current, when: isOpen) {
    Workspace(page: "start") {
        Heading("Start")
        Button(command: "file.new", style: .main)
    }
    Workspace("edit") { Panel("stage") { Text("the picture") } }
}
```

A page has no tab, and none is marked while it shows. You show it with `current`, and the user with its command,
`view.workspace.start` here, or a [title](starting.md#the-window) that runs it. The layout button stays in its place, turned off.
Its parts are let go of when a workspace shows.

While `when` reads false, the title bar has neither tabs nor the layout button, and the commands that go to a workspace, arrange
its panels or open the layout menu are off. The commands of pages stay on. You can still set `current`, so set it to a page. A
window that opens meanwhile does not go back to the workspace that showed last. What the user did with the panels is kept.

### Switching workspaces

The workspace tabs stand at the end of the title bar, the current one bold and filled with `color.solid`. The user switches
with a click, with left and right while the tabs have the keyboard, with the command of each workspace, with "next workspace"
(`view.nextWorkspace`), or with a sideways swipe on the title bar with the trackpad. Give `Workspaces` a `swipes:` reading for a
setting that turns the swipe off.

A screen reader says "review, tab, 2 of 2, selected".

### What the user does with panels

| The user can | How | How it comes back |
|---|---|---|
| fold a panel | the arrow at the start of its title | the same arrow |
| resize | drag the line between two areas, or tab to it and use the arrow keys | double-click the line |
| move a panel | drag its title to an edge of another panel or of the workspace, or "move to" in its menu (`view.movePanel`) | drag it back, or reset |
| stack panels as tabs | drop one title onto another, or "move to" and "as a tab with" in its menu | drag the tab out |
| float a panel | drag it out of the window, or "float" in its menu. It becomes a tool window of its own. | "dock" in its menu, or reset |
| hide a panel | "hide" in its menu | the layout menu lists every panel |

A right click on a panel's title opens its menu: "move to", "float", "hide" and its `help` command. ⌃⇥ and ⌃⇧⇥ go to the
next and the previous panel, and `view.foldPanel` folds the one with the keyboard. Closing a floating panel's window hides the
panel. The layout menu shows it again, still floating.

### The layout menu

The layout button, or `view.layout`, opens a menu with:

- every panel of the workspace: shown (a tick), folded (a dash and the word "folded"), hidden (no mark) or "in its own window",
  which brings that window to the front
- the kept arrangements, by the names they were given ("arrangement 1", "logging")
- "save this arrangement", which asks for a name in a small field. While a kept one is on screen, it reads "remove" and its name, and
  removes it.
- "reset this workspace". After a reset it reads "undo reset", until the layout changes again. This undo is apart from the
  app's history.

Your own commands can stand under these, after a divider, such as the way to a [page](#pages):

```swift
Workspaces(current: current) {
    Workspace(page: "start") { Button(command: "file.new", style: .main) }
    Workspace("edit") { Panel("stage") { Text("the picture") } }
}
.layoutMenu(adding: Menu(["view.start"]))
```

`layoutMenu(adding: Menu) -> Workspaces` takes a [`Menu`](controls.md#menu), so a line has the name, key, tick and hint of its
command, and is off when the command is. Without the call, or while the app has none of these commands, the menu is as above.

A screen reader says "layout, menu button", then "history, hidden", "notes, folded", "stage, shown".

### What is kept

Each workspace keeps its arrangement in the settings file, by panel id. An id that no longer exists is skipped, and a new panel
appears at its default place. A folded panel keeps the width it had when it was open, in the next run too. Workspaces are kept
by name for the app, so two windows with workspaces of one name share their arrangements. Each kept arrangement has a
[command](commands.md#the-librarys-own-commands) that shows it, "Arrangement 1 in edit".

## Further windows

`App.windows` lists the windows beside the first one. A window with a `shown` value is open while the value reads true, and
the value turns false when the user closes it. Setting it is the only way to open a window from code. A window without `shown`
is open from the start.

All windows share the app's theme and commands. Each has its own focus and its own undo history.

The first window (`App.window`) is open at the start and cannot be opened or closed from code. When it is closed and
`quitsWithLastWindow` is false, a click on the app's Dock icon opens it again.

### A window over the whole screen

```swift
let watching = Value(false, undo: false)

var windows: [Window] {
    [Window("viewer", kind: .screen, shown: watching) { Viewer().width(.fill).height(.fill) }]
}
```

A window of the kind `.screen` covers the whole screen that the app's main window is on, the menu bar and the Dock too. It is
for one thing to look at, such as a video. It shows its parts from edge to edge, and no title bar, status line or frame.

- It opens and closes in one frame, without a slide to another Space.
- It has the keyboard while it is open, and then gives it back to the window it came from. The app's commands and their keys work
  in it.
- Escape closes it where no part in it takes the key, also when a command of the app has escape. ⌘W closes it too. `shown` then
  reads false.
- It leaves with the app when another app comes to the front, and comes back with it. Its place is not kept.
- On a screen with a camera in its top edge, the strip beside the camera stays black and your parts start below it.

### On another screen, beside the work

With `on:`, a window of the kind `.screen` covers another screen of the Mac, and the app's work goes on where it is: the video
large on the second screen, the timeline on the first.

```swift
let showing = Value(false, undo: false)
let other = Value<String?>(nil, undo: false)

var windows: [Window] {
    [Window("video", kind: .screen, shown: showing, on: other) { Viewer().width(.fill).height(.fill) }]
}
```

`Screen.free` is a reading of the screens that hold none of the app's main windows, from the left. Each `Screen` has an `id`, which
stays the same when the screen is away for a while and at the next start, and the `name` the system gives it. Set `other` to one of
those ids. A screen that mirrors another one is not in the list. The list changes as a screen is plugged in or goes, and as a main
window is taken from one screen to another.

- The window is there while `shown` reads true and its screen is free. When the screen is unplugged, or a main window is taken to it,
  the window goes. It comes back once the screen is free again. `shown` stays true meanwhile, and `onClose` is not asked.
- It never takes the keyboard, and a press in it takes the keyboard from no other window. So escape and ⌘W do not close it: give your
  app a command that sets `shown` to false.
- While your app is in front it lies over that screen's menu bar and Dock, and tool windows lie over it. While another app is in
  front, that app's windows lie over it.
- The app does not stay open for it alone.

## The status line and the hint

You set the status line with `status:` on the window ([Starting](starting.md#the-status-line)). Its usual first part is the
hint:

```swift
} status: {
    Hint(said)
}
```

`Hint(_ own: Reading<String>? = nil, name: Reading<String>? = nil, verbatim: Reading<Bool>? = nil)` shows the name of the control under the pointer or with the focus, in bold and in the
theme's case. After it stands what the control will do, as you wrote it: its `.hint("…")` or its command's hint. While the
command is off, a button, a toggle button or a tool shows the command's `offHint` instead, where it has one. While rows are
dragged over an empty state that takes them, the hint says what letting go will do.

With nothing to say, it shows your own line, `own`. A screen reader is told when that line changes, and the focus stays where
it is. The hint is one line high, cuts what does not fit, and changes without motion.

`name` is a bold word before your own line, such as "undid" before "delete 17:05". Set the word first and then the line: the
two are announced together when the line changes, and a new word alone is not announced.

Your own line is shown as it is written, since it may hold a name of the user's. While `verbatim` reads false it is a sentence of
the app's, shown in the theme's case as every label is. Set it before the line, as the word.

### Problems with the settings file

Where `own` is empty, the hint shows a problem of the settings file: it could not be read at the start, it names a theme that
is gone, it asks for a text size the theme does not have, or a write failed. Several problems of the start stand one after the
other, and the line's tooltip shows them whole.

In a window without a `Hint` or a status line, Mullion puts a status line of its own at the bottom while there is a problem.

### Hints and tooltips on your parts

```swift
Button("Add") { add() }.hint("Puts a new task at the end of the list.")
```

`.hint(_ line: String)` exists on every part. It also gives the part a tooltip: the name in bold, the key and the line.

- The tooltip shows after the pointer rests for a second (`motion.blink`), and at once when the keyboard moves to the part.
- After the first one the next ones show at once while the pointer moves along a row of controls, until something is pressed
  or the pointer was on nothing for a second. The things of a custom part each wait.
- `App.tooltips` is for a setting of your app: while its value is false none shows. The hint and what a screen reader says stay.
- It goes when the pointer leaves or a key is pressed. It never covers its part and never takes a click.
- When the part changes under a resting pointer, as when its command goes off, the hint and the open tooltip change too.
- A text that is cut has its full text in its tooltip. So have a field's label, its placeholder, and its text while nobody
  types in it. A text longer than the window has room for ends with "…" there too.

## Messages, empty states and dialogs

Mullion has no toast: nothing pops up over the work and goes away by itself. A message appears where the work is:

| To say | Use |
|---|---|
| what the pointer or the focused control will do | the status line's `Hint` |
| that something is running, and how far it is | `Progress`, where it was started |
| that something finished or changed | a `Text` in the status line, or in the row it concerns |
| a warning or a problem | a `Message` next to what it concerns, with a next step |
| that an area has nothing in it yet | an `EmptyState` that says what to do |
| a choice that cannot be undone | a `Dialog`, and only for this |

Only a tooltip, a menu, command search, a dialog and the mark of a thing being dragged draw over a window's content. Each
appears only after the user's pointer or key.

### Message

```swift
let problem = Value("The export stopped: the disk is full.")

Message(.problem, problem) {
    Link("Free up space") { problem.value = "" }
}
Message(.note, "The project is saved as you work.")
Message(.warning, "Two clips have no sound.", dismissible: true)
```

- `Message(_ kind: Message.Kind, _ text: String, dismissible: Bool = false, next: () -> parts = { [] })`
- `Message(_ kind: Message.Kind, _ text: Reading<String>, dismissible: Bool = false, next: () -> parts = { [] })`.
  While the reading is empty, the message is not there and takes no room.

| Parameter | What it does |
|---|---|
| `kind` | A `Message.Kind`: `.note`, `.warning` or `.problem`. It sets the outline (`color.line`, `color.warn` or `color.bad`), a mark, and the kind as a word in bold, so nothing rests on colour alone. |
| `dismissible` | True gives it a button that takes it away until it says something else. |
| `next` | The one next step: a link or a button. It stands at the end, or under the text where that makes the message lower. |

A message stays until its cause is gone or the user dismisses it. A screen reader is told when it appears: "problem: the
export stopped, the disk is full. Free up space, link."

### Empty state

```swift
EmptyState("No clips yet", "Add video files to start.") {
    Button("Add clips") { addClips() }
}
```

`EmptyState(_ missing: String, _ toDo: String = "", action: () -> parts = { [] })` is what an area shows while it has nothing
in it: a dashed outline around the whole area and, in the middle, what is missing in bold, what to do, and the button that
does it. Use it as a panel's content, or as the `empty:` of a list, a tree or a table.

Both texts wrap in a narrow area. The button is never cut.

With `takesRows(hint:_:)` it takes [rows dragged onto it](collections.md#drops). It then needs its button as well, since a
drag is never the only way. One without a button is a mistake.

### Dialog

A dialog asks about a choice that cannot be undone. It is never for news, and never for a form, which opens in the window, in
a panel or in a tool window.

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
action: () -> Void)`

Put it among the window's parts, where it takes no room. A dialog in a panel that is folded or hidden, or in a workspace that
does not show, opens all the same, over the window whose key or press asked for it. One inside a `Switcher` is there only while
the switcher shows it. In a window with workspaces `status:` is a good place, as in [the whole program](#a-whole-program).

- **Opening.** Set `shown` to true in the action of a button or a command. A dialog opens only while a press or a key of the
  user is handled, or while a window's `onClose` runs. At any other moment nothing opens and `shown` reads false again. That
  is a mistake in app code, and a debug build stops on it.
- **Look.** It lies over its window, on `color.raised`: the title asks the question, the body (in the prose face) says what
  will happen, then come `safe` and, as the main button, `act`. Name `act` by what it does: "delete", never "ok".
- **Keys.** Escape is the safe choice. Return is the main button. If the choice `destroys` something, return presses the
  button the keyboard is on, which is the safe one until the user moves it. Tab stays inside the dialog.
- **Closing.** Either answer sets `shown` to false and puts the keyboard back where it was. `act` also runs `action`. Until
  then the window behind is dimmed, takes no input and is not offered to a screen reader.

A screen reader says "delete 3 saved elements? dialog", then the body.

## The title bar

The title bar is `size.bar` tall, on `color.card`: the system's window buttons, the title in bold, the window's `note` in
`color.muted`, free room, your `bar` parts, the layout button, the workspace tabs. Tab reaches the parts in it like any others.

### The window's frame

The theme's `window.frame` chooses the frame for every window of the app
([Tokens and themes](tokens-and-themes.md#the-windows-frame)). A theme file that asks for the drawn frame:

```json
{ "format": 1, "name": "square", "parent": "dark", "base": { "window.frame": "drawn" } }
```

| `window.frame` | What the user sees |
|---|---|
| `system`, the default | Round outer corners and the system's three round buttons at the start of the bar. |
| `drawn` | Square corners, and three square line buttons at the end of the bar, after the workspace tabs: minimise, zoom, close. |

Mullion draws these buttons and resizes the window. The system does the rest. A drawn window does what a window of the system's
frame does, from the same keys and menu lines:

- **Move.** The user drags the bar's free room. A double-click there zooms or minimises, as the system's setting says.
- **Minimise** (⌘M, `window.minimise`), **zoom** (`window.zoom`) and **full screen** (⌃⌘F, `window.fullScreen`) are in the
  window menu and command search too. A main window has the system's full-screen behaviour. A window that
  opened as large as the screen zooms to the size you gave it in code, or, if that is no smaller, to a little less than the
  screen.
- **Close.** ⌘W asks `onClose` first, as the system's close button does.
- **Tile.** The system adds its lines to the window menu ("Fill", "Center", "Move & Resize"). A main window is listed there.
- **Resize.** The resize pointer shows within `space.2` of an edge, or within `space.6` of a corner along an edge. The size
  stays in whole points, never under the window's smallest size and never over the screen's room. The edges not held stay put,
  except where a narrower text needs more height than the screen has on that side.

The buttons have the states of a bare button. Under the pointer and held, they get its fill and an ink outline, and close's
outline and mark turn to `color.bad`. Zoom is off in a window that cannot be resized. Minimise is off in full screen, where
zoom leaves full screen. Like the system's buttons, they are no stops of tab: their keys are ⌘M, ⌘W and the window menu. A screen reader says "Minimise, button", "Zoom,
button" and "Close, button", and can press each.

The drawn frame was tried by code on macOS 27, not under a real pointer. Moving, resizing, "Fill", "Center", "Move & Resize"
and tiling by a drag to the screen's edge are still to be tried by hand. "Full Screen Tile" was not tried.

## A whole program

Two workspaces of panels, a second window, a status line with the hint, an empty state and a dialog:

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
            Dialog(
                "Remove every note?", body: "The notes of this draft are removed. This cannot be undone.",
                safe: "Keep the notes", act: "Remove the notes", destroys: true, shown: asking
            ) {
                notes.set([])
                said.value = "the notes were removed"
            }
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

⌥⇧1 and ⌥⇧2 switch between "edit" and "review", as a click on a workspace tab does. Fold "notes" by its arrow, or drag
"history" by its title onto the edge of "notes". The inspector button opens a tool window, and closing that window turns the
button off. "Remove every note…" is in the menu bar's "notes" menu and in command search (⇧⌘P), and asks first with a dialog.

## Types on this page

`Window`, `Window.Kind`, `Window.Remember`, `Panel`, `Tabs`, `Workspaces`, `Workspace`, `Split`, `Area`, `Hint`, `Message`,
`Message.Kind`, `EmptyState`, `Dialog`.

[Resources](resources.md) says what each part costs.
