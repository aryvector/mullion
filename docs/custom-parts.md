# Your own part

What you will have at the end: a part the app draws itself, which answers the five questions every part answers,
draws with the painter, takes clicks, keys and trackpad gestures, tells a screen reader what it shows, redraws only
when a value it follows changes, and has a mark on a layer of its own that moves without drawing; a view of the
system's in a box of the layout; and a block, the same parts drawn into a pixel buffer.

## A complete app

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

Click a bar: it is filled in the accent colour and the line under the bars says so. Tab to the bars and use the
left and right arrows: the focus ring goes round the picked bar. Pinch on a trackpad: the bars get wider. ⌘L moves the accent line along the bars; it is a
mover, so the bars under it are not drawn again. A screen reader finds "Levels, 4 bars" and each bar as a button it
can press. Under the bars, the card is a block drawn in the light theme into a pixel buffer, at scale 2.

## The five questions

A custom part is a type that follows `CustomPart`, which is a `Part`. It answers five questions:

| Question | Member | Default |
|---|---|---|
| How big do you want to be? | `func size(in room: CGSize, _ theme: Theme) -> CGSize` | required |
| What do you look like? | `func draw(_ painter: Painter, in size: CGSize)` | required |
| What is under this point? | `func item(at point: CGPoint, in size: CGSize, _ theme: Theme) -> Int?` | nil: Mullion takes the last item of `reader` whose box holds the point |
| What do you do with this input? | `func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool` | takes nothing: `false` |
| What does a screen reader see? | `func reader(in size: CGSize, _ theme: Theme) -> ReaderItem` | required: a part without it does not compile |

and three more members:

| Member | What it is | Default |
|---|---|---|
| `var follows: [Follow]` | The values it shows. When one changes, the part is asked to draw again. | `[]` |
| `var movers: [Mover]` | The things that move over it, each on a layer of its own. | `[]` |
| `func takesKeys(in size: CGSize, _ theme: Theme) -> Bool` | True for a part the keyboard works: tab stops at it, and keys reach it as `Input.key`. | true when `reader` lists items, false otherwise |

`body` is given by the protocol; do not write it.

Every question is asked with the theme the part is drawn in (`draw` has it as `painter.theme`): when a place comes
from a size token (`theme[.sizeRow]`), it is worked out with the same token where the part draws, where it is
pressed and where its items are. An answer written in another form, such as `take` without the theme, compiles and
is never asked, since the defaults above stand in for it.

- **`size(in:_:)`**: the room on offer, and the theme for sizes by token (`theme[.sizeRow]`). A side that is not
  known yet is without end (`.infinity`): answer a finite size. The part may then be given another box by its
  wishes (`.width(.fill)`), and `draw` is told the size it got.
- **`draw(_:in:)`**: drawing calls on the painter, inside a box of `size`, from its top left corner.
  `painter.area` is the part of the box that needs drawing: draw what touches it and leave the rest out. A part
  never draws on its own schedule; Mullion asks it, on the next frame, after a followed value changed.
- **`item(at:in:_:)`**: which of the reader's items is under the point, counted from 0. Mullion shows that item's
  hint when the pointer rests there. Left out, or nil, Mullion takes the last item whose box holds the point.
- **`take(_:in:_:)`**: true when the part used the input; false passes it on, so a key goes on to the panel, the
  window and the app.
- **`reader(in:_:)`**: its role, name and value, and the same for each item inside it. A part with items lists them,
  so that each can be reached and changed from the keyboard; items inside items are read too, at every level. It
  is asked when a screen reader asks, at each move of the pointer over the part, and once for each frame in which the
  part changes under the pointer; once more where a tooltip is placed. Nothing is kept, so make the list quickly.

## Input

What reaches a custom part. Points are counted from the part's top left corner, in a right-to-left window too.

| Case | When |
|---|---|
| `.key(Key)` | A key, while the part has the keyboard (`takesKeys` true). |
| `.press(at: CGPoint, clicks: Int, held: Key.Held)` | A button went down on the part; `clicks` is 2 for the second of a double click; `held` the keys held. |
| `.drag(to: CGPoint, held: Key.Held)` | The pointer moved with the button down. The point may lie outside the part. `held` the keys held at this move, which may be others than at the press. |
| `.release(at: CGPoint)` | The button came up. |
| `.cancel` | Escape while the button is down: what the drag did so far is called off. |
| `.scroll(by: CGSize, phase: Input.Phase, momentum: Bool, held: Key.Held)` | A scroll. `momentum` is true for the distance that comes after the fingers were lifted; `held` the keys held at this event. |
| `.magnify(by: Double, at: CGPoint, phase: Input.Phase)` | A pinch. `by` is added to the scale of what is shown: 0.1 makes it a tenth larger. |
| `.smartMagnify(at: CGPoint)` | A two-finger double tap. |
| `.swipe(Input.Swipe)` | A swipe: `.left`, `.right`, `.up` or `.down`. |

