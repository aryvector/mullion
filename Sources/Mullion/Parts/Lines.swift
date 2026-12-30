import CoreGraphics

/// Stacks parts from top to bottom (spec section 5). A window and a panel are columns already.
///
/// ```swift
/// Column {
///     Rule()
///     Spacer()
/// }
/// ```
///
/// The gap between its parts is `space.4` unless another step of the space scale is named. Parts sit at the
/// leading edge; one that fills takes the column's width.
///
/// Cost: one node. A layout measures it once and places it once.
public struct Column: BuiltIn {
    let gap: Token<Double>
    let align: Align
    let parts: [any Part]

    /// A column of the parts between the braces.
    public init(gap: Token<Double> = .space4, align: Align = .start, @Parts _ parts: () -> [any Part]) {
        self.gap = gap
        self.align = align
        self.parts = parts()
    }

    func node() -> Node {
        let node = LineNode(.down, gap: gap, align: align)
        node.adopt(parts.build())
        return node
    }
}

/// Places parts side by side, centred on the text line (spec section 5).
///
/// ```swift
/// Row {
///     Rule()
///     Spacer()      // pushes what follows to the far end
///     Rule()
/// }
/// ```
///
/// The gap between its parts is `space.4` unless another step of the space scale is named.
///
/// With `wraps: true` what does not fit goes to the next line, with the same gap between the lines, and the row is never
/// narrower than its widest part:
///
/// ```swift
/// Row(wraps: true) {
///     Button("Insert") { insert() }
///     Button("Overwrite") { overwrite() }
/// }
/// ```
///
/// Cost: one node. A layout measures it once and places it once.
public struct Row: BuiltIn {
    let gap: Token<Double>
    let align: Align
    let wraps: Bool
    let parts: [any Part]

    /// A row of the parts between the braces. With `wraps` it goes on in the next line where the width ends.
    public init(
        gap: Token<Double> = .space4, align: Align = .center, wraps: Bool = false, @Parts _ parts: () -> [any Part]
    ) {
        self.gap = gap
        self.align = align
        self.wraps = wraps
        self.parts = parts()
    }

    func node() -> Node {
        let node = wraps ? WrappedRowNode(gap: gap, align: align) : LineNode(.across, gap: gap, align: align)
        node.adopt(parts.build())
        return node
    }
}

/// A column of fields whose names line up: the names stand in one column, as wide as the widest of them, and the fields
/// start one under the other (spec section 5).
///
/// ```swift
/// Form {
///     Select("Format", options: ["H.264", "HEVC"], selected: format).labelled()
///     NumberField("Size", number: size, unit: "MB", align: .end).labelled()
///     Row {
///         Text("Save to")
///         Text(folder, verbatim: true)
///     }
/// }
/// ```
///
/// A name is the one line of text that a row starts with, as `labelled()` draws it, or one of the app's own. Only the
/// first of a row counts: in "from … to …" the second name is as wide as it is. A part with its name over it, a text
/// alone, a heading and any other part stand in the form as in a column, and a form inside another lines up its own names.
/// Names are cut where they would take more than half of the form. They are muted, unless a text of your own has a rank.
///
/// With `names:` they are that wide, whatever they say, so that the fields of several forms start one under the other.
///
/// Cost: a column, and one more measure of each name in a layout.
public struct Form: BuiltIn {
    let gap: Token<Double>
    let names: Token<Double>?
    let parts: [any Part]

    /// A form of the parts between the braces. `names` is how wide its names are; left out, as wide as the widest.
    public init(gap: Token<Double> = .space4, names: Token<Double>? = nil, @Parts _ parts: () -> [any Part]) {
        self.gap = gap
        self.names = names
        self.parts = parts()
    }

    func node() -> Node {
        let node = LineNode(.down, gap: gap, align: .start)
        node.linesUpNames = true
        node.namesWide = names
        node.adopt(parts.build())
        return node
    }
}

/// Takes the free room of the row or column it is in: `Row { a; Spacer(); b }` pushes `b` to the far end.
///
/// ```swift
/// Row {
///     Rule()
///     Spacer()
/// }
/// ```
///
/// Cost: one node that draws nothing.
public struct Spacer: BuiltIn {
    /// A spacer.
    public init() {}

    func node() -> Node { SpacerNode() }
}

/// A one-line divider in `color.line`: across a column, or upright between the parts of a row.
///
/// ```swift
/// Column {
///     Rule()
/// }
/// ```
///
/// Cost: one node and one filled box, on whole pixels at any screen scale.
public struct Rule: BuiltIn {
    /// A divider.
    public init() {}

    func node() -> Node { RuleNode() }
}

