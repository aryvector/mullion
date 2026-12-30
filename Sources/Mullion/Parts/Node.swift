import CoreGraphics

/// What a part asks for, before any room is offered: the least it can be, and what it would like.
struct Request: Equatable {
    var least = CGSize.zero
    var wanted = CGSize.zero
}

/// One thing for the width and one for the height.
struct Pair<Each> {
    var width: Each
    var height: Each

    subscript(axis: Axis) -> Each { axis == .across ? width : height }
}

/// The shapes the pointer takes over a part.
enum Pointer: Equatable {
    case arrow
    /// Over something that is dragged left and right: a number field.
    case sideways
    /// Over a line that is dragged up and down: the line between two areas of a split.
    case upAndDown
    /// Over text that can be selected.
    case text
    /// While something is dragged: over what does not take it, and over what does.
    case carrying
    case taking
    /// Over an edge or a corner of a drawn frame, which resizes the window.
    case frame(FrameEdges)
}

/// One layout of one tree: what it is laid out with, and in a debug build how often each step ran.
@MainActor final class LayoutPass {
    let theme: Theme
    /// Pixels for one point, to put every edge on a whole pixel (spec section 5).
    let scale: Double
    /// True for a right-to-left language: what is leading sits at the right.
    let mirrored: Bool
    /// What of the surface shows now: its own box, less what a scrolled area cuts off.
    var view: CGRect
    /// The width on offer to the part that is measured now, for a text that wraps. A container sets it for
    /// each child before it measures the child; where no width is known it is without end.
    var room = Double.infinity
    /// Set by a part that asked for another size than it would in another width: a text that wraps, a message, a custom
    /// part. An area without one is not measured again where it gets another width than it was offered.
    var turnsOnRoom = false
    /// True inside an area that is drawn again whole, as one that scrolled: a part that moves in it marks nothing
    /// of its own. Measured: a thousand parts that each marked where they were and where they are took most of
    /// a scroll's frame.
    var drawnWhole = false
    /// False for a layout that only places: no part was measured, so nothing but a scroll moved anything.
    var measures = true
    /// True where the window only asks what the parts need at a width: nothing of that is kept for the next layout.
    var onlyAsks = false
    /// True inside a scrolled area whose content is drawn on its own strips: the window's grid needs no layer
    /// for what is drawn there.
    var lifted = false
    #if DEBUG
        var measured = 0
        var placed = 0
    #endif

    init(theme: Theme, scale: Double, mirrored: Bool, view: CGRect) {
        self.theme = theme
        self.scale = scale
        self.mirrored = mirrored
        self.view = view
    }

    func onPixels(_ value: Double) -> Double { (value * scale).rounded() / scale }

    /// The least width a part that is offered this width may be placed in: its edges go to whole pixels, which
    /// can take a pixel off. Lines that are broken again where the part is placed are measured for it, so the
    /// part asks for all the height they take there.
    func placed(_ width: Double) -> Double { max(width - 1 / scale, 0) }
}

/// One part as it lives in a window: its place in the tree, its wishes, its box.
///
/// Layout is one pass (spec section 5, "One pass"): `measure` asks each node once, children first, what it
/// needs; `place` then hands each node its box once, parents first. Only a part that wraps
/// is asked once more, where its row or its area has less room for it than it was asked for.
@MainActor class Node {
    private(set) weak var parent: Node?
    private(set) var children: [Node] = []
    /// What the app asked for. Nil leaves it to the kind of part.
    var wish = Pair<Wish.Kind?>(width: nil, height: nil)
    var smallest = Pair<Double?>(width: nil, height: nil)
    var largest = Pair<Double?>(width: nil, height: nil)
    /// What sets those two from the theme, for a limit that is a token.
    var limits: [@MainActor (Node, Theme) -> Void] = []
    /// The wishes that held in the last layout, the app's or the part's own.
    private(set) var held = Pair(width: Wish.Kind.hug, height: Wish.Kind.hug)
    private(set) var request = Request()
    /// Its box on the surface, from the surface's top leading corner, on whole pixels.
    private(set) var frame = CGRect.zero
    /// The surface that shows it. Nil while it is in no window.
    // Not final: a custom part with movers puts its layers into the surface it joins.
    weak var surface: Surface? {
        didSet {
            for child in children { child.surface = surface }
            if let surface, surface !== oldValue {
                joined()
                askForKeyboard()
                askForMenu()
            }
            if surface == nil, let oldValue { oldValue.partLeft(self) }
            guard surface !== oldValue, !acting.isEmpty else { return }
            for case let part as OnScreen in acting {
                if let surface { surface.onScreen.add(part) } else { oldValue?.offScreen.append(part) }
            }
        }
    }
    /// True when a child, at any depth, is as tall as the width it gets makes it: a text that wraps.
    private var childWraps = false

