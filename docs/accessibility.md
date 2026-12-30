# Accessibility and right-to-left

Mullion's parts work with a screen reader, with the keyboard alone and in right-to-left languages. You give names to
the things Mullion cannot name itself.

```swift
Icon(.lock, name: "Locked")
Choice("Preset", options: ["Faster", "Smaller"], selected: preset).labelled()
List(rows, selected: row, named: "Sections") { Text($0, verbatim: true) }
```

## What you must give

**A name for what stands alone.**

- An `Icon` without a text beside it: `Icon(.lock, name: "Locked")`.
- A `Picture` that is more than decoration: `name:`.
- A `Hosted` view: its first argument.
- A list, a tree or a table: `named:`.
- A button that shows only an icon: its name, as in `Button("Close", style: .bare, icon: .close)`.

**A label for a slider, a meter, a choice or a key field.** These say their name but do not draw it. `labelled()`
draws the name before the control, and `labelled(above: true)` draws it above. On a field or a select, which draw their
label over the box, it moves the label before the box. Where the row has its name already, `unlabelled()` leaves the
label of such a field or select out, and it is still spoken. The drawn name is not spoken, so a
screen reader says it once. If you put a `Text` of the same name beside the control, it is heard twice.

**Units in words.** Give a number field `unitSpoken:` ("points" for "pt") and a meter `speaks:` ("minus 6 decibels"
for "-6 dB"). A slider's `shows:` is spoken as written.

**Hints.** Put `.hint("…")` on what is not obvious, and give a command a `hint`. A screen reader says it as part of
the control's description.

**A reader for a custom part.** `reader(in:_:)` is required. It gives the part's role, name and value, and an item for
each thing inside that the user can reach. `press` or `adjust` on an item lets it be changed without a pointer.

A part whose reader lists items is a stop of the tab key: its `takesKeys` is true unless you say otherwise. Mark the
item the keyboard is on with `focused: true`. The screen reader is told, and the focus ring goes round that item. See
[Your own part](custom-parts.md).

