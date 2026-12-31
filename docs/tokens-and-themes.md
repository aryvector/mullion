# Tokens and themes

Every colour, font, size, space, line width and duration has a name, called a token. Parts ask for a token, and the
theme gives its value. To change how an app looks, give it a theme.

```swift
let dusk = """
    { "format": 1, "name": "dusk", "parent": "dark", "scheme": "dark",
      "color.accent": "#7fd1ff", "color.solid": "#7fd1ff", "color.focus": "#7fd1ff" }
    """

// In your App:
var tokens: TokenSet {
    get throws { try TokenSet.bundled().adding(theme: Data(dusk.utf8)) }
}
var theme: ThemeChoice { .pinned("dusk") }
```

This app wears the dark theme with a pale blue accent. `Data` needs `import Foundation`.

## The bundled themes

Mullion comes with `dark`, `light`, `dark-contrast` and `light-contrast`. By default an app follows the system, with
`light` by day and `dark` by night. [Starting](starting.md) describes `ThemeChoice`.

Switching themes redraws every window once, with no restart. Themes that differ only in colours lay nothing out again.

**More contrast.** With the system's "increase contrast" setting, or the theme picker's "more contrast" switch, the app
wears the theme's contrast twin: the theme of the same name with `-contrast` added. Without a twin, Mullion corrects
the theme for this app only. It moves `color.muted` toward `color.ink` until it reaches 7 to 1 on `color.bg`, and
`color.edge` and `color.line` until they reach 4.5 to 1.

## Make a theme

A theme file names its `parent` and gives only what it changes. Colours sit beside `parent`. Fonts, sizes and other
values go in `base`:

```json
{ "format": 1, "name": "roomy", "parent": "dark", "base": { "size.row": 32, "size.control": 28 } }
```

Add it in `App.tokens`, with `adding(theme:)` for bytes or `adding(themeAt:)` for a file.

A theme file lies beside your code, as `Sources/hello/clay.json`, and `Package.swift` names it: `resources:
[.process("clay.json")]` in the target, after `dependencies:`. Then the app finds it in its bundle:

```swift
var tokens: TokenSet {
    get throws {
        try TokenSet.bundled().adding(themeAt: Bundle.module.url(forResource: "clay", withExtension: "json")!)
    }
}
```

`Bundle` needs `import Foundation`.

Two changes that a theme of your own often makes:

- **Headings without `//`:** `"text.heading.prefix": ""` in `base`. Any other mark stands there the same way.
- **Round corners:** `"radius": 6` in `base` rounds buttons, fields and the other controls, messages, menus, tooltips, dialogs,
  command search and the focus ring. Panels, tabs, the rows of lists, tables and trees, the box a name is typed in inside a row,
  and the colour samples of the theme picker stay square.

An app whose users make themes counts up its `tokensVersion` when one is made, changed or taken away. Mullion then reads
`tokens` again: the theme picker lists the themes there are now, and a worn theme that changed is worn anew. If the worn
theme is gone, the app wears the one it starts with. If `tokens` throws, the problem goes to the error output and the
themes from before stay.

### Contrast floors

When a theme loads, Mullion checks that every name is present, every colour is well formed, and these pairs have
enough contrast. The surfaces are `color.bg`, `color.card` and `color.raised`.

| Pair | Floor |
|---|---|
| Ink, muted, accent, warn and bad on each surface | 4.5 to 1 |
| Text on a solid | 4.5 to 1 |
| Accent on the tint, over `color.bg` and `color.card` | 4.5 to 1 |
| `color.edge` and `color.focus` on each surface | 3 to 1 |

A theme under a floor still loads. `contrastFailures(in:)` names the pairs, and the theme picker marks the theme and
names them while it is worn.

### The window's frame

`window.frame`, in `base`, says who draws the frame of every window while the theme is worn.

- `system`, the default and the choice of the bundled themes: the system's window, with round outer corners and the
  three round buttons at the start of the title bar.
