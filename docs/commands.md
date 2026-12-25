# Commands

What you will have at the end: actions written once as commands, with names, keys, hints and an on/off state, that
show up by themselves in buttons, the menu bar, right-click menus, command search, the shortcuts editor and the
status line's hint; the library's own commands renamed or taken away; shortcut sets the app ships; and rows of the
app's own in command search.

## A complete app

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

This is the app of the spec's second section, with two changes: `verbatim: true` on the row, since a task is the
user's own text (`docs/text-and-marks.md`), and a `height`, since a window that fits its content would fit the three
starting rows and let a fourth drop out of view (`docs/starting.md`).

- `task.remove` gives its button the name and the key, a line in the menu bar, an entry in command search, a row in
  the shortcuts editor, and the hint in the status line when the pointer is over the button.
- `when:` turns the command off while nothing is selected: the button greys out by itself, the menu line too.
- `style: .main` makes "add task" the window's main button: return in "new task" presses it (`docs/controls.md`).
- Undo is built in: ⌘Z puts back what "add task" or "remove" changed (`docs/values.md`). That is every value they
  changed: undo of "add task" also puts the typed text back into the field, and undo of "remove" selects the row
  again. A `draft` or a `selected` made with `undo: false` stays out of the step.
- A command acts on values, not on what shows: "remove" still runs while the panel of the list is folded, from its
  button in the panel's title bar and from its key. Its `when` cannot say "selected and open" today, since `map`
  makes a reading from one value only; the action may check a `folded` value of the panel's itself and do nothing.
- `Panel` has a fold arrow at the start of its title (`docs/windows-and-workspaces.md`).
- `Hint()` shows what the control under the pointer, or the one with the focus, will do.

The two commands have the group "task" (the part of the id before the first dot), so the menu bar gets a menu named
"task" that holds them.

## Command

```swift
Command("task.remove", name: "remove", key: .delete, hint: "takes the selected task off the list",
        offHint: "Select a task first.", when: selected.map { $0 != nil }) {
    if let row = selected.value { tasks.remove(at: row) }
}
```

`Command(_ id: String, name: String, key: Key? = nil, keys: [Key] = [], hint: String = "", offHint: String = "",
when: Reading<Bool>? = nil, on: Reading<Bool>? = nil, group: String = "", icon: Icon.Name? = nil, panel: String? =
nil, action: () -> Void)`:

| Parameter | What it does |
|---|---|
| `id` | A fixed name such as `task.remove`. Settings and shortcut sets refer to it. Two commands with one id are a mistake: the first is used. |
| `name` | What the user reads: "remove". Looked up in the strings table. |
| `key` | Its shortcut. |
| `keys` | A second shortcut, or both where `key` is left out. A command has two at most. |
| `hint` | One line on what it does, for the tooltip and the status line. |
| `offHint` | One line on why it cannot run now. While the command is off, command search shows it in place of the hint, and so do the status line's hint and the tooltip of a button, a toggle button or a tool made from the command. |
| `when` | While it reads false the command cannot run, and every control made from it is off. |
| `on` | For a command that toggles: whether it is on. Its controls and its menu lines show a tick. |
| `group` | Its menu in the menu bar and its group in command search: `"file"`, `"edit"`, `"view"` or the app's own. Left out, it is the part of the id before its first dot (`"file"` for an id without a dot). |
| `icon` | Its picture in a tool strip. |
| `panel` | The id of the panel it belongs to (below). Nil for a command of the window's. |
| action | What it does. Its changes of values are one step of undo, named after the command. |

`commands` is read again when it is needed, so a command can hold readings that change. Make each `Value` it uses a
stored property of the app; `selected.map { … }` written inside `commands` is fine.

### Parts made from a command

| Part | What the command gives |
|---|---|
| `Button(command: "task.remove")` | name, key, hint, on/off, action (`docs/controls.md`) |
| `ToggleButton(command: "view.snap")` | name, key, `on`, on/off, action |
| `KeyChip(command: "clip.split")` | its first key, as it is now |
| `Menu(["task.rename", .divider, "task.remove"])` | each line's name, key, tick and on/off |
| `ToolStrip(["tool.select", "tool.split"], …)` | each tool's icon, name, key and on/off |