    // MARK: What a kind of part answers

    /// The wishes of this kind of part when the app names none. Asked once in a layout, after its children
    /// were measured, so a container reads what they hold and asks no further down.
    func ownWish() -> Pair<Wish.Kind> { Pair(width: .hug, height: .hug) }

    /// What its content needs. A container measures each child here, once.
    func ask(_ pass: LayoutPass) -> Request { Request() }

    /// Hands each child its box, once. `frame` is set already.
    func arrange(_ pass: LayoutPass) {}

    /// Draws itself, from the top leading corner of its box. Children draw themselves.
    func draw(_ painter: Painter) {}

    /// True for a part whose height follows the width it is given: a text that wraps.
    var wrapsItself: Bool { false }

    /// True when this part or one inside it wraps. A row measures such a child last, with the room the others
    /// left, so that each part is still measured once.
    final var wraps: Bool { wrapsItself || childWraps }

    /// True when it draws something itself. A node that draws nothing needs no layer under it.
    var paints: Bool { false }

    /// True when nothing of its children shows outside its box.
    var clips: Bool { false }

    /// The children the window's grid draws: all of them, but for an area whose content is on its own layers.
    var paintedChildren: [Node] { children }

    /// True for a part that draws only what shows of it now: its picture cannot be kept and moved by a scroll.
    var drawsByView: Bool { false }

    /// What a screen reader is told is here, boxes counted from this node's corner.
    var items: [Item] { [] }

    /// True for a part that has nothing to show now: the line it stands in leaves no gap for it.
    var isAbsent: Bool { false }

    /// True for a part whose own items speak for everything inside it: the rows of a collection.
    var speaksAlone: Bool { false }

    /// The ink and weight that everything inside it is drawn in, whatever its own: a selected row.
    var tone: Painter.Tone? { nil }

    /// What a click at this point of its box does. False when it takes none, and the part under it is asked.
    func press(at point: CGPoint) -> Bool { false }

    /// True when a press on it, or on a part of it that takes none, moves the window: a title bar.
    var dragsWindow: Bool { false }

    /// What a scroll over it does, with the phase of the gesture and whether this is its momentum. False when it
    /// takes none, and the part around it is asked.
    func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool { false }

    /// What a trackpad gesture over it does, at this point of its box. False when it takes none, and the part
    /// around it is asked.
    func gesture(_ gesture: Gesture, at point: CGPoint) -> Bool { false }

    /// The node is in a window now: a part made from a command finds its command here.
    func joined() {}

    // MARK: What a control answers

    /// One line on what the part will do, as the app wrote it: `hint(_:)`, or the hint of its command.
    var hintLine = ""
    /// The line as its command makes it now, in place of the fixed one.
    var hintNow: (@MainActor () -> String)?

    /// The control a line says something of: the node itself, or the control beside its drawn name.
    var control: Node { self }

