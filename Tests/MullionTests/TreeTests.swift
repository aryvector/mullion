import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Collections" and "Tree".

@MainActor @Suite struct Trees {
    struct Thing: Hashable {
        let name: String
        init(_ name: String) { self.name = name }
    }

    /// A window with three parts, of which the title bar and the body hold more; then a status line.
    @MainActor final class Things {
        let roots = ListValue([Thing("window"), Thing("status")])
        var inside: [String: ListValue<Thing>] = [
            "window": ListValue([Thing("icon"), Thing("title bar"), Thing("body")]),
            "title bar": ListValue([Thing("close"), Thing("title")]),
            "body": ListValue([Thing("list"), Thing("stage")]),
        ]
        /// The rows whose children were asked for, in order.
        var asked: [String] = []
        let open = Value<Set<Thing>>([])

        func children(_ part: Thing) -> ListValue<Thing> {
            asked.append(part.name)
            return inside[part.name] ?? ListValue([])
        }
    }

    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private var pitch: Double { look.theme[.sizeRow] }

    private func show(_ parts: Things, selected: Value<Thing?> = Value(nil)) throws -> (Surface, RowsNode) {
        let tree = Tree(
            parts.roots, holds: { parts.inside[$0.name] != nil }, children: { parts.children($0) }, open: parts.open,
            selected: selected, named: "Parts", row: { Text($0.name, verbatim: true) })
        return try show { tree }
    }

