import AppKit
import Testing

@testable import Mullion

// CONTROLS, "List", "Names": the name of a thing typed in its own row.

@MainActor @Suite struct RowNames {
    let look: Look
    let names = ListValue(["drums", "voice", "wind", "steps"])
    let selected = Value<Int?>(nil)
    let asks = Value<Int?>(nil, undo: false)
    let opened = Value([Int]())

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private var pitch: Double { look.theme[.sizeRow] }

    /// A field, and the list under it. "wind" shows no name that can be typed.
    private func show(height: Double = 200, opens: Bool = false) throws -> (Surface, RowsNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: height))
        let open: @MainActor (Int) -> Void = { opened.value.append($0) }
        let list = List(names, selected: selected, named: "Folders", onOpen: opens ? open : nil) { name in
            if name == "wind" { Text(name) } else { RowName(name) }
            Text("12", rank: .muted)
        }
        .takesNames(asks: asks) { row, name in names.replace(at: row, with: name) }
        let root = Column {
            TextField("Search", text: Value(""))
            list
            Button("after") {}
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(find(root)))
    }

    private func type(_ text: String, in surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// A click on a row this far from its start.
    private func click(_ surface: Surface, _ rows: RowsNode, row place: Int, at x: Double = 20, clicks: Int = 1) {
        let point = CGPoint(x: rows.frame.minX + x, y: rows.frame.minY + (Double(place) + 0.5) * pitch - rows.offset)
        surface.pointerDown(at: point, clicks: clicks)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
    }

    // "A new row that is asked for is typed in at once": the row is chosen, in sight, and its whole name is selected.
    @Test func aNewRowHasItsNameTypedAtOnce() throws {
        let (surface, rows) = try show(height: 5 * pitch)
        names.set((0..<30).map { "folder \($0)" })
        names.append("New folder")
        asks.value = 30
        surface.layoutSubtreeIfNeeded()
        #expect(asks.value == nil && selected.value == 30 && surface.focused === rows)
        let editor = try #require(surface.editor)
        #expect(editor.string == "New folder" && editor.selectedRange() == NSRange(location: 0, length: 10))
        #expect(rows.rows[30]?.name?.isTyped == true && rows.rows[30]?.mark?.isEdited == true)
        // The view stands on the name, inside its row, and the count beside it shows still.
        let row = try #require(rows.rows[30])
        let name = try #require(row.name)
        #expect(name.frame.contains(CGPoint(x: editor.line.midX, y: editor.line.midY)))
        #expect(editor.line.minX == name.frame.minX && editor.line.maxX <= row.frame.maxX - 20)
        #expect(editor.accessibilityLabel() == "Name")
        try type("Atmo", in: surface)
        #expect(surface.keyPressed(.return))
        surface.layoutSubtreeIfNeeded()
        #expect(names.rows[30] == "Atmo" && surface.editor == nil && surface.focused === rows)
        #expect(rows.rows[30]?.mark == nil && rows.rows[30]?.name?.isTyped == false)
        // It can ask again, and for a row that is not there nothing happens.
        asks.value = 2000
        surface.layoutSubtreeIfNeeded()
        #expect(asks.value == nil && surface.editor == nil)
        asks.value = 0
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor?.string == "folder 0" && rows.offset == 0)
    }

    @Test func aValueThatAsksBeforeTheListIsThereCounts() throws {
        asks.value = 1
        let (surface, _) = try show()
        #expect(asks.value == nil && surface.editor?.string == "voice" && selected.value == 1)
    }

    // Return takes the name as one step of undo; escape keeps the old one; an empty name is not taken.
    @Test func returnTakesTheNameAndEscapeKeepsTheOldOne() throws {
        let (surface, rows) = try show()
        let history = History(.builtIn)
        surface.history = history
        click(surface, rows, row: 1)
        #expect(surface.editor == nil && selected.value == 1)
        #expect(surface.keyPressed(.return))
        try type("speech", in: surface)
        #expect(surface.keyPressed(.return) && names.rows[1] == "speech")
        #expect(history.undoName == "Rename" && history.undo() && names.rows[1] == "voice" && history.count == 0)
        for (typed, key) in [("other", Key.escape), ("", .return), ("  ", .return), ("voice", .return)] {
            #expect(surface.keyPressed(.return))
            try type(typed, in: surface)
            #expect(surface.keyPressed(key) && surface.editor == nil && surface.focused === rows)
            #expect(names.rows[1] == "voice" && history.count == 0, "\(typed)")
        }
    }

    @Test func tabTakesTheNameAndLeavesTheList() throws {
        let (surface, rows) = try show()
        for (key, isAfter) in [(Key.tab, true), (Key.tab.holding(.shift), false)] {
            click(surface, rows, row: 0)
            #expect(surface.keyPressed(.return))
            try type(isAfter ? "bells" : "gongs", in: surface)
            #expect(surface.keyPressed(key))
            #expect(names.rows[0] == (isAfter ? "bells" : "gongs"))
            #expect(isAfter ? surface.focused is ButtonNode : surface.focused is EntryNode)
        }
    }

    // A click elsewhere takes the name, as leaving a field does; so does a scroll that may take the row out of sight.
    @Test func leavingTheRowTakesTheName() throws {
        let (surface, rows) = try show()
        names.set(["drums", "voice"] + (0..<30).map { "folder \($0)" })
        surface.layoutSubtreeIfNeeded()
        click(surface, rows, row: 0)
        #expect(surface.keyPressed(.return))
        try type("bells", in: surface)
        click(surface, rows, row: 1, at: 200)
        #expect(names.rows[0] == "bells" && surface.editor == nil && selected.value == 1)
        #expect(surface.keyPressed(.return))
        try type("speech", in: surface)
        _ = rows.scroll(by: CGSize(width: 0, height: -pitch), phase: .changed, momentum: false)
        #expect(names.rows[1] == "speech" && surface.editor == nil)
    }

    @Test func aRowThatIsDeletedWhileItsNameIsTypedTakesNothingAlong() throws {
        let (surface, rows) = try show()
        asks.value = 1
        surface.layoutSubtreeIfNeeded()
        // One that comes before it moves it.
        names.insert("first", at: 0)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor?.string == "voice" && rows.rows[2]?.name?.isTyped == true)
        #expect(rows.rows.values.filter { $0.name?.isTyped == true }.count == 1)
        try type("gone", in: surface)
        names.remove(at: 2)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor == nil && names.rows == ["first", "drums", "wind", "steps"])
        #expect(rows.rows.values.allSatisfy { $0.name?.isTyped != true && $0.mark == nil })
    }

    // "A second click on the name of the chosen row begins it too": not the first, which chooses the row or brings the
    // keyboard, not one beside the words, and not one that becomes a drag.
    @Test func aClickOnTheNameOfTheChosenRowTypesIt() throws {
        let (surface, rows) = try show()
        selected.value = 1
        click(surface, rows, row: 1)
        #expect(surface.focused === rows && surface.editor == nil, "that click brought the keyboard")
        click(surface, rows, row: 1, at: 200)
        #expect(surface.editor == nil, "beside the words")
        click(surface, rows, row: 0)
        #expect(surface.editor == nil && selected.value == 0, "that click chose the row")
        surface.pressBroughtWindow = true
        click(surface, rows, row: 0)
        #expect(surface.editor == nil, "that click brought the window to the front")
        surface.pressBroughtWindow = false
        surface.held = .command
        click(surface, rows, row: 0)
        #expect(surface.editor == nil, "a key was held")
        surface.held = []
        selected.value = 0
        click(surface, rows, row: 0)
        #expect(surface.editor?.string == "drums")
        #expect(surface.keyPressed(.escape))
        // In a list that opens nothing a double click types too.
        click(surface, rows, row: 1)
        click(surface, rows, row: 1, clicks: 2)
        #expect(surface.editor?.string == "voice")
    }

    // Where a double click opens the row, the click on its name waits for the second one.
    @Test func aDoubleClickOpensAndReturnTypes() throws {
        let (surface, rows) = try show(opens: true)
        click(surface, rows, row: 1)
        click(surface, rows, row: 1)
        #expect(surface.editor == nil && rows.names?.waits != nil)
        click(surface, rows, row: 1, clicks: 2)
        #expect(opened.value == [1] && rows.names?.waits == nil && surface.editor == nil)
        #expect(surface.keyPressed(.return) && surface.editor?.string == "voice" && opened.value == [1])
        #expect(
            surface.keyPressed(.escape) && surface.keyPressed(Key.down.holding(.command)) && opened.value == [1, 1])
        // A row without such a name is opened by return, as in every list.
        click(surface, rows, row: 2)
        #expect(surface.keyPressed(.return) && surface.editor == nil && opened.value == [1, 1, 2])
        // Alone, the click types once it can be no double click.
        click(surface, rows, row: 1)
        click(surface, rows, row: 1)
        surface.beats.fireAll()
        #expect(surface.editor?.string == "voice")
    }

    @Test func aScreenReaderIsOfferedToRenameAndHearsTheRowWhileItIsTyped() throws {
        let (surface, rows) = try show()
        let before = rows.items.map(\.name)
        #expect(before == ["drums, 12", "voice, 12", "wind, 12", "steps, 12"])
        #expect(rows.items.map { $0.actions.map(\.name) } == [["Rename"], ["Rename"], [], ["Rename"]])
        rows.items[1].actions[0].run()
        #expect(surface.editor?.string == "voice" && selected.value == 1)
        #expect(rows.items.map(\.name) == before)
        #expect(surface.accessibilityChildren()?.contains { ($0 as AnyObject) === surface.editor } == true)
    }

    // The same in a tree, with the things in place of the places.
    @Test func aFolderInATreeHasItsNameTyped() throws {
        let inside = ["sounds": ListValue(["wind", "steps"])]
        let (roots, open) = (ListValue(["clips", "sounds"]), Value<Set<String>>(["sounds"]))
        let (chosen, asks) = (Value<String?>(nil), Value<String?>(nil, undo: false))
        let took = Value([String]())
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        let tree = Tree(
            roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? ListValue([]) }, open: open,
            selected: chosen,
            named: "Folders"
        ) { RowName($0) }
        .takesNames(asks: asks) { took.value.append("\($0) to \($1)") }
        surface.adopt(Column { tree }.build())
        surface.layoutSubtreeIfNeeded()
        asks.value = "steps"
        surface.layoutSubtreeIfNeeded()
        #expect(asks.value == nil && chosen.value == "steps" && surface.editor?.string == "steps")
        try type("feet", in: surface)
        #expect(surface.keyPressed(.return) && took.value == ["steps to feet"])
        // Left still folds.
        #expect(surface.keyPressed(.left) && surface.keyPressed(.left) && open.value.isEmpty)
    }

    // A name that is cut is whole in its tooltip, and where nobody types it is a text like every other.
    @Test func aNameIsATextWhereNobodyTypesIt() throws {
        let surface = Surface(look: look, size: CGSize(width: 90, height: 100))
        let long = "a folder with a long name"
        surface.adopt(Column { List(ListValue([long]), selected: selected, named: "Folders") { RowName($0) } }.build())
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowNameNode? { node as? RowNameNode ?? node.children.lazy.compactMap(find).first }
        let name = try #require(surface.root.flatMap(find))
        #expect(name.told(at: nil)?.line == long && name.rows.first?.hasSuffix("…") == true)
        surface.pointerDown(at: CGPoint(x: name.frame.minX + 4, y: name.frame.midY))
        surface.pointerUp(at: CGPoint(x: name.frame.minX + 4, y: name.frame.midY))
        #expect(surface.keyPressed(.return) == false && surface.editor == nil)
    }
}