- `drawn`: no system title bar, square corners, and three square line buttons at the end of the bar: minimise, zoom,
  close. [Windows and workspaces](windows-and-workspaces.md#the-windows-frame) has the details.

```json
{ "format": 1, "name": "square", "parent": "dark", "base": { "window.frame": "drawn" } }
```

In an app:

```swift
var tokens: TokenSet {
    get throws {
        try TokenSet.bundled().adding(
            theme: Data(#"{ "format": 1, "name": "square", "parent": "dark", "base": { "window.frame": "drawn" } }"#.utf8))
    }
}
var theme: ThemeChoice { .pinned("square") }
```

When a theme changes the frame, a window keeps its place, its size and its keyboard focus. A window in full screen
gets the new frame when it leaves full screen.

## Add names of your own

Values that only your app needs, such as clip colours, marks or guides, go in a tokens file of their own. Each name
starts with `app.` and has a value in `base`, or a colour in every theme of the set. The
[whole program](#a-whole-program) has such a file.

Add it with `adding(appTokens:)` or `adding(appTokensAt:)` before any theme file, so that a theme can change your
names too. A theme that leaves out one of your colours takes its parent's. An app file cannot replace a Mullion name;
only a theme can change one.

Read your names with a token of the right kind:

```swift
let mark = Token<Color>("app.mark")
let wide = Token<Double>("app.mark.width")
painter.fill(box, mark)
let points = painter.theme[wide]
```

A token that no file gives is a mistake in app code, and a debug build stops at the line that read it. For a name that
comes from data, ask `theme.color(named:)`, `theme.number(named:)` or `theme.text(named:)`, which answer nil.

## The theme picker

```swift
Window("look") {
    ThemePicker()
}
```

`ThemePicker()` lists "follow the system" and every theme the app has, each with a sample of its colours. A click
wears a theme at once. While the app follows the system, two selects choose the day theme and the night theme. While one
theme is chosen they are off, and say why. Below are the four text sizes and the "more contrast" switch.

A contrast twin has no row of its own. The switch controls it, and reads "on" while a twin is worn. Every choice is
kept with the app's settings, and wins over `App.theme` at the next start.

Every app already has the picker, without code, in the window that "Settings" (⌘,) opens.

## Text size

The user picks one of four text sizes in the theme picker. You cannot set it from code. The factors are in
`text.steps`: 0.9, 1, 1.15 and 1.3 in the bundled themes.

`App.textScale` names the size your app calls 100%. With 1.15 its text is 15% larger than the tokens say, in every theme and
theme file, and the user's four sizes go from there. The labels of the four stay the same.

Every text size is scaled. A factor above 1 scales every `size` token too, so rows, bars and controls grow with their
text, and so does each token of yours that begins with `app.size.`. They are rounded up to whole points. A factor below 1
leaves them as they are. Spaces and line widths never change. macOS has no text size setting
that apps follow, so this one is the app's own.

## The tokens file

The bundled `tokens.json` has this shape:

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
| `format` | A whole number, now 1. A file without it is broken. A newer number is refused with a clear message. |
| `name` | The name of the set, or of the theme in a theme file. |
| `note` | Free text, which Mullion does not read. |
| `base` | Values that are the same in every theme: fonts, text sizes, spaces, sizes, lines, motion. A theme file gives only the ones it changes. |
| `themes` | In a full set: each theme by name, with its `scheme` and colours. |
| `parent` | In a theme file: the theme it starts from. |
| `scheme` | `dark` or `light`. A theme file without it takes its parent's. |

How to write a value:

| Value | Written as |
|---|---|
| Colour | `#rrggbb`, `#rrggbbaa` or `rgba(r, g, b, a)`, in sRGB. `r`, `g` and `b` go from 0 to 255, `a` from 0 to 1. |
| Length | Points. |
| Time | Milliseconds. |
| Factor or other number | A plain number. |
| `text.steps` | A list of four numbers. |
| `text.case` | `lower` or `as-written`. |
| `window.frame` | `system` or `drawn`. |
| `motion.ease` | `cubic-bezier(x1, y1, x2, y2)`: the two inner points of a cubic Bézier from (0, 0) to (1, 1). |

An unknown name is skipped and noted in `TokenSet.notes`. A wrong value, or a name written twice in one object, makes
the file broken. A broken file does not load: the reader throws a `TokenProblem` with a plain message and the line,
and the set stays as it was.

Every tokens file has the same limits:

- The file is at most 1 MB, and no byte is read beyond that.
- Values nest at most 8 deep.
- A text is at most 4,096 bytes, and a name at most 64 characters.
- A number is at most 100,000.
- At most 100 notes are kept.

## The names

| Group | Names (in the file) | In Swift |
|---|---|---|
| font | `font.mono`, `font.prose` | `.fontMono`, `.fontProse` (`Token<String>`) |
| text | `text.small`, `text.body`, `text.title`, `text.prose`, `text.large`, `text.lineheight` | `.textSmall`, `.textBody`, `.textTitle`, `.textProse`, `.textLarge`, `.lineHeightFactor` |
| heading | `text.heading.prefix` (`//`) | `.headingPrefix` (`Token<String>`) |
| space | `space.0` to `space.9` | `.space0`, `.space1`, `.space2`, `.space3`, `.space4`, `.space5`, `.space6`, `.space7`, `.space8`, `.space9` |
| size | `size.bar`, `size.head`, `size.status`, `size.row`, `size.control`, `size.main`, `size.tick`, `size.icon`, `size.target` | `.sizeBar`, `.sizeHead`, `.sizeStatus`, `.sizeRow`, `.sizeControl`, `.sizeMain`, `.sizeTick`, `.sizeIcon`, `.sizeTarget` |
| line | `line.thin`, `line.focus`, `line.icon` | `.lineThin`, `.lineFocus`, `.lineIcon` |
| corner | `radius` (how round the corners of controls, messages, menus, tooltips, dialogs and the focus ring [are](#make-a-theme); 0 in the bundled themes) | `.radius` |
| motion | `motion.fast`, `motion.base`, `motion.slow`, `motion.blink` | `.motionFast`, `.motionBase`, `.motionSlow` |
| colour | see below | `Token<Color>` |

Lengths, sizes, factors and times are `Token<Double>`.

`text.case`, `window.frame` and `scheme` have no token. Read them as [members of `Theme`](#theme). `text.steps`,
`motion.ease` and `motion.blink` are for Mullion's own use: a theme file can set them, but Swift has no name for them.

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

Each `adding` returns a new set and leaves the old one as it was. Files are read in `tokens`, at the start and when
`tokensVersion` changes, the only times a file is read on the main thread.

### TokenProblem

```swift
do throws(TokenProblem) {
    tokens = try tokens.adding(theme: data)
} catch {
    said.value = "line \(error.line ?? 0): \(error.message)"
}
```

`TokenProblem` is an `Error`. `message` says what is wrong and what to do about it. `line` counts from 1, and is nil
when no line fits, such as for a file that is too large. `do throws(TokenProblem)` gives `catch` the error with its
type; a plain `do` gives `any Error`.

### ContrastFailure

```swift
for miss in try TokenSet.bundled().contrastFailures(in: "dark") {
    print(miss.foreground, "on", miss.background, miss.ratio, "under", miss.floor)
}
```

| Member | What it is |
|---|---|
| `foreground` | The token of the text or mark, such as `color.muted`. |
| `background` | The token of the surface behind it, or both names for the tint over a surface. |
| `ratio` | The contrast found, from 1 to 21. |
| `floor` | The least it must be: 4.5 for text, 3 for outlines and the focus ring. |

### Token

`Token<Value>` names one value and its kind: `Token<Color>`, `Token<Double>` or `Token<String>`. Mullion's own tokens
are its static members, listed in [The names](#the-names). Make your own with `Token<Color>("app.clip.voice")`. `name`
is the name as the file writes it, such as `space.4`.

### Theme

A theme holds a value for every token. A part gets one in `size(in:_:)`, and reads it from the painter as
`painter.theme`. App code outside a part cannot ask which theme is worn. A theme is a value, so any thread can read it.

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

### Color

`Color(red:green:blue:alpha:)` takes each part from 0 to 1 in sRGB. `alpha` is 1 by default. You can read and set
`red`, `green`, `blue` and `alpha`.

```swift
let wash = theme[.tint].over(theme[.bg])
let readable = theme[.ink].contrast(with: wash) >= 4.5
```

- `over(_ surface: Color) -> Color` lays a see-through colour over an opaque one and gives the colour that shows.
- `contrast(with other: Color) -> Double` gives the contrast of two opaque colours as WCAG 2 counts it, from 1 to 21.
  It ignores alpha, so call `over` first for a see-through colour.

## A whole program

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

The window wears `dusk`, and the mark is drawn in the app's own colour. The theme picker lists "follow the system",
`dark`, `light` and `dusk`. The two contrast twins have no row, as said above.

## Types on this page

`TokenSet`, `TokenProblem`, `ContrastFailure`, `Token`, `Theme`, `Color`, `Scheme`, `TextCase`, `WindowFrame`,
`ThemeChoice`, `ThemePicker`.

## Cost

A token is one text. Reading one of Mullion's tokens needs no lookup, and reading one of your own is one lookup by
name. A set holds about 60 values for each theme. Switching themes in a window of 1,000 controls takes 7.9 ms in a
debug build and 4.7 ms in an optimised one, inside one frame.
