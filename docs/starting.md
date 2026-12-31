# Starting

Build a small app from an empty folder, then look up what else an app and a window can do.

## Your first app

**1. Check your Mac.** You need macOS 27 and Xcode with Swift 6.2 or newer. `swift --version` shows which Swift you have.

**2. Make a folder with two files.**

```
hello/
├─ Package.swift
└─ Sources/hello/Hello.swift
```

**3. Put this into `Package.swift`.**

```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "hello",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/aryvector/mullion.git", from: "0.7.0")
    ],
    targets: [
        .executableTarget(
            name: "hello",
            dependencies: [.product(name: "Mullion", package: "mullion")]
        )
    ]
)
```

To use a copy of Mullion on your own Mac, put it beside your app's folder and write `.package(path: "../mullion")` in place of
the line with the address. If the copy's folder has another name, write
`.package(name: "mullion", path: "../the-other-name")`.

**4. Put this into `Hello.swift`.**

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
            // verbatim: shown as it was typed, capitals and all
            Text(line, verbatim: true)
        }
    }
}
```

**5. Run it, inside `hello/`.**

```
swift run hello
```

The first build takes longer, because it builds Mullion too. When the window opens, type a name and press return: the status
line says "hello, …". Closing the window quits the app, and the next start puts the window back where it was.

**6. Change something.** Add a second button under the first one, and run it again:

```swift
Button("clear") { name.value = "" }
```

It empties the field, because the field shows whatever `name` holds.

### What each line does

| Line | What it does |
|---|---|
| `struct Hello: App` | The app. Mullion makes it once, builds the menu bar and opens `window`. |
| `let name = Value("")` | A box that holds one piece of [state](values.md). Whatever shows it is redrawn when it changes. |
| `Window("hello", width: 360)` | A window with a title bar. Its height fits the content. |
| `Heading`, `TextField`, `Button` | Parts. The window stacks them from top to bottom. |
| `status: { Text(line, verbatim: true) }` | The status line at the bottom. `verbatim` shows the text exactly as typed: not translated, capitals kept. |

Make your values at the top of the app, as here, or in a type the app holds. Do not make them inside `window` or
`commands`. Mullion may read those more than once, and each time the values would start anew.

The window follows the system's dark or light setting, tab moves between the field and the button, and a screen reader says
"your name, text field". You wrote no code for any of that.

The bundled themes show names in lower case and put `//` before a heading. [A theme of your own](tokens-and-themes.md) can
change both.

### If it does not build

- If Swift says that `@main` cannot stand beside top-level code, look for a file called `main.swift` and give it another name.
- Keep the line `platforms: [.macOS("27.0")]`. Without it the package asks for an older macOS than Mullion needs.

These docs do not cover yet how to turn the program into an app you can double-click.

## Five ideas

Everything in Mullion is one of these:

| Idea | What it is |
|---|---|
| **Part** | Something on screen: a window, a row, a button. Parts sit inside parts. |
| **Value** | A box that holds one piece of state. |
| **Command** | An action with a name, a key and a hint. |
| **Token** | A design value with a name, such as `color.accent` or `space.4`. A theme is a set of them. |
| **Surface** | What parts are drawn on: a window, or a picture such as a title card in a video. |

You never set a colour on a button. The button names a token, and the theme decides the colour. A part keeps no hidden state
either: what it shows comes from values.

```mermaid
flowchart LR
    A[your app<br>parts, values, commands] --> M[Mullion]
    T[tokens.json<br>+ a theme] --> M
    M --> W[a window on screen]
    M --> V[a picture, or a<br>frame of video]
```

You write a command once, and it shows up wherever it belongs:

```mermaid
flowchart LR
    C[Command<br>task.remove] --> B[button: name and key]
    C --> M[menu bar and right-click menus]
    C --> S[command search]
    C --> K[shortcuts editor]
    C --> H[tooltip and status line hint]
```

