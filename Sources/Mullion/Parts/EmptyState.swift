import CoreGraphics
import Foundation

/// What an area shows while it has nothing in it yet (spec section 14; CONTROLS, "Empty state").
///
/// ```swift
/// EmptyState("No clips yet", "Add video files to start.") {
///     Button("Add clips") { addClips() }
/// }
/// ```
///
/// A dashed outline around the whole area, one bold line that says what is missing, one line that says what
/// to do, and the button that does it, in the middle.
///
/// Cost: one node, its two lines and the button.
public struct EmptyState: BuiltIn {
    let missing: TextNode.Source
    let toDo: String
    let action: [any Part]
    private var drop: (hint: String, take: @MainActor (String, IndexSet) -> Void)?

    /// An empty state that says what is missing and what to do about it.
    /// - Parameter action: the button that does it.
    public init(_ missing: String, _ toDo: String = "", @Parts action: () -> [any Part] = { [] }) {
        self.missing = .fixed(missing)
        self.toDo = toDo
        self.action = action()
    }

    /// The same for a line of the library's own words that changes: no command matches what was typed.
    init(saying missing: Reading<String>, _ toDo: String, @Parts action: () -> [any Part]) {
        self.missing = .value(missing)
        self.toDo = toDo
        self.action = action()
    }

    /// The same empty state as an area that takes rows dragged out of a collection whose rows can be moved.
    /// The whole area takes them, and its outline turns to the accent colour while they are over it.
    ///
    /// ```swift
    /// EmptyState("No clips on the timeline", "Drag clips here, or add them.") {
    ///     Button("Add the selected clips") { add(selected.value) }
    /// }
    /// .takesRows(hint: "Let go to put the clip on the timeline.") { collection, rows in add(rows) }
    /// ```
    ///
    /// - Parameters:
    ///   - hint: what letting go will do, for the status line while the rows are over the area.
    ///   - take: told the name of the collection the rows come from and their places in it. The rows stay
    ///     where they were: the app does the rest. A drag is never the only way: give the area a button too.
    ///     An area that takes rows and has no button is a mistake of the app's (spec section 16).
    ///
    /// Cost: nothing while no rows are dragged; while they are, a search for the part under the pointer at each
    /// move of it.
    public func takesRows(
        hint: String, _ take: @escaping @MainActor (_ collection: String, _ rows: IndexSet) -> Void
    ) -> EmptyState {
        var copy = self
        copy.drop = (hint, take)
        return copy
    }

    func node() -> Node {
        let lines = LineNode(.down, gap: .space3, align: .center)
        var isOwn = false
        if case .value = missing { isOwn = true }
        // A line that repeats what was typed may be of any length: it is cut, and makes the area no taller.
        var held = [TextNode(missing, lines: isOwn ? .one : .wrap, verbatim: isOwn, bold: true)]
        if !toDo.isEmpty { held.append(TextNode(.fixed(toDo), rank: .muted, lines: .wrap)) }
        for text in held { text.isCentred = true }
        lines.adopt(held + action.build())
        // CONTROLS, "Empty state": "A drag is never the only way: the area keeps its button."
        if drop != nil, action.isEmpty { Mistake.found(Words.dropWithoutButton) }
        let node = EmptyStateNode()
        if let drop {
            node.dropping = (
                { if case .rows = $0 { drop.hint } else { nil } },
                { if case .rows(let places, let name) = $0 { drop.take(name, places) } }
            )
        }
        node.adopt([lines])
        return node
    }
}

@MainActor final class EmptyStateNode: Node {
    /// True while something that the area can take is dragged over it: the outline is in the accent colour.
    var isTarget = false {
        didSet { if isTarget != oldValue { changed() } }
    }

    override func dropEntered() { isTarget = true }
    override func dropLeft() { isTarget = false }
    override func dropped(_ drop: Drop) {
        isTarget = false
        super.dropped(drop)
    }
    /// Its own dashed outline says it.
    override var outlinesDrop: Bool { false }

    override var paints: Bool { true }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .fill) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let lines = children.first else { return Request() }
        let pad = 2 * pass.theme[.space6]
        pass.room = max(pass.room - pad, 0)
        let asked = lines.measure(pass)
        // Its two texts wrap where it is narrower than they are, its button does not: they ask for no wider window.
        return Request(
            least: CGSize(width: lines.narrowest(pass.theme) + pad, height: asked.least.height + pad),
            wanted: CGSize(width: asked.wanted.width + pad, height: asked.wanted.height + pad))
    }

    // What it holds stands in the middle of the area.
    override func arrange(_ pass: LayoutPass) {
        guard let lines = children.first else { return }
        let pad = pass.theme[.space6]
        let size = CGSize(
            width: min(lines.request.wanted.width, max(frame.width - 2 * pad, 0)),
            height: min(lines.request.wanted.height, max(frame.height - 2 * pad, 0)))
        lines.place(
            in: CGRect(
                x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height),
            pass)
    }

    override func draw(_ painter: Painter) {
        painter.dashes(CGRect(origin: .zero, size: frame.size), isTarget ? .accent : .edge)
    }
}
