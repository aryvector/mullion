# Layout

What you will have at the end: a window laid out with columns, rows, a grid, a split with a line the user drags, a
stack, a scrolled area, spacers and rules, and a part of your own made of other parts.

A part asks for a size and its parent gives it a box. There is no absolute place in app code: every place comes
from the parts around it.

## A complete window

```swift
import Mullion

/// A part of the app's own, made of ready-made parts.
struct Field: Part {
    let label: String
    let text: Value<String>

    var body: any Part {
        TextField(label, text: text)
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
            Grid(columns: 2) {
                Text("Title")
                Field(label: "title", text: title)
                Text("Place")
                Field(label: "place", text: place)
            }
            Rule()
            Split {
                Area("picture", smallest: 160, folds: true) {
                    Stack {
                        Rule().height(.fill)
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

The row puts the heading at the start and the button at the end. The grid lines its labels up in one column and the
fields in the next, which fills. The split shares its room one to two; drag its line, or tab to it and use the
arrow keys. The scrolled column is longer than its area, so it scrolls, with the wheel, the trackpad, its scroll
bar and the keyboard.

## The parts that lay others out

Each takes its parts between braces, written one after the other. The braces are a part builder (`Parts`): they
take `if`, `if let`, `if … else`, `switch` and `for` loops, and `let` lines.

| Part | What it does |
|---|---|
| `Column(gap:align:_:)` | Stacks parts top to bottom. A window and a panel are columns already. |
| `Row(gap:align:_:)` | Places parts side by side, centred on the text line. |
| `Grid(columns:_:)` | Rows and columns that line up, for forms: labels in one column, fields in the next. |
| `Split(_:_:)` | Two or more areas with a line between them that the user drags. Each area may have a name, a share, a smallest size and a fold. |
| `Area(_:share:smallest:folds:_:)` | One area of a split. |
| `Stack(_:)` | Parts on top of each other, the first at the back, for an overlay on a picture. |
| `Scroll(_:_:)` | Shows part of something bigger, with scroll bars drawn in the theme. |
| `Spacer()` | Takes the free room. `Row { a; Spacer(); b }` pushes `b` to the far end. |
| `Rule()` | A one-line divider in `color.line`: across a column, or upright between the parts of a row. |

### Column

```swift
Column(gap: .space2, align: .center) {
    Heading("totals")
    Text("12 clips")
}
```

`Column(gap: Token<Double> = .space4, align: Align = .start, _ parts)`. The gap is a step of the space scale.
`align` is where the parts sit across the column: `.start`, `.center` or `.end`. A part that fills takes the
column's whole width.

### Row

```swift
Row(align: .start) {
    TextField("name", text: name)
    TextField("place", text: place)
}
```

`Row(gap: Token<Double> = .space4, align: Align = .center, _ parts)`. With `.center` the parts are centred on the
text line; with `.start` they stand by their tops, which keeps a field from moving when a message shows under the
one beside it. A text that wraps in a row is measured last, with the room the other parts left.

### Grid

```swift
Grid(columns: 2) {
    Text("Width")
    NumberField("width", number: width, unit: "pt")
    Text("Height")
    NumberField("height", number: height, unit: "pt")
}
```

`Grid(columns: Int, _ cells)`, with 1 column at least. The cells fill it row by row. A column is as wide as its
widest cell, and the last column takes the room that is left. The gaps are `space.6` between columns and `space.4`
between rows. A text in a grid stays on one line.

### Split and Area

```swift
Split(.down) {
    Area("viewer", share: 2) { Text("the picture") }
    Area("timeline", smallest: 120, folds: true) { Text("the clips") }
}
```

`Split(_ axis: Axis = .across, _ areas)`. `.across` puts the areas side by side, `.down` one over the other. Each
part between the braces is one area; a part that is not an `Area` is an area with one share.

`Area(_ name: String, share: Double = 1, smallest: Double? = nil, folds: Bool = false, _ parts)`:

- `name` is what a screen reader calls the area: the line is spoken as "splitter between viewer and timeline", with
  its place in points.
- `share` is its part of the room at the start, beside the shares of the others.
- `smallest` is the length in points it is never under, along the split.
- `folds: true` lets it fold away when the user drags the line past half of `smallest`, or when the window has no
  room for it; the line stays, and brings it back. With a share of 0 it starts folded. One the window had no room
  for comes back with its share, also when the user moved another line or folded a panel meanwhile. So does one that
  a low window held at its smallest length.
- Its parts are a column.

The line is `line.thin` in `color.line` to look at and `size.target` wide to grab. The user drags it, or tabs to it
and moves it with the arrow keys by a step, and with home and end to its limits. A double-click gives the starting
shares back. A folded area holds no parts: they are let go of and built again when it unfolds.

### Stack

```swift
Stack {
    Picture(frame, fit: .fill, name: "the frame").width(.fill).height(.fill)
    Text("00:12", rank: .accent).padding(.space3)
}
```

`Stack(_ parts)`. It is as big as its biggest part. A part that fills takes its whole box; the others sit at its
top leading corner.

### Scroll

```swift
Scroll(.down) {
    for line in lines { Text(line, verbatim: true) }
}
```

`Scroll(_ axis: Axis = .down, _ parts)`. Its parts are a column. Along its axis it takes the room that is left and
can shrink to `size.target`; its content keeps its full length. The scroll bars are thin, in `color.edge`, and show
while scrolling or when the pointer is over the area, as the system's setting says. The arrow keys, page up and
down, home and end scroll it, and it follows the keyboard's focus so that the focused part is never out of view. A
list, a tree and a table scroll by themselves and need no `Scroll`; inside a `Scroll`, the area also moves to show
the row the arrow keys walk to. A text inside a `Scroll(.across)` stays on one line.

### Spacer and Rule

`Spacer()` takes the free room of the row or column it is in and draws nothing. `Rule()` is a divider of
`line.thin` in `color.line`, on whole pixels at any screen scale. It is decoration and is not spoken.

## How a part is sized: wishes

Each part has a wish on each axis:

- `.hug`: as big as its content. Buttons, labels and tick boxes hug.
- `.fill`: takes the room that is left, shared with the other parts that fill. Text fields and lists fill.
- `.fixed(_:)`: a number of points, as `.fixed(96)`, or the value of a size token, as `.fixed(.sizeRow)`, which
  follows the theme and the text size.

`Wish` is the type of these three. A part takes another wish with `.width(_:)` and `.height(_:)`:

```swift
Text("a name").width(.fixed(240))
Picture(file: cover, name: "cover").width(.fill).height(.fixed(90))
```

These calls exist on every part (`Part`):

| Call | What it does |
|---|---|
| `.width(_ wish: Wish)`, `.height(_ wish: Wish)` | The part with this wish on that axis. |
| `.smallest(width: Double? = nil, height: Double? = nil)` | Never made smaller than this, in points. A part that fills shrinks down to it and no further. |
| `.largest(width: Double? = nil, height: Double? = nil)` | Never made larger than this, in points. |
| `.padding(_ space: Token<Double>)` | Room around the part: a step of the space scale, such as `.padding(.space6)`. |
| `.hint(_ line: String)` | One line on what it does, for the status line's hint and its tooltip (`docs/windows-and-workspaces.md`). |
| `.menu(_ menu: Menu)` | A right-click menu (`docs/controls.md`, "Menu"). |

Each returns `any Part`, so a call that exists only on one kind of part, such as `labelled()` on a slider, comes
first: `Slider("Zoom", number: zoom).labelled().hint("Makes the clips wider.")`.

**Padding and wishes.** `.padding` puts the part in a box with that room around it, and a wish written after it is
the wish of that box. So the order says where the padding goes: `.padding(.space6).width(.fixed(640))` is 640
points in all, with the padding inside; `.width(.fixed(640)).padding(.space6)` is 640 points of part with the
padding outside, 664 in all.

**A list in a window that fits.** A list fills, and asks for the height of the rows it has. In a window with no
`height` the window fits those rows when it opens and does not grow when rows are added: a new row lies below the
edge and shows only by a scroll. Give a window with a list a `height` (`docs/starting.md`).

When there is not enough room, the parts that fill shrink first, down to their smallest size. Then the window
refuses to shrink further. Nothing overlaps, and nothing is cut without a way to reach it.

## Space comes from the scale

Gaps and padding take a step of the space scale, `space.0` to `space.9` (`.space0` to `.space9` in Swift: 0, 2, 4,
6, 8, 10, 12, 16, 24 and 32 points in the bundled themes). Any other token as a gap or a padding is a mistake in
app code: a debug build stops on it. Most code names no space at all:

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

A text with `lines: .wrap` is as wide as the room on offer and as high as its lines then need. The cells of a grid,
an area that scrolls across, and a window that was given no width offer room without end, so a text there stays on
one line.

The user's text size (four steps, in the theme picker) scales every text size and every `size` token, so rows, bars
and controls grow with it. Spaces and line widths stay. The layout is done again; nothing is clipped, and a window
that is now under its smallest size grows.

## Leading and trailing

Layout is written in reading order: `.start` and `.end`, never left and right. In a right-to-left language every
part that lays others out is mirrored with no change to the app's code (`docs/accessibility.md`).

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

`body` is read once, when the part is first shown. A part holds no look and no state of its own: what it shows
comes from values. A part whose `body` is itself is a mistake. A part that draws itself is a `CustomPart`
(`docs/custom-parts.md`).

## Types on this page

- `Part`: the protocol of everything on screen; `body: any Part`. The ready-made parts give their own.
- `Parts`: the result builder of every pair of braces that holds parts. Its functions (`buildBlock`,
  `buildExpression`, `buildOptional`, `buildEither(first:)`, `buildEither(second:)`, `buildArray`) are called by
  the compiler, not by app code. Mark a property or a function `@Parts` to build a list of parts the same way:

  ```swift
  @Parts var fields: [any Part] {
      TextField("name", text: name)
      TextField("place", text: place)
  }
  ```

  and use it in braces as `for field in fields { field }`.
- `Axis`: `.across` or `.down`. Both follow the reading order.
- `Align`: `.start`, `.center` or `.end`.
- `Wish`: `.hug`, `.fill`, `.fixed(Double)`, `.fixed(Token<Double>)`.

Cost: a container is one node; a layout measures each part once and places it once, however deep it lies. A scroll
places its content again and measures none; it draws its content in strips of 128 points, each drawn when it comes
into view. `docs/resources.md` has the numbers.
