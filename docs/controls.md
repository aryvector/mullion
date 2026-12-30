# Controls

The ready-made controls: buttons, tick boxes, menus, fields, sliders and meters.

```swift
let sound = Value(true)
let opacity = Value(0.6)

TickBox("Keep sound", on: sound)
Slider("Opacity", number: opacity, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }.labelled()
```

A control shows a [value](values.md) and changes it.

## True of every control

- **Keyboard.** Tab walks the controls in reading order. The focus ring is `line.focus` in `color.focus`, outside the
  control's edge where there is room.
- **Off.** While the `Reading<Bool>` given as `when:` is false, the control is drawn in `color.off`, takes no input and is
  skipped by tab. A screen reader reads it as "dimmed". For a control that is always off, give `when: Value(false)`.
- **Hint.** `.hint("one line")` gives a tooltip and a line for the status line's hint. A control made from a command has the
  command's hint. While the command is off, a button, a toggle button or a tool shows its `offHint`, if it has one.
- **Mixed.** For a control that edits several things, make `mixed:` (a `Reading<Bool>`) true while they differ. The control
  then shows and speaks the word "mixed", in `color.muted`. A tick box shows a dash instead, and a switch puts its knob in the
  middle. The first change sets all the things; your app then turns `mixed` back to false. The text field, number field,
  slider, select, colour field, choice, switch and tick box have it.
- **Click area.** At least `size.target` on each side, also where the drawn mark is smaller.
- **Reduce motion.** With the system's setting on, a control changes state at once.
- **Names.** Names and labels are looked up in the app's [strings table](text-and-marks.md) and shown in the theme's case.

### `leavesOnReturn()`

```swift
Panel("Inspector", id: "inspector") {
    Form { NumberField("Opacity", number: opacity, unit: "%") }.leavesOnReturn()
}
```

Return in a field of one line inside the part takes the text and gives the keyboard back to the part that had it before, such
as the timeline beside an inspector. A text with a problem keeps it. Return ends there and presses no main button.

### `takesKeyboard(when:)`

```swift
let asksForName = Value(false, undo: false)
TextField("Name", text: name).takesKeyboard(when: asksForName)
```

Set the value to true, as in the command that opens a form, and the keyboard goes to the first part in it that the keyboard stops
at. The value then goes back to false by itself. It may be true already as the part appears: for a
part in a folded panel it waits until the panel opens. On any part.

### `onScreen`

```swift
Hosted("level", view: meter).onScreen { shows in if shows { microphone.open() } else { microphone.close() } }
```

`onScreen(_ tell: (Bool) -> Void) -> any Part`, on any part, runs your closure with true when the part comes on screen and with
false when it goes off. Use it for what must not go on unseen. A part is off screen while its window is closed, minimised, hidden
or wholly covered; in a panel that is folded, hidden or behind another tab; in a workspace that does not show; and where it is
scrolled out of sight. The calls take turns and start with true.

### `labelled(above:)`

`Slider`, `Meter`, `Choice` and `KeyField` do not draw their name; the other controls do. Add `labelled()` to draw it before
the control, or `labelled(above: true)` to draw it over the control, muted. A screen reader hears the name once either way.

