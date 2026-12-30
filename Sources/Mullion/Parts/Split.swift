import CoreGraphics

/// Two or more areas with a line between them that the user drags (spec section 5; CONTROLS, "Split").
///
/// ```swift
/// Split(.across) {
///     Area("kinds", share: 1, smallest: 160, folds: true) { Rule() }
///     Area("stage", share: 3) { Rule() }
/// }
/// ```
///
/// Each part between the braces is one area. An `Area` gives it a name, a starting share and a smallest
/// size; any other part is an area with one share. The line is `line.thin` in `color.line` and `size.target`
/// wide to grab. It is dragged, or it takes the focus and the arrow keys move it by a step, home and end to
/// its limits. A double-click gives the starting shares back.
///
/// Cost: one node for each area and one for each line. An area that is folded holds no parts: they are let
/// go of with what they watched, and built again when it unfolds.
public struct Split: BuiltIn {
    let axis: Axis
    let areas: [any Part]

    /// A split along `axis` with the parts between the braces as its areas.
    public init(_ axis: Axis = .across, @Parts _ areas: () -> [any Part]) {
        self.axis = axis
        self.areas = areas()
    }

    func node() -> Node { SplitNode(axis, areas) }
}

/// One area of a `Split`, with what the split needs to know of it (CONTROLS, "Split").
///
/// ```swift
/// Split {
///     Area("kinds", smallest: 160, folds: true) { Rule() }
///     Area("stage", share: 3) { Rule() }
/// }
/// ```
///
/// Its parts are a column. `name` is what a screen reader calls it: "between kinds and stage". `share` is
/// its part of the room at the start, beside the shares of the other areas. `smallest` is the length it is never
/// under, along the split: in points, or a token such as a size of the app's own, which follows the theme and the text size. With `folds`, it folds away when the user drags the line past
/// half of that length, or when the window has no room for it; the line stays, and brings it back. With a
/// share of 0 it starts folded.
///
/// With `hugs`, it is no longer than its parts want to be along the split, and the areas beside it share the rest. It
/// follows its parts as they grow, and does not shrink again until the split has another width. Once the user moves a line of the split it has the length
/// they gave it; a double-click brings the rule back.
///
/// Cost: one node and its parts. Folded, none.
public struct Area: BuiltIn {
    /// Asked for as a screen reader comes to the line beside it.
    let name: @MainActor () -> String
    let share: Double
    let smallest: Least?
    let folds: Bool
    let hugs: Bool
    let parts: [any Part]
    /// For an area of a workspace: what builds its one part, each time the area unfolds.
    private let made: (@MainActor () -> Node)?

    /// An area of the parts between the braces.
    public init(
        _ name: String, share: Double = 1, smallest: Double? = nil, folds: Bool = false, hugs: Bool = false,
        @Parts _ parts: () -> [any Part]
    ) {
        self.init(name, share, smallest.map(Least.points), folds, hugs, parts())
    }

    /// An area of the parts between the braces that is never shorter than the points this token holds.
    public init(
        _ name: String, share: Double = 1, smallest: Token<Double>, folds: Bool = false, hugs: Bool = false,
        @Parts _ parts: () -> [any Part]
    ) {
        self.init(name, share, .token(smallest), folds, hugs, parts())
    }

    private init(_ name: String, _ share: Double, _ smallest: Least?, _ folds: Bool, _ hugs: Bool, _ parts: [any Part])
    {
        (self.name, self.share, self.smallest, self.folds) = ({ name }, share, smallest, folds)
        (self.hugs, self.parts, made) = (hugs, parts, nil)
    }

    /// An area of a workspace, as its arrangement has it.
    init(_ name: @escaping @MainActor () -> String, _ spot: Arrangement.Spot, made: @escaping @MainActor () -> Node) {
        (self.name, share, smallest, folds) = (name, spot.share, spot.smallest, spot.folds)
        (hugs, parts, self.made) = (spot.hugs, [], made)
    }

    func node() -> Node {
        if let made { return made() }
        let node = LineNode(.down, gap: .space4, align: .start)
        node.adopt(parts.build())
        return node
    }
}

/// The least length of an area along its split.
enum Least: Equatable, Sendable {
    case points(Double)
    case token(Token<Double>)

    func points(in theme: Theme) -> Double {
        switch self {
        case .points(let points): points
        case .token(let token): theme[token]
        }
    }
}

