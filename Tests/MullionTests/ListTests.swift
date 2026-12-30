import AppKit
import Testing
import os

@testable import Mullion

// CONTROLS, "Collections" and "List".

@MainActor @Suite struct Lists {
    let look: Look
    static let kinds = ["title", "label", "caption", "note"]

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private var pitch: Double { look.theme[.sizeRow] }

    private func show(height: Double = 200, @Parts _ parts: () -> [any Part]) throws -> (Surface, RowsNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: height))
        let root = Column(parts).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(find(root)))
    }

    private func click(_ surface: Surface, _ rows: RowsNode, row place: Int, _ held: Key.Held = [], clicks: Int = 1) {
        let point = CGPoint(x: rows.frame.minX + 20, y: rows.frame.minY + (Double(place) + 0.5) * pitch - rows.offset)
        surface.held = held
        surface.pointerDown(at: point, clicks: clicks)
        surface.pointerUp(at: point)
        surface.held = []
    }

    private func pixel(_ surface: Surface, _ rows: RowsNode, row place: Int) throws -> [UInt8] {
        surface.layoutSubtreeIfNeeded()
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        // Near the end of the row, where no text of these short rows is.
        let y = rows.frame.minY + (Double(place) + 0.5) * pitch - rows.offset
        return picture.pixel(Int((rows.frame.maxX - 6) * 2), Int(y * 2))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func rowNodes(_ rows: RowsNode) -> [RowNode] { rows.children.compactMap { $0 as? RowNode } }

    // A row the app selects, as the newest line of a log, is brought into view, as one the arrow keys select is.
    @Test func aRowSelectedByTheAppIsBroughtIntoView() throws {
        let lines = ListValue((0..<5).map { "line \($0)" })
        let selected = Value<Int?>(nil)
        let (surface, rows) = try show(height: 5 * pitch) {
            List(lines, selected: selected, named: "Lines") { Text($0) }
        }
        lines.set((0..<50).map { "line \($0)" })
        selected.value = 49
        surface.layoutSubtreeIfNeeded()
        #expect(rows.offset == 50 * pitch - rows.frame.height)
        selected.value = 0
        surface.layoutSubtreeIfNeeded()
        #expect(rows.offset == 0)
        // A selection that is gone leaves the rows where they are.
        selected.value = 30
        surface.layoutSubtreeIfNeeded()
        let there = rows.offset
        selected.value = nil
        surface.layoutSubtreeIfNeeded()
        #expect(rows.offset == there && there > 0)
    }

    // CONTROLS, "List": a selected row is "filled with `color.solid` and bold", and SPEC 10: "Text that does not fit is
    // cut" with its mark, never by an edge. In a face whose bold letters are wider, a row that is selected shows its
    // whole text where the list has the room, and nothing in the row moves.
    @Test(arguments: ["Leek and potato soup", String(repeating: "Leek and potato soup ", count: 6)])
    func aSelectedRowHasTheRoomItsBoldTextNeeds(text: String) throws {
        let file = #"{ "format": 1, "name": "paper", "parent": "light", "base": { "font.mono": "Georgia" } }"#
        let paper = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        paper.choose(.pinned("paper"))
        let surface = Surface(look: paper, size: CGSize(width: 300, height: 200))
        let selected = Value<Int?>(nil)
        let root = Column {
            List(ListValue([text]), selected: selected, named: "Soups") {
                Text($0)
                Text("4")
            }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func texts(_ node: Node) -> [TextNode] { (node as? TextNode).map { [$0] } ?? node.children.flatMap(texts) }
        let before = texts(root).map(\.frame)
        selected.value = 0
        surface.layoutSubtreeIfNeeded()
        let row = try #require(texts(root).first)
        let shown = try #require(row.rows.first)
        let bold = paper.fonts.width(
            of: shown, family: paper.theme[.fontMono], size: paper.theme[.textBody], bold: true)
        #expect(bold <= row.frame.width, "\(shown)")
        #expect(texts(root).map(\.frame) == before)
    }

    // Every file reader treats its input as hostile. A theme file may give a row any height above nought. A row is
    // never under one point tall, so a list of 100,000 rows makes the rows its room has points for at most, and a
    // number no `Int` holds is never asked for.
    @Test(arguments: ["1e-300", "0.001"]) func aThemeWithAlmostNoRowHeightBreaksNoList(height: String) throws {
        let file = #"{ "format": 1, "name": "flat", "parent": "dark", "base": { "size.row": \#(height) } }"#
        let flat = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        flat.choose(.pinned("flat"))
        let surface = Surface(look: flat, size: CGSize(width: 300, height: 200))
        let numbers = ListValue(Array(0..<100_000))
        let root = Column {
            List(numbers, selected: Value<Int?>(nil), named: "Numbers") { Text("\($0)", verbatim: true) }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
        let rows = try #require(find(root))
        #expect(rowNodes(rows).count <= 200 + 2 * 8, "rows made: \(rowNodes(rows).count)")
        surface.pointerDown(at: CGPoint(x: 20, y: 100))
        surface.pointerUp(at: CGPoint(x: 20, y: 100))
        surface.layoutSubtreeIfNeeded()
        #expect(rowNodes(rows).count <= 200 + 2 * 8)
    }

    // "Only the rows in view exist", also where the list stands in a scrolled area and is as tall as all its
    // rows: the view is what the area shows of it.
    @Test func onlyTheRowsInViewHaveNodesInAScrolledAreaToo() throws {
        let numbers = ListValue(Array(0..<10_000))
        let (surface, rows) = try show {
            Scroll {
                Heading("Numbers")
                List(numbers, selected: Value<Int?>(nil), named: "Numbers") { Text("\($0)", verbatim: true) }
            }
        }
        let most = Int((200 / pitch).rounded(.up)) + 2 * RowsNode.spare
        #expect(rows.frame.height == 10_000 * pitch && rowNodes(rows).count <= most && rows.built <= most)
        func find(_ node: Node) -> ScrollNode? { node as? ScrollNode ?? node.children.lazy.compactMap(find).first }
        let scroll = try #require(surface.root.flatMap(find))
        #expect(scroll.scroll(by: CGSize(width: 0, height: -5_000 * pitch)))
        surface.layoutSubtreeIfNeeded()
        let places = rowNodes(rows).map(\.place)
        // One more where a row is cut at the top and one at the bottom.
        #expect(places.count <= most + 1 && places.contains(5_000))
    }

    // A row the keyboard walks to is brought into view, also where the list stands in a scrolled area and is
    // as tall as all its rows: the area around it moves (focus is always visible). A list that takes the focus there
    // leaves the area where it is.
    @Test func aRowWalkedToInAScrolledAreaIsBroughtIntoView() throws {
        let numbers = ListValue(Array(0..<100))
        let (surface, rows) = try show {
            Scroll {
                Heading("Numbers")
                List(numbers, selected: Value<Int?>(nil), named: "Numbers") { Text("\($0)", verbatim: true) }
            }
        }
        func find(_ node: Node) -> ScrollNode? { node as? ScrollNode ?? node.children.lazy.compactMap(find).first }
        let scroll = try #require(surface.root.flatMap(find))
        func shows(_ place: Int) -> Bool {
            surface.layoutSubtreeIfNeeded()
            let top = rows.frame.minY + Double(place) * pitch - rows.offset
            return top >= scroll.frame.minY && top + pitch <= scroll.frame.maxY
        }
        click(surface, rows, row: 0)
        #expect(rows.offset == 0 && scroll.offset == 0)
        for _ in 0..<20 { #expect(surface.keyPressed(.down)) }
        #expect(rows.picked.rows == [20] && shows(20))
        #expect(surface.keyPressed(.end) && shows(99))
        #expect(surface.keyPressed(.home) && shows(0))
    }

    // The details of a chosen row open under the list and take its room: the row stays in sight, and no more is scrolled
    // than that takes. One that was out of sight is not fetched, and a list that gets higher stays where it is.
    @Test func aListThatGetsLowerKeepsItsChosenRowInSight() throws {
        let numbers = ListValue(Array(0..<40))
        let selected = Value<Int?>(nil)
        let (surface, rows) = try show(height: 10 * pitch) {
            List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        func height(_ count: Double) {
            surface.setFrameSize(CGSize(width: 300, height: count * pitch))
            surface.layoutSubtreeIfNeeded()
        }
        click(surface, rows, row: 8)
        height(5)
        #expect(rows.offset == 4 * pitch, "row 8 is the last of five: \(rows.offset / pitch)")
        height(10)
        #expect(rows.offset == 4 * pitch)
        height(6)
        #expect(rows.offset == 4 * pitch, "it is in sight without a scroll")
        height(0.5)
        #expect(rows.offset == 8 * pitch, "its top, where not all of it has room")
        height(10)
        _ = rows.scroll(by: CGSize(width: 0, height: -15 * pitch))
        surface.layoutSubtreeIfNeeded()
        let away = rows.offset
        #expect(away > 9 * pitch)
        height(5)
        #expect(rows.offset == away, "a row that was scrolled away stays away")
    }

    // "Click selects": the row under the pointer, also in a list that was scrolled away from its selected row and gets
    // the keyboard by this click. Nothing scrolls before the row is known.
    @Test(arguments: ["alone", "in a scrolled area"]) func aClickInAScrolledListSelectsTheRowUnderIt(_ place: String)
        throws
    {
        let numbers = ListValue(Array(0..<19))
        let selected = Value<Int?>(2)
        let list = List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) }
        let (surface, rows) = try show(height: 4 * pitch) {
            if place == "alone" { list } else { Scroll { list } }
        }
        func find(_ node: Node) -> ScrollNode? { node as? ScrollNode ?? node.children.lazy.compactMap(find).first }
        let area = surface.root.flatMap(find)
        let down = CGSize(width: 0, height: -7 * pitch)
        #expect(area?.scroll(by: down) ?? rows.scroll(by: down))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused == nil)
        let offset = (rows.offset, area?.offset)
        let point = CGPoint(x: 20, y: 2.5 * pitch)
        surface.pointerDown(at: point)
        #expect(selected.value == 9)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
        #expect(selected.value == 9 && rows.offset == offset.0 && area?.offset == offset.1)
        // The keyboard goes on from there, and tab still brings the selected row into view.
        #expect(surface.keyPressed(.down) && selected.value == 10)
        surface.focus(nil)
        #expect(area?.scroll(by: CGSize(width: 0, height: 1e9)) ?? rows.scroll(by: CGSize(width: 0, height: 1e9)))
        surface.layoutSubtreeIfNeeded()
        surface.focus(rows)
        surface.layoutSubtreeIfNeeded()
        let top = rows.frame.minY + 10 * pitch - rows.offset
        #expect(area == nil || (top >= 0 && top + pitch <= 4 * pitch))
    }

    // "Only the rows in view exist. 100,000 rows cost what 100 cost."
    // CONTROLS, "Collections": "Its focus ring goes round the rows." A collection fills its column (SPEC 5); the room
    // under its last row is no part of the ring.
    @Test(arguments: ["list", "tree", "table"]) func theRingGoesRoundTheRowsNotTheRoomUnderThem(kind: String) throws {
        let names = ListValue(Self.kinds)
        let (surface, rows) = try show {
            // With room around it for the ring.
            Column {
                switch kind {
                case "list": List(names, selected: Value<Int?>(nil), named: "Names") { Text($0, verbatim: true) }
                case "tree":
                    Tree(
                        names, holds: { _ in false }, children: { _ in ListValue<String>([]) }, open: Value([]),
                        selected: Value<String?>(nil), named: "Parts", row: { Text($0, verbatim: true) })
                default:
                    Table(
                        names, columns: [TableColumn("Name") { Text($0, verbatim: true) }], selected: Value<Int?>(nil),
                        named: "Names")
                }
            }.padding(.space6)
        }
        surface.focus(rows)
        let tall = Double(Self.kinds.count) * pitch
        #expect(rows.frame.height > tall + pitch, "the \(kind) does not fill its column")
        #expect(rows.ringBox == CGRect(x: 0, y: 0, width: rows.frame.width, height: tall))
        // More rows than room: the ring goes round the room, which the rows fill.
        names.set(Array(repeating: "row", count: 100))
        surface.layoutSubtreeIfNeeded()
        #expect(rows.ringBox == CGRect(origin: .zero, size: rows.frame.size))
    }

    @Test func onlyTheRowsInViewHaveNodes() throws {
        let numbers = ListValue(Array(0..<100_000))
        let (_, rows) = try show {
            List(numbers, selected: Value<Int?>(nil), named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        let most = Int((200 / pitch).rounded(.up)) + 2 * RowsNode.spare
        #expect(rowNodes(rows).count <= most && rows.built <= most)
        #expect(rows.scroll(by: CGSize(width: 0, height: -50_000 * pitch)))
        #expect(rowNodes(rows).count <= most)
        let first = try #require(rowNodes(rows).first)
        #expect(first.place == 50_000 - RowsNode.spare)
        // A scroll by one row builds one row and lets one go.
        let before = rows.built
        #expect(rows.scroll(by: CGSize(width: 0, height: -pitch)))
        #expect(rows.built == before + 1 && rowNodes(rows).count <= most)
        // No further than the last row.
        #expect(rows.scroll(by: CGSize(width: 0, height: -1e9)))
        #expect(rows.offset == 100_000 * pitch - rows.frame.height)
        #expect(!rows.scroll(by: CGSize(width: 0, height: -10)))
    }

    // SPEC 15: "Scrolling reuses them", and "every cache … gives memory back when the system reports pressure:
    // … row parts".
    @Test func scrollingReusesTheRowsThatLeftAndPressureGivesThemBack() throws {
        let numbers = ListValue(Array(0..<10_000))
        let (surface, rows) = try show {
            List(numbers, selected: Value<Int?>(nil), named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        #expect(rows.scroll(by: CGSize(width: 0, height: -100 * pitch)))
        let made = rows.made
        #expect(rows.scroll(by: CGSize(width: 0, height: -pitch)))
        #expect(rows.scroll(by: CGSize(width: 0, height: -200)))
        #expect(rows.made == made, "a row that came into view was made new")
        let shown = rowNodes(rows).map { ($0.place, ($0.children.first?.children.first as? TextNode)?.written) }
        #expect(shown.allSatisfy { $0.1 == "\($0.0)" }, "\(shown)")
        // At the end no row stands below the last: those wait, and are given back.
        #expect(rows.scroll(by: CGSize(width: 0, height: -1e9)))
        #expect(rows.spareCount == RowsNode.spare && rows.made == made, "\(rows.spareCount) \(rows.made - made)")
        look.giveBack()
        #expect(rows.spareCount == 0)
        #expect(rows.scroll(by: CGSize(width: 0, height: 200)))
        #expect(rows.made == made + RowsNode.spare)
        _ = surface
    }

    // "Rows are `size.row` tall unless the app gives another height. All rows of one collection have one height."
    @Test func rowsAreAsTallAsTheTokenSays() throws {
        let kinds = ListValue(Self.kinds)
        let (_, rows) = try show {
            List(kinds, selected: Value<Int?>(nil), named: "Kinds") { Text($0, verbatim: true) }
        }
        #expect(rowNodes(rows).map { Double($0.frame.height) } == Array(repeating: pitch, count: 4))
        #expect(rowNodes(rows).map { Double($0.frame.minY) } == (0..<4).map { rows.frame.minY + Double($0) * pitch })
        let (_, tall) = try show {
            List(kinds, selected: Value<Int?>(nil), named: "Kinds", rowHeight: .sizeTarget) { Text($0, verbatim: true) }
        }
        #expect(rowNodes(tall).map { Double($0.frame.height) } == Array(repeating: look.theme[.sizeTarget], count: 4))
    }

    // "Click selects. Command-click adds or removes one. Shift-click selects the range."
    @Test func theClicksSelect() throws {
        let numbers = ListValue(Array(0..<8))
        let selected = Value(IndexSet())
        let (surface, rows) = try show {
            List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        click(surface, rows, row: 1)
        #expect(selected.value == [1] && surface.focused === rows)
        click(surface, rows, row: 3, .command)
        #expect(selected.value == [1, 3])
        click(surface, rows, row: 1, .command)
        #expect(selected.value == [3])
        click(surface, rows, row: 6, .shift)
        #expect(selected.value == [3, 4, 5, 6])
        click(surface, rows, row: 0, .shift)
        #expect(selected.value == [0, 1, 2, 3])
        click(surface, rows, row: 5)
        #expect(selected.value == [5])
    }

    // "`selected` is a value: none, one, or many." With one at most, the held keys select as a plain click.
    @Test func aListOfOneSelectionKeepsOne() throws {
        let numbers = ListValue(Array(0..<8))
        let selected = Value<Int?>(nil)
        let (surface, rows) = try show {
            List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        click(surface, rows, row: 1)
        click(surface, rows, row: 3, .command)
        #expect(selected.value == 3)
        click(surface, rows, row: 6, .shift)
        #expect(selected.value == 6)
        surface.keyPressed(Key.up.holding(.shift))
        #expect(selected.value == 5)
        #expect(!surface.keyPressed(.command("a")) && selected.value == 5)
        // The app selects: the list shows it.
        selected.value = 2
        #expect(try pixel(surface, rows, row: 2) == bytes(.solid))
    }

    // "Arrow keys move; with shift they extend. Command-A selects all."
    @Test func theKeysMoveExtendAndSelectAll() throws {
        let numbers = ListValue(Array(0..<40))
        let selected = Value(IndexSet())
        let (surface, rows) = try show {
            List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        surface.keyPressed(.tab)
        #expect(surface.focused === rows)
        #expect(surface.keyPressed(.down) && selected.value == [0])
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        #expect(selected.value == [2])
        surface.keyPressed(Key.down.holding(.shift))
        surface.keyPressed(Key.down.holding(.shift))
        #expect(selected.value == [2, 3, 4])
        surface.keyPressed(Key.up.holding(.shift))
        #expect(selected.value == [2, 3])
        surface.keyPressed(.up)
        #expect(selected.value == [2])
        #expect(surface.keyPressed(.command("a")) && selected.value == IndexSet(integersIn: 0..<40))
        // The keyboard's row is never out of view.
        surface.keyPressed(.end)
        #expect(selected.value == [39] && rows.offset == 40 * pitch - rows.frame.height)
        surface.keyPressed(.home)
        #expect(selected.value == [0] && rows.offset == 0)
        surface.keyPressed(.up)
        #expect(selected.value == [0])
    }

    // SPEC 13: a screen reader follows the keyboard. SPEC 23, `tree`: "its states (`focused`, `selected`, … `off`".
    // A list that has the keyboard with no row selected is the element told as focused, and a row is
    // once the keyboard is on it.
    @Test func aListWithTheKeyboardAndNoSelectedRowIsToldAsFocused() throws {
        let kinds = ListValue(Self.kinds)
        let selected = Value<Int?>(nil)
        let (surface, _) = try show { List(kinds, selected: selected, named: "Kinds") { Text($0, verbatim: true) } }
        surface.keyPressed(.tab)
        let list = try #require(surface.accessibilityChildren()?.first as? NSAccessibilityElement)
        #expect(list.accessibilityRole() == .list && list.isAccessibilityFocused())
        #expect(surface.spokenFocus === list)
        surface.keyPressed(.down)
        // A reader reads the window again after a change.
        #expect(surface.accessibilityChildren()?.first as? NSAccessibilityElement === list)
        let rows = try #require(list.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(rows[0].isAccessibilityFocused() && !list.isAccessibilityFocused() && surface.spokenFocus === rows[0])
    }

    // "Filled with `color.solid` and bold while the collection has focus; `color.tint` with accent text while
    // it does not."
    @Test func aSelectedRowIsFilledWithFocusAndTintedWithout() throws {
        let kinds = ListValue(Self.kinds)
        let selected = Value<Int?>(1)
        let (surface, rows) = try show {
            List(kinds, selected: selected, named: "Kinds") { Text($0, verbatim: true) }
            Button("Add") {}
        }
        // The tint is a wash over the ground, so it is told by what it is not.
        let (ground, tinted) = (try pixel(surface, rows, row: 0), try pixel(surface, rows, row: 1))
        #expect(tinted != ground && tinted != bytes(.solid))
        #expect(rowNodes(rows)[1].tone.map { [$0.ink == .accent, $0.bold] } == [true, false])
        surface.keyPressed(.tab)
        #expect(surface.focused === rows)
        #expect(try pixel(surface, rows, row: 1) == bytes(.solid))
        #expect(rowNodes(rows)[1].tone.map { [$0.ink == .onSolid, $0.bold] } == [true, true])
        #expect(try pixel(surface, rows, row: 0) != bytes(.solid) && rowNodes(rows)[0].tone == nil)
        surface.keyPressed(.tab)
        #expect(surface.focused !== rows)
        #expect(try pixel(surface, rows, row: 1) == tinted)
    }

    // "Typing jumps to the first row that starts with what was typed, only where the app turned on
    // `typeToJump`. It is off by default, so letter keys reach the window's commands."
    @Test func typingJumpsOnlyWhereItIsTurnedOn() throws {
        let kinds = ListValue(Self.kinds)
        let selected = Value<Int?>(nil)
        let (surface, _) = try show { List(kinds, selected: selected, named: "Kinds") { Text($0, verbatim: true) } }
        surface.keyPressed(.tab)
        #expect(!surface.keyPressed(Key("c")) && selected.value == nil)

        let jumps = Value<Int?>(nil)
        let (other, _) = try show {
            List(kinds, selected: jumps, named: "Kinds", typeToJump: { $0 }) { Text($0, verbatim: true) }
        }
        other.keyPressed(.tab)
        #expect(other.keyPressed(Key("n")) && jumps.value == 3)
        // "no" goes on with what was typed; a start that no row has leaves the row.
        #expect(other.keyPressed(Key("o")) && jumps.value == 3)
        #expect(other.keyPressed(Key("x")) && jumps.value == 3)
        // After the pause the next letter starts anew.
        other.beats.fireAll()
        #expect(other.keyPressed(Key("L")) && jumps.value == 1)
        // The rows that are there now are the ones that are jumped to: one that came, one with another name
        // and one that starts with a letter outside the plain ones.
        other.beats.fireAll()
        kinds.insert("zebra", at: 0)
        #expect(other.keyPressed(Key("z")) && jumps.value == 0)
        other.beats.fireAll()
        kinds.replace(at: 2, with: "Élan")
        #expect(other.keyPressed(Key("é")) && jumps.value == 2)
        other.beats.fireAll()
        #expect(other.keyPressed(Key("z")) && jumps.value == 0)
    }

    // SPEC 7: "A focused control other than a text entry takes only the keys in its table in `CONTROLS.md`. Every other key
    // goes on to the panel, the window and the app."
    @Test func aListThatJumpsPassesOnTheKeysItHasNoUseFor() throws {
        let kinds = ListValue(Self.kinds)
        let selected = Value<Int?>(nil)
        let (surface, _) = try show {
            List(kinds, selected: selected, named: "Kinds", typeToJump: { $0 }) { Text($0, verbatim: true) }
        }
        let ran = Value<[String]>([])
        let keys: [Key] = [
            Key("5").holding([.option, .shift]), Key("e").holding(.option), .delete, .space, Key("n"),
        ]
        surface.commands = CommandBook {
            keys.enumerated().map { at, key in
                Command("test.k\(at)", name: "k\(at)", key: key) { ran.value.append("k\(at)") }
            }
        }
        surface.keyPressed(.tab)
        for key in keys.dropLast() { #expect(surface.keyPressed(key), "\(key.signs)") }
        #expect(ran.value == ["k0", "k1", "k2", "k3"])
        // A plain letter is the list's own: it jumps, and no command has it.
        #expect(surface.keyPressed(Key("n")) && selected.value == 3 && ran.value.count == 4)
        // Space goes on with a name that is being typed.
        #expect(surface.keyPressed(.space) && ran.value.count == 4)
        // Delete takes the last letter back while a name is being typed, and is the command's again after the pause.
        #expect(surface.keyPressed(.delete) && surface.keyPressed(.delete) && ran.value.count == 4)
        #expect(surface.keyPressed(.delete) && ran.value.count == 5)
    }

    // A press has 4 ms of the main thread. A list too long to be looked through in the time a press takes for it is
    // looked through beat by beat, and the row is jumped to when it is found.
    @Test func aListTooLongForOnePressIsLookedThroughBeatByBeat() throws {
        let names = ListValue((0..<1000).map { $0 == 999 ? "zebra" : "row \($0)" })
        let selected = Value<Int?>(nil)
        let (surface, rows) = try show {
            List(names, selected: selected, named: "Names", typeToJump: { $0 }) { Text($0, verbatim: true) }
        }
        surface.keyPressed(.tab)
        // No time at all: the clock is read once in 256 rows, so that many are looked at each time.
        rows.seekTime = 0
        func beats() -> Int {
            var count = 0
            while let beat = rows.seeks {
                surface.beats.fireNow(beat)
                count += 1
            }
            return count
        }
        #expect(surface.keyPressed(Key("z")) && selected.value == nil)
        // The rest before the next piece is shorter than a frame: a key has 0.05 s to its result.
        #expect(rows.seeks?.seconds == RowsNode.seekRest / 1000 && RowsNode.seekRest < Beats.shortest)
        #expect(beats() == 3 && selected.value == 999)

        // Rows that change on the way are looked through from the first again.
        let forgets = try #require(rows.forgets)
        surface.beats.fireNow(forgets)
        #expect(surface.keyPressed(Key("z")) && rows.seeks != nil)
        names.insert("zoo", at: 600)
        #expect(beats() == 3 && selected.value == 600)

        // What was typed is forgotten after the pause, and then nothing is looked for.
        #expect(surface.keyPressed(Key("q")) && rows.seeks != nil)
        let pause = try #require(rows.forgets)
        surface.beats.fireNow(pause)
        #expect(rows.seeks == nil && rows.typed.isEmpty && selected.value == 600)
    }

    // No background work runs without a reason the user could name. A list that left the window looks no further for
    // what was typed, and selects nothing.
    @Test func aListThatLeftTheWindowLooksNoFurther() throws {
        let names = ListValue((0..<1000).map { $0 == 300 ? "zebra" : "row \($0)" })
        let selected = Value<Int?>(nil)
        let (surface, rows) = try show {
            List(names, selected: selected, named: "Names", typeToJump: { $0 }) { Text($0, verbatim: true) }
        }
        surface.keyPressed(.tab)
        rows.seekTime = 0
        #expect(surface.keyPressed(Key("z")) && selected.value == nil)
        let beat = try #require(rows.seeks)
        surface.adopt(Column {}.build())
        surface.beats.fireNow(beat)
        #expect(selected.value == nil && rows.seeks == nil)
    }

    // "Empty: an empty state (see Messages), never a blank box." Messages, "Empty state": "a dashed outline,
    // one bold line that says what is missing, one line that says what to do, and the button that does it."
    @Test func anEmptyListShowsItsEmptyState() throws {
        let tasks = ListValue<String>([])
        func texts(_ node: Node) -> [TextNode] {
            ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(texts)
        }
        func states(_ node: Node) -> [EmptyStateNode] {
            ((node as? EmptyStateNode).map { [$0] } ?? []) + node.children.flatMap(states)
        }
        let (surface, rows) = try show {
            List(tasks, selected: Value<Int?>(nil), named: "Tasks") {
                Text($0, verbatim: true)
            } empty: {
                EmptyState("No tasks yet", "Add one below.") { Button("Add a task") { tasks.append("write the spec") } }
            }
        }
        #expect(texts(rows).map(\.written) == ["No tasks yet", "Add one below."] && !rows.takesFocus)
        #expect(texts(rows).map(\.bold) == [true, false])
        // One outline, around the whole list.
        #expect(states(rows).map(\.frame.size) == [rows.frame.size])
        tasks.append("write the spec")
        surface.layoutSubtreeIfNeeded()
        #expect(texts(rows).map(\.written) == ["write the spec"] && rows.takesFocus && states(rows).isEmpty)
        tasks.remove(at: 0)
        surface.layoutSubtreeIfNeeded()
        #expect(texts(rows).map(\.written) == ["No tasks yet", "Add one below."])
        // With no empty state from the app the list has its own: the outline and the bold line.
        let (_, plain) = try show {
            List(tasks, selected: Value<Int?>(nil), named: "Tasks") { Text($0, verbatim: true) }
        }
        #expect(texts(plain).map(\.written) == [Words.noRows] && texts(plain).map(\.bold) == [true])
        #expect(states(plain).map(\.frame.size) == [plain.frame.size])
        // Loose parts from the app stand in the outline too.
        let (_, loose) = try show {
            List(tasks, selected: Value<Int?>(nil), named: "Tasks") {
                Text($0, verbatim: true)
            } empty: {
                Text("No tasks yet. Add one below.", verbatim: true)
            }
        }
        #expect(states(loose).count == 1 && texts(loose).map(\.written) == ["No tasks yet. Add one below."])
    }

    // "`onOpen` (return or double-click)."
    @Test func returnAndADoubleClickOpen() throws {
        let kinds = ListValue(Self.kinds)
        let selected = Value<Int?>(nil)
        var opened: [Int] = []
        let (surface, rows) = try show {
            List(kinds, selected: selected, named: "Kinds", onOpen: { opened.append($0) }) { Text($0, verbatim: true) }
        }
        click(surface, rows, row: 2)
        #expect(opened.isEmpty)
        click(surface, rows, row: 2, clicks: 2)
        #expect(opened == [2] && selected.value == 2)
        surface.keyPressed(.up)
        #expect(surface.keyPressed(.return) && opened == [2, 1])
    }

    // "Spoken: 'kinds, list, 4 items', then 'label, 3, 2 of 4, selected'."
    @Test func aListAndItsRowsAreSpoken() throws {
        let kinds = ListValue(Self.kinds)
        let selected = Value<Int?>(1)
        let (_, rows) = try show {
            List(kinds, selected: selected, named: "Kinds") { kind in
                Text(kind, verbatim: true)
                Text("\(kind.count - 2)", verbatim: true)
            }
        }
        let items = rows.items
        #expect(items.count == 4)
        let second = items[1]
        guard case .row(let place, let count, let isSelected, let name, .list) = second.role else {
            Issue.record("spoken as \(second.role)")
            return
        }
        #expect(place == 1 && count == 4 && isSelected && name == "Kinds")
        #expect(second.name == "label, 3" && second.value == "2 of 4")
        #expect(Words.items(4) == "4 items" && Words.items(1) == "1 item")
        guard case .row(_, _, let other, _, _) = items[0].role else { return }
        #expect(!other)
    }

    // SPEC 16: "A mistake in app code … stops a debug build with a message that names the mistake and the
    // line. In a release build it is reported to the app". A place before the first row is no row: the
    // mistake is said, once for the value, and nothing is selected.
    @Test func aSelectedPlaceBeforeTheFirstRowSelectsNothing() throws {
        let heard = OSAllocatedUnfairLock(initialState: [String]())
        let hear: @Sendable (String) -> Void = { text in heard.withLock { $0.append(text) } }
        try Mistake.$heard.withValue(hear) {
            let selected = Value<Int?>(-1)
            let (surface, rows) = try show {
                List(ListValue(["a", "b"]), selected: selected, named: "Letters") { Text($0, verbatim: true) }
            }
            surface.layoutSubtreeIfNeeded()
            surface.drawNow()
            #expect(rowNodes(rows).count == 2 && rows.picked.rows.isEmpty)
            selected.value = 1
            #expect(rows.picked.rows == IndexSet(integer: 1))
        }
        #expect(heard.withLock { $0 } == [Words.placeBeforeFirst(-1)])
    }

    // "Typing jumps to the first row that starts with what was typed", whatever the case of the letters.
    // Plain letters are compared without the system; the answer is the system's for every text.
    @Test func aTextStartsWithWhatWasTypedAsTheSystemSaysItDoes() {
        let texts = [
            "Window", "window", "WIN", "w", "", "élan", "Élan", "e\u{301}lan", "eclair", "straße", "STRASSE",
            "İstanbul", "istanbul", "12", "1",
        ]
        let typed = [
            "w", "W", "win", "wind", "é", "É", "e", "el", "str", "stras", "i", "İ", "1", "12", "x", "wi\u{308}",
        ]
        for text in texts {
            for start in typed {
                let system = text.range(of: start, options: [.caseInsensitive, .anchored]) != nil
                #expect(RowsNode.starts(text, with: start) == system, "\(text) starts with \(start)")
            }
        }
    }

    // The first eight bytes a row is told apart by, taken at once, are the ones read byte by byte: capitals
    // small, nought after the end, every byte from the first one outside ASCII on set whole. A text the
    // system holds in its own form is read byte by byte.
    @Test func theFirstLettersOfARowAreTheOnesReadByteByByte() {
        func byByte(_ text: String) -> (kept: UInt64, plain: UInt64) {
            var (kept, plain, shift): (UInt64, UInt64, UInt64) = (0, 0, 0)
            for byte in text.utf8.prefix(8) {
                guard byte < 0x80 else { return (kept | (~0 << shift), plain) }
                kept |= UInt64((65...90).contains(byte) ? byte + 32 : byte) << shift
                plain |= 0xFF << shift
                shift += 8
            }
            return (kept, plain)
        }
        let foreign = ["Big Ünïcode Row", "ABCDEFGHIJ", "ab"].map {
            NSString(characters: Array($0.utf16), length: $0.utf16.count) as String
        }
        #expect(foreign.contains { $0.utf8.withContiguousStorageIfAvailable { _ in } == nil }, "none in its own form")
        let texts = ["", "a", "Row 12", "ABCDEFGHIJ", "@AZ[`az{", "\u{7F}~ \0Q", "Élan", "abé", "e\u{301}", "abcdefgé"]
        for text in texts + foreign {
            #expect(RowsNode.letters(text) == byByte(text), "\(text)")
        }
    }

    // What is selected stays on the things it was on when rows are put in or taken out.
    @Test func theSelectionFollowsItsThings() throws {
        let numbers = ListValue(Array(0..<8))
        let selected = Value<IndexSet>([2, 5])
        let (_, _) = try show { List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) } }
        numbers.insert(100, at: 0)
        #expect(selected.value == [3, 6])
        numbers.insert(101, at: 5)
        #expect(selected.value == [3, 7])
        numbers.remove(at: 3)
        #expect(selected.value == [6])
        numbers.remove(at: 9)
        #expect(selected.value == [6])
        numbers.set([1, 2])
        #expect(selected.value == [])
    }

    // SPEC 6: "A list part with 100,000 rows that gets one new row draws one row."
    @Test func aNewRowBuildsOneRow() throws {
        let numbers = ListValue(Array(0..<100_000))
        let (surface, rows) = try show {
            List(numbers, selected: Value<Int?>(nil), named: "Numbers") { Text("\($0)", verbatim: true) }
        }
        #expect(rows.scroll(by: CGSize(width: 0, height: -50_000 * pitch)))
        surface.layoutSubtreeIfNeeded()
        let (before, layouts) = (rows.built, surface.counts.layouts)
        numbers.insert(-1, at: 50_003)
        surface.layoutSubtreeIfNeeded()
        #expect(rows.built == before + 1)
        let first = 50_000 - RowsNode.spare
        #expect(rowNodes(rows).map(\.place) == Array(first..<first + rowNodes(rows).count))
        // Out of view: at most the one row that moved into view at its edge.
        numbers.insert(-2, at: 10)
        numbers.remove(at: 99_000)
        surface.layoutSubtreeIfNeeded()
        #expect(rows.built <= before + 2)
        // The list fills its room, so none of this laid the window out again.
        #expect(surface.counts.layouts == layouts)
    }

    // SPEC 10: "Text that does not fit is cut with "…" at the end … The full text is in the tooltip and is what the
    // screen reader speaks." A row is as wide as its list, whatever its text asks for; read from the right it is cut
    // at its end too, and its start shows. What stands beside the text keeps its place.
    @Test(arguments: [true, false], ["alone", "in a row", "in a column"])
    func aTextTooLongForItsRowIsCutAndWholeInItsTooltip(mirrored: Bool, kind: String) throws {
        let long = "a task whose name is much longer than the list is wide, so that its end has no room"
        let (surface, rows) = try show {
            List(ListValue([long, "short"]), selected: Value<Int?>(nil), named: "Tasks") { task in
                switch kind {
                case "in a row":
                    Row {
                        Text(task)
                        Spacer()
                        Text("3")
                    }
                case "in a column":
                    Column(gap: .space0) {
                        Text(task)
                        Text("3")
                    }
                default: Text(task)
                }
            }
        }
        surface.mirrored = mirrored
        surface.layoutIsStale()
        surface.layoutSubtreeIfNeeded()
        func texts(_ node: Node) -> [TextNode] {
            ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(texts)
        }
        let room = rows.frame.insetBy(dx: look.theme[RowNode.inset], dy: 0)
        for text in rowNodes(rows).flatMap(texts) {
            #expect(text.frame.minX >= room.minX && text.frame.maxX <= room.maxX, "\(text.frame) in \(room)")
        }
        let text = try #require(rowNodes(rows).first.map(texts)?.first)
        let shown = try #require(text.rows.first)
        #expect(shown.hasSuffix("…") && long.hasPrefix(shown.dropLast()) && shown.count > 20, "\(shown)")
        #expect(rows.items.contains { $0.name.hasPrefix(long) })
        // The short text is whole, and as wide as it is.
        #expect(rowNodes(rows).last.map(texts)?.first?.rows == ["short"])
        surface.pointerMoved(to: CGPoint(x: text.frame.midX, y: text.frame.midY))
        surface.beats.fireAll()
        #expect(surface.tip?.told == Told(name: "", key: nil, line: long, isVerbatim: true))
    }

    // CONTROLS: "A press beside every control lets the focus go." An empty list has no row to press: a press in its
    // empty state, beside the button, is one beside every control, and what was typed is taken.
    @Test func aPressInAnEmptyListLetsTheFocusGo() throws {
        let name = Value("")
        let (surface, rows) = try show {
            TextField("Name", text: name)
            List(ListValue<String>([]), selected: Value<Int?>(nil), named: "Tasks") {
                Text($0)
            } empty: {
                EmptyState("No tasks yet", "Add one below.") { Button("Add a task") {} }
            }
        }
        surface.keyPressed(.tab)
        #expect(surface.focused is EntryNode)
        let spot = CGPoint(x: rows.frame.minX + 12, y: rows.frame.midY)
        #expect(!surface.pointerDown(at: spot))
        surface.pointerUp(at: spot)
        #expect(surface.focused == nil)
    }

    // A collection with its selected row out of sight in a scrolled area: the area stays where the user put it whatever
    // the app changes or selects, unless the keyboard is in the collection.
    @Test(
        arguments: ["another value", "selected again", "rows after", "rows before", "no rows between", "a row gone"],
        ["list", "tree", "table", "sorted table"])
    func aScrolledAreaStaysWhereItIsWhileTheSameRowIsSelected(what: String, _ kind: String) throws {
        func find(_ node: Node) -> ScrollNode? { node as? ScrollNode ?? node.children.lazy.compactMap(find).first }
        for wasClicked in [false, true] {
            let numbers = ListValue(Array(0..<60))
            let selected = Value<Int?>(40)
            let title = Value("a")
            let (surface, rows) = try show {
                Scroll {
                    Text(title.map { $0 })
                    if kind == "list" {
                        List(numbers, selected: selected, named: "Numbers") { Text("\($0)", verbatim: true) }
                    } else if kind == "tree" {
                        Tree(
                            numbers, holds: { _ in false }, children: { _ in ListValue<Int>([]) }, open: Value([]),
                            selected: selected, named: "Numbers", row: { Text("\($0)", verbatim: true) })
                    } else {
                        Table(
                            numbers,
                            columns: [TableColumn("Name", sorts: { $0 < $1 }) { Text("\($0)", verbatim: true) }],
                            selected: selected, sortedBy: Value(kind == "table" ? nil : TableSort("Name")),
                            named: "Numbers")
                    }
                }
            }
            let area = try #require(surface.root.flatMap(find))
            if wasClicked {
                area.move(to: 38 * pitch)
                surface.layoutSubtreeIfNeeded()
                click(surface, rows, row: 40)
                surface.focus(nil)
            }
            area.move(to: 0)
            surface.layoutSubtreeIfNeeded()
            #expect(area.offset == 0 && selected.value == 40)
            switch what {
            case "another value": title.value = "b"
            case "selected again":
                selected.value = nil
                selected.value = 40
            case "rows after": numbers.append(99)
            case "rows before": numbers.insert(-1, at: 0)
            case "no rows between":
                numbers.set([])
                numbers.set(Array(0..<60))
                selected.value = 40
            default: numbers.remove(at: 55)
            }
            surface.layoutSubtreeIfNeeded()
            #expect(area.offset == 0, "\(kind), clicked: \(wasClicked): \(area.offset / pitch)")
            selected.value = 30
            surface.layoutSubtreeIfNeeded()
            #expect(area.offset == 0, "\(kind), clicked: \(wasClicked)")
            // With the keyboard in it, as after an undo, it goes there.
            surface.focus(rows)
            area.move(to: 0)
            surface.layoutSubtreeIfNeeded()
            selected.value = 50
            surface.layoutSubtreeIfNeeded()
            #expect(area.offset > 0, "\(kind), clicked: \(wasClicked)")
        }
    }

    // The keyboard comes to a list whose row was selected by the app: to that row, not to the first.
    @Test func aListTheKeyboardComesToShowsTheRowTheAppSelected() throws {
        let (surface, rows) = try show {
            Scroll {
                List(ListValue(Array(0..<60)), selected: Value<Int?>(40), named: "Numbers") {
                    Text("\($0)", verbatim: true)
                }
            }
        }
        surface.focus(rows)
        surface.layoutSubtreeIfNeeded()
        let top = rows.frame.minY + 40 * pitch
        #expect(top >= 0 && top + pitch <= surface.bounds.height)
        #expect(rows.items.first { $0.hasFocus } != nil)
    }
}