## The app

An app gives `window`. Everything else has a default.

| Member | What it is | Default |
|---|---|---|
| `init()` | Makes the app, once. A struct whose properties all have values has it already. | |
| `var window: Window` | The first window. | required |
| `var windows: [Window]` | [Further windows](windows-and-workspaces.md). One with a `shown` value is open while that value is true. | none |
| `var commands: [Command]` | The app's [commands](commands.md). | none of its own |
| `var menuBar: [BarMenu]` | The app's own [arrangement of the menu bar](commands.md#the-menu-bar). | a menu for each group |
| `var searchRows: [SearchRow]` | Rows of its own in command search, under the commands. | none |
| `var shortcutSets: [ShortcutSet]` | Shortcut sets the app ships. | none |
| `var tokens: TokenSet { get throws }` | The [tokens and themes](tokens-and-themes.md) it can wear. If this throws, the app writes the problem to the error output and ends. | `try TokenSet.bundled()` |
| `var tokensVersion: Reading<Int>?` | A number the app counts up when its `tokens` are others than before. They are read again, and a worn theme that changed is worn anew. | the tokens of the start stay |
| `var theme: ThemeChoice` | The theme it wears until the user chooses another. | `.followSystem()` |
| `var textScale: Double` | The [text size](tokens-and-themes.md#text-size) the app calls 100%, from 0.5 to 3. | 1 |
| `var lookIsChanged: Value<Bool>?` | A value Mullion keeps true while the user's choices in the theme picker make another look than the first. Set to false, it puts the first look back. | the app is not told |
| `var tooltips: Reading<Bool>?` | While it reads false no [tooltip](windows-and-workspaces.md#hints-and-tooltips-on-your-parts) shows. | they show |
| `var words: Bundle` | The bundle with the app's [strings table](text-and-marks.md). | `.main` |
| `var settings: Bool` | Whether settings are kept between runs. | `true` |
| `var undo: Undo` | `.builtIn`, `.builtIn(steps:)` or `.own`: see [Values](values.md). | `.builtIn` |
| `var quitsWithLastWindow: Bool` | False keeps the app in the Dock when its last window closes. A click on its icon opens the first window again. | `true` |
| `func mistake(_ message: String)` | Told of a [mistake](#mistakes) that a release build carried on from. | does nothing more |
| `func ran(_ command: String)` | Told the id of each of the app's commands after it ran, from wherever it was run. Mullion's own commands are not told. | does nothing |
| `static func main()` | Starts the app. `@main` calls it, and it does not return. | given |

`App` is a `@MainActor` protocol, so everything in your app is on the main actor. The action of a button and that of a
command run on the main thread.

### What to import

`import Mullion` covers Mullion's own types. A file that names a system type imports that type's framework too:

| Import | For |
|---|---|
| `CoreGraphics` | `CGSize`, `CGRect`, `CGPoint`, `CGImage`, `CGContext`, `CGPath`. Every custom part needs it. |
| `Foundation` | `URL`, `Data`, `IndexSet`, `Bundle` |
| `AppKit` | `NSView` |
| `CoreVideo` | `CVPixelBuffer` |
| `Metal` | `MTLTexture` |

### The theme at the start

- `.followSystem(day: "light", night: "dark")` follows the system's dark or light setting. `.followSystem()` is the same.
- `.pinned("dark")` always wears that theme.

Mullion ships `dark`, `light`, `dark-contrast` and `light-contrast`. `TokenSet.themeNames` lists every theme the app has. A
name that is not among them is a [mistake](#mistakes), and a release build then wears its usual theme.

The app wears the contrast twin of its theme when the system's "increase contrast" is on, or "more contrast" in the theme
picker.

Users change the theme in the [theme picker](tokens-and-themes.md) (`ThemePicker`) or with "switch theme" in the View menu.
Their choice is kept and wins over `theme`. Your code cannot change the theme while the app runs.

### Settings

Mullion keeps one readable file, `settings.json`, in the user's folder for app data:
`/Users/you/Library/Application Support/hello/settings.json`. An app built with SwiftPM has no bundle id, so the folder has the
program's name.

The file holds:

- the theme and the text size
- the place and size of each window
- the arrangement of each workspace, with its folded, hidden and floating panels
- the user's own shortcut set

Mullion writes it when a setting is chosen, when a window closes and when the app quits, and only if something changed.

A damaged file does not stop the app. If it cannot be read, Mullion sets it aside as `settings.broken.json` and starts with the
defaults. If one entry is wrong, Mullion leaves out that entry and uses the rest. A window that would lie off every screen
opens in the middle of the screen. Such a problem, or a write that fails, is named on the error output and in each window's
status line, with its place in the file, such as `windows.hello` for the window "hello". An app's own line in the status line comes before it.

With `settings` false nothing is read or written. An app run by [the test driver](test-driver.md) keeps settings only if it
is given a scratch folder.

### The menu bar

Mullion builds the menu bar from your [commands](commands.md). The app menu has about, settings (⌘,), hide and quit.
"Settings" opens a window with the theme picker and the shortcuts editor.

## The window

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

The full form is `Window(_ title: String, titleCommand: String? = nil, width: Double? = nil, height: Double? = nil, smallestWidth: Double? = nil,
smallestHeight: Double? = nil, kind: Window.Kind = .main, remember: Window.Remember = .byTitle, onClose: (() ->
Bool)? = nil, note: Reading<String>? = nil, shown: Value<Bool>? = nil,
on: Reading<String?>? = nil, compact: Reading<Window.Compact?>? = nil, padded: Bool = true, _ content, bar:, status:)`. The last three are part
builders (`@Parts`), and `bar` and `status` may be left out.

| Parameter | What it does |
|---|---|
| title | Shown in bold in the title bar and spoken by the screen reader. The window's place is kept under this name. |
| `titleCommand` | The id of a [command](commands.md) that a press on the title runs, such as one that goes back to a start page. The title is then a button to the keyboard and to a screen reader, with the command's name and hint. While the command is off, it is a title like any other and moves the window. |
| `width`, `height` | The starting size in points. One that is left out fits the content when the window opens. Without a width, each text stays on one line. |
| `smallestWidth`, `smallestHeight` | The window cannot be made smaller than this, or than its content needs. |
| `kind` | `.main`, `.tool` for a small window that floats above the app's others, or `.screen` for one [over the whole screen](windows-and-workspaces.md#a-window-over-the-whole-screen). |
| `remember` | `.byTitle` keeps place and size under the title. `.named("document")` keeps them under that name, for a title that changes or windows that share one place. `.off` keeps nothing and opens in the middle of the screen. |
| `onClose` | Runs before the window closes. Answer false to keep it open, for example to ask about unsaved work with a `Dialog`. What the user typed in a field and did not return is taken before it runs. |
| `note` | A short muted text after the title, such as a document's name or "saved 21:14". It follows the reading. |
| `shown` | Only for a window in `windows`: it is open while this is true, and it turns false when the user closes the window. |
| `on` | Only for the kind `.screen`: the `id` of the [other screen](windows-and-workspaces.md#on-another-screen-beside-the-work) it covers while the work goes on where it is. |
| `compact` | While this reads a `Window.Compact`, the window is [small](#a-small-window-for-a-start-page). |
| `padded` | False: the content reaches from the title bar to the status line and from side to side, for example a list beside a page with a line between them. |
| content | The parts of the window, in a column with a gap of `space.4` and padding of `space.6`. |
| `bar` | Your own parts at the end of the title bar, such as a toggle button. |
| `status` | The parts of the status line, side by side. Without any, there is no status line. |

A tool window takes the keyboard only while a part in it needs keys: a field, a list, tree or table, a text that can be
selected, or an open menu. ⌘W and "close window" are for the window you pressed last, so they close a tool window that did not
take the keyboard too. A key typed into another window, or a press there, makes that one the window they close.

### Its size

A size is in whole points, never larger than the screen and never smaller than the content needs. If the content comes to need
more, as with a larger text size or a message that appears, the window grows with it. When the message is gone it gets its own
height back; the height that a larger text size made it take stays. Rows added to a list do not count, because a list scrolls.

- **Give a window with a list a `height`.** Without one, the window fits the rows the list has when it opens. A row added later
  lies below the edge, with no sign that it is there. `Samples/tasks` uses `height: 360`.
- **The kept size wins over your code.** If you change `width` or `height` and see no difference, the size in the settings is
  being used. Give the window `remember: .off` while you work on it, or start it with [the test driver](test-driver.md) and a new `--settings` folder.

### A small window for a start page

```swift
Window(
    "tasks", width: 1000, height: 700,
    compact: page.map { $0 == nil ? nil : .init(width: 480, largestHeight: 600) }
) { … }
```

While `compact` reads something, the window is that wide and as high as its content, up to `largestHeight` and never higher
than the screen. Rows added to a list do count here, until the list scrolls. The title bar stays where it is. The user can move
the window but not resize or zoom it, and `smallestWidth` and `smallestHeight` do not hold.

When it reads nil again, the window goes back to the place and size it had, or the first time to its starting size. Only that size
is remembered, also when the app quits while the window is small. A window in full screen stays as it is until it leaves it.

### The title bar

The title bar is `size.bar` tall. Users drag its free room to move the window. A double-click zooms or minimises, as the
system's setting says.

In the bundled themes the window's frame and round buttons are the system's. A theme whose `window.frame` says `drawn` gives
the window square corners and three square buttons at the end of the bar: minimise, zoom and close. The keys and menu lines are
the same for both. See [Themes](tokens-and-themes.md) for how to ask for it, and
[Windows and workspaces](windows-and-workspaces.md) for what it does.

### The status line

Use the status line for short results ("saved", "3 clips moved"), hints and a few facts. A screen reader is told when it
changes, and the focus stays where it is.

```swift
} status: {
    Hint(said)      // what the control under the pointer will do; `said` when there is none
    Spacer()
    Text(position, rank: .muted)
}
```

It is `size.status` tall, on `color.card`, in `text.small`. [Windows and workspaces](windows-and-workspaces.md) describes
`Hint`.

## Mistakes

A mistake is something your code asks for that cannot be done:

- two commands with one id
- a token or a starting theme that no file gives
- a gap that is no step of the space scale
- a button with `running:` and no `stop:`
- a part other than a panel inside a workspace
- a [dialog](windows-and-workspaces.md#dialog) shown while no press or key of the user is being handled and no window is closing
- a list told to select a place under 0
- an empty state that takes [dragged rows](collections.md#drops) and has no button

A **debug build** stops there, with a message that names the mistake and the line.

A **release build** carries on in the safest way: it ignores the second command, for example. It writes the message and its
place to the error output, and calls `mistake(_:)` on the main thread. The same message is given only once.

```swift
import Mullion

@main
struct Notes: App {
    let problems = ListValue<String>([], undo: false)

    func mistake(_ message: String) { problems.append(message) }

    var window: Window { Window("notes") { Text(problems.count.map { "\($0) mistakes" }) } }
}
```

## The demo

`swift run demo`, in Mullion's own folder, shows every control in every state. To open another page, name it:
`swift run demo -- --page lists`.

The pages are `tokens`, `layout`, `text`, `buttons`, `choices`, `fields`, `keys`, `lists`, `commands`, `shortcuts`, `look`,
`panels`, `messages`, `more`, `own`, `empty` and `hello`. To learn from code, read the samples: the demo uses a few parts of
Mullion that an app cannot.
