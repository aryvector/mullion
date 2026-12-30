import CoreGraphics

/// Parts on top of each other, the last in front, for an overlay on a picture (spec section 5).
///
/// ```swift
/// Stack {
///     Rule().height(.fill)
///     Spacer()
/// }
/// ```
///
/// It is as big as its biggest part. A part that fills takes its whole box; the others sit at its top leading
/// corner.
///
/// Cost: one node.
public struct Stack: BuiltIn {
    let parts: [any Part]

    /// A stack of the parts between the braces, the first at the back.
    public init(@Parts _ parts: () -> [any Part]) { self.parts = parts() }

    func node() -> Node {
        let node = StackNode()
        node.adopt(parts.build())
        return node
    }
}

@MainActor final class StackNode: Node {
    override func ownWish() -> Pair<Wish.Kind> {
        Pair(
            width: children.contains { $0.held.width == .fill } ? .fill : .hug,
            height: children.contains { $0.held.height == .fill } ? .fill : .hug)
    }

    override func ask(_ pass: LayoutPass) -> Request {
        var request = Request()
        for child in children {
            let asked = child.measure(pass)
            for side in [Axis.across, .down] {
                request.least[side] = max(request.least[side], asked.least[side])
                request.wanted[side] = max(request.wanted[side], asked.wanted[side])
            }
        }
        return request
    }

    override func arrange(_ pass: LayoutPass) {
        for child in children {
            let size = CGSize(
                width: child.length(.across, in: frame.width), height: child.length(.down, in: frame.height))
            child.place(in: CGRect(origin: .zero, size: size).laid(in: frame, mirrored: pass.mirrored), pass)
        }
    }
}

/// Shows part of something bigger (spec section 5). A scroll of the wheel or the trackpad moves it.
///
/// ```swift
/// Scroll {
///     Rule()
///     Spacer()
/// }
/// ```
///
/// Its parts are a column. Along its axis it takes the room that is left and can shrink to `size.target`;
/// its content keeps its full length there and nothing of it is lost.
///
/// Cost: one node and its content. A scroll places the content again and draws what moved into view.
public struct Scroll: BuiltIn {
    let axis: Axis
    let parts: [any Part]

    /// A scrolled column of the parts between the braces, moved along `axis`.
    public init(_ axis: Axis = .down, @Parts _ parts: () -> [any Part]) {
        self.axis = axis
        self.parts = parts()
    }

    func node() -> Node {
        let node = ScrollNode(axis)
        let content = LineNode(.down, gap: .space4, align: .start)
        content.adopt(parts.build())
        node.adopt([content, node.bar])
        return node
    }
}

@MainActor final class ScrollNode: Node {
    let axis: Axis
    /// How far the content is moved along the axis, from nought to what is out of view.
    private(set) var offset = 0.0
    /// Where the content stood when it was placed last, and the area itself.
    private var placedAt: Double?
    private var placedIn = CGRect.zero
    private(set) lazy var bar = ScrollBarNode(axis) { [weak self] in self?.move(to: $0) }

    /// The layers the content is drawn on, where it has ones of its own (CONTROLS, "Scroll", Cost).
    private(set) var strips: Strips?
    /// True where the content is drawn with the window: inside another scrolled area, whose layers it is
    /// on, and where a part of it draws by what shows of it.
    private var drawsInline = false

    init(_ axis: Axis) { self.axis = axis }

    override var clips: Bool { true }

    override weak var surface: Surface? {
        didSet { if surface !== oldValue { strips = nil } }
    }

    /// True while the content shows on its own layers.
    var isLifted: Bool { strips?.isShown == true && surface?.isPictured == false }

    override var paintedChildren: [Node] { isLifted ? [] : children }

    /// What the parts around the area ask of everything inside them.
    var toneAround: Painter.Tone? { sequence(first: self as Node, next: \.parent).lazy.compactMap(\.tone).first }

    /// The bar changed. True where it is on a layer of its own, which draws it again: the content under it
    /// is not marked.
    func barChanged() -> Bool {
        guard isLifted, let strips else { return false }
        strips.barChanged(bar.frame)
        return true
    }

    #if DEBUG
        var stripCount: Int? { isLifted ? strips?.count : nil }
    #endif

    override func ownWish() -> Pair<Wish.Kind> {
        let across = children.first?.held[axis.other] ?? .hug
        return axis == .down ? Pair(width: across, height: .fill) : Pair(width: .fill, height: across)
    }

    override func ask(_ pass: LayoutPass) -> Request {
        // Across, the content may be as wide as it likes: nothing in it wraps for want of room.
        if axis == .across { pass.room = .infinity }
        guard let content = children.first else { return Request() }
        var request = content.measure(pass)
        request.least[axis] = min(request.wanted[axis], pass.theme[.sizeTarget])
        func byView(_ node: Node) -> Bool { node.drawsByView || node.children.contains(where: byView) }
        // What lies in front of the area in a stack would be under its layers.
        let chain = sequence(first: self as Node, next: \.parent)
        let inFront = zip(chain, chain.dropFirst()).contains { $1 is StackNode && $1.children.last !== $0 }
        drawsInline = chain.dropFirst().contains { $0 is ScrollNode } || inFront || byView(content)
        return request
    }

    override func narrowest(_ theme: Theme) -> Double {
        axis == .down && wish.width == nil && smallest.width == nil
            ? children.first?.narrowest(theme) ?? 0 : super.narrowest(theme)
    }

    /// How far the content reaches beyond the view along the axis.
    private var hidden: Double { max((children.first?.request.wanted[axis] ?? 0) - frame.size[axis], 0) }

