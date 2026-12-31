# Layout

You place parts by putting them inside other parts. A part asks for a size and its parent gives it a box, so app code never
names an absolute place.

```swift
Row {
    Heading("a form")
    Spacer()
    Button("Save", style: .main) {}
}
Form {
    Field(label: "Title", text: title)
    Field(label: "Place", text: place)
}
```

The row puts the heading at the start and the button at the end. The form lines up the names in one column and the fields in
the next. `Field` is a [part of the app's own](#a-part-of-your-own-made-of-parts).

## The parts that lay others out

| Part | What it does |
|---|---|
| `Column(gap:align:_:)` | Stacks parts top to bottom. A window and a panel are columns already. |
| `Row(gap:align:_:)` | Places parts side by side, centred on the text line. |
| `Grid(columns:_:)` | Rows and columns that line up, such as facts and their names. |
| `Form(gap:_:)` | A column of fields whose names line up. |
| `Split(_:_:)` | Two or more areas with a line between them that the user drags. |
| `Area(_:share:smallest:folds:hugs:_:)` | One area of a split. |
| `Stack(_:)` | Parts on top of each other, the first at the back, for an overlay on a picture. |
| `Scroll(_:_:)` | Shows part of something bigger, with scroll bars drawn in the theme. |
| `Switcher(_:_:)` | Shows other parts for each state of a value. |
| `Spacer()` | Takes the free room. `Row { a; Spacer(); b }` pushes `b` to the far end. |
| `Rule()` | A one-line divider in `color.line`: across a column, or upright between the parts of a row. |

Each takes its parts between braces, one after the other. The braces also take `if`, `if let`, `if … else`, `switch` and `for`
loops, and `let` lines.

### Column

```swift
Column(gap: .space2, align: .center) {
    Heading("totals")
    Text("12 clips")
}
```

`Column(gap: Token<Double> = .space4, align: Align = .start, _ parts)`

`align` is where the parts sit across the column: `.start`, `.center` or `.end`. A part that fills takes the column's whole
width.

### Row

```swift
Row(align: .start) {
    TextField("name", text: name)
    TextField("place", text: place)
}
```

`Row(gap: Token<Double> = .space4, align: Align = .center, wraps: Bool = false, _ parts)`

`.center` centres the parts on the text line. `.start` lines up their tops, so a field does not move when a message shows
under the one beside it. A text that wraps in a row is measured last, with the room the other parts left.

With `wraps: true` the parts that do not fit go to the next line, with the same gap between the lines. Such a row is never
narrower than its widest part. Use it for buttons in a panel that the user can make narrow.

### Grid

```swift
Grid(columns: 2) {
    Text("Length", rank: .muted)
    Text(length, verbatim: true)
    Text("Frame size", rank: .muted)
    Text(frameSize, verbatim: true)
}
```

`Grid(columns: Int, _ cells)`, with 1 column at least. The cells fill it row by row. A column is as wide as its widest cell,
and the last one takes the room that is left. A text in a grid stays on one line. For fields use a [`Form`](#form): a field has
its name already, and a `Text` beside it would show and say the name twice.

### Form

```swift
Form {
    Select("Format", options: ["H.264", "HEVC"], selected: format).labelled()
    NumberField("Size", number: size, unit: "MB", align: .end).labelled()
    Row {
        TextField("From", text: from, align: .end).labelled()
        TextField("To", text: to, align: .end).labelled()
    }
    Row {
        Text("Save to")
        Text(folder, verbatim: true)
    }
}
```

`Form(gap: Token<Double> = .space4, names: Token<Double>? = nil, _ parts)` is a column whose names are all as wide as the widest,
so that the fields start one under the other. With `names:` they are that wide, and the fields of several forms line up. Names are
muted. A name is the one line of text that a row starts with: the one [`labelled()`](controls.md#labelledabove) draws, or
a `Text` of your own. Only the first in a row counts, so "To" above is as wide as it is. Everything else stands as in a column: a
part with its name over it, a text alone, a heading, a button. Names in a `Column` or a `Switcher` inside the form line up with the
others; a `Form` inside a form lines up its own. In a narrow form names take half of it at most, and are cut there.

### Split and Area

```swift
Split(.down) {
    Area("viewer", share: 2) { Text("the picture") }
    Area("timeline", smallest: 120, folds: true) { Text("the clips") }
}
```

`Split(_ axis: Axis = .across, _ areas)` puts the areas side by side with `.across`, one over the other with `.down`. A part
that is not an `Area` counts as an area with one share.

`Area(_ name: String, share: Double = 1, smallest: Double? = nil, folds: Bool = false, hugs: Bool = false, _ parts)`
holds its parts as a column.

| Parameter | What it does |
|---|---|
| `name` | What a screen reader calls the area. It says "splitter between viewer and timeline" for the line, with its place in points. |
| `share` | The area's part of the room at the start, beside the shares of the others. With `folds` and a share of 0 it starts folded. |
| `smallest` | The length it is never under, along the split: in points, or a size token, as `smallest: .sizeControl`, which follows the theme and the text size. |
| `folds` | True lets the area fold away when the user drags the line past half of `smallest`, or when the window has no room for it. |
| `hugs` | True makes the area no longer than its parts want along the split. The others share the rest. It grows with its parts and does not shrink again until the split has another width, as in a window of another size. In a workspace that lasts while another workspace shows, and until the next start. Once the user moves a line of the split it has the length they gave it. |

The line is `line.thin` in `color.line` to look at and `size.target` wide to grab, except beside a panel's title bar. The user drags it, or tabs to it and moves
it by a step with the arrow keys and to its limits with home and end. A double-click gives the starting shares back.

The line of a folded area stays, and brings the area back. An area that the window had no room for comes back with its share,
also when the user moved another line or folded a panel meanwhile. So does one that a low window held at its smallest length.
The last area folds first; in a workspace, the area of the panel that was asked for last folds after all others.
The parts of a folded area are let go of, and built again when it unfolds.

### Stack

```swift
Stack {
    Picture(frame, fit: .fill, name: "the frame").width(.fill).height(.fill)
    Text("00:12", rank: .accent).padding(.space3)
}
```

`Stack(_ parts)` is as big as its biggest part. A part that fills takes its whole box. The others sit at its top leading
corner.

### Scroll

```swift
Scroll(.down) {
    for line in lines { Text(line, verbatim: true) }
}
```

`Scroll(_ axis: Axis = .down, _ parts)` holds its parts as a column. Along its axis it takes the room that is left and can
shrink to `size.target`, while its content keeps its full length. A text inside a `Scroll(.across)` stays on one line.

The scroll bars are thin, in `color.edge`. They show while scrolling or when the pointer is over the area, as the system's
setting says. The arrow keys, page up and down, home and end scroll too. The area follows the keyboard's focus, so the focused
part is never out of view.

A list, a tree and a table scroll by themselves and need no `Scroll`. Inside one, the area also moves to show the row the
arrow keys walk to.

What stands under a list and follows its chosen row may lie below the edge. `comesIntoView(with:)` shows it when a press or a key
in the same area changed the value:

```swift
Scroll {
    List(properties, selected: chosen, named: "Properties") { Text($0.name) }.height(.fixed(300))
    Switcher(chosen) { field(for: $0) }.comesIntoView(with: chosen)
}
```

The area moves no further than it takes, and the pressed row stays in sight. It moves once the press is over, and in a list with
`onOpen` once no second click can come. A value changed from elsewhere moves nothing.

### Switcher

The braces of the other parts are read once. A `Switcher` reads its braces again after each change of a value, and shows
the parts they name now.

```swift
Panel("inspector") {
    Switcher(kind) { kind in
        switch kind {
        case "clip": ClipFields()
        case "title": TitleFields()
        default: Text("nothing selected")
        }
    }
}
```

`Switcher(_ value: Reading<T>, _ parts: (T) -> parts)`

- Its parts stand under each other, as in a `Column`. With no parts it takes no room, and the column or row around it leaves no
  gap for it: `Switcher(isWrong) { if $0 { Text("too long") } }`.
- The parts of the state before are let go of. Keep in a value what is to be there when they come back: a text, a selection,
  [the tab in front](windows-and-workspaces.md#tabs). The place of a scrolled area is lost.
- A field that is typed in takes its text first, as when it loses the keyboard. The keyboard then goes to the title of the
  panel around it.
- Space that `padding` puts around the `Switcher` itself stays while it is empty: put it on the parts inside. In a `Grid` it
  keeps its row.
- Give it the kind of what is shown, `selected.map { $0.kind }`, and not the thing itself. Else all its parts are built again
  for each thing.

### Spacer and Rule

`Spacer()` takes the free room of its row or column and draws nothing. `Rule()` is a divider of `line.thin` in `color.line`,
on whole pixels at any screen scale. A screen reader skips it. With `.width(.fill)` and `.height(.fill)` it is a box filled with
that colour, which can hold the place of a picture that you do not have yet.

## How a part is sized: wishes

Each part has a wish on each axis, of the type `Wish`:

- `.hug`: as big as its content. Buttons, labels and tick boxes hug.
- `.fill`: the room that is left, shared with the other parts that fill. Text fields and lists fill.
- `.fixed(_:)`: a number of points, as `.fixed(96)`, or a size token, as `.fixed(.sizeRow)`, which follows the theme and the
  text size.

Give a part another wish with `.width(_:)` and `.height(_:)`:

```swift
Text("a name").width(.fixed(240))
Picture(file: cover, name: "cover").width(.fill).height(.fixed(90))
```

These calls exist on every `Part`:

| Call | What it does |
|---|---|
| `.width(_ wish: Wish)`, `.height(_ wish: Wish)` | Sets the wish on that axis. |
| `.smallest(width: Double? = nil, height: Double? = nil)` | Never made smaller than this, in points. A part that fills shrinks down to it and no further. |
| `.largest(width: Double? = nil, height: Double? = nil)` | Never made larger than this, in points. |
| `.shape(_ shape: Reading<CGSize>)` | Keeps the ratio of these two sides, for a viewer in the shape of the video: as wide as its room and as tall as that makes it. With too little height it is narrower, in the middle across. It gives way before anything beside it is cut. |
| `.smallest(width: Token<Double>? = nil, height: Token<Double>? = nil)`, `.largest(…)` | The same with size tokens, as `.smallest(width: .sizeControl)`, which follow the theme and the text size. |
| `.padding(_ space: Token<Double>)` | Room around the part, as `.padding(.space6)`. |
| `.hint(_ line: String)` | One line on what it does, for the [status line's hint and its tooltip](windows-and-workspaces.md#hints-and-tooltips-on-your-parts). |
| `.menu(_ menu: Menu)` | A [right-click menu](controls.md#menu). |

Each returns `any Part`. A call that only one kind of part has, such as `labelled()` on a slider, therefore comes first:
`Slider("Zoom", number: zoom).labelled().hint("Makes the clips wider.")`.

When there is not enough room, the parts that fill shrink first, down to their smallest size. Then the window refuses to
shrink further. Nothing overlaps, and nothing is cut without a way to reach it.

A list asks for the height of the rows it has. In a window with no `height`, the window fits those rows when it opens and does
not grow when rows are added: a new row lies below the edge until the user scrolls. Give a window with a list a
[`height`](starting.md#its-size).

### Padding and wishes

`.padding` puts the part in a box with that room around it. A wish written after it is the wish of that box, so the order
matters:

- `.padding(.space6).width(.fixed(640))` is 640 points in all, with the padding inside.
- `.width(.fixed(640)).padding(.space6)` is 640 points of part with the padding outside, 664 in all.

## Space comes from the scale

Gaps and padding take a step of the space scale: `space.0` to `space.9`, in Swift `.space0` to `.space9`. In the bundled
themes these are 0, 2, 4, 6, 8, 10, 12, 16, 24 and 32 points. Any other token as a gap or a padding is a mistake in app code,
and a debug build stops on it.

Most code names no space at all. These are the defaults:

| What | Default |
|---|---|
| Gap between the parts of a column, a row, a window or a panel | `space.4` |
| Gap in a grid | `space.6` between columns, `space.4` between rows |
| Padding around the content of a window and of a panel | `space.6` |
| Padding at each end of a title bar and a status line | `space.4` |
| Alignment across a row | centred on the text line |
| Alignment across a column | start |
| Width of a grid column | its widest cell; the last column fills |

## Text that wraps, and text that grows

A text with `lines: .wrap` is as wide as the room on offer and as high as its lines then need. It stays on one line in the
cells of a grid, in an area that scrolls across, and in a window that was given no width, since these offer room without end.

The user picks one of four text sizes in the theme picker. That scales every text size, every `size` token and every token of
yours that begins with `app.size.`, so rows, bars and controls grow too. Spaces and line widths stay. The layout is done again, nothing is clipped, and a window that is now
under its smallest size grows.

## Leading and trailing

Write layout in reading order: `.start` and `.end`, never left and right. In a right-to-left language every part that lays
others out is [mirrored](accessibility.md#right-to-left) with no change to your code.

## A part of your own, made of parts

A type that follows `Part` names the parts it is made of in `body`:

```swift
struct Fact: Part {
    let name: String
    let value: Reading<String>

    var body: any Part {
        Row {
            Text(name, rank: .muted)
            Spacer()
            Text(value, verbatim: true)
        }
    }
}
```

`body` is read once, when the part is first shown. A part holds no look and no state of its own: what it shows comes from
values. A part whose `body` is itself is a mistake. For a part that draws itself, see
[Your own part](custom-parts.md), `CustomPart`.

To build a list of parts with the same braces, mark a property or a function `@Parts`:

```swift
@Parts var fields: [any Part] {
    TextField("name", text: name)
    TextField("place", text: place)
}
```

Use it inside braces as `for field in fields { field }`.

## A whole program

```swift
import Mullion

/// A part of the app's own, made of ready-made parts.
struct Field: Part {
    let label: String
    let text: Value<String>

    var body: any Part {
        TextField(label, text: text).labelled()
    }
}

@main
struct Layout: App {
    let title = Value("untitled")
    let place = Value("")
    let notes = (1...40).map { "note \($0)" }

    var window: Window {
        Window("layout", width: 640, height: 460) {
            Row {
                Heading("a form")
                Spacer()
                Button("Save", style: .main) {}
            }
            Form {
                Field(label: "Title", text: title)
                Field(label: "Place", text: place)
            }
            Rule()
            Split {
                Area("picture", smallest: 160, folds: true) {
                    Stack {
                        // a grey box, in the place of a picture
                        Rule().width(.fill).height(.fill)
                        Text("laid over", rank: .accent).padding(.space4)
                    }
                }
                Area("notes", share: 2) {
                    Scroll {
                        for note in notes { Text(note, verbatim: true) }
                    }
                }
            }
            .height(.fill)
        }
    }
}
```

The split shares its room one to two. Drag its line, or tab to it and use the arrow keys. The column of notes is longer than
its area, so it scrolls with the wheel, the trackpad, its scroll bar and the keyboard.

## Types on this page

- `Part`: the protocol of everything on screen, with `body: any Part`. The ready-made parts give their own.
- `Parts`: the result builder of every pair of braces that holds parts. The compiler calls its functions (`buildBlock`,
  `buildExpression`, `buildOptional`, `buildEither(first:)`, `buildEither(second:)`, `buildArray`). App code does not.
- `Axis`: `.across` or `.down`. Both follow the reading order.
- `Align`: `.start`, `.center` or `.end`.
- `Wish`: `.hug`, `.fill`, `.fixed(Double)`, `.fixed(Token<Double>)`.

[Resources](resources.md) says what each part costs.
