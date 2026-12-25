# Mullion

Mullion is a kit for writing native macOS apps in Swift. You describe a window in a few lines of parts, values and
commands. Mullion draws it in one look, themes it, makes it work from the keyboard and with a screen reader, and
keeps it cheap to run: a window nobody touches uses next to no processor time.

- **What it is:** one Swift package with one module, `Mullion`, version 0.1.0. It needs macOS 27 and nothing beyond
  what macOS ships.
- **How to add it:** `.package(path: "../mullion")` for a checkout beside your app, or the repository's address
  `from: "0.1.0"`, then the product `Mullion` in your target ("Adding it to a package", below).
- **What it is meant for:** a MacBook Air with 8 GB of memory is the smallest Mac it is made to run well on.
  Every part has a budget of memory and time (`docs/resources.md`); the budgets were measured on a faster Mac,
  not on such an Air.
- **Licence:** MIT (`LICENSE`). The bundled font, JetBrains Mono, is under the SIL Open Font License 1.1
  (`fonts/OFL.txt`).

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
            // verbatim: the line holds what the user typed, which must not be re-cased
            Text(line, verbatim: true)
        }
    }
}
```

The program has no other code. It is the sample `Samples/hello` of this repository. The status line shows the
user's own text, so it is written `verbatim: true`: such a text is not looked up in the strings table and not
re-cased (`docs/text-and-marks.md`). This is what it draws in the `dark` and the `light` theme:

<img src="docs/hello-dark.png" width="360" alt="A dark window titled hello, with a heading say hello, a text field labelled your name that holds the word world, a lime button labelled greet with the return sign, and a status line that says hello, world."> <img src="docs/hello-light.png" width="360" alt="The same window in the light theme: a pale window with dark text, a dark green focus ring round the field that holds the word world, a dark green button labelled greet, and the status line hello, world.">

### How the pictures were made

Both were drawn offscreen by the built program, through the test driver of a debug build (`docs/test-driver.md`).
For the light one, from this repository's folder:

```
swift build --package-path Samples/hello
mkdir -p /Users/you/scratch/light
echo '{"format": 1, "theme": "light"}' > /Users/you/scratch/light/settings.json
mkfifo /Users/you/scratch/hello.pipe
Samples/hello/.build/debug/hello --drive /Users/you/scratch/hello.pipe \
    --answers /Users/you/scratch/hello.answers --settings /Users/you/scratch/light --still &
```

- `--drive` takes a named pipe made with `mkfifo`; the app reads its commands from it.
- `--answers` takes the path of a plain file; the app writes one answer for each command into it.
- `--settings` takes a folder. A `settings.json` in it is read at the start, here only to choose the theme.
  Without the argument a driven app reads and keeps no settings.
- `--still` stops the window's clock, so that a picture is the same whenever it is taken.

Then the commands, one a line, each written to the pipe:

```
echo 'wait' > /Users/you/scratch/hello.pipe
echo 'key tab' > /Users/you/scratch/hello.pipe
echo 'text "world"' > /Users/you/scratch/hello.pipe
echo 'key return' > /Users/you/scratch/hello.pipe
echo 'shot /Users/you/scratch/hello-light.png' > /Users/you/scratch/hello.pipe
echo 'quit' > /Users/you/scratch/hello.pipe
```

They may all be sent at once: the app takes them one after the other. The quotes of `text` are not typed; they
only hold the text. Each answer is one line of the answers file: `ok`, or `error` and the reason in words; `shot`
adds the picture's size in pixels, as `ok 720x364`. The `shot` path ends in `.png`; a path that does not start
with `/` counts from the folder the app was started in, and the folder must exist. The dark picture is made the
same way with `"dark"`. The title bar's three round buttons are the system's, so they are not in such a picture.

What you get with no code of your own: dark and light themes that follow the system, and a pair of more contrast;
tab and shift-tab between the field and the button with a visible focus ring; return in the field takes the text
and presses the main button; the screen reader hears "your name, text field" and "greet, button"; the window keeps
its place and size between runs; lowercase labels, sharp corners and spacing, all from the theme.

## Five ideas

Everything in the kit is built from five ideas:

- **Part**: anything on screen, a window, a row, a button. Parts form a tree.
- **Value**: a box holding one piece of state. Parts watch it.
- **Command**: a named action with a key, a hint and an on/off state.
- **Token**: a named design value, such as `color.accent` or `space.4`. A theme is a set of them.
- **Surface**: where parts are drawn, a window on screen or a frame of video.

Two rules follow. Parts hold no look: a part names a token, never a colour or a size, and the theme decides. Parts
hold no hidden state: what a part shows comes from values, so a change of the value is followed by the part.

```mermaid
flowchart LR
    A[your app<br>parts, values, commands] --> M[Mullion]
    T[tokens.json<br>+ a theme] --> M
    M --> W[a window on screen]
    M --> V[a frame of video<br>blocks]
```

One command shows up in every place it belongs:

```mermaid
flowchart LR
    C[Command<br>task.remove] --> B[button: name and key]
    C --> M[menu bar and right-click menus]
    C --> S[command search]
    C --> K[shortcuts editor]
    C --> H[tooltip and status line hint]