    /// What the part says of itself at a point of its box, or as a whole when it has the focus (CONTROLS,
    /// "Hint"). Nil for a part that says nothing.
    func told(at point: CGPoint?) -> Told? {
        let now = hintNow?() ?? ""
        guard !(now + hintLine).isEmpty, let look = surface?.look else { return nil }
        return Told(name: items.first?.name ?? "", key: nil, line: look.written(now.isEmpty ? hintLine : now))
    }

    /// Where its menu opens when the keyboard asks for it, in its own box: the middle of its ring.
    var keySpot: CGPoint { CGPoint(x: ringBox.midX, y: ringBox.midY) }

    /// While the part is dragged: what letting go will do. Nil for a part that does not say.
    var toldWhileHeld: Told? { nil }

    /// True for a part that lies over the edges of the parts beside it and is met first there: the line of a
    /// split, in the whole width it is grabbed at.
    var liesOver: Bool { false }

    /// True for a part that, as the last one of a bar, has no room between it and the bar's end.
    var reachesEdge: Bool { false }

    /// True for a part the keyboard can stop at: tab reaches it.
    var takesFocus: Bool { false }

    /// True for a part that follows the pointer itself: it is told when the pointer comes over it, when a
    /// button goes down on it and where it is let go. Points are counted from its own corner.
    var takesPointer: Bool { false }
    func pointerOver(_ over: Bool) {}
    /// Something dragged rests at this point of the surface: an area with more to show past the edge near it scrolls a row
    /// that way. False where there is no such edge, or no more to show. `moves`: false only asks.
    func scrollAtEdge(_ point: CGPoint, moves: Bool) -> Bool { false }
    /// Where the pointer is while it is over the part.
    func pointerAt(_ point: CGPoint) {}
    /// `clicks` is 2 for the second press of a double click.
    func pointerDown(at point: CGPoint, clicks: Int) {}
    func pointerDragged(to point: CGPoint, inside: Bool) {}
    func pointerUp(at point: CGPoint, inside: Bool) {}

    /// False for a part that takes the focus only when a press ends as a click: one that can be dragged.
    var focusesOnPress: Bool { true }

    /// True for a part that a press of the pointer works without giving it the keyboard, which stays where it was in
    /// the same panel. A press in another panel gives it the keyboard.
    var leavesKeyboard: Bool { false }
    /// The part with the keyboard keeps it while the pointer works another one: what was typed into it is taken now, as
    /// when it is left.
    func takeTyped() {}

    /// Escape while a button is down on it. True when it had something to call off: a drag.
    func cancelPress() -> Bool { false }
    /// The window closes while a button is down on it: no more is told of the press.
    func windowCloses() {}

    /// The shape the pointer has over it.
    var pointer: Pointer { .arrow }

    /// True for a part that takes text: while it has the focus, every key that writes is its own.
    var takesText: Bool { false }

    /// True while tab is a key of its own: in a table's cell that is typed in, tab goes to the next cell.
    var keepsTab: Bool { false }

    /// True for a part whose fields give the keyboard back on return (`Part.leavesOnReturn`).
    var givesBackOnReturn = false
    /// True inside such a part.
    final var leavesOnReturn: Bool { sequence(first: self, next: \.parent).contains(where: \.givesBackOnReturn) }

    /// What the area does with something dragged onto it (`Part.takesDrops`): what letting go will do, nil for what it
    /// does not take, and the taking.
    var dropping: (hint: @MainActor (Dragged) -> String?, take: @MainActor (Dragged) -> Void)?

    /// What runs when values of the app's change (`Part.onChange`, `Part.takesKeyboard`), and the readings it watches:
    /// one that was worked out from another belongs to nobody else.
    var acting: [AnyObject] = []
    /// True asks for the keyboard. Set back once it is there.
    var askedByValue: Value<Bool>?

    /// The keyboard goes to the first stop in the part, once the part has its place.
    final func askForKeyboard() {
        guard let surface, askedByValue?.value == true else { return }
        // The last one that asks has it. The one before it is answered too, or it could not ask again.
        if let other = surface.asksForKeyboard?.askedByValue, other !== askedByValue { other.value = false }
        surface.askedByUser = Surface.answeringAnywhere > 0
        surface.asksForKeyboard = self
        surface.needsLayout = true
    }