`Input.Phase` is `.began` (the fingers came down, or the motion started), `.changed` (it goes on; a mouse wheel
only ever says this) or `.ended`. `Input.Swipe` is `.left`, `.right`, `.up` or `.down`: the way the fingers moved. A swipe on the title bar switches
the workspace only when it is to the left or the right.

```swift
func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
    guard case .magnify(let amount, _, _) = input else { return false }
    zoom.value *= 1 + amount
    return true
}
```

A `switch` over `Input` needs a `default`: cases may be added.

A real pinch, smart magnify and swipe from a trackpad were not tried on a real trackpad; the test driver's
`gesture` commands send them one step below the system's event (`docs/test-driver.md`).

## ReaderItem

```swift
ReaderItem(name: "timeline", value: "2 clips", items: [
    ReaderItem(.button, name: "intro", value: "0 to 4 seconds", box: introBox) { select(0) },
    ReaderItem(.button, name: "middle", value: "4 to 90 seconds", box: middleBox) { select(1) },
])
```

`ReaderItem(_ role: ReaderItem.Role = .group, name: String, value: String = "", hint: String = "", box: CGRect? =
nil, items: [ReaderItem] = [], focused: Bool = false, selected: Bool = false, press: (() -> Void)? = nil, adjust:
((Int) -> Void)? = nil)`:

| Parameter | What it is |
|---|---|
| `role` | What kind of thing it is (below). |
| `name` | What it is called. |
| `value` | What it holds now, in words. |
| `hint` | One line on what it will do, shown when the pointer rests on it. |
| `box` | Where it is inside the part. Nil for the part itself: its whole box. |
| `items` | The items inside it, for the part itself or for an item that holds others. |
| `focused` | True for the item the keyboard is on while the part has the focus: the screen reader is told so, and the focus ring is drawn round its box. |
| `selected` | True for an item that is chosen, as a clip: the screen reader is told so. Show it by more than a colour, as a name in bold. |
| `press` | What a screen reader's "press" does. A trailing closure goes here. |
| `adjust` | What a screen reader's "increase" and "decrease" do, by that many steps up (negative for down). |

`ReaderItem.Role`:

- `.group`: an area that holds items (the usual role of the part itself);
- `.text`: text that is read;
- `.button`: something that acts when it is pressed;
- `.picture`: a picture with a name;
- `.slider(now: Double, in: ClosedRange<Double>)`: a number in a range that the user sets.

```swift
ReaderItem(.slider(now: zoom.value, in: 0.25...4), name: "zoom", adjust: { zoom.value += 0.25 * Double($0) })
```

## Follow

```swift
var follows: [Follow] { [Follow(clips), Follow(zoom, resizes: true)] }
```

`Follow(_ reading: Reading<T>, resizes: Bool = false, area: ((CGSize, Theme) -> CGRect)? = nil)`: a value the part
shows. When it changes, the part draws again on the next frame, once a frame at most.

- `resizes: true` when the change also changes how big the part wants to be: the window is laid out again.
- `area`: the area of the part that changed, given its size and the theme worn now. Nil for all of it. Only that area
  is drawn again, and `painter.area` says so.

A custom part that follows a value is also the way to show a block that changes with it: there is no form of
`Picture` that follows a reading, and a block is a snapshot. The part follows the value and makes a new block in
`draw`, which runs on the main thread, where a block may be made (`Samples/panels`, `Frame`).

A `ListValue` is followed through its `count`, or through a `Value` the app sets when the list changes. Values the
part reads in `draw` but does not name in `follows` do not make it draw again.

## Mover

```swift
Mover(
    time, box: { time, size, theme in CGRect(x: time * 40, y: 0, width: theme[.lineFocus], height: size.height) },
    draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
```

`Mover(_ reading: Reading<T>, box: (T, CGSize, Theme) -> CGRect, draw: (Painter, CGSize) -> Void)`: something that
moves over the part on a layer of its own, as a playhead on a timeline. `box` is where it is inside the part for the
value, given the part's size and the theme worn now, for a size of the look such as the width of a line: a theme
with another `line.focus` moves the edge. `draw` is what it looks like, in a box of the size it is given. When the
value changes, the layer is moved: neither the mover nor the part under it is drawn again, unless the mover's size
changed. A scroll draws no mover again; a change of theme does. While a menu or a tooltip lies over the window, a
mover is drawn with its part instead.

A size from `size(in:_:)` or a mover's box that is no number or has no end is a mistake: that part or mover is
not drawn. So is a size over 1,000,000,000 points on a side.

