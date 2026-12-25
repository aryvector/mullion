# Starting

What you will have at the end: a package that builds a Mullion app, a window with a title bar and a status line, a
theme chosen at start, and settings that are kept between runs.

## A complete app

The package is set up as in the README: `Package.swift` with `platforms: [.macOS("27.0")]` and an executable target
that depends on `.product(name: "Mullion", package: "mullion")`. The program is one file,
`Sources/hello/Hello.swift` (not `main.swift`):

```swift
import Mullion

@main
struct Hello: App {
    let name = Value("")
    let line = Value("type a name, then press return")

    var theme: ThemeChoice { .followSystem(day: "light", night: "dark") }

    var window: Window {
        Window("hello", width: 360) {
            Heading("say hello")
            TextField("your name", text: name)
            Button("greet", style: .main, key: .return) {
                line.value = "hello, \(name.value)"
            }
        } status: {
            // verbatim: the line holds what the user typed, which must not be re-cased
            Text(line, verbatim: true)
        }
    }
}
```

`swift run hello` opens the window. Type a name and press return: the field takes the text, then presses the main
button, and the status line says "hello, …". Close the window and the app quits. Start it again: the window comes
back where it was.

| Line | What it does |
|---|---|
| `struct Hello: App` | The app. Mullion makes it once with `init()`, builds the menu bar and opens `window`. |
| `let name = Value("")` | A box that holds one piece of state (`docs/values.md`). Whatever shows it redraws when it changes. |
| `var theme` | The theme the app starts with. This line is the default and may be left out. |
| `Window("hello", width: 360)` | A window with its title bar. The height fits the content. |
| `Heading`, `TextField`, `Button` | Parts. The window stacks them top to bottom as a column. |
| `status: { Text(line, verbatim: true) }` | The status line at the bottom. It shows `line` and follows it. `verbatim: true` because the line holds the user's own text: it is shown as given, not looked up and not re-cased (`docs/text-and-marks.md`). |

Keep values as stored `let` properties of the app (or of a type the app holds), never made inside `window` or
`commands`: Mullion may read those properties more than once, and each read would make new boxes.

The app type is on the main actor: `App` is a `@MainActor` protocol, so `Hello` and everything in it are too. A
part's action and a command's block run on the main thread.

## What to import

`import Mullion` is enough for a program that names only Mullion's types and Swift's own. Mullion hands on no
system module, so a program that names a system type imports its framework itself, as for any Swift module:
`CoreGraphics` for `CGSize`, `CGRect`, `CGPoint`, `CGImage`, `CGContext` and `CGPath`; `Foundation` for `URL`,
`Data`, `IndexSet` and `Bundle`; `AppKit` for `NSView`; `CoreVideo` for `CVPixelBuffer`; `Metal` for
`MTLTexture`. A custom part names `CGSize` and `CGRect`, so its file imports `CoreGraphics`.

## The app

`App` is a protocol. An app gives `window` and may give any of the rest; each has a default.

| Member | What it is | Default |
|---|---|---|
| `init()` | Mullion makes the app once, with this. A struct whose properties all have values has it already. | |
| `var window: Window` | The first window. | required |
| `var windows: [Window]` | Further windows. One with a `shown` value is open while it reads true (`docs/windows-and-workspaces.md`). | none |
| `var commands: [Command]` | The app's commands (`docs/commands.md`). | none of its own |
| `var searchRows: [SearchRow]` | Rows of its own in command search, under the commands. | none |
| `var shortcutSets: [ShortcutSet]` | Shortcut sets the app ships. | none |
| `var tokens: TokenSet { get throws }` | The tokens and themes it can wear (`docs/tokens-and-themes.md`). | `try TokenSet.bundled()` |
| `var theme: ThemeChoice` | The theme it starts with, until the user chooses another. | `.followSystem()` |
| `var words: Bundle` | The bundle that holds the app's strings table (`docs/text-and-marks.md`). | `.main` |
| `var settings: Bool` | Whether settings are kept between runs. | `true` |
| `var undo: Undo` | `.builtIn`, `.builtIn(steps:)` or `.own` (`docs/values.md`). | `.builtIn` |
| `var quitsWithLastWindow: Bool` | False keeps the app in the Dock when its last window closes; a click on its icon opens the first window again. | `true` |
| `func mistake(_ message: String)` | Told of a mistake in app code that a release build found and carried on from. | does nothing more |
| `static func main()` | Starts the app. `@main` calls it. It does not return. | given |