    /// True asks for the part's menu (`Part.opensMenu`). Set back once it is open.
    var menuAskedByValue: Value<Bool>?

    final func askForMenu() {
        guard let surface, menuAskedByValue?.value == true else { return }
        if let other = surface.asksForMenu?.menuAskedByValue, other !== menuAskedByValue { other.value = false }
        surface.askedByUser = Surface.answeringAnywhere > 0
        surface.asksForMenu = self
        surface.needsLayout = true
    }

    /// True for a part with a menu that a value can open: a button's or a select's own, or the one the app gave it.
    var hasMenu: Bool { contextMenu != nil }
    /// Opens it, unless the part is off.
    func openMenu() { _ = menu(at: keySpot, byKey: true) }

    /// What letting go here will do. Nil where it takes nothing, and the part around it is asked.
    func dropHint(_ drop: Drop) -> String? { dropping?.hint(drop.what) }

    /// The part that is asked takes what is dragged from now on, until it hears `dropLeft` or `dropped`.
    func dropEntered() {}
    func dropLeft() {}
    func dropped(_ drop: Drop) { dropping?.take(drop.what) }

    /// True for a part whose whole box is outlined while it takes a drop. One that shows it itself says no.
    var outlinesDrop: Bool { dropping != nil }

    /// The menu the app gave the part (`Part.menu`).
    var contextMenu: (@MainActor () -> Menu)?

    /// The menu of a part inside one of the kit's own, whose lines are no commands of the app.
    var ownMenu: (@MainActor () -> [MenuEntry])?

    /// True where a menu opens for a right click on it: its own, or that of a part around it.
    final var opensMenu: Bool {
        sequence(first: self, next: \.parent).contains { $0.contextMenu != nil || $0.ownMenu != nil }
    }

    /// A press of the other button at this point of its box, or the keyboard's call for its menu (`byKey`), which
    /// then opens at this point. False when it has no menu to open there, and the part around it is asked.
    func menu(at point: CGPoint, byKey: Bool) -> Bool {
        guard let surface else { return false }
        let place = onSurface(CGRect(origin: point, size: .zero))
        if let menu = contextMenu?(), surface.hasLines(menu) {
            surface.open(menu, at: place, for: self)
            return true
        }
        guard let lines = ownMenu?(), !lines.isEmpty else { return false }
        surface.open(MenuStack(lines, at: place), for: self) { _, room in room }
        return true
    }

    /// True for a part whose inside is turned round in a right-to-left window (spec section 5): what it
    /// draws, where it is pressed, and its left and right keys. It then draws, and is asked, as in a
    /// left-to-right window: the painter and the surface turn every place about the middle of its box. False
    /// for a part that lays others out, which the layout mirrors, and for one that turns itself.
    var mirrorsInside: Bool { false }

    /// True while its inside is turned round.
    final var isTurned: Bool { mirrorsInside && surface?.mirrored == true }

    /// A point counted from its own corner, as the surface counts it.
    final func onSurface(_ point: CGPoint) -> CGPoint { onSurface(CGRect(origin: point, size: .zero)).origin }

    /// A box counted from its own corner, as the surface counts it.
    final func onSurface(_ box: CGRect) -> CGRect {
        CGRect(
            x: frame.minX + (isTurned ? frame.width - box.maxX : box.minX), y: frame.minY + box.minY,
            width: box.width, height: box.height)
    }

    /// What of the window the node lies over, while it is the overlay: all of its box, or the boxes of its
    /// menus.
    var covering: [CGRect] { [frame] }

    /// True for a part that is used by keys once it was pressed: one that is typed in or records a key, rows the
    /// arrows walk, a text that is copied. A press on it gives a tool window the keyboard (spec section 4). A control
    /// that a press works, as a button or a slider, says no, as the system's own do.
    var needsKeys: Bool { takesFocus }

