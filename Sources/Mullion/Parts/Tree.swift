import CoreGraphics
import Foundation

/// Things inside things: the parts of an element, folders (CONTROLS, "Tree").
///
/// ```swift
/// let folders = ListValue([clips, sounds])
/// let open = Value<Set<Folder>>([clips])
/// let selected = Value<Folder?>(nil)
///
/// Tree(
///     folders, holds: { !$0.inside.rows.isEmpty }, children: { $0.inside }, open: open, selected: selected,
///     named: "folders", row: { Text($0.name, verbatim: true) })
/// ```
///
/// A row that holds others has a fold arrow at its start. A click on the arrow, or the right and left arrow
/// keys, unfold and fold it; with option, everything below it too. `open` holds the rows that are unfolded and
/// `selected` the things that are selected. A thing stands in the tree once: two rows that are equal fold and
/// are selected together. A row that is folded away is no longer selected.
///
/// Cost: nodes for the rows in view and two more at each end; for every row that could be scrolled to, its
/// thing and 2 bytes (measured: 100,000 rows of an `Int` held 1.0 MB more than 100 rows). `children` is asked when a row is unfolded, never before; `holds` is asked for every
/// such row and should cost nothing. A row that is unfolded or folded, put into a level or taken out of one,
/// places the rows in view again and leaves the others as they are.
public struct Tree<T: Hashable>: BuiltIn {
    private let make: @MainActor () -> Node

    /// A tree of which one row at most is selected.
    /// - Parameters:
    ///   - roots: the rows of the first level.
    ///   - holds: whether a row has rows inside it, and so a fold arrow.
    ///   - children: the rows inside a row. Asked when the row is unfolded.
    ///   - open: the rows that are unfolded.
    ///   - name: what a screen reader calls the tree.
    ///   - rowHeight: a size token for the height of every row; left out, it is `size.row`.
    ///   - typeToJump: how a row reads. Given, typing jumps to the first row that starts with what was typed,
    ///     and letter keys no longer reach the window's commands while the tree has the focus.
    ///   - onOpen: called with the row's thing on return and on a double click.
    ///   - reorder: true lets the user move rows among the rows they stand beside: by dragging one, and
    ///     with the commands "move up" and "move down". A row stays inside the row it is in. A move is one
    ///     step of undo.
    ///   - onMove: called in place of a move, for an app that makes the change itself, as a step of undo of its own: with the
    ///     rows, the gap they go to, named by the place of the row after it now among the rows beside it, from 0 to
    ///     their count, and the row they are all in, nil at the first level. The tree is left as it is. The user can
    ///     move rows then, with `reorder` or without.
    ///   - row: the parts of one row, after its fold arrow.
    ///   - empty: what shows while the tree holds nothing.
    public init(
        _ roots: ListValue<T>, holds: @escaping @MainActor (T) -> Bool,
        children: @escaping @MainActor (T) -> ListValue<T>, open: Value<Set<T>>, selected: Value<T?>,
        named name: String, rowHeight: Token<Double> = .sizeRow, typeToJump: (@MainActor (T) -> String)? = nil,
        onOpen: (@MainActor (T) -> Void)? = nil, reorder: Bool = false,
        onMove: (@MainActor ([T], Int, T?) -> Void)? = nil,
        @Parts row: @escaping @MainActor (T) -> [any Part], @Parts empty: () -> [any Part] = { [] }
    ) {
        let chosen = Branches<T>.Chosen(
            isMany: false, get: { selected.value.map { [$0] } ?? [] }, put: { selected.value = $0.first },
            watch: { selected.watch($0) })
        let blank = empty()
        make = {
            let branches = Branches(roots, holds, children, open, chosen)
            return Self.node(branches, name, rowHeight, typeToJump, onOpen, (reorder, onMove), row, blank)
        }
    }

    /// A tree of which any number of rows can be selected.
    public init(
        _ roots: ListValue<T>, holds: @escaping @MainActor (T) -> Bool,
        children: @escaping @MainActor (T) -> ListValue<T>, open: Value<Set<T>>, selected: Value<Set<T>>,
        named name: String, rowHeight: Token<Double> = .sizeRow, typeToJump: (@MainActor (T) -> String)? = nil,
        onOpen: (@MainActor (T) -> Void)? = nil, reorder: Bool = false,
        onMove: (@MainActor ([T], Int, T?) -> Void)? = nil,
        @Parts row: @escaping @MainActor (T) -> [any Part], @Parts empty: () -> [any Part] = { [] }
    ) {
        let chosen = Branches<T>.Chosen(
            isMany: true, get: { selected.value }, put: { selected.value = Set($0) }, watch: { selected.watch($0) })
        let blank = empty()
        make = {
            let branches = Branches(roots, holds, children, open, chosen)
            return Self.node(branches, name, rowHeight, typeToJump, onOpen, (reorder, onMove), row, blank)
        }
    }

