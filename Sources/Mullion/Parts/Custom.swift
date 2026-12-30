import CoreGraphics

/// A part an app draws itself, when no ready-made part fits: a timeline, a waveform, a graph (spec section 11).
///
/// ```swift
/// struct Bars: CustomPart {
///     let levels: Value<[Double]>
///
///     func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 240, height: 64) }
///
///     func draw(_ painter: Painter, in size: CGSize) {
///         for (place, level) in levels.value.enumerated() {
///             let bar = CGRect(x: Double(place) * 12, y: size.height * (1 - level), width: 8, height: size.height * level)
///             if bar.intersects(painter.area) { painter.fill(bar, .accent) }
///         }
///     }
///
///     func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
///         ReaderItem(.picture, name: "levels", value: "\(levels.value.count) bars")
///     }
///
///     var follows: [Follow] { [Follow(levels)] }
/// }
/// ```
///
/// A custom part answers five questions: how big it wants to be, what it looks like, what is under a point,
/// what it does with input, and what a screen reader sees. The last is not optional: no answer, no part. Each
/// is asked with the theme the part is drawn in, so that a box made from a token is the same box everywhere. It
/// never draws on its own schedule: it names the values it shows in `follows`, and Mullion asks it to draw the
/// area that changed on the next frame. What moves over it, as a playhead does, goes into `movers`.
///
/// Cost: one node. A change of a followed value draws the area the part names, once a frame at most. A mover
/// that moves draws nothing: its layer is moved.
@MainActor public protocol CustomPart: Part {
    /// How big it wants to be, given the room on offer. A side that is not known yet is without end.
    func size(in room: CGSize, _ theme: Theme) -> CGSize

    /// What it looks like: drawing calls on the painter, inside a box of `size`. `painter.area` is what
    /// needs drawing.
    func draw(_ painter: Painter, in size: CGSize)

    /// Which of the reader's items is under this point, counted from 0, if any. Mullion shows that item's hint
    /// when the pointer rests there. Asked by box when the part does not answer it, or answers nil.
    func item(at point: CGPoint, in size: CGSize, _ theme: Theme) -> Int?

    /// The kinds of its items (`ReaderItem(kind:)`) a screen reader is offered to jump to while none of them is listed, as the
    /// marks of a timeline that stand further on. A kind that is listed is offered by itself.
    var kinds: [String] { get }

    /// A screen reader jumps to the next item of a kind, or back to the one before, and the reader lists none any more on that
    /// side: a timeline tells the clips that show. Scroll the next one there is into view, and answer its place among the
    /// reader's items as they are then, counted from 0. Nil where there is no other, and where the part lists all it has.
    /// - Parameters:
    ///   - place: where the jump starts among the reader's items now. Nil when it starts outside them.
    ///   - fits: false for a name that has not the letters the user looks for. Without such letters every name fits.
    func next(
        of kind: String, after place: Int?, forward: Bool, named fits: (String) -> Bool, in size: CGSize, _ theme: Theme
    ) -> Int?

    /// What it does with a key, a click, a drag, a scroll or a trackpad gesture. False passes the input on.
    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool

    /// The pointer moved over the part, with no button down, or left it: then the point is nil, once. For what the part
    /// shows only under the pointer. Told as well when the part moves under a pointer that rests, and when it goes.
    func pointerMoved(to point: CGPoint?, in size: CGSize, _ theme: Theme)

    /// The keyboard went from the part to another one, or to none, as when the part goes: the end of what lasts only while
    /// its keys work.
    func keyboardLeft()

    /// What a screen reader sees: its role, name and value, and the same for each item inside it.
    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem

    /// The box of the item the keyboard is on, which the focus ring goes round. Nil for the whole part. Asked while it
    /// draws, after every change: a part with thousands of items answers it without making them. It is the box of the
    /// item that `reader` says is focused.
    func keyBox(in size: CGSize, _ theme: Theme) -> CGRect?

    /// What letting go of something dragged at this point will do, in one line for the status line. Nil where the part
    /// takes nothing. Asked at each move of the pointer over the part and when the held keys change, so the part can
    /// show the place in a value it follows.
    func dropHint(_ drop: Drop, in size: CGSize, _ theme: Theme) -> String?