    /// Told when it got the focus or lost it.
    func focusChanged() {}

    /// What "copy" takes from it while it has the focus. Nil for a part with nothing to copy.
    var copied: String? { nil }

    /// A view of the system's that stands in its box and speaks for it to a screen reader: the text view of
    /// a text area.
    var hostedView: AnyObject? { nil }

    /// What a key does while it has the focus. False when it takes none, and the window is asked (spec
    /// section 7).
    func key(_ key: Key) -> Bool { false }

    /// What a key does for an area that scrolls: asked of the areas around the part with the focus when the
    /// part had no use for the key, and of the window's first area when nothing else had (CONTROLS, "Scroll").
    func areaKey(_ key: Key) -> Bool { false }

    /// Told when the pointer comes over an area that shows a bar while it is there, or leaves it. True from a
    /// part that is such an area.
    @discardableResult func pointerIsOverArea(_ over: Bool) -> Bool { false }

    /// True for a part that, while it lies over the window, is given every key before any other part.
    var keepsKeys: Bool { false }

    /// The system's key for a menu was pressed with the keyboard on this part. True when the part has its own
    /// answer to it, and no menu is asked for.
    func menuKeyPressed() -> Bool { false }

    /// The box, inside its own, of what `told(at:)` speaks for: the tooltip stands at it. The whole part,
    /// unless the part holds several things that each say something of their own.
    func toldBox(at point: CGPoint?) -> CGRect { CGRect(origin: .zero, size: frame.size) }

    /// True for a part whose things are rows under each other, each its own: the tooltip of one may lie over
    /// the rows after it, and keeps clear of its own row.
    var tipMayCoverItsOtherRows: Bool { false }

    /// True for a layer over the window that asks a question: the window behind is dimmed and takes no
    /// input until it closes (CONTROLS, "Dialog").
    var isModal: Bool { false }

    /// It was the layer over the window, and that layer was closed: by the user, by the app, or because
    /// another one opened.
    func closedAsOverlay(on surface: Surface) {}

    /// True for a key that works it from anywhere in the window, and what such a key does.
    func isOwnKey(_ key: Key) -> Bool { false }
    func ownKeyPressed(_ key: Key) {}

    /// True for a part where a second click means something else than the first.
    var takesDoubleClick: Bool { false }

    /// What the scrolled areas around it bring into view when it takes the focus, on the surface: all of it.
    var shownWithFocus: CGRect { frame }

    /// Brings this box of the surface into view in each scrolled area around the part, the nearest first. In the areas
    /// that `kept` is in too, it stays in view, of a list its row.
    final func revealAround(_ box: CGRect, keeping kept: Node? = nil) {
        var around = parent
        while let node = around {
            if let area = node as? ScrollNode {
                area.reveal(box, keeping: kept.flatMap { $0.isInside(area) ? $0.shownWithFocus : nil })
            }
            around = node.parent
        }
    }

    /// What the focus ring is drawn around, counted from its own corner: its edge as it is drawn.
    var ringBox: CGRect { CGRect(origin: .zero, size: frame.size) }

    /// What of the box that the ring goes round is filled with `color.solid` now, counted from its own corner. Nil where
    /// nothing is. On it the ring is drawn in another colour.
    var filled: CGRect? { nil }

    /// False for a part whose ring stays outside at an edge as well, cut where the window ends.
    var takesRingInside: Bool { true }

    /// False for a part that shows by itself where the keyboard is, and needs no ring as well.
    var needsRing: Bool { true }

    /// The ring's outer edge on the surface (CONTROLS: "outside its edge"): the ring is `line.focus` wide and
    /// stands as far off the edge.
    final func ring(in theme: Theme) -> CGRect {
        onSurface(ringBox).insetBy(dx: -Self.ringReach(theme), dy: -Self.ringReach(theme))
    }

