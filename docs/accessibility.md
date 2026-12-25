# Accessibility and right-to-left

What you will have at the end: a window that a screen reader user and a keyboard user can work in full, with the
few names the app must give, and a clear view of what the kit does by itself, including in a right-to-left
language.

Accessibility is inside each control. An app gets it without asking. What the app gives is names: for what the kit
cannot name itself.

## A complete window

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

Every part here says its name to a screen reader: the button by its name (the icon beside it is not spoken twice),
the lone icon by its `name`, the slider, the meter, the choice and the key field by their names, drawn once by
`labelled()` and spoken once, and the list as "sections, list, 3 items".

## What the kit does by itself

| Area | What every part does |
|---|---|
| Screen reader | Gives a role, a name and a value. Changes of value are announced: of a slider, a tick box, a switch, a choice, a select, a toggle button, a colour field and the front tab, of a collection's selection, and of a tree row's fold; a field that is typed in is told by the system's text view. The status line, a `Text` in it that follows a value, and inline messages are announced without moving the focus. Headings can be jumped between. |
| Keyboard | Tab and shift-tab move between controls in reading order. Arrow keys move inside one (a list, a choice, a menu). Space or return acts. Escape cancels or closes. ⌃⇥ moves between panels. Every command has a place in the menu bar and in command search. |
| Focus | Always visible: a ring of `line.focus` in `color.focus`, outside the control's edge (just inside where it lies at the window's edge). A window starts with the keyboard at no part; the first tab goes to its first control. |
| Pointer | The area that takes a click is at least `size.target` on each side, also where the drawn mark is smaller. |
| Contrast | From the theme's floors (`docs/tokens-and-themes.md`). Two themes of more contrast ship, and the system's "increase contrast" setting is followed. |
| Colour | Never the only sign: on has a tick or a word, a problem has a word and a mark, a selected row changes weight. |
| Motion | With the system's "reduce motion" on, nothing slides, fades or blinks; states change at once; the text cursor stands still. |
| Text size | Four steps in the theme picker. Layout holds: nothing is clipped. |
| Drag | Never the only way. Moving rows has "move up" and "move down"; moving a panel has "move to" in its menu; a split's line takes the arrow keys. |
| Dialog | While one is open its window takes no input and is not offered to a screen reader; the keyboard goes back where it was when it closes. |

Text is given to a screen reader as written, never as shown in the theme's case. A text that is cut is spoken
whole. A picture without a name and an icon beside its name are decoration, and are skipped.

## What an app must give

- **A name for what stands alone.** An `Icon` that stands without a text beside it: `Icon(.lock, name: "Locked")`.
  A `Picture` that is more than decoration: `name:`. A `Hosted` view: its first argument. A button with only an
  icon still has its name: write the name, `Button("Close", style: .bare, icon: .close)`.
- **A name for a collection.** `named:` on a list, a tree or a table.
- **The name of a slider, a meter, a choice or a key field.** These say their name but do not draw it. Use
  `labelled()` (the name before the control) or `labelled(above: true)` (over it): the name is drawn as a text that
  is not spoken, so it is heard once. Do not put a `Text` of the same name beside them as well: it would be heard
  twice.
- **Units in words.** `unitSpoken:` on a number field ("points" for "pt"); `speaks:` on a meter ("minus 6 decibels"
  for "-6 dB"); `shows:` on a slider is spoken as written.
- **Hints.** `.hint("…")` on what is not obvious; a command's `hint`. A screen reader hears the hint as part of the
  control's description.
- **The fifth answer of a custom part.** `reader(in:_:)` is required: its role, name and value, and an item for each
  thing inside it that the user can reach, with `press` or `adjust` so it can be changed without a pointer
  (`docs/custom-parts.md`). A custom part whose reader lists items is a stop of the tab key (`takesKeys` is true
  for it unless the part says otherwise). Mark the item the keyboard is on with `focused: true`: the screen reader
  is told, and the focus ring goes round its box.
- **Mistakes.** `App.mistake(_:)` is told, in a release build, of a mistake in app code that the kit carried on
  from, such as a token no file gives or a command id given twice. Each message is told once. A debug build stops
  on it instead. Keep or show what it is told (`docs/starting.md`, "Mistakes").

## Right-to-left

In a right-to-left language the app's windows are mirrored with no change to app code, since layout is written in
reading order (`.start` and `.end`, `Axis.across`):

- Every part that lays others out is mirrored: rows, grids, splits, panels, the title bar and the status line.
- A control is turned round inside its own box: what it draws, where it is pressed, its focus ring, its tooltip's
  place and its place as a screen reader is told it, and its left and right keys (left moves on). A box, a line and
  a path are turned about the middle of the part; a text, an icon and a picture keep their shape and stand at the
  mirrored place. So it is for every control, a text, the progress bar, the meter and the hint line.
- Wrapped lines start at the right.
- A menu reads from the right and opens its submenu to the left, and left opens it. Command search, tooltips and
  inline messages read from the right too.
- The fold arrow of a folded panel or tree row points along the reading direction, to the left; an open one points
  down.
- A wide table starts with its first column at its right edge, and its sideways scroll goes on to the left.
- A block (`Block`) reads in the app's direction, as its windows do.

**Not turned:**

- A shortcut: it is the key on the keyboard. ← given to a command is shown as ← and runs it from ←, in the shortcuts
  editor, in a set and in the menu bar.
- The text fields (text field, text area, number field, search field, colour field): they keep their label, icon
  and buttons where a left-to-right window has them.
- An `Icon` that points a way. The fold arrows above are Mullion's own, not the `Icon` part.
- A part the app draws itself: it draws as in a left-to-right window. `painter.isRightToLeft` tells it the
  direction, so it can draw from the right itself (`docs/custom-parts.md`).
- Text made only of signs or digits ("×1", "↑⌘⌥") is ordered by the system's handling of mixed directions.

The tests hold a slider, a tick box, a progress bar, a meter, the hint line, a wrapped text, a heading, a message,
a menu, a tree, a table, a picture that failed, a tooltip, command search, a folded panel's arrow and the places a
screen reader is told; the other controls follow the same code but were not looked at one by one.

## Types on this page

`labelled(above:)` on `Slider`, `Meter`, `Choice` and `KeyField`; `App.mistake(_:)`; `ReaderItem`
(`docs/custom-parts.md`).

Cost: a screen reader's tree of a custom part is made when it asks, and nothing is kept. A label drawn by
`labelled()` is one text.