    private func show(@Parts _ parts: () -> [any Part]) throws -> (Surface, RowsNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        let root = Column(parts).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(find(root)))
    }

    private func names(_ surface: Surface, _ rows: RowsNode) -> [String] {
        surface.layoutSubtreeIfNeeded()
        return rows.items.map(\.name)
    }

    /// Where the text of a row starts, from the start of the rows.
    private func textStart(_ rows: RowsNode, row place: Int) throws -> Double {
        func text(_ node: Node) -> TextNode? { node as? TextNode ?? node.children.lazy.compactMap(text).first }
        let row = try #require(rows.children.compactMap { $0 as? RowNode }.first { $0.place == place })
        return Double(try #require(text(row)).frame.minX - rows.frame.minX)
    }

    private func press(_ surface: Surface, _ rows: RowsNode, row place: Int, x: Double, _ held: Key.Held = []) {
        let point = CGPoint(x: rows.frame.minX + x, y: rows.frame.minY + (Double(place) + 0.5) * pitch)
        surface.held = held
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
        surface.held = []
    }

    // "Children are asked for when a row is unfolded, not before."
    @Test func childrenAreAskedForWhenARowIsUnfolded() throws {
        let parts = Things()
        let (surface, rows) = try show(parts)
        #expect(names(surface, rows) == ["window", "status"] && parts.asked.isEmpty)
        parts.open.value = [Thing("window")]
        #expect(names(surface, rows) == ["window", "icon", "title bar", "body", "status"])
        #expect(parts.asked == ["window"])
        parts.open.value = [Thing("window"), Thing("body")]
        #expect(names(surface, rows) == ["window", "icon", "title bar", "body", "list", "stage", "status"])
        #expect(parts.asked == ["window", "body"])
        // Folding asks for nothing, and what was inside goes with the row.
        parts.open.value = [Thing("body")]
        #expect(names(surface, rows) == ["window", "status"] && parts.asked == ["window", "body"])
    }

    // "Each level is indented by one step. A row with children has a fold arrow at its start, in the same
    // spot whether it is folded or open."
    @Test func eachLevelIsIndentedByOneStepAndTheArrowStaysInItsSpot() throws {
        let parts = Things()
        parts.open.value = [Thing("window"), Thing("title bar")]
        let (surface, rows) = try show(parts)
        #expect(names(surface, rows) == ["window", "icon", "title bar", "close", "title", "body", "status"])
        let step = look.theme[.sizeIcon] + look.theme[.space2]
        let first = try textStart(rows, row: 0)
        // A row that holds nothing keeps the arrow's room, so the names of one level stand in line.
        #expect(try textStart(rows, row: 1) == first + step && textStart(rows, row: 2) == first + step)
        #expect(try textStart(rows, row: 3) == first + 2 * step)
        #expect(try textStart(rows, row: 6) == first)
        // The arrow of the first row: drawn before its text, at the same place folded and unfolded.
        func arrow() throws -> [Int] {
            surface.layoutSubtreeIfNeeded()
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let ground = picture.pixel(Int((rows.frame.maxX - 4) * 2), Int((rows.frame.minY + pitch / 2) * 2))
            let (from, to) = (Int(rows.frame.minX * 2), Int((rows.frame.minX + first) * 2))
            let top = Int(rows.frame.minY * 2)
            let drawn = (from..<to).filter { x in
                (top..<top + Int(pitch * 2)).contains { picture.pixel(x, $0) != ground }
            }
            return [try #require(drawn.first), try #require(drawn.last)]
        }
        let unfolded = try arrow()
        parts.open.value = []
        let folded = try arrow()
        let side = Int(look.theme[.sizeIcon] * 2)
        #expect(abs(unfolded[0] - folded[0]) < side && abs(unfolded[1] - folded[1]) < side)
        #expect(unfolded[1] < Int((rows.frame.minX + first) * 2))
    }

    // "Keys: right unfolds a row or goes to its first child; left folds it or goes to its parent."
    @Test func rightAndLeftUnfoldFoldAndWalk() throws {
        let parts = Things()
        let selected = Value<Thing?>(nil)
        let (surface, rows) = try show(parts, selected: selected)
        surface.keyPressed(.tab)
        surface.keyPressed(.down)
        #expect(selected.value == Thing("window"))
        #expect(surface.keyPressed(.right) && parts.open.value == [Thing("window")])
        #expect(selected.value == Thing("window"))
        #expect(surface.keyPressed(.right) && selected.value == Thing("icon"))
        // A row that holds nothing: right does nothing, left goes to the row that holds it.
        #expect(surface.keyPressed(.right) && selected.value == Thing("icon"))
        surface.keyPressed(.down)
        surface.keyPressed(.right)
        surface.keyPressed(.right)
        #expect(selected.value == Thing("close") && parts.open.value == [Thing("window"), Thing("title bar")])
        #expect(surface.keyPressed(.left) && selected.value == Thing("title bar"))
        #expect(surface.keyPressed(.left) && parts.open.value == [Thing("window")])
        #expect(selected.value == Thing("title bar"))
        #expect(surface.keyPressed(.left) && selected.value == Thing("window"))
        #expect(surface.keyPressed(.left) && parts.open.value.isEmpty)
        // At the first level, folded: left has nowhere to go.
        #expect(surface.keyPressed(.left) && selected.value == Thing("window"))
        #expect(names(surface, rows) == ["window", "status"])
    }

    // "Right ... goes to its first child": an open folder with nothing in it has none, and right stays.
    @Test func rightOnAnOpenFolderWithNothingInItStays() throws {
        let roots = ListValue(["empty", "last"])
        let none = ListValue<String>([])
        let selected = Value<String?>("empty")
        let (surface, rows) = try show {
            Tree(
                roots, holds: { _ in true }, children: { _ in none }, open: Value<Set<String>>(["empty", "last"]),
                selected: selected, named: "Folders", row: { Text($0, verbatim: true) })
        }
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.right) && selected.value == "empty")
        surface.keyPressed(.down)
        #expect(surface.keyPressed(.right) && selected.value == "last" && rows.lead == 1)
    }

    // "Option with the arrow does the same for everything below."
    @Test func optionWithTheArrowFoldsAndUnfoldsEverythingBelow() throws {
        let parts = Things()
        let selected = Value<Thing?>(Thing("window"))
        let (surface, rows) = try show(parts, selected: selected)
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(Key.right.holding(.option)))
        #expect(parts.open.value == [Thing("window"), Thing("title bar"), Thing("body")])
        // The two roots, the three parts of the window, and two each in the title bar and the body.
        #expect(names(surface, rows).count == 9 && selected.value == Thing("window"))
        #expect(surface.keyPressed(Key.left.holding(.option)) && parts.open.value.isEmpty)
        #expect(names(surface, rows) == ["window", "status"])
        // On a row that is unfolded already, option with right unfolds what is below it.
        parts.open.value = [Thing("window")]
        surface.keyPressed(Key.right.holding(.option))
        #expect(parts.open.value == [Thing("window"), Thing("title bar"), Thing("body")])
    }

    // CONTROLS, "Tree": "A row that is folded away is no longer selected." Also where several rows fold at
    // once: option with the arrow, and an app that sets what is open.
    @Test func aRowFoldedAwayWithEverythingBelowIsNoLongerSelected() throws {
        let parts = Things()
        parts.open.value = [Thing("window"), Thing("title bar"), Thing("body")]
        let selected = Value<Thing?>(Thing("close"))
        let (surface, rows) = try show(parts, selected: selected)
        #expect(names(surface, rows).count == 9)
        rows.source.folds?.set(0, false, true)
        #expect(names(surface, rows) == ["window", "status"])
        #expect(selected.value == nil)
        parts.open.value = [Thing("window"), Thing("body")]
        selected.value = Thing("stage")
        parts.open.value = []
        #expect(names(surface, rows) == ["window", "status"] && selected.value == nil)
    }

    // A press on the arrow folds and unfolds and selects nothing; a press on the row selects it.
    @Test func aPressOnTheArrowFoldsAndAPressOnTheRowSelects() throws {
        let parts = Things()
        let selected = Value<Thing?>(nil)
        let (surface, rows) = try show(parts, selected: selected)
        let arrow = look.theme[.space4] + look.theme[.sizeIcon] / 2
        press(surface, rows, row: 0, x: arrow)
        #expect(parts.open.value == [Thing("window")] && selected.value == nil)
        press(surface, rows, row: 2, x: 150)
        #expect(selected.value == Thing("title bar") && parts.open.value == [Thing("window")])
        // The arrow of a row of the second level stands one step further in.
        let step = look.theme[.sizeIcon] + look.theme[.space2]
        press(surface, rows, row: 2, x: arrow + step)
        #expect(parts.open.value == [Thing("window"), Thing("title bar")])
        // On a row that holds nothing the same spot is a part of the row.
        press(surface, rows, row: 1, x: arrow + step)
        #expect(selected.value == Thing("icon"))
        press(surface, rows, row: 0, x: arrow)
        #expect(parts.open.value == [Thing("title bar")])
        // "A row that is folded away is no longer selected."
        #expect(selected.value == nil && names(surface, rows) == ["window", "status"])
    }

    // "Spoken: 'title bar, level 2, expanded, 2 of 3'."
    @Test func aRowIsSpokenWithItsLevelItsFoldAndItsPlace() throws {
        let parts = Things()
        parts.open.value = [Thing("window"), Thing("title bar")]
        let (surface, rows) = try show(parts, selected: Value(Thing("title bar")))
        surface.layoutSubtreeIfNeeded()
        let items = rows.items
        let bar = items[2]
        guard case .row(let place, let count, let selected, let name, let kind) = bar.role else {
            Issue.record("spoken as \(bar.role)")
            return
        }
        #expect(place == 2 && count == 7 && selected && name == "Parts")
        #expect(kind == .tree(level: 2, open: true))
        #expect(bar.name == "title bar" && bar.value == "level 2, expanded, 2 of 3")
        #expect(items[5].value == "level 2, collapsed, 3 of 3" && items[3].value == "level 3, 1 of 2")
        #expect(items[6].value == "level 1, 2 of 2")
    }

    // "As a list": the selected thing stays selected when rows come and go above it, and the app's own
    // change of `selected` shows.
    @Test func theSelectionIsHeldAsThings() throws {
        let parts = Things()
        let selected = Value<Thing?>(Thing("status"))
        let (surface, rows) = try show(parts, selected: selected)
        func selectedRows() -> [String] {
            surface.layoutSubtreeIfNeeded()
            return rows.items.filter { item in
                if case .row(_, _, true, _, _) = item.role { true } else { false }
            }.map(\.name)
        }
        #expect(selectedRows() == ["status"])
        parts.open.value = [Thing("window")]
        #expect(selectedRows() == ["status"] && selected.value == Thing("status"))
        selected.value = Thing("body")
        #expect(selectedRows() == ["body"])
        // The children of an unfolded row change: the row that came shows, and the selection stays on its thing.
        parts.inside["window"]?.insert(Thing("menu"), at: 0)
        #expect(names(surface, rows) == ["window", "menu", "icon", "title bar", "body", "status"])
        #expect(selectedRows() == ["body"] && selected.value == Thing("body"))
        parts.roots.insert(Thing("dock"), at: 0)
        #expect(selectedRows() == ["body"] && names(surface, rows).first == "dock")
    }

    // A row put into a level, or taken out of one, is put into the rows that show or taken out of them, as a
    // fold does: the rows are not made anew, so nothing is asked for its children again, and what is unfolded
    // and what is selected stay. A row that is taken out goes with the rows inside it.
    @Test func aLevelThatChangesChangesTheRowsThatShowByRow() throws {
        let parts = Things()
        parts.open.value = [Thing("window"), Thing("title bar")]
        let selected = Value<Thing?>(Thing("status"))
        let (surface, rows) = try show(parts, selected: selected)
        #expect(names(surface, rows) == ["window", "icon", "title bar", "close", "title", "body", "status"])
        let asked = parts.asked
        parts.roots.insert(Thing("tools"), at: 1)
        #expect(names(surface, rows) == ["window", "icon", "title bar", "close", "title", "body", "tools", "status"])
        parts.inside["window"]?.insert(Thing("menu"), at: 1)
        #expect(
            names(surface, rows) == [
                "window", "icon", "menu", "title bar", "close", "title", "body", "tools", "status",
            ])
        parts.inside["title bar"]?.append(Thing("zoom"))
        #expect(names(surface, rows)[3...6] == ["title bar", "close", "title", "zoom"])
        #expect(parts.asked == asked && rows.picked.rows == IndexSet(integer: 9))
        // Each row is counted among the rows beside it as it stands now, whichever is asked first.
        let values = rows.items.map(\.value)
        #expect(values[2] == "level 2, 2 of 4" && values[3] == "level 2, expanded, 3 of 4")
        #expect(values[6] == "level 3, 3 of 3" && values[7] == "level 2, collapsed, 4 of 4")
        #expect(values[8] == "level 1, 2 of 3" && values[0] == "level 1, expanded, 1 of 3")
        // Taken out: the unfolded title bar goes with its three rows, then the window with all of its own.
        parts.inside["window"]?.remove(at: 2)
        #expect(names(surface, rows) == ["window", "icon", "menu", "body", "tools", "status"])
        parts.roots.remove(at: 0)
        #expect(names(surface, rows) == ["tools", "status"] && rows.picked.rows == IndexSet(integer: 1))
        #expect(rows.items.map(\.value) == ["level 1, 1 of 2", "level 1, 2 of 2"])
        #expect(parts.asked == asked && selected.value == Thing("status"))
        // A row that comes unfolded brings its rows, and is asked for them then.
        parts.roots.insert(Thing("window"), at: 2)
        #expect(names(surface, rows) == ["tools", "status", "window", "icon", "menu", "body"])
        #expect(parts.asked == asked + ["window"])
    }

    // "As a list": typing jumps where it is turned on, and the rows in view are the only ones.
    @Test func aTreeOfManyRowsHasNodesForThoseInView() throws {
        let many = ListValue((0..<50_000).map { Thing("row \($0)") })
        let inside = ListValue((0..<50_000).map { Thing("inside \($0)") })
        let open = Value<Set<Thing>>([Thing("row 0")])
        let selected = Value<Set<Thing>>([])
        let (surface, rows) = try show {
            Tree(
                many, holds: { $0.name == "row 0" }, children: { _ in inside }, open: open, selected: selected,
                named: "Numbers",
                typeToJump: { $0.name }
            ) { Text($0.name, verbatim: true) }
        }
        let most = Int((200 / pitch).rounded(.up)) + 2 * RowsNode.spare
        #expect(rows.children.count <= most && rows.built <= most)
        #expect(rows.scroll(by: CGSize(width: 0, height: -1e9)))
        #expect(rows.offset == 100_000 * pitch - rows.frame.height && rows.children.count <= most)
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(Key("r")) && selected.value == [Thing("row 0")])
        #expect(surface.keyPressed(.command("a")) && selected.value.count == 100_000)
    }

    // SPEC 10: "Text that does not fit is cut with "…" at the end". A row of a tree is as wide as the tree, and its
    // text has what the level and the arrow leave.
    @Test(arguments: [true, false]) func aTextTooLongForItsRowIsCut(mirrored: Bool) throws {
        let parts = Things()
        parts.roots.set([Thing("window with a name that is much longer than the tree is wide")])
        let (surface, rows) = try show(parts)
        surface.mirrored = mirrored
        surface.layoutIsStale()
        surface.layoutSubtreeIfNeeded()
        func text(_ node: Node) -> TextNode? { node as? TextNode ?? node.children.lazy.compactMap(text).first }
        let shown = try #require(text(rows))
        #expect(rows.frame.contains(shown.frame), "\(shown.frame) in \(rows.frame)")
        #expect(shown.rows.first?.hasPrefix("window with") == true && shown.rows.first?.hasSuffix("…") == true)
    }
}