A command id the app has no command for leaves a button off and is left out of a menu or a tool strip.

### Commands from a list

```swift
var commands: [Command] {
    [Command("task.add", name: "add task") { tasks.append(draft.value) }]
        + Command.each(arrangements) { saved in
            Command("arrange.\(saved)", name: saved) { show(saved) }
        }
}
```

`Command.each(_ rows: ListValue<T>, _ make: (T) -> Command) -> [Command]` gives one command for each row of a list
and follows it: a row put in while the app runs has its command, its key and its line in the menu bar at once.
Every command of the app is made again when the list changes.

## Keys

```swift
let save = Key.command("s")              // ⌘S
let redo = Key("z", [.command, .shift])  // ⇧⌘Z
let next = Key.tab.holding(.control)     // ⌃⇥
let plain = Key("s")                     // S, with nothing held
```

`Key` is one key of the keyboard with the keys held beside it:

- `Key(_ character: Character, _ held: Key.Held = [])`: the key that types this character. A letter is the same key
  in either case.
- `Key.command(_ character: Character)`: the character with ⌘ held.
- `holding(_ more: Key.Held) -> Key`: the same key with more held.
- `Key.function(_ number: Int)`: F1 to F12; another number is taken as the nearer of the two.
- Named keys: `.return`, `.keypadEnter` (the number pad's), `.tab`, `.space`, `.delete` (removes what is before the
  cursor), `.forwardDelete`, `.escape`, `.left`, `.right`, `.up`, `.down`, `.home`, `.end`, `.pageUp`, `.pageDown`.

`Key.Held` is a set of `.command` (⌘), `.option` (⌥), `.shift` (⇧) and `.control` (⌃): `[.command, .shift]`. It is
an option set over a `rawValue: UInt8`; app code writes the set, not the number.

A key is shown in the system's signs (⌘K) and spoken in words ("command K"). The table from a key's place to its
key is the US keyboard's; a key that another layout has elsewhere is told by its character.

### Which command gets a key press

The first that has the key, in this order:

1. The part with the focus. A text field takes letters and its own editing keys. Another control takes only its own
   keys (`docs/controls.md`).
2. The panel that holds the focus: its commands made with `panel:`.
3. The window.
4. The app.

A command made with `panel:` runs only while the focus is inside the panel of that id, and its keys are asked
before the window's. So two panels and the window may each have a command on one key; a clash is two commands on
one key in the same place. Its line in the menu bar shows no key, since the menu bar would take the key before the
panel. With the focus in a panel inside another, the nearer panel's commands are asked first, then the outer one's.

```swift
Command("clip.nudge", name: "nudge right", key: Key("."), panel: "timeline") { nudge(1) }
```

Letters reach the window's commands even while a list has the focus, unless that list has `typeToJump`. A key that
nothing takes does nothing and makes no sound.

### Keys the system keeps

macOS keeps some keys for itself, as the user's own settings say. Mullion reads them from the system while the app
runs, and adds a short fixed list of its own for what that list leaves out. A shortcut set or the shortcuts editor
that asks for one of them is refused, with the reason. Where the list cannot be read, loading a set says so. A key
that macOS keeps only together with the globe key, such as A or a plain arrow, is free.

## The menu bar

The menu bar is the system's, at the top of the screen; it is the one place Mullion does not draw. It is made from
the commands. Its menus, in order:

1. The app menu: about, settings (⌘,), hide, quit (⌘Q).
2. The groups of the app's commands, in the order the commands give them: "file", "edit", "view" and the app's own.
3. "window": minimise (⌘M), zoom, enter or exit full screen (⌃⌘F), close window (⌘W), bring all to front, and the
   open windows.
4. "help": the system's help search and the app's commands of the group "help".

A command that is off is greyed out in its menu; a command with `on` shows a tick.

## The library's own commands

They come with every app. An app may rename them, give them other keys, or take them away.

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