    private static func node(
        _ branches: Branches<T>, _ name: String, _ tall: Token<Double>, _ reads: (@MainActor (T) -> String)?,
        _ onOpen: (@MainActor (T) -> Void)?, _ moving: (within: Bool, told: (@MainActor ([T], Int, T?) -> Void)?),
        _ row: @escaping @MainActor (T) -> [any Part],
        _ blank: [any Part]
    ) -> Node {
        let none: [any Part] = [EmptyState(Words.noRows)]
        var source = RowsNode.Source(
            count: { branches.count },
            row: { place in
                guard let entry = branches.entry(place) else { return [] }
                return [BranchNode(level: entry.level, open: branches.isOpen(place), row(entry.thing).build())]
            })
        if let reads {
            source.reads = { start, take in
                for thing in branches.flat.things.dropFirst(start) { guard take(reads(thing)) else { return } }
            }
        }
        source.folds = RowsNode.Folds(
            isOpen: { branches.isOpen($0) }, set: { branches.set($0, open: $1, deep: $2) },
            parent: { branches.parent(of: $0) },
            hitsArrow: { place, x, theme in
                guard let entry = branches.entry(place) else { return false }
                return BranchNode.hitsArrow(at: x - theme[RowNode.inset], level: entry.level, theme)
            })
        if moving.within || moving.told != nil { source.moves = branches.moves(onMove: moving.told) }
        source.told = { place in
            guard let entry = branches.entry(place) else { return (.list, "") }
            let open = branches.isOpen(place)
            let beside = branches.beside(place)
            return (
                .tree(level: entry.level, open: open),
                Words.branch(level: entry.level, open: open, beside.nth, of: beside.of)
            )
        }
        let node = RowsNode(
            named: name, source, picked: .places(branches.places, many: branches.isMany), tall: tall,
            empty: (blank.isEmpty ? none : blank).build())
        if let onOpen {
            node.onOpen = { place in
                if let entry = branches.entry(place) { onOpen(entry.thing) }
            }
        }
        branches.changed = { [weak node] in node?.rowsChanged($0) }
        // The node keeps the rows alive, and they tell it of a change without holding it.
        node.keeps = branches
        return node
    }

    /// The same tree with something more given to its rows.
    init(from tree: Tree<T>, _ more: @escaping @MainActor (RowsNode) -> Void) {
        make = {
            let node = tree.make()
            if let rows = node as? RowsNode { more(rows) }
            return node
        }
    }

    func node() -> Node { make() }
}

/// What stands in a row of a tree: the room of its level, its fold arrow, then the parts of the app.
@MainActor final class BranchNode: Node {
    private let level: Int
    private let open: Bool?
    private let content = LineNode(.across, gap: .space4, align: .center)

    init(level: Int, open: Bool?, _ parts: [Node]) {
        (self.level, self.open) = (level, open)
        super.init()
        content.hold(parts)
        hold([content])
    }

    override var paints: Bool { true }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    /// "Each level is indented by one step": the room of an arrow and the space after it.
    private static func step(_ theme: Theme) -> Double { theme[.sizeIcon] + theme[.space2] }
    private static func arrowStart(level: Int, _ theme: Theme) -> Double { Double(level - 1) * step(theme) }

    /// True when a point this far from the start of the row's content is on the arrow of a row of this level.
    /// The arrow takes a press as wide as `size.target`.
    static func hitsArrow(at x: Double, level: Int, _ theme: Theme) -> Bool {
        let middle = arrowStart(level: level, theme) + theme[.sizeIcon] / 2
        return abs(x - middle) <= max(theme[.sizeIcon], theme[.sizeTarget]) / 2
    }

    private func lead(_ theme: Theme) -> Double { Self.arrowStart(level: level, theme) + Self.step(theme) }

    override func ask(_ pass: LayoutPass) -> Request {
        let lead = lead(pass.theme)
        let asked = content.measure(pass)
        return Request(
            least: CGSize(width: asked.least.width + lead, height: asked.least.height),
            wanted: CGSize(width: asked.wanted.width + lead, height: asked.wanted.height))
    }

    override func narrowest(_ theme: Theme) -> Double { lead(theme) + content.narrowest(theme) }

    override func arrange(_ pass: LayoutPass) {
        let lead = min(lead(pass.theme), frame.width)
        content.place(
            in: CGRect(x: lead, y: 0, width: frame.width - lead, height: frame.height).laid(
                in: frame, mirrored: pass.mirrored), pass)
    }

    // "A row with children has a fold arrow at its start, in the same spot whether it is folded or open."
    override func draw(_ painter: Painter) {
        guard let open else { return }
        let side = painter.theme[.sizeIcon]
        var box = CGRect(
            x: Self.arrowStart(level: level, painter.theme), y: (frame.height - side) / 2, width: side, height: side)
        let mirrored = surface?.mirrored == true
        if mirrored { box.origin.x = frame.width - box.maxX }
        // A folded row points along the reading direction, as a folded panel's arrow does: left, read from the
        // right. The painter keeps an icon's shape, so the arrow is turned here.
        var strokes = (open ? Icon.Name.foldArrow : .foldArrowClosed).strokes
        if mirrored, !open { strokes = strokes.map { $0.turned(in: IconShapes.grid) } }
        painter.stroke(strokes, grid: IconShapes.grid, in: box, .muted)
    }
}
