import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Collections": "Dragging rows to reorder or move them is on when the app allows it. The same is
// offered as "move up" and "move down" commands." SPEC 13: "Drag: never the only way."

@MainActor @Suite struct MovingRows {
    let look: Look
    static let up = Key.up.holding([.option, .command])
    static let down = Key.down.holding([.option, .command])

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private var pitch: Double { look.theme[.sizeRow] }

    private func show(@Parts _ parts: () -> [any Part]) throws -> (Surface, RowsNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.commands = CommandBook { [] }
        surface.history = History(.builtIn)
        let root = Column(parts).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
        let rows = try #require(find(root))
        surface.focus(rows)
        return (surface, rows)
    }

    private func letters(_ list: ListValue<String>, selected: Value<IndexSet>, reorder: Bool = true) -> any Part {
        List(list, selected: selected, named: "Letters", reorder: reorder) { Text($0, verbatim: true) }
    }

    /// The middle of a row, or with `gap` the line between it and the row before.
    private func point(_ rows: RowsNode, row place: Int, gap: Bool = false) -> CGPoint {
        CGPoint(x: rows.frame.minX + 20, y: rows.frame.minY + (Double(place) + (gap ? 0 : 0.5)) * pitch)
    }

    private func lined(_ rows: RowsNode) -> [String] {
        rows.children.compactMap { $0 as? RowNode }.sorted { $0.place < $1.place }.compactMap { row in
            row.drop.map { "\($0) \(row.place)" }
        }
    }