## Painter

The only way a part draws. Colours, fonts and sizes are asked from the theme by token. Places are in points from
the top left corner of the part's box, in a right-to-left window too: a part of the app's own is not turned
round, and `isRightToLeft` says the direction. A painter holds no state of its own, so the same calls give the same
pixels in a window, in a picture for a test and in a block.

| Member | What it does |
|---|---|
| `theme: Theme` | The theme everything is drawn in: `painter.theme[.space3]`. |
| `area: CGRect` | The area that needs drawing, in the part's box. |
| `isRightToLeft: Bool` | True in a right-to-left window (below). |
| `fill(_ box: CGRect, _ color: Token<Color>)` | A filled box in a colour of the theme: `painter.fill(box, .card)`. |
| `fill(_ box: CGRect, color: Color)` | A box in a colour given by value, for a part that shows colours as its data, such as a swatch. |
| `outline(_ box: CGRect, _ color: Token<Color> = .edge, width: Token<Double> = .lineThin)` | The outline of a box, drawn inside it. |
| `rule(across box: CGRect, _ color: Token<Color> = .line, width: Token<Double> = .lineThin)` | A line along the top edge of the box, on whole pixels. |
| `line(from: CGPoint, to: CGPoint, _ color: Token<Color> = .ink, width: Token<Double> = .lineThin)` | A straight line, square at its ends. |
| `path(_ path: CGPath, fill: Token<Color>? = nil, line: Token<Color>? = nil, width: Token<Double> = .lineThin)` | A path: filled in one colour, drawn along in another, or both. |
| `picture(_ image: CGImage, in box: CGRect, fit: Picture.Fit = .fit)` | A picture in a box: `.fit`, `.fill` or `.trueSize`, centred in the box with its own shape kept, its edges on whole pixels; one pixel of the image is one point. Nothing is drawn outside the box. Where it landed is not handed back: for `.fit` it is the image's size times the smaller of the two shares, box width over image width and box height over image height, centred. |
| `text(_ text: String, at corner: CGPoint, size: Token<Double> = .textBody, _ color: Token<Color> = .ink, face: Text.Face = .mono, bold: Bool = false)` | One line of text. `corner` is the top left corner of its line box, which is `lineHeight(size)` tall. The text is drawn as given. |
| `lineHeight(_ size: Token<Double> = .textBody) -> Double` | How tall a line of text of that size is. |
| `width(of text: String, size: Token<Double> = .textBody, face: Text.Face = .mono, bold: Bool = false) -> Double` | How wide the text will be drawn, to place what follows it. |
| `fitted(_ text: String, to width: Double, size: Token<Double> = .textBody) -> String` | The text, or as much of it as fits in `width` with "…" at its end. |
| `clipped(to box: CGRect, _ draw: () -> Void)` | Draws what `draw` draws only inside the box. |
| `moved(by offset: CGPoint, scale: Double = 1, _ draw: () -> Void)` | Draws what `draw` draws moved by `offset`, then `scale` times as large from there. |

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

An app's own colours are tokens too: `painter.fill(box, Token<Color>("app.clip.voice"))`
(`docs/tokens-and-themes.md`). Colours, faces and text sizes come from the theme by token; `fill(_:color:)` is
there for colours that are data. The geometry of a part is the app's own and is given in points, as the example
does (a part of 320 by 80, bars 24 points wide). A size taken from a token, as `theme[.sizeRow]` in `size(in:_:)`,
grows with the user's text size; a typed one stays. Mullion's own code has no typed colour or size; that is a rule
for the kit, not for an app.

A custom part is not turned round in a right-to-left window: it draws as in a left-to-right one, and its input
counts from the left. `painter.isRightToLeft` says the direction, so the part can draw from the right itself, in
`draw` and in a mover's `draw`:

```swift
let start = painter.isRightToLeft ? size.width - 8 : 8
painter.text("00:12", at: CGPoint(x: start, y: 4))
```

`take` is not told the direction. A part that places things from the right keeps that choice where `take` can
read it.

## Hosted

```swift
Hosted("program viewer", view: videoView)
    .width(.fill)
    .height(.fill)
```

`Hosted(_ name: String, view: NSView)`: a view of the system's in a box of the layout, for content Mullion cannot
draw, such as a video frame from the graphics card. Mullion gives the view its box, draws nothing in it, and keeps
it in the focus order when the view takes the keyboard. What Mullion draws over the box, as a menu, lies over the
view. `name` is what a screen reader calls it. The view asks for the size the system says fits it: give it a width
and a height. Import `AppKit` for `NSView`. A click into the view gives it the keyboard, and Mullion's focus moves
to it; a dialog takes the keyboard from it. A scrolled area cuts the view off at its edge.

## Block