/// The box of one area of a split. It holds the area's parts while the area is open, and nothing while it is
/// folded.
@MainActor final class SplitAreaNode: Node {
    private let part: any Part
    private let axis: Axis
    let area: Area?
    /// Its smallest length along the split, as it was measured when it was last open.
    private(set) var least = 0.0
    /// The smallest length it has open. A panel in it that is folded needs less.
    private(set) var leastOpen = 0.0
    /// The most its parts have wanted along the split since it stands there. 0 while it was never open.
    var most: Double { max(kept, asked) }
    /// The most they wanted when the split was laid out, and what they want at the width the window asks about now.
    private var (kept, asked) = (0.0, 0.0)

    init(_ part: any Part, along axis: Axis) {
        self.part = part
        self.axis = axis
        area = part as? Area
        super.init()
        // An area that may fold and has no share was folded away by its line: it starts so, with no parts.
        if area?.folds != true || area?.share != 0 { hold([part.build()]) }
    }

    var isFolded: Bool { children.isEmpty }
    /// True for a folded panel in a split from the top down: it asks for its title bar and no more.
    private(set) var isFixed = false
    /// True when something in it asked for a size that goes by the width it was offered.
    private(set) var turnsOnRoom = false
    /// True while a folded panel in it leaves it with less to ask for than it had.
    var isThin: Bool { leastOpen > least }
    var folds: Bool { area?.folds == true }

    /// Lets its parts go. The focus is never left on a part that does not show.
    func fold() {
        guard !isFolded else { return }
        releaseFocus()
        hold([])
    }

    func unfold() { if isFolded { hold([part.build()]) } }

    /// Lets its parts go, and then takes the new ones: none that goes answers a value that the new ones set.
    func replace(_ made: () -> Node) {
        fold()
        forgetMost()
        adopt([made()])
    }

    /// What its parts wanted before counts no more.
    func forgetMost() { (kept, asked) = (0, 0) }

    /// What counts is what its parts wanted when they were measured last. A folded panel is asked when it is open again.
    func measureMostAnew() {
        mostIsOld = isFixed
        if !isFixed { kept = request.wanted[axis].rounded(.up) }
    }

    private var mostIsOld = false

    /// It grew to this length before it was built again, at the width it has now.
    func grow(to length: Double) { (kept, mostIsOld) = (max(kept, length), false) }

    /// The length it has grown to, where that is more than its parts want now.
    var grown: Double? { kept > request.wanted[axis].rounded(.up) ? kept : nil }

    override var clips: Bool { true }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .fill) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let content = children.first else { return Request() }
        let around = pass.turnsOnRoom
        pass.turnsOnRoom = false
        var asked = content.measure(pass)
        turnsOnRoom = pass.turnsOnRoom
        pass.turnsOnRoom = around || turnsOnRoom
        // A text in it is cut before the area takes room from the one beside it.
        asked.least.width = min(asked.least.width, content.narrowest(pass.theme))
        isFixed = axis == .down && (content as? PanelNode)?.isFolded == true
        if isFixed {
            least = asked.least[axis]
            leastOpen = max(leastOpen, least)
            return asked
        }
        asked.least[axis] = max(asked.least[axis], area?.smallest?.points(in: pass.theme) ?? 0)
        asked.wanted[axis] = max(asked.wanted[axis], asked.least[axis])
        least = asked.least[axis]
        let wanted = asked.wanted[axis].rounded(.up)
        if pass.onlyAsks {
            self.asked = wanted
        } else {
            (kept, self.asked) = (max(mostIsOld ? 0 : kept, wanted), 0)
            mostIsOld = false
        }
        // What stands beside a panel that folds stays where it is.
        leastOpen = axis == .across ? max(least, content.keptWidth) : least
        return asked
    }

    override var keptWidth: Double { children.first?.keptWidth ?? 0 }

    override func arrange(_ pass: LayoutPass) { children.first?.place(in: frame, pass) }
}