```

## What it needs

- macOS 27. Nothing older is supported.
- Swift 6: a toolchain that reads `swift-tools-version: 6.2`. A newer toolchain is fine.
- No dependencies beyond what macOS ships. The font, JetBrains Mono, is inside the package.

## Adding it to a package

An app is a SwiftPM package with an executable target. Mullion is added either from a checkout that lies beside the
app's folder:

```swift
.package(path: "../mullion")
```

or from its repository, at version 0.1.0 or later:

```swift
.package(url: "<address of the repository>", from: "0.1.0")
```

The full `Package.swift` of a small app, with the checkout beside it:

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

- `platforms: [.macOS("27.0")]` is required: Mullion itself needs macOS 27, and a package that depends on it must
  not ask for less.
- `package: "mullion"` is the package's identity: the name of the folder the path leads to, or the last part of
  the address without `.git`, in small letters. If your checkout's folder has another name, give the package its name,
  as the samples in `Samples/` do: `.package(name: "mullion", path: "../..")`.
- No Swift setting is needed. Tools version 6.2 builds in the Swift 6 language mode with its strict concurrency
  checks, which is what Mullion is written for. Mullion's own targets add `.treatAllWarnings(as: .error)`; an app
  may add the same with `swiftSettings: [.treatAllWarnings(as: .error)]`, but does not have to.
- Put the program in `Sources/hello/Hello.swift`. Do not call the file `main.swift`: a file of that name may not
  hold a type marked `@main`.

The folders, side by side:

```
/Users/you/work/
├─ mullion/                 a checkout of this repository
└─ hello/
   ├─ Package.swift
   └─ Sources/hello/Hello.swift
```

Then, inside `hello/`:

```
swift run hello
```

The first build compiles Mullion as well. A debug build (the default of `swift build` and `swift run`) holds the
test driver and stops at a mistake in app code (`docs/starting.md`, "Mistakes"); `swift build -c release` holds
neither.

## The demo

The repository has a demo app that shows every control in every state:

```
swift run demo
```

It starts on the page of the theme that is worn. Another page is chosen when it starts, for example `swift run demo
-- --page lists`. The pages are `tokens`, `layout`, `text`, `buttons`, `choices`, `fields`, `keys`, `lists`,
`commands`, `shortcuts`, `look`, `panels`, `messages`, `more`, `own`, `empty` and `hello`. The key T takes the next
text size on every page but `empty` and `hello`. The demo's code is in `Demo/demo/`. It uses a few parts of the
package that are not public (its `main()` and the pages that show the worn theme); an app cannot, and does not need
to.

## The samples

Three small apps in `Samples/`, each a package of its own that uses this checkout. Build and run one from this
repository's folder:

```
swift build --package-path Samples/tasks
Samples/tasks/.build/debug/tasks
```

or, inside its folder, `swift run`.

| Sample | What it shows |
|---|---|
| `Samples/hello` | The small window above: a field, a button and a status line. |
| `Samples/tasks` | A list of tasks in a panel, two commands with their hints and undo, and the status line's hint. |
| `Samples/panels` | Two workspaces of panels, a slider, a part the app draws itself that follows it, and a block made again from it. |

## The documentation

Read the pages in this order the first time. Each starts with a program or a part that works, then gives the
reference.

| Page | What it covers |
|---|---|
| [Starting](docs/starting.md) | The app, the window, the status line, themes at start, the settings that are kept, mistakes |
| [Layout](docs/layout.md) | Column, row, grid, split, stack, scroll, spacer, rule; wishes, smallest and largest, padding; your own composed part |
| [Values](docs/values.md) | `Value`, `ListValue`, `Reading`, `map`, undo |
| [Text and marks](docs/text-and-marks.md) | Text, heading, key chip, icon, picture; the strings table and case |
| [Controls](docs/controls.md) | Every control: buttons, tick box, choice, switch, select, menu, the fields, slider, progress, meter |
| [Collections](docs/collections.md) | List, tree and table: rows, selection, sorting, editing, moving, drops |
| [Commands](docs/commands.md) | Commands, the menu bar, keys, shortcut sets, command search, the shortcuts editor |
| [Windows and workspaces](docs/windows-and-workspaces.md) | Further windows, panels, tabs, workspaces, tool strip, status line and hint, messages, empty states, dialogs |
| [Your own part](docs/custom-parts.md) | `CustomPart`, `Painter`, `Input`, `ReaderItem`, `Follow`, `Mover`, `Hosted`, `Block` |
| [Tokens and themes](docs/tokens-and-themes.md) | `tokens.json`, an app's own tokens and themes, `Token`, `Theme`, `Color`, the theme picker, text size |
| [Accessibility and right-to-left](docs/accessibility.md) | What the kit does by itself, what an app must give |
| [The test driver](docs/test-driver.md) | Driving a debug build from a pipe: clicks, keys, gestures, pictures, the accessibility tree |
| [Resources](docs/resources.md) | What each part costs, and the rules and budgets behind it |

What changed between versions is in [CHANGELOG.md](CHANGELOG.md).

## Spec

Mullion follows its spec, `SPEC.md` in this repository, at spec version 1.0, draft, 2026-12-22. `CONTROLS.md`
describes every control in the same words. Where the Mac library falls short of the spec, or a thing was not
tried, the spec says so in its "As built" lines, and these pages say so too.

## Licence

Mullion is under the MIT licence: see `LICENSE`.

The font in `fonts/`, JetBrains Mono, is not under the MIT licence. It is under the SIL Open Font License, version
1.1, whose text is in `fonts/OFL.txt`.