    /// What was dragged over the part, after it answered `dropHint`, left it or was called off with escape.
    func dropLeft()

    /// Something was let go on the part where it answered `dropHint`. No `dropLeft` follows.
    func drop(_ drop: Drop, in size: CGSize, _ theme: Theme)

    /// The name of what a drag that starts at this point takes out of the part, for `Dragged.part`. Nil where a drag
    /// is the part's own input. Asked at a press.
    func lifts(at point: CGPoint, in size: CGSize, _ theme: Theme) -> String?

    /// The values it shows. When one changes, the part is asked to draw again.
    var follows: [Follow] { get }

    /// The things that move over it, each on a layer of its own.
    var movers: [Mover] { get }

    /// True for a part the keyboard works: tab stops at it, and keys reach it as input.
    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool
}

extension CustomPart {
    /// A custom part is made of nothing else.
    public var body: any Part { CustomHolder(part: self) }

    /// None: Mullion asks the reader's items by box, the last whose box holds the point.
    public func item(at point: CGPoint, in size: CGSize, _ theme: Theme) -> Int? { nil }

    /// None but those that are listed.
    public var kinds: [String] { [] }

    /// None: the reader lists all there is.
    public func next(
        of kind: String, after place: Int?, forward: Bool, named fits: (String) -> Bool, in size: CGSize, _ theme: Theme
    ) -> Int? { nil }

    /// Takes no input.
    public func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool { false }

    /// Shows nothing of its own under the pointer.
    public func pointerMoved(to point: CGPoint?, in size: CGSize, _ theme: Theme) {}

    /// Shows nothing that would have to end with the keyboard.
    public func keyboardLeft() {}

    /// Looks through the items of `reader` for the focused one.
    public func keyBox(in size: CGSize, _ theme: Theme) -> CGRect? { reader(in: size, theme).keyBox }

    /// Takes nothing that is dragged onto it.
    public func dropHint(_ drop: Drop, in size: CGSize, _ theme: Theme) -> String? { nil }

    /// Shows nothing of a drag that would have to go.
    public func dropLeft() {}

    /// Does nothing with it.
    public func drop(_ drop: Drop, in size: CGSize, _ theme: Theme) {}

    /// Nothing is dragged out of it.
    public func lifts(at point: CGPoint, in size: CGSize, _ theme: Theme) -> String? { nil }

    /// Follows nothing.
    public var follows: [Follow] { [] }

    /// Nothing moves over it.
    public var movers: [Mover] { [] }

    /// The keyboard stops at a part whose reader lists items, so that each can be reached and changed from the
    /// keyboard (spec section 11), and at no other.
    public func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { !reader(in: size, theme).items.isEmpty }
}

struct CustomHolder: BuiltIn {
    let part: any CustomPart

    func node() -> Node { CustomNode(part) }
}

/// What reaches a custom part from the keyboard, the pointer and the trackpad (spec section 11).
///
/// ```swift
/// func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
///     guard case .magnify(let amount, _, _) = input else { return false }
///     zoom.value *= 1 + amount
///     return true
/// }
/// ```
///
/// Points are counted from the part's top left corner, in a right-to-left window too: the part is not turned
/// round, and its painter's `isRightToLeft` says the direction. A `switch` over it needs a `default`: cases may be
/// added.
///
/// Cost: none of its own; one value handed over for each event.
public enum Input {
    /// A stage of a gesture that lasts.
    ///
    /// ```swift
    /// if case .scroll(_, .ended, _, _) = input { settle() }
    /// ```
    ///
    /// Cost: one byte.
    public enum Phase: Sendable {
        /// The fingers came down, or the motion started.
        case began
        /// It goes on. A mouse wheel only ever says this.
        case changed
        /// The fingers were lifted, or the motion ran out.
        case ended
    }

    /// The way a swipe went.
    ///
    /// ```swift
    /// if case .swipe(.left) = input { showNext() }
    /// ```
    ///
    /// Cost: one byte.
    public enum Swipe: Sendable {
        /// Towards the left.
        case left
        /// Towards the right.
        case right
        /// Upwards.
        case up
        /// Downwards.
        case down
    }

