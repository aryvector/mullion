# Mullion

Mullion is a kit for writing native macOS apps in Swift. You say what is in a window, in a few lines. Mullion draws
it, gives it a theme, and makes it work from the keyboard and with a screen reader.

<img src="docs/samples/timer.png" width="250" alt="A kitchen timer in cream and tomato red, with a round dial that reads 25:00."> <img src="docs/samples/habits.png" width="330" alt="A week of habits in soft greens, a grid of squares with ticks."> <img src="docs/samples/console.png" width="430" alt="A text console in amber on black, with square window buttons.">

These three are small apps in [Samples](Samples/README.md). There are ten, each with its picture.

- **It is light.** A window nobody touches uses next to no processor time. The smallest Mac it is made for is a
  MacBook Air with 8 GB of memory. Its speed and
  memory were measured on a faster Mac, not yet on such an Air.
- **It has what an app needs.** Buttons, fields, sliders, lists, trees, tables, menus and undo. Panels the user can
  move. A search that finds every action by its name. An editor for the keys.
- **It changes its look with a theme.** A theme sets the colours, fonts and sizes. Four are inside, and one of your own
  is a short text file.
- **It needs nothing else.** macOS 27, Swift 6.2 or newer, and no other package.

Choose SwiftUI instead if your app must run on an older macOS or on an iPhone, or should look like the system's own
apps.

This is version 0.1.2. Until 1.0, a new version may change how things are called.

## A small window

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

That is the whole program. It draws this, in the dark and in the light theme:

<img src="docs/hello-dark.png" width="360" alt="A dark window titled hello, with a heading say hello, a text field labelled your name that holds the word world, a lime button labelled greet with the return sign, and a status line that says hello, world."> <img src="docs/hello-light.png" width="360" alt="The same window in the light theme: a pale window with dark text, a dark green focus ring round the field that holds the word world, a dark green button labelled greet, and the status line hello, world.">

You wrote no code for any of this, and it works:

- The window follows the system's dark or light setting, and its setting for more contrast.
- Tab moves between the field and the button, and a ring shows where you are.
- Return takes the text and presses the main button.
- A screen reader says "your name, text field" and "greet, button".
- The window comes back in the same place and size the next time.

The names on screen are in lower case because the bundled themes ask for it; `verbatim: true` leaves a text as it was
typed. A theme of your own can keep the capitals.

The pictures were drawn by the program itself, out of sight, so the system's three round window buttons are missing
from them. [The test driver](docs/test-driver.md) shows how to make the same ones.

## Make your first app

You need macOS 27 and a Swift toolchain of version 6.2 or newer.

**1. Put a copy of this repository beside a new folder for your app.**

```
/Users/you/work/
├─ mullion/                 this repository
└─ hello/                   your app
   ├─ Package.swift
   └─ Sources/hello/Hello.swift
```

**2. Write `Package.swift`.**

```swift
// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "hello",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(path: "../mullion")
    ],
    targets: [
        .executableTarget(
            name: "hello",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/hello"
        )
    ]
)
```

**3. Put the small window above into `Sources/hello/Hello.swift`.**

**4. Run it, inside `hello/`.**

```
swift run hello
```

The first build takes longer, since it builds Mullion too.

If something does not build:

- Do not call your file `main.swift`. Swift does not allow `@main` in a file of that name.
- Keep the line `platforms: [.macOS("27.0")]`. Mullion needs macOS 27, so your app has to ask for it too.
- If your copy of this repository is in a folder with another name, tell Swift its real one:
  `.package(name: "mullion", path: "../the-other-name")`.

To use the repository's address in place of a folder, write
`.package(url: "https://github.com/aryvector/mullion.git", from: "0.1.2")`.

## See it run

**The samples** are ten small apps, each in a style of its own. [Samples/README.md](Samples/README.md) shows them
all. To start one, from this repository's folder:

```
swift run --package-path Samples/timer
```

**The demo** shows every control in every state:

```
swift run demo
```

It opens on one page. For another one, name it: `swift run demo -- --page lists`. The pages are `tokens`, `layout`,
`text`, `buttons`, `choices`, `fields`, `keys`, `lists`, `commands`, `shortcuts`, `look`, `panels`, `messages`,
`more`, `own`, `empty` and `hello`. Learn from the samples and not from the demo's code: the demo uses a few parts
of Mullion that an app cannot.

## Five ideas

Everything in Mullion is one of these five things:

| Idea | What it is |
|---|---|
| **Part** | Something on screen: a window, a row, a button. Parts sit inside parts. |
| **Value** | A box that holds one piece of state. When it changes, what shows it is drawn again. |
| **Command** | An action with a name, a key and a hint. |
| **Token** | A design value with a name, such as `color.accent` or `space.4`. A theme is a set of them. |
| **Surface** | Where parts are drawn. Mostly a window. It can also be a picture, such as a title card in a video. |

Two rules follow from them:

- **A part holds no look.** It names a token, and the theme decides the colour or the size.
- **A part holds no hidden state.** What it shows comes from values.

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

## The documentation

New here? Read the first three pages, then the ones you need. Each page starts with a program or a part that works.

| Page | What it covers |
|---|---|
| [Starting](docs/starting.md) | The app, its window, the settings that are kept |
| [Layout](docs/layout.md) | Columns, rows, grids, splits, scrolling, sizes and space |
| [Values](docs/values.md) | State, lists and undo |
| [Text and marks](docs/text-and-marks.md) | Text, headings, icons, pictures, and translating an app |
| [Controls](docs/controls.md) | Buttons, fields, choices, sliders and all the others |
| [Collections](docs/collections.md) | Lists, trees and tables |
| [Commands](docs/commands.md) | Actions, keys, the menu bar and command search |
| [Windows and workspaces](docs/windows-and-workspaces.md) | More windows, panels, tabs, messages and dialogs |
| [Your own part](docs/custom-parts.md) | Drawing a part yourself |
| [Tokens and themes](docs/tokens-and-themes.md) | Colours, fonts, sizes, and a theme of your own |
| [Accessibility and right-to-left](docs/accessibility.md) | What Mullion does by itself, and what your app must give |
| [The test driver](docs/test-driver.md) | Running an app from a script: clicks, keys and pictures |
| [Resources](docs/resources.md) | What each part costs in memory and time |

[CHANGELOG.md](CHANGELOG.md) says what changed between versions and what is known not to work yet.

Mullion follows a written spec, [SPEC.md](SPEC.md), at spec version 1.0, draft, 2026-12-22.
[CONTROLS.md](CONTROLS.md) describes every control. Where Mullion does less than the spec asks, or a thing was not
tried, the spec says so in its "As built" lines.

## Licence

Mullion is under the MIT licence: see [LICENSE](LICENSE).

The font inside it, JetBrains Mono, has a licence of its own, the SIL Open Font License 1.1: see
[fonts/OFL.txt](fonts/OFL.txt).
