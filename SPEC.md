# Mullion: the spec

Spec version 1.0, draft, 2026-12-22. The Mac library is built from it (section 19). Where the Mac library
adds to a line of this file or falls short of it, or a thing was not tried, the section says so in a
paragraph or a line that starts "As built".

Mullion is a library for writing desktop apps in one look, the way tkinter is a library for writing windows in Python.
You describe a window in a few lines. Mullion draws it, themes it, makes it work from the keyboard and with a screen
reader, and keeps it cheap to run. Performance comes first, look second.

This file says how Mullion behaves, in words that hold on any system. The Mac library is built from it (section 19).
A Windows library is to be built from it later (section 20), without reading the Mac code.

| File | What it holds |
|---|---|
| `SPEC.md` | This file: the ideas, the rules, the two samples. |
| `CONTROLS.md` | Every control: picture, properties, states, keys, what the screen reader says. |
| `tokens.json` | Every colour, size, space and time. The only place a design value lives. |
| `fonts/` | JetBrains Mono and its OFL licence file (section 10). |
| `public-api.txt` | Every public item of the Mac library, written from its compiled interface (section 17), but for what the compiler adds for a conformance, such as `allCases`. |
| `docs/` | The pages that teach the Mac library, from the first window to the test driver. |

**About the pictures.** Every picture in these files is drawn by the Mac library itself, offscreen through the test
driver (section 23): the small window of section 1 in `docs/`, the others the reference pictures of the tests in
`Tests/MullionTests/Pictures/`. Most show pages of the demo app, so their texts are the demo's.

**About the code.** The samples in this file show the shape of the Swift. The sample apps in `Samples/` are the
versions that a test builds against the library on every change (section 18).

```mermaid
flowchart LR
    A[your app<br>parts, values, commands] --> M[Mullion]
    T[tokens.json<br>+ a theme] --> M
    M --> W[a window on screen]
    M --> V[a frame of video<br>blocks, section 12]
```

## 1. A small window

<img src="docs/hello-dark.png" width="360" alt="A small dark window titled hello, with a heading say hello, a text field labelled your name that holds the word world, a lime button labelled greet with the return sign, and a status line that says hello, world."> <img src="docs/hello-light.png" width="360" alt="The same window in the light theme.">

```swift
import Mullion

@main
struct Hello: App {
    let name = Value("")
    let line = Value("type a name, then press return")

    var window: Window {
        Window("hello", width: 360) {
            Heading("say hello")
            TextField("your name", text: name)
            Button("greet", style: .main, key: .return) {
                line.value = "hello, \(name.value)"
            }
        } status: {
            Text(line, verbatim: true)
        }
    }
}
```

The program has no other code.

| Line | What it does |
|---|---|
| `struct Hello: App` | The app. Mullion starts it, builds the menu bar, and quits when the last window closes. |
| `Value("")` | A box that holds one piece of state. Whatever shows a value redraws when it changes. Nothing else redraws. |
| `Window("hello", width: 360)` | A window with its title bar, in the current theme. The height fits the content. |
| `Heading("say hello")` | A section heading. The `//` in front comes from the theme, not from your text. |
| `TextField("your name", text: name)` | A labelled field. Typing writes into `name`. |
| `Button("greet", style: .main, key: .return) { … }` | The window's main button. A click or the return key runs the block. |
| `status: { Text(line, verbatim: true) }` | The status line at the bottom. It shows `line` and follows it. |

**What the library adds, with no code from you**

- Dark and light, switched while the app runs, plus a high-contrast pair.
- Keyboard use: tab moves between the field and the button, and focus is always visible. Return in the field takes
  the typed text, then presses the main button.
- Screen reader: the field is announced as "your name, text field", the button as "greet, button".
- The window remembers its place and size, and can be resized.
- Lowercase text, sharp corners and spacing, all from `tokens.json`.
- No work while idle. A window nobody touches uses next to no processor time.

**The same window, without Swift.** Every Mullion library builds this tree, whatever its language:

```
app "hello"
└─ window "hello"  width 360
   ├─ title bar                    always there
   ├─ column                       a window stacks its content
   │  ├─ heading "say hello"
   │  ├─ text field "your name"    reads and writes the value "name"
   │  └─ button "greet"            main, key return, sets the value "line"
   └─ status line
      └─ text                      shows the value "line"
```