A window that holds workspaces adds `view.workspace.<name>` for each workspace (with the key its `Workspace` gives,
and a tick on the one that shows), `view.nextWorkspace`, `view.layout` (opens the layout menu) and `view.movePanel`
(opens "move the panel"). They are off in a window without workspaces. Each kept arrangement of a workspace has
a command too, `view.arrangement.<workspace>.<arrangement>`, named as "Arrangement 1 in edit", in the view menu,
command search and the shortcuts editor: it shows its workspace and puts the arrangement on screen, and it goes
when the arrangement is removed.

As built: "switch theme" wears the theme after the worn one among the themes the theme picker lists, in the order
of `TokenSet.themeNames`, and the first after the last. A contrast twin counts as its theme, and "more contrast"
stays as its switch shows it: with the bundled themes, `dark` and `light` take turns, and `dark-contrast` and
`light-contrast` while it is on. It is one step of undo, which puts back the theme and "more contrast" both.

Each says when it can run: next and previous panel are off in a window without panels, move up and move down where
the list with the keyboard has nothing to move, and each says why in command search ("Nothing to undo.").

```swift
var commands: [Command] {
    [
        Command.standard("app.search", name: "Find a command", keys: [.command("k")]),
        Command.remove("view.theme"),
    ]
}
```

- `Command.standard(_ id: String, name: String? = nil, keys: [Key]? = nil) -> Command` renames or rebinds one of
  the library's commands. Left out, the name or the keys stay; `keys: []` leaves it with none. What it does stays.
- `Command.remove(_ id: String) -> Command` takes one away.
- An id that is no command of the library is a mistake in app code: nothing is renamed or taken away.

## Shortcut sets

```swift
var shortcutSets: [ShortcutSet] {
    [ShortcutSet("Left hand", keys: ["task.add": [Key("a")], "task.remove": [Key("d"), .delete]])]
}
```

`ShortcutSet(_ name: String, keys: [String: [Key]])` is a named set of keys by command id. A command the set names
has the set's keys, none where it gives an empty list. Every other command keeps its own keys, less any the set
gave to another. The user chooses a set in the shortcuts editor; a key changed there goes into a copy of the set
that is the user's own, which is kept in the settings. A clash (two commands on one key in the same place) is never
silent: it is reported when the set is loaded and shown on both rows of the editor. A key given in the editor is
taken only from a command of the same place, after a question. It stays with the command it was given to: "reset this
key" of the one that had it does not bring it back, and "reset this key" of the one that took it does.

## Command search

⇧⌘P (`app.search`) opens a field over the window. Typing filters every command by name, and the letters that
matched are marked; each row shows the name, its group and its key. Return runs the first or the selected row;
escape closes. Commands that cannot run now are listed last, dimmed, with their `offHint`. A command run from here
is one step of undo, as from a key.

An app adds rows of its own, listed under the commands:

```swift
var searchRows: [SearchRow] {
    [SearchRow("Adding a task", group: "Help") { said.value = "type a task, then press ⌘N" }]
}
```

`SearchRow(_ name: String, group: String, action: () -> Void)`: the name it is found by, the group shown beside it,
and what choosing it does. The rows are asked for each time command search opens.

## The shortcuts editor

```swift
Window("shortcuts") {
    ShortcutsEditor()
}
```

`ShortcutsEditor()` is a ready-made part: a table of every command with its group, name and keys (two at most); a
search field that finds a command by name or by a key such as `⌘K` or "cmd k"; a key field for each key of the
selected command; a select for the shortcut set in use; "Reset this key" and "Reset all"; "Export…" and "Import…"
of the set as a readable text file. A key another command has is taken only when the user says so, and a key macOS
keeps is refused. Each change is one step of undo. In the search, return goes to the key field of the first command
found and down goes to the table; a command given a key the search no longer finds stays listed until the search
changes.

Every app has it already, without code, in the window that "Settings" (⌘,) opens. Put it in a window or panel of
your own to show it elsewhere.

## Types on this page

`Command`, `Key`, `Key.Held`, `ShortcutSet`, `SearchRow`, `ShortcutsEditor`; `Button(command:)`,
`ToggleButton(command:)`, `KeyChip(command:)`, `Menu`, `ToolStrip`.

Cost: a command is a few words of memory; a key press finds its command in a table by key. Command search opens
within 0.05 s with 2,000 commands and filters them per key press within a frame. The shortcuts editor holds only
the rows in view and eight controls.
