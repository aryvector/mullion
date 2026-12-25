# Resources

What you will have at the end: a view of what each part costs, the rules the kit keeps so that an app stays cheap
on a small Mac, and the few things an app does to keep within them.

Performance is the first requirement of Mullion, and the look the second. Each public type says what it costs in a
`Cost:` line of its documentation; this page gathers them, with the rules and the budgets behind them.

## A complete app that stays cheap

```swift
import Mullion

@main
struct Cheap: App {
    let numbers = ListValue(Array(1...100_000))
    let picked = Value<Int?>(nil)
    let folded = Value(true, undo: false)

    var window: Window {
        Window("cheap", width: 420, height: 480) {
            List(numbers, selected: picked, named: "Numbers") { Text("row \($0)", verbatim: true) }
            Panel("details", folded: folded) {
                Text(picked.map { $0.map { "row \($0 + 1)" } ?? "nothing picked" })
            }
        }
    }
}
```

The list holds 100,000 rows and builds only the rows in view. The panel starts folded, so its parts are not built
until it is opened. Nothing is drawn while nothing changes: the idle window uses next to no processor time.

## The rules

These hold for every part, and the kit's tests hold them:

- **Idle costs nothing.** With no input and no value changing, a window draws nothing and runs no timer. The one
  exception is the text cursor's blink, which stops when the window is not active or motion is reduced.
- **Cost follows what is visible, not what exists.** A list, a tree or a table of 100,000 rows makes only the rows
  in view, and a few above and below. Scrolling reuses them.
- **One redraw per frame at most**, and only of the areas that changed. Ten values set in one go are one redraw.
- **The main thread never waits.** No file is read, no picture decoded and no font loaded on it after the start.
- **Pictures are decoded at the size they are shown**, off the main thread, into a cache of at most 32 MB.
- **Every cache has a limit** and gives memory back when the system reports pressure.
- **Text is laid out once** and kept until its text, face or width changes.
- **Motion stops when hidden.** A window that is covered, minimised or on another desktop animates nothing.
- **A part is made when it is first shown.** A workspace that was never opened, a folded or hidden panel and a
  panel behind another tab cost nothing beyond their title.
- **No leaks.** A part that leaves the tree is let go of with its watchers.
- **A window is drawn in small layers**, 256 by 128 points, made only where something is drawn; a change draws the
  layers under it and no other. Each layer holds 4 bytes a pixel.

## What an app does

- Keep values as stored properties, and show each value only where it is needed: a part redraws when a value it
  shows changes.
- Show many things in a `List`, `Tree` or `Table`, not in a `Scroll` of thousands of parts.
- Give a custom part's `follows` an `area` where only part of it changes, and draw only what touches
  `painter.area`. Put what moves every frame (a playhead) in a `Mover`.
- Read files away from the main thread, then set the value on it. A `Picture(file:)` does this by itself.
- Put what is seldom used in a panel that starts folded, or in another workspace.

## The budgets

Measured on one Mac, each the median of ten runs or more, mostly in a debug build. A frame is 8.3 ms.

| What | Measured | Budget |
|---|---|---|
| Memory of an app with one empty window | 19.0 MB; 18.4 MB in a drawn frame | 24 MB |
| Start to first frame of the small window | 114 ms; 117.7 ms in a drawn frame | 200 ms |
| Processor time of an idle window over 60 seconds | 2.8 ms | 30 ms, no frame drawn |
| Memory per control, over 1,000 simple controls | 4.6 KB | 16 KB |
| Create and first draw 1,000 controls | 19 ms | 100 ms |
| Draw one changed control | 0.02 ms | 1 ms |
| Theme switch on a window of 1,000 controls | 7.9 ms | 8.3 ms |
| Memory while something changes every frame, above the window at rest | 1.3 MB | 8 MB |
| A key press in a text field to its letter on screen | 1.0 ms | one frame |
| One frame of scrolling 100,000 rows: list, tree, table | 0.56, 0.82, 1.10 ms | 2 ms |
| One frame of scrolling 100,000 names that are cut; of a new width (optimised) | 0.81 ms; 2.2 ms | 2 ms; 4 ms |
| One frame of a custom part of 2,000 items that changes under the pointer (optimised) | 0.27 ms | 4 ms |
| One row put into the middle of 100,000 rows | 0.6 to 1.1 ms | 2 ms |
| Memory of a list or table of 100,000 rows against 100 | nothing that can be read | within 1 MB |
| Memory of a tree of 100,000 rows that all show, or a sorted table, against 100 | 1.0 and 1.5 MB | within 2 MB |
| Sorting a table of 100,000 rows | 21.0 ms optimised, 48.7 ms debug | 50 ms optimised |
| A row moved, or an arrow key, in 100,000 rows (optimised) | 0.2 to 1.2 ms | 4 ms |
| Typing to jump in 100,000 rows, to the row on screen (optimised) | 10 to 23 ms | 50 ms |
| Command search opened, with 2,000 commands | 9.6 ms | 50 ms |
| A workspace of 400 controls switched to | 7.3 ms | one frame |
| One frame of a scrolled area of 1,000 controls, 440 in view | 1.59 ms | 2 ms |
| One block of 1920 by 1080 pixels drawn | 0.38 ms | 4 ms |

