import AppKit
import Testing

@testable import Mullion

// CONTROLS, "List": "With `columns` its things stand side by side, as many as the width has room for: small pictures of
// presets. Left and right go from one to the next, up and down from line to line."

@MainActor @Suite struct ColumnLists {
    let look: Look
    static let names = (0..<10).map { "preset \($0)" }

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// The least width of a thing here is `size.bar`: with this many points three stand side by side.
    private var three: Double { look.theme[.sizeBar] * 3 + 10 }
    private var pitch: Double { look.theme[.sizeMain] }

    private func show(
        _ width: Double, height: Double = 1000, mirrored: Bool = false, _ list: any Part
    ) throws -> (surface: Surface, rows: RowsNode) {
        let surface = Surface(look: look, size: CGSize(width: width, height: height))
        surface.mirrored = mirrored
        surface.commands = CommandBook { [] }
        surface.history = History(.builtIn)
        let root = list.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
        let rows = try #require(find(root))
        surface.focus(rows)
        return (surface, rows)
    }

    private func presets(
        _ list: ListValue<String> = ListValue(names), selected: Value<IndexSet>, reorder: Bool = false,
        onOpen: (@MainActor (Int) -> Void)? = nil
    ) -> any Part {
        List(
            list, selected: selected, named: "Presets", rowHeight: .sizeMain, columns: .sizeBar, onOpen: onOpen,
            reorder: reorder
        ) { Text($0) }
    }

    private func boxes(_ rows: RowsNode) -> [Int: CGRect] {
        Dictionary(uniqueKeysWithValues: rows.rows.map { ($0.key, $0.value.frame) })
    }