If `tokens` throws, the app does not start: it writes the problem to the error output and ends.

### Themes at start

`ThemeChoice` says which theme the app wears when the user has chosen none:

- `.followSystem(day: "light", night: "dark")`: the theme follows the system's dark or light setting. Both
  arguments have these defaults, so `.followSystem()` is the same.
- `.pinned("dark")`: always this theme.

A name that no tokens file gives, in either form, is a mistake ("Mistakes" below): a release build says it and wears
its usual theme.

A theme is named as `TokenSet.themeNames` lists it. Mullion ships `dark`, `light`, `dark-contrast` and
`light-contrast`. With the system's "increase contrast" setting, or the "more contrast" switch of the theme picker,
the app wears the contrast twin of its theme. What the user picks later in the theme picker is kept in the settings
and wins over `theme`. There is no public call that changes the theme from code while the app runs: the user
changes it in the theme picker (`ThemePicker`, `docs/tokens-and-themes.md`), with the command "switch theme" in the
View menu, or by the system's setting.

### The settings that are kept

With `settings` true (the default), Mullion keeps one readable file, `settings.json`, in a folder named after the
app in the user's folder for app data. For an app built with SwiftPM there is no bundle id, so the folder takes the
program's name: `/Users/you/Library/Application Support/hello/settings.json`.

It holds the theme the user chose, the text size, where each window was and how big, the arrangement of each
workspace with its folded, hidden and floating panels, and the user's own shortcut set. It is written when a
setting is chosen, when a window closes and when the app quits, whole and in one step, and only when something
changed. It is read as hostile input: a file that cannot be read is set aside as `settings.broken.json` and the app
starts with its defaults. A value that cannot be is left out, and the rest of the file is used; what is left out is
the smallest part that holds the bad value, named by its place in the file, as `windows.w`. A remembered window
that would lie off every screen opens in the middle of the screen.

Such a problem, and a write that fails while the app runs, is said on the error output and in each window: in the
status line's `Hint` while the app's own line is empty, or in a status line of Mullion's own where the window has
no hint (`docs/windows-and-workspaces.md`).

With `settings` false nothing is read or written. A driven app (`docs/test-driver.md`) keeps no settings unless it
is given a scratch folder.

### The settings window and the app menu

Mullion builds the menu bar from the commands (`docs/commands.md`). The app menu has about, settings (⌘,), hide and
quit. "Settings" opens a window with the theme picker and the shortcuts editor; the app writes no code for it.

## The window

`Window` is a value that describes a window:

```swift
Window(
    "inspect", width: 520, height: 360, smallestWidth: 320, smallestHeight: 200,
    kind: .main, remember: .byTitle, onClose: { true }, note: saved
) {
    Text("the content, as a column")
} bar: {
    Button(command: "file.save", style: .bare)
} status: {
    Hint()
}
```

The full form is `Window(_ title: String, width: Double? = nil, height: Double? = nil, smallestWidth: Double? = nil,
smallestHeight: Double? = nil, kind: Window.Kind = .main, remember: Window.Remember = .byTitle, onClose: (() ->
Bool)? = nil, note: Reading<String>? = nil, shown: Value<Bool>? = nil, _ content, bar:, status:)`. The three
closures are part builders (`@Parts`); `bar` and `status` may be left out.