    /// A key, while the part has the keyboard. Tab and shift-tab come too, for a part with several stops of its own: false
    /// moves the keyboard on to the next part, and one that takes every tab can not be left by the keyboard.
    case key(Key)
    /// A button went down on the part: for the second time in a row when `clicks` is 2.
    case press(at: CGPoint, clicks: Int, held: Key.Held)
    /// The pointer moved with the button down. The point may lie outside the part. `held` are the keys held at
    /// this move, which may be others than at the press. Told again when they change while the pointer rests.
    case drag(to: CGPoint, held: Key.Held)
    /// The button came up.
    case release(at: CGPoint)
    /// Escape while the button is down, or a drag that takes something out of the part (`CustomPart.lifts`): what
    /// the press and the drag did so far is called off.
    case cancel
    /// A scroll. `momentum` is true for the distance that comes after the fingers were lifted, and `held` are the
    /// keys held at this event.
    case scroll(by: CGSize, phase: Phase, momentum: Bool, held: Key.Held)
    /// A pinch. `by` is added to the scale of what is shown: 0.1 makes it a tenth larger.
    case magnify(by: Double, at: CGPoint, phase: Phase)
    /// A two-finger double tap.
    case smartMagnify(at: CGPoint)
    /// A swipe across the trackpad.
    case swipe(Swipe)
    /// A right click on the part, just before the menu it opens reads its commands: the time to select what lies there,
    /// as a list does. It opens whatever `take` answers. Not told where no menu opens, nor for a menu opened by a key,
    /// which is for what is selected.
    case menu(at: CGPoint)
}

/// What a screen reader is told of a custom part, or of one item inside it (spec section 13).
///
/// ```swift
/// ReaderItem(name: "timeline", value: "2 clips", items: [
///     ReaderItem(.button, name: "intro", value: "0 to 4 seconds", box: introBox) { select(0) },
///     ReaderItem(.button, name: "middle", value: "4 to 90 seconds", box: middleBox) { select(1) },
/// ])
/// ```
///
/// Cost: the whole list is made when a screen reader asks, at each move of the pointer over the part, and once for each
/// frame in which the part changes under the pointer; once more where a tooltip is placed. While the part has the
/// keyboard it is made once more after each change, to place the ring round the item that has it. Nothing is kept. 2,000
/// items took 0.2 ms to make.
@MainActor public struct ReaderItem {
    /// What kind of thing it is.
    ///
    /// ```swift
    /// ReaderItem(.slider(now: zoom.value, in: 0.25...4), name: "zoom", adjust: { zoom.value += 0.25 * Double($0) })
    /// ```
    ///
    /// Cost: a few bytes.
    public enum Role: Sendable {
        /// An area that holds items.
        case group
        /// Text that is read.
        case text
        /// Something that acts when it is pressed.
        case button
        /// A picture with a name.
        case picture
        /// A number in a range that the user sets.
        case slider(now: Double, in: ClosedRange<Double>)
        /// An area whose items lie at places that mean something, as the clips of a timeline do. For the part itself: all that
        /// it lists is told as being in it, with those that are selected.
        case layout
        /// One thing in such an area, as a clip.
        case layoutItem
    }

    let role: Role
    let name: String
    let value: String
    let hint: String
    let box: CGRect?
    let items: [ReaderItem]
    let focused: Bool
    let selected: Bool
    let press: (@MainActor () -> Void)?
    let adjust: (@MainActor (Int) -> Void)?
    let actions: [(name: String, run: @MainActor () -> Void)]
    let kind: String

    /// True for one that a screen reader has nothing to say of, and nothing to do with.
    var saysNothing: Bool {
        name.isEmpty && value.isEmpty && items.isEmpty && press == nil && adjust == nil && actions.isEmpty
    }

    /// The box of the first focused item inside it, in reading order. There may be thousands, so none is copied to look
    /// at it.
    var keyBox: CGRect? {
        for place in items.indices {
            if items[place].focused, let box = items[place].box { return box }
            if let box = items[place].keyBox { return box }
        }
        return nil
    }