    @Test(arguments: [false, true]) func asManyStandSideBySideAsTheWidthHasRoomFor(mirrored: Bool) throws {
        let (surface, rows) = try show(three, mirrored: mirrored, presets(selected: Value([])))
        #expect(rows.lanes == 3)
        let boxes = boxes(rows)
        let (first, second, fourth) = (try #require(boxes[0]), try #require(boxes[1]), try #require(boxes[3]))
        #expect(first.minY == second.minY && fourth.minY == first.minY + pitch && fourth.minX == first.minX)
        #expect(mirrored ? first.maxX == rows.frame.maxX : first.minX == rows.frame.minX)
        #expect(mirrored ? second.maxX == first.minX : second.minX == first.maxX)
        #expect(boxes.values.allSatisfy { $0.width >= look.theme[.sizeBar] && rows.frame.contains($0) })
        // Each is pressed where it stands, and beside the last of all nothing is.
        for (place, box) in boxes {
            surface.pointerDown(at: CGPoint(x: box.midX, y: box.midY))
            surface.pointerUp(at: CGPoint(x: box.midX, y: box.midY))
            #expect(rows.picked.rows == [place])
        }
        let last = try #require(boxes[9])
        surface.pointerDown(at: CGPoint(x: rows.frame.midX, y: last.midY))
        surface.pointerUp(at: CGPoint(x: rows.frame.midX, y: last.midY))
        #expect(rows.picked.rows.isEmpty)
        // A place narrower than one thing shows one column, and a list without columns has one at any width.
        #expect(try show(40, presets(selected: Value([]))).rows.lanes == 1)
        let plain = List(ListValue(Self.names), selected: Value<Int?>(nil), named: "Presets") { Text($0) }
        #expect(try show(900, plain).rows.lanes == 1)
    }

    @Test(arguments: [false, true]) func theArrowsGoAsideAndFromLineToLine(mirrored: Bool) throws {
        let selected = Value(IndexSet())
        let (surface, _) = try show(three, mirrored: mirrored, presets(selected: selected))
        let (on, back): (Key, Key) = mirrored ? (.left, .right) : (.right, .left)
        func after(_ key: Key) -> Int? {
            #expect(surface.keyPressed(key))
            return selected.value.count == 1 ? selected.value.first : nil
        }
        #expect(after(on) == 0 && after(on) == 1 && after(.down) == 4 && after(.up) == 1)
        // On the first line there is no further up.
        #expect(after(.up) == 1 && after(back) == 0 && after(back) == 0)
        // The last line holds one thing: down from beside it goes to it, and then stays.
        #expect(after(.end) == 9 && after(back) == 8 && after(.down) == 9 && after(.down) == 9 && after(.up) == 6)
        #expect(after(.home) == 0)
        _ = after(on)
        surface.keyPressed(.down.holding(.shift))
        #expect(selected.value == IndexSet(1...4))
    }

    // A list of one column leaves left and right to the commands of the window.
    @Test func aPlainListLeavesTheSideArrowsAlone() throws {
        let plain = List(ListValue(Self.names), selected: Value<Int?>(2), named: "Presets") { Text($0) }
        let (surface, _) = try show(three, plain)
        #expect(!surface.keyPressed(.right) && !surface.keyPressed(.left))
    }

    @Test func onlyTheLinesInViewHaveNodesAndEveryThingIsReached() throws {
        let many = ListValue((0..<3000).map { "preset \($0)" })
        let selected = Value(IndexSet())
        let (surface, rows) = try show(three, height: 4 * pitch, presets(many, selected: selected))
        #expect(rows.rows.count <= (4 + 2 * RowsNode.spare) * 3)
        surface.keyPressed(.end)
        surface.layoutSubtreeIfNeeded()
        #expect(rows.offset == 1000 * pitch - rows.frame.height && rows.rows[2999] != nil)
        #expect(rows.rows.count <= (5 + 2 * RowsNode.spare) * 3)
        #expect(rows.items.last?.value == "3,000 of 3,000" || rows.items.last?.value == "3000 of 3000")
        surface.keyPressed(.pageUp)
        #expect(selected.value.first == 2999 - 3 * 3)
        selected.value = [1500]
        surface.layoutSubtreeIfNeeded()
        let box = try #require(rows.rows[1500]?.frame)
        #expect(rows.frame.contains(box))
    }

    // Another width puts others side by side: what is chosen stays in sight, else the first that showed.
    @Test(arguments: [true, false]) func anotherWidthKeepsWhatShowed(isChosen: Bool) throws {
        let many = ListValue((0..<300).map { "preset \($0)" })
        let selected = Value(IndexSet())
        let (surface, rows) = try show(three, height: 5 * pitch, presets(many, selected: selected))
        rows.move(to: 40 * pitch)
        if isChosen { selected.value = [130] }
        for width in [three / 3 + 5, three * 2, three] {
            surface.setFrameSize(CGSize(width: width, height: 5 * pitch))
            surface.layoutSubtreeIfNeeded()
            let box = rows.box(of: isChosen ? 130 : 120).intersection(rows.frame)
            #expect(box.height > 0, "\(rows.lanes) side by side at \(rows.offset / pitch)")
        }
    }

    @Test(arguments: [false, true]) func aThingIsDraggedToAPlaceBetweenTwo(mirrored: Bool) throws {
        let list = ListValue(["a", "b", "c", "d", "e"])
        let selected = Value(IndexSet())
        let (surface, rows) = try show(three, mirrored: mirrored, presets(list, selected: selected, reorder: true))
        func edge(_ place: Int, _ way: Double) -> CGPoint {
            let box = rows.box(of: place)
            return CGPoint(x: (mirrored ? box.maxX : box.minX) + (mirrored ? -way : way), y: box.midY)
        }
        surface.pointerDown(at: edge(0, 30))
        // Aside, on its own line: no step up or down is needed.
        surface.pointerDragged(to: edge(2, 4))
        #expect(rows.rows[2]?.drop == (mirrored ? .right : .left))
        surface.pointerUp(at: edge(2, 4))
        #expect(list.rows == ["b", "a", "c", "d", "e"] && selected.value == [1])
        surface.layoutSubtreeIfNeeded()
        surface.pointerDown(at: edge(1, 30))
        let last = edge(4, rows.box(of: 4).width - 4)
        surface.pointerDragged(to: last)
        #expect(rows.rows[4]?.drop == (mirrored ? .left : .right))
        surface.pointerUp(at: last)
        #expect(list.rows == ["b", "c", "d", "e", "a"])
    }

    // Among other parts it is as tall as its lines at the width it gets.
    @Test func inAScrolledPanelItIsAsTallAsItsLines() throws {
        let list = presets(selected: Value([]))
        let (surface, rows) = try show(three, height: 100, Scroll { list.height(.hug) })
        #expect(abs(rows.frame.height - 4 * pitch) < 0.01)
        surface.setFrameSize(CGSize(width: three / 3 * 2 + 10, height: 100))
        surface.layoutSubtreeIfNeeded()
        #expect(rows.lanes == 2 && abs(rows.frame.height - 5 * pitch) < 0.01)
    }
}
