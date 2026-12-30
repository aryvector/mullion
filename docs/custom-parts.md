# Your own part

When no ready-made part fits, draw one yourself. You can also put a [system view](#hosted) in the layout, or draw parts into a
[frame of video](#block).

```swift
func draw(_ painter: Painter, in size: CGSize) {
    painter.fill(CGRect(origin: .zero, size: size), .card)
    for (place, box) in boxes(in: size).enumerated() where box.intersects(painter.area) {
        painter.fill(box, place == picked.value ? .accent : .muted)
    }
    painter.text("levels", at: CGPoint(x: 4, y: 4), size: .textSmall, .muted)
}

var follows: [Follow] { [Follow(picked), Follow(zoom)] }
```

This draws a row of bars, again each time `picked` or `zoom` changes. [The whole program](#a-whole-program) is at the end.

## The five questions

A custom part is a type that follows `CustomPart`, which is itself a `Part`. It answers five questions:

| Question | Member | Default |
|---|---|---|
| How big do you want to be? | `func size(in room: CGSize, _ theme: Theme) -> CGSize` | required |
| What do you look like? | `func draw(_ painter: Painter, in size: CGSize)` | required |
| What does a screen reader see? | `func reader(in size: CGSize, _ theme: Theme) -> ReaderItem` | required |
| What do you do with this input? | `func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool` | `false`: takes nothing |
| What is under this point? | `func item(at point: CGPoint, in size: CGSize, _ theme: Theme) -> Int?` | nil: the last item of `reader` whose box holds the point |

Six more members are optional:

| Member | What it is | Default |
|---|---|---|
| `var follows: [Follow]` | The values it shows. When one changes, the part draws again. | `[]` |
| `var movers: [Mover]` | The things that move over it, each on a layer of its own. | `[]` |
| `func takesKeys(in size: CGSize, _ theme: Theme) -> Bool` | True for a part the keyboard works: tab stops at it, and keys reach it as `Input.key`. | true when `reader` lists items |
| `func keyBox(in size: CGSize, _ theme: Theme) -> CGRect?` | The box of the item the keyboard is on, for the focus ring; nil for the whole part. Asked while the part draws, after each change. Answer it in a part with thousands of items: `reader` is then not asked for it. It is the box of the item with `focused: true`. | looks through `reader` |
| `func pointerMoved(to point: CGPoint?, in size: CGSize, _ theme: Theme)` | The pointer is at this point of the part, with no button down. Told again when the part moved under a pointer that rests, as in a scrolled area. Nil, once, when it left or the part went from under it. For what shows only under the pointer. | nothing |
| `func keyboardLeft()` | The keyboard went from the part to another one, or to none, as when the part goes. For the end of what lasts only while its keys work. | nothing |

The protocol gives `body`; do not write it.

Copy the signatures exactly: a `take` without the theme compiles, but Mullion never calls it.

- **`size`** gets the room on offer. A side that is not known yet is `.infinity`; answer with a finite size. What you answer is
  also the least it is given: a part that answers with the whole room keeps the window from getting narrower. For a part that
  fills its room, answer a small size and add `.width(.fill)`. The layout may
  still give the part another box, as with `.width(.fill)`, and `draw` is told the size it got.
- **`draw`** paints from the part's top left corner. Draw what touches `painter.area` and leave the rest out. Mullion calls
  `draw` on the next frame after a followed value changed; a part never draws on its own schedule.
- **`reader`** gives the role, name and value of the part and of each item inside it, at every level. List the items, so that
  each can be reached and changed from the keyboard. Make the list quickly, because nothing is kept. Mullion asks for it when a
  screen reader does, at each move of the pointer over the part and where a tooltip is placed. It also asks once for each frame
  in which the part changes under the pointer.
- **`take`** returns true when the part used the input. False passes it on: a key then goes to the panel, the window and the
  app, and a press to what holds the part. In a row of a list that is a press on the row, which selects it.
- **`item`** says which of the reader's items is under the point, counted from 0. Mullion shows that item's hint when the
  pointer rests there.

Every question comes with the theme the part is drawn in; in `draw` it is `painter.theme`. A place that depends on a size token,
such as `theme[.sizeRow]`, needs the same token in each answer.

[Resources](resources.md) says what a custom part costs.

## Input

Points are counted from the part's top left corner.

| Case | When |
|---|---|
| `.key(Key)` | A key, while the part has the keyboard (`takesKeys` is true). Tab and shift-tab come too, for a part with several stops of its own. Return false for them after the last stop, and tab goes on to the next part. A part that takes every tab cannot be left by the keyboard. |
| `.press(at: CGPoint, clicks: Int, held: Key.Held)` | A button went down on the part. `clicks` is 2 for the second press of a double click. |
| `.drag(to: CGPoint, held: Key.Held)` | The pointer moved with the button down. The point may lie outside the part. |
| `.release(at: CGPoint)` | The button came up. |
| `.cancel` | Escape while the button is down: call off what the drag did so far. |
| `.scroll(by: CGSize, phase: Input.Phase, momentum: Bool, held: Key.Held)` | A scroll. `momentum` is true for the distance that comes after the fingers were lifted. |
| `.magnify(by: Double, at: CGPoint, phase: Input.Phase)` | A pinch. Add `by` to the scale of what is shown: 0.1 makes it a tenth larger. |
| `.smartMagnify(at: CGPoint)` | A two-finger double tap. |
| `.swipe(Input.Swipe)` | A swipe: `.left`, `.right`, `.up` or `.down`, the way the fingers moved. |
| `.menu(at: CGPoint)` | A right click, just before the part's menu opens: select what lies there. For a menu that depends on it, use [`.menu { ... }`](controls.md#menu). A menu opened by a key is for what is selected, and is not told. |

`held` is the keys held at that event. When they change in the middle of a drag while the pointer rests, the part is sent
another `.drag` to the same point with the new keys.

`Input.Phase` is `.began` (the fingers came down, or the motion started), `.changed` (it goes on) or `.ended`. A mouse wheel
only ever says `.changed`.

```swift
func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
    guard case .magnify(let amount, _, _) = input else { return false }
    zoom.value *= 1 + amount
    return true
}
```

A `switch` over `Input` needs a `default`, because cases may be added.

A swipe on the title bar switches the workspace only when it goes left or right.

Pinch, smart magnify and swipe were not tried on a real trackpad. The [test driver](test-driver.md) sends them one step below
the system's event.

## Drag and drop

A custom part takes what is dragged onto it, and lets something be dragged out of it, with four more members. All of them are
optional.

| Member | What it is |
|---|---|
| `func dropHint(_ drop: Drop, in size: CGSize, _ theme: Theme) -> String?` | What letting go here will do, for the status line. Nil: nothing is taken here. |
| `func dropLeft()` | What was over the part left it, or was called off with escape. |
| `func drop(_ drop: Drop, in size: CGSize, _ theme: Theme)` | It was let go here. |
| `func lifts(at point: CGPoint, in size: CGSize, _ theme: Theme) -> String?` | The name of what a drag from this point takes out of the part. Nil: the drag is the part's own input. |

```swift
func dropHint(_ drop: Drop, in size: CGSize, _ theme: Theme) -> String? {
    guard case .rows = drop.what else { return nil }
    landing.value = time(at: drop.point)
    return drop.held.contains(.command) ? "Let go to put it on top." : "Let go to put it in line."
}
func dropLeft() { landing.value = nil }
func drop(_ drop: Drop, in size: CGSize, _ theme: Theme) {
    landing.value = nil
    add(drop.what, at: time(at: drop.point), onTop: drop.held.contains(.command))
}
```

- A `Drop` holds `what` is dragged ([`Dragged`](collections.md#drops)), the `point` in the part and the keys `held`.
- `dropHint` is asked at each move over the part and when the held keys change, so the part can show the landing place in a
  value it follows. Keep it quick.
- After `dropHint` answered with a line, the part hears either `drop` or `dropLeft`, once.
- `lifts` is asked at a press. Once the pointer moved, the part gets `.cancel`, and the drag goes to whatever takes
  `.part(name)`. A press that does not move stays the part's own.
- Where a drag rests at the edge of a list or a `Scroll`, that scrolls a row at a time, and the part is asked again. A part that
  scrolls what it draws itself has to do this by itself.
- A drag is never the only way: give the app a command or a button that does the same.

## ReaderItem

A `ReaderItem` is what a screen reader is told about the part, or about one item inside it.

```swift
ReaderItem(name: "timeline", value: "2 clips", items: [
    ReaderItem(.button, name: "intro", value: "0 to 4 seconds", box: introBox) { select(0) },
    ReaderItem(.button, name: "middle", value: "4 to 90 seconds", box: middleBox) { select(1) },
])
```

`ReaderItem(_ role: ReaderItem.Role = .group, name: String, value: String = "", hint: String = "", box: CGRect? =
nil, items: [ReaderItem] = [], focused: Bool = false, selected: Bool = false, actions: [(name: String, run: () -> Void)] = [],
kind: String = "", press: (() -> Void)? = nil, adjust: ((Int) -> Void)? = nil)`:

| Parameter | What it is |
|---|---|
| `role` | What kind of thing it is (below). |
| `name` | What it is called. |
| `value` | What it holds now, in words. |
| `hint` | One line on what it will do, shown when the pointer rests on it. |
| `box` | Where it is inside the part. Leave it nil for the part itself: its whole box. |
| `items` | The items inside it. |
| `focused` | True for the item the keyboard is on. While the part has the focus, the screen reader is told and the focus ring is drawn round the item's box. |
| `selected` | True for an item that is chosen. The screen reader is told; show it by more than a colour, such as a name in bold. |
| `actions` | What else can be done with it, each by a name that the screen reader lists, such as "Split here". Give the same to everyone in a menu or as a command. |
| `kind` | The name of what it is one of, in the plural: "clips", "marks". The screen reader then jumps from one of that kind to the next, in the whole window (macOS calls that a rotor). |
| `press` | What a screen reader's "press" does. A trailing closure goes here. |
| `adjust` | What a screen reader's "increase" and "decrease" do. It gets the number of steps up, negative for down. |

`ReaderItem.Role` is one of these:

- `.group`: an area that holds items, the usual role of the part itself
- `.text`: text that is read
- `.button`: something that acts when it is pressed
- `.picture`: a picture with a name
- `.slider(now: Double, in: ClosedRange<Double>)`: a number in a range that the user sets
- `.layout`: an area whose items lie at places that mean something, such as a timeline. Give it to the part itself: all that it
  lists is then told as being in it, with those that are selected
- `.layoutItem`: one thing in such an area, such as a clip

```swift
ReaderItem(.slider(now: zoom.value, in: 0.25...4), name: "zoom", adjust: { zoom.value += 0.25 * Double($0) })
```

A part that lists only what shows, as a timeline does, says how a jump goes past that:

```swift
let kinds = ["clips", "marks"]

func next(
    of kind: String, after place: Int?, forward: Bool, named fits: (String) -> Bool, in size: CGSize, _ theme: Theme
) -> Int? {
    guard kind == "clips", let clip = clip(after: place, forward, where: { fits($0.name) }) else { return nil }
    scroll(to: clip)
    return reader(in: size, theme).items.firstIndex { $0.name == clip.name }
}
```

It is asked when the reader lists no other item of that kind on that side. Scroll the next one into view and answer its place
among the reader's items as they are then. `fits` is false for a name that has not the letters the user looks for. Nil, the
default, ends the jump there. `kinds` names what can be jumped to while none of it is listed; a kind that is listed is offered
by itself.

## Follow

```swift
var follows: [Follow] { [Follow(clips), Follow(zoom, resizes: true)] }
```

`Follow(_ reading: Reading<T>, resizes: Bool = false, area: ((CGSize, Theme) -> CGRect)? = nil)` names a value the part shows.
When the value changes, the part draws again on the next frame, once a frame at most. A value that `draw` reads but
`follows` does not name does not make the part draw again.

- `resizes`: true when the change also changes how big the part wants to be. The window is then laid out again.
- `area`: the area of the part that changed, given its size and the theme worn now. Only that area is drawn again, and
  `painter.area` says so. Nil means all of it.

To follow a `ListValue`, follow its `count`, or a `Value` the app sets when the list changes.

## Mover

```swift
Mover(
    time, box: { time, size, theme in CGRect(x: time * 40, y: 0, width: theme[.lineFocus], height: size.height) },
    draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
```

`Mover(_ reading: Reading<T>, redraws: Bool = false, box: (T, CGSize, Theme) -> CGRect, draw: (Painter, CGSize) -> Void)` is
something that moves over the part on a layer of its own, such as a playhead on a timeline.

- `box`: where it is inside the part for the value, given the part's size and the theme worn now. Take a line's width from
  the theme, so that a theme with another `line.focus` moves the edge too.
- `draw`: what it looks like, in a box of the size it is given.
- `redraws`: true for what looks different with each value, such as a number that changes four times a second. Mullion then
  draws the mover again with each change, and still not the part under it.

When the value changes, Mullion moves the layer. Without `redraws` it draws neither the mover nor the part under it again,
unless the mover's size changed. A scroll draws no mover again; a change of theme does. While a menu or a tooltip lies over
the window, a mover is drawn with its part.

A size from `size(in:_:)` or a mover's box must be finite, and at most 1,000,000,000 points on a side. Anything else is a mistake,
and that part or mover is not drawn.

## Painter

A part draws only through its painter. Places are in points from the top left corner of the part's box. Colours, fonts and text
sizes come from the theme by token.

```swift
func draw(_ painter: Painter, in size: CGSize) {
    painter.fill(CGRect(origin: .zero, size: size), .card)
    painter.line(from: CGPoint(x: 0, y: 8), to: CGPoint(x: size.width, y: 8), .accent)
    painter.text("00:12", at: CGPoint(x: 4, y: 12), .muted)
    painter.clipped(to: CGRect(x: 0, y: 20, width: 80, height: 20)) {
        painter.text(painter.fitted("a long clip name", to: 80), at: CGPoint(x: 0, y: 20))
    }
}
```

| Member | What it does |
|---|---|
| `theme: Theme` | The theme everything is drawn in: `painter.theme[.space3]`. |
| `area: CGRect` | The area that needs drawing, in the part's box. |
| `isRightToLeft: Bool` | True in a [right-to-left window](#right-to-left-windows). |
| `fill(_ box: CGRect, _ color: Token<Color>, rounded: Bool = false)` | A filled box in a colour of the theme: `painter.fill(box, .card)`. `rounded` gives it the corners of Mullion's own controls, which are square unless the theme sets `radius`. |
| `fill(_ box: CGRect, color: Color)` | A filled box in a colour that is data, such as a swatch. |
| `outline(_ box: CGRect, _ color: Token<Color> = .edge, width: Token<Double> = .lineThin, rounded: Bool = false)` | The outline of a box, drawn inside it. `rounded` as for `fill`. |
| `rule(across box: CGRect, _ color: Token<Color> = .line, width: Token<Double> = .lineThin)` | A line along the top edge of the box, on whole pixels. |
| `line(from: CGPoint, to: CGPoint, _ color: Token<Color> = .ink, width: Token<Double> = .lineThin)` | A straight line, square at its ends. |
| `path(_ path: CGPath, fill: Token<Color>? = nil, line: Token<Color>? = nil, width: Token<Double> = .lineThin)` | A path: filled in one colour, drawn along in another, or both. |
| `picture(_ image: CGImage, in box: CGRect, fit: Picture.Fit = .fit)` | A picture, centred in the box: `.fit`, `.fill`, `.stretch` or `.trueSize` (below). |
| `text(_ text: String, at corner: CGPoint, size: Token<Double> = .textBody, _ color: Token<Color> = .ink, face: Text.Face = .mono, bold: Bool = false)` | One line of text, drawn as given. `corner` is the top left corner of its line box, which is `lineHeight(size)` tall. |
| `lineHeight(_ size: Token<Double> = .textBody) -> Double` | How tall a line of text of that size is. |
| `width(of text: String, size: Token<Double> = .textBody, face: Text.Face = .mono, bold: Bool = false) -> Double` | How wide the text will be drawn, to place what follows it. |
| `fitted(_ text: String, to width: Double, size: Token<Double> = .textBody) -> String` | The text, or as much of it as fits in `width` with "…" at its end. |
| `clipped(to box: CGRect, _ draw: () -> Void)` | Draws what `draw` draws only inside the box. |
| `moved(by offset: CGPoint, scale: Double = 1, _ draw: () -> Void)` | Draws what `draw` draws moved by `offset`, then `scale` times as large from there. |

**Colours and sizes.** An app's own colours are tokens too: `painter.fill(box, Token<Color>("app.clip.voice"))`
([Tokens and themes](tokens-and-themes.md)). The shape of the part is yours, and you may give it in points. A size from a token,
such as `theme[.sizeRow]` in `size(in:_:)`, grows with the user's text size; a typed number stays.
A part as wide as its words asks the theme: `theme.width(of: name)` takes the size, the face and `bold` as the painter's does.

**Pictures.** A picture keeps its shape, except with `.stretch`. Its edges lie on whole pixels, and nothing is drawn outside the
box. With `.trueSize`, one pixel of the image is one point. The painter does not say where the picture landed. For `.fit`, scale the image by
the smaller of box width over image width and box height over image height, and centre it.

The painter holds no state of its own. The same calls give the same pixels in a window, in a picture for a test and in a block.

### Right-to-left windows

Mullion does not turn a custom part round: it draws, and counts its input, from the left in every window. To draw from the right,
ask `painter.isRightToLeft`, in `draw` and in a mover's `draw`:

```swift
let start = painter.isRightToLeft ? size.width - 8 : 8
painter.text("00:12", at: CGPoint(x: start, y: 4))
```

`take` is not told the direction. If the part places things from the right, keep that choice where `take` can read it.

## Hosted

```swift
Hosted("program viewer", view: videoView)
    .width(.fill)
    .height(.fill)
```

`Hosted(_ name: String, view: NSView, lifts: ((CGPoint) -> String?)? = nil, wears: ((Theme) -> Void)? = nil)` puts a
system view in a box of the layout. Use it for content Mullion cannot draw, such as
a video frame from the graphics card. Import `AppKit` for `NSView`.

- `name` is what a screen reader calls the view.
- The view asks for the size the system says fits it, so give it a width and a height.
- Mullion draws nothing in the box. What it draws over the box, such as a menu, lies over the view.
- In a `Stack`, a part over the view that takes the pointer gets the press. Beside it the view does.
- `Hosted("source viewer", view: videoView) { point in "source" }` lets something be dragged out of the view: `lifts:` answers with
  the name for `.part(name)`, or nil where nothing is there to take. The pointer is Mullion's then, and the view hears no press, no
  scroll and no gesture. A press that takes nothing out is one on what holds the view, such as a row of a list.
- `wears:` is called with the theme when the view comes into a window, and at each change of the theme, the text size or "more
  contrast". `theme.font(.textProse, face: .prose, bold: false)` is one of the theme's two faces as an `NSFont`, in the size of a
  `text` token; `theme[.ink]` is a colour:

  ```swift
  Hosted("script", view: script, wears: { theme in
      script.font = theme.font(.textProse, face: .prose)
      let ink = theme[.ink]
      script.textColor = NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha)
  })
  ```

- To stop work while the view is not seen, use [`onScreen`](controls.md#onscreen).
- A view that takes the keyboard is in the focus order. A click into it gives it the keyboard, and Mullion's focus moves to it.
  A dialog takes the keyboard from it.
- A scrolled area cuts the view off at its edge.

## Block

A block draws parts into a picture instead of a window: a title bar, a card or a label in a frame of video that looks exactly
like the app.

```swift
let card = Block(theme: "dark", scale: 2) {
    Window("inspect", width: 520) {
        Heading("map key")
        Text("the gate is north of the hill")
    }
}
// The same input gives the same pixels. False: nothing was drawn, as into a target of another format.
guard card.draw(at: 1.25, into: target) else { return }
```

`Block(theme: String, scale: Double = 1, clear: Bool = false, moreContrast: Bool = false, tokens: TokenSet? =
nil, _ window: () -> Window)` draws a window with its title bar.

| Parameter | What it is |
|---|---|
| `theme` | The name of the theme it is drawn in, which need not be the app's. |
| `scale` | Pixels for one point: 2 for sharp text. |
| `clear` | False fills the whole block with the theme's `color.bg` first. True leaves what is in the target behind the parts, for a block laid over footage. |
| `moreContrast` | True takes the theme's colours for more contrast. |
| `tokens` | The token set the theme is taken from; Mullion's own when nil. |

A theme that does not exist, or a scale that is not above 0 or is over 1,000, is a mistake and makes no block.

`Block(theme:scale:clear:moreContrast:tokens:_:)` also takes parts between the braces instead of a window. They are drawn one
under the other, with no window, gap or padding. The block is as big as the parts ask:
`Column { … }.width(.fixed(640)).height(.fixed(360))` makes one of 640 by 360 points. For room inside that box, pad first and
fix after: `Column { … }.padding(.space6).width(.fixed(640)).height(.fixed(360))` ([Layout](layout.md)).

A block has no input and no focus. What makes sense in it: window, title bar, panel, heading, text, rule, list, table, tick box,
progress, meter, key chip, picture and custom parts. It reads in the app's direction, from the right in a right-to-left language.

### Draw it

- `size: CGSize`: how big the block is, in points.
- `pixels: (width: Int, height: Int)`: how big its target must be, in pixels: the size times the scale.
- `draw(at time: Double, into target: CVPixelBuffer) -> Bool`: draws into a pixel buffer of the format
  `kCVPixelFormatType_32BGRA`.
- `draw(at time: Double, into target: any MTLTexture) -> Bool`: draws into a Metal texture of the format `bgra8Unorm` or
  `bgra8Unorm_srgb`.

Both draw from the target's top leading corner. They return false and draw nothing for another format, or for a buffer the
system does not hand out. The compiler warns if you drop the answer.

A texture the processor cannot write is a mistake: the answer is false and nothing is drawn. Such a texture is private, memoryless
or only for the screen, has more than one sample, or is not two-dimensional. A texture made from a plane of a surface is drawn into that plane directly.
Any other is filled from memory that is given back before the call returns.

You own the target, and Mullion keeps no frame. While the block is the same, you may use a drawn target again.

Import `CoreVideo` for `CVPixelBuffer`, `CoreGraphics` for `CGImage` and `CGContext`, and `Metal` for `MTLTexture`.

### Change it over time

A block is a snapshot. You make it on the main thread, where its parts are laid out once. After that it holds no part, no
`Value` and no watcher, so `draw` runs on any thread. To show a changed value, make a new block.

`Block(from keys: [(at: Double, block: Block)])` joins blocks into one that shows another from each of these times on.
`draw(at:)` picks the last block whose time is not after the time asked for, and the first one before all of them. The time has no
other effect, and nothing moves between two blocks. For motion, make a block for each frame.

The first block in a program without a window also reads the fonts, so make it while the program starts. It took 15 ms on the
main thread in an optimised build, for 1920 by 1080 pixels with ten lines of text. The first block after a window's first frame
took 0.9 ms, and the next 0.3 ms.

### Show it in a window

No call gives you a block as an image. Draw it into a pixel buffer and make a `CGImage` of that buffer, as `card()` does in
[the whole program](#a-whole-program).

No form of `Picture` follows a reading. To show a block that changes with a value, write a custom part that follows the value and
makes a new block in `draw`, which runs on the main thread. `Frame` in `Samples/panels` does this.

A picture read from a file may not be decoded yet when a block is made. Give a block its pictures with
`Picture(_ pixels: CGImage, …)`.

## A whole program

```swift
import CoreGraphics
import CoreVideo
import Mullion

/// Bars of a few levels. A click or the arrow keys pick one; a pinch makes them wider; a line stands at `time`.
struct Bars: CustomPart {
    let levels: [Double]
    let picked: Value<Int>
    let zoom: Value<Double>
    let time: Value<Double>
    let said: Value<String>

    func size(in room: CGSize, _ theme: Theme) -> CGSize {
        CGSize(width: 320, height: 80)
    }

    /// The box of each bar in a part of that size.
    private func boxes(in size: CGSize) -> [CGRect] {
        let wide = 24 * zoom.value
        return levels.enumerated().map { place, level in
            CGRect(x: Double(place) * (wide + 4), y: size.height * (1 - level), width: wide, height: size.height * level)
        }
    }

    func draw(_ painter: Painter, in size: CGSize) {
        painter.fill(CGRect(origin: .zero, size: size), .card)
        for (place, box) in boxes(in: size).enumerated() where box.intersects(painter.area) {
            painter.fill(box, place == picked.value ? .accent : .muted)
        }
        painter.text("levels", at: CGPoint(x: 4, y: 4), size: .textSmall, .muted)
    }

    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        switch input {
        case .press(let point, _, _):
            guard let place = boxes(in: size).firstIndex(where: { $0.contains(point) }) else { return false }
            picked.value = place
            said.value = "a click picked bar \(place + 1)"
        case .key(.left) where picked.value > 0: picked.value -= 1
        case .key(.right) where picked.value < levels.count - 1: picked.value += 1
        case .magnify(let amount, _, .changed): zoom.value = min(max(zoom.value * (1 + amount), 0.5), 3)
        case .smartMagnify: zoom.value = 1
        case .swipe(let way): said.value = "a swipe \(way)"
        default: return false
        }
        return true
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            name: "Levels", value: "\(levels.count) bars",
            items: boxes(in: size).enumerated().map { place, box in
                ReaderItem(
                    .button, name: "Bar \(place + 1)", value: "\(Int(levels[place] * 100)) percent",
                    hint: "Picks this bar.", box: box, focused: place == picked.value
                ) { [picked] in picked.value = place }
            })
    }

    var follows: [Follow] { [Follow(picked), Follow(zoom)] }

    var movers: [Mover] {
        [
            Mover(
                time,
                box: { time, size, theme in CGRect(x: time, y: 0, width: theme[.lineFocus], height: size.height) },
                draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
        ]
    }
}

@main
struct Own: App {
    let picked = Value(0)
    let zoom = Value(1.0)
    let time = Value(40.0)
    let said = Value("nothing reached the bars yet")

    var commands: [Command] {
        [
            Command("time.on", name: "Move the line", key: .command("l"), hint: "Moves the line along the bars.") {
                time.value = time.value >= 300 ? 0 : time.value + 20
            }
        ]
    }

    var window: Window {
        Window("own", width: 520) {
            Heading("a part of the app's own")
            Bars(levels: [0.3, 0.8, 0.5, 0.95], picked: picked, zoom: zoom, time: time, said: said)
            Text(said, rank: .muted)
            Heading("a block", level: 2)
            if let card = Self.card() { Picture(card, fit: .trueSize, name: "A card drawn as a block") }
        }
    }

    /// A light card, whatever the window wears, drawn into a pixel buffer as a frame of video would be, and
    /// shown here as a picture.
    static func card() -> CGImage? {
        let block = Block(theme: "light", scale: 2) {
            Window("inspect", width: 240) {
                Heading("map key")
                Text("the gate is north of the hill")
            }
        }
        var made: CVPixelBuffer?
        let surfaced = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, block.pixels.width, block.pixels.height, kCVPixelFormatType_32BGRA, surfaced, &made)
        guard let made, block.draw(at: 0, into: made) else { return nil }
        CVPixelBufferLockBaseAddress(made, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(made, .readOnly) }
        let order = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGColorSpace(name: CGColorSpace.sRGB).flatMap { space in
            CGContext(
                data: CVPixelBufferGetBaseAddress(made), width: block.pixels.width, height: block.pixels.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space, bitmapInfo: order)
        }?.makeImage()
    }
}
```

- Click a bar to pick it: it takes the accent colour, and the line under the bars says so.
- Tab to the bars and use the left and right arrows: the focus ring goes round the picked bar.
- Pinch to make the bars wider.
- Press ⌘L to move the accent line. It is a mover, so the bars under it are not drawn again.
- A screen reader finds "Levels, 4 bars", and each bar as a button it can press.
- The card under the bars is a block in the light theme, at scale 2.
