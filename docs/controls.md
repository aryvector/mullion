# Controls

What you will have at the end: every ready-made control on screen, each reading and writing a value: buttons, the
main button and its running form, toggle buttons, a tool strip, links, tick boxes, choices, switches, selects,
menus, text fields, text areas, number, search, key and colour fields, sliders, progress bars and a meter.

## A complete window

```swift
import Mullion

@main
struct Export: App {
    let title = Value("the spring path")
    let notes = Value("")
    let width = Value(1920.0)
    let preset = Value(0)
    let format = Value(1)
    let sound = Value(true)
    let wrap = Value(false)
    let loop = Value(true)
    let opacity = Value(0.6)
    let level = Value(-6.0)
    let done = Value<Double?>(0)
    let running = Value(false)
    let shortcut = Value<Key?>(.command("e"))
    let fill = Value(ColorField.Pick.token(.accent))
    let query = Value("", undo: false)
    let said = Value("ready")

    var window: Window {
        Window("export", width: 640) {
            Heading("export")
            Row(align: .start) {
                TextField("Title", text: title, placeholder: "Untitled") {
                    $0.contains("/") ? "A title cannot hold a slash. Remove it." : nil
                }
                NumberField("Width", number: width, unit: "px", unitSpoken: "pixels", range: 16...8192)
                Select("Format", options: ["ProRes", "H.264", "HEVC"], selected: format)
            }
            TextArea("Notes", text: notes, placeholder: "Say what changed", lines: 2...5)
            Choice("Preset", options: ["Faster", "Balanced", "Smaller"], selected: preset).labelled()
            Row {
                TickBox("Keep sound", on: sound)
                Switch("Word wrap", on: wrap)
                ToggleButton("Loop", on: loop)
            }
            Row {
                Slider("Opacity", number: opacity, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }.labelled()
                Meter("Level", level: level, range: -60...0, warnFrom: -12, badFrom: -3) {
                    "\(Int($0.rounded())) dB"
                }.labelled()
            }
            Row(align: .start) {
                KeyField("Shortcut for export", key: shortcut).labelled(above: true)
                ColorField("Fill", color: fill)
                SearchField("Search presets", text: query)
            }
            Row {
                Button("Export", style: .main, key: .command("e"), running: running) {
                    running.value = false
                    done.value = 0
                } action: {
                    running.value = true
                    done.value = nil
                }
                Progress(done: done, note: running.map { $0 ? "exporting" : "not exporting" })
                Spacer()
                Button("More", icon: .more, menu: Menu(["edit.copy", "edit.paste"]))
                Link("Show in folder") { said.value = "the folder would open here" }
            }
        } status: {
            Text(said, rank: .muted)
        }
    }
}
```

Tab walks the controls in reading order; each shows a focus ring. Press "Export": it becomes "stop" in the same
spot, the progress bar says "working", and a press of "stop" (or escape while it has the focus) ends the run.

## True of every control

- **Off.** Each takes `when:` (a `Reading<Bool>`). While it reads false the control is drawn in `color.off`, takes
  no input, is skipped by tab, and is still read by a screen reader, as "dimmed". For a control that is always off,
  give `when: Value(false)`.
- **Hint.** `.hint("one line")` gives it a tooltip and a line in the status line's hint. A control made from a
  command has the command's hint; while the command is off, a button, a toggle button or a tool shows its
  `offHint` instead, where it has one.
- **Mixed.** The controls that show a value (text field, number field, slider, select, colour field, choice,
  switch, tick box) take `mixed:` (a `Reading<Bool>`): true while the things the control edits differ. It then
  shows the word "mixed" in `color.muted` (a tick box shows its dash, a switch its knob in the middle), is spoken
  as "mixed", and the first change sets the value for all of them. Turning `mixed` back to false is the app's work.
- **Focus.** The ring is `line.focus` in `color.focus`, outside the control's edge where there is room.
- **Click area.** At least `size.target` on each side, also where the drawn mark is smaller.
- **Reduce motion.** With the system's setting on, a control changes state at once.
- **Names.** A control's name and label are looked up in the app's strings table and shown in the theme's case.