    @Test func moveUpAndMoveDownAreCommandsWithKeysAndTheyMoveTheSelectedRowOnePlace() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value(IndexSet(integer: 2))
        let (surface, rows) = try show { letters(list, selected: selected) }
        let book = try #require(surface.commands)
        #expect(book.find(Standard.rowsUp)?.name == "Move Up" && book.keys(of: Standard.rowsUp) == [Self.up])
        #expect(book.find(Standard.rowsDown)?.name == "Move Down" && book.keys(of: Standard.rowsDown) == [Self.down])
        #expect(surface.keyPressed(Self.up))
        #expect(list.rows == ["a", "c", "b", "d"] && selected.value == IndexSet(integer: 1))
        #expect(surface.said == "Moved to 2 of 4")
        #expect(book.run(Standard.rowsDown, on: surface) && book.run(Standard.rowsDown, on: surface))
        #expect(list.rows == ["a", "b", "d", "c"] && selected.value == IndexSet(integer: 3))
        // At the end there is no further down: the key is not taken, and nothing is said.
        #expect(!surface.keyPressed(Self.down) && list.rows == ["a", "b", "d", "c"])
        // A move is one step of undo, with the row that was selected.
        #expect(surface.history?.undo() == true)
        #expect(list.rows == ["a", "b", "c", "d"] && selected.value == IndexSet(integer: 2))
        #expect(rows.items.map(\.name) == ["a", "b", "c", "d"])
    }

    // docs/values.md, "Undo": 'After "remove", it selects the row again.' What shows the chosen row says so too.
    @Test(arguments: [0, 1, 3]) func afterAnUndoWhatShowsTheChosenRowNamesIt(_ place: Int) throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value<Int?>(place)
        let read = selected.map { place in place.map { list.rows[$0] } ?? "none" }
        let row = list.row(at: selected)
        let (surface, _) = try show {
            List(list, selected: selected, named: "Letters") { Text($0) }
            Text(read)
        }
        let name = list.rows[place]
        surface.history?.run("remove") { list.remove(at: place) }
        #expect(list.rows.count == 3 && row.value != name)
        #expect(surface.history?.undo() == true)
        #expect(selected.value == place && read.value == name && row.value == name)
        #expect(surface.history?.redo() == true)
        #expect(list.rows.count == 3 && row.value == selected.value.map { list.rows[$0] })
    }

    // CONTROLS, "Collections": "Arrow keys move; with shift they extend." After an undo the keyboard is on the
    // row that is selected again: shift with an arrow extends from it.
    @Test func afterAnUndoTheKeyboardIsOnTheRowThatIsSelected() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value(IndexSet(integer: 2))
        let (surface, rows) = try show { letters(list, selected: selected) }
        #expect(surface.keyPressed(Self.up) && surface.keyPressed(Self.up) && rows.lead == 0)
        #expect(surface.history?.undo() == true && surface.history?.undo() == true)
        #expect(list.rows == ["a", "b", "c", "d"] && selected.value == IndexSet(integer: 2) && rows.lead == 2)
        surface.keyPressed(Key.down.holding(.shift))
        #expect(selected.value == IndexSet([2, 3]))
    }

    // "Right-click opens the menu for the selected rows, or for the row under the pointer": its "move up" and
    // "move down" are about those rows, also where the keyboard was elsewhere before the click.
    @Test func theMenuOfARowOffersItsMovesAlsoWhereTheKeyboardWasElsewhere() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value(IndexSet(integer: 1))
        let (surface, rows) = try show {
            letters(list, selected: selected).menu(Menu([.command(Standard.rowsUp), .command(Standard.rowsDown)]))
        }
        surface.focus(nil)
        surface.menuAsked(at: point(rows, row: 1))
        func opened() throws -> MenuNode {
            surface.layoutSubtreeIfNeeded()
            return try #require((surface.overlay as? MenuStack)?.menus.first)
        }
        var menu = try opened()
        #expect(menu.items.map(\.name) == ["Move Up", "Move Down"] && menu.items.map(\.isOff) == [false, false])
        surface.keyPressed(.escape)
        // A row that is not selected is selected by the click, and the first row has no way up.
        surface.focus(nil)
        surface.menuAsked(at: point(rows, row: 0))
        menu = try opened()
        #expect(selected.value == IndexSet(integer: 0) && menu.items.map(\.isOff) == [true, false])
    }

    @Test func severalSelectedRowsMoveTogetherAndStandSideBySide() throws {
        let list = ListValue(["a", "b", "c", "d", "e"])
        let selected = Value(IndexSet([1, 3]))
        let (surface, _) = try show { letters(list, selected: selected) }
        #expect(surface.keyPressed(Self.down))
        #expect(list.rows == ["a", "c", "e", "b", "d"] && selected.value == IndexSet([3, 4]))
        #expect(surface.history?.undo() == true && selected.value == IndexSet([1, 3]))
        #expect(surface.keyPressed(Self.up))
        #expect(list.rows == ["b", "d", "a", "c", "e"] && selected.value == IndexSet([0, 1]))
        #expect(!surface.keyPressed(Self.up))
    }

    @Test func whereTheAppDoesNotAllowItNoKeyAndNoDragMovesARow() throws {
        let list = ListValue(["a", "b", "c"])
        let selected = Value(IndexSet(integer: 1))
        let (surface, rows) = try show { letters(list, selected: selected, reorder: false) }
        #expect(!surface.keyPressed(Self.up) && !surface.keyPressed(Self.down))
        surface.pointerDown(at: point(rows, row: 0))
        surface.pointerDragged(to: point(rows, row: 3, gap: true))
        #expect(lined(rows).isEmpty)
        surface.pointerUp(at: point(rows, row: 3, gap: true))
        #expect(list.rows == ["a", "b", "c"] && surface.history?.undo() == false)
        // With no row selected there is nothing to move.
        let none = try show { letters(ListValue(["a", "b"]), selected: Value(IndexSet())) }
        #expect(!none.0.keyPressed(Self.down))
    }

    @Test func aRowIsDraggedToAGapWhichALineShowsAndEscapeCallsTheDragOff() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value(IndexSet())
        let (surface, rows) = try show { letters(list, selected: selected) }
        surface.pointerDown(at: point(rows, row: 0))
        #expect(selected.value == IndexSet(integer: 0))
        // A press that barely moves is a click.
        surface.pointerDragged(to: CGPoint(x: point(rows, row: 0).x, y: point(rows, row: 0).y + 2))
        #expect(lined(rows).isEmpty)
        surface.pointerDragged(to: point(rows, row: 3, gap: true))
        #expect(lined(rows) == ["above 3"])
        surface.pointerDragged(to: CGPoint(x: 20, y: rows.frame.maxY - 1))
        #expect(lined(rows) == ["below 3"])
        surface.pointerDragged(to: point(rows, row: 3, gap: true))
        surface.pointerUp(at: point(rows, row: 3, gap: true))
        #expect(list.rows == ["b", "c", "a", "d"] && selected.value == IndexSet(integer: 2) && lined(rows).isEmpty)
        #expect(surface.said == "Moved to 3 of 4")
        // Escape while it is dragged: the row stays where it was, and the line is gone.
        surface.pointerDown(at: point(rows, row: 2))
        surface.pointerDragged(to: point(rows, row: 0, gap: true))
        #expect(lined(rows) == ["above 0"] && surface.keyPressed(.escape))
        #expect(lined(rows).isEmpty)
        surface.pointerUp(at: point(rows, row: 0, gap: true))
        #expect(list.rows == ["b", "c", "a", "d"])
        // Let go where it started, it moved nowhere: that is no step of undo.
        surface.pointerDown(at: point(rows, row: 1))
        surface.pointerDragged(to: point(rows, row: 3, gap: true))
        surface.pointerDragged(to: point(rows, row: 1, gap: true))
        surface.pointerUp(at: point(rows, row: 1, gap: true))
        #expect(list.rows == ["b", "c", "a", "d"])
        #expect(surface.history?.undo() == true && list.rows == ["a", "b", "c", "d"])
        #expect(surface.history?.undo() == false)
    }

    @Test func aTreesRowsMoveAmongTheRowsBesideThemAndStayInsideTheirRow() throws {
        let roots = ListValue(["fruit", "tools"])
        let inside = ["fruit": ListValue(["apple", "pear", "plum"]), "tools": ListValue(["saw"])]
        let none = ListValue<String>([])
        let selected = Value<Set<String>>(["pear"])
        let (surface, rows) = try show {
            Tree(
                roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? none }, open: Value(["fruit"]),
                selected: selected, named: "Things", reorder: true, row: { Text($0, verbatim: true) })
        }
        func shown() -> [String] {
            surface.layoutSubtreeIfNeeded()
            return rows.items.map(\.name)
        }
        #expect(shown() == ["fruit", "apple", "pear", "plum", "tools"])
        #expect(surface.keyPressed(Self.up))
        #expect(inside["fruit"]?.rows == ["pear", "apple", "plum"] && selected.value == ["pear"])
        #expect(shown() == ["fruit", "pear", "apple", "plum", "tools"] && surface.said.hasPrefix("Moved to "))
        // The first of the rows beside it goes no further up: it does not leave the row it is in.
        #expect(!surface.keyPressed(Self.up) && roots.rows == ["fruit", "tools"])
        // A row that is unfolded moves with the rows inside it.
        selected.value = ["fruit"]
        #expect(surface.keyPressed(Self.down))
        #expect(roots.rows == ["tools", "fruit"] && shown() == ["tools", "fruit", "pear", "apple", "plum"])
        #expect(!surface.keyPressed(Self.down))
        // Rows of two different rows have no place to go to together.
        selected.value = ["pear", "tools"]
        #expect(!surface.keyPressed(Self.up) && !surface.keyPressed(Self.down))
        // A drag ends at the nearest gap between the rows beside it: over "tools" is as far up as "plum" goes.
        surface.pointerDown(at: point(rows, row: 4))
        #expect(selected.value == ["plum"])
        surface.pointerDragged(to: point(rows, row: 0, gap: true))
        #expect(lined(rows) == ["above 2"])
        surface.pointerUp(at: point(rows, row: 0, gap: true))
        #expect(inside["fruit"]?.rows == ["plum", "pear", "apple"] && selected.value == ["plum"])
        #expect(surface.history?.undo() == true && inside["fruit"]?.rows == ["pear", "apple", "plum"])
    }

    // CONTROLS, "Collections": "`selected` of a list and of a table holds places … and follows its things". SPEC 15:
    // "Scrolling reuses them." A move is told by its rows, so a list of any length is not made anew for it: the rows
    // in view keep their parts, in their new order, and what is selected stays on its things.
    @Test func aMoveBuildsNoRowAnewAndWhatIsSelectedGoesAlong() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value(IndexSet([1, 3]))
        let (surface, rows) = try show { letters(list, selected: selected) }
        let built = rows.built
        #expect(list.move(IndexSet(integer: 0), toGap: 3) != nil)
        surface.layoutSubtreeIfNeeded()
        #expect(list.rows == ["b", "c", "a", "d"] && selected.value == IndexSet([0, 3]))
        #expect(rows.built == built && rows.items.map(\.name) == ["b", "c", "a", "d"])
    }

    // CONTROLS: "A table moves its rows … only while it is not sorted; a tree moves a row among the rows beside it."
    // A row of a tree moves past every row inside an unfolded row beside it, and takes the rows inside itself along.
    // A row that is selected inside a row that moves is still the selected one.
    @Test func aTreesRowMovesPastTheRowsInsideAnUnfoldedRowAndTakesItsOwnAlong() throws {
        let roots = ListValue(["a", "b", "c", "d"])
        let inside = ["a": ListValue(["a1", "a2"]), "c": ListValue(["c1"])]
        let none = ListValue<String>([])
        let selected = Value<Set<String>>(["c"])
        let (surface, rows) = try show {
            Tree(
                roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? none }, open: Value(["a", "c"]),
                selected: selected, named: "Things", reorder: true, row: { Text($0, verbatim: true) })
        }
        func shown() -> [String] {
            surface.layoutSubtreeIfNeeded()
            return rows.items.map(\.name)
        }
        #expect(shown() == ["a", "a1", "a2", "b", "c", "c1", "d"])
        #expect(surface.keyPressed(Self.up))
        #expect(roots.rows == ["a", "c", "b", "d"] && shown() == ["a", "a1", "a2", "c", "c1", "b", "d"])
        #expect(surface.keyPressed(Self.up))
        #expect(roots.rows == ["c", "a", "b", "d"] && shown() == ["c", "c1", "a", "a1", "a2", "b", "d"])
        #expect(selected.value == ["c"] && rows.picked.rows == IndexSet(integer: 0))
        #expect(!surface.keyPressed(Self.up))
        // The app moves a row itself: the row selected inside it is found at its new place.
        selected.value = ["a2"]
        #expect(rows.picked.rows == IndexSet(integer: 4))
        #expect(roots.move(IndexSet(integer: 1), toGap: 4) != nil)
        #expect(shown() == ["c", "c1", "b", "d", "a", "a1", "a2"])
        #expect(rows.picked.rows == IndexSet(integer: 6) && selected.value == ["a2"])
        // Down again by the key, past "c1": the two rows of the first level change places.
        selected.value = ["c"]
        #expect(surface.keyPressed(Self.down))
        #expect(roots.rows == ["b", "c", "d", "a"] && shown() == ["b", "c", "c1", "d", "a", "a1", "a2"])
    }

    // CONTROLS, "Collections": "`selected` … follows its things". A row the app moves takes the keyboard along with
    // what is selected: the next arrow key goes on from the row's new place.
    @Test func aRowTheAppMovesInATreeTakesTheKeyboardAlong() throws {
        let roots = ListValue(["a", "b", "c", "d", "e", "f"])
        let none = ListValue<String>([])
        let selected = Value<Set<String>>([])
        let (surface, _) = try show {
            Tree(
                roots, holds: { _ in false }, children: { _ in none }, open: Value([]), selected: selected,
                named: "Things", reorder: true, row: { Text($0, verbatim: true) })
        }
        for _ in 0..<5 { surface.keyPressed(.down) }
        #expect(selected.value == ["e"])
        #expect(roots.move(IndexSet(integer: 4), toGap: 1) != nil)
        #expect(roots.rows == ["a", "e", "b", "c", "d", "f"] && selected.value == ["e"])
        surface.keyPressed(.down)
        #expect(selected.value == ["b"])
    }

    // CONTROLS: a tree moves a row "among the rows beside it". A move that changes nothing leaves no mark of where
    // its rows stood for the next change of the tree's lists: in a tree that shows a thing twice it would send that
    // change to the copy the move was in.
    @Test func aMoveThatChangesNothingLeavesNoMarkForTheNextChange() throws {
        let inside = ListValue(["a", "b"])
        let none = ListValue<String>([])
        let picked = Value<Set<String>>([])
        let chosen = Branches<String>.Chosen(
            isMany: true, get: { picked.value }, put: { picked.value = Set($0) }, watch: { picked.watch($0) })
        let branches = Branches(
            ListValue(["p"]), { $0 == "p" }, { $0 == "p" ? inside : none }, Value(["p"]), chosen)
        #expect(branches.moves().move(IndexSet(integer: 1), 1) == nil && inside.rows == ["a", "b"])
        #expect(branches.near == nil)
    }

    // An edit costs the same at any length: at most 3 times as long for 100 times as many. In 100,000 rows of a tree,
    // one of them unfolded, moving 2,000 selected rows down takes at most 3 times as long as moving 20: the rows of
    // the level are counted once, not once for each.
    @Test func aTreeMovesManySelectedRowsInOnePassOverItsRows() throws {
        func took(selecting count: Int) throws -> Duration {
            let roots = ListValue(Array(0..<100_000))
            let inside = ListValue([-1])
            let none = ListValue<Int>([])
            let chosen = Set(stride(from: 1, to: 100_000, by: 100_000 / count).prefix(count))
            let selected = Value(chosen)
            let (surface, _) = try show {
                Tree(
                    roots, holds: { $0 == 0 }, children: { $0 == 0 ? inside : none }, open: Value([0]),
                    selected: selected, named: "Numbers", reorder: true, row: { Text("\($0)", verbatim: true) })
            }
            let clock = ContinuousClock()
            let start = clock.now
            #expect(surface.keyPressed(Self.down))
            let took = clock.now - start
            #expect(selected.value == chosen && roots.rows != Array(0..<100_000))
            return took
        }
        _ = try took(selecting: 20)
        let (few, many) = (try took(selecting: 20), try took(selecting: 2_000))
        print("A tree move in 100,000 rows: 20 selected \(few), 2,000 selected \(many)")
        #expect(many <= few * 3, "20 rows took \(few), 2,000 took \(many)")
    }

    @Test func aTablesRowsMoveInTheListsOrderAndNotWhileItIsSortedByAColumn() throws {
        let list = ListValue(["b", "a", "c"])
        let selected = Value<Int?>(0)
        let sortedBy = Value<TableSort?>(nil)
        let columns = [TableColumn<String>("Letter", sorts: { $0 < $1 }, cell: { Text($0, verbatim: true) })]
        let (surface, _) = try show {
            Table(list, columns: columns, selected: selected, sortedBy: sortedBy, named: "Letters", reorder: true)
        }
        #expect(surface.keyPressed(Self.down))
        #expect(list.rows == ["a", "b", "c"] && selected.value == 1)
        // Sorted, a row stands where its column puts it: there is no place to move it to.
        sortedBy.value = TableSort("Letter", ascending: false)
        #expect(!surface.keyPressed(Self.down) && !surface.keyPressed(Self.up))
        #expect(list.rows == ["a", "b", "c"])
    }

    // CONTROLS, "Collections": "Rows that are dragged to an edge and rest there scroll the list a row at a time, until the
    // drag moves on or there is no more."
    @Test func rowsScrollWhileADragRestsAtTheirEdge() throws {
        let list = ListValue((0..<30).map { "row \($0)" })
        let (surface, rows) = try show { letters(list, selected: Value(IndexSet())) }
        func beat() throws { surface.beats.fireNow(try #require(surface.atEdge?.next)) }
        let edge = CGPoint(x: 20, y: rows.frame.maxY - 3)
        surface.pointerDown(at: point(rows, row: 1))
        surface.pointerDragged(to: point(rows, row: 3))
        #expect(surface.atEdge == nil)
        // One that only passes the edge moves nothing.
        surface.pointerDragged(to: edge)
        #expect(surface.atEdge != nil && rows.offset == 0)
        surface.pointerDragged(to: point(rows, row: 3))
        #expect(surface.atEdge == nil && rows.offset == 0)
        // The pointer rests there: the rows go on under it, and the line with them. A move along the edge starts nothing
        // anew.
        surface.pointerDragged(to: edge)
        let wait = surface.atEdge?.next
        surface.pointerDragged(to: CGPoint(x: edge.x + 5, y: edge.y))
        #expect(surface.atEdge?.next === wait)
        let before = try #require(rows.drag?.gap)
        try beat()
        try beat()
        #expect(rows.offset == 2 * pitch && rows.drag?.gap == before + 2 && lined(rows).count == 1)
        // To the end, and no further; also with the pointer under the rows.
        surface.pointerDragged(to: CGPoint(x: edge.x, y: rows.frame.maxY + 30))
        for _ in 0..<40 where surface.atEdge != nil { try beat() }
        #expect(surface.atEdge == nil && rows.offset == 30 * pitch - rows.frame.height && rows.drag?.gap == 30)
        // Back up from there, and let go: no beat is left, and the row is where the line was.
        surface.pointerDragged(to: CGPoint(x: 20, y: rows.frame.minY + 3))
        try beat()
        let gap = try #require(rows.drag?.gap)
        surface.pointerUp(at: CGPoint(x: 20, y: rows.frame.minY + 3))
        #expect(surface.atEdge == nil && list.rows[gap - 1] == "row 1")
        // Escape ends it as well.
        surface.pointerDown(at: CGPoint(x: 20, y: rows.frame.midY))
        surface.pointerDragged(to: edge)
        #expect(surface.atEdge != nil && surface.keyPressed(.escape) && surface.atEdge == nil)
    }

    @Test func rowsThatMayNotBeMovedStandStillUnderADrag() throws {
        let list = ListValue((0..<30).map { "row \($0)" })
        let (surface, rows) = try show { letters(list, selected: Value(IndexSet()), reorder: false) }
        surface.pointerDown(at: point(rows, row: 1))
        surface.pointerDragged(to: CGPoint(x: 20, y: rows.frame.maxY - 3))
        #expect(surface.atEdge == nil)
    }

    // A press on the last row that shows, and a hand that is not quite still: the rows go only the way the drag goes.
    @Test func aDragAwayFromTheEdgeItBeganAtScrollsNothing() throws {
        let list = ListValue((0..<30).map { "row \($0)" })
        let (surface, rows) = try show { letters(list, selected: Value(IndexSet())) }
        let last = CGPoint(x: 20, y: rows.frame.maxY - 6)
        func moved(by distance: Double) -> CGPoint { CGPoint(x: last.x, y: last.y + distance) }
        surface.pointerDown(at: last)
        surface.pointerDragged(to: moved(by: -10))
        #expect(rows.drag?.gap != nil && surface.atEdge == nil)
        surface.pointerDragged(to: moved(by: 5))
        #expect(surface.atEdge != nil)
        // Once it was away from the edge, it scrolls wherever it comes back to it.
        surface.pointerDragged(to: CGPoint(x: 20, y: rows.frame.midY))
        #expect(surface.atEdge == nil)
        surface.pointerDragged(to: moved(by: -10))
        #expect(surface.atEdge != nil)
        // A key that is held or let go meanwhile changes nothing.
        let wait = surface.atEdge?.next
        surface.heldChanged(to: .shift)
        surface.heldChanged(to: [])
        #expect(surface.atEdge?.next === wait)
        surface.pointerUp(at: last)
    }

    @Test func aSortedTableScrollsUnderNoDrag() throws {
        let (surface, rows) = try show {
            Table(
                ListValue((0..<30).map { "row \($0)" }),
                columns: [TableColumn("Name", sorts: { $0 < $1 }) { Text($0, verbatim: true) }],
                selected: Value<Int?>(nil), sortedBy: Value(TableSort("Name")), named: "T", reorder: true)
        }
        surface.pointerDown(at: CGPoint(x: 20, y: rows.frame.midY))
        surface.pointerDragged(to: CGPoint(x: 20, y: rows.frame.maxY - 3))
        #expect(surface.atEdge == nil)
    }

    // "Called in place of a move, for an app that makes the change itself."
    @Test func anAppThatMakesTheMoveItselfIsToldOfItAndTheListIsLeftAsItIs() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value(IndexSet([1, 2]))
        let told = Value<[String]>([])
        func note(_ places: IndexSet, _ gap: Int) { told.value.append("\(places.map { $0 }) to \(gap)") }
        for part in ["list", "table"] {
            told.value = []
            let (surface, rows) = try show {
                if part == "list" {
                    List(list, selected: selected, named: "L", onMove: note) { Text($0, verbatim: true) }
                } else {
                    Table(
                        list, columns: [TableColumn("Name") { Text($0, verbatim: true) }], selected: selected,
                        named: "T",
                        onMove: note)
                }
            }
            #expect(surface.keyPressed(Self.down) && told.value == ["[1, 2] to 4"], "\(part)")
            #expect(surface.keyPressed(Self.up) && told.value.last == "[1, 2] to 0")
            #expect(list.rows == ["a", "b", "c", "d"] && selected.value == [1, 2])
            #expect(surface.history?.undo() == false, "no step of the kit's own")
            // A drag, and one that ends where it began.
            surface.pointerDown(at: point(rows, row: 1))
            surface.pointerDragged(to: point(rows, row: 4, gap: true))
            #expect(lined(rows) == ["below 3"])
            surface.pointerUp(at: point(rows, row: 4, gap: true))
            #expect(told.value.count == 3 && told.value.last == "[1, 2] to 4")
            surface.pointerDown(at: point(rows, row: 1))
            surface.pointerDragged(to: point(rows, row: 4, gap: true))
            surface.pointerDragged(to: point(rows, row: 2, gap: true))
            surface.pointerUp(at: point(rows, row: 2, gap: true))
            #expect(told.value.count == 3, "\(told.value)")
        }
    }

    // The app's own change, one step of its own undo; the screen reader hears where the rows went.
    @Test func theMoveAnAppMakesIsItsOwnStepAndIsSaid() throws {
        let list = ListValue(["a", "b", "c"])
        let selected = Value(IndexSet(integer: 0))
        var surface: Surface?
        let (made, _) = try show {
            List(
                list, selected: selected, named: "L",
                onMove: { places, gap in
                    surface?.history?.run("Own move") {
                        if let now = list.move(places, toGap: gap) { selected.value = now }
                    }
                }
            ) { Text($0, verbatim: true) }
        }
        surface = made
        #expect(made.keyPressed(Self.down) && list.rows == ["b", "a", "c"] && selected.value == [1])
        #expect(made.said == "Moved to 2 of 3")
        #expect(made.history?.undo() == true && list.rows == ["a", "b", "c"] && selected.value == [0])
        #expect(made.history?.undo() == false)
    }

    @Test func aTreeTellsTheRowsTheGapAndTheRowTheyAreIn() throws {
        let roots = ListValue(["a", "b", "c"])
        let inside = ["a": ListValue(["a1", "a2", "a3"]), "a2": ListValue(["x"])]
        let none = ListValue<String>([])
        let selected = Value<Set<String>>(["a3"])
        let told = Value<[String]>([])
        let (surface, _) = try show {
            Tree(
                roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? none }, open: Value(["a", "a2"]),
                selected: selected, named: "Things",
                onMove: { rows, gap, parent in told.value.append("\(rows) to \(gap) in \(parent ?? "none")") },
                row: { Text($0, verbatim: true) })
        }
        #expect(surface.keyPressed(Self.up) && told.value == [#"["a3"] to 1 in a"#])
        #expect(inside["a"]?.rows == ["a1", "a2", "a3"] && selected.value == ["a3"])
        #expect(!surface.keyPressed(Self.down))
        selected.value = ["a"]
        #expect(surface.keyPressed(Self.down) && told.value.last == #"["a"] to 2 in none"#)
        selected.value = ["c"]
        #expect(surface.keyPressed(Self.up) && told.value.last == #"["c"] to 1 in none"#)
        #expect(roots.rows == ["a", "b", "c"])
    }
}