/// A column or a row: children one after another along an axis, with a gap between and padding around.
@MainActor final class LineNode: Node {
    let axis: Axis
    let gap: Token<Double>
    let align: Align
    /// The room around the children: at the leading and trailing edge, and at the top and bottom.
    let pad: Pair<Token<Double>>
    /// What is drawn behind the children, such as the card colour of a bar. Nil draws nothing.
    var ground: Token<Color>?
    /// The edge a divider is drawn along, for a bar: under a title bar, over a status line.
    var edge: Edge?
    /// True for a title bar: a press on it moves the window.
    var movesWindow = false
    /// True for a line that draws nothing outside its box: a cell of a table.
    var cuts = false

    /// True for a line whose parts come and go by a value (`Switcher`): while it has none that shows, it is not there for the line
    /// around it.
    var leavesNoGap = false

    /// True for a control with its name drawn beside it or over it: the control is the last of its parts.
    var isLabelled = false
    override var control: Node { isLabelled ? children.last ?? self : self }

    // The name beside a control says what the control says, with the control's name.
    override func told(at point: CGPoint?) -> Told? {
        guard let own = super.told(at: point) else { return nil }
        return isLabelled ? control.told(at: nil) ?? own : own
    }

    // A double click on the name beside a field is the field's.
    private var named: EntryNode? { isLabelled ? (control as? EntryNode).flatMap { $0.reset == nil ? nil : $0 } : nil }
    override var takesPointer: Bool { named != nil }
    override func pointerDown(at point: CGPoint, clicks: Int) {
        // A press beside every control lets the keyboard go, and what was typed is taken.
        surface?.focus(nil)
        if clicks == 2, children.first?.frame.contains(onSurface(point)) == true { named?.putBack() }
    }

    /// True for a form: the texts its rows start with are all as wide as the widest.
    var linesUpNames = false
    /// How wide a form's names are, where the app says it.
    var namesWide: Token<Double>?

    /// The names in a form: what the rows of its columns start with, and of the switchers among them.
    private var names: [TextNode] { children.flatMap { ($0 as? LineNode)?.startsWith() ?? [] } }

    /// The name a row starts with: a line of text with something after it, in the row or in a line the row starts with. Of
    /// a column those of its rows, and none of a form, which lines up its own.
    private func startsWith(goesOn: Bool = false) -> [TextNode] {
        guard !linesUpNames else { return [] }
        guard axis == .across else { return names }
        let shown = children.filter { !$0.isAbsent && !($0 is SpacerNode) }
        let goesOn = goesOn || shown.count > 1
        guard let name = shown.first as? TextNode else {
            return (shown.first as? LineNode)?.startsWith(goesOn: goesOn) ?? []
        }
        return goesOn && !name.wrapsItself && name.heading == nil ? [name] : []
    }

    /// Each text is as wide as itself again: one that was a name may stand after something else now.
    private func freeNames() {
        for child in children {
            (child as? TextNode)?.nameWide = nil
            if let line = child as? LineNode, !line.linesUpNames { line.freeNames() }
        }
    }

    override var isAbsent: Bool { leavesNoGap && children.allSatisfy(\.isAbsent) }

    override var clips: Bool { cuts }

    override var reachesEdge: Bool { children.last { !$0.isAbsent }?.reachesEdge ?? false }

    enum Edge {
        case top, bottom
    }

    init(_ axis: Axis, gap: Token<Double>, align: Align, pad: Token<Double> = .space0) {
        self.axis = axis
        self.gap = gap
        self.align = align
        self.pad = Pair(width: pad, height: pad)
        for token in [gap, pad] where !token.isSpace { Mistake.found(Words.notASpace(token.name)) }
    }

    /// A bar: a row with padding at its two ends only (spec section 5, "Defaults").
    init(bar height: Token<Double>, edge: Edge) {
        axis = .across
        gap = .space4
        align = .center
        pad = Pair(width: .space4, height: .space0)
        super.init()
        ground = .card
        self.edge = edge
        wish = Pair(width: .fill, height: .token(height))
    }

    override var dragsWindow: Bool { movesWindow }

    // CONTROLS, "Workspace tabs": "On a trackpad, a sideways swipe on the title bar." A swipe to the left
    // brings the next workspace in, as it brings the next page in elsewhere on a Mac.
    override func gesture(_ gesture: Gesture, at point: CGPoint) -> Bool {
        guard movesWindow, case .swipe(let way) = gesture, [.left, .right].contains(way),
            let desk = surface?.desk?.desk,
            desk.swipes?.value != false
        else { return false }
        return desk.showNext(back: way == .right)
    }

    /// A line asks for the room that is left where one of its children does.
    override func ownWish() -> Pair<Wish.Kind> {
        Pair(
            width: children.contains { $0.held.width == .fill } ? .fill : .hug,
            height: children.contains { $0.held.height == .fill } ? .fill : .hug)
    }