@MainActor final class SplitNode: Node {
    let axis: Axis
    let holders: [SplitAreaNode]
    private(set) var lines: [SplitLineNode] = []
    /// The length of each area along the split, as it was last laid out or set by the user.
    private(set) var lengths: [Double] = []
    /// What each area takes of the room beside the others: its starting share, and once the user moved a
    /// line, the length it had then.
    private var weights: [Double]
    /// The width each area was measured for, side by side.
    private var offered: [Int: Double] = [:]
    /// The width it was laid out in last.
    private var width: Double?
    /// The areas that folded because the split had no room for them. They come back when it has.
    private var squeezed: Set<Int> = []
    /// The areas that have their smallest length, for want of the room their shares would give them.
    private var short: Set<Int> = []
    /// The areas that are no longer than their parts want to be, until the user moves a line.
    private var hugging: Set<Int>
    /// Those of them whose share would give them more.
    private var capped: Set<Int> = []
    /// The areas of folded panels that the user moved a line of: such a one may be as small as the title bar.
    private var slim: Set<Int> = []
    /// What each area has beside its part of the room. A folded panel in a split from the top down is as
    /// tall as its title bar, and the area under it has the rest of its room: so its title stays where it
    /// was. It has less by that much, and the area under it more. The last area has none
    /// under it and keeps its room.
    private var lent: [Double]
    /// Told the lengths of the areas, and which are no longer than their parts want, when the user moved a line or took
    /// the start back.
    var moved: (([Double], Set<Int>) -> Void)?
    /// In a workspace: the panels in each area, and the one that was asked for last. Its area is the last to fold.
    var panelIds: [[String]] = []
    var asked: (() -> String?)?
    /// The panels in the areas that folded for want of room.
    var outOfRoom: [String] { squeezed.flatMap { panelIds.indices.contains($0) ? panelIds[$0] : [] } }
    /// In a workspace: how far the areas that hug grew before the split was built, by their places, and at which width.
    var grown: [Int: Desk.Grown] = [:]
    /// Told with each layout how far an area has grown, by its place, and at which width: nil where it has not.
    var grew: ((Int, _ length: Double?, _ width: Double) -> Void)?
    /// What a double-click on a line gives back, where it is not what the areas were made with.
    var defaults: (shares: [Double], hugging: Set<Int>)?

    /// What the user arranged, to put it back when a drag is given up.
    struct Kept {
        var weights: [Double]
        var folded: [Bool]
        var squeezed: Set<Int>
        var slim: Set<Int>
        var hugging: Set<Int>
    }

    init(_ axis: Axis, _ areas: [any Part]) {
        self.axis = axis
        holders = areas.map { SplitAreaNode($0, along: axis) }
        weights = holders.map(Self.share)
        hugging = Self.hugging(holders)
        lent = holders.map { _ in 0 }
        super.init()
        lines = holders.indices.dropLast().map { SplitLineNode(self, after: $0) }
        // In reading order a line comes between its two areas: tab meets it there.
        hold(holders.indices.flatMap { [holders[$0]] + (lines.indices.contains($0) ? [lines[$0]] : []) })
    }

    private static func share(of holder: SplitAreaNode) -> Double {
        guard let share = holder.area?.share else { return 1 }
        return share.isFinite ? max(share, 0) : 1
    }

    private static func hugging(_ holders: [SplitAreaNode]) -> Set<Int> {
        Set(holders.indices.filter { holders[$0].area?.hugs == true })
    }