## 2. A slightly bigger one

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
        Window("tasks", width: 420) {
            Panel("tasks", count: tasks.count) {
                List(tasks, selected: selected, named: "Tasks") { task in Text(task) }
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

What is new here:

- **A command is written once and used everywhere.** `task.remove` gives the button its name and key, a line in the
  menu bar, an entry in command search, a row in the shortcuts editor, and the hint in the status line.
- **`when:`** turns the command off while nothing is selected. The button greys out by itself.
- **`style: .main`** makes "add task" the window's main button, the one action it is for: return in "new task"
  presses it.
- **Undo is built in.** The values a command changes are remembered, and ⌘Z puts them back. What a command does
  outside values, such as writing a file, is not put back: section 6.
- **`Panel`** has a fold arrow at the start of its title. Folded or open, the arrow is in the same spot.
- **`Hint()`** shows what the control under the pointer, or the one with focus, will do.

## 3. Five ideas

Everything else in this spec is built from these.

| Idea | What it is | tkinter's word for it |
|---|---|---|
| **Part** | Anything on screen: a window, a row, a button. Parts form a tree. | widget |
| **Value** | A box holding one piece of state. Parts watch it. | `StringVar`, `IntVar` |
| **Command** | A named action with a key, a hint and an on/off state. | `command=` |
| **Token** | A named design value, such as `color.accent` or `space.4`. A theme is a set of them. | options and styles |
| **Surface** | Where parts are drawn: a window on screen, or a frame of video. | the canvas |

Two rules follow from them:

1. **Parts hold no look.** A part never names a colour or a size. It names a token, and the theme decides.
2. **Parts hold no hidden state.** What a part shows comes from values. Change the value and the part follows.

## 4. App and windows

**App.** One per program. It owns the commands, the theme, the menu bar and the windows.

| Property | Meaning | Default |
|---|---|---|
| `window` | The first window. | required |
| `commands` | The app's commands (section 7). | none |
| `tokens` | The tokens and themes the app can wear: Mullion's own, or those with the app's own files laid over them (section 9). | Mullion's own |
| `words` | Where the app's table of texts is (section 10). | the app's own bundle |
| `theme` | The theme by name, or "follow the system's dark or light setting" with a day theme and a night theme. | follow the system, with `light` by day and `dark` by night |
| `settings` | Whether the app keeps settings between runs: the theme, the text size, and where each window was. They are one readable text file in the user's app folder. | on |
| `undo` | `.builtIn` (section 6) or `.own`, for an app that keeps its own history. | `.builtIn` |

The app starts with no window flash: the first frame is drawn before the window is shown. It quits when the last
window closes, unless the app says otherwise.

**The settings file** is `settings.json` in a folder named after the app. It is read as hostile input: at most
1 MB, a plain file, every number finite and inside its range. A file that cannot be read is not lost: it is set
aside under the name `settings.broken.json` before the first write, and the app starts with its defaults. A file
written by a newer Mullion is left as it is and nothing is written over it. The file is written when a setting is
chosen, when a window closes and when the app quits, whole and in one step, and only when something changed. A
remembered window that would lie off every screen is opened in the middle of the screen. As built: one as wide or as
high as the screen has room for, as kept while the Dock was hidden, starts inside that room.

**Window.**

| Property | Meaning | Default |
|---|---|---|
| title | Shown in the title bar and spoken by the screen reader. | required |
| `width`, `height` | Starting size in points. Leave one out and it fits the content. | fits the content |
| `smallestWidth`, `smallestHeight` | The window cannot be made smaller. | the content's smallest size |
| `kind` | `.main` or `.tool` (a small floating window). A dialog is no window of its own: it is the part `Dialog`, which lies over the window it is asked in (section 14). | `.main` |
| `remember` | Keep place and size between runs, under this name. | on, by title |
| `bar` | Extra parts in the title bar: a note after the title, parts at the right. | none |
| `status` | The status line at the bottom. | none |
| `onClose` | Runs before closing. It can refuse, for example to ask about unsaved work. As built: it may ask with a `Dialog`, and the window that asks comes back when it was minimised, and in front of the app's other windows when one covers it, so that the question is seen. | closes |

- **The title bar** is `size.bar` tall and is drawn by Mullion. Dragging its free room moves the window.
- **A window's size is whole points**, never larger than the screen it is on, and never under its content's
  smallest size. When the content's smallest size grows, as with a larger text size, the window grows with it.
  As built: what command search adds to a low window while it is open is not the window's size. That is the size
  it was last given by anyone else, which it has when the search closes, comes back to from a zoom and keeps
  between runs.
  As built: "given" is the size the window took, never under what it needed then; a frame set from outside, as the
  system's tiling sets it, is kept as it was set. Full screen gives a window no size: the size it had before is the
  one it keeps between runs.
- **A tool window** floats above the app's other windows and has the same title bar.
- **Several windows** share the app's theme and commands. Each has its own focus and its own undo history.

**The window frame is the theme's choice.** The token `window.frame` has two settings. Both are built and tested.

<img src="Tests/MullionTests/Pictures/frame-drawn-dark.png" width="360" alt="The title bar of a drawn frame in the dark theme: the title hello, the note saved 21:14, and three square line buttons at the right, minimise, zoom and close, close outlined in red.">

| `window.frame` | What the user sees | Who does the work |
|---|---|---|
| `system` (the default) | The system's own window. On the Mac: round outer corners and the three round buttons at the start of the title bar. Everything inside is sharp. | The system gives moving, resizing, full screen, minimise and tiling. |
| `drawn` | Square corners. Three square line buttons at the end of the title bar: minimise, zoom, close. | Mullion draws the frame and must give all of the same. |

A `drawn` window must do everything a `system` window does, with the same keys and the same menu commands: move,
resize from every edge and corner, minimise, zoom, full screen, tiling, close, and the same spoken names for its
buttons. If the system does not allow one of these for a drawn frame, `drawn` is not shipped half-working. The
library then says so when a theme asks for it, uses `system`, and the gap is written in this section.

**The menu bar** is built from the commands (section 7). On the Mac it is the system's menu bar at the top of the
screen and looks like the system's. It is the one place where Mullion does not draw. Its menus, in order: the app
menu (about, settings, hide, quit), then the app's groups in the order the app gives them ("file", "edit", "view" and
its own), then "window" (minimise, zoom, the open windows), then "help" (the system's help search and the app's help
commands).

**As built on the Mac.** The app with `window`, `commands`, `tokens`, `words`, `theme`, `settings` and `undo`,
and with `shortcutSets`, `searchRows`, `windows` (the further windows, each open while its `shown` value says so)
and `quitsWithLastWindow`; windows of the kinds `.main` and `.tool` with their title, sizes, `remember`, `bar`,
`status` and `onClose`, and `note`, a note after the title. A dialog is the part `Dialog`, which lies over its
own window (section 14), so the kinds of a window are `.main` and `.tool`. The title bar holds the app's own parts
at its end, and in a window that holds workspaces the layout button and the workspace tabs; a double-click on its
free room does what the system's setting says. The menu bar has the app, window and help menus and the app's
groups; the app menu's settings line opens a window with the theme picker and the shortcuts editor; the edit
menu's undo, redo, cut, copy, paste and select all work on the field that has the focus. A tool window takes the
keyboard only while a part in it needs keys. As built: a press on a field, on a key field, on the rows of a list, tree
or table, on a text that can be selected and on a part of the app's own that takes keys gives it the keyboard; a
press on a button, a slider or a choice does not. One that opens leaves the keyboard where it is, unless a part in it
that needs keys has the focus or no main window shows. A menu or a dialog opened by a press has the keyboard while it is
open, in every window. As it closes the window that had the keyboard before gets it back, unless a part that needs
keys has the focus in the menu's own window, or the window that had it was minimised or closed. The settings file is
written away from the main thread, in the order asked, and the end of the app waits for the last write. A theme file
taken while the app runs is read away from the main thread. A settings file that names themes that are
gone, or a text size no theme has, is said on the error output and in the window, and put right at the next write.
As built: every name that is gone is said, in one sentence: the fixed theme, the day theme and the night theme,
also where the other of the pair is worn. A value that cannot
be read, as a text size that is no whole number or a share under nothing, is left out and named on the error
output; the rest of the file is used, and the file as it was is set aside at the next write. As built: each value
of the file is looked at once, whatever is in it, so the start waits no longer than the file is long. A list or a
group with more entries than the library writes is left out as a whole. The message names the first eight places
and counts the rest; a name out of the file stands in it without what hides or breaks a line, and is cut at 64
characters. A file that gives a name twice is broken as a whole. A message on the error output writes a character
that steers a terminal, ends a line or cannot be seen as its number. A window starts with the keyboard at no part:
the first tab goes to its first control, and a key typed before that changes no text.

**The `drawn` frame, as built on the Mac.** It is a window without the system's title bar, so its corners are
square, and the three buttons at the bar's end are Mullion's. Tried by code on macOS 27, such a window is moved
(the bar's drag hands the press to `performWindowDragWithEvent:`, whose header names no style), minimised, zoomed, taken
to full screen and back (with `NSWindowCollectionBehaviorFullScreenPrimary`, which a drawn window has), tiled by every
line of "Move & Resize" and by "Fill" and "Center" of the window menu, which the system offers it enabled as to a titled
window, and closed. Mullion resizes it from every edge and corner: a press within `space.2` of an edge, or
`space.6` of a corner along an edge, never under the content's smallest size nor over the screen's room. The
system's own calls of the minimise and close buttons (`performMiniaturize:`, `performClose:`), which ⌘M, ⌘W and the
window menu send, do nothing in such a window, and close is offered as off; a drawn window answers both as its
buttons do. A theme that changes the frame leaves the keyboard where it was: with a control, a field that is typed
in, an open menu or a dialog. A theme worn while a window is in full screen gives it its frame when it leaves full
screen. Not tried: moving, edge resizing and the tiling of "Full Screen Tile" under a real pointer, and whether the
system also resizes such a window from outside its edges. As built: a test presses the drawn minimise button
in the demo's own process and holds that the window says it is minimised and no longer shown (two pairs of the
driver's `stats`, `minimised` and `shown`) and that the system's window list has it off the screen; no test brings
it back, since the test driver has no command that does and a driven app has no place in the Dock. No test tiles a
window, but a test holds what the window gives the system for it (it can be resized, it is no panel, it goes to full
screen and does not refuse a tile). A part within `space.2` of an edge, such as close, keeps its press: the band resizes
only where no part follows the pointer. It does so also while command search or a dialog lies over the window, which
stays open; an open menu closes at that press, as at any press outside it. Tiling is the system's, in both frames: no call of the AppKit headers of the
macOS 27.3 SDK tiles a window (they speak only of full screen tiles, as in
`NSWindowCollectionBehaviorFullScreenAllowsTiling`), so the kit has no command for it and command search does not
list it. The system adds its tiling lines to the window menu, which the program hands it (`windowsMenu`), as it
hands it the help menu; a test holds the hand-over. Not tried: the window menu's "Move & Resize" lines and a drag
to the screen's edge under a real pointer, in both frames. As built: the system offers
full screen only to a window with `NSWindowCollectionBehaviorFullScreenPrimary` (measured in the test process on
macOS 27: a resizable titled window without it is refused), so a person's main window has it in both frames, and
the command search's "Enter or Exit Full Screen" is on there. A tool window does not go to full screen: it has
`NSWindowCollectionBehaviorFullScreenAuxiliary`, which the SDK header (`NSWindow.h`) says "can be shown with the
fullscreen window", so that it still floats above the app's other windows; that rests on the header and was not
tried. The command is off there and says why. A tool window is
zoomed in both frames: the system zooms one of its frame, and Mullion a drawn one. Not tried: full screen itself, which would take a Space of the screen. As built: the screen's room is its visible frame, without the menu bar and the Dock. An edge of a drawn
window pulled past the edge of that frame stops there, so the title bar stays below the menu bar as a system
window's does; an edge that lay past it already stays where it was. Where the narrower width needs more height, the
height goes to the side that has room for it. Mullion zooms every drawn window: one that
does not fill that frame zooms to it, and one that does goes back to the place and size it had before. One that fills
it from its start, or that was only moved since, has none: it goes to the size the app gives it, in the middle of the
screen, and at most to 20 points less than that frame each way, as the system zooms a window of its own frame that
never had another size (measured on macOS 27). The window menu lists a drawn main window and no drawn tool window, as
the system lists its own. A window the kit resizes, by the test driver's `size` or because its content needs more
room, fits that frame with the system's title bar, and moves in where it grew past an edge.

## 5. Layout

A part asks for a size. Its parent gives it a box. There is no absolute positioning in app code.

| Part | What it does |
|---|---|
| `Column` | Stacks parts top to bottom. A window and a panel are columns already. |
| `Row` | Places parts side by side, centred on the text line. |
| `Grid` | Rows and columns that line up, for forms: labels in one column, fields in the next. |
| `Split` | Two or more areas with a line between them that the user drags. Each area has a smallest size and can fold. |
| `Stack` | Parts on top of each other, for an overlay on a picture. |
| `Scroll` | Shows part of something bigger, with scroll bars drawn in the theme. |
| `Spacer` | Takes the free room. `Row { a; Spacer(); b }` pushes `b` to the far end. |
| `Rule` | A one-line divider in `color.line`. |

**How a part is sized.** Each part has one of three wishes on each axis:

- **hug**: as big as its content. Buttons, labels and tick boxes.
- **fill**: takes the room that is left, shared with other fill parts. Text fields, lists, the viewer.
- **fixed**: a number of points.

A part can carry a smallest and a largest size. When there is not enough room, fill parts shrink first, down to their
smallest size. Then the window refuses to shrink further. Nothing ever overlaps or is cut without a way to reach it.

**Space comes from the scale.** Gaps and padding take a step of the `space` scale (`space.0` to `space.9`), never a
free number. Each container has a default gap, so most code names no space at all.

**Defaults.** What a part gets when the app names nothing:

| What | Default |
|---|---|
| Gap between the parts of a column, a row, a window or a panel | `space.4` |
| Gap in a grid | `space.6` between columns, `space.4` between rows |
| Padding around the content of a window and of a panel | `space.6` |
| Padding at each end of a title bar and a status line | `space.4` |
| Alignment across a row | centred on the text line |
| Alignment across a column | start |
| Width of a grid column | its widest cell; the last column fills |

**Lines sit on whole pixels.** A one-point line is drawn on the pixel grid at any screen scale, so it never blurs.

**Text can grow.** The app has a text size setting with four steps, the factors in `text.steps`. macOS has no text
size setting that apps follow, so this setting is the app's own, in the theme picker. It scales every `text` size
and every `size` token, so rows, bars and controls grow with it. Spaces and line widths stay. Layout is done
again; nothing is clipped, and a window that is now under its smallest size grows.

**One pass.** A layout measures each part once and places it once, however deep it lies. A test build counts
both, and the tests hold the counts.

**Text that wraps** is as wide as the room on offer and as high as its lines then need. A row measures its
wrapping parts last, with the room the others left; each part is still measured once. The cells of a grid and an
area that scrolls across offer room without end, so a text in them stays on one line; so does the text of a
window that was given no width.

**Leading and trailing, not left and right.** Layout is written in reading order, so a right-to-left language
mirrors the window without changes to app code.

**As built on the Mac.** The eight parts of the table, the three wishes, a smallest and a largest size, the
defaults, whole pixels, the text steps, the one pass, text that wraps, and the mirroring of every part that lays
others out. In a row a part that wraps is measured at the width the row then gives it, beside parts that fill. A
scrolled area moves with the wheel, the trackpad, its scroll bars, the scroll keys and the keyboard's focus; a
table whose columns need more room than it has scrolls sideways. The split's line is dragged and moved by keys,
and `Area` gives an area a name, a share, a smallest size and a fold; a folded area lets go of its parts. A
scroll places the parts of its area again and measures none (section 15). As built: the wheel of a plain mouse
counts in lines, and one of its lines is the height of a line of the theme's text.

**Right-to-left, as built.** In a right-to-left window a control is turned round inside its own box: what it draws, where
it is pressed, its focus ring, its tooltip's place and what a screen reader is told of its place, and its left
and right keys (left moves on). A box, a line and a path are turned about the middle of the part; a text, an
icon and a picture keep their shape and stand at the mirrored place. So it is for every control, a text, the
progress bar, the meter and the hint line. Not turned: the text fields, which keep their label, icon and buttons
where a left-to-right window has them; an icon that points a way; a shortcut, which is the key on the keyboard,
also in the menu bar, where the system would turn it; a part the app draws itself, which reads the direction and
draws as it likes. A line without a letter, a number or a sum, reads from left to right, at rest and while it is
typed in a one-line field. The tests hold a slider, a tick box, a progress bar, a meter, the hint line, a
wrapped text, a heading, a message, a menu, a tree, a table, a picture that failed, a tooltip, command search, a
folded panel's arrow and the places a screen reader is told; the other controls follow
the same code but were not looked at one by one.

**As built.** The arrow of a folded row of a tree points along the reading direction, to the
left in a right-to-left window, as CONTROLS says of a folded panel's arrow; an open row's arrow points down in
both. A wide table starts with its first column at its right edge there, and its sideways scroll goes on to the
left.

## 6. Values

A value is a box with one piece of state in it. It is the only way state reaches the screen.

| Kind | Holds | Example |
|---|---|---|
| `Value<T>` | One thing: text, a number, a choice, nothing. | `Value("")`, `Value<Int?>(nil)` |
| `ListValue<T>` | An ordered list. It reports what changed: these rows added, those removed. | the tasks above |
| derived | A value worked out from others. Read-only. | `selected.map { $0 != nil }`, `tasks.count` |

**Rules**

- **Read and write on the main thread only.** Background work finishes, then hands its result to the main thread,
  which sets the value. A library must make the wrong thread impossible or report it at once in a debug build.
- **Changes are gathered.** Setting ten values in one go causes one redraw, on the next frame.
- **Only watchers redraw.** A part redraws when a value it shows has changed, and only that part.
- **Setting the same value again does nothing.** No redraw, no event.
- **A list reports changes by row.** A list part with 100,000 rows that gets one new row draws one row.
- **No loops.** A derived value that depends on itself is an error reported at start, not a hang.

**Undo.** While a command runs, Mullion notes each value it changes and the value it had before. Those notes are one
undo step, named after the command. ⌘Z puts the old values back; ⇧⌘Z applies them again.

- Changes made outside a command, such as typing in a field, are not a step. A text field has its own undo while
  you type in it.
- The history has a fixed length per window, from the settings: 200 steps unless the app sets another. The oldest
  step is dropped first.
- `Value("", undo: false)` keeps a value out of it, for things like a search box.
- Mullion undoes values only. What a command does outside values, such as writing a file, is not put back. Such a
  command says so in its hint, or the app keeps its own history.
- An app with its own history sets `undo: .own` and gives its own undo and redo commands. Mullion then records
  nothing.

## 7. Commands and keys

A command is an action with a name. It is written once and Mullion uses it everywhere.

| Field | Meaning |
|---|---|
| id | A fixed name such as `task.remove`. Settings and shortcut files refer to it. |
| `name` | What the user reads: "remove". |
| `keys` | Its default shortcuts: none, one or two. `key:` in the samples is the short form for one. |
| `hint` | One line on what it does, for the tooltip and the status line. |
| `when` | A value that says if it can run now. Off greys out every control that uses it. |
| `offHint` | One line on why it cannot run now. Command search shows it on the command's row while `when` is off. |
| `on` | For a command that toggles: a value that says if it is on. Its controls show a tick. |
| `group` | Where it sits in the menu bar and in command search: "file", "edit", "view" or your own. As built: left out, it is the part of the id before its first dot, "task" for `task.remove`; an id with no dot, or one that starts with a dot, sits in "file". |
| the block | What it does. |

**Where one command shows up**

```mermaid
flowchart LR
    C[Command<br>task.remove] --> B[button: name and key]
    C --> M[menu bar and right-click menus]
    C --> S[command search]
    C --> K[shortcuts editor]
    C --> H[tooltip and status line hint]
```

- **Names first.** A button made from a command shows the name and the key. A tool shows its picture, name and key.
  The user can hide tool names; the control that hides them is the control that shows them again, in the same spot.
- **The command list can change while the app runs.** `commands` is a value. A command added later, such as a
  saved arrangement with its own key, appears in the menu bar, command search and the shortcuts editor at once.
- **Command search** is built in: one key opens a field, typing filters every command by name, return runs it. An
  app can add sources to it: rows with a name, a group and an action, listed under the commands. Help pages are
  one such source.
- **The shortcuts editor** is a ready-made part: every command with its keys, a search by name or by key, a "record
  a key" field, clash warnings, and reset. Shortcut sets are named lists of id and keys in one readable text file.
- **A clash is never silent.** Two commands on one key in the same place is reported when the set is loaded, and
  shown in the editor.
- **Keys the system keeps are refused.** Mullion reads the keys macOS keeps for itself from the system while the
  app runs (`CopySymbolicHotKeys`), since they follow the user's own settings, and adds a short fixed list for what
  that list leaves out. A set or the shortcuts editor that asks for one is refused, with the reason. As built: the
  list marks a key held with the globe key by the bit that every function key, arrow and page key has of its own. A
  letter with it is kept only with the globe key and is free alone, and so are a plain arrow and ⌥ with an arrow.

**Which command gets a key press.** The first that has the key, in this order:

1. The part with focus (a text field takes letters and its own editing keys).
2. The panel that holds the focus.
3. The window.
4. The app.

A focused control other than a text entry takes only the keys in its table in `CONTROLS.md`. Every other key goes
on to the panel, the window and the app. Letters reach the window's commands even while a list has focus, unless
the app turned on `typeToJump` for that list.

A key that nothing takes does nothing and makes no sound.

As built: the menu bar runs the system's own commands (minimise, zoom, close window, quit and those of the edit menu)
from a key with ⌘. From a key without it the window runs them, as it runs every other command, since the menu bar is
not offered every such key. A key that is offered to the window before the menu bar goes the order above there, so
the command runs from the window whichever keys the system offers. A text that is typed in keeps its own keys there
too, also where a command has one of them: the letters, the arrows, ⌘ with an arrow or delete, and ⌃ with a letter
that moves the cursor or deletes, as ⌃A. A word that is composed keeps every key without ⌘.

**Standard commands come with the library.** An app can rename, rebind or remove any of them: it names the
command's id among its own commands, with the new name, the new keys, or the word that removes it. A renamed or
rebound command still does what it did.

| Command | Default key |
|---|---|
| undo, redo | ⌘Z, ⇧⌘Z |
| cut, copy, paste, select all | ⌘X, ⌘C, ⌘V, ⌘A |
| close window, quit | ⌘W, ⌘Q |
| command search | ⇧⌘P |
| settings | ⌘, |
| next panel, previous panel | ⌃⇥, ⌃⇧⇥ |
| open the menu for this (the right-click menu of the focused thing) | none of its own: the system's context-menu key, ⌃↩ unless the user changed it |
| switch theme | none |
| move up, move down (the selected rows of a list, tree or table that allows it) | ⌥⌘↑, ⌥⌘↓ |

**As built on the Mac.** Commands with their keys, `when`, `offHint`, `on` and group; the menu bar made from
them; buttons, toggle buttons, key chips, menus and tool strips made from command ids; command search with an
app's own rows; shortcut sets, their file, the clash report and the keys macOS keeps; the shortcuts editor; the
hint in the status line; every standard command of the table, and besides them fold or unfold the panel, move the
panel, layout, next workspace, and a command for each workspace with the key the app gives it. A command's block
is one step of undo. Move up and move down take option and command with the arrow: option with an arrow alone is
the text system's key for a paragraph, and the menu bar takes a key with option before the window does. The table
from a key's place to its key is the US keyboard's; other keyboard layouts were not tried. macOS keeps ⌃⇥ and ⌃⇧⇥
for its own walk through a window's controls and hands them to no window, so the app takes the two before the
system does. A command of the library's says itself when it can run: next and previous panel and fold are off in
a window without panels, and move up and move down where the list with the keyboard has nothing to move.

A command says which panel it belongs to with `panel:`, the panel's id. It runs only while the
focus is inside that panel, and its keys are asked before the window's, so two panels and the window may each have
a command on one key: a clash is two commands on one key in the same place. Its line in the menu bar shows no key,
since the menu bar would take the key before the panel.
As built: with the focus in a panel that stands inside another, as in a `Tabs` inside a panel, the focus is inside
both. The keys of the nearer panel are asked first, then the outer one's, then the window's.

Each command of the library's that can be off says why ("Nothing to undo.", "This window has no workspaces."), and command search shows the reason. On the
Mac a standard command is renamed or rebound with `Command.standard(id, name:, keys:)` and removed with
`Command.remove(id)`; an id that is no standard command is said as a mistake of the app. The commands of
workspaces are off in a window that has none. As built: command search lists them from the first workspace that is
shown; before that a key they were given does nothing, as the key of a command that is off. Where the list of the
keys macOS keeps cannot be read, the load of a set says so, since a key of the set may then not work. "Reset this
key" gives a key the command had taken back to the command that had it, where that one has room.

## 8. Panels and workspaces

A panel is a titled area of a window. Panels are how a bigger app is arranged, and how the user rearranges it.

<img src="Tests/MullionTests/Pictures/panels-dark.png" width="720" alt="A window titled mullion demo, with the note document, saved 21:14, a layout button and three workspace tabs, edit, design and export, design filled. Below, three panel areas divided by lines: on the left the panel kinds with four rows and an add button, and under it the panel themes, folded; in the middle two panels stacked as tabs, stage and motion; on the right the panel parts. A status line at the bottom says saved.">

**The panel title bar**, from its start to its end: the fold arrow, the title, a count or note, free room, the
panel's own actions.

| The user can | How | How it comes back |
|---|---|---|
| fold a panel | the arrow at the start of its title | the same arrow, in the same spot |
| resize | drag the line between two panels, or focus it and use the arrow keys | double-click the line for the default size |
| move a panel | drag its title to another edge or onto another panel; or "move to" in its menu | drag it back, or reset |
| stack panels as tabs | drop one title onto another | drag the tab out |
| float a panel | drag it out of the window, or "float" in its menu | "dock" in its menu, or reset |
| hide a panel | "hide" in its menu | the layout menu lists every panel with a tick |

- **The layout menu** is a ready-made part. It lists every panel of the workspace with its state, the saved
  arrangements, "save this arrangement" and "reset this workspace". It is the one obvious place a lost panel comes
  back from. A shown panel has a tick, a folded one a dash and the word "folded", a hidden one no mark.
- **A reset can be undone** from the same menu item, which reads "undo reset" until the layout changes again. This
  undo belongs to the layout menu, apart from the app's history.
- **A workspace** is a named arrangement of panels. Workspaces sit as tabs in the title bar. Each keeps its own
  arrangement, and each can be reset on its own.
- **Arrangements are saved** as readable text in the settings file, by panel id. A panel id that no longer exists is
  skipped; a new panel appears at its default place.
- **Everything here works from the keyboard**: next panel, previous panel, fold, move, and the layout menu are
  commands.
- **A panel that is folded or hidden does no work.** Its parts are not laid out, not drawn, and their values are
  not watched.

**As built on the Mac.** `Panel`, `Tabs`, `Workspace` and `Workspaces`, and every line of the table above by the
pointer and by the keyboard. A sideways swipe on the title bar brings the next workspace; it was tried through the
test driver, not on a real trackpad (section 21). "Move the panel" lists the places a drag reaches: left of, right of,
above and below each other panel and the whole workspace, and as a tab with each. A floating panel is a tool
window of its own. The layout menu keeps arrangements as "arrangement 1", "arrangement 2"; the line that saves one
removes it again while it is in use. A panel behind another tab does no work either. A double-click on
a line between panels gives the app's own shares where the areas beside it are the app's, and the same share each
where the user made the split by moving a panel. From the settings file an area takes a smallest length and a
fold only as the app gave them to one of its areas, and where a window has no layout button the file hides no
panel and floats none. Workspaces are kept by their name for the app: two windows with workspaces of one name
share their arrangements and the one that shows; the tick of a workspace's command follows the window whose
workspaces brought the commands. Closing a floating panel's window hides the
panel; the layout menu shows it again, still floating. A row of a tree that a fold takes out of view is no
longer selected. That holds for a plain fold and for the fold of everything below a row, by option and the
arrow, alike. A `Tabs` inside a panel of a workspace arranges its own
panels: the layout menu, a dragged panel and the commands of workspaces are about the workspace that stands in
the window. An area of a workspace with a share of 0 that may fold starts folded away, as in a split.
Each kept arrangement has a command, with the id `view.arrangement.` and the workspace's name
and the arrangement's after it, named as "Arrangement 1 in edit", in the view menu, command search and the
shortcuts editor. It shows its workspace and puts the arrangement on screen, and it goes when the arrangement is
removed. As built: nothing else takes it away, neither a `Tabs` inside a panel nor another window with workspaces
of its own. Two windows with workspaces of one name have one list of kept arrangements: one that is kept or removed
in either is so in both, and its command runs in both.

## 9. Tokens and themes

Every design value has a name and lives in `tokens.json`. No library code and no app code contains a colour, a font
name, a size or a duration.

```json
{
  "format": 1,
  "name": "vector",
  "base":   { "space.4": 8, "size.bar": 30, "text.body": 11, "motion.fast": 80 },
  "themes": {
    "dark":  { "scheme": "dark",  "color.bg": "#0e0e0e", "color.accent": "#c6ff00" },
    "light": { "scheme": "light", "color.bg": "#f6f4ee", "color.accent": "#506900" }
  }
}
```

- `base` holds what is the same in every theme: fonts, text sizes, spaces, sizes, lines, motion.
- `themes` holds the colours. Each theme says if it is a dark or a light one.
- Lengths are points. Times are milliseconds.
- Names are flat and dotted, so a website can turn them into CSS variables one to one (`color.bg` becomes
  `--color-bg`).
- The library bundles `tokens.json` as a resource. An app may pass its own tokens file and theme files; they are
  laid over the bundled one.

**The file format.** Mullion's own JSON. It does not follow the W3C community format for design tokens.

| Key | Holds |
|---|---|
| `format` | A whole number. A library refuses a newer one with a clear message (section 17). |
| `name` | The name of the set or of the theme. |
| `note` | Free text. It is not read. |
| `base` | Names that are the same in every theme. In a theme file: only the ones it changes. |
| `themes` | In a full set such as `tokens.json`: each theme by name, with `scheme` and its colours. |
| `parent`, `scheme` | In a file of one theme: the theme it starts from, and `dark` or `light`. The colours it changes sit beside them by name, as in `themes`. |

- **Colours** are `#rrggbb`, `#rrggbbaa`, or `rgba(r, g, b, a)` with r, g and b from 0 to 255 and a from 0 to 1.
  A colour is an sRGB colour, and is shown as that colour also on a screen that can show more colours.
- **Lengths, times and factors** are numbers. `text.steps` is a list of four numbers.
- **`motion.ease`** is written `cubic-bezier(x1, y1, x2, y2)`. No other easing form is read.
- **Words.** `text.case` is `lower` or `as-written`; `window.frame` is `system` or `drawn`.
- **An unknown name** is reported and skipped. A wrong value counts as a broken file.
- **Limits of a file**, the same in every library, so that a file one of them reads is read by all: 1 MB (1,048,576
  bytes) and no byte is read beyond it; values nested at most 8 deep; a text at most 4,096 bytes; a name at most
  64 characters, counted as Unicode code points (a letter written as a base letter and a mark above it counts
  as two); a number at most 100,000; at most 100 notes of names that were skipped. A name written twice in
  one object, a file without `format`, and an app's text value that starts like a colour (`#` or `rgba(`) but is
  none are each a broken file. A theme file may not change the kind of an app's name. A theme with a parent takes
  its `scheme` from it unless it names its own.

**An app's own names.** An app adds the look values only it needs (clip colours, marks, guides) in its own tokens
file, each name starting with `app.`, with a value in `base` or in each theme. Mullion lays that file over its own,
checks it the same way, and serves its names like its own. An app file cannot replace a Mullion name; only a theme
can change one.

<details>
<summary>The token groups</summary>

| Group | Names | Used for |
|---|---|---|
| `font` | `font.mono`, `font.prose` | Controls and data use the mono face. Long text to read uses the prose face. |
| `text` | `text.small`, `.body`, `.title`, `.prose`, `.large`, `.lineheight`, `.steps` | Text sizes, and the four factors of the text size setting. |
| `text.case` | `lower` or `as-written` | How labels are shown. See section 10. |
| `text.heading.prefix` | `//` | Drawn in the accent colour before a heading. |
| `space` | `space.0` to `space.9` | Every gap and padding. |
| `size` | `size.bar`, `.head`, `.status`, `.row`, `.control`, `.main`, `.tick`, `.icon`, `.target` | Heights of bars, rows and controls. `size.target` is the smallest area that takes a click. |
| `line` | `line.thin`, `line.focus`, `line.icon` | Dividers, the focus ring, the stroke of icons. |
| `radius` | `radius` | Corner rounding. 0 in this look. |
| `window.frame` | `system` or `drawn` | The window's frame and buttons (section 4). |
| `motion` | `motion.fast`, `.base`, `.slow`, `.blink`, `.ease` | Durations and the easing curve. |
| `color` | see below | |

| Colour | What it is for |
|---|---|
| `color.bg` | The window. |
| `color.card` | Bars, fields and the status line. |
| `color.raised` | Things that float: menus, tooltips, dialogs. |
| `color.track` | The empty part of a progress bar or meter. |
| `color.ink` | Text. |
| `color.muted` | Second-rank text: notes, counts, keys, placeholders. |
| `color.off` | Text of a control that is off. |
| `color.line` | Dividers between areas. Decoration, so no contrast floor. |
| `color.edge` | The outline of a control. It must be findable: 3 to 1 at least. |
| `color.accent` | The one accent, as text or a thin mark. |
| `color.solid`, `color.on-solid` | A filled accent area and the text on it: the main button, the selected row. |
| `color.tint` | A faint accent wash: pointer over a button, a selected row in a panel without focus. |
| `color.focus` | The focus ring. |
| `color.warn`, `color.bad` | A warning and a problem. Always with a word and a mark, never colour alone. |

</details>

**Themes**

- Four ship with the library: `dark`, `light`, `dark-contrast`, `light-contrast`.
- **Following the system.** By default the app follows the system's dark or light setting with a day theme and a
  night theme, `light` and `dark` until the user chooses others. The user can pin any theme instead.
- **More contrast.** With the system's "increase contrast" setting, or the app's own "more contrast", the app wears
  the current theme's contrast twin: the theme of the same name with `-contrast` added. A theme without a twin is
  corrected for the app only: `color.muted` is moved toward `color.ink` until it reaches 7 to 1 on `color.bg`, and
  `color.edge` and `color.line` until they reach 4.5 to 1. The theme file is not changed.
- **Switching while running** redraws every window once. No restart, no flicker, no part rebuilt.
- **A custom theme** is a text file with the same shape. It may give only the names it changes; the rest come from
  the theme it names as its parent. It may change `base` values too: fonts, sizes, corner rounding.
- **A theme is checked when it loads.** Every name present, every colour well formed, and the contrast floors below.
  A theme that fails still loads, the app is told which pairs failed, and the settings show it. A broken file does
  not load: the app keeps its current theme and says what is wrong and on which line.
- **The contrast floors** (a test of the library runs them, section 18): 4.5 to 1 for ink, muted, accent, warn and bad on each
  surface, and for text on a solid; 3 to 1 for `color.edge` and `color.focus`.

## 10. Text and words

- **All text an app shows comes from one table** of id and text, so the app can be translated without code changes.
  Mullion's own words (undo, cancel, search) are in such a table too.
- **A text written in code is its own key.** A string passed to a part, such as `Heading("say hello")`, is both
  its key in the table and its default English text. The table is Apple's String Catalog, and a plain
  `swift build` compiles one (tried). The app says where its table is with `words` (section 4). A text that follows a
  value is looked up like a fixed one, each time the value changes.
- **Case is a token.** With `text.case` set to `lower`, labels are shown in lowercase. The app writes its text in
  normal sentence case. The screen reader, the menu bar and copied text always get the text as written.
- **Text the user typed or opened is never changed**: field contents, file names, list rows from user data. A
  `Text` given `verbatim: true` is never looked up in the table and never re-cased. A row of a list, tree or table
  that shows a value is verbatim by default.
- **Two faces.** Controls, labels and data use `font.mono`. A paragraph meant to be read (a dialog's body, help)
  uses `font.prose` at `text.prose`, as written.
- **Numbers line up.** Digits have one width in `font.mono`, the face of data, so a counter or a time does not
  jitter as it changes: the library asks the face for its one-width digits. A prose face is left as it was drawn.
- **Text that does not fit** is cut with "…" at the end, or in the middle for a file path. The full text is in the
  tooltip and is what the screen reader speaks.
- **Fonts.** JetBrains Mono ships inside the library as a font file in `fonts/`, with its OFL licence file beside
  it. Both are in the repository; a build downloads nothing. The README states the font's
  licence apart from Mullion's MIT licence. A font is an asset: the "no dependencies" rule in section 22 is about
  code. Georgia comes from the system; where it is missing, the system's serif face is used. As built: Mullion's own
  copy of JetBrains Mono is drawn also where another is installed on the Mac.

**As built on the Mac.** The table and `words`, case, `verbatim`, the two faces, one-width digits, wrapping, and
the cut at the end or in the middle, made between whole characters; a cut text gives its full text in its tooltip,
and wrapped lines start at the right in a right-to-left language (section 5). Mullion's own table is a String
Catalog beside its code, built into its bundle; a test holds that every text of the library is in it and no
other. A text that is `selectable` is selected as a whole, by a press or the tab key, and copied as written: a
part of it cannot be selected. As built: a text of one line is as wide as its words where there is room; in a row
of a list, a tree or a table, which is as wide as its collection, it is cut there, alone or among other parts, and
so is the label of a field wider than the field, and a field's text or placeholder wider than its box while it is
not typed in. The letter of a key keeps its case in a label that is shown in
lowercase: ⌘K, never ⌘k.

## 11. Drawing your own part

When no ready-made part fits (a timeline, a waveform, a graph), an app writes its own. A custom part answers five
questions:

| Question | What the part gives back |
|---|---|
| How big do you want to be? | A size, given the room on offer. |
| What do you look like? | Drawing calls on a painter, inside its box. |
| What is under this point? | Which of its own items was hit, if any. |
| What do you do with this key, click, drag, scroll or trackpad gesture? | It handles the input or passes it on. |
| What does a screen reader see? | Its role, name and value, and the same for each item inside it. |

**The painter** is the only way to draw. It offers: filled and outlined boxes, lines, paths, text, pictures, clipping,
and moving or scaling what follows. Colours, fonts and sizes are asked from the theme by token name.

**Rules for custom parts**

- **Draw only when asked.** A part says "this area changed" and Mullion asks it to draw that area on the next frame.
  A part never draws on its own schedule.
- **Draw only what is asked.** The painter gives the area that needs drawing. A timeline with 5,000 clips draws the
  clips in that area.
- **Things that move sit on their own layer.** A playhead crossing a timeline moves one layer. The clips under it
  are not drawn again.
- **Trackpad gestures reach a custom part as input:** pinch (magnify), two-finger double-tap (smart magnify),
  swipe, and scroll with its phase (began, changed, ended) and its momentum. As built: a press, a drag and a scroll
  also say which keys are held at that event.
- **No screen reader answer, no part.** The fifth question is not optional. A part with items (clips, keyframes)
  lists them, so each can be reached and changed from the keyboard.
- **A system view can be hosted**, for content Mullion cannot draw: a video frame from the graphics card. Mullion
  gives it a box and keeps it in the focus order. The app names it for the screen reader.

**As built on the Mac.** A custom part is a type that follows `CustomPart`: `size(in:_:)`, `draw(_:in:)`,
`item(at:in:_:)`, `take(_:in:_:)` with an `Input`, and `reader(in:_:)`, which has no default, so a part without
a screen reader answer does not compile. Each is asked with the theme the part is drawn in. It says what
changed through `follows`: each `Follow` names a value and, if it likes, the area that the value changes. As built:
a size that is no number, has no end or is over 1,000,000,000 points on a side is a mistake, and the part has no
size. What moves is a `Mover` in `movers`: its layer is moved, nothing is drawn. While a menu or a tooltip lies
over the window the movers are drawn with their part, because those are drawn on the window's own layers.
`Hosted(_:view:)` hosts a view of the system's under the window's layers.

## 12. Blocks: the same parts in a video frame

A block is a tree of parts drawn into a picture instead of a window. It is how a video gets a title bar, a card or a
label that looks exactly like the app.

```swift
let card = Block(theme: "dark", scale: 2) {
    Window("inspect", width: 520) {
        Heading("map key")
        Text("the gate is north of the hill")
    }
}
// The same input gives the same pixels. False: nothing was drawn, as into a target of another format.
guard card.draw(at: 1.25, into: target) else { return }
```

| Rule | Why |
|---|---|
| **Same parts, same painter, same tokens.** | A block cannot drift from the app's look. There is one drawing code. |
| **No clock.** The time is passed in. It only selects keyframed values in the snapshot; it never starts motion. | Frame 300 of an export looks the same on every run and at any speed. |
| **No input and no focus.** A block shows a snapshot: a plain copy of the state it draws, made by the caller. A snapshot is not a `Value`, has no watchers, and can be drawn on any thread. A block never reads a live `Value`. | A frame of video has no pointer and no keyboard. An app may draw blocks away from the main thread. |
| **The caller owns the target.** The target is a graphics card texture, or a pixel buffer backed by a surface the graphics card can read. Mullion draws into it and keeps no frame. The caller may keep a drawn texture and reuse it while the snapshot, theme and scale stay the same. | No memory grows with the length of a video, and a still block is drawn once. |
| **Transparent background on request.** | A block is laid over footage. |
| **Its own theme and scale.** | A light card in a dark app; sharp text at 4K. |

**As built on the Mac.** `Block(theme:scale:clear:moreContrast:tokens:)` takes a window or parts. It is made on the
main thread: there the parts are laid out and what they draw is written down once, as a list of marks. That list
is the snapshot. `draw(at:into:)` plays it on any thread into a `CVPixelBuffer` of the format 32BGRA or into a
Metal texture of the format `bgra8Unorm` or `bgra8Unorm_srgb`, and answers false for any other. The time selects
among the blocks that `Block(from:)` was given, each with the time it shows from; between two of them nothing
moves. `clear: true` is the transparent background: where no part draws, the target keeps what it held, so footage drawn into it first
shows through. A block reads in the app's direction, as its windows do (section 5). A list, a tree or a table that is given no
height in a block is as tall as its rows, and a block is 16,384 points at most on each side. As built: its scale is
1,000 at most. A picture read from a file may not be decoded yet when a block is made: give a block
its pictures as pixels. The first block of a program that has shown no window also reads the fonts, which a
window does otherwise: 15 ms of processor time on the main thread in an optimised build, against 0.9 ms for the first
one after a window's first frame and 0.3 ms for the next, for the block of section 15. Such a program makes its
first block while it starts.

Blocks cover the parts that make sense in a picture: window, title bar, panel, heading, text, rule, list, table,
tick box, progress, meter, key chip, picture, and custom parts. Motion (a window opening, a cursor moving) is the
caller's job: it changes values and positions frame by frame.

## 13. Accessibility

It is inside each control. An app gets it without asking and cannot ship a ready-made part without it.

| Area | What every part does |
|---|---|
| **Screen reader** | Gives a role, a name and a value. A picture-only button still has a spoken name. Changes of value are announced. |
| **Keyboard** | Tab and shift-tab move between controls in reading order. Arrow keys move inside one (a list, a choice, a menu). Space or return acts. Escape cancels or closes. |
| **Focus** | Always visible, as a ring of `line.focus` in `color.focus`, outside the control's edge. |
| **Pointer** | The area that takes a click is at least `size.target` on each side, also where the drawn mark is smaller. |
| **Contrast** | From the theme's floors (section 9). A high-contrast pair ships. |
| **Colour** | Never the only sign. On has a tick, a problem has a word and a mark, a selected row changes weight. |
| **Motion** | With the system's "reduce motion" on: nothing slides, fades or blinks. States still change, at once. |
| **Text size** | Follows the user's setting. Layout holds (section 5). |
| **Drag** | Never the only way. Whatever a drag does, a command or a typed value does too. |

`CONTROLS.md` gives, for each control, its role, its keys and what is spoken.

**As built on the Mac.** Every control has its role, name, value, keys, ring and click area, each held by a
test. The screen reader tests read the tree the screen reader is given; real VoiceOver was not tried (section 21).
With "reduce motion" on, the cursor of a text field is the system's and is asked to stand still; nothing waits or
moves by itself. Nothing is drawn while a window is hidden. `labelled()` on a slider, a meter, a choice and a key field draws the control's name before
it, and `labelled(above: true)` over it, as a text that is not spoken: the control says the name itself, once.
The demo's choices page names its sliders, choices and meter so. Mirroring inside a control: section 5.

## 14. Messages without toasts

There is no toast in Mullion. No part pops up over the work and goes away by itself, and there is no call to make
one. A message appears where the work is.

<img src="Tests/MullionTests/Pictures/messages-dark.png" width="720" alt="An empty state that says no recordings yet, with a button that brings them in; three inline messages marked note, check and problem, the check with a dismiss button and the problem with the link free up space; a row of buttons, one of them turned off; and a status line that says nothing was removed.">

| To say | Use |
|---|---|
| what the pointer or the focused control will do | the status line's hint |
| that something is running, and how far it is | progress, in the place that started it |
| that something finished or changed | the status line, or the row it concerns |
| a warning or a problem | an inline message next to what it concerns, with a next step |
| that an area has nothing in it yet | an empty state that says what to do |
| a choice that cannot be undone | a dialog. This is the only use of a dialog. |

Status line messages and inline messages are announced to the screen reader without stealing focus.

**Layers above the content.** Only five things draw over a window's content: a tooltip, a menu, command search, a
dialog, and the picture of a thing being dragged. Each appears only after the user's pointer or key. There is no
other layer, and no call to make one.

**As built on the Mac.** The hint, the tooltip, the inline message, the empty state and the dialog.
`.hint("one line")` gives any part a hint, and with it a tooltip. While a dialog is open its window takes no
input and is not offered to a screen reader. A test lists every place where the library opens a layer over the
content: menus, the dialog and command search; the tooltip and the mark of a dragged panel are drawn by the
window itself.

## 15. Resources

Performance is the first requirement. These rules bind every Mullion library and are tested (section 18).

**Rules**

- **Idle costs nothing.** With no input and no value changing, a window draws nothing and runs no timer. The one
  allowed exception is the text cursor's blink, which stops when the window is not active or motion is reduced.
- **Cost follows what is visible, not what exists.** A list, tree or table of 100,000 rows creates only the rows in
  view, plus a few above and below. Scrolling reuses them.
- **One redraw per frame at most**, and only of the areas that changed.
- **The main thread never waits.** No file is read, no picture decoded and no font loaded on it after start.
- **Pictures are decoded at the size they are shown**, off the main thread, into a cache with a size limit.
- **Every cache has a limit and gives memory back** when the system reports pressure: decoded pictures, laid-out
  text, row parts.
- **Text is laid out once** and kept until its text, font or width changes.
- **Motion stops when hidden.** A window that is covered, minimised or on another desktop animates nothing.
- **Start is fast.** A part is created when first shown. A workspace that was never opened costs nothing.
- **No leaks.** A part that leaves the tree is freed, with its watchers.

**Budgets.** Each control has a budget, tested on every change. The numbers were set from three small
test programs on the Mac the numbers were measured on (section 19), each run 10 times.
"Measured" is the median. A budget is confirmed, or changed with a written reason, when the first control that uses it
is built. Times are processor time of the main thread unless the line says otherwise. A frame is 8.3 ms, the 120 Hz
screen.

| What is measured | Measured | Budget |
|---|---|---|
| Memory of an app with one empty window | 16.3 MB | 24 MB |
| Memory per control, averaged over 1,000 simple controls (text, button, tick box, switch) | about 12 KB | 16 KB |
| Memory per row of a list, tree or table that is not in view | not measured | none that a test can read: the 100,000-row line below is its test |
| Time to create and first draw 1,000 controls | 52 ms | 100 ms |
| Time to draw one changed control | 0.45 ms | 1 ms |
| Memory while something changes every frame, above the same window at rest | 3.6 MB | 8 MB |
| Processor use of an idle window over 60 seconds | about 13 ms | 30 ms, 0 frames drawn; target zero |
| Scrolling a 100,000-row list: one frame | 0.97 ms | 2 ms, and no frame missed |
| The same list with names of 100 letters, each cut: a scroll; a new width, all in view cut anew | 0.81 ms; 2.2 ms in an optimised build | 2 ms; 4 ms; the slowest of each 8.3 ms |
| A custom part of 2,000 items that changes under the pointer, with its tooltip open or not: one frame | 0.27 ms in an optimised build; 0.04 ms with the pointer elsewhere | 4 ms, the slowest 8.3 ms |
| Memory of that list against a 100-row list | 0 MB | the same, within 1 MB; a table the same |
| Memory of a tree of 100,000 rows that all show, and of a table sorted by an order of its own, against 100 rows | 1.0 MB and 1.5 MB | within 2 MB: a tree keeps the thing and 2 bytes for a row that shows, a sorted table two numbers |
| One row put into the middle of a list, tree or table of 100,000 rows, in view | 0.6, 0.8 and 1.1 ms | 2 ms |
| A table of 100,000 rows sorted by another order | 21.0 ms in an optimised build, 48.7 ms in a debug build, read while the Mac was not quiet. An earlier sort took 51.7 ms and 134 ms | 50 ms, the 0.05 s of an instant action, held in an optimised build; 200 ms guards a debug build. The sort is a merge that asks the app's order once for each pair |
| A row moved by its key in a list, tree or table of 100,000 rows | 0.3 to 1.2 ms in an optimised build | 4 ms, the slowest 8.3 ms |
| An arrow key in a list, tree or table of 100,000 rows | 0.2 to 0.3 ms, the slowest of 120 presses 0.2 to 0.4 ms, in an optimised build | 4 ms, the slowest press 8.3 ms |
| Typing to jump in 100,000 rows: from the first letter since the rows changed to its row on screen, in wall time | 10 to 23 ms in an optimised build | 0.05 s, an instant action; each piece of the look 2 ms on the main thread |
| Delay from a key event's own time to its letter committed to the layer tree, in a text field | 1.0 ms in a debug build, the worst 2.4 ms; 0.95 ms of it on the main thread | over 100 key presses: median 8.3 ms, one frame; worst 16.7 ms, two; 2 ms of it processor time on the main thread. Read from an empty field to 1,000 letters; in a one-line field a press costs more the longer the text, and past some 1,200 letters the 2 ms are not held |
| Fifteen rows scrolled up or down in a text area at rest whose text is one line of 1,000,000 characters | 1.5 to 2.5 ms in an optimised build | 4 ms, the slowest 8.3 ms |
| Theme switch on a window with 1,000 controls | 4.7 ms | 8.3 ms: one frame |
| Start to first frame of the small window in section 1 | 98 ms | 200 ms |
| One block of 1920 by 1080 pixels (960 by 540 points at scale 2) drawn once: a window with a title bar, a heading and ten lines of text (section 12) | 0.38 ms in a debug build, read once while another build ran | 4 ms of processor time on the thread that draws it |
| The same block made, on the main thread | 0.3 ms, and 0.9 ms for the first one of an app whose window stands, in an optimised build | 4 ms, the slowest 8.3 ms; the first one too. In a program that has shown no window it is part of the start: 15 ms of the 200 ms above |

**How "memory per control" is read.** It is the footprint that 1,000 controls add above a surface of the same
size that one box draws full without them. Each of the two is read in a process of its own that has drawn
nothing before, so that no reading is handed pages an earlier one freed, and both surfaces hold the same tiles
of pixels. The pixels of the area are the window's, with a control on it or without: the window lines of this
table hold them. A reading that lies under the bytes the controls hold from the allocator was not taken. Every
kind of control has this line, a thousand of the kind.

**What the memory line taught.** A window drawn as one large layer swells while a small part of it changes every
frame: 205 MB at its peak for a 1400 by 880 point window, against 22 MB at rest, because the system keeps several
whole copies of a layer that is drawn again. The same window cut into 40 layers peaked at 25 MB, and the work per
frame fell from 4.6 ms to 1.1 ms of processor time. So a Mullion library never draws a window as one layer: each
panel, each strip of a scrolled area and each part that changes often has a layer of its own, and a test holds the
"changes every frame" line above. As built: after a window was once larger, the system may keep
the backing of the tiles it had at that size, charged to the app though no part of the kit holds it: at most every
cell of the largest window's grid, drawn on or not, at 0.5 MB each at scale 2 (256 by 128 points at 4 bytes a pixel,
the grid counted from the window's top leading corner). At 1800 × 1070 points, the size one of the runs read for a
window asked for 1800 × 1100 on that Mac, that is 8 cells across and 9 down, 36 MB. On any screen it is every
cell of the largest window the screen allows, plus, for an area that scrolls, its strips: what shows of it and at
most one strip of 128 points past each end (the demo's panels page has none: its list fits). Every reading was under
36 MB: back at the start size, 14.4 to 19.7 MB above the first start in nine runs that resized the panels page to
1600 × 1000 or 1800 × 1070 points and back; and 24.4 MB once in the first pass of the long run (section 18), which
also switches themes, types, opens a menu and the settings window, and was not read part by part. About 4 MB of what
stays at first is not tiles: CoreAnimation's own mapped part, 5.2 MB at the start and 9.3 to 9.4 MB back at the
start size in the runs that read it then. The 36 MB does not count it, and the readings with it stayed under 36 MB.
Three later runs were back within 1.4 MB of the first start after five seconds, with CoreAnimation's part at 5.3 to
5.7 MB and up to 5.8 MB beside it that the system may take back. What stays does not grow with the number of resizes
(100, 500 and 1,500 gave the same), it is given back at a time the system chooses and not the kit, emptying a tile's
contents before it leaves the tree did not lower it, and so the long
run's start is read after a warm-up pass that contains the largest size.

**Confirmed with the first controls.** Measured again once the first controls were built, in a debug build, each the median of ten runs or more:
an app with one empty window holds 19.0 MB; the small window of section 1 shows its first frame after 114 ms; an
idle window uses 2.8 ms of processor time in 60 seconds. The thousand of the three lines that count controls is 250
each of a text, a button, a tick box and a switch: 4.6 KB a control by the footprint and 2.9 KB by what it holds
from the allocator, 19 ms to create and first draw them, 0.02 ms for one that changed, 7.9 ms for a theme switch
with the window's own parts (the line with the least room: 7.2 ms in the run before, and one run of twenty took
8.7 ms). Every kind of control
has its own lines for a thousand of the kind: the largest is the key field, 10.2 KB and 54 ms; the smallest the
icon, 0.6 KB and 8 ms. A key press in a text field takes 1.0 ms to its letter (median of 100; 2.4 ms the worst),
0.95 ms of it on the main thread; in a text area that holds 10,000 lines 1.1 ms and 1.0 ms. Something that changes
every frame holds 1.3 MB above the window at rest. The budgets stand.

**Collections, measured when they were built.** A debug build, each the median of ten runs or more, the Mac
quiet. One frame of scrolling through 100,000 rows: a list 0.56 ms, a tree 0.82 ms, a table 1.10 ms, sorted or
not; the slowest of 120 frames 0.59 to 1.18 ms, so no frame is missed. A row put into the middle, in view: 0.57,
0.83 and 1.08 ms. Memory above the same collection of 100 rows: a list and a table nothing that can be read
(-0.01 MB), a tree 1.55 MB, a sorted table 1.45 MB. A sort of 100,000 rows: 134 ms, nearly all of it the
system's sort on its way to the app's comparison in a debug build; a small program of the same shape took 126 ms
as a debug build and 9.9 ms as a release build.

**Commands and the ready-made tools: the lines held.** Each over 2,000 commands of which 208 have a key,
more than an app has. Command search is opened within the 0.05 s of an instant action, every run and the
first: 9.6 ms in a debug build, 6.9 ms in an optimised one. A key press that filters the commands, a key given
to one command in the shortcuts editor and a key press in the editor's search are each a press: 4 ms the
median and 8.3 ms the slowest run, held in an optimised build (1.2, 2.7 and 2.0 ms), and guarded at 16.7 ms in
a debug build, which unoptimised code cannot hold the line in (4.0, 8.7 and 6.9 ms there). The shortcuts editor
is built and first drawn within 0.05 s: 7.3 ms, optimised 4.0 ms. Another shortcut set comes into use, with the
menu bar filled anew, in 13.0 ms of 25. A key press finds its command and runs it in 0.01 ms of 0.2. The theme
picker is built and first drawn in 1.5 ms of 4, and wears another theme in 0.21 ms of 1. A thousand tool strips
of three tools: 5.4 KB each and 40 ms.

**Long collections.** A move of rows is told by its rows, so a list, a tree and a table
of any length move a row without looking at the rows that stay: in 100,000 rows a list took 14.4 ms and a tree
41.3 ms before, in an optimised build, and each kind takes 0.3 to 1.2 ms now. A letter typed to jump looks for
its row for 2 ms a piece and rests 2.5 ms between two pieces, so the main thread is free for the next key and
the row is on screen 20 to 30 ms after the letter; with a frame's rest between the pieces it took 44 to 67 ms.
An arrow key's processor time and its wall time agree (0.18 ms each for a list), which is why the lines of a
press are read in processor time; the jump, which waits, is read in wall time. A tree keeps the level of each
row in two bytes beside its thing.

**Window parts and messages, measured when they were built.** A debug build, each the median of ten runs
or more, the Mac quiet, in a window of 400 controls in four panels. A panel of 100 controls is folded in 3.1 ms
and opened in 4.6 ms. A workspace of 100 controls is switched to in 1.9 ms, one of 400 in 7.3 ms: the line with
the least room under its limit, one frame. One step of the line between two areas: 3.9 ms. An inline message
that appears: 3.8 ms. A dialog opens in 5.5 ms and closes in 5.2 ms. A new text in the status line: 0.08 ms of 1.
One frame of a scrolled area of 100 controls with 24 in view: 0.35 ms of 2; of 1,000 controls with 440 in view:
3.4 ms, the slowest of 30 frames 3.5 ms, so no frame is missed. A thousand inline messages: 4.7 KB each and
48 ms; empty states 7.3 KB and 44 ms; panels 7.7 KB and 47 ms.

**Read again on a quiet Mac.** Alone on a quiet Mac, at one commit, each the
median of ten runs or more: 194 lines in a debug build and the same 194 in an optimised build, every one inside
its limit but one, named at the end. Of each pair below the first is the debug build, the second the optimised
one. An app with one empty window: 20.0 MB and 20.0 MB. The small window's first frame: 119 ms and 114 ms. An idle
window over 60 seconds: 3.3 ms and 2.9 ms of processor time. Something that changes every frame: 0.9 MB and 1.2 MB above
the window at rest. A theme switch of 1,000 controls: 6.4 ms and 4.7 ms. A key press in a text field to its letter: 0.96
ms and 0.93 ms. In 100,000 rows, from a list to a sorted table: one frame of scrolling 0.54 to 1.08 ms and 0.17 to
0.28 ms; a row put into the middle 0.55 to 1.06 ms and 0.18 to 0.28 ms; the slowest of 120 arrow keys 0.62 to
1.21 ms and 0.21 to 0.33 ms; a row moved by its key 1.6 to 2.5 ms and 0.9 to 1.1 ms, and in a tree that is one
row deep throughout 28.4 ms, inside the 40 ms that guard a debug build, and 1.2 ms; a letter typed to jump has
its row on screen after 93 to 131 ms, inside the 200 ms that guard a debug build, and after 20 to 31 ms of the
50 ms line. Command search over 2,000 commands opens in 10.1 ms and 6.9 ms; a key press that filters them takes
4.0 ms and 1.2 ms; a key given in the shortcuts editor 8.8 ms and 2.8 ms. A workspace of 400 controls is
switched to in 7.1 ms and 3.6 ms; a dialog opens in 5.4 ms and 2.8 ms; a panel of 100 controls folds in 3.1 ms
and 1.4 ms; one frame of a scrolled area with 440 controls in view takes 3.1 ms and 1.2 ms. **One line was over
in that reading:** a table of 100,000 rows sorted by another order took 160.9 ms and 52.6 ms against the line of
50 ms, and the test held it at 200 ms only; the sort in the row of the table above is its answer. As built: the jump is read again with sixteen jumps back to back in each
run, the slowest of them its value, since jumps typed one after another make the pieces slower. Three quiet runs
each, the medians in 100,000 rows: a list 229, 311 and 316 ms in a debug build and 63 to 90 ms in an optimised
one; a tree 117 to 125 ms and 24 to 33 ms; a table 350 to 359 ms and 84 to 88 ms; a sorted table 129 to 131 ms and
24 to 28 ms. The list and the table are over the 50 ms line and the 200 ms guard. As built: the time went to reading the rows, not to the rests. The kit called the app once for each row, which cost
five times the app's own text (100,000 rows, optimised: 6.5 ms against 1.4), and took the first letters byte by
byte, 25 ms in a debug build. Over jumps back to back, with the main thread busy less than half the time, the same
look took two and a half to three and a half times the processor time within twenty jumps. A tree and a sorted
table held their speed because each change of the rows gave them work of their own before the key: the three
changes before a jump cost a sorted table 50 ms of sorting and a tree 5 ms, in an optimised build. The look now reads many rows in one call and takes the eight letters at once; pieces
and rests are unchanged. Medians of quiet runs, optimised then debug: a list 11 to 16 ms and 106 to 110 ms, a
tree 10.5 and 38.5 ms, a table 11 to 15 ms and 58 to 59 ms, a sorted table 20 to 23 ms and 47 ms. The first
letters kept for 100,000 rows take 0.8 MB; grown by doubling they held 1.5 MB.

**A scroll measures nothing.** A scroll that laid its whole area out again spent three quarters of it measuring
parts whose size a scroll cannot change. A scroll places the parts and measures none, and marks its area to be
drawn once, not once for each part that moved: a frame of 440 controls in view went from 8.4 ms to 3.4 ms. A
switch asks the words table for "on" and "off" at its first layout and when the theme's case changes, not at
each layout.

**A scroll moves what is drawn.** The content of a scrolled area is drawn in strips of 128 points, each on
a layer of its own, on one layer that moves with the scroll. A strip is drawn when it comes into view and given
up when it has left, so the area's size limits what the strips hold, whatever the length of the content; the bar
has a small layer of its own. One frame of 1,000 controls with 440 in view: 1.59 ms in a debug build where it
took 3.4 ms, the slowest of 30 frames 2.11 ms where it took 3.5; 0.23 ms and 0.52 ms in an optimised build. Of
100 controls with 24 in view: 0.15 ms, 0.03 ms optimised. Three limits, each said in the code: while a menu, a
dialog or a tooltip shows, the window draws the area itself, whole at each scroll, since they would lie under the
strips; so it does for an area inside another, and for
one that holds a list, a tree, a table or a hosted view, which draw only what shows of them; and the window's
own layers under the area stay, so the area's pixels are held twice. As built: that last limit
is gone: the window holds no layer of its own under an area that is drawn on strips.

**A theme switch lays nothing out unless a size changed.** Two themes that differ only in colours have every
part where it was: the window is drawn again and no part is measured. A theme with another size, space, face,
duration or case lays the window out once.

**Typed text is handed on as one copy.** The system's text view gives its text out as a string that is read
through the system a piece at a time; to compare two of those is a walk over all of it. A library copies the
text once per change into a string of its own language and compares that. With 10,000 lines this took a key
press from 9.9 ms to 1.2 ms.

**A picture file is hostile input.** Only still pictures of the common kinds are handed to a decoder: PNG, JPEG,
HEIC, TIFF, GIF and WebP. A file that claims more than 256 million pixels is refused before one is decoded. A
picture is decoded no larger than it is shown and never over 4096 pixels a side, and the cache of decoded pictures
holds 32 MB at most. A file that changes on disk while the app runs is not read again.

**A layer names its pixel format.** Found on the Mac: a layer that names none is given one by the system at
its first drawing, and on a wide-colour screen that was 8 bytes a pixel, twice the memory of every layer, at rest
and in every copy the system keeps. A theme's colours are sRGB at 8 bits a channel, so a layer of parts holds
4 bytes a pixel and says so. A test holds it.

## 16. When something goes wrong

- **A mistake in app code** (two commands with one id, a part used outside a window, a value set from the wrong
  thread) stops a debug build with a message that names the mistake and the line. In a release build it is
  reported to the app, and the library carries on in the safest way: the second command is ignored, the write is
  moved to the main thread. As built: the app is told through `App.mistake(_:)`, on the main thread, with
  the message and the place; the same line goes to the error output. A token no file gave is such a mistake.
  So is a theme no file gave that the app starts with, and a button with `running` and no `stop`.
  As built: a value set from the wrong thread cannot be written: `Value` is `@MainActor`, so
  Swift 6 refuses the write when the app is compiled, and no build runs it. A part used outside a window has no
  way to happen either: a part is a description, each public member of `Part` gives back another description,
  and nothing is laid out, drawn or watched until a window or a block (section 12) builds it; a block is how
  parts are drawn outside a window.
- **A bad file** (theme, settings, shortcut set, arrangement) is never trusted. Each length and value is checked.
  A broken file gives a plain message and leaves the current state as it was. Mullion never crashes, hangs or
  reads past the end of a file because of what a file contains.
- **Settings are written safely**: to a new file that then replaces the old one, so a crash leaves one whole file.
- **Mullion does not use the network.** It has no update check, no analytics, and loads nothing from outside the
  app. As built: a font family that a theme names is taken from the Mac only: the system is told not to fetch or
  activate one.

## 17. What is public, and versions

- **Public** means: named in this spec or in `CONTROLS.md`, documented with an example and its cost. Everything
  else is internal and can change.
- **The public list** is `public-api.txt` in the repository, written by the build from the compiled public
  interface. A change to it is approved when the sample apps (section 18) build against it and the review
  passes. The approved list is the committed file; a build whose list differs from it fails.
- **Versions** follow semantic versioning. A breaking change needs a new major version. A thing to be removed is
  marked first, with its replacement, for at least one minor version.
- **Before 1.0.** The first version is 0.1.0, and every version is 0.x until the sample apps pass.
- **Each release** has a git tag `v` and its version, such as `v0.1.0`, and a line in `CHANGELOG.md`.
- **The spec has a version too**, at the top of this file. A library says in its README which spec version
  it follows.
- **`tokens.json` has a `format` number.** A library refuses a newer format with a clear message. It reads every
  older one.
- **Mullion knows nothing about any app built on it.**

## 18. Proving a library follows the spec

A library is "Mullion" when all of these pass. They run on every change, except the long run, which lasts an
hour and is run on its own.

| Test | What it checks |
|---|---|
| **Picture tests** | Each control, in each state and each of the four themes, against a reference picture kept in the repository. The first references are drawn offscreen by the first Mac build through the test driver (section 23). One is accepted when a written check finds every element its entry in `CONTROLS.md` names, in place and in the tokens it names. Later runs must match the reference: no channel differs by more than 2 levels, on at most 0.1% of the pixels. |
| **Behaviour tests** | For each control: every key in its table in `CONTROLS.md`, every pointer action, and that values change as stated. Sent through the test driver. |
| **Screen reader tests** | Read from the test driver's `tree`: each control gives the role, name and value its entry states, and changes post the announcements it states. Focus order equals reading order. Real VoiceOver was not tried (section 21). |
| **Interface rule tests** | For each fold, hide and toggle: the control that undoes it is in the same place. |
| **Token tests** | A Swift test runs the checks of section 9 on every theme and on the app's `app.` names. Node is not needed. A search of the library's code finds no colour, font name or size typed in. |
| **Resource tests** | Each budget in section 15. A regression fails the build. |
| **Long run** | A scripted hour of opening, typing, scrolling, switching themes and closing ends with no more memory in use than at its start, and no leak. As built: it also counts threads, the settings folder and open files, which must end where they started. The open files are those `lsof` lists, less at most one: a unix datagram socket whose peer is the system log (`/var/run/syslog`), found by its family, type and peer, which the system opens once to report a fault of its own and keeps. A second such socket counts, as does every other file. The run that counts lasts 60 minutes; a shorter one says it is a quick check. As built: each pass also makes the window as large as the screen's room allows and gives it back its size, and the start of every count, memory included, is read 5 s after one warm-up pass; the footprint before that pass is printed, with no limit on it. |
| **Bad file tests** | Each file reader is fed broken input and must not crash, hang or over-read. |
| **The demo app** | Shows every control in every state and theme. A control missing from it is not finished. |
| **Ten sample apps** | `hello` (section 1), `tasks` (section 2), and `panels`: two panels, a workspace switch, one custom part and one block. Seven more, each in a look of its own: `timer`, `recipes`, `budget`, `palette`, `console`, `trip` and `habits`. Each is a separate package that imports only Mullion's public module and the system's, and builds on every change. |
| **Stranger test** | A newcomer with only the README, in an empty folder, writes and runs the small window of section 1. Its `shot` through the test driver matches the README's picture. |

## 19. The Mac library

**Decided here**

- A Swift package named `Mullion`. One module. No dependency beyond what macOS ships.
- Swift, strictest concurrency checks, warnings as errors. Everything that touches the screen is on the main actor.
- Needs macOS 27. It is the only system it is tested on, and nothing is claimed that was not tested.
- Text entry, the menu bar, the buttons of a `system` window frame, full screen and the screen reader link use the system's own
  machinery. Mullion draws around them; it does not rebuild them. A text field therefore gets the system's input
  methods, dictation, spelling and text shortcuts. One text view is lent to the field that has the focus and
  stands on the line where the text is drawn at rest; a text area keeps a view of its own. While a menu covers
  a text area, the area's view is hidden and its lines are drawn under the menu. As built: a
  text area too is lent a text view, one for all the areas of a window, only while it has the keyboard; without
  it Mullion draws the area's lines, its selection and how far it is scrolled, and the view lent to it next takes
  them up with the area's own undo steps. An area that kept a view of its own held 63 KB.
- Names carry no prefix (`Button`, not `MButton`). An app that also uses another interface library writes
  `Mullion.Button` where the two collide.
- Licence: MIT.
- The demo app and the sample apps are SwiftPM executables in the repository: `swift run demo` starts the
  demo. There is no Xcode project: such an executable gets its menu bar and its Dock icon (tried). It has no
  bundle id, so what would be named by one, such as the settings folder, takes the app's name.

**The tokens in Swift** (section 9; each is in `public-api.txt`)

- `TokenSet` is what a tokens file holds once read. `TokenSet.bundled()` reads Mullion's own. `adding(theme:)`
  and `adding(appTokens:)` take a file's bytes, `adding(themeAt:)` and `adding(appTokensAt:)` a file on disk,
  read up to the size limit and no further. `themeNames`, `theme(_:moreContrast:)`, `notes` (what was read
  but set aside) and `contrastFailures(in:)` answer about it.
- `Theme` is one set of values. A value is asked for with a `Token`, as in `theme[.accent]`, or by its written
  name with `color(named:)`, `number(named:)` and `text(named:)` for an app's own tokens. `Scheme`, `TextCase` and
  `WindowFrame` are the three values that are not a colour, a number or a text.
- `Token` names one value and its kind. Mullion's own are its static members; an app makes its own with
  `Token("app.name")`.
- `Color` is a colour with its see-through part, with `over(_:)` and `contrast(with:)`.
- `TokenProblem` is what a reader throws: a plain message and the line. `ContrastFailure` names a pair under
  its floor.

**The app, layout and values in Swift** (sections 4 to 6; each is in `public-api.txt`)

- `App` is a protocol with `init()`, `window`, and the six other properties of section 4's table with their defaults;
  `words` is a `Bundle`.
  `@main` on the app's type starts it. `ThemeChoice` is `.followSystem(day:night:)` or `.pinned(_:)`.
- `Window` is a value: `Window("title", width:height:smallestWidth:smallestHeight:kind:remember:onClose:) { parts }
  status: { parts }`. `Window.Kind` is `.main` or `.tool`. `Window.Remember` is `.byTitle`, `.named(_:)` or
  `.off`. `onClose` answers whether the window may close.
- `Part` is what a part's closure holds; `Parts` is the builder that gathers them, with `if`, `if else` and
  `for`. `Column`, `Row`, `Grid`, `Split`, `Stack`, `Scroll`, `Spacer` and `Rule` are the parts of section 5.
  A part carries its wishes with `.width(_:)` and `.height(_:)`, each a `Wish`: `.hug`, `.fill` or
  `.fixed(_:)`. `.smallest(width:height:)` and `.largest(width:height:)` bound it, and `.padding(_:)` puts a
  step of the space scale around it.
- `Value`, `ListValue` and `Reading` are the values of section 6; `map` gives a derived one. `Undo` is
  `.builtIn`, `.builtIn(steps:)` or `.own`.
- The window is drawn as a grid of small layers, 256 by 128 points each, made only where something is drawn.
  A change draws the layers under it again and no other.

**Text and marks in Swift** (section 10 and `CONTROLS.md`; each is in `public-api.txt`)

- `Text("…", rank:size:face:lines:cut:verbatim:)` takes a fixed text or a `Reading<String>`. `Rank` is `.ink`,
  `.muted` or `.accent`. `Text.Face` is `.mono` or `.prose`, `Text.Lines` is `.one` or `.wrap`, `Text.Cut` is
  `.end` or `.middle`. `size` is a `text` token.
- `Heading("…", level:)` is a heading of level 1 or 2.
- `Key` is a key and what is held with it: `Key("k", [.control, .option])`, `.command("s")`, `.holding(_:)`,
  the named keys such as `.return` and `.escape`, and `.function(_:)`. `KeyChip(_:)` shows one.
- `Icon(_:rank:name:)` shows one of the 24 names of `Icon.Name`. With a `name` it is spoken; without, it is
  decoration.
- `Picture(file:fit:name:)` reads a file; `Picture(_:fit:name:)` shows pixels the app holds. `Picture.Fit` is
  `.fit`, `.fill` or `.trueSize`.

**The README**

1. The small window of section 1: its code, then real pictures of it in dark and light, drawn offscreen by the
   built library through the test driver (section 23).
2. The five ideas of section 3, and the diagrams of this spec as mermaid or SVG.
3. How to add the package, and how to run the demo and the sample apps.
4. The spec version it follows, the MIT licence, and the font's OFL licence stated apart.

**Decided by measuring**

Three ways for parts to reach the screen were built as small test programs: 1,000 outlined labels in a 1400 by 880
point window, then a list of 100,000 rows. Each ran 10 times; the numbers are medians, in main-thread processor
time unless said. The Mac was not fully quiet (the system's indexing used about one core).

| | Controls drawn by Mullion on the system's classic view layer | The system's declarative framework, styled | One surface drawn on the graphics card |
|---|---|---|---|
| Start to first frame | 98 ms | 101 ms | 117 ms |
| Memory, empty window | 16 MB | 13 MB | 130 MB |
| Create and first draw of 1,000 controls | 52 ms | 126 ms | 3.8 ms |
| One changed control | 0.45 ms | 4.2 ms | 0.24 ms |
| Theme switch, 1,000 controls | 4.7 ms | 33.6 ms | 0.3 ms |
| One scrolled frame of the list | 0.97 ms | 0.76 ms, with more work on other threads | 0.16 ms |
| Idle over 10 s | 2.2 ms | 8.3 ms | 1.1 ms |

**The first way is taken: controls drawn by Mullion on the classic view layer, cut into small layers.**

- The declarative framework is out on the rules, before its numbers: its layout is not Mullion's own, so the
  one-pass count of section 5 cannot be shown; it draws on the main thread only, so a block cannot be drawn away
  from it (section 12); and what redraws on a change is its decision, not the library's (section 6). Its theme
  switch also took four frames, against the one frame the spec allows.
- The graphics-card surface draws fastest, but an empty window costs 130 MB, eight times the first way, and text
  entry, text shaping and the screen reader would all be bridged by hand. Performance comes first, and on the
  8 GB floor memory is the scarcer part of it.
- The first way is inside every budget of section 15 with room to spare, uses the system's own text entry and
  screen reader link, and its drawing code runs on any thread into any bitmap, which is what blocks need.

## 20. The Windows library

Not built. It is to be built from this spec, `CONTROLS.md`, `tokens.json` and the reference pictures. It does not need the Mac code.

- Same parts, same properties, same behaviour, same tokens. Names follow the language's own habits.
- **What differs by system, on purpose:** the window buttons (the system's, at the right), the menu (in the window,
  since Windows has no screen-top menu bar), the command key (control, not command), and the system's own text
  entry and screen reader link.
- Its technology is selected then, by measuring against section 15, as on the Mac.
- An app for both systems is written twice. Its `tokens.json`, its text table and its shortcut ids are shared.

## 21. Decided, and still open

**Decided**

1. **The window frame.** Both: the system's own window is the default, and a theme can ask for the square drawn
   one (section 4).
2. **Two new colours.** The look had one accent. `tokens.json` adds an amber (`color.warn`) and a red
   (`color.bad`) for warnings and problems. They always come with a word and a mark.
3. **Three values moved for contrast.** The light accent went from `#5a7300` to `#506900`, and the light tint got
   fainter, because accent text on the card colour measured 4.45 to 1, under the 4.5 floor. Control outlines got
   their own grey (`color.edge`), brighter than the divider colour, to reach 3 to 1. The dark theme's accent and
   surfaces are unchanged.
4. **Built-in undo** (section 6) stays. A command that only changes values can be undone in every Mullion app with
   no code.

**Not tried on the Mac**

- A drawn frame under a real pointer: section 4 says what was tried by code and what was not.
- The samples of this file as they stand. The sample apps in `Samples/` are the versions a test builds.
- A real pinch, smart magnify and swipe reaching a custom part (section 11): only the test driver's gestures were
  tried, not a real trackpad.
- The screen reader reading the tree from outside the app: the tests read it from inside, and real VoiceOver was
  not tried.
- Keyboard layouts other than the US one, and a real key press into an app that is in front (section 23).

**Verified on the Mac**

- Georgia is installed on macOS 27.
- The font in `fonts/` is made from the package's resources and draws.
- The test driver's events take the same path as real ones for clicks, drags and keys. A scroll and a move of
  the pointer join that path one step later. Text input methods are not driven: a made-up key press does not
  pass through the system's composing (section 23).
- A plain `swift build` compiles a String Catalog (section 10).
- A SwiftPM executable gets a menu bar and a Dock icon. Its accessibility tree can be read from inside the app
  (section 19).
- The headers give every view the pinch, smart magnify and swipe events, but no way to make one up (section 11),
  so the driver's gestures enter one step lower (section 23).
- macOS lists the keys it keeps for itself, and ⌃↩ is one of them (section 7).

**Not in this spec**

- The exact Swift signature of every public item. They are in `public-api.txt`, written from the compiled
  interface, and in the pages of `docs/`. The samples of sections 1, 2 and 12 show the shape: a part holds its
  parts in a trailing closure, state is a `Value`, and a command is found by its id.
- Drag and drop between apps, printing, and a date picker. Mullion has none of them.

## 22. Rules for people who change Mullion

Every change to Mullion follows these.

1. **The spec comes first.** A change in behaviour is a change to this file, then to the code.
2. **Performance first, look second.** A change that breaks a budget in section 15 is not merged.
3. **No design value in code.** Colours, sizes, spaces and durations come from `tokens.json`.
4. **No code dependencies.** Only what the system ships. The bundled font is an asset.
5. **Accessibility is part of the control.** A control without its role, name, value and keys is not finished.
6. **No toast**, and no part that hides something without an obvious way back in the same place.
7. **Every public item has** a line on what it does, one example, and its measured cost.
8. **Every change has tests**: behaviour, picture, screen reader, resources. A failing test is never switched off.
9. **Every file reader assumes its input is hostile.**
10. **No network use.** No secrets, no personal data, and no other people's work in the repository.
11. **Small commits with plain messages.** Nothing breaking without a new major version.

## 23. The test driver

Every picture, keyboard and screen reader test works the app through the test driver, and so can anyone who tries
an app from a shell. It is part of the library, so every Mullion app has it.

- **Debug builds only.** It is not compiled into a release build.
- **How it starts.** An app started with the arguments `--drive <pipe> --answers <file>` reads commands, one per
  line, from the pipe. It answers each with one line added to the answers file: `ok`, or `error` and the reason.
  `tree` writes its lines first and `ok` after them; `shot` and `stats` put their result after `ok` on the same
  line. A command is answered when the app has handled every event it made. A command longer than 4,096 bytes
  is answered with an error; the bytes are counted as they come from the pipe, before they are read as text,
  without the line end and without a carriage return before it. The next command is taken when the one before was answered.
- **Its clock runs.** A driven window lies out of sight, where the system calls it hidden, but whoever drives it is
  its screen: what waits for a pause or moves by itself does so as on a screen. Started with `--still` as
  well, the clock stands as for a hidden window, so a picture is the same whenever it is taken.
- **A line is a command.** A command ends with a line end; a carriage return before it is dropped. Every line
  gets exactly one answer, an empty one too (an error). A line that holds a control character or a line break
  of any kind is refused, and none is copied into the answers. A number is written with digits, a minus before
  them at most, and at most one point with digits on both sides of it; a place or a distance above 100,000 is
  refused. A number is read as the nearest value a double-precision number can hold, and a limit is held
  against that value. A command written wrongly is answered with
  `error wrong values. Write it as: ` and the command's form from the table below; an unknown word with
  `error unknown command: ` and the word; a key the driver cannot press with `error that key is not known: `
  and the key. In such an answer a control or format character, and a space that is not the plain one, is
  written as its number, as `\u{200B}`; a blank letter or sign is copied as it is.
  Any other error says in plain words what stood in the way: an empty line, a line that is too
  long or holds a control character, a number above 100,000, a shot whose path does not end in `.png`, no
  window of that title, a place outside the window's content.
  After an error the app goes on. `quit` is the last line that is answered: the app ends with it, and what is
  written after it is not read.
- **Many writers, one after another.** The app keeps the pipe open itself, so a writer that closes it ends
  nothing and writers that follow one another lose nothing. Whoever drives can send one command per shell call, or
  keep the pipe open and write a line after each answer. At most 256 commands wait; a writer that sends more is
  held back by the pipe until there is room. If what is named after `--drive` is not a pipe, one of the two
  arguments is missing, or the answers file cannot be written or is not a plain file, the app says so on its error output, writes nothing to the answers file, and ends with
  a status that is not 0.
- **One app for each who drives.** Whoever drives starts an app of their own, with its own pipe, answers file and
  scratch settings folder (`--settings <folder>`). Two never share one. A driven app that was given no settings folder
  keeps no settings and reads none, so a test never touches a person's own.
- **What it does.** It applies each command to the app's own windows as events, through the same path as real
  input. It never moves the real pointer, and it needs no system permission. Two commands leave that path by
  one step. The system gives a scroll event that a program made no window, so the app's queue cannot deliver
  it, and `scroll` is handed to the window directly. A move of the pointer is sent by the system only to the
  window under the real pointer, so `move` is handed to the view at that place. From there on both travel as
  real ones. And one offer is made by the driver in the system's place: a key press with ⌘ or ⌃ held, an arrow
  and a function key go first to the window and then to the menus. In an app that is never the front one the menu
  bar is asked before any window, so the driver offers the press to its window before it sends it on. Which keys a
  front window is offered before the menus was not measured. A key goes to the window that was chosen. A tool
  window that was chosen gets it only while it has the keyboard, as a person's does: since a part there that needs keys
  was pressed, or while a menu is open there. Else the key goes to the window that has the keyboard.
- **Out of sight.** A window that was never shown gets no pointer events. So a driven app shows its window, but
  below the desktop level, with no Dock icon, and takes no focus. The Mac stays free to use meanwhile.
- **Where.** Points are counted from the top left corner of the window's content, in a right-to-left window too:
  the driver counts as the screen and `shot`'s columns (divided by 2) do, not in reading order. A click or the start of a
  drag lies on the content, from 0 up to but not at its width and height; a drag may end beyond it, as a real
  one may. A driven window cannot be resized by its edge, so a click on the first or last point of the content
  is a click on the content. It cannot be moved either: a press on its title bar is counted as a pull on the
  window (`window-drags`) and the window stays, so a driven window never wanders over the screen. As built: the edge is held so in the system's frame; a driven window of the `drawn` frame is resized from its edges and
  zoomed by Mullion, as a person's is, since its edges are Mullion's and the system's zoom does nothing in a window
  the system does not resize. In a driven window of the `system` frame the system gives no zoom: it zooms only a
  window it resizes, and a driven window is none, since the system then took a press at its edge (tried). No
  driven window goes to full screen, in either frame: it would take a Space of the screen (Out of sight
  above); it has `NSWindowCollectionBehaviorFullScreenNone`. Command search shows "Zoom" off there and "Enter or
  Exit Full Screen" off in every driven window, each with its reason from the strings table. The zoom tested in a driven window is
  Mullion's, of the `drawn` frame; the system frame's zoom and full screen were not tried in a driven window.
  As built: both places of a `drag` are counted from the content as it lies at the
  press, and the pointer goes between them on the screen, as a real one does; so a drag that pulls the left or
  the top edge, which moves the window's corner, moves that edge by the drag's distance. As built: a
  drag over a field that is typed in is followed by the system's text view until the button is let go, and
  selects what it went over; the driver posts each step once that view waits for the next one.
  As built: a menu of the system's own, as that of a text that is typed in, waits in a loop of its own until a
  person closes it, and no command could be answered meanwhile. A driven app closes it at once, and the command
  that opened it is answered with an error that says so; the menu can lie on the screen for an instant.
  `window <title>` chooses the
  window that the next commands go to; at start it is the first window. The title may stand in quotes.

| Command | What it does |
|---|---|
| `[double] click <x> <y> [right] [keys]` | A click, or a right-click, with held keys such as `⌘⇧`. `double` before `click` makes it a double-click. |
| `move <x> <y>` | The pointer moves to that place with no button down, so what lies there shows that the pointer is over it. Like `scroll`, it is handed to the window's content directly: the system sends a move only to the window under the real pointer. |
| `key <keys>` | A key press, such as `⌘K`, `space` or `⇧←`: held keys by their signs (`⌘ ⇧ ⌥ ⌃`), then one key. A key is its character, or its name: `space`, `return` (`↩`), `enter` (`⌤`, the keypad's), `tab` (`⇥`), `escape` or `esc` (`⎋`), `delete` (`⌫`), `⌦`, `← → ↑ ↓`, `home`, `end`, `pageup`, `pagedown`, `f1` to `f12`. |
| `drag <x1> <y1> <x2> <y2> [keys]` | Press, move in steps, let go. |
| `scroll <dx> <dy> [keys]` | A scroll, with its phases: it begins, it moves, it ends. It happens where the driver's pointer is: at the last click or the end of the last drag, and in the middle of the content before either. |
| `gesture magnify <amount> <x> <y>`, `gesture smart <x> <y>`, `gesture swipe <left, right, up or down>` | A trackpad gesture. It enters at Mullion's own input layer, one step below the system's event, which cannot be made up. A pinch begins, changes by the amount and ends. A swipe happens where the driver's pointer is, and on the title bar before the pointer was moved. As built: a swipe goes four ways, as SPEC 11 names "swipe" with no direction; only the sideways two move between workspaces. |
| `text "<characters>"` | Typing, into the part with focus. The text is handed over as composed text, as the input system does at the end of composing. |
| `shot <path>` | The window drawn offscreen to a PNG file at that path, which ends in `.png` and may stand in quotes: into the driver's own bitmap, in sRGB, at scale 2. It holds what Mullion draws, the title bar too; the system's three buttons are the system's and are not in it. A hosted graphics-card view hands over its own frame, laid in at the view's box. |
| `tree` | The accessibility tree as text: one element per line, indented two spaces for each step of depth, with its role (and `/` its subrole, when it has one), its name in quotes, `value="…"`, its states (`focused`, `selected`, `default` for the button that return presses, `off`, and `expanded` or `collapsed` for a group or a menu button of Mullion's), and its box as `at <x>,<y> <width>x<height>` in points of the window's content. A heading's value is its level. A value that is said in words is written as it is said: `60%` for a slider at 0.6, `working` for a bar whose end is not known. The tree is read from the same objects the screen reader is given. Inside the quotes a backslash, a quote mark, a line end and a carriage return are written `\\`, `\"`, `\n` and `\r`, and any other character that controls or ends a line as its number, such as `\u{2028}`, so one element is always one line. What a scroll cuts off is not in the tree until it is scrolled into view. As built: where an element's words for its role are its own, they follow the value as `described="…"`: `described="stepper"` for the text of a number field that is typed in. |
| `wait` | Draws what has changed and answers once every value change has been drawn and every picture that was being read is shown or has failed. |
| `stats` | The counters of test builds on one line, as `name=value` pairs: frames and layers drawn, the layers held and the bits of a pixel in them, layouts done and parts measured and placed in the last one, events taken by kind, pulls on the window, the window's size and place, the time of the last theme switch and of the first frame, memory footprint, the bytes the app itself holds from the allocator, processor time, whether the app is out of sight, where the real pointer is, and as the last pair the theme worn, since a theme's name may hold a space. The budget tests read these. |
| `quit` | Ends the app, as its Quit command does. |
| `window <title>` | Chooses the window that the next commands go to. |
| `size <width> <height>` | Resizes the window's content to that size in points, as a pull on its corner would. The window keeps its smallest size and stays inside its screen, so the size it took is read from `stats`. |

**Checked on the Mac:** events sent this way take the same path as real ones for clicks, drags and keys, also with
the window not in front. A driven scroll reaches the content only when it is handed to the window, not through the
app's queue ("What it does" above). Not for text input methods: ⌥E then E never gave é. So `text` hands over
composed text, and text that is still being composed is tested by calling the text input calls directly. A
picture drawn into the system's own bitmap came out in the display's colours, and a graphics-card layer came out
empty: hence the rules for `shot`. Still not checked: a real key press into an app that is in front. Real VoiceOver, a real trackpad and real keyboard layouts were not tried.