    /// What its parts need along it, without the gaps: worked out as they are measured, since a scroll places them
    /// at each frame and measures none.
    private var needs = 0.0
    /// How the room was shared out last, and what room: a scroll places the same parts in the same room at each frame.
    /// Only a measure changes what they ask for.
    private var shared: (room: Double, lengths: [Double])?

    /// How many gaps there are between its parts.
    private var gaps: Int { max(children.reduce(0) { $0 + ($1.isAbsent ? 0 : 1) } - 1, 0) }

    private func needed(_ child: Node) -> Double {
        child.held[axis].fills ? child.request.least[axis] : child.request.wanted[axis]
    }

    override func ask(_ pass: LayoutPass) -> Request {
        (needs, shared) = (0, nil)
        if linesUpNames {
            freeNames()
            let names = names
            let widest = namesWide.map { pass.theme[$0] } ?? names.map { $0.measure(pass).wanted.width }.max() ?? 0
            for name in names { name.nameWide = min(widest, pass.room / 2) }
            pass.turnsOnRoom = true
        }
        let between = pass.theme[gap] * Double(gaps)
        let inner = pass.room - 2 * pass.theme[pad.width]
        func measure(_ child: Node, room: Double) {
            pass.room = room
            _ = child.measure(pass)
        }
        // In a row the parts that wrap are measured last, with the width the row will give them: what the others leave,
        // shared as `arrange` shares it with the others that fill.
        let wraps = axis == .across && children.contains(where: \.wraps)
        for child in children where !(wraps && child.wraps) { measure(child, room: axis == .down ? inner : .infinity) }
        if wraps {
            let shares =
                inner.isFinite
                ? Share.out(
                    inner - between,
                    among: children.map { child in
                        guard !child.wraps else {
                            child.setLimits(pass.theme)
                            return Share.Taker(
                                least: child.smallest[axis] ?? 0, most: child.largest[axis] ?? .infinity)
                        }
                        return child.held[axis].fills
                            ? Share.Taker(least: child.request.least[axis], most: child.largest[axis] ?? .infinity)
                            : Share.Taker(fixed: child.request.wanted[axis])
                    })
                : children.map { _ in Double.infinity }
            for (child, share) in zip(children, shares) where child.wraps { measure(child, room: max(share, 0)) }
            // One of them can need more than its share, as for a long word or a smallest width inside it. The others
            // have less than they were asked for then, and are asked once more, for what they get.
            if inner.isFinite {
                needs = children.reduce(0) { $0 + needed($1) }
                for (child, (asked, given)) in zip(children, zip(shares, share(inner - between, pass)))
                where child.wraps && asked > given && child.request.wanted[axis] > given {
                    measure(child, room: given)
                }
            }
        }
        needs = children.reduce(0) { $0 + needed($1) }
        var request = Request()
        for asked in children.map(\.request) {
            request.least[axis] += asked.least[axis]
            request.wanted[axis] += asked.wanted[axis]
            request.least[axis.other] = max(request.least[axis.other], asked.least[axis.other])
            request.wanted[axis.other] = max(request.wanted[axis.other], asked.wanted[axis.other])
        }
        for side in [Axis.across, .down] {
            let more = 2 * pass.theme[pad[side]] + (side == axis ? between : 0)
            request.least[side] += more
            request.wanted[side] += more
        }
        return request
    }

    private func share(_ room: Double, _ pass: LayoutPass) -> [Double] {
        // Where the parts have not even the room they need, as in a row of a list, the texts among them are cut. A
        // pixel that this line lost as its own edges went to whole ones cuts nothing.
        let isShort = axis == .across && room < pass.placed(needs)
        return Share.out(
            room,
            among: children.map { child in
                if isShort {
                    let (least, most) = (child.narrowest(pass.theme), needed(child))
                    return least < most ? Share.Taker(least: least, most: most) : Share.Taker(fixed: most)
                }
                return child.held[axis].fills
                    ? Share.Taker(least: child.request.least[axis], most: child.largest[axis] ?? .infinity)
                    : Share.Taker(fixed: child.request.wanted[axis])
            })
    }