    /// - Parameters:
    ///   - name: what it is called. With no name, no value, no items and nothing to press or adjust it is not told: for
    ///     a part that only draws what is said beside it, such as a swatch.
    ///   - value: what it holds now, in words.
    ///   - hint: one line on what it will do, shown when the pointer rests on it.
    ///   - box: where it is inside the part. Nil for the part itself: its whole box.
    ///   - items: the items inside it, for the part itself or for an item that holds others.
    ///   - focused: true for the item the keyboard is on while the part has the focus: the screen reader is told
    ///     so, and the ring of the focus is drawn round its box.
    ///   - selected: true for an item that is chosen, as a clip: the screen reader is told so. The part shows it
    ///     by more than a colour (spec section 13), as a name in bold.
    ///   - press: what a screen reader's "press" does.
    ///   - adjust: what a screen reader's "increase" and "decrease" do, by that many steps up.
    ///   - actions: what else can be done with it, each by a name that a screen reader lists, as "split here" of a clip. Give the
    ///     same to everyone else in a menu or as a command.
    ///   - kind: the name of what it is one of, in the plural, as "clips" or "marks". A screen reader then jumps from one of
    ///     that kind to the next, in the whole window. See `CustomPart.next(of:after:forward:named:in:_:)`.
    public init(
        _ role: Role = .group, name: String, value: String = "", hint: String = "", box: CGRect? = nil,
        items: [ReaderItem] = [], focused: Bool = false, selected: Bool = false,
        actions: [(name: String, run: @MainActor () -> Void)] = [], kind: String = "",
        press: (@MainActor () -> Void)? = nil, adjust: (@MainActor (Int) -> Void)? = nil
    ) {
        self.role = role
        self.name = name
        self.value = value
        self.hint = hint
        self.box = box
        self.items = items
        self.focused = focused
        self.selected = selected
        self.adjust = adjust
        self.press = press
        self.actions = actions
        self.kind = kind
    }
}

/// A value a custom part shows: when it changes, the part draws again.
///
/// ```swift
/// var follows: [Follow] { [Follow(clips), Follow(zoom, resizes: true)] }
/// ```
///
/// Cost: one watch on the value for as long as the part is in a window.
@MainActor public struct Follow {
    let watch: @MainActor (@escaping @MainActor () -> Void) -> Watch
    let resizes: Bool
    let area: (@MainActor (CGSize, Theme) -> CGRect)?

    /// - Parameters:
    ///   - resizes: true when the change also changes how big the part wants to be.
    ///   - area: the area of the part that changed, given its size and the theme worn now. Nil for all of it.
    public init<T>(
        _ reading: Reading<T>, resizes: Bool = false, area: (@MainActor (CGSize, Theme) -> CGRect)? = nil
    ) {
        watch = { reading.watch($0) }
        self.resizes = resizes
        self.area = area
    }
}

/// Something that moves over a custom part, on a layer of its own: a playhead on a timeline.
///
/// ```swift
/// Mover(
///     time, box: { time, size, theme in CGRect(x: time * 40, y: 0, width: theme[.lineFocus], height: size.height) },
///     draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
/// ```
///
/// When the value changes the layer is moved. Neither the mover nor the part under it is drawn again, unless
/// the mover's size changed. With `redraws` the mover is drawn again with each change and the part under it is not: for a
/// number or a graph that changes a few times a second.
///
/// Cost: one layer the size of its box. One that is drawn again and again keeps a second copy of itself.
@MainActor public struct Mover {
    let watch: @MainActor (@escaping @MainActor () -> Void) -> Watch
    let redraws: Bool
    let box: @MainActor (CGSize, Theme) -> CGRect
    let draw: @MainActor (Painter, CGSize) -> Void

    /// - Parameters:
    ///   - reading: the value it moves with.
    ///   - redraws: true when it looks different with each value, not only stands elsewhere.
    ///   - box: where it is inside the part for that value, given the part's size and the theme worn now, for a
    ///     size of the look such as the width of a line.
    ///   - draw: what it looks like, inside a box of the size it is given.
    public init<T>(
        _ reading: Reading<T>, redraws: Bool = false, box: @escaping @MainActor (T, CGSize, Theme) -> CGRect,
        draw: @escaping @MainActor (Painter, CGSize) -> Void
    ) {
        watch = { reading.watch($0) }
        self.box = { box(reading.value, $0, $1) }
        self.redraws = redraws
        self.draw = draw
    }
}