| Parameter | What it does |
|---|---|
| title | Shown in bold in the title bar and spoken by the screen reader. It is the name under which the place is kept. |
| `width`, `height` | The starting size in points. One that is left out fits the content as it is when the window opens; the window does not grow when the content asks for more later, as a list that gets rows (see below). A window with no width keeps each text on one line. A size kept in the settings wins over both (see below). |
| `smallestWidth`, `smallestHeight` | The window cannot be made smaller. It is never smaller than its content needs either. |
| `kind` | `.main`, or `.tool`: a small window that floats above the app's other windows, with the same title bar. A tool window takes the keyboard only while a part in it needs keys: a field, a list, tree or table, a text that can be selected, an open menu. |
| `remember` | `.byTitle` keeps place and size under the title; `.named("document")` under that name, for windows whose title changes or that share one place; `.off` keeps nothing and opens in the middle of the screen. |
| `onClose` | Runs before the window closes. Answer false to keep it open, for example to ask about unsaved work with a `Dialog`. |
| `note` | A short text after the title, in the muted colour: a document's name, "saved 21:14". It follows the reading. |
| `shown` | For a window in `windows` only: open while it reads true; it reads false once the user closed the window. |
| content | The parts of the window, stacked as a column with a gap of `space.4` and padding of `space.6`. |
| `bar` | The app's own parts at the end of the title bar, such as a toggle button. |
| `status` | The parts of the status line, side by side. Without any, the window has no status line. |

The title bar is `size.bar` tall and drawn by Mullion in the theme. Its free room moves the window when dragged; a
double-click on it does what the system's setting says (zoom or minimise). In the four bundled themes the window's
frame and its three round buttons are the system's. A theme can ask for a frame drawn by Mullion instead (below).

A window's size is whole points, never larger than its screen and never under its content's smallest size. When the
content's smallest size grows, as with a larger text size, the window grows with it.

Two things about the size that are easy to trip on, as the kit is today:

- **A window with a list wants a height.** A list fills, and asks for the height of the rows it has. A window with
  no `height` fits the rows the list holds when it opens and no more, so a row added later lies below the edge and
  shows only by a scroll, with no sign that it is there. Give such a window a `height`, as the sample
  `Samples/tasks` does with `height: 360`.
- **The kept size wins over the code.** Once a window was open, its place and size are in the settings, and the
  next start takes the kept size, not a `width` or `height` changed in the code since. To see a new size, start
  with an empty settings folder (a driven app: a new `--settings` folder), or give the window `remember: .off`
  while you work on it.

**The drawn frame.** A theme whose `window.frame` says `drawn` gives its windows square corners and three square
line buttons at the end of the bar: minimise, zoom, close. Such a window moves, resizes, minimises, zooms, goes to
full screen, tiles and closes from the same keys and menu lines as a window of the system's frame. How a theme asks
for it is in `docs/tokens-and-themes.md`; what the window does is in `docs/windows-and-workspaces.md`.

## The status line

The status line is `size.status` tall, at the bottom of the window, on `color.card`, in `text.small`. It is the
place for what a toast would say elsewhere: a short result ("saved", "3 clips moved"), the hint, a few facts at its
end. A change of what it shows is told to a screen reader without moving the focus.

```swift
} status: {
    Hint(said)      // what the control under the pointer will do; `said` when there is none
    Spacer()
    Text(position, rank: .muted)
}
```

`Hint` is described in `docs/windows-and-workspaces.md`.

## Mistakes

A mistake in app code is something the code asks that cannot be done: two commands with one id, a token that no
file gives, a theme at the start that no file gives, a gap that is no step of the space scale, a button with
`running:` and no `stop:`, a part other than a panel inside a workspace, a dialog shown while no press or key of the
user is being handled, a selected place under 0, an empty state that takes rows and has no button.

- In a **debug build** the app stops at the mistake with a message that names it and the line.
- In a **release build** the app carries on in the safest way (the second command is ignored, and so on), writes
  the message and its place to the error output, and tells the app through `mistake(_:)`, on the main thread.
  Each message is written and told once, however often the mistake is found, and a mistake found while the app
  starts is told too.

```swift
import Mullion

@main
struct Notes: App {
    let problems = ListValue<String>([], undo: false)

    func mistake(_ message: String) { problems.append(message) }

    var window: Window { Window("notes") { Text("ready") } }
}
```