## Buttons

### Button

```swift
Button("Duplicate") { duplicate() }
Button("Add", icon: .add) { add() }
Button("Save as preset", key: .command("s")) { save() }
Button("Close", style: .bare, icon: .close) { close() }
Button("Paste", when: canPaste) { paste() }
```

`Button(_ name: String, style: Button.Style = .plain, icon: Icon.Name? = nil, key: Key? = nil, when: Reading<Bool>?
= nil, running: Reading<Bool>? = nil, stop: (() -> Void)? = nil, action: () -> Void)`.

- `style`: `.plain` (an outline), `.main` (the main button, below) or `.bare` (no outline, for a title bar or a
  panel's actions).
- `icon`: an icon before the name.
- `key`: presses it from anywhere in the window, and is shown after the name.
- It acts when the pointer's button is let go inside it; moving out first calls it off. Space or return presses it
  while it has the focus.
- Spoken: "duplicate, button"; with a key, "save as preset, button, command S".

`Button(command id: String, style: Button.Style = .plain, icon: Icon.Name? = nil)` is made from a command: the
command gives its name, key, hint, whether it can be pressed and what it does (`docs/commands.md`). A command the
app does not have leaves the button off. Its action is one step of undo.

`Button(_ name: String, style: Button.Style = .plain, icon: Icon.Name? = nil, menu: Menu)` opens a menu of commands
under itself, such as a "more" button. Without an icon it shows a small arrow after its name. Spoken: "menu
button".

### Main button

The one action a window is for: export, save, greet. One per window or dialog at most.

```swift
Button("Greet", style: .main, key: .return) { greet() }
```

It is filled with `color.solid`, its name in `color.on-solid`, bold, `size.main` tall. Return presses it while the
focus is inside the panel or workspace that shows it, unless a text area has the focus; return in a text field
first takes the text, then presses it. A window with workspaces has no main button that takes return from anywhere.
Spoken: "greet, default button".

**Running.** Give `running:` a reading that is true while the action's work runs, and `stop:` what a press does
then:

```swift
Button("Export", style: .main, running: exporting) {
    exporting.value = false          // stop
} action: {
    exporting.value = true           // start
}
```

While `running` reads true the same button reads "stop", in the same spot and at the same size, and a press calls
`stop`. Its own key does nothing then; escape stops it only while it has the focus. Put the work's `Progress`
beside it. `running:` without `stop:` is a mistake: a single block after it is the action, and "stop" would do
nothing. Spoken while running: "stop, button".

### Toggle button

```swift
ToggleButton("Snap", on: snap)
ToggleButton(command: "view.snap")
```

- `ToggleButton(_ name: String, on: Value<Bool>, when: Reading<Bool>? = nil)`.
- `ToggleButton(command id: String)`: made from a command that has an `on:` reading; a press runs the command, and
  the command's key is shown after the name.

For a setting in a bar that takes effect at once: snap, loop, mute. On, it shows a tick before its name and wears
the accent colour; the room for the tick is always kept, so nothing beside it moves. Space, return or a click flips
it. Spoken: "snap, toggle button, on".

### Tool strip

```swift
ToolStrip(["tool.select", "tool.split", "tool.slip"], selected: tool, showsNames: toolNames, .down)
```

`ToolStrip(_ tools: [String], selected: Value<String>, showsNames: Value<Bool>, _ axis: Axis = .down)`: a set of
tools of which one is active. Each tool is a command id: the strip shows the command's `icon`, name and key, and
fills the active one with `color.solid`. A click, space or return on a tool, or the tool's own key from anywhere in
the window, runs its command; a tool's command that ran, from a menu or command search too, writes its id into
`selected`. A tool whose command cannot run is off; an id the app has no command for is left out.

The last item hides the names and, in the same spot, shows them again; `showsNames` reads true while they show. Keep
it in a value the app keeps if the choice should last. Hidden names stay in each tool's tooltip and in what is spoken.
A strip across keeps the length it has with its names shown. The arrow keys move between the tools; tab enters and
leaves the strip as one stop. Spoken: "tools, group", then "split, 2 of 3, not selected, C".

The commands of the tools give `icon:` and usually `on:`, so that menus tick the tool in use:

```swift
Command("tool.split", name: "Split", key: Key("c"), on: tool.map { $0 == "tool.split" }, icon: .remove) {
    said.value = "split"
}
```

### Link

```swift
Link("Show in folder") { reveal() }
```

`Link(_ name: String, when: Reading<Bool>? = nil, action: () -> Void)`: for going somewhere (a help page, a file in
its folder, another panel), not for an action on data. Underlined text in `color.ink`. Return or a click follows
it. Spoken: "show in folder, link".

## Selecting

### Tick box

```swift
TickBox("Source region", on: showsRegion)
```

`TickBox(_ name: String, on: Value<Bool>, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil)`: one yes-or-no
setting, or one of several that do not exclude each other. A tick on `color.solid` when on; with `mixed` true, a
dash. Space or a click flips it; the name is part of the click area. Spoken: "source region, tick box, ticked".

### Choice

```swift
Choice("Export preset", options: ["Faster", "Balanced", "Smaller"], selected: preset).labelled()
Choice("What to export", options: ranges, selected: range, shape: .list).labelled(above: true)
```

`Choice(_ name: String, options: [String], selected: Value<Int>, shape: Choice.Shape = .row, mixed: Reading<Bool>?
= nil, when: Reading<Bool>? = nil, hints: [String] = [])`: exactly one of a few things that are all worth seeing.
`selected` is the place of the option in `options`, from 0.

- `shape`: `.row` for 2 to 5 short names (the selected one is filled and bold), `.list` when names are long (the
  selected one has a filled mark in its box). With more than 7 options use a select.
- `hints`: one line for each option, in the order of `options`, for its tooltip and the status line.
- The name is not drawn. `labelled()` draws it before the choice, `labelled(above: true)` over it; a screen reader
  hears it once either way. Without `labelled`, put a text beside it.
- The arrow keys move the selection; tab enters and leaves the group as one stop. Spoken: "export preset, group",
  then "faster, 1 of 3, selected".

### Switch

```swift
Switch("Word wrap", on: wraps)
```

`Switch(_ name: String, on: Value<Bool>, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil)`: turns a feature
on or off, at once. A track with a square knob at its start (off) or its end (on), the name, and the word "off" or
"on". Space or a click flips it; the knob can be dragged, and let go past the middle it changes; escape calls the
drag off. Spoken: "word wrap, switch, on".

### Select

```swift
Select("Case", options: ["As written", "Lowercase", "Uppercase"], selected: textCase)
```

`Select(_ label: String, options: [String], selected: Value<Int>, mixed: Reading<Bool>? = nil, when: Reading<Bool>?
= nil)`: one of many, where only the selected one needs to be seen. Closed, it shows its label over it, the
selected option and an arrow. A click, space, return or the down arrow opens a menu of the options, with the
selected one ticked, lying over the select where the window has room. In the menu the arrows move, typing jumps to
a name, return selects, and escape closes and keeps the old one. Spoken: "case, pop-up button, lowercase".

### Menu

```swift
List(tasks, selected: selected, named: "Tasks") { Text($0, verbatim: true) }
    .menu(Menu(["task.rename", .divider, .submenu("Move", ["task.top", "task.end"]), "task.remove"]))

Button("More", icon: .more, menu: Menu(["task.rename", "task.remove"]))
```

`Menu(_ items: [Menu.Item])` is the list of what can be done here. Its items are made from command ids: the name,
the key, the tick and whether an item can be chosen come from the command. `Menu.Item` is:

- `.command("task.rename")`, or just the string `"task.rename"`: a text written where an item is expected is a
  command's id;
- `.divider`: a line between two groups;
- `.submenu("Move", [items])`: a name that opens a menu of its own.

A command the app does not have is left out, and a submenu with no line of its own is no line of its menu.

`.menu(_:)` on any part gives it a right-click menu: a right click opens it at the pointer, and the command "open
the menu for this" (the system's context-menu key, ⌃↩ unless the user changed it) opens it while the keyboard is
inside the part. In a list, a tree or a table the row under the pointer is selected first, so the menu's commands
act on it. Asked for by the keyboard, the menu is for the selected rows; with none selected, for the row the keyboard
is on, which is selected then, or for no row. Where there is no menu, nothing opens and nothing is selected.

The menu is drawn on `color.raised` with an outline. The arrows move, right opens a submenu, left closes it, typing
jumps, return runs, escape closes. It closes on a click outside, in another window of the app too.
Spoken: "menu, 5 items", then each item with its state and place. A menu is drawn inside its window: it cannot reach past
the window's edge, and one that is larger than its window shows a part of itself.

The menu bar at the top of the screen is the system's (`docs/commands.md`).

## Entering

The text field, the text area and the colour field use the system's own text view while they have the focus, so
they get its editing keys, selection, undo while typing, input methods, dictation and spelling. Without the
focus they are drawn by the kit, with the same text, selection and scroll.

### Text field

```swift
TextField("Your name", text: name, placeholder: "As on your badge") {
    $0.contains("/") ? "A name cannot hold a slash. Remove it." : nil
}
TextField("Title", text: title, commit: .whenDone)
```

`TextField(_ label: String, text: Value<String>, placeholder: String = "", commit: TextField.Commit = .everyKey,
mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil, check: ((String) -> String?)? = nil)`: one line of text.

- The label stands over a box as wide as the room it is given; the placeholder, in `color.muted`, shows in the
  empty box.
- `commit`: `.everyKey` writes into the value after every key; `.whenDone` on return and on leaving the field.
- `check`: returns what is wrong and how to fix it, or nil. A problem never blocks typing: it shows under the
  field, with an outline in `color.bad` and a mark, once the user stops typing or leaves the field, and goes when
  the field is left.
- When the field gets the focus, by a click or by tab, its whole text is selected, so what is typed then replaces
  it; after return it is selected again. ⌘A selects it all while the field has the focus.
- Return takes the text, then presses the window's main button. Escape puts back the text the field had when it got
  the focus, or the one a command or undo gave it since; a second escape is the window's.
- Spoken: "your name, text field", and the text. A problem is read out when it appears.

### Text area

```swift
TextArea("Notes", text: notes, placeholder: "Say what changed", lines: 3...8)
```

`TextArea(_ label: String, text: Value<String>, placeholder: String = "", lines: ClosedRange<Int> = 3...8, commit:
TextField.Commit = .everyKey, when: Reading<Bool>? = nil, check: ((String) -> String?)? = nil)`: a text field of
several lines. The box is as tall as its text, from the least to the most lines of `lines`; beyond that the text
scrolls inside it. Return makes a new line; ⌘-return takes the text (with `.whenDone`). Escape puts back the text
it had when it got the focus. Only the lines that show are laid out, however long the text is. Known limit: a
tooltip that reaches over a text area shows behind it.

### Number field

```swift
NumberField("Height", number: height, unit: "pt", unitSpoken: "points", range: 0...400)
NumberField("Scale", number: scale, step: 0.1, digits: 2)
```

`NumberField(_ label: String, number: Value<Double>, unit: String = "", unitSpoken: String = "", range:
ClosedRange<Double>? = nil, step: Double = 1, digits: Int = 0, mixed: Reading<Bool>? = nil, when: Reading<Bool>? =
nil)`. Three ways to set it:

1. Type a number and press return. Simple sums work: `30+12`, `1920/2`. The unit may be typed along.
2. The up and down arrows change it by one `step`; with shift ten steps, with option a tenth of a step.
3. Drag sideways on the field; shift and option work as above.

An arrow key and a drag start from what was typed, when it is not taken yet.

A number outside `range` is not taken: the field keeps what was typed and says which range it needs. Return then
does not press the main button. A click on the button, or its own key, still does, with the old number. Escape puts
back the old number, while typing and while dragging. `digits` is how many digits show after the decimal sign.
`unitSpoken` is what a screen reader says for the unit. Spoken: "height, 30 points, stepper".

### Search field

```swift
let query = Value("", undo: false)
SearchField("Search commands", text: query, results: found)
```

`SearchField(_ label: String, text: Value<String>, results: Reading<Int>? = nil, when: Reading<Bool>? = nil)`: a
field that filters what is shown. A search icon at its start; once it holds text, a clear button at its end. The
label is shown inside the empty field. What is typed is written into the value after a short pause, and at once on
return. Escape clears it; a second escape leaves it. `results` is how many things were found, for a screen reader,
which hears it when it changes. Spoken: "search commands, search field".

### Key field

```swift
let split = Value<Key?>(.command("k"))
KeyField("Shortcut for split clip", key: split) { key in
    key == .command("q") ? "macOS keeps ⌘Q for itself. Choose another key." : nil
}.labelled()
```

`KeyField(_ name: String, key: Value<Key?>, when: Reading<Bool>? = nil, check: ((Key) -> String?)? = nil, clash:
((Key) -> String?)? = nil)`: records a shortcut.

- It shows its key. Return, space or a click starts recording ("press the new keys"), and the next key, with what
  is held, is the new shortcut. Escape, a second click or leaving the field calls the recording off. Delete removes
  the shortcut (`nil`). Tab is never taken.
- A key macOS keeps for itself, such as ⌘⇥, is refused with the reason ("macOS keeps ⌘⇥ for itself. Choose another
  key."), whatever `check` says (`docs/commands.md`, "Keys the system keeps").
- `check`: the app's own reason why this key cannot be the shortcut and what to do, or nil. A refused key is not
  taken, the reason shows under the field, and the field goes on recording.
- `clash`: the name of the command that has this key now, or nil. The field then shows whose it is; return takes
  the key over, escape keeps the old one. Taking the key from the other command is the app's work.
- The name is not drawn; `labelled()` or `labelled(above: true)` draws it. Spoken: "shortcut for split clip,
  command K, button".

The shortcuts editor is built on key fields (`docs/commands.md`).

### Colour field

```swift
let fill = Value(ColorField.Pick.token(.accent))
ColorField("Fill", color: fill)
ColorField("Clip", color: clip, tokens: [Token<Color>("app.clip.voice"), .accent])
```

`ColorField(_ label: String, color: Value<ColorField.Pick>, tokens: [Token<Color>]? = nil, mixed: Reading<Bool>? =
nil, when: Reading<Bool>? = nil)`. It shows a square of the colour and its value as text. Three ways to set it:
type a value (`#c6ff00`, the short `#cf0`, `198, 255, 0`, or the name of a colour of the theme); open the menu with
the arrow at its end or the down arrow key and choose a colour of the theme, so that the field follows the theme;
or choose the menu's last row, which opens the system's colour picker (one picker for all the app's windows).
`tokens` are the colours its menu offers: nil offers every colour of the kit.

`ColorField.Pick` is what it holds:

- `.fixed(Color)`: a colour of its own;
- `.token(Token<Color>)`: a colour of the theme by its name;
- `color(in: Theme) -> Color`: the colour to draw with in that theme.

Spoken: "fill, colour, accent" or "fill, colour, red 198, green 255, blue 0".

## Ranges

### Slider

```swift
Slider("Opacity", number: opacity, range: 0...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }.labelled()
Slider("Zoom", number: zoom, range: 0.25...4, step: 0.25, marks: [1, 2], default: 1)
```

`Slider(_ name: String, number: Value<Double>, range: ClosedRange<Double> = 0...1, step: Double? = nil, marks:
[Double] = [], default: Double? = nil, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil, shows: ((Double) ->
String)? = nil)`: a value where feel matters more than the exact number.

- A line with a knob, as wide as the room it is given. Drag the knob, or click the line to move it there.
- `step`: what an arrow key changes and what a drag lands on; a hundredth of the range when nil. Left and right
  change it by a step, with shift by ten; home and end jump to the ends.
- `marks`: numbers ticked under the line; the knob snaps to one when the pointer is near it.
- `default`: what a double click puts back; the number it started with when nil.
- `shows`: the number as it is written at the end and spoken. When nil, a percentage of the range, spoken only. The
  room for the written number is as wide as the widest of the numbers at the two ends of the range and the number
  now, as `shows` writes them. A number wider than the ends, as "62.5" in a slider of 0 to 100, makes the room grow,
  and the room never shrinks after it: the number is never cut. A
  click on the written number lets the user type one, as it is shown: 75 for "75%"; leaving it with nothing typed
  sets nothing. This works for a number written evenly along the range; for decibels over a gain, put a number
  field beside the slider instead.
- The name is not drawn; `labelled()` or `labelled(above: true)` draws it. Spoken: "opacity, 60 percent, slider".

### Progress

```swift
let done = Value<Double?>(nil)          // nil: how much is left is not known yet
Progress(done: done, note: status)
Progress(done: Value(1), note: Value("Exported to the Renders folder"))
Progress(done: done, failed: problem)   // problem: Value<String?>
```

`Progress(done: Reading<Double?>, note: Reading<String>? = nil, paused: Reading<Bool>? = nil, failed:
Reading<String?>? = nil)`: work that takes longer than a moment, shown where it was started.

- `done` from 0 to 1: a bar and a percentage. At 1 it reads "finished". Nil: a block that moves beside the word
  "working"; with reduce motion on, the block stands still.
- `note`: what is happening and how long is left, under the bar, spoken as its name.
- `paused`: true while the work rests; the bar stands still and reads "paused".
- `failed`: while it holds a message, an inline message of the kind problem takes the bar's place.
- A screen reader hears the note and the percentage at every quarter of the way and when the state changes; a
  failure at once. It is drawn a few times a second at most, however often `done` is set.

### Meter

```swift
Meter("Level", level: loudness, range: -60...0, warnFrom: -12, badFrom: -3) {
    "\(Int($0.rounded())) dB"
} speaks: {
    "\($0 < 0 ? "minus " : "")\(Int(abs($0).rounded())) decibels"
}.labelled()
```

`Meter(_ name: String, level: Reading<Double>, range: ClosedRange<Double> = 0...1, warnFrom: Double? = nil,
badFrom: Double? = nil, shows: ((Double) -> String)? = nil, speaks: ((Double) -> String)? = nil)`: a level that
changes all the time. Twelve segments lit up to the level in `color.accent`, from `warnFrom` on in `color.warn`,
from `badFrom` on in `color.bad`; those are also the last segments, so the level reads without colour. `shows`
writes the number beside the segments; `speaks` is what a screen reader says where that differs ("minus 6 decibels"
for "-6 dB"). The name is not drawn; `labelled()` draws it. A screen reader hears the level when it asks, not on
every change.

## `labelled(above:)`

`Slider`, `Meter`, `Choice` and `KeyField` say their name to a screen reader but do not draw it. `labelled(above:
Bool = false) -> any Part` draws the name before the control, or over it with `above: true`, as a text that is not
spoken, so the name is heard once. The other controls draw their label or name themselves.

## Types on this page

`Button`, `Button.Style`, `ToggleButton`, `ToolStrip`, `Link`, `TickBox`, `Choice`, `Choice.Shape`, `Switch`,
`Select`, `Menu`, `Menu.Item`, `TextField`, `TextField.Commit`, `TextArea`, `NumberField`, `SearchField`,
`KeyField`, `ColorField`, `ColorField.Pick`, `Slider`, `Progress`, `Meter`.

Cost: each control is one node, and a change draws it again and nothing else. The fields of a window share one
system text view, lent to the field that has the focus and kept once a field was typed in; the text areas of a
window share one too, lent to the area that has the focus. A select's or a menu's items exist only while it
is open. `docs/resources.md` has the numbers.