**A place for mistakes.** In a release build, `App.mistake(_:)` is told of mistakes in app code that Mullion carried on
from, such as a token no file gives or a command id given twice. It is told each message once. Keep or show them. A
debug build stops at the mistake instead. See [Mistakes](starting.md#mistakes).

## What every part does

| Area | What you get |
|---|---|
| Screen reader | Every part gives a role, a name and a value. Headings can be jumped between, and in a custom part things of one kind, as the markers of a timeline (`ReaderItem(kind:)`). |
| Keyboard | Tab and shift-tab move between controls in reading order. Arrow keys move inside one, such as a list, a choice or a menu. Space or return acts. Escape cancels or closes. ⌃⇥ moves between panels. Every command is in the menu bar and in command search. |
| Focus | Always visible: a ring of `line.focus` in `color.focus`, outside the control's edge, or just inside it at the window's edge. A list, a table and a tree have the filled selected row in place of the ring while one shows, and both with "more contrast". A window opens with no part focused, and the first tab goes to its first control. |
| Pointer | The area that takes a click is at least `size.target` on each side, even where the drawn mark is smaller. |
| Contrast | The theme's [contrast floors](tokens-and-themes.md#contrast-floors) apply. Mullion comes with two themes of more contrast and follows the system's "increase contrast" setting. |
| Colour | Never the only sign. On has a tick or a word, a problem has a word and a mark, and a selected row changes weight. |
| Motion | With the system's "reduce motion" on, nothing slides, fades or blinks. States change at once, and the text cursor stands still. |
| Text size | The theme picker has four steps. The layout holds, and nothing is clipped. |
| Drag | Never the only way. Rows have "move up" and "move down", a panel has "move to" in its menu, and a split's line takes the arrow keys. |
| Dialog | While one is open, its window takes no input and is hidden from a screen reader. When it closes, the keyboard goes back where it was. |

A screen reader gets text as written, in full, even where the window shows it in lowercase or cut. It skips a picture
without a name, and an icon beside its name.

### Changes that are announced

- The value of a slider, a tick box, a switch, a choice, a select, a toggle button or a colour field.
- The front tab, the selection of a collection, and the folding of a tree row.
- The status line, a `Text` in it that follows a value, and inline messages. The focus does not move.

For a field that is typed in, the system's text view announces the changes.

## Right-to-left

In a right-to-left language Mullion mirrors your windows with no change to your code, because you write layout in
reading order (`.start` and `.end`, `Axis.across`). To see it without another language, start the app with
`-AppleTextDirection YES -NSForceRightToLeftWritingDirection YES`.

- **Layout.** Rows, grids, splits, panels, the title bar and the status line are mirrored. A `Block` reads in the
  app's direction, as its windows do.
- **Controls.** Each control is mirrored inside its own box: what it draws, where it is pressed, its focus ring, its
  tooltip's place and the place a screen reader is told. Its left and right keys swap, so left moves on. Texts, the
  progress bar, the meter and the hint line are mirrored too.
- **Shapes.** Boxes, lines and paths are turned about the middle of the part. A text, an icon or a picture keeps its
  shape and stands at the mirrored place.
- **Text.** Wrapped lines start at the right.
- **Menus.** A menu reads from the right. Its submenu opens to the left, with the left key. Command search, tooltips
  and inline messages read from the right too.
- **Fold arrows.** The arrow of a folded panel or tree row points left. An open one points down.
- **Tables.** A wide table starts with its first column at the right edge and scrolls on to the left.

### What is not mirrored

- **Shortcuts.** A shortcut is the key on the keyboard. If you give a command ←, it is shown as ← and runs from ←, in
  the shortcuts editor, in a set and in the menu bar.
- **Fields you type in.** The text field, text area, number field, search field and colour field keep their label,
  icon and buttons where a left-to-right window has them.
- **An `Icon` that points a way.** Mullion's own fold arrows are not made with the `Icon` part.
- **A part you draw yourself.** It draws as in a left-to-right window. Ask `painter.isRightToLeft` for the direction,
  and draw from the right yourself. See [Your own part](custom-parts.md).
- **Text of only signs or digits**, such as "×1" or "↑⌘⌥". The system's handling of mixed directions orders it.

Mirroring is tested on the slider, tick box, progress bar, meter, hint line, wrapped text, heading, message, menu,
tree, table, failed picture, tooltip, command search, a folded panel's arrow and the places a screen reader is told.
Other controls use the same code but have not been checked one by one.

## A whole program

```swift
import Mullion

@main
struct Reachable: App {
    let level = Value(-12.0)
    let zoom = Value(1.0)
    let shortcut = Value<Key?>(.command("k"))
    let preset = Value(0)
    let rows = ListValue(["intro", "middle", "end"])
    let row = Value<Int?>(nil)
    let problems = ListValue<String>([], undo: false)

    func mistake(_ message: String) { problems.append(message) }

    var window: Window {
        Window("reachable", width: 520) {
            Heading("named parts")
            Row {
                Button("Close", style: .bare, icon: .close) {}
                Icon(.lock, name: "Locked")
            }
            Slider("Zoom", number: zoom, range: 0.25...4, step: 0.25) { "\($0)×" }.labelled()
            Meter("Level", level: level, range: -60...0, warnFrom: -12, badFrom: -3) { "\(Int($0)) dB" } speaks: {
                "\(Int(abs($0))) decibels below full"
            }.labelled()
            Choice("Preset", options: ["Faster", "Smaller"], selected: preset).labelled()
            KeyField("Shortcut for split", key: shortcut).labelled()
            List(rows, selected: row, named: "Sections") { Text($0, verbatim: true) }
        }
    }
}
```

A screen reader says the name of every part here once. The icon in the "Close" button is not spoken. The list says
"sections, list, 3 items".

## Types on this page

`labelled(above:)` on `Slider`, `Meter`, `Choice`, `KeyField`, the fields and `Select`; `App.mistake(_:)`; `ReaderItem`, described in
[Your own part](custom-parts.md#readeritem).

## Cost

Mullion builds a custom part's screen reader tree when a screen reader asks for it, and keeps nothing. A label drawn by
`labelled()` is one text.
