# Tokens and themes

What you will have at the end: an app that wears a theme of its own, made from a short theme file over one of the
bundled themes, with colours and sizes of its own under `app.` names that every theme gives, read from Swift by
token; the theme picker for the user; and the text size setting.

Every design value has a name and lives in a tokens file: colours, fonts, text sizes, spaces, sizes, line widths,
durations. No part names a colour or a size. It names a token, and the theme decides.

## A complete app

```swift
import CoreGraphics
import Foundation
import Mullion

/// The app's own names: one colour in every theme, one length for all of them.
let appTokens = """
    { "format": 1, "name": "marks",
      "base": { "app.mark.width": 6 },
      "themes": {
        "dark": { "app.mark": "#3d9bd6" },
        "light": { "app.mark": "#1f5f8a" },
        "dark-contrast": { "app.mark": "#8fd0ff" },
        "light-contrast": { "app.mark": "#0b3a5c" }
      } }
    """

/// A theme of the app's own: the dark theme with another accent.
let dusk = """
    { "format": 1, "name": "dusk", "parent": "dark", "scheme": "dark",
      "color.accent": "#7fd1ff", "color.solid": "#7fd1ff", "color.focus": "#7fd1ff" }
    """

struct Mark: CustomPart {
    func size(in room: CGSize, _ theme: Theme) -> CGSize {
        CGSize(width: 120, height: theme[.sizeRow])
    }

    func draw(_ painter: Painter, in size: CGSize) {
        let wide = painter.theme[Token<Double>("app.mark.width")]
        painter.fill(CGRect(x: 0, y: 0, width: wide, height: size.height), Token<Color>("app.mark"))
        painter.text("marked", at: CGPoint(x: wide + painter.theme[.space3], y: 4))
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(.text, name: "marked") }
}

@main
struct Themed: App {
    var tokens: TokenSet {
        get throws {
            try TokenSet.bundled().adding(appTokens: Data(appTokens.utf8)).adding(theme: Data(dusk.utf8))
        }
    }

    var theme: ThemeChoice { .pinned("dusk") }

    var window: Window {
        Window("themed", width: 480) {
            Heading("a theme of the app's own")
            Mark()
            Button("Main", style: .main) {}
            ThemePicker()
        }
    }
}
```

The window wears `dusk`: the dark theme with a pale blue accent. The mark is drawn in the app's own colour, which
each theme gives. The theme picker lists "follow the system" and the five themes, `dusk` among them; a click wears
another at once, and the choice is kept in the settings, where it wins over `theme` at the next start.

## The tokens file

Mullion bundles `tokens.json`. Its shape:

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

| Key | Holds |
|---|---|
| `format` | A whole number, now 1. A newer one is refused with a clear message. A file without it is broken. |
| `name` | The name of the set, or of the theme in a theme file. |
| `note` | Free text. It is not read. |
| `base` | Names that are the same in every theme: fonts, text sizes, spaces, sizes, lines, motion. In a theme file, only the ones it changes. |
| `themes` | In a full set: each theme by name, with `scheme` and its colours. |
| `parent`, `scheme` | In a file of one theme: the theme it starts from, and `dark` or `light`. Without a `scheme` it takes its parent's. The colours it changes sit beside them by name. |

- **Colours** are `#rrggbb`, `#rrggbbaa`, or `rgba(r, g, b, a)` with r, g and b from 0 to 255 and a from 0 to 1, in
  sRGB.
- **Lengths** are points, **times** milliseconds. Factors and other numbers are plain numbers. `text.steps` is a
  list of four numbers.
- **`motion.ease`** is written `cubic-bezier(x1, y1, x2, y2)`: the two inner points of a cubic Bézier from (0, 0) to
  (1, 1).