The largest control by memory is the key field (10.2 KB each, over a thousand), the smallest the icon (0.6 KB). The
budgets were read in an optimised build too, each inside its limit (`SPEC.md`, section 15).

## What each part costs

| Part | Cost |
|---|---|
| `App` | One empty window inside 24 MB, the first frame inside 200 ms, next to no processor time while nothing changes. |
| `Window` | One surface, and a small layer for each area something draws on. |
| `Column`, `Row`, `Grid`, `Stack` | One node. A layout measures each part once and places it once. |
| `Split`, `Area` | One node for each area and each line. A folded area holds no parts. |
| `Scroll` | One node and its content. A scroll places the content again and measures none; its content is drawn in strips of 128 points as they come into view. Under a menu, a dialog or a tooltip, inside another scroll, and around a list, a tree, a table or a hosted view, the area is drawn whole at each scroll. An area whose content fits its view, or that is shorter than one strip, has no strips: the window draws it. A hidden window draws no strip. When the system says memory is short, strips that are covered are given back. |
| `Spacer`, `Rule` | One node; a rule is one filled box. |
| `Value`, `Reading` | One small object, and one entry for each part that shows it. |
| `ListValue` | The rows, and one entry for each part that shows it; a change tells each watcher only the rows it touched. |
| `Undo` | For each step, the values a command changed, before and after; 200 steps a window by default. |
| `Text` | One node; its lines laid out once and kept. A text that keeps its width is drawn again alone. |
| `Heading` | One node and two laid-out lines. |
| `KeyChip` | One text. |
| `Icon` | One node; a few lines stroked when drawn, nothing kept. |
| `Picture` | The decoded pixels at the shown size, in the shared cache. |
| `Button`, `ToggleButton`, `Link`, `TickBox`, `Switch`, `Choice`, `Slider`, `KeyField` | One node; a change draws it again and nothing else. |
| `Select`, `Menu` | One node; the menu exists only while it is open. |
| `TextField`, `NumberField`, `SearchField`, `ColorField` | One node. The fields of a window share one system text view, lent to the field with the focus and kept once a field was typed in; its text and steps of undo are emptied when the typing ends. |
| `TextArea` | One node. A text area without the keyboard is drawn by the kit from its text; the window lends one system text view to the area with the keyboard and takes it back, with the area's text, selection, scroll and steps of undo, when the keyboard leaves. Only the lines in view are laid out. A thousand text areas: about 6.2 KB each against 16 KB, and 47 ms to create and first draw against 100 ms (debug build). |
| `Progress` | One node, drawn a few times a second at most; its moving block moves only while the window shows. |
| `Meter` | One node; an update draws its own small area, once a frame at most, never while the window is hidden. |
| `List`, `Tree`, `Table` | Nodes for the rows in view and two more at each end. A tree keeps its thing and 2 bytes for each row that could be scrolled to; a sorted table two numbers a row. Rows that leave the view wait, emptied, for the rows that come in, no more than showed; when the system says memory is short, they are given back. |
| `Panel` | One node for its title bar and its parts; folded or hidden, only the title bar. |
| `Tabs` | The parts of the panel in front, and a name for each of the others. |
| `Workspaces`, `Workspace` | The panels of the workspace that shows; nothing before it shows. |
| `ToolStrip` | One node for the whole strip. |
| `Hint` | One node, drawn again when what it says changes. |
| `Message`, `EmptyState` | One node, its lines and its next step. A message whose text is empty costs nothing. |
| `Dialog` | One node while it is not shown. |
| `Command`, `SearchRow`, `ShortcutSet` | A few words. A key press finds its command in a table by key. |
| `ShortcutsEditor` | One table that holds only the rows in view, and eight controls. |
| `ThemePicker` | A row for each theme and four controls. |
| `CustomPart` | One node. A followed value's change draws the area the part names, once a frame at most. |
| `Mover` | One layer the size of its box; moving it draws nothing. |
| `Hosted` | One node and the view; Mullion draws nothing in its box. |
| `Block` | The marks of one drawing, a few hundred bytes a part; `draw` keeps nothing between calls. |
| `TokenSet`, `Theme`, `Token` | About 60 values a theme; reading a token is one lookup by name for an app's own name, none for the kit's. |

Every file reader treats its input as hostile: a tokens or theme file and the settings file are read up to 1 MB and
no further, and a picture file is refused before decoding when it claims more than 256 million pixels.

Mullion uses no network: no update check, no analytics, nothing loaded from outside the app. A font family that a
theme names and this Mac does not have is not fetched: the text is drawn in another.
