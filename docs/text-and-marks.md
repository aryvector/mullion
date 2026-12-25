# Text and marks

What you will have at the end: words in their ranks, sizes and faces, wrapped and cut; headings; key chips; icons;
pictures from a file and from pixels; and the app's own strings table.

## A complete window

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

The labels are shown in lowercase, as the bundled themes ask, except the one written `verbatim`. The path is cut in
its middle with "…". The last text can be selected: press it or tab to it, and ⌘C copies it. A picture that cannot
be read shows a mark and its name.

## Text

```swift
Text("Your name")
Text(saved, rank: .muted)                                   // follows a Reading<String>
Text("A longer note meant to be read.", face: .prose, lines: .wrap)
Text(path, cut: .middle, verbatim: true)
```

`Text(_ text: String, rank: Rank = .ink, size: Token<Double>? = nil, face: Text.Face = .mono, lines: Text.Lines =
.one, cut: Text.Cut = .end, verbatim: Bool? = nil, selectable: Bool = false)`, and `Text(_ text: Reading<String>,
…)` with the same parameters in the same order and with the same defaults: `Text(line, verbatim: true)` follows
`line` and shows it as given. A text that follows a value is drawn again alone when the value changes and its width
stays; when its width changes, the window is laid out again.

`verbatim` holds for the whole text and for every value it follows: a reading whose first text is the app's own
words and whose later text is the user's cannot have the first looked up and the later shown as given. Today the
app chooses one of the two for the whole line; the README's small window takes `verbatim: true`, so its starting
line is not translated.

| Parameter | Values | What it does |
|---|---|---|
| `rank` | `.ink`, `.muted`, `.accent` | How much it stands out: `color.ink`, `color.muted` or `color.accent`. |
| `size` | a `text` token: `.textSmall`, `.textBody`, `.textTitle`, `.textProse`, `.textLarge` | Left out: `text.body`, or `text.prose` in the prose face. |
| `face` | `.mono`, `.prose` | `font.mono` (JetBrains Mono) for controls, labels and data; `font.prose` (Georgia) for paragraphs to read. |
| `lines` | `.one`, `.wrap` | One line, cut where it does not fit, as in a row of a list; or wrapped in the room on offer. |
| `cut` | `.end`, `.middle` | Where "…" goes: at the end, or in the middle, for a file path. The full text is in the tooltip and is what a screen reader speaks. |
| `verbatim` | `true`, `false`, left out | `true` shows the text as given: not looked up in the strings table and not re-cased. Use it for what the user typed or opened: names, file names. Left out, it is true in a row of a list, a tree or a table, which shows a value, and false elsewhere. |
| `selectable` | `true`, `false` | `true` makes it a stop of the tab key. A press or the tab key selects the whole text; ⌘C copies it as written; escape lets go. A part of a text cannot be selected, only all of it. |

The digits of the mono face have one width, so a counter or a time does not jitter as it changes.

A screen reader is given the text as written, never as shown.

## Heading

```swift
Heading("Say hello")
Heading("Details", level: 2)
```

`Heading(_ text: String, level: Int = 1)`: the title of a section inside a window or a panel, level 1 or 2; another
level is taken as the nearer of the two. It is drawn bold in `text.title` with the theme's `text.heading.prefix`
(`//`) in the accent colour in front. The prefix is decoration: it is not spoken and not copied. A screen reader
says "heading, level 1, say hello", and its user can jump from heading to heading.

## Key chip

```swift
Row {
    Text("Save")
    KeyChip(.command("s"))
}
KeyChip(command: "clip.split")
```

- `KeyChip(_ key: Key)` shows a key, small and muted, in the system's signs (⌘ ⌥ ⇧ ⌃).
- `KeyChip(command id: String)` shows the first key of a command as it is now: it follows the shortcuts editor. A
  command without a key shows nothing. Its tooltip says the command's name, its key and its hint.

A screen reader says the key in words: "command S". Buttons, menus and tooltips show their keys by themselves; a
key chip is for a key beside a name of your own. `Key` is described in `docs/commands.md`.

## Icon

```swift
Row {
    Icon(.folder)
    Text("Projects")
}
Icon(.search, name: "Search")
```

`Icon(_ icon: Icon.Name, rank: Rank = .ink, name: String? = nil)`. An icon is a small picture beside a name, never
the only way to tell what something does. Beside its name it needs no `name` and is not spoken; standing alone it
needs a `name`, which a screen reader says (looked up in the strings table).