    override var clips: Bool { true }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .fill) }

    override func ask(_ pass: LayoutPass) -> Request {
        var request = Request()
        let between = pass.theme[.lineThin] * Double(lines.count)
        // Side by side, each area is offered the part of the width its share gives it to wrap its text in,
        // and its smallest length where that is more: a sentence that comes then widens no area.
        let (whole, open) = (pass.room, holders.indices.filter { !holders[$0].isFolded })
        let sum = open.reduce(0) { $0 + weights[$1] }
        for (index, holder) in holders.enumerated() {
            pass.room = whole
            if axis == .across {
                let room = max(whole - between, 0)
                let fair = sum > 0 ? room * weights[index] / sum : room / Double(max(open.count, 1))
                pass.room = max(fair, holder.area?.smallest?.points(in: pass.theme) ?? 0)
            }
            _ = holder.measure(pass)
            offered[index] = pass.room
        }
        // One beside an area that needs more than its share has less than it was offered.
        if axis == .across, whole.isFinite { wrapAnew(to: shared(max(whole - between, 0)), pass) }
        for holder in holders {
            let asked = holder.request
            // An area that folds when it is squeezed asks for no room of its own.
            if !holder.folds { request.least[axis] += asked.least[axis] }
            request.wanted[axis] += asked.wanted[axis]
            request.least[axis.other] = max(request.least[axis.other], asked.least[axis.other])
            request.wanted[axis.other] = max(request.wanted[axis.other], asked.wanted[axis.other])
        }
        request.least[axis] += between
        request.wanted[axis] += between
        return request
    }

    /// Measures again the areas that are not as wide as they were offered, so that their text wraps to what they have.
    private func wrapAnew(to lengths: [Double], _ pass: LayoutPass) {
        let room = pass.room
        for (index, holder) in holders.enumerated()
        where holder.turnsOnRoom && !holder.isFolded && abs((offered[index] ?? lengths[index]) - lengths[index]) > 1 {
            pass.room = lengths[index]
            _ = holder.measure(pass)
            offered[index] = lengths[index]
        }
        pass.room = room
    }

    override var keptWidth: Double {
        let kept = holders.map(\.keptWidth)
        guard axis == .across else { return kept.max() ?? 0 }
        return kept.contains { $0 > 0 } ? zip(kept, holders).reduce(0) { $0 + max($1.0, $1.1.least) } : 0
    }

    override func arrange(_ pass: LayoutPass) {
        let thin = pass.theme[.lineThin]
        let reach = max(pass.theme[.sizeTarget] - thin, 0) / 2
        let room = max(frame.size[axis] - thin * Double(lines.count), 0)
        squeeze(into: room, pass)
        // What the parts wanted in a wider window, as a picture that keeps its shape does, says nothing in this one.
        if frame.width != width { for holder in holders { holder.measureMostAnew() } }
        // Built again as wide as it was: an area that hugs is as long as it had grown.
        for (place, was) in grown where was.width == frame.width { holders[place].grow(to: was.length) }
        grown = [:]
        width = frame.width
        lengths = shared(room)
        // Another width than it was offered: one beside it folded for want of room.
        if axis == .across { wrapAnew(to: lengths, pass) }
        let whole = CGRect(origin: .zero, size: frame.size)
        var along = 0.0
        for (index, holder) in holders.enumerated() {
            var box = whole
            box.size[axis] = lengths[index]
            box.origin = axis == .across ? CGPoint(x: along, y: 0) : CGPoint(x: 0, y: along)
            holder.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
            along += lengths[index]
            guard lines.indices.contains(index) else { break }
            var rule = whole
            rule.size[axis] = thin
            rule.origin = axis == .across ? CGPoint(x: along, y: 0) : CGPoint(x: 0, y: along)
            // Thin to look at, and `size.target` wide to grab, as far as the split reaches.
            let grab = (axis == .across ? rule.insetBy(dx: -reach, dy: 0) : rule.insetBy(dx: 0, dy: -reach))
                .intersection(whole)
            // On the pixels where the areas beside it end, as they are rounded too, and never thinner than one.
            let own = rule.laid(in: frame, mirrored: pass.mirrored)
            let (left, top) = (pass.onPixels(own.minX), pass.onPixels(own.minY))
            lines[index].rule = CGRect(
                x: left, y: top, width: max(pass.onPixels(own.maxX) - left, 1 / pass.scale),
                height: max(pass.onPixels(own.maxY) - top, 1 / pass.scale))
            lines[index].place(in: grab.laid(in: frame, mirrored: pass.mirrored), pass)
            along += thin
        }
        if let grew {
            for (place, holder) in holders.enumerated() {
                grew(place, hugging.contains(place) ? holder.grown : nil, frame.width)
            }
        }
    }

    /// The areas in their order, the one with the panel that was asked for last before the others.
    private var byNeed: [Int] {
        guard let id = asked?(), let first = panelIds.firstIndex(where: { $0.contains(id) }) else {
            return Array(holders.indices)
        }
        return [first] + holders.indices.filter { $0 != first }
    }

    /// Folds the areas that may fold, the last first, until the others have room; and unfolds the ones that
    /// folded so when there is room for them again.
    private func squeeze(into room: Double, _ pass: LayoutPass) {
        let order = byNeed
        var need = holders.filter { !$0.isFolded }.reduce(0) { $0 + $1.least }
        for index in order where squeezed.contains(index) && need + holders[index].least <= room {
            squeezed.remove(index)
            holders[index].unfold()
            // It was measured folded in this layout: its parts are new and are measured here.
            let offered = pass.room
            pass.room = axis == .across ? holders[index].least : frame.width
            _ = holders[index].measure(pass)
            self.offered[index] = pass.room
            pass.room = offered
            need += holders[index].least
        }
        for index in order.reversed() where need > room && holders[index].folds && !holders[index].isFolded {
            let holder = holders[index]
            holder.fold()
            squeezed.insert(index)
            need -= holder.least
        }
    }

    /// The length each open area has at least when the room is shared out. A folded panel has the one it has open, as
    /// far as the room goes: it would give room back otherwise, and move those before it.
    private func floors(in room: Double) -> [Double] {
        let open = holders.indices.filter { !holders[$0].isFolded }
        let more = holders.indices.map { slim.contains($0) ? 0 : holders[$0].leastOpen - holders[$0].least }
        let (spare, wanted) = (room - open.reduce(0) { $0 + holders[$1].least }, open.reduce(0) { $0 + more[$1] })
        let part = wanted > 0 ? min(max(spare / wanted, 0), 1) : 0
        return holders.indices.map { holders[$0].least + more[$0] * part }
    }

    /// The room shared out by weight, no open area under its smallest length, and none that hugs longer than its parts
    /// want where another area is there to take the rest.
    private func shared(_ room: Double) -> [Double] {
        slim = slim.filter { holders[$0].isThin }
        let floors = floors(in: room)
        capped = []
        var lengths = dealt(room, floors)
        let open = holders.indices.filter { !holders[$0].isFolded }
        while open.contains(where: { !hugging.contains($0) }) {
            let over = open.filter { place in
                let most = holders[place].most
                return hugging.contains(place) && !capped.contains(place) && most > 0
                    && lengths[place] > max(most, floors[place])
            }
            if over.isEmpty { break }
            capped.formUnion(over)
            lengths = dealt(room, floors)
        }
        short.formUnion(capped)
        lend(&lengths)
        return lengths
    }

    /// The room shared out by weight, after those in `capped` have what their parts want.
    private func dealt(_ room: Double, _ floors: [Double]) -> [Double] {
        short = []
        var lengths = [Double](repeating: 0, count: holders.count)
        var open = holders.indices.filter { !holders[$0].isFolded && !capped.contains($0) }
        for index in capped { lengths[index] = max(holders[index].most, floors[index]) }
        var left = room - capped.reduce(0) { $0 + lengths[$1] }
        // Each round settles the areas a fair part would leave under their smallest length, and shares
        // what is left among the others. It ends when a round settles none.
        while !open.isEmpty {
            let sum = open.reduce(0) { $0 + weights[$1] }
            let even = left / Double(open.count)
            let fair = open.map { sum > 0 ? left * weights[$0] / sum : even }
            let under = zip(open, fair).filter { $0.1 < floors[$0.0] }.map(\.0)
            if under.isEmpty {
                for (index, length) in zip(open, fair) { lengths[index] = length }
                break
            }
            for index in under {
                lengths[index] = floors[index]
                left -= floors[index]
            }
            short.formUnion(under)
            open.removeAll(where: under.contains)
        }
        return lengths
    }

    /// The room of a folded panel goes to the area under it.
    private func lend(_ lengths: inout [Double]) {
        lent = holders.map { _ in 0 }
        for index in holders.indices where holders[index].isFixed {
            let below = holders.indices.first { $0 > index && !holders[$0].isFolded && !holders[$0].isFixed }
            guard let below else { continue }
            let spare = lengths[index] - holders[index].least
            (lengths[index], lengths[below]) = (lengths[index] - spare, lengths[below] + spare)
            (lent[index], lent[below]) = (lent[index] - spare, lent[below] + spare)
        }
    }

    /// How many points a share stands for now: told by the areas whose share gave them their length, or by all where
    /// none has room for its own.
    private var pointsOfAShare: Double {
        let open = holders.indices.filter { !holders[$0].isFolded }
        let fair = open.filter { !short.contains($0) }
        let told = fair.isEmpty ? open : fair
        let shares = told.reduce(0) { $0 + weights[$1] }
        return shares > 0 ? told.reduce(0) { $0 + lengths[$1] - lent[$1] } / shares : 0
    }

    /// From here on the areas `moved` have the length they have in `lengths`, without the room of a folded panel. The
    /// others keep their shares, in points: also one the window has no room for, squeezed away or at its smallest
    /// length, so that it has its part of the room again in a larger window.
    private func keepLengths(moved: Set<Int>, _ points: Double) {
        weights = holders.indices.map { index in
            moved.contains(index) || points <= 0 ? max(lengths[index] - lent[index], 0) : weights[index] * points
        }
    }

    /// True for a folded panel whose room is with the area under it: a line beside it moves the areas
    /// round it.
    private func isFixed(_ place: Int) -> Bool { lent[place] < 0 }

    /// The smallest length an area is dragged to: its own, and the room it has of a folded panel.
    private func least(_ place: Int) -> Double { holders[place].least + max(lent[place], 0) }

    // MARK: What the user does with a line

    var kept: Kept {
        Kept(weights: weights, folded: holders.map(\.isFolded), squeezed: squeezed, slim: slim, hugging: hugging)
    }

    func restore(_ kept: Kept) {
        (weights, squeezed, slim, hugging) = (kept.weights, kept.squeezed, kept.slim, kept.hugging)
        for (holder, folded) in zip(holders, kept.folded) { folded ? holder.fold() : holder.unfold() }
        rearranged()
    }

    /// The starting shares again, every area open: one that started folded has one share. A split of a
    /// workspace starts from `defaults`, the app's own shares, however the user left it before it was built.
    func reset() {
        let starts = defaults ?? (holders.map(Self.share(of:)), Self.hugging(holders))
        (weights, squeezed, slim, hugging) = (starts.shares.map { $0 > 0 ? $0 : 1 }, [], [], starts.hugging)
        for holder in holders {
            holder.unfold()
            holder.forgetMost()
        }
        rearranged()
        moved?(weights, hugging)
    }

    /// The two areas a line moves: the nearest on each side that is not a folded panel.
    private func pair(_ line: Int) -> (Int, Int)? {
        guard lengths.indices.contains(line + 1), let first = (0...line).last(where: { !isFixed($0) }),
            let second = ((line + 1)..<holders.count).first(where: { !isFixed($0) })
        else { return nil }
        return (first, second)
    }

    /// Moves a line so that the open area before it is this long: the one `reach(of:)` tells the length
    /// of. The two areas beside the line share what they had together; neither goes under its smallest length, and one that may fold does so when the line is
    /// past half of that length.
    /// While the pointer holds the line, `held`, nobody is told: `letGo` tells once, at the end.
    func set(line: Int, before wanted: Double, held: Bool = false) {
        guard let (one, two) = pair(line) else { return }
        let (first, second) = (holders[one], holders[two])
        let total = lengths[one] + lengths[two]
        let wanted = min(max(wanted, 0), total)
        let (low, high) = (least(one), least(two))
        var places: [Double] = []
        if low + high <= total { places.append(min(max(wanted, low), total - high)) }
        if first.folds, wanted < low / 2 || places.isEmpty { places.append(0) }
        if second.folds, total - wanted < high / 2 || places.isEmpty { places.append(total) }
        guard let before = places.min(by: { abs($0 - wanted) < abs($1 - wanted) }) else { return }
        let points = pointsOfAShare
        (lengths[one], lengths[two]) = (before, total - before)
        keepLengths(moved: capped.union([one, two]), points)
        (hugging, capped) = ([], [])
        first.folds && before <= 0 ? first.fold() : first.unfold()
        second.folds && before >= total ? second.fold() : second.unfold()
        squeezed.subtract([one, two])
        short.subtract([one, two])
        slim.formUnion([one, two].filter { holders[$0].isThin })
        rearranged()
        if !held { moved?(weights, hugging) }
    }

    /// The pointer let the line go where it is now.
    func letGo() { moved?(weights, hugging) }

    /// One step of the keyboard. At an area's smallest length one more step folds it, where it may fold, and
    /// one step back unfolds it.
    func nudge(_ line: Int, forward: Bool) {
        guard let (one, two) = pair(line), let theme = surface?.look.theme else { return }
        let (now, total) = (lengths[one], lengths[one] + lengths[two])
        let (first, second) = (least(one), least(two))
        let step = theme[.space4]
        let wanted =
            forward
            ? (total - now <= second ? total : max(now + step, min(first, total)))
            : (now <= first ? 0 : min(now - step, max(total - second, 0)))
        set(line: line, before: wanted)
    }

    /// How long the area before a line is, and between which lengths the line moves.
    func reach(of line: Int) -> (now: Double, in: ClosedRange<Double>) {
        guard let (one, two) = pair(line) else { return (0, 0...0) }
        let total = lengths[one] + lengths[two]
        let low = min(holders[one].folds ? 0 : least(one), total)
        let high = max(total - (holders[two].folds ? 0 : least(two)), low)
        return (lengths[one], low...high)
    }

    /// What a screen reader calls an area: the name the app gave it, or its place.
    func name(of place: Int) -> String {
        let name = holders[place].area?.name() ?? ""
        return name.isEmpty ? Words.area(place + 1) : (surface?.look.written(name) ?? name)
    }

    private func rearranged() {
        resized()
        surface?.itemsChanged()
    }
}