    override func arrange(_ pass: LayoutPass) {
        guard let content = children.first else { return }
        offset = min(max(offset, 0), hidden)
        var box = CGRect(origin: .zero, size: frame.size)
        box.size[axis] = max(frame.size[axis], content.request.wanted[axis])
        box.origin = axis == .down ? CGPoint(x: 0, y: -offset) : CGPoint(x: -offset, y: 0)
        // A scroll moves every part of the content: the area is marked once, not once for each of them. An
        // area that moved in the same layout is marked where it stood too: its parts marked nothing there.
        let (outer, scrolled) = (pass.drawnWhole, placedAt != nil && placedAt != offset)
        // Where the content has layers of its own and nothing but the scroll changed, what is drawn of it
        // moves with it and nothing is marked.
        let moves = scrolled && isLifted && !pass.measures && placedIn == frame
        if scrolled, !moves {
            if placedIn != frame { surface?.redraw(placedIn) }
            surface?.redraw(frame)
        }
        let whole = !moves && (scrolled || placedIn != frame)
        let stood = placedIn
        (placedAt, placedIn) = (offset, frame)
        // The strips are there before the content is placed: what is drawn on them needs no layer of the grid.
        // Content that fits has nothing to move: a layer of its own would hold its pixels a second time, and a
        // layer holds a page of memory at least, more than a small area's pixels. A view shorter than a strip
        // is drawn again for less than one strip, which it would hold beside what shows: 1,000 such areas held
        // 31.3 KB each on strips (the line for a control is 16 KB).
        let inline = drawsInline || hidden == 0 || frame.size[axis] < Strips.long
        if let surface, inline != (strips == nil) {
            strips = inline ? nil : Strips(self, on: surface)
            surface.redrawGrid(frame)
            // Its parts ask their strips alone from now on: what the grid holds of them where the area stood is its own.
            if stood != frame { surface.redrawGrid(stood) }
        }
        let (outerLifted, lifted) = (pass.lifted, pass.lifted || isLifted)
        (pass.drawnWhole, pass.lifted) = (outer || scrolled, lifted)
        content.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
        // The bar is on a layer of its own then, and marks nothing of the content under it.
        pass.drawnWhole = outer || isLifted
        if bar.parent === self { bar.fit(in: frame, content: content.request.wanted[axis], offset: offset, pass) }
        (pass.drawnWhole, pass.lifted) = (outer, outerLifted)
        lift(content, pass, whole: whole)
    }

    /// Puts the content's layers where the content is now. `whole`: all that shows of it is drawn again.
    private func lift(_ content: Node, _ pass: LayoutPass, whole: Bool) {
        guard let strips else { return }
        strips.settle(
            view: frame.intersection(pass.view), content: content.frame,
            bar: bar.parent === self ? bar.frame : .zero, scale: pass.scale)
        if whole { strips.redrawAll() }
    }

    override func pointerIsOverArea(_ over: Bool) -> Bool {
        bar.areaHasPointer(over)
        return true
    }

    /// Arrows move it by a row's height, page up and page down by what shows, home and end to its ends.
    /// In a right-to-left window the left arrow moves on, as the content runs.
    override func areaKey(_ key: Key) -> Bool {
        guard let surface else { return false }
        let (theme, key) = (surface.look.theme, surface.mirrored ? key.turned : key)
        let (page, step) = (frame.size[axis], theme[.sizeRow])
        switch key {
        case .pageDown: return move(to: offset + page)
        case .pageUp: return move(to: offset - page)
        case .home: return move(to: 0)
        case .end: return move(to: hidden)
        case axis == .down ? .down : .right: return move(to: offset + step)
        case axis == .down ? .up : .left: return move(to: offset - step)
        default: return false
        }
    }

    override func scrollAtEdge(_ point: CGPoint, moves: Bool) -> Bool {
        guard let surface else { return false }
        let step = surface.edgeStep(at: point, of: self, axis)
        // Counted from the leading edge, as the content runs.
        let new = min(max(offset + (axis == .across && surface.mirrored ? -step : step), 0), hidden)
        return moves ? move(to: new) : new != offset
    }

    /// Moves the content so that this box of the surface shows, as far as it fits: for the keyboard's focus.
    /// It goes no further than `kept` stays in view: then only a piece of the box shows, its start first.
    // shortcut: counted from the leading edge; in a mirrored window an across-scroll may reveal the far end.
    func reveal(_ box: CGRect, keeping kept: CGRect? = nil) {
        var box = box
        if let kept {
            let (first, last) =
                axis == .down
                ? (max(box.minY, kept.maxY - frame.height), min(box.maxY, min(kept.minY, box.minY) + frame.height))
                : (max(box.minX, kept.maxX - frame.width), min(box.maxX, min(kept.minX, box.minX) + frame.width))
            guard first < last else { return }
            if axis == .down {
                (box.origin.y, box.size.height) = (first, last - first)
            } else {
                (box.origin.x, box.size.width) = (first, last - first)
            }
        }
        // The box is where the last layout put it: what the area scrolled since then moved it too.
        let moved = offset - (placedAt ?? offset)
        let (start, end) =
            axis == .down
            ? (box.minY - frame.minY, box.maxY - frame.maxY) : (box.minX - frame.minX, box.maxX - frame.maxX)
        let move = start - moved < 0 ? moved - start : (end - moved > 0 ? moved - end : 0)
        _ = scroll(
            by: axis == .down ? CGSize(width: 0, height: move) : CGSize(width: move, height: 0), phase: .changed,
            momentum: false)
    }

    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        move(to: offset - distance[axis])
    }

    @discardableResult func move(to new: Double) -> Bool {
        let new = min(max(new, 0), hidden)
        guard new != offset else { return false }
        offset = new
        bar.scrolled()
        surface?.placesAreStale()
        // On its own layers the content moves as it is drawn: the layout puts them where it is.
        if !isLifted { changed() }
        return true
    }
}
