# Commands

A command is an action you write once, with a name, a key and a hint. It then works from its key, buttons, the menu bar,
right-click menus and command search, and the user can change its key in the shortcuts editor.

```swift
Command("task.add", name: "add task", key: .command("n"),
        hint: "puts the new task on the list") {
    tasks.append(draft.value)
    draft.value = ""
}
```

An app lists its commands in `var commands: [Command]`. A button for this one is `Button(command: "task.add")`.

## Command

```swift
Command("task.remove", name: "remove", key: .delete, hint: "takes the selected task off the list",
        offHint: "Select a task first.", when: selected.map { $0 != nil }) {
    if let row = selected.value { tasks.remove(at: row) }
}
```

| Parameter | What it does |
|---|---|
| `id` | A fixed name such as `task.remove`, which settings and shortcut sets refer to. Two commands with one id are a [mistake](starting.md#mistakes): the first is used. |
| `name` | What the user reads. Looked up in the strings table. |
| `key` | Its shortcut. |
| `keys` | A second shortcut, or both where `key` is left out. A command has two at most. |
| `hint` | One line on what it does, for the tooltip and the status line. |
| `offHint` | One line on why it cannot run now. It takes the place of the hint while the command is off: in command search, in the status line (also with the pointer on its row in a menu), and in the tooltip of a button, a toggle button or a tool. A press of its key says it in the status line's `Hint()`, until the pointer moves or another key is pressed. |
| `when` | While it reads false the command cannot run, and every control made from it is off. |
| `on` | For a command that toggles: whether it is on. Its controls and menu lines show a tick. |
| `group` | Its menu in the menu bar and its group in command search: `"file"`, `"edit"`, `"view"` or your own. Left out, it is the part of the id before the first dot, or `"file"` for an id without a dot. |
| `icon` | Its picture in a tool strip. |
| `panel` | The id of the [panel it belongs to](#which-command-gets-a-key-press). Nil for a command of the window's. |
| `listed` | False keeps it out of the menu bar, command search and the shortcuts editor. For a command with one place of its own, such as the help of each of many panels. |
| action | What it does. Its changes of values are one step of [undo](values.md#undo), named after the command. |

A hint with the numbers of the moment is a block after the command, asked only as one of its controls is pointed at or gets
the keyboard:

```swift
Command("clip.insert", name: "Insert", hint: "Puts the clip in at the playhead.") { insert() }
    .hint { "Puts \(length.value) in and moves \(later()) clips along." }
```

Where the block gives an empty text, and in command search, the fixed `hint` stands.

In the menu bar, and in a `Menu` that a button or a right click opens, a command can say what it would do now in place of its
name. The block is asked as the menu opens. Where it gives an empty text the name stands:

```swift
Command("edit.undo", name: "Undo", key: .command("z")) { history.undo() }
    .menuName { history.next.isEmpty ? "" : "Undo \(history.next)" }
```

The full form is `Command(_ id: String, name: String, key: Key? = nil, keys: [Key] = [], hint: String = "", offHint: String =
"", when: Reading<Bool>? = nil, on: Reading<Bool>? = nil, group: String = "", icon: Icon.Name? = nil, panel: String? = nil,
listed: Bool = true, action: () -> Void)`.

Mullion reads `commands` again when it needs to, so make each `Value` a command uses a stored property of the app. Writing
`selected.map { … }` inside `commands` is fine.

A command that works with what is typed in a field, such as an export or a save, ends with `.takingTyped()`: the text or the
number is then taken before it runs, as return would take it. Every other command leaves the typing alone, also half a number,
and it goes on after it.

A command with something that lasts while its key is down, such as a picture without its effects, ends with `.whileHeld`:

```swift
let isBefore = Value(false, undo: false)

Command("view.before", name: "Before", key: Key("b", .option)) { isBefore.value.toggle() }
    .whileHeld { isDown in isBefore.value = isDown }
```

The key runs that block in place of the action: with true as it goes down, once however long it is held, and with false as it
comes up. A key held with it that comes up ends it too, and so does the window as it loses the keyboard. A menu, a button and
command search have no key that comes up, so they run the action. `Button(command: "view.before").whileHeld()` is held as the
key is.

### Parts made from a command

| Part | What the command gives |
|---|---|
| `Button(command: "task.remove")` | name, key, hint, on/off, action |
| `ToggleButton(command: "view.snap")` | name, key, `on`, on/off, action |
| `KeyChip(command: "clip.split")` | its first key, as it is now |
| `Menu(["task.rename", .divider, "task.remove"])` | each line's name, key, tick and on/off |
| `ToolStrip(["tool.select", "tool.split"], …)` | each tool's icon, name, key and on/off |

If the app has no command with that id, a button is off, and a menu or a tool strip leaves the item out.
[Controls](controls.md) describes these parts.

### Commands from a list

```swift
var commands: [Command] {
    [Command("task.add", name: "add task") { tasks.append(draft.value) }]
        + Command.each(arrangements) { saved in
            Command("arrange.\(saved)", name: saved) { show(saved) }
        }
}
```

`Command.each(_ rows: ListValue<T>, _ make: (T) -> Command) -> [Command]` gives one command for each row of a list. A row
added while the app runs has its command, its key and its line in the menu bar at once. Only the commands of that list are
made again when it changes: the app's `commands` are asked for once, so what they read has to be in a list or in a value.

`Command.hide(while: Reading<Bool>, _ ids: (String) -> Bool) -> Command` takes commands away while the reading is true and
gives them back after, for a simpler view of the app:

```swift
    + [Command.hide(while: isSimple) { id in id.hasPrefix("curve.") }]
```

It is asked with the id of every command: the app's, those of its lists and the library's. A command that is away has no line
in the menu bar, command search and the shortcuts editor, and its key does nothing. A menu that names it passes it over, a tool
strip leaves it out, and any other control made from it is off. A key the user gave it is kept. If the user gives that key to
another command in the meantime, the two clash once it is back, and the shortcuts editor says so.

Someone who looks for such a command in command search does not find it. To tell them where it is, give the hidden commands a
line and a way back:

```swift
    + [Command.hide(while: isSimple, listedAs: "in the full app", showing: { isSimple.value = false }) { id in
        id.hasPrefix("curve.")
    }]
```

Command search then lists them under the commands that can run, with that line in the place of their group and without their
key. Choosing one closes the search, runs `showing` and then the command. One that is off by then does not run, and the status
line's hint says why. Everywhere else they stay away.

## Keys

```swift
let save = Key.command("s")              // ⌘S
let redo = Key("z", [.command, .shift])  // ⇧⌘Z
let next = Key.tab.holding(.control)     // ⌃⇥
let plain = Key("s")                     // S, with nothing held
```

| Form | What it is |
|---|---|
| `Key(_ character: Character, _ held: Key.Held = [])` | The key that types this character. A letter is the same key in either case. |
| `Key.command(_ character: Character)` | The character with ⌘ held. |
| `holding(_ more: Key.Held) -> Key` | The same key with more held. |
| `Key.function(_ number: Int)` | F1 to F12. Another number is taken as the nearer of the two. |

The named keys are `.return`, `.keypadEnter` (on the number pad), `.tab`, `.space`, `.delete` (removes what is before the
cursor), `.forwardDelete`, `.escape`, `.left`, `.right`, `.up`, `.down`, `.home`, `.end`, `.pageUp` and `.pageDown`.

`Key.Held` is a set of `.command` (⌘), `.option` (⌥), `.shift` (⇧) and `.control` (⌃), such as `[.command, .shift]`. It is an
option set over a `rawValue: UInt8`; write the set, not the number.

A key is shown in the system's signs (⌘K) and spoken in words ("command K"). Mullion knows the places of the keys on the US
keyboard. A key that another layout has elsewhere is told by its character.

### Which command gets a key press

The first of these that has the key:

1. The part with the focus. A text field takes letters and its own editing keys. Another [control](controls.md) takes only its
   own keys.
2. The panel that holds the focus: its commands made with `panel:`. For a panel inside another, the nearer panel comes first.
3. The window.
4. The app.

The key of a [workspace](windows-and-workspaces.md#workspaces) with ⌥ held, such as ⌥⇧5, opens it from a text field too and
writes no sign there. The text is taken as by a click elsewhere. Every other key with ⌥ writes what the keyboard layout has.

A key that nothing takes does nothing and makes no sound. Letters reach the window's commands even while a list has the focus,
unless that list has `typeToJump`.

```swift
Command("clip.nudge", name: "nudge right", key: Key("."), panel: "timeline") { nudge(1) }
```

A command made with `panel:` runs only while the focus is inside the panel of that id. Two panels and the window may therefore
each have a command on one key. A clash is two commands on one key in the same place. The menu bar shows such a command
without its key, since it would otherwise take the key before the panel.

### Keys the system keeps

macOS keeps some keys for itself, as the user's own settings say. Mullion reads them from the system while the app runs, and
adds a short fixed list for what the system leaves out. A shortcut set or the shortcuts editor that asks for one of them is
refused, with the reason. If the system's list cannot be read, loading a set says so.

A key that macOS keeps only together with the globe key, such as A or a plain arrow, is free.

## The menu bar

The menu bar at the top of the screen is the system's, and Mullion fills it from the commands. Its menus, in order:

1. The app menu: about, settings (⌘,), hide, quit (⌘Q).
2. The groups of your commands, in the order the commands give them: "file", "edit", "view" and your own.
3. "window": minimise (⌘M), zoom, enter or exit full screen (⌃⌘F), close window (⌘W), bring all to front, and the open
   windows.
4. "help": the system's help search and your commands of the group "help".

A command that is off is greyed out. A command with `on` shows a tick.

An app with many groups gives the bar fewer menus of its own with `menuBar`, and puts the others into submenus:

```swift
var menuBar: [BarMenu] {
    [
        BarMenu("file", lines: [["file.new", "file.open"], ["export.start"]], groups: ["Export", "Versions"]),
        BarMenu("edit", groups: ["Nudge"]),
        BarMenu("view", submenus: [BarMenu("Panels", lines: [["view.nextPanel", "view.previousPanel"]])]),
        BarMenu("Clip", lines: [["clip.split"]], groups: ["Speed", "Colour"]),
    ]
}
```

- `lines` are ids of commands, in blocks with a line between them. "saved.*" stands for every id that begins with "saved."
- `groups` become a submenu each. `submenus` are put together by hand, where a group is not the right cut.
- Every command stays in the bar once. One that is named in `lines` is left out of its group.
- A menu named after a group has the rest of that group as lines, unless a menu lists the group in `groups`. "edit" above has
  undo, copy and paste.
- A group in no menu gets a menu of its own after the others.
- "window" and "help" are always last, and the app menu is always first.

## The library's own commands

Every app has these. You can rename them, give them other keys or take them away.

| Id | Name | Keys |
|---|---|---|
| `edit.undo`, `edit.redo` | undo, redo | ⌘Z, ⇧⌘Z |
| `edit.cut`, `edit.copy`, `edit.paste`, `edit.selectAll` | cut, copy, paste, select all | ⌘X, ⌘C, ⌘V, ⌘A |
| `edit.rowsUp`, `edit.rowsDown` | move up, move down (the selected rows of a collection with `reorder: true`) | ⌥⌘↑, ⌥⌘↓ |
| `menu.open` | open the menu for this (the right-click menu of the focused part) | none of its own: the system's context-menu key, ⌃↩ unless the user changed it |
| `window.minimise` | minimise | ⌘M |
| `window.zoom` | zoom | none |
| `window.fullScreen` | enter or exit full screen | ⌃⌘F |
| `window.close` | close window | ⌘W |
| `app.quit` | quit | ⌘Q |
| `app.search` | command search | ⇧⌘P |
| `app.settings` | settings | ⌘, |
| `view.theme` | switch theme | none |
| `view.nextPanel`, `view.previousPanel` | next panel, previous panel | ⌃⇥, ⌃⇧⇥ |
| `view.foldPanel` | fold or unfold the panel with the focus | none |

A command that cannot run now is off, and command search says why ("Nothing to undo."). Next and previous panel are off in a
window without panels. Move up and move down are off where the list with the keyboard has nothing to move.

"Switch theme" goes to the next theme in the order of the theme picker, `TokenSet.themeNames`, and from the last to the first.
A contrast twin counts as its theme, and "more contrast" stays as it is. So the bundled `dark` and `light` take turns, or
`dark-contrast` and `light-contrast` while "more contrast" is on. It is one step of undo, which puts back both the theme and
"more contrast".

**In a window with [workspaces](windows-and-workspaces.md)** there are more. They are off in other windows, and while the
workspaces [wait](windows-and-workspaces.md#pages).

| Id | What it does |
|---|---|
| `view.workspace.<name>` | Shows that workspace. It has the key its `Workspace` gives, and a tick on the one that shows. |
| `view.nextWorkspace` | Shows the next workspace. |
| `view.layout` | Opens the layout menu. |
| `view.movePanel` | Opens "move the panel". |
| `view.arrangement.<workspace>.<arrangement>` | Shows the workspace with that kept arrangement. It is named as "Arrangement 1 in edit", is in the view menu, command search and the shortcuts editor, and goes when the arrangement is removed. |

### Rename, rebind or remove one

```swift
var commands: [Command] {
    [
        Command.standard("app.search", name: "Find a command", keys: [.command("k")]),
        Command.remove("view.theme"),
    ]
}
```

- `Command.standard(_ id: String, name: String? = nil, keys: [Key]? = nil) -> Command` changes the name or the keys. What you
  leave out stays, and `keys: []` leaves it with none. What the command does stays the same.
- `Command.remove(_ id: String) -> Command` takes one away.

An id that is no command of the library is a [mistake](starting.md#mistakes): nothing is renamed or taken away.

## Shortcut sets

A named set of keys that the user can choose in the shortcuts editor.

```swift
var shortcutSets: [ShortcutSet] {
    [ShortcutSet("Left hand", keys: ["task.add": [Key("a")], "task.remove": [Key("d"), .delete]])]
}
```

`ShortcutSet(_ name: String, keys: [String: [Key]])` gives keys by command id. A command the set names has the set's keys, or
none if its list is empty. Every other command keeps its own keys, less any the set gave to another.

A clash, two commands on one key in the same place, is reported when the set is loaded and shown on both rows of the editor.

## The shortcuts editor

Every app has it already, in the window that "Settings" (⌘,) opens. To show it elsewhere, put it in a window or panel of your
own:

```swift
Window("shortcuts") {
    ShortcutsEditor()
}
```

`ShortcutsEditor()` has:

- a table of every command with its group, name and keys (two at most)
- a search field that finds a command by name or by a key, such as `⌘K` or "cmd k"
- a key field for each key of the selected command
- a select for the shortcut set in use
- "Reset this key" and "Reset all"
- "Duplicate", for a copy of the set in use, which is then the one in use
- "Export…" and "Import…", for the set as a readable text file
- a line with the number of commands, how many have a key, and how many you changed in a set of your own
- "Show changed", which lists only those

**Changing a key.** The change goes into the user's own copy of the set, which is kept in the settings. Each change is one
step of undo. A key macOS keeps is refused. A key that another command has in the same place is taken only after a question.

**Resetting a key.** A key that was taken stays with the command it was given to. "Reset this key" of the command that lost it
does not bring it back; "Reset this key" of the one that took it does.

**In a settings window of your own.** `ShortcutsEditor.isChanged` is a `Reading<Bool>`: true while a set is in use that gives other
keys than the commands' own. `ShortcutsEditor.reset()` goes back to those. The user's sets are kept, and undo brings the set back.

```swift
Button("Reset this page", when: ShortcutsEditor.isChanged) { ShortcutsEditor.reset() }
```

**In the search.** Return goes to the key field of the first command found, and down goes to the table. A command given a key
that the search no longer finds stays listed until the search changes.

## Command search

⇧⌘P (`app.search`) opens a field over the window. Typing filters every command by name and marks the letters that matched.
Each row shows the name, its group and its key. Return runs the first or the selected row, as one step of undo, and escape
closes. Commands that cannot run now come last, dimmed, with their `offHint`.

A question works too: where no name holds what was typed, the names with the most of its words show, so "how do I fade" finds
"Fade the sound". Names that only hold the typed letters somewhere apart come after all others.

An app can add rows of its own, listed under the commands:

```swift
var searchRows: [SearchRow] {
    [SearchRow("Adding a task", group: "Help") { said.value = "type a task, then press ⌘N" }]
}
```

`SearchRow(_ name: String, group: String, action: () -> Void)` takes the name it is found by, the group shown beside it, and
what choosing it does. Mullion asks for the rows each time command search opens.

## What commands cost

A command is a few words of memory, and a key press finds its command in a table by key. With 2,000 commands, command search
opens within 0.05 s and filters within a frame per key press. The shortcuts editor holds only the rows in view and ten
controls.

## A whole program

A list of tasks with two commands.

```swift
import Mullion

@main
struct Tasks: App {
    let tasks = ListValue(["write the spec", "measure on the mac", "build the small window"])
    let selected = Value<Int?>(nil)
    let draft = Value("")

    var commands: [Command] {
        [
            Command("task.add", name: "add task", key: .command("n"),
                    hint: "puts the new task on the list") {
                tasks.append(draft.value)
                draft.value = ""
            },
            Command("task.remove", name: "remove", key: .delete,
                    hint: "takes the selected task off the list",
                    when: selected.map { $0 != nil }) {
                if let row = selected.value { tasks.remove(at: row) }
            },
        ]
    }

    var window: Window {
        Window("tasks", width: 420, height: 360) {
            Panel("tasks", count: tasks.count) {
                List(tasks, selected: selected, named: "Tasks") { task in Text(task, verbatim: true) }
            } actions: {
                Button(command: "task.remove")
            }
            Row {
                TextField("new task", text: draft)
                Button(command: "task.add", style: .main)
            }
        } status: {
            Hint()
        }
    }
}
```

- "remove" shows its name and key on the button, and its hint in the status line's `Hint()` when the pointer is over the
  button. While nothing is selected, `when:` greys out the button and the menu line.
- Both ids start with `task.`, so the menu bar gets a menu named "task" that holds them.
- `style: .main` makes "add task" the window's [main button](controls.md#main-button): return in "new task" presses it.
- ⌘Z puts back every value a command changed. After "add task" the typed text is in the field again, and after "remove" the
  row is selected again. [Values](values.md#undo) says how to keep a value out of undo.
- `verbatim: true` shows a task as the user typed it. See [Text and marks](text-and-marks.md).
- The window has a `height` because it would otherwise fit the three starting rows, and a fourth would be out of view. See
  [Starting](starting.md#its-size).

A command acts on values, not on what shows. "Remove" still runs while the list's panel is folded, from its button in the
panel's title bar and from its key. `when` cannot say "selected and open", because `map` makes a reading from one value only.
The action can check the panel's `folded` value itself and do nothing.
