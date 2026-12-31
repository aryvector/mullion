# Mullion: the spec

Spec version 1.0, draft, 2026-12-22.

This is how Mullion is built and what it promises. To learn how to use it, start with [the docs](docs/starting.md). Every
control is described in [CONTROLS.md](CONTROLS.md).

You describe a window in a few lines. Mullion draws it, applies a theme, and makes it work from the keyboard and with a
screen reader. It has to be cheap to run first, and good-looking second.

```mermaid
flowchart LR
    A[your app<br>parts, values, commands] --> M[Mullion]
    T[tokens.json<br>and a theme] --> M
    M --> W[a window on screen]
    M --> V[a picture or a<br>frame of video]
```

The sections keep their numbers, because comments in the code name them. Those comments quote the
[longer spec of version 0.1.2](https://github.com/aryvector/mullion/blob/v0.1.2/SPEC.md).

## 1. A small window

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

<img src="docs/hello-dark.png" width="360" alt="A small dark window titled hello, with a heading say hello, a text field labelled your name that holds the word world, a lime button labelled greet with the word return, and a status line that says hello, world."> <img src="docs/hello-light.png" width="360" alt="The same window in the light theme.">

Mullion turns that program into a tree of parts:

```mermaid
flowchart TD
    W[window hello] --> T[title bar]
    W --> C[column]
    W --> S[status line]
    C --> H[heading]
    C --> F[text field]
    C --> B[button]
    S --> X[text]
    F <-.reads and writes.-> N[(value: name)]
    B -.reads.-> N
    B -.sets.-> L[(value: line)]
    L -.shows in.-> X
```

## 2. A slightly bigger one

[Samples/tasks](Samples/tasks/Sources/tasks/Tasks.swift) adds a list and two commands. "Remove" is written once, as a command.
Mullion makes the button, the menu line and the key from it, and turns all three off while no task is selected.

## 3. Five ideas

| Idea | What it is |
|---|---|
| **Part** | Something on screen: a window, a row, a button. |
| **Value** | A box that holds one piece of state. |
| **Command** | An action with a name, a key and a hint. |
| **Token** | A design value with a name, such as `color.accent`. A theme is a set of them. |
| **Surface** | What parts are drawn on: a window or a picture. |

```mermaid
flowchart LR
    K[command] -->|changes| V[value]
    V -->|redraws| P[part]
    P -->|runs| K
    T[token] -->|gives the look| P
    P -->|is drawn on| S[surface]
```

A part holds no look and no hidden state. Its look comes from tokens, and what it shows comes from values.

## 4. App and windows

An app owns its windows, commands, theme and menu bar. It quits when its last window closes, unless it says otherwise.

| | |
|---|---|
| **Windows** | A main window, or a small tool window that floats above the others. Each has its own focus and undo history. |
| **Place and size** | Kept between runs. A window never gets smaller than its content needs, or larger than the screen. |
| **Whole screen** | A further window can cover the whole screen with one thing to look at, such as a video. Escape closes it. Or it covers another screen, beside the work, and leaves the keyboard where it is. |
| **Small** | A window can be small for as long as the app says so, such as on a start page: as high as its content, and not remembered. |
| **Frame** | The system's, or one drawn by Mullion with square corners. The theme decides, and both do the same things. |
| **Menu bar** | The system's own, built from the app's commands: a menu for each group, or the menus and submenus the app arranges. |
| **Settings** | One readable file, `settings.json`. A file that cannot be read is set aside, and the app starts with its defaults. |

## 5. Layout

Parts ask for a size, and the part around them gives each one a box. An app never places a part by its coordinates.

| Part | What it does |
|---|---|
| `Column`, `Row`, `Grid` | Stack parts, put them side by side, or line them up in both directions. A row can go on in the next line where its width ends. |
| `Form` | A column of fields: the names stand in one column, as wide as the widest of them or as the app says, and the fields start one under the other. |
| `Split` | Areas with a line between them that the user drags. |
| `Stack` | Parts on top of each other. |
| `Scroll` | Shows a part of something bigger. |
| `Switcher` | Shows other parts for each state of a value. |
| `Spacer`, `Rule` | Takes the free room. Draws a dividing line. |

On each axis a part has one of three wishes: `hug` its content, `fill` the free room, or a `fixed` size.

```mermaid
flowchart LR
    A[a fixed part<br>gets its size] --> B[a hugging part gets its content's size] --> C[filling parts share what is left]
```

Gaps come from the space scale. Each part is measured once and placed once, however deep it lies. A part that wraps
is measured again only where its row has less room for it than it was measured for. In a right-to-left language the window is
mirrored without a change to the app.

## 6. Values

State reaches the screen through values and in no other way.

```mermaid
flowchart LR
    A[a value is set] --> B{is it<br>different?}
    B -- no --> N[nothing happens]
    B -- yes --> C[changes are gathered until the next frame]
    C --> D[only the parts that show it are redrawn]
```

- `Value` holds one thing. `ListValue` holds a list, and says which rows changed. `map` makes a value from another.
- Values are read and written on the main thread.

**Undo.** Mullion notes every value a command changes, except those made with `undo: false`. The changes are one step,
named after the command. What a plain button or a field changes is no step. An app that keeps its own steps is told when a drag on
a slider or a number field starts and ends, so that it can make one of it.

```mermaid
flowchart LR
    A[a command runs] --> B[the old values<br>are noted] --> C[one undo step]
    C -->|"⌘Z"| D[the old values<br>come back]
    D -->|"⇧⌘Z"| C
```

A window keeps 200 steps unless the app sets another number. What a command does outside values, such as writing a file, is
not undone.

## 7. Commands and keys

You write a command once, and it shows up wherever it belongs:

```mermaid
flowchart LR
    C[command<br>task.remove] --> B[button]
    C --> M[menu bar and right-click menus]
    C --> S[command search]
    C --> K[shortcuts editor]
    C --> H[tooltip and<br>status line hint]
```

A key press goes to the first of these that has a use for it:

```mermaid
flowchart LR
    K[key press] --> F[the focused part] -- no use --> P[its panel] -- no use --> W[the window] -- no use --> A[the app] -- no use --> N[nothing happens]
```

- A command can be off. Its controls are then greyed out, and command search says why.
- An app can take commands away for a time, as for a simpler view of itself. They are then in no menu, not in the search, and
  their keys do nothing.
- A command can last while its key is down, and end as it comes up or the window loses the keyboard.
- Users can change any key. Two commands on one key are reported, and keys that macOS keeps are refused with the reason.
- Undo, copy and paste, close, quit, settings, command search and moving between panels come with Mullion. An app can rename
  them, change their keys or remove them.

## 8. Panels and workspaces

A panel is a titled area of a window. A workspace is a named arrangement of panels, with a tab in the title bar.

<img src="Tests/MullionTests/Pictures/panels-dark.png" width="720" alt="A window titled mullion demo with a layout button and three workspace tabs, edit, design and export. Below, three panel areas divided by lines: kinds and the folded themes on the left, stage and motion as tabs in the middle, parts on the right.">

```mermaid
flowchart TD
    W[window] --> A[workspace: design]
    W --> B[workspace: export]
    A --> S[split]
    S --> P1[panel: kinds]
    S --> T[tabs]
    S --> P2[panel: parts]
    T --> P3[panel: stage]
    T --> P4[panel: motion]
```

Users can fold, resize, move, stack, float and hide panels, by pointer or by keyboard. The layout menu lists every panel, so a
hidden one can always be found, and it can reset the workspace. A panel that is folded, hidden or behind another tab does no
work. The app can name the tab in front with a value.

A page stands among the workspaces and shows any parts, as a window without workspaces does: a start page. It has no tab and no
panels. Workspaces can wait for a value, such as a document that is open: until then the title bar has neither their tabs nor the
layout button, and the commands that go to one or arrange it are off.

## 9. Tokens and themes

Every colour, font, size and duration has a name and lives in [tokens.json](tokens.json). No code holds one.

```json
{
  "format": 1, "name": "harbour", "parent": "light",
  "color.accent": "#0b5c94", "base": { "space.4": 10 }
}
```

A theme gives only what it changes: colours by name, everything else inside `base`. The rest comes from its parent.

```mermaid
flowchart LR
    A["Mullion's tokens"] --> B["plus the names<br>of your app"] --> C[plus a theme] --> D{every value<br>well formed?}
    D -- yes --> E[the theme is used]
    D -- no --> F[the present theme stays, and the problem is named]
```

Four themes come with Mullion: `dark`, `light`, and a twin of each with more contrast.

```mermaid
flowchart LR
    U{is a theme<br>chosen?} -- yes --> T[that one]
    U -- no --> S{is the system<br>dark or light?}
    S -- light --> L[light]
    S -- dark --> D[dark]
    T --> C{more contrast<br>asked for?}
    L --> C
    D --> C
    C -- yes --> X[its contrast twin]
    C -- no --> Y[as it is]
```

Text must reach a contrast of 4.5 to 1, and outlines and the focus ring 3 to 1. A theme below that still loads, and the app is
told which colours fail.

## 10. Text and words

- Every text an app shows can be translated. The text in the code is its key in the table.
- Text the user typed is never changed or translated.
- Controls and data use JetBrains Mono, which comes with Mullion. Longer text to read uses Georgia, which comes with macOS. A
  theme can name other fonts that are on the Mac.
- Light letters on a dark ground look thinner than dark letters on a light one. So a theme with the scheme `dark` sets plain
  JetBrains Mono in its medium weight, and one with the scheme `light` in its regular one. Every letter is as wide in both.
- Text that does not fit is cut with "…". The tooltip and the screen reader give all of it.
- Users can choose one of four text sizes, and the controls grow with the text.
  An app can name the size that is its 100%, and its own sizes grow too where their names begin with `app.size.`.

## 11. Drawing your own part

A part of your own answers five questions:

1. How big do you want to be?
2. What do you look like?
3. What is under this point?
4. What do you do with this key, click or gesture?
5. What does a screen reader say?

It draws only when it is asked, and only the area that changed. Something that moves, such as a playhead, has a layer of its own,
so that nothing under it is drawn again. The last question has no default: without an answer the part does not compile.

## 12. Blocks

A block draws the same parts into a picture. That is how a title card in a video can look exactly like the app.

```mermaid
flowchart LR
    A[parts and a theme] -->|main thread| B[block:<br>a fixed snapshot]
    B -->|any thread| C[pixel buffer]
    B -->|any thread| D[Metal texture]
```

A block has no clock and takes no input. The same block at the same time gives the same pixels. A block can have a transparent
background, to lie over footage.

## 13. Accessibility

- Every control gives a screen reader its role, name and value.
- Everything works from the keyboard. Whatever a drag does, a key, a command or a typed value does too.
- The focus always shows.
- Colour is never the only sign. A problem has a word and a mark as well.
- With "reduce motion" on, nothing slides, fades or blinks.

## 14. Messages

Mullion has no toasts. A message appears where the work is, and stays until it is dealt with.

```mermaid
flowchart TD
    Q{what is there to say?} --> A[what a control will do] --> A1[hint in the status line]
    Q --> B[something is running] --> B1[progress, where it was started]
    Q --> C[something is done] --> C1[status line]
    Q --> D[a warning or a problem] --> D1[message beside what it is about]
    Q --> E[nothing is here yet] --> E1[empty state that says what to do]
    Q --> F[a choice that cannot be undone] --> F1[dialog]
```

## 15. Resources

- An idle window draws nothing and runs no timer. Only a text cursor may blink.
- The cost follows what is visible. A list of 100,000 rows makes only the rows in view.
- A window is drawn as many small layers, and a change redraws only the ones it touches.
- The main thread never waits for a file, a picture or a font once the app has started.
- Every cache has a limit, and gives memory back when the system is short of it.

Tests hold these limits, among others:

| What | Limit |
|---|---|
| Memory of an app with one empty window | 24 MB |
| Memory per simple control | 16 KB |
| Start to the first frame of the small window | 200 ms |
| Drawing one changed control | 1 ms |
| Changing the theme with 1,000 controls | 8.3 ms, one frame |
| One scrolled frame of a list of 100,000 rows | 2 ms |
| An idle window, processor time in 60 seconds | 30 ms |

They were measured on a faster Mac than the MacBook Air with 8 GB they are meant for. [Resources](docs/resources.md) has the
numbers for each part.

## 16. When something goes wrong

```mermaid
flowchart LR
    A[a mistake in<br>your code] --> B{which build?}
    B -- debug --> C[the app stops and names the line]
    B -- release --> D[the app carries on and is told]
    E[a damaged file] --> F[a plain message,<br>and nothing else changes]
```

Files are treated as hostile: every length and value is checked. Settings are written to a new file that then replaces the old
one. Mullion does not use the network.

## 17. What is public, and versions

[public-api.txt](public-api.txt) lists everything an app may use. A build whose list differs from it fails. Versions follow semantic
versioning, with a git tag and a line in the [changelog](CHANGELOG.md) for each. Until 1.0, names may still change.

## 18. Tests

| Test | What it checks |
|---|---|
| Pictures | Every control, in every state and theme, against a reference picture |
| Behaviour | Every key and pointer action |
| Screen reader | Role, name, value and order. The tests read what a screen reader is given. VoiceOver itself was not tried. |
| Tokens | The contrast of every theme, and that no look is written in code |
| Resources | The limits of section 15, and an hour's run that must end with no more memory than it began with |
| Damaged files | Every file reader |
| Demo and samples | The demo shows every control. The ten samples build on every change. |

## 19. The Mac library

Mullion is one Swift package with one module and no dependencies. It needs macOS 27, the only system it was tested on.

```mermaid
flowchart TD
    A[your app] --> B[parts, values and commands]
    B --> C[layout and painter]
    C --> D[small system layers]
    B --> E["the system's text entry, menu bar,<br>window frame and screen reader link"]
```

Mullion draws its own controls and leaves the rest to macOS. Text fields therefore have dictation, spelling and input methods for
other languages.

## 20. The Windows library

It does not exist yet. The plan is a second library with the same parts, tokens and behaviour, written for Windows.

## 21. Not there yet

- Dragging something out to another app, printing and a date picker.
- Not tried: VoiceOver itself, a real trackpad, and keyboards other than the US one.

The [changelog](CHANGELOG.md) lists what is known not to work.

## 22. Changing Mullion

```mermaid
flowchart LR
    A[change the spec] --> B[write a test<br>that fails] --> C[change the code] --> D{tests and<br>limits hold?}
    D -- no --> C
    D -- yes --> E[line in the<br>changelog]
```

- No colour, size or duration in code.
- No dependencies and no network use.
- A control is finished when it has a role, a name, a value, its keys and its tests.
- A failing test is never switched off.

## 23. The test driver

Any Mullion app in a debug build can be run from a script. It works on the app's own windows, out of sight, and never moves the
real pointer.

```mermaid
sequenceDiagram
    participant S as your script
    participant P as pipe
    participant A as the app
    S->>P: click 100 60
    P->>A: click 100 60
    A->>A: handles it like a real click
    A-->>S: ok, in the answers file
```

Places are points from the top left corner of the window, title bar included. A command that is written wrongly is answered
with `error` and its right form.

| Command | What it does |
|---|---|
| `[double] click <x> <y> [right] [keys]` | Clicks, with held keys such as `⌘⇧`. |
| `move <x> <y>` | Moves the driver's pointer. |
| `key <keys>` | Presses a key, such as `⌘K`, `space` or `⇧←`. |
| `drag <x1> <y1> <x2> <y2> [keys]` | Presses, moves and lets go. |
| `scroll <dx> <dy> [keys]` | Scrolls where the driver's pointer is. |
| `gesture magnify <amount> <x> <y>`, `gesture smart <x> <y>`, `gesture swipe <left, right, up or down>` | Makes a trackpad gesture. |
| `files <x> <y> "<path>" ["<path>" ...]` | Drags files in from another app and lets them go there. |
| `text "<characters>"` | Types into the part with the focus. |
| `shot <path>` | Saves a picture of the window, as it is on the screen, as a PNG file. |
| `stale` | Lists where the screen shows something else than the window drawn anew. |
| `tree` | Lists what a screen reader is given: roles, names, values and places. |
| `wait` | Answers when everything that changed is drawn. |
| `stats` | Gives counters, memory and processor time. |
| `quit` | Ends the app. |
| `window <title>` | Chooses the window for the next commands. |
| `size <width> <height>` | Resizes the window's content. |

[The test driver](docs/test-driver.md) shows how to start an app this way.

## Licence

Mullion is under the [MIT licence](LICENSE). JetBrains Mono is under the [SIL Open Font License 1.1](fonts/OFL.txt).
