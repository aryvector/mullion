import AppKit
import Testing

@testable import Mullion

// SPEC 11: a part of the app's own "handles the input or passes it on". In a row of a collection a press it passes on is
// a press on the row.

@MainActor @Suite struct CustomPartsInRows {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// A bar across its row.
    private struct Bar: CustomPart {
        var takes = false
        var name: String?
        var hasItems = false

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 10) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
            if case .press = input { return takes }
            return false
        }
        func lifts(at point: CGPoint, in size: CGSize, _ theme: Theme) -> String? { name }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            let box = CGRect(origin: .zero, size: size)
            return ReaderItem(.group, name: "bar", items: hasItems ? [ReaderItem(.button, name: "key", box: box)] : [])
        }
    }

    @MainActor private struct Shown {
        let surface: Surface
        let rows: RowsNode
        let selected = Value(IndexSet())
        let list = ListValue(["a", "b", "c"])
        let opened = Value<[Int]>([])

        init(_ look: Look, _ bar: Bar) throws {
            surface = Surface(look: look, size: CGSize(width: 300, height: 200))
            surface.commands = CommandBook { [] }
            surface.history = History(.builtIn)
            let (opened, list, selected) = (opened, list, selected)
            let root = Column {
                List(list, selected: selected, named: "l", onOpen: { opened.value.append($0) }, reorder: true) { _ in
                    bar
                }
            }.build()
            surface.adopt(root)
            surface.layoutSubtreeIfNeeded()
            func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
            rows = try #require(find(root))
        }

        /// The middle of the bar in a row.
        func bar(_ place: Int) throws -> CGPoint {
            func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
            let row = try #require(rows.children.compactMap { $0 as? RowNode }.first { $0.place == place })
            let frame = try #require(find(row)).frame
            return CGPoint(x: frame.midX, y: frame.midY)
        }

        func click(_ place: Int, clicks: Int = 1) throws {
            surface.pointerDown(at: try bar(place), clicks: clicks)
            surface.pointerUp(at: try bar(place))
        }
    }

    @Test(arguments: [false, true], [nil, "bar"]) func aPressItPassesOnIsAPressOnTheRow(
        hasItems: Bool, lifted: String?
    ) throws {
        let shown = try Shown(look, Bar(name: lifted, hasItems: hasItems))
        try shown.click(1)
        #expect(shown.selected.value == [1] && shown.surface.focused === shown.rows)
        #expect(shown.surface.keyPressed(.down))
        #expect(shown.selected.value == [2])
        try shown.click(0)
        try shown.click(0, clicks: 2)
        #expect(shown.selected.value == [0] && shown.opened.value == [0])
        shown.surface.held = .command
        try shown.click(2)
        #expect(shown.selected.value == [0, 2])
    }

    @Test func theRowIsDraggedByIt() throws {
        let shown = try Shown(look, Bar())
        let from = try shown.bar(0)
        shown.surface.pointerDown(at: from)
        shown.surface.pointerDragged(to: CGPoint(x: from.x, y: from.y + 10))
        let end = CGPoint(x: from.x, y: shown.rows.frame.minY + 3 * look.theme[.sizeRow] - 2)
        shown.surface.pointerDragged(to: end)
        shown.surface.pointerUp(at: end)
        #expect(shown.list.rows == ["b", "c", "a"])
    }

    @Test func aPressItTakesIsItsOwn() throws {
        let shown = try Shown(look, Bar(takes: true))
        try shown.click(1)
        #expect(shown.selected.value.isEmpty && shown.opened.value.isEmpty)
    }
}