    /// How far the ring reaches past the edge it goes round.
    static func ringReach(_ theme: Theme) -> Double { 2 * theme[.lineFocus] }

    // MARK: The tree

    /// Takes these as its children, in place of the ones it had. Those leave the tree and are freed with what
    /// they watched.
    func adopt(_ new: [Node]) {
        hold(new)
        noteWraps()
        resized()
    }

    /// The same without a new layout of the tree: for a part that gives its children their boxes itself, as
    /// a collection does with the rows that come into view. Where those that go stood is drawn again, unless not `marks`:
    /// the caller has it drawn, or it has moved out of view.
    final func hold(_ new: [Node], marks: Bool = true) {
        for old in children where !new.contains(where: { $0 === old }) {
            if marks, let surface, let box = old.drawnBox { surface.redraw(box, of: self) }
            old.parent = nil
            old.surface = nil
        }
        children = new
        for child in new {
            // One that comes back to the box it had is not moved there, and would mark nothing.
            if marks, child.parent !== self, let surface, let box = child.drawnBox { surface.redraw(box, of: self) }
            child.parent = self
            child.surface = surface
        }
    }

    /// The box that it and everything in it was drawn in, nil before the first layout. A part that does not cut what is in
    /// it may hold parts that stand out of its box.
    private var drawnBox: CGRect? {
        let own = frame.isEmpty ? nil : frame
        guard !clips else { return own }
        return children.reduce(own) { box, child in
            guard let more = child.drawnBox else { return box }
            return box?.union(more) ?? more
        }
    }

    private func noteWraps() {
        let new = children.contains { $0.wraps }
        guard new != childWraps else { return }
        childWraps = new
        parent?.noteWraps()
    }

    /// Takes the focus from a part inside this one, before its children are let go of: the focus is never
    /// left on a part that does not show.
    final func releaseFocus() {
        if surface?.focused?.isInside(self) == true { surface?.focus(nil) }
    }

    /// True for this part itself and for a part anywhere inside it.
    final func isInside(_ other: Node?) -> Bool { sequence(first: self, next: \.parent).contains { $0 === other } }

    /// Runs a change as one step of the window's undo, as a command's change of a value is. Where no window
    /// keeps steps, the change is made all the same.
    final func step(_ name: String, _ work: @MainActor () -> Void) {
        if let history = surface?.history { history.run(name, work) } else { work() }
    }

    /// The panels that show in this part, in reading order.
    final var panels: [PanelNode] { ((self as? PanelNode).map { [$0] } ?? []) + children.flatMap(\.panels) }

    /// "What I show changed": its box is drawn again on the next frame.
    func changed() {
        surface?.redraw(frame, of: self)
        surface?.shownChanged(on: self)
        // The ring of the part with the focus may have moved inside it, as around a slider's knob.
        if surface?.focused === self { surface?.ringMoved() }
    }

    /// "What I need changed": the tree is laid out again on the next frame.
    func resized() { surface?.layoutIsStale() }

    // MARK: Layout

    final func measure(_ pass: LayoutPass) -> Request {
        #if DEBUG
            pass.measured += 1
        #endif
        setLimits(pass.theme)
        // A part of a fixed or limited width offers its children that width and no more.
        let offered = pass.room
        switch wish.width {
        case .points(let points): pass.room = points
        case .token(let token): pass.room = pass.theme[token]
        case .hug, .fill, .stretch, nil: break
        }
        if let most = largest.width { pass.room = min(pass.room, most) }
        // The children are measured first: a container's own wish follows what they answered.
        let asked = ask(pass)
        pass.room = offered
        let own = ownWish()
        held = Pair(width: wish.width ?? own.width, height: wish.height ?? own.height)
        let width = Self.settle(
            held.width, asked.least.width, asked.wanted.width, smallest.width, largest.width, pass.theme)
        let height = Self.settle(
            held.height, asked.least.height, asked.wanted.height, smallest.height, largest.height, pass.theme)
        request = Request(
            least: CGSize(width: width.least, height: height.least),
            wanted: CGSize(width: width.wanted, height: height.wanted))
        return request
    }

