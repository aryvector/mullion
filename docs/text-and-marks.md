# Text and marks

Show words, headings, keys, icons and pictures, and translate your app.

```swift
Text("Your name")
Text(saved, rank: .muted)                                   // follows a Reading<String>
Text("A longer note meant to be read.", face: .prose, lines: .wrap)
Text(path, cut: .middle, verbatim: true)
```

The [whole program](#a-whole-program) at the end shows every part on this page but `Rule`.

## Text

```swift
Text(_ text: String, rank: Rank = .ink, size: Token<Double>? = nil, face: Text.Face = .mono, bold: Bool = false,
     lines: Text.Lines = .one, cut: Text.Cut = .end, verbatim: Bool? = nil, selectable: Bool = false)
```

`Text(_ text: Reading<String>, …)` takes the same parameters and follows a value. When the value changes, only this
text is drawn again. If its width changes too, the window is laid out again.

| Parameter | Values | What it does |
|---|---|---|
| `rank` | `.ink`, `.muted`, `.accent`, `.warning`, `.problem` | How much the text stands out: `color.ink`, `color.muted`, `color.accent`, `color.warn` or `color.bad`. Use the last two with words that say what is wrong. |
| `size` | `.textSmall`, `.textBody`, `.textTitle`, `.textProse`, `.textLarge` | A `text` token. Left out, it is `text.body`, or `text.prose` in the prose face. |
| `face` | `.mono`, `.prose` | `font.mono` (JetBrains Mono) for controls, labels and data, or `font.prose` (Georgia) for paragraphs. |
| `bold` | `true`, `false` | `true` for the one name or word of a line that counts most. The title of a section is a [heading](#heading). |
| `lines` | `.one`, `.wrap` | One line, cut where it does not fit, or as many lines as the width needs. |
| `cut` | `.end`, `.middle` | Where "…" goes. Use `.middle` for a file path. The tooltip has the full text, and a screen reader speaks it. |
| `verbatim` | `true`, `false`, left out | `true` shows the text as given: not translated, and with its capitals kept. Left out, it is `true` in a row of a list, a tree or a table, and `false` elsewhere. |
| `selectable` | `true`, `false` | `true` lets the user select the text and copy it. |

**When to write `verbatim: true`.** Use it for what the user typed or opened, such as names and file names. Rows of a
list, a tree or a table have it already, and writing it there does no harm. Write `verbatim: false` there for words of
your own that should be translated. `verbatim` holds for the whole text and for every value it follows, so one `Text`
cannot translate your starting words and then show the user's as given.

**Selecting.** A selectable text is a stop of the tab key. A press or the tab key selects all of it, ⌘C copies it as
written, and escape lets go. The user cannot select a part of it.

**Pressing.** `Text(loudest).onPress { goToLoudest() }` makes a text that is read first and pressed now and then, such as the
name of a row that shows it elsewhere. It looks as the text does, and has a line under it while the pointer is over it. Space and
return press it. While it is empty there is nothing to press. Spoken: "too loud at 02:41, button". With `when:` it is off while the
reading is false. Where nothing else says that it can be pressed, use a [`Button`](controls.md#button), and for words that lead
elsewhere a [`Link`](controls.md#link).

The digits of the mono face have one width, so a counter does not jitter as it changes.

In a dark theme plain JetBrains Mono is drawn in its medium weight, in a light theme in its regular one, because light letters on
a dark ground look thinner. Every letter is as wide in both, so nothing moves with the theme.

## Heading

```swift
Heading("Say hello")
Heading("Details", level: 2)
Heading("New project", prefix: false)
```

`Heading(_ text: String, level: Int = 1, prefix: Bool = true)` is the title of a section in a window or a panel. The level is 1 or 2;
Mullion takes any other number as the nearer of the two.

A heading is bold, in `text.title`, with the theme's `text.heading.prefix` (`//`) in front in the accent colour. The
prefix is decoration, so it is not spoken or copied. A [theme](tokens-and-themes.md#make-a-theme) with
`"text.heading.prefix": ""` has none, and its headings start where everything else does. A screen reader says "heading, level 1, say hello", and its user
can jump from heading to heading.

`prefix: false` is for the title of a box, such as a form of its own. It is bold in `text.body` without the prefix, as the
title of a panel is, and still spoken as a heading.

## Key chip

```swift
Row {
    Text("Save")
    KeyChip(.command("s"))
}
KeyChip(command: "clip.split")
```

- `KeyChip(_ key: Key)` shows a key, small and muted, in the system's signs (⌘ ⌥ ⇧ ⌃).
- `KeyChip(command id: String)` shows the first key of a command, and follows the shortcuts editor. Its tooltip gives
  the command's name, key and hint. If the command has no key, the chip shows nothing.

Buttons, menus and tooltips show their keys by themselves. Use a key chip beside a name of your own. A screen reader
says the key in words: "command S". [Commands](commands.md#keys) describes `Key`.

## Icon

```swift
Row {
    Icon(.folder)
    Text("Projects")
}
Icon(.search, name: "Search")
```

`Icon(_ icon: Icon.Name, rank: Rank = .ink, name: String? = nil)` draws a small picture in the colour of its rank,
`.warning` for the mark of something that is wrong. In a selected row it has the row's colour. An icon beside its name needs no `name` and is not spoken. An icon that stands alone needs one, which a screen reader
says. Never let an icon be the only way to tell what something does.

`Icon.Name` has 37 cases. It is `CaseIterable`, so `Icon.Name.allCases` lists them:

`add`, `clear`, `close`, `dash`, `file`, `foldArrow`, `foldArrowClosed`, `folder`, `hide`, `layout`,
`lock`, `loop`, `minimise`, `more`, `mute`, `noteMark`, `play`, `problemMark`, `rateStretch`, `record`, `remove`,
`ripple`, `roll`, `search`, `select`, `slide`, `slip`, `split`, `stepBack`, `stepForward`, `stop`, `tick`, `trimEnd`,
`trimStart`, `warningMark`, `zoom`, `zoomIn`.

`select`, `split`, `roll`, `slip`, `slide`, `ripple`, `rateStretch`, `zoomIn`, `trimStart` and `trimEnd` are for the tools of an
editor. `zoom` is the one of a window.

You cannot add to the set. If you need another icon, draw it with the painter in
[a part of your own](custom-parts.md). To match Mullion's, draw one stroke of `line.icon` on a 14-point grid, at
`size.icon`, with square line ends and no fill.

In a right-to-left window an `Icon` that points a way is not turned round. Mullion does turn the fold arrow of a
folded panel or tree row, so that it points along the reading direction.

## Picture

```swift
Picture(file: cover, fit: .fill, name: "Album cover")
    .width(.fixed(160))
    .height(.fixed(90))
Picture(pixels, fit: .trueSize, name: "The frame")
```

- `Picture(file: URL, fit: Picture.Fit = .fit, name: String? = nil)` reads a file, away from the main thread. Until it
  is read you see a plain box of `color.track`. If it cannot be read, you see a mark and the name.
- `Picture(_ pixels: CGImage, fit: Picture.Fit = .fit, name: String? = nil)` shows pixels your app holds, at once.

Give a picture a width and a height, because a file's size is not known before it is read. The box then has its final
size from the start, and nothing jumps.

| `Picture.Fit` | What it does |
|---|---|
| `.fit` | Shows the whole picture inside the box. |
| `.fill` | Covers the box and cuts what is over. |
| `.stretch` | Pulls the picture to the box, whatever its shape. For a table of values, such as a scope. |
| `.trueSize` | Shows the picture at its own size. |

A screen reader says "image" and the `name`. It skips a picture without a name as decoration.

Mullion treats every file as hostile, so it has limits:

- It decodes only still pictures: PNG, JPEG, HEIC, TIFF, GIF and WebP.
- It refuses a file that claims more than 256 million pixels before decoding anything.
- It decodes a picture no larger than it is shown, and never over 4096 pixels a side.
- The cache of decoded pictures holds 32 MB at most.
- A file that changes on disk while the app runs keeps its old picture.

## Rule

`Rule()` is a one-line divider. See [Layout](layout.md#spacer-and-rule).

## Translate your app

A text in your code is its own key. `Heading("say hello")` looks up "say hello" in the app's strings table and shows
what it finds, or "say hello" when there is nothing. The same goes for the labels of buttons, fields and other
controls, menu items, command names, hints, and the names of icons and pictures. A text that follows a value is
looked up each time the value changes. A text with `verbatim: true` is never looked up.

The table is a String Catalog named `Localizable`. Name its bundle with `words`. For a SwiftPM app:

```swift
// swift-tools-version: 6.2
// Package.swift: give the package a default language and the target its table.
import PackageDescription

let package = Package(
    name: "hello",
    defaultLocalization: "en",
    platforms: [.macOS("27.0")],
    dependencies: [.package(path: "../mullion")],
    targets: [
        .executableTarget(
            name: "hello",
            dependencies: [.product(name: "Mullion", package: "mullion")],
            path: "Sources/hello",
            resources: [.process("Localizable.xcstrings")]
        )
    ]
)
```

```swift
// Hello.swift
import Foundation   // for Bundle
import Mullion

@main
struct Hello: App {
    var words: Bundle { .module }
    var window: Window { Window("hello") { Heading("say hello") } }
}
```

Without a table you need neither, and texts are shown as written. Mullion's own words (undo, cancel, search) have a
table of their own.

## Upper and lower case

Write your texts in normal sentence case. The theme's `text.case` decides how labels look: the bundled themes set it
to `lower`, so windows show them in lowercase. The screen reader, the menu bar and copied text always get the text as
written. If you write your names in lowercase, those get lowercase too.

Some texts always keep the case they have:

- Text the user typed or opened: what is in a field, and any text with `verbatim: true`.
- A paragraph in the prose face.
- The letter of a key: ⌘K, never ⌘k.
- A hint: `.hint`, and a command's `hint` and `offHint`. The status line and the tooltip show it as written, after the
  name in the theme's case. Mullion's own hints are in sentence case, such as "Folds the panel to its title bar.", so
  hints of yours in lowercase stand out beside them.

A `verbatim` status line keeps its capitals under lowercase labels. To make the two match, write its words in
lowercase.

## A whole program

```swift
import Foundation
import Mullion

@main
struct Marks: App {
    let saved = Value("not saved yet")

    var window: Window {
        Window("text and marks", width: 560) {
            Heading("text and marks")
            Row {
                Text("ink")
                Text("muted", rank: .muted)
                Text("accent", rank: .accent)
                Text("small", size: .textSmall)
                Text("large", size: .textLarge)
                Text("Shown As Typed", verbatim: true)
            }
            Text("A paragraph to read is set in the prose face and wraps where its room ends.",
                 face: .prose, lines: .wrap)
            Text("/Users/you/Movies/Projects/2026/final-cut-v12.mov", cut: .middle, verbatim: true)
                .width(.fixed(240))
            Text("ProRes 422 LT, 2560 × 1440", verbatim: true, selectable: true)
            Heading("keys and icons", level: 2)
            Row {
                KeyChip(.command("z"))
                KeyChip(Key("z", [.command, .shift]))
                KeyChip(.return)
                Icon(.folder)
                Text("Projects")
                Icon(.search, name: "Search")
            }
            Heading("a picture", level: 2)
            Picture(file: URL(fileURLWithPath: "/Users/you/Pictures/cover.png"), fit: .fill, name: "Cover")
                .width(.fixed(160))
                .height(.fixed(90))
        } status: {
            Text(saved, rank: .muted)
        }
    }
}
```

The bundled themes show the labels in lowercase. The texts with `verbatim: true` and the paragraph in the prose face
keep their capitals.

## Types on this page

`Text`, `Text.Face`, `Text.Lines`, `Text.Cut`, `Rank`, `Heading`, `KeyChip`, `Icon`, `Icon.Name`, `Picture`,
`Picture.Fit`.

## Cost

| Part | What it costs |
|---|---|
| Text | One node. Its lines are laid out once and kept until the text, the face or the width changes. |
| Heading | One node and two laid-out lines. |
| Key chip | One text. |
| Icon | One node. A few lines are stroked when it is drawn, and nothing is kept. |
| Picture | Its decoded pixels at the shown size, in the shared cache. |