A `TextField`, a `NumberField`, a `ColorField`, a `TextArea` and a `Select` draw their label over the box. `labelled()` puts it
before the box. In a [`Form`](layout.md#form) the names of the fields line up. In a panel's title bar a line over the field has no
room:

```swift
Panel("keyframes") {
    Text("the keyframes")
} actions: {
    NumberField("Speed", number: speed, unit: "%").labelled().width(.fixed(140))
}
```

The width is that of the label and the field together. The message of a problem has no room in a title bar: a number field
tells the app with `refused:`, and the app says it elsewhere.

Full form: `labelled(above: Bool = false) -> any Part`.

## Buttons

### Button

```swift
Button("Duplicate") { duplicate() }
Button("Add", icon: .add) { add() }
Button("Save as preset", key: .command("s")) { save() }
Button("Close", style: .bare, icon: .close) { close() }
Button("Paste", when: canPaste) { paste() }
```

- `style`: `.plain` (an outline), `.main` (the [main button](#main-button)) or `.bare` (no outline, for a title bar or a
  panel's actions).
- `icon`: shown before the name.
- `key`: presses it from anywhere in the window, and is shown after the name.

It acts when the pointer's button is let go inside it; moving out first calls it off. Space or return presses it while it has
the focus. Spoken: "duplicate, button", or with a key "save as preset, button, command S".

Full form: `Button(_ name: String, style: Button.Style = .plain, icon: Icon.Name? = nil, key: Key? = nil, when: Reading<Bool>?
= nil, running: Reading<Bool>? = nil, stopHint: String = "", stop: (() -> Void)? = nil, action: () -> Void)`.

**From a command.** `Button(command id: String, style: Button.Style = .plain, icon: Icon.Name? = nil)` takes its name, key,
hint, on/off state and action from a [command](commands.md). Its action is one step of undo. If the app has no such command,
the button is off.

**With a shorter word.** `Button(command: "view.zoomToFit", label: "fit")` shows this word and the command's key. The tooltip and
a screen reader say the command's name.

**An icon alone.** `Button(icon: .stepForward, name: "Next frame", key: .right) { step(1) }` shows only the picture. Its name and
key are in its tooltip and are spoken. It takes the same `style` and `when` as other buttons. Also `Button(icon: Icon.Name,
command: String, style: Button.Style = .plain)` and `Button(icon: Icon.Name, name: String, style: Button.Style = .plain, menu:
Menu)`; the second, with `.more`, holds what has no room in a title bar.

The full form is `Button(icon: Icon.Name, name: String, style: Button.Style = .plain, key: Key? = nil, when: Reading<Bool>? =
nil) { … }`.

**Held.** `Button("Before") { }.whileHeld { isDown in isBefore.value = isDown }` acts for as long as it is held, by the pointer or
by space or return: the block gets true as it goes down and false as it ends. `whileHeld()` without a block does the same for the
button of a [command with `whileHeld`](commands.md).

**A name that follows a value.** `Button(count.map { "Remove \($0) clips" }) { remove() }` takes a `Reading<String>` in place of
the name.

**With a menu.** `Button(_ name: String, style: Button.Style = .plain, icon: Icon.Name? = nil, menu: Menu)` opens a
[menu](#menu) of commands under itself, such as a "more" button. Without an icon it shows a small arrow after its name. The name
may be a `Reading<String>`, and then follows its value.
Spoken: "menu button".

### Main button

The one action a window is for: export, save, greet. Use one per window or dialog at most.

```swift
Button("Greet", style: .main, key: .return) { greet() }
```

It is `size.main` tall and filled with `color.solid`, its name bold in `color.on-solid`. Spoken: "greet, default button".

Return presses it while the focus is inside the panel or workspace that shows it. With the keyboard elsewhere in the window it
does too, where nothing nearer has a use for return. In a text field, return first takes the text. In a text area, it does not
press the button.

Where return belongs to another command, as "open" beside a list of files, leave it that key:
`Button(command: "file.new", style: .main, takesReturn: false)`. A screen reader then says no "default".

A field that has taken its text hands return on. Where the main button does something large, such as an export, leave return
alone on any button: `Button("Export", style: .main) { export() }.takesReturn(false)`. With the keyboard on the button, return
still presses it.

**Work that takes time.** Give `running:` a reading that is true while the work runs, and `stop:` what a press does then:

```swift
Button("Export", style: .main, running: exporting, stopHint: "Ends the export.") {
    exporting.value = false          // stop
} action: {
    exporting.value = true           // start
}
```

The button then reads "stop", in the same spot and at the same size. A press calls `stop`, and so does escape while the button
has the focus. Its own key does nothing. `stopHint:` is what the status line and the tooltip say then; the hint of the button
itself is for the start. Spoken: "stop, button". Put the work's [`Progress`](#progress) beside it.

`running:` without `stop:` is a [mistake](starting.md#mistakes): a single block is the action, so "stop" would do nothing.

### Toggle button

For a setting in a bar that takes effect at once: snap, loop, mute.

```swift
ToggleButton("Snap", on: snap)
ToggleButton(command: "view.snap")
ToggleButton(icon: .loop, name: "Loop", on: loops)
```

Space, return or a click flips it. On, it wears the accent colour and shows a tick before its name. The tick's room is always
kept, so nothing beside it moves. Spoken: "snap, toggle button, on".

`.small()` makes it as narrow as its word, in small letters, for a row that has several: `ToggleButton("Mute", on:
muted).small()`. On, it is filled in place of the tick, and a command's key stands in its tooltip.

With `icon:` it shows the picture and no word. On, it is filled with `color.solid`, as the active tool of a strip is. Its name is
spoken and stands in the tooltip. Use it where everybody knows the picture.

Full forms: `ToggleButton(_ name: String, on: Value<Bool>, when: Reading<Bool>? = nil)` and `ToggleButton(command id:
String)`. The second needs a command with an `on:` reading. A press runs it, and its key is shown after the name. For an icon
alone: `ToggleButton(icon: Icon.Name, name: String, on: Value<Bool>, when: Reading<Bool>? = nil)` and `ToggleButton(icon:
Icon.Name, command: String)`.

### Tool strip

A set of tools of which one is active.

```swift
ToolStrip(["tool.select", "tool.split", "tool.slip"], selected: tool, showsNames: toolNames, .down)
```

Each tool is the id of a [command](commands.md). The strip shows the command's `icon`, name and key, and fills the active tool
with `color.solid`. Give the commands an `icon:`, and usually an `on:`, so that menus tick the tool in use:

```swift
Command("tool.split", name: "Split", key: Key("c"), on: tool.map { $0 == "tool.split" }, icon: .split) {
    said.value = "split"
}
```

A click, space or return on a tool runs its command, and so does the tool's own key from anywhere in the window. The strip
then writes the command's id into `selected`, also when the command ran from a menu or command search. A tool whose command
cannot run is off, and an id without a command is left out. The arrow keys move between the tools; tab enters and leaves the
strip as one stop.

The last item hides the names, and shows them again in the same spot. `showsNames` is true while they show; keep it in a value
the app keeps if the choice should last. Hidden names stay in the tooltips and in what is spoken. A strip that runs across
keeps the length it has with its names shown.

Tools in two groups, such as the common ones and "more tools" in a folded panel, are two strips with the same `selected` and
`showsNames`. Give the second one `hasNamesItem: false`, so that the item is there once.

With `.width(.fill)` the rows of a strip that runs down are as wide as the strip, and the icons stay at the start. In a
`Panel(padding: .space0)` the rows then go from edge to edge, and the strip leaves its own outline to the panel.

Spoken: "tools, group", then "split, 2 of 3, not selected, C".

Full form: `ToolStrip(_ tools: [String], selected: Value<String>, showsNames: Value<Bool>, hasNamesItem: Bool = true,
_ axis: Axis = .down)`.

### Link

For going somewhere: a help page, a file in its folder, another panel. An action on data is a button.

```swift
Link("Show in folder") { reveal() }
```

Underlined text in the colour of its `rank`, and in `color.ink` under the pointer. Use `.muted` for a link at the end of a row.
Return or a click follows it. Spoken: "show in folder, link".

Full form: `Link(_ name: String, rank: Rank = .ink, when: Reading<Bool>? = nil, action: () -> Void)`.

## Selecting

### Tick box

For one yes-or-no setting, or for several that do not exclude each other.

```swift
TickBox("Source region", on: showsRegion)
```

On, it shows a tick on `color.solid`. Space or a click flips it, and the name is part of the click area. Spoken: "source
region, tick box, ticked".

Full form: `TickBox(_ name: String, on: Value<Bool>, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil)`.

### Choice

For exactly one of a few things that are all worth seeing.

```swift
Choice("Export preset", options: ["Faster", "Balanced", "Smaller"], selected: preset).labelled()
Choice("What to export", options: ranges, selected: range, shape: .list).labelled(above: true)
```

- `selected`: the place of the option in `options`, from 0.
- `shape`: `.row` for 2 to 5 short names (the selected one is filled and bold), `.list` for long names (the selected one has a
  filled mark in its box). With more than 7 options, use a [select](#select).
- `hints`: one line for each option, in the order of `options`, for its tooltip and the status line.

The arrow keys move the selection. Tab enters and leaves the group as one stop. Spoken: "export preset, group", then "faster,
1 of 3, selected".

Full form: `Choice(_ name: String, options: [String], selected: Value<Int>, shape: Choice.Shape = .row, mixed: Reading<Bool>?
= nil, when: Reading<Bool>? = nil, hints: [String] = [])`.

### Switch

Turns a feature on or off, at once.

```swift
Switch("Word wrap", on: wraps)
```

It shows a track with a square knob, at the start for off and at the end for on, then the name and the word "off" or "on".
Space or a click flips it. The knob can be dragged too: let go past the middle to change it, or press escape to call it off.
Spoken: "word wrap, switch, on".

Full form: `Switch(_ name: String, on: Value<Bool>, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil)`.

### Select

For one of many, where only the selected one needs to be seen.

```swift
Select("Case", options: ["As written", "Lowercase", "Uppercase"], selected: textCase)
```

Closed, it shows its label over it, the selected option and an arrow. A click, space, return or the down arrow opens a menu of
the options, with the selected one ticked. The menu lies over the select where the window has room. In it the arrows move,
typing jumps to a name, return selects, and escape closes and keeps the old option. Spoken: "case, pop-up button, lowercase".

`tried` holds the option the pointer or the arrow keys moved to while the menu is open, so that an app can show what an option
would do before it is chosen. It is nil before the first move and once the menu is closed. Make it a `Value<Int?>(nil, undo: false)`.

Full form: `Select(_ label: String, options: [String], selected: Value<Int>, tried: Value<Int?>? = nil, mixed: Reading<Bool>? =
nil, when: Reading<Bool>? = nil)`.

### Menu

A list of what can be done here, opened by a right click or from a button.

```swift
List(tasks, selected: selected, named: "Tasks") { Text($0, verbatim: true) }
    .menu(Menu(["task.rename", .divider, .submenu("Move", ["task.top", "task.end"]), "task.remove"]))

Button("More", icon: .more, menu: Menu(["task.rename", "task.remove"]))
```

`Menu(_ items: [Menu.Item])` is made from [commands](commands.md). The command gives an item its name, key and tick, and says
whether it can be chosen. A `Menu.Item` is one of:

- `.command("task.rename")`, or only the string `"task.rename"`
- `"preset.*"`, every command whose id begins with "preset." as the menu opens, but those the menu names in full. With
  [`Command.each`](commands.md) a menu so has a line for each row of a list, such as the user's own presets
- `.divider`, a line between two groups
- `.submenu("Move", [items])`, a name that opens a menu of its own

A command the app does not have is left out, and so is a submenu with nothing in it and a divider with nothing on one side.

**Right-click menus.** `.menu(_:)` gives any part a menu. A right click opens it at the pointer. While the keyboard is inside
the part, the command "open the menu for this" opens it too, with the system's context-menu key (⌃↩ unless the user changed
it).

In a list, a tree or a table, a right click first selects the row under the pointer, so the menu's commands act on it. From
the keyboard, the menu is for the selected rows. With none selected, it selects the row the keyboard is on, or is for no row.
Where there is no menu, nothing opens and nothing is selected.

**A menu that depends.** `.menu { Menu([...]) }` asks for the menu each time it opens, for a [part of your own](custom-parts.md)
that holds several kinds of things. With an empty menu none opens there, and the part around it is asked.

**From a command.** `.opensMenu(when:)` opens a menu when a value becomes true, as for a key that opens "add an element":

```swift
let addsElement = Value(false, undo: false)
Button("Add", icon: .add, menu: Menu(["add.text", "add.box"])).opensMenu(when: addsElement)
```

Set the value to true in the command; it goes back to false by itself. On any part, it opens the menu of the first button or
select in it, or the part's own `.menu(_:)`. A part in a folded panel opens it once the panel is open. A button or a
select that is off opens none of its own, and nothing opens behind an open dialog. In a floating panel the menu takes the
keyboard with it. A letter or a digit that starts none of the names closes a button's menu and goes to the part that has the
keyboard.

**In the menu.** The arrows move, right opens a submenu, left closes it, typing jumps, return runs and escape closes. A click
outside closes it too, also one in another window of the app. Spoken: "menu, 5 items", then each item with its state and
place.

A menu is drawn inside its window, on `color.raised` with an outline. It cannot reach past the window's edge: a menu larger
than its window shows a part of itself.

For the menu bar at the top of the screen, see [Commands](commands.md#the-menu-bar).

## Entering

While it has the focus, a text field, text area or colour field uses the system's own text view, with its editing keys,
selection, undo while typing, input methods, dictation and spelling. Without the focus, Mullion draws the field with the same
text, selection and scroll.

### Text field

One line of text.

```swift
TextField("Your name", text: name, placeholder: "As on your badge") {
    $0.contains("/") ? "A name cannot hold a slash. Remove it." : nil
}
TextField("Title", text: title, commit: .whenDone)
```

The label stands over a box as wide as the room it is given. The placeholder shows in the empty box, in `color.muted`.

- `commit`: `.everyKey` writes the text into the value after every key, `.whenDone` on return and on leaving the field.
- `check`: returns what is wrong and how to fix it, or nil. A problem never blocks typing, and the value takes the text all
  the same. The message shows under the field, with a mark and an outline in `color.bad`, once the user stops typing or leaves
  the field. It goes as soon as the text is right.

- `onStep`: for a value written in words, such as `50% - 12px`. The field then works as a [number field](#number-field) does:
  the up and down arrows step the value, and a click selects all of it. The block gets what stands in the field and the steps (1,
  10 with shift, 0.1 with option, less than nought for down), and returns the new text, or nil to leave it.

```swift
TextField("Width", text: width, commit: .whenDone, onStep: { typed, steps in Length(typed)?.moved(by: steps).written })
```

- `.resting { Length($0)?.rounded ?? $0 }`: a shorter text for the field while it is not typed in, such as "28.7 px" for
  "28.667 px". With the keyboard the whole text is there. `check` and `onStep` get the whole text, and the tooltip and a screen
  reader say it.

Tab into the field selects its whole text, so typing replaces it. A click puts the cursor where the pointer is. ⌘A selects all.

- `.onReturn { save() }`: what return does in this field, in place of pressing the main button, as to save under the name typed.
  The text is taken first. While `check` finds a problem, return shows it and the block does not run.

Return takes the text, selects it all and presses the window's main button. Escape puts back the text the field had when it
got the focus, or the text a command or undo gave it since. A second escape goes to the window.

Spoken: "your name, text field", and the text. A problem is read out when it appears.

Full form: `TextField(_ label: String, text: Value<String>, placeholder: String = "", align: Align = .start, commit:
TextField.Commit = .everyKey, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil, check: ((String) -> String?)? = nil,
onStep: ((String, Double) -> String?)? = nil)`.

### Text area

A text field of several lines.

```swift
TextArea("Notes", text: notes, placeholder: "Say what changed", lines: 3...8)
```

The box is as tall as its text, between the least and the most lines of `lines`. Longer text scrolls inside it. Only the lines
that show are laid out, however long the text is.

Return makes a new line. With `.whenDone`, ⌘-return takes the text. Escape puts back the text the area had when it got the
focus.

For a text that is written to be read, take the prose face, have words looked up, and give single paragraphs a look:

```swift
TextArea("Script", text: script, face: .prose, spelling: true) { paragraph in
    paragraph.hasPrefix("#") ? TextArea.Paragraph(bold: true) : TextArea.Paragraph()
}
```

- `spelling: true` puts dots under words the system's spelling checker does not know. It looks them up once the area gets the
  keyboard, and the dots stay when the keyboard leaves. An area that never had the keyboard shows none. Of a text over
  20,000 characters, only the part that shows is looked up, and what is typed.
- `paragraphs` is asked with the text of a paragraph, no more than its first 1,000 characters, and answers a
  `TextArea.Paragraph(rank: Rank = .ink, bold: Bool = false)`. It is asked for every paragraph as the area gets the keyboard,
  and then for the one that is typed in. Keep it cheap, and let the text alone decide: nothing tells the area that a value
  the closure reads has changed.

One known limit: a tooltip that reaches over a text area shows behind it.

Full form: `TextArea(_ label: String, text: Value<String>, placeholder: String = "", lines: ClosedRange<Int> = 3...8, commit:
TextField.Commit = .everyKey, when: Reading<Bool>? = nil, check: ((String) -> String?)? = nil, face: Text.Face = .mono,
spelling: Bool = false, paragraphs: ((String) -> TextArea.Paragraph)? = nil)`.

### Number field

```swift
NumberField("Height", number: height, unit: "pt", unitSpoken: "points", range: 0...400)
NumberField("Scale", number: scale, step: 0.1, digits: 2)
```

The user can set it in three ways:

1. Type a number and press return. Simple sums work: `30+12`, `1920/2`. The unit may be typed along.
2. Press the up or down arrow to change it by one `step`. Shift makes it ten steps, option a tenth of a step.
3. Drag sideways on the field. Shift and option work as above.

An arrow key or a drag starts from what was typed, if that is not taken yet. Escape puts back the old number, while typing and
while dragging.

- `range`: a number outside it is held at the nearest one the range has, on return and on leaving the field, and the field shows
  that one. The return that does so does not press the main button: the user sees the number first, and the next return presses
  it. While it is typed, the message under the field names the range.
- `.onHeld { typed in … }`: runs when a typed number was outside the range and another was taken, as to say so.
- A text that is no number is not taken. The field keeps it and says what it needs. Once it has said so, leaving the field puts
  the old number back. Return then does not press the main button. A click on that button, or its own key, still does, with the
  old number, unless you turn it off with `refused`.
- `refused`: a `Value<Bool>` that the field sets: true while it shows something it does not take as it stands, and for the rest
  of the press, key or command that held a number at the end of the range. What works with the number asks it first, and so
  never uses one the user has not seen: `Command("export", name: "Export") { if !refused.value { export() } }.takingTyped()`.
- `digits`: how many digits show after the decimal sign.
- `align`: `.end` puts the number at the right, before the unit, so that numbers one over the other line up. It stays there while it
  is typed in. A `TextField` has `align:` too, as for a time.
- `unit`: shown as you write it, whatever the theme's case: "dB" stays "dB".
- `unitSpoken`: what a screen reader says for the unit.
- `dragged`: a `Value<Bool>` that the field sets: true from the start of a drag until it ends, also while the pointer rests. An app
  that keeps its own undo ([`Undo.own`](values.md#undo)) makes one step of the numbers it gets meanwhile.
- `.resets { scale.value = 100 }`: what a double click on the field's name does, as to put back the default. Write it before
  `labelled()`. A `TextField` has it too. The name does not show it, so say it in the hint and give a menu or a button as well.

Spoken: "height, 30 points, stepper".

Full form: `NumberField(_ label: String, number: Value<Double>, unit: String = "", unitSpoken: String = "", range:
ClosedRange<Double>? = nil, step: Double = 1, digits: Int = 0, align: Align = .start, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil, refused:
Value<Bool>? = nil, dragged: Value<Bool>? = nil)`.

### Search field

A field that filters what is shown.

```swift
let query = Value("", undo: false)
SearchField("Search commands", text: query, results: found)
```

It has a search icon at its start and, once it holds text, a clear button at its end. The label shows inside the empty field.
What is typed is written into the value after a short pause, or at once on return. Escape clears the field, and a second
escape leaves it.

`short: true` is for a panel's title bar: the field is its search icon alone while it is empty and has no keyboard. A press or
the tab key opens it, and so does `takesKeyboard(when:)` from a find command. Open, it takes the free room of the bar and makes
no panel wider. Where less than half of the room it asks for is free, it lies over the title or the tabs until it shuts:

```swift
Panel("media") {
    Files()
} actions: {
    SearchField("Search media", text: query, short: true).takesKeyboard(when: finds)
}
```

`results` is how many things were found, which a screen reader hears when it changes. Spoken: "search commands, search field".

Full form: `SearchField(_ label: String, text: Value<String>, results: Reading<Int>? = nil, short: Bool = false, when: Reading<Bool>? =
nil)`.

### Key field

Records a shortcut. The [shortcuts editor](commands.md#the-shortcuts-editor) is built on it.

```swift
let split = Value<Key?>(.command("k"))
KeyField("Shortcut for split clip", key: split) { key in
    key == .command("q") ? "macOS keeps ⌘Q for itself. Choose another key." : nil
}.labelled()
```

The field shows its key. Return, space or a click starts recording ("press the new keys"). The next key, with whatever is
held, is the new shortcut. Escape, a second click or leaving the field calls the recording off. Delete removes the shortcut
(`nil`). Tab is never taken.

- `check`: the app's own reason why a key cannot be the shortcut and what to do, or nil. A refused key is not taken. The
  reason shows under the field, and the field goes on recording.
- `clash`: the name of the command that has this key now, or nil. The field then shows whose it is. Return takes the key over,
  escape keeps the old one. Taking the key from the other command is your app's work.

[Keys the system keeps](commands.md#keys-the-system-keeps), such as ⌘⇥, are refused whatever `check` says: "macOS keeps ⌘⇥ for
itself. Choose another key."

Spoken: "shortcut for split clip, command K, button".

Full form: `KeyField(_ name: String, key: Value<Key?>, when: Reading<Bool>? = nil, check: ((Key) -> String?)? = nil, clash:
((Key) -> String?)? = nil)`.

### Colour field

```swift
let fill = Value(ColorField.Pick.token(.accent))
ColorField("Fill", color: fill)
ColorField("Clip", color: clip, tokens: [Token<Color>("app.clip.voice"), .accent])
```

It shows a square of the colour and its value as text. The user can set it in three ways:

1. Type a value: `#c6ff00`, the short `#cf0`, `198, 255, 0`, or the name of a colour of the theme.
2. Open the menu with the arrow at the field's end or the down arrow key, and choose a colour of the theme. The field then
   follows the theme.
3. Choose the menu's last row, which opens the system's colour picker. All the app's windows share one picker.

`tokens` are the colours the menu offers. Nil offers every colour of the kit.

The value is a `ColorField.Pick`:

- `.fixed(Color)` is a colour of its own.
- `.token(Token<Color>)` is a colour of the theme, by its name.
- `color(in: Theme) -> Color` gives the colour to draw with in that theme.

Spoken: "fill, colour, accent" or "fill, colour, red 198, green 255, blue 0".

Full form: `ColorField(_ label: String, color: Value<ColorField.Pick>, tokens: [Token<Color>]? = nil, mixed: Reading<Bool>? =
nil, when: Reading<Bool>? = nil, refused: Value<Bool>? = nil)`. `refused` is that of a [number field](#number-field).

## Ranges

### Slider

For a value where feel matters more than the exact number.

```swift
Slider("Opacity", number: opacity, range: 0...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }.labelled()
Slider("Zoom", number: zoom, range: 0.25...4, step: 0.25, marks: [1, 2], default: 1)
```

It is a line with a knob, as wide as the room it is given. Drag the knob, or click the line to move it there. Left and right
change the number by a step, or by ten with shift. Home and end jump to the ends. Escape while you drag puts back the number from
before.

- `step`: what an arrow key changes and what a drag lands on. A hundredth of the range when nil.
- `marks`: numbers ticked under the line. The knob snaps to one when the pointer is near it.
- `default`: what a double click puts back. The number it started with when nil.
- `dragged`: a `Value<Bool>` that the slider sets: true from the start of a drag until it ends, also while the pointer rests. An app
  that keeps its own undo ([`Undo.own`](values.md#undo)) makes one step of the numbers it gets meanwhile.
- `shows`: the number as it is written at the end and spoken. When nil, a percentage of the range, spoken only.

Spoken: "opacity, 60 percent, slider".

**The written number.** A click on it lets the user type one, as it is shown: 75 for "75%". Up and down step it there, by ten
steps with shift. Leaving it with nothing typed sets nothing. This works for a number written evenly along the range. For decibels
over a gain, put a number field beside the slider instead.

The number is never cut. Its room fits the numbers at both ends of the range and the number now, as `shows` writes them. A
wider one, such as "62.5" in a slider of 0 to 100, makes the room grow, and the room does not shrink again.

Full form: `Slider(_ name: String, number: Value<Double>, range: ClosedRange<Double> = 0...1, step: Double? = nil, marks:
[Double] = [], default: Double? = nil, mixed: Reading<Bool>? = nil, when: Reading<Bool>? = nil, dragged: Value<Bool>? = nil,
shows: ((Double) -> String)? = nil)`.

### Progress

For work that takes longer than a moment, shown where it was started.

```swift
let done = Value<Double?>(nil)          // nil: how much is left is not known yet
Progress(done: done, note: status)
Progress(done: Value(1), note: Value("Exported to the Renders folder"))
Progress(done: done, failed: problem)   // problem: Value<String?>
```

- `done`: from 0 to 1 shows a bar and a percentage. At 1 it reads "finished". Nil shows a moving block beside the word
  "working"; with reduce motion on, the block stands still.
- `note`: what is happening and how long is left, shown under the bar and spoken as its name.
- `paused`: true while the work rests. The bar stands still and reads "paused".
- `failed`: while it holds a message, an inline message of the kind problem takes the bar's place.

A screen reader hears the note and the percentage at every quarter of the way and when the state changes. It hears a failure
at once. The bar is drawn a few times a second at most, however often `done` is set.

Full form: `Progress(done: Reading<Double?>, note: Reading<String>? = nil, paused: Reading<Bool>? = nil, failed:
Reading<String?>? = nil)`.

### Meter

For a level that changes all the time, such as loudness.

```swift
Meter("Level", level: loudness, range: -60...0, warnFrom: -12, badFrom: -3) {
    "\(Int($0.rounded())) dB"
} speaks: {
    "\($0 < 0 ? "minus " : "")\(Int(abs($0).rounded())) decibels"
}.labelled()
```

Twelve segments light up to the level in `color.accent`, from `warnFrom` on in `color.warn` and from `badFrom` on in
`color.bad`. Those are also the last segments, so the level can be read without colour.

- `shows`: the number written beside the segments.
- `speaks`: what a screen reader says where that differs, such as "minus 6 decibels" for "-6 dB".

A screen reader hears the level when it asks, not on every change.

Full form: `Meter(_ name: String, level: Reading<Double>, range: ClosedRange<Double> = 0...1, warnFrom: Double? = nil,
badFrom: Double? = nil, shows: ((Double) -> String)? = nil, speaks: ((Double) -> String)? = nil)`.

## What controls cost

Each control is one node, and a change redraws that control and nothing else. The fields of a window share one system text
view, lent to the field with the focus and kept once a field was typed in. Its text areas share another. The items of a select
or a menu exist only while it is open. [Resources](resources.md) has the numbers.

## A whole program

Press "Export": the button becomes "stop" in the same spot, and the progress bar says "working". A press of "stop", or escape
while it has the focus, ends the run.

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