Each icon is one stroke of `line.icon` on a 14-point grid, `size.icon` large, square line ends, no fill, in the
colour of its rank. There are 24, the cases of `Icon.Name`:

`add`, `clear`, `close`, `dash`, `file`, `foldArrow`, `foldArrowClosed`, `folder`, `hide`, `layout`,
`lock`, `minimise`, `more`, `mute`, `noteMark`, `play`, `problemMark`, `record`, `remove`, `search`, `stop`,
`tick`, `warningMark`, `zoom`.

`Icon.Name` is `CaseIterable`: `Icon.Name.allCases` lists them all. There is no way to add an icon to the set: an
app that needs another draws it with the painter in a part of its own (`docs/custom-parts.md`). An icon that points
a way is not turned round in a right-to-left window. The fold arrow of a folded panel or tree row is the
exception: Mullion turns it to point along the reading direction.

## Picture

```swift
Picture(file: cover, fit: .fill, name: "Album cover")
    .width(.fixed(160))
    .height(.fixed(90))
Picture(pixels, fit: .trueSize, name: "The frame")
```

- `Picture(file: URL, fit: Picture.Fit = .fit, name: String? = nil)` reads a file, away from the main thread, at
  the size it is shown. Until then it is a plain box of `color.track` of its final size, so nothing jumps. A file
  that cannot be read shows a mark and the name.
- `Picture(_ pixels: CGImage, fit: Picture.Fit = .fit, name: String? = nil)` shows pixels the app holds, at once.
- `Picture.Fit`: `.fit` shows the whole picture inside the box, `.fill` covers the box and cuts what is over, and
  `.trueSize` shows it at its own size.
- `name` is what a screen reader says ("image", and the name). A picture without a name is decoration and is
  skipped.

Give a picture a width and a height: a file's size is not known before it is read.

A file is hostile input. Only still pictures of the common kinds are decoded: PNG, JPEG, HEIC, TIFF, GIF and WebP.
A file that claims more than 256 million pixels is refused before anything is decoded. A picture is decoded no
larger than it is shown and never over 4096 pixels a side; the cache of decoded pictures holds 32 MB at most. A
file that changes on disk while the app runs keeps its old picture.

## Rule

`Rule()` is a one-line divider: `docs/layout.md`.

## The strings table, and case

Every text an app shows can come from one table, so that the app can be translated without code changes. A text
written in code is its own key: `Heading("say hello")` looks up "say hello" in the app's table and shows what it
finds there, or "say hello" when there is none. The labels of buttons, fields and other controls, menu items,
command names and icon and picture names are looked up the same way. A text that follows a value is looked up each
time the value changes, unless it is `verbatim`.

The table is a String Catalog named `Localizable`, in the bundle the app names with `words`. For a SwiftPM app:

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

An app without a table needs neither: its texts are shown as written. Mullion's own words (undo, cancel, search)
are in a table of its own.

**Case is a token.** With `text.case` set to `lower`, as in the bundled themes, labels are shown in lowercase.
Write the app's texts in normal sentence case. The screen reader, the menu bar and copied text always get the text
as written, so sentence case is what they say and show; the window shows the same either way. The README's small
window and the samples write in lowercase instead, so that their status line, which is `verbatim`, reads in the
same case as the labels above it; their screen reader then says the names in lowercase. A hint (`.hint`, a
command's `hint` and `offHint`) is looked up but not re-cased: it is shown as written in the status line and the
tooltip, after the name, which is re-cased. Mullion's own hints are written in sentence case, as "Folds the panel
to its title bar.", so an app whose hints are in lowercase shows the two cases side by side. The letter of a key keeps its case: ⌘K, never ⌘k. Text the user typed or opened is never changed: a
field's content is never re-cased, and a text with `verbatim: true` is neither looked up nor re-cased.

Write `verbatim: true` for every text that shows the user's data outside a collection. Inside the rows of a list,
a tree or a table a `Text` shows its value as given already; write `verbatim: false` there for a text of the app's
own words that should be looked up and re-cased. `verbatim: true` in a row, as the pages here write it, does no
harm.

## Types on this page

`Text`, `Text.Face`, `Text.Lines`, `Text.Cut`, `Rank`, `Heading`, `KeyChip`, `Icon`, `Icon.Name`, `Picture`,
`Picture.Fit`.

Cost: a text is one node, its lines laid out once and kept until the text, the face or the width changes. A heading
is one node and two laid-out lines. A key chip is one text. An icon is one node; a few lines are stroked when it is
drawn and nothing is kept. A picture holds its decoded pixels at the shown size, in the shared cache.