A block is a tree of parts drawn into a picture instead of a window: a title bar, a card or a label in a frame of
video that looks exactly like the app.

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

- `Block(theme: String, scale: Double = 1, clear: Bool = false, moreContrast: Bool = false, tokens: TokenSet? =
  nil, _ window: () -> Window)`: a window with its title bar, drawn as a picture.
- `Block(theme:scale:clear:moreContrast:tokens:_:)` with parts between the braces instead of a window: the parts
  one under the other, with no window around them, no gap between them and no padding. The block is as big as the
  parts ask: a part with fixed wishes sets its size, as `Column { … }.width(.fixed(640)).height(.fixed(360))` makes
  a block of 640 by 360 points. For room inside that box, pad first and fix after:
  `Column { … }.padding(.space6).width(.fixed(640)).height(.fixed(360))` (`docs/layout.md`, "Padding and wishes").
- `theme`: the name of the theme it is drawn in, which need not be the app's. `scale`: pixels for one point, 2 for
  sharp text. `clear: false`, the default, first fills the whole block with `color.bg` of its theme; `clear: true`
  leaves what is behind the parts as it is in the target, for a block laid over footage.
  `moreContrast: true` takes the theme's colours for more contrast. `tokens`: the token set the theme is taken
  from; Mullion's own when nil. A theme that does not exist, or a scale that is not above 0 or is over
  1,000, makes no block and is a mistake.
- `size: CGSize`: how big it is, in points. `pixels: (width: Int, height: Int)`: how big a target for it is, in
  pixels: its size times its scale.
- `draw(at time: Double, into target: CVPixelBuffer) -> Bool`: draws into a pixel buffer of the format
  `kCVPixelFormatType_32BGRA`, from its top leading corner. False, and nothing drawn, for another format or a
  buffer the system does not hand out: the compiler warns where the answer is dropped, here and below.
- `draw(at time: Double, into target: any MTLTexture) -> Bool`: draws into a Metal texture of the format
  `bgra8Unorm` or `bgra8Unorm_srgb`. A texture made from a plane of a surface is drawn into that plane directly;
  any other is filled from memory that is given back before this returns. False for another format. A texture the
  processor cannot write (private, memoryless or only for the screen, of more than one sample, not
  two-dimensional) is a mistake: false, and nothing drawn.
- `Block(from keys: [(at: Double, block: Block)])`: one block that shows another from each of these times on.
  `draw(at:)` picks the last whose time is not after the time asked for, and the first before all of them. Nothing
  moves between two of them.

The rules of a block:

- **It is a snapshot.** It is made on the main thread, where the parts are laid out and what they draw is written
  down once. After that it holds no part, no `Value` and no watcher, and `draw` runs on any thread. Changing a
  value later does not change the block: make a new one.
- **The first one costs more in a program without a window.** It also reads the fonts, which a window does otherwise:
  15 ms on the main thread in an optimised build, against 0.9 ms for the first block after a window's first frame
  and 0.3 ms for the next (a block of 1920 by 1080 pixels with ten lines of text). Make it while the program starts.
- **No clock, no input, no focus.** The time only selects among the blocks of `Block(from:)`. Motion is the
  caller's work: it makes blocks frame by frame, or changes values and makes a block of each.
- **The caller owns the target.** Mullion draws into it and keeps no frame. A drawn target may be kept and used
  again while the block is the same.
- **Pictures as pixels.** A picture read from a file may not be decoded yet when a block is made: give a block its
  pictures with `Picture(_ pixels: CGImage, …)`.
- **No call gives a block as a picture.** To show a block in a window, draw it into a pixel buffer and make a
  `CGImage` of that buffer, as `card()` in the example above does in about fifteen lines of system code.
- **What makes sense in a picture**: window, title bar, panel, heading, text, rule, list, table, tick box,
  progress, meter, key chip, picture, and custom parts.
- **The app's direction.** A block reads as the app's windows do: from the right in a right-to-left language.

Import `CoreVideo` for `CVPixelBuffer`, `CoreGraphics` for `CGImage` and `CGContext`, and `Metal` for
`MTLTexture`.

## Types on this page

`CustomPart`, `Painter`, `Input`, `Input.Phase`, `Input.Swipe`, `ReaderItem`, `ReaderItem.Role`, `Follow`, `Mover`,
`Hosted`, `Block`.

Cost: a custom part is one node. A change of a followed value draws the area the part names, once a frame at most.
A mover is one layer the size of its box, and moving it draws nothing. A hosted view is one node and the view. A
block holds the marks of one drawing, a few hundred bytes for each part; `draw` fills the target's pixels once and
keeps nothing between two calls. One block of 1920 by 1080 pixels drew in 0.38 ms in a debug build, against a
budget of 4 ms.