    override func arrange(_ pass: LayoutPass) {
        var inner = frame.drawnIn(by: pass.theme[pad.width], pass.theme[pad.height])
        if edge != nil, reachesEdge {
            inner.size.width += pass.theme[pad.width]
            if pass.mirrored { inner.origin.x = frame.minX }
        }
        let between = pass.theme[gap]
        let room = inner.size[axis] - between * Double(gaps)
        let lengths = shared.flatMap { $0.room == room ? $0.lengths : nil } ?? share(room, pass)
        shared = (room, lengths)
        var along = 0.0
        for (child, length) in zip(children, lengths) {
            var across = child.length(axis.other, in: inner.size[axis.other])
            if axis == .down, inner.width < pass.placed(across) {
                across = max(inner.width, child.narrowest(pass.theme))
            }
            let free = inner.size[axis.other] - across
            let aside = align.before(free)
            var box = CGRect.zero
            box.size[axis] = length
            box.size[axis.other] = across
            box.origin = axis == .across ? CGPoint(x: along, y: aside) : CGPoint(x: aside, y: along)
            child.place(in: box.laid(in: inner, mirrored: pass.mirrored), pass)
            along += length + (child.isAbsent ? 0 : between)
        }
    }

    // The parts of an area of a split stand in a column.
    override var keptWidth: Double { axis == .down ? children.map(\.keptWidth).max() ?? 0 : 0 }

    /// A line that hugs or fills is as narrow as its parts can be.
    override func narrowest(_ theme: Theme) -> Double {
        guard [.hug, .fill].contains(held.width) else { return super.narrowest(theme) }
        let parts = children.map { $0.narrowest(theme) }
        let between = theme[gap] * Double(gaps)
        let least = axis == .across ? parts.reduce(between, +) : parts.max() ?? 0
        return max(least + 2 * theme[pad.width], smallest.width ?? 0)
    }

    override var paints: Bool { ground != nil || edge != nil }

    override func draw(_ painter: Painter) {
        var box = CGRect(origin: .zero, size: frame.size)
        if let ground { painter.fill(box, ground) }
        guard let edge else { return }
        if edge == .bottom { box.origin.y = box.maxY - painter.theme[.lineThin] }
        painter.rule(across: box)
    }
}

extension CGRect {
    /// The box less this much room at each side. One with less room than that is empty and keeps its place, so that what
    /// it holds stands there and reaches past it; the system's `insetBy` answers a box without a place.
    func drawnIn(by across: Double, _ down: Double) -> CGRect {
        CGRect(
            x: minX + across, y: minY + down, width: max(width - 2 * across, 0), height: max(height - 2 * down, 0))
    }

    /// This box, written from the leading top corner of `outer`, as it lies on the surface.
    func laid(in outer: CGRect, mirrored: Bool) -> CGRect {
        CGRect(
            x: mirrored ? outer.maxX - minX - width : outer.minX + minX, y: outer.minY + minY, width: width,
            height: height)
    }
}

/// How the room along a line is shared out (spec section 5): a part that hugs or is fixed takes what it
/// asked for, and the parts that fill share the rest evenly, none under its smallest or over its largest size.
enum Share {
    struct Taker {
        var least: Double
        var most: Double
        var fills = true

        init(least: Double, most: Double) {
            self.least = least
            self.most = max(most, least)
        }

        init(fixed: Double) {
            self.init(least: fixed, most: fixed)
            fills = false
        }
    }

    static func out(_ room: Double, among takers: [Taker]) -> [Double] {
        var lengths = takers.map { $0.fills ? nil : $0.least as Double? }
        var left = room - takers.filter { !$0.fills }.reduce(0) { $0 + $1.least }
        var open = takers.indices.filter { takers[$0].fills }
        // Each round settles the parts whose limit an even share would break, and shares what is left among
        // the others. It ends when a round settles none.
        while !open.isEmpty {
            let even = max(left, 0) / Double(open.count)
            let under = open.filter { takers[$0].least > even }
            let settled = under.isEmpty ? open.filter { takers[$0].most < even } : under
            if settled.isEmpty {
                for index in open { lengths[index] = even }
                break
            }
            for index in settled {
                let length = under.isEmpty ? takers[index].most : takers[index].least
                lengths[index] = length
                left -= length
            }
            open.removeAll(where: settled.contains)
        }
        return lengths.map { $0 ?? 0 }
    }
}

@MainActor final class SpacerNode: Node {
    /// A spacer fills along the line it is in and takes nothing across it.
    override func ownWish() -> Pair<Wish.Kind> {
        let across = (parent as? LineNode)?.axis != .down
        return Pair(width: across ? .fill : .hug, height: across ? .hug : .fill)
    }
}

@MainActor final class RuleNode: Node {
    /// A rule lies across the line it is in: a thin line as long as that line is wide.
    override func ownWish() -> Pair<Wish.Kind> {
        let upright = (parent as? LineNode)?.axis == .across
        return Pair(width: upright ? .token(.lineThin) : .stretch, height: upright ? .stretch : .token(.lineThin))
    }

    override var paints: Bool { true }

    override func draw(_ painter: Painter) { painter.fill(CGRect(origin: .zero, size: frame.size), .line) }
}