    /// Reads its smallest and largest size from the theme.
    final func setLimits(_ theme: Theme) { for limit in limits { limit(self, theme) } }

    /// One axis of a request, after the wish and the limits. A part that hugs never shrinks under its content;
    /// one that fills shrinks down to its smallest size.
    private static func settle(
        _ wish: Wish.Kind, _ least: Double, _ wanted: Double, _ smallest: Double?, _ largest: Double?, _ theme: Theme
    ) -> (least: Double, wanted: Double) {
        var (least, wanted) = (least, wanted)
        switch wish {
        case .points(let points): (least, wanted) = (points, points)
        case .token(let token): (least, wanted) = (theme[token], theme[token])
        case .hug: least = wanted
        case .fill, .stretch: break
        }
        if let smallest { least = smallest }
        if let largest { least = min(least, largest) }
        wanted = max(wanted, least)
        if let largest { wanted = min(wanted, max(largest, least)) }
        return (least, wanted)
    }

    final func place(in box: CGRect, _ pass: LayoutPass) {
        #if DEBUG
            pass.placed += 1
        #endif
        let (left, top) = (pass.onPixels(box.minX), pass.onPixels(box.minY))
        let (right, bottom) = (pass.onPixels(box.maxX), pass.onPixels(box.maxY))
        // A box drawn in by more than its size, as by a theme file's space, is the system's box without a place. No
        // part stands there: what counts rows or tiles from its frame would get no number.
        let new =
            (left + top + right + bottom).isFinite
            ? CGRect(x: left, y: top, width: right - left, height: bottom - top) : .zero
        if new != frame {
            // One that clips shows more or less of parts that stay where they are, and they mark nothing.
            if paints || clips, !pass.drawnWhole {
                surface?.redraw(frame, of: self)
                surface?.redraw(new, of: self)
            }
            frame = new
        }
        if paints, !pass.lifted { surface?.cover(frame.intersection(pass.view)) }
        // The ring lies outside the part, where no part may draw: it needs a layer under it all the same.
        if takesFocus, !pass.lifted { surface?.cover(ring(in: pass.theme).intersection(pass.view)) }
        guard clips else { return arrange(pass) }
        let outer = pass.view
        pass.view = outer.intersection(frame)
        arrange(pass)
        pass.view = outer
    }

    /// The width that the folded panels in it had while they were open: a split keeps it for them where it has the room.
    var keptWidth: Double { 0 }

    /// How much of the width it asks for it can do without: a panel's title bar gives it that from its free room only. A part
    /// that fills goes down to its least width there.
    var gives: Double { held.width.fills ? request.wanted.width - request.least.width : 0 }

    /// The least width it is given in a line that has not even the room its parts ask for, as in a row of a list. A
    /// text of one line is cut there; every other part keeps what it asks for, and is clipped.
    func narrowest(_ theme: Theme) -> Double { held.width.fills ? request.least.width : request.wanted.width }

    /// The length this node gets along one axis when `room` is on offer there and it need not share it.
    func length(_ axis: Axis, in room: Double) -> Double {
        let (least, wanted) = (request.least[axis], request.wanted[axis])
        switch held[axis] {
        case .fill, .stretch: return min(max(room, least), largest[axis] ?? .infinity)
        case .hug, .points, .token: return wanted
        }
    }
}

extension CGSize {
    subscript(axis: Axis) -> Double {
        get { axis == .across ? width : height }
        set { if axis == .across { width = newValue } else { height = newValue } }
    }
}

extension Axis {
    var other: Axis { self == .across ? .down : .across }
}

extension Wish.Kind {
    /// True for a wish that asks its container for the room that is left.
    var fills: Bool { self == .fill }
}