- **Words.** `text.case` is `lower` or `as-written`; `window.frame` is `system` or `drawn` (below, "The window's
  frame").
- **An unknown name** is skipped and noted (`TokenSet.notes`). A wrong value makes the file broken.
- **Limits**, the same everywhere: 1 MB, and no byte is read beyond it; values nested at most 8 deep; a text at
  most 4,096 bytes; a name at most 64 characters; a number at most 100,000; at most 100 notes. A name written twice
  in one object is a broken file.

A broken file does not load: the set it was added to stays as it was, and the reader throws a `TokenProblem` with a
plain message and the line.

### The names

| Group | Names (in the file) | In Swift |
|---|---|---|
| font | `font.mono`, `font.prose` | `.fontMono`, `.fontProse` (`Token<String>`) |
| text | `text.small`, `text.body`, `text.title`, `text.prose`, `text.large`, `text.lineheight` | `.textSmall`, `.textBody`, `.textTitle`, `.textProse`, `.textLarge`, `.lineHeightFactor` |
| heading | `text.heading.prefix` (`//`) | `.headingPrefix` (`Token<String>`) |
| space | `space.0` to `space.9` | `.space0`, `.space1`, `.space2`, `.space3`, `.space4`, `.space5`, `.space6`, `.space7`, `.space8`, `.space9` |
| size | `size.bar`, `size.head`, `size.status`, `size.row`, `size.control`, `size.main`, `size.tick`, `size.icon`, `size.target` | `.sizeBar`, `.sizeHead`, `.sizeStatus`, `.sizeRow`, `.sizeControl`, `.sizeMain`, `.sizeTick`, `.sizeIcon`, `.sizeTarget` |
| line | `line.thin`, `line.focus`, `line.icon` | `.lineThin`, `.lineFocus`, `.lineIcon` |
| corner | `radius` (0 in this look; the kit's own parts do not draw with it yet) | `.radius` |
| motion | `motion.fast`, `motion.base`, `motion.slow`, `motion.blink` | `.motionFast`, `.motionBase`, `.motionSlow` |
| colour | see below | `Token<Color>` |

`text.case`, `window.frame` and `scheme` have no token: they are members of `Theme` (below). `text.steps`,
`motion.ease` and `motion.blink` are for the kit's own use, so a theme file sets them and Swift has no name for
them. Lengths, sizes, factors and times are `Token<Double>`.

| Colour | In Swift | What it is for |
|---|---|---|
| `color.bg` | `.bg` | The window. |
| `color.card` | `.card` | Bars, fields and the status line. |
| `color.raised` | `.raised` | Things that float: menus, tooltips, dialogs. |
| `color.track` | `.track` | The empty part of a progress bar or meter. |
| `color.ink` | `.ink` | Text. |
| `color.muted` | `.muted` | Second-rank text: notes, counts, keys, placeholders. |
| `color.off` | `.off` | Text of a control that is off. |
| `color.line` | `.line` | Dividers between areas. |
| `color.edge` | `.edge` | The outline of a control. |
| `color.accent` | `.accent` | The one accent, as text or a thin mark. |
| `color.solid`, `color.on-solid` | `.solid`, `.onSolid` | A filled accent area and the text on it: the main button, the selected row. |
| `color.tint` | `.tint` | A faint accent wash: the pointer over a button, a selected row without focus. |
| `color.focus` | `.focus` | The focus ring. |
| `color.warn`, `color.bad` | `.warn`, `.bad` | A warning and a problem. Always with a word and a mark, never colour alone. |

## The bundled themes

`dark`, `light`, `dark-contrast` and `light-contrast`. By default the app follows the system's dark or light
setting with `light` by day and `dark` by night (`ThemeChoice`, `docs/starting.md`).

**More contrast.** With the system's "increase contrast" setting, or the theme picker's "more contrast" switch, the
app wears the current theme's contrast twin: the theme of the same name with `-contrast` added. A theme without a
twin is corrected for the app only: `color.muted` is moved toward `color.ink` until it reaches 7 to 1 on
`color.bg`, and `color.edge` and `color.line` until they reach 4.5 to 1.

**Switching while the app runs** redraws every window once, with no restart. Two themes that differ only in colours
lay nothing out again.

## A theme of the app's own

A theme file names its `parent` and gives only what it changes: colours by name beside `parent`, and `base` values
such as fonts, sizes or corner rounding:

```json
{ "format": 1, "name": "roomy", "parent": "dark", "base": { "size.row": 32, "radius": 2 } }
```

Add it to the set with `adding(theme:)` (the bytes) or `adding(themeAt:)` (a file, of which at most 1 MB is read),
in `App.tokens`. A theme is checked when it loads: every name present, every colour well formed, and the contrast
floors. A theme that fails the floors still loads: `contrastFailures(in:)` names the pairs, and the theme picker
marks it and names them while it is worn.

**The contrast floors**: 4.5 to 1 for ink, muted, accent, warn and bad on each surface, and for text on a solid; 3
to 1 for `color.edge` and `color.focus`.

### The window's frame

`window.frame` says who draws the frame of every window while the theme is worn. It sits in `base`.

- `system`, the default, and the choice of the four bundled themes: the system's window, with round outer corners
  and the three round buttons at the start of the title bar.
- `drawn`: a window without the system's title bar, so its corners are square, and three square line buttons of
  Mullion's at the end of the bar: minimise, zoom, close. `docs/windows-and-workspaces.md` says what it does.

A theme that asks for it:

```json
{ "format": 1, "name": "square", "parent": "dark", "base": { "window.frame": "drawn" } }
```

```swift
var tokens: TokenSet {
    get throws {
        try TokenSet.bundled().adding(
            theme: Data(#"{ "format": 1, "name": "square", "parent": "dark", "base": { "window.frame": "drawn" } }"#.utf8))
    }
}
var theme: ThemeChoice { .pinned("square") }
```

`Data` needs `import Foundation`. A window keeps its place, its size and what has the keyboard when
the theme changes its frame. A theme worn while a window is in full screen gives it its frame when it leaves full
screen.

## An app's own names

An app adds the values only it needs (clip colours, marks, guides) in a tokens file of its own. Each name starts
with `app.`, with a value in `base`, or a colour in each theme the set has. Mullion checks the file the same way
and serves its names like its own. An app file cannot replace a Mullion name; only a theme can change one.

Add the app's file with `adding(appTokens:)` or `adding(appTokensAt:)` **before** any theme file, so that a theme
file can change the app's names too. A theme added later that does not name an app colour takes its parent's.

Read an app's name with a token of the right kind:

```swift
let mark = Token<Color>("app.mark")
let wide = Token<Double>("app.mark.width")
painter.fill(box, mark)
let points = painter.theme[wide]
```

A token that no file gives is a mistake in app code: a debug build stops at the line that read it. For names that
come from data rather than code, ask `theme.color(named:)`, `theme.number(named:)` or `theme.text(named:)`, which
answer nil.

## In Swift

### TokenSet

Every token and every theme an app can wear.

| Member | What it does |
|---|---|
| `static func bundled() throws(TokenProblem) -> TokenSet` | Mullion's own four themes. |
| `func adding(appTokens data: Data) throws(TokenProblem) -> TokenSet` | Lays an app's tokens file over the set. |
| `func adding(appTokensAt file: URL) throws(TokenProblem) -> TokenSet` | The same, from a file. |
| `func adding(theme data: Data) throws(TokenProblem) -> TokenSet` | Adds one theme from a file of its own. |
| `func adding(themeAt file: URL) throws(TokenProblem) -> TokenSet` | The same, from a file. |
| `var themeNames: [String]` | The themes, in the order the files gave them. |
| `func theme(_ name: String, moreContrast: Bool = false) -> Theme?` | The theme of that name, or nil. With `moreContrast`, its twin, or the corrected theme. |
| `var notes: [TokenProblem]` | What was skipped while reading: names no version of Mullion knows. |
| `func contrastFailures(in name: String) -> [ContrastFailure]` | The pairs of that theme under their floor; empty when it passes. |

Each `adding` returns a new set and leaves the old one as it was. Reading a file is done once, in `tokens` at the
start; that is the one time a file is read on the main thread.

### TokenProblem and ContrastFailure

```swift
do throws(TokenProblem) {
    tokens = try tokens.adding(theme: data)
} catch {
    said.value = "line \(error.line ?? 0): \(error.message)"
}
```

`TokenProblem` (an `Error`): `message`, what is wrong and what to do about it; `line`, the line of the file counted
from 1, or nil when no line fits, such as a file that is too large. A `throws(TokenProblem)` call gives the error
with that type in `catch` when the `do` says so, as `do throws(TokenProblem)` above; a plain `do` gives `any Error`.

`ContrastFailure`: `foreground` (the token of the text or mark, such as `color.muted`), `background` (the token of
the surface behind it), `ratio` (the contrast found, from 1 to 21) and `floor` (4.5 for text, 3 for outlines and
the focus ring).

```swift
for miss in try TokenSet.bundled().contrastFailures(in: "dark") {
    print(miss.foreground, "on", miss.background, miss.ratio, "under", miss.floor)
}
```

### Token

`Token<Value>` names one value and its kind: `Token<Color>`, `Token<Double>` or `Token<String>`. Mullion's own are
its static members (the tables above); an app makes its own with `Token<Color>("app.clip.voice")`. `name` is the
name as the file writes it, such as `space.4`.

### Theme

One set of values for every token, as a part reads it when it draws. A theme is a value and can be read on any
thread. A part gets one in `size(in:_:)`, and the painter has one (`painter.theme`).

| Member | What it is |
|---|---|
| `theme[.accent]`, `theme[.space4]`, `theme[.fontMono]` | A value by token: a `Color`, a `Double` or a `String`. |
| `color(named:)`, `number(named:)`, `text(named:)` | A value by its written name, or nil. |
| `name` | The theme's name, such as `dark`. |
| `scheme` | `Scheme.dark` or `Scheme.light`. The system's own parts, such as the menu bar, follow it. |
| `textCase` | `TextCase.lower` or `TextCase.asWritten`: the token `text.case`. |
| `windowFrame` | `WindowFrame.system` or `WindowFrame.drawn`: the token `window.frame`. |

`Scheme`, `TextCase` and `WindowFrame` are `String` enums: `Scheme(rawValue: "dark")`, `TextCase(rawValue:
"as-written")`, `WindowFrame(rawValue: "system")`.

App code outside a part has no way to ask which theme is worn: the theme reaches a part through `size(in:_:)` and
the painter.

### Color

`Color(red:green:blue:alpha:)`, each part from 0 to 1 in sRGB, `alpha` 1 by default. `red`, `green`, `blue` and
`alpha` can be read and set.

- `over(_ surface: Color) -> Color`: this colour laid over an opaque one, as a see-through wash shows.
- `contrast(with other: Color) -> Double`: the contrast of two opaque colours as WCAG 2 counts it, from 1 to 21.
  Alpha is not looked at; for a see-through colour ask for what the eye gets.

```swift
let wash = theme[.tint].over(theme[.bg])
let readable = theme[.ink].contrast(with: wash) >= 4.5
```

## The theme picker

```swift
Window("look") {
    ThemePicker()
}
```

`ThemePicker()` is a ready-made part: a list of "follow the system" and every theme the app has, each with a sample
of its colours, and a click wears a theme at once. While the app follows the system, two selects name the day theme
and the night theme. Under them are the four text sizes and a "more contrast" switch. A theme's contrast twin is no
row of its own: the switch is the one control for it, and reads "on" while a twin is worn. A theme under the
contrast floors is marked in the list, and while it is worn a note names the pairs. Every choice is kept with the
app's settings.

Every app has it already, without code, in the window that "Settings" (⌘,) opens.

## Text size

The app has a text size setting with four steps, the factors in `text.steps` (0.9, 1, 1.15 and 1.3 in the bundled
themes). It is the app's own, since macOS has no text size setting that apps follow, and the user sets it in the
theme picker. It scales every text size and every `size` token, so rows, bars and controls grow with it; spaces and
line widths stay. There is no public call to set it from code.

## Types on this page

`TokenSet`, `TokenProblem`, `ContrastFailure`, `Token`, `Theme`, `Color`, `Scheme`, `TextCase`, `WindowFrame`,
`ThemeChoice`, `ThemePicker`.

Cost: a token is one text, and reading it from a theme is one lookup by name for an app's own name, none for the
kit's. A set holds about 60 values for each theme. A theme switch on a window of 1,000 controls takes
7.9 ms in a debug build and 4.7 ms in an optimised one, inside one frame.
