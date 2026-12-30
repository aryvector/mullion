import CoreGraphics
import Foundation

/// Which rows of a collection are selected, as the app holds it: one at most, or any number (CONTROLS,
/// "Collections": "`selected` is a value: none, one, or many").
@MainActor struct Picked {
    let isMany: Bool
    /// True where the app holds things, not places: the places are then set anew when the rows change, and
    /// are not moved along with them here.
    var followsThings = false
    /// The places in the app's list of rows at these places as they show. Nil where the rows are no list of
    /// the app's: a tree's are things inside things.
    var held: (@MainActor (IndexSet) -> IndexSet)? = { $0 }
    private let read: @MainActor () -> IndexSet
    private let write: @MainActor (IndexSet) -> Void
    private let watched: @MainActor (@escaping @MainActor () -> Void) -> Watch

    static func one(_ value: Value<Int?>) -> Picked {
        // A place before the first row is a mistake of the app's (spec section 16). It is said once for the
        // value, not at every frame that reads it, and no row is selected.
        var said: Int?
        return Picked(
            isMany: false,
            read: {
                guard let place = value.value else { return IndexSet() }
                guard place < 0 else { return IndexSet(integer: place) }
                if said != place {
                    said = place
                    Mistake.found(Words.placeBeforeFirst(place))
                }
                return IndexSet()
            }, write: { value.value = $0.first }, watched: { value.watch($0) })
    }

    static func many(_ value: Value<IndexSet>) -> Picked {
        Picked(isMany: true, read: { value.value }, write: { value.value = $0 }, watched: { value.watch($0) })
    }

    /// The places of a collection whose app holds what is selected as things, such as a tree's.
    static func places(_ value: Value<IndexSet>, many: Bool) -> Picked {
        var picked = Picked(
            isMany: many, read: { value.value }, write: { value.value = $0 }, watched: { value.watch($0) })
        picked.followsThings = true
        picked.held = nil
        return picked
    }

    /// The same selection seen in another order, as a sorted table shows its rows: `shown` gives the places
    /// that show for places the app holds, `held` the other way round.
    static func mapped(
        _ base: Picked, shown: @escaping @MainActor (IndexSet) -> IndexSet,
        held: @escaping @MainActor (IndexSet) -> IndexSet
    ) -> Picked {
        var picked = Picked(
            isMany: base.isMany, read: { shown(base.read()) }, write: { base.write(held($0)) },
            watched: base.watched)
        picked.followsThings = true
        picked.held = held
        return picked
    }

    var rows: IndexSet { read() }

    /// Selects these rows. Where one at most is held, that one is `lead` if it is among them.
    func set(_ rows: IndexSet, lead: Int?) {
        guard !isMany else { return write(rows) }
        let one = lead.flatMap { rows.contains($0) ? $0 : nil } ?? rows.first
        write(one.map { IndexSet(integer: $0) } ?? IndexSet())
    }

    func watch(_ tell: @escaping @MainActor () -> Void) -> Watch { watched(tell) }
}

/// One row of a collection that is in view: what the app's closure made for it, on the ground of its state.
@MainActor final class RowNode: Node {
    enum State {
        case plain
        /// Selected in the collection that has the focus.
        case selected
        /// Selected in a collection that has not.
        case marked
    }

    /// The room between the ends of a row and what it holds.
    static let inset = Token<Double>.space4

    var place: Int
    var state = State.plain {
        didSet { if state != oldValue { changed() } }
    }
    /// The cell of a table that the keyboard is on, counted from the row's corner, and whether it is typed in.
    var mark: (box: CGRect, isEdited: Bool)? {
        didSet { if mark?.box != oldValue?.box || mark?.isEdited != oldValue?.isEdited { changed() } }
    }
    /// The edge of the row at which rows that are dragged would be put in.
    enum Drop {
        case above, below
        /// Where things stand side by side.
        case left, right
    }
    var drop: Drop? {
        didSet { if drop != oldValue { changed() } }
    }
    private let content = LineNode(.across, gap: .space4, align: .center)

    init(_ place: Int, _ parts: [Node]) {
        self.place = place
        super.init()
        content.hold(parts)
        hold([content])
    }

    /// Lets go of what it held, with their watchers, so that it waits for another row.
    func emptied() -> RowNode {
        content.hold([])
        (state, mark, drop, spokenBefore) = (.plain, nil, nil, nil)
        return self
    }

    /// Takes the place and the parts of another row.
    func reused(_ place: Int, _ parts: [Node]) -> RowNode {
        self.place = place
        content.hold(parts)
        return self
    }

    override var paints: Bool { true }

    override func ask(_ pass: LayoutPass) -> Request { content.measure(pass) }

    override func arrange(_ pass: LayoutPass) {
        content.place(in: frame.drawnIn(by: pass.theme[Self.inset], 0), pass)
    }

    // "Filled with `color.solid` and bold while the collection has focus; `color.tint` with accent text while
    // it does not."
    override func draw(_ painter: Painter) {
        let box = CGRect(origin: .zero, size: frame.size)
        switch state {
        case .plain: break
        case .selected: painter.fill(box, .solid)
        case .marked: painter.fill(box, .tint)
        }
        if let drop {
            let thick = painter.theme[.lineFocus]
            let across = CGRect(x: 0, y: drop == .above ? 0 : box.height - thick, width: box.width, height: thick)
            let along = CGRect(x: drop == .left ? 0 : box.width - thick, y: 0, width: thick, height: box.height)
            painter.fill(drop == .above || drop == .below ? across : along, .accent)
        }
        guard let mark else { return }
        // A cell that is typed in stands on the ground of a field, whatever its row is filled with.
        if mark.isEdited { painter.fill(mark.box, .bg) }
        painter.outline(mark.box, mark.isEdited ? .ink : (state == .selected ? .onSolid : .edge))
    }

    /// The cells of a table's row, where this is one.
    var cells: TableCellsNode? { content.children.first as? TableCellsNode }

    /// The name in the row, where the app marked one.
    var name: RowNameNode? {
        func find(_ node: Node) -> RowNameNode? { node as? RowNameNode ?? node.children.lazy.compactMap(find).first }
        return find(content)
    }

    override var tone: Painter.Tone? {
        switch state {
        case .plain: nil
        case .selected: Painter.Tone(ink: .onSolid, bold: true)
        case .marked: Painter.Tone(ink: .accent, bold: false)
        }
    }

    /// What the row said before one of its cells gave way to the text that is typed: it says so still.
    var spokenBefore: String?

    /// What its parts say, one after another: "label, 3".
    var spoken: String {
        func names(_ node: Node) -> [String] { node.items.map(\.name) + node.children.flatMap(names) }
        return spokenBefore ?? names(content).filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
