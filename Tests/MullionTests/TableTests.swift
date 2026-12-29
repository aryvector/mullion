import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Collections" and "Table".

@MainActor @Suite struct Tables {
    struct Clip: Equatable {
        var name: String
        var kind: String
        var seconds: Int

        var length: String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }
    }

    static let clips = [
        Clip(name: "boat scene", kind: "clip", seconds: 252),
        Clip(name: "intro take 3", kind: "voice", seconds: 48),
        Clip(name: "spring path", kind: "clip", seconds: 727),
    ]

    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private var pitch: Double { look.theme[.sizeRow] }
    private var pad: Double { look.theme[RowNode.inset] }

    /// Name, kind and length: the name sorts and is edited, the length sorts and stands at the end, the kind
    /// does neither.
    private func columns(edited: Bool = false) -> [TableColumn<Clip>] {
        let rename = CellEdit<Clip>(
            text: { $0.name },
            take: { clip, typed in
                typed.isEmpty ? nil : Clip(name: typed, kind: clip.kind, seconds: clip.seconds)
            })
        let retime = CellEdit<Clip>(
            text: { "\($0.seconds)" },
            take: { clip, typed in Int(typed).map { Clip(name: clip.name, kind: clip.kind, seconds: $0) } })
        return [
            TableColumn(
                "Name", sorts: { $0.name < $1.name }, edit: edited ? rename : nil,
                cell: { Text($0.name, verbatim: true) }),
            TableColumn("Kind", width: .fixed(80)) { Text($0.kind, rank: .muted, verbatim: true) },
            TableColumn(
                "Length", align: .end, width: .fixed(90), smallest: 60, sorts: { $0.seconds < $1.seconds },
                edit: edited ? retime : nil, cell: { Text($0.length, verbatim: true) }),
        ]
    }

    private func show(
        _ list: ListValue<Clip>, selected: Value<Int?> = Value(nil), sortedBy: Value<TableSort?>? = nil,
        edited: Bool = false, width: Double = 400, height: Double = 200,
        onOpen: (@MainActor (Int) -> Void)? = nil
    ) throws -> (Surface, TableNode) {
        let table = Table(
            list, columns: columns(edited: edited), selected: selected, sortedBy: sortedBy, named: "Clips",
            onOpen: onOpen)
        let surface = Surface(look: look, size: CGSize(width: width, height: height))
        let root = Column { table }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> TableNode? { node as? TableNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(find(root)))
    }

    // Other words give the columns other widths, and the table keeps its own.
    @Test func theTitlesMoveWithTheColumnsWhereTheTableKeepsItsBox() throws {
        let (surface, table) = try show(ListValue(Self.clips))
        surface.drawNow()
        let (frame, before) = (table.head.frame, table.columns.width(of: 1))
        table.columns.words = [0: { _ in [String(repeating: "n", count: 60)] }, 1: { _ in ["clip"] }]
        table.resized()
        surface.drawNow()
        #expect(table.head.frame == frame && table.columns.width(of: 1) < before)
        #expect(try #require(surface.stale()).isEmpty)
    }

    private func names(_ surface: Surface, _ table: TableNode) -> [String] {
        surface.layoutSubtreeIfNeeded()
        return table.rows.items.map { String($0.name.prefix { $0 != "," }) }
    }

    private func titles(_ surface: Surface, _ table: TableNode) -> [String] {
        surface.layoutSubtreeIfNeeded()
        return table.head.items.map(\.name)
    }

    /// The middle of a heading, on the surface.
    private func heading(_ table: TableNode, _ column: Int) throws -> CGPoint {
        let box = try #require(table.columns.box(of: column))
        return CGPoint(x: table.frame.minX + box.start + box.width / 2, y: table.head.frame.midY)
    }

    private func click(_ surface: Surface, at point: CGPoint, clicks: Int = 1) {
        surface.pointerDown(at: point, clicks: clicks)
        surface.pointerUp(at: point)
    }

    private func drag(_ surface: Surface, from start: CGPoint, to end: CGPoint) {
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: (start.x + end.x) / 2, y: end.y))
        surface.pointerDragged(to: end)
        surface.pointerUp(at: end)
    }

    /// A point in a cell of a row that shows.
    private func cell(_ table: TableNode, row place: Int, column: Int) throws -> CGPoint {
        let box = try #require(table.columns.box(of: column))
        return CGPoint(
            x: table.frame.minX + box.start + box.width / 2,
            y: table.rows.frame.minY + (Double(place) + 0.5) * pitch - table.rows.offset)
    }

    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // A target is at least 24 by 24 points. A row and the heading of a column are never lower than `size.target`,
    // whatever height a theme or the app asks for.
    @Test func aRowAndAHeadingAreNeverLowerThanTheSmallestTarget() throws {
        let file = #"{ "format": 1, "name": "low", "parent": "dark", "base": { "size.row": 16 } }"#
        let low = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        low.choose(.pinned("low"))
        let surface = Surface(look: low, size: CGSize(width: 400, height: 200))
        let rows = ListValue([Clip(name: "one", kind: "clip", seconds: 1), Clip(name: "two", kind: "clip", seconds: 2)])
        let root = Column { Table(rows, columns: columns(), selected: Value<Int?>(nil), named: "Clips") }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find<T: Node>(_ kind: T.Type, _ node: Node) -> T? {
            node as? T ?? node.children.lazy.compactMap { find(kind, $0) }.first
        }
        let target = low.theme[.sizeTarget]
        #expect(low.theme[.sizeRow] == 16 && target == 24)
        let head = try #require(find(TableHeadNode.self, root))
        let body = try #require(find(RowsNode.self, root))
        #expect(head.frame.height == target && body.pitch == target)
        #expect(body.children.compactMap { $0 as? RowNode }.allSatisfy { $0.frame.height == target })
    }

    // "The heading row stays in place while rows scroll." "Only the rows in view exist."
    @Test func theHeadingRowStaysWhileTheRowsScroll() throws {
        let many = ListValue((0..<10_000).map { Clip(name: "clip \($0)", kind: "clip", seconds: $0) })
        let (surface, table) = try show(many)
        let head = table.head.frame
        #expect(head.minY == table.frame.minY && head.height == pitch && table.rows.frame.minY == head.maxY)
        let most = Int((200 / pitch).rounded(.up)) + 2 * RowsNode.spare
        #expect(table.rows.built <= most)
        #expect(table.rows.scroll(by: CGSize(width: 0, height: -5_000 * pitch)))
        surface.layoutSubtreeIfNeeded()
        #expect(table.head.frame == head && table.rows.offset == 5_000 * pitch)
        #expect(table.rows.children.count <= most)
        #expect(titles(surface, table) == ["Name", "Kind", "Length"])
    }

    // "Click a heading to sort by it; click again to turn the order around."
    @Test func aClickOnAHeadingSortsAndASecondTurnsTheOrderRound() throws {
        let list = ListValue(Self.clips)
        let sortedBy = Value<TableSort?>(nil)
        let (surface, table) = try show(list, sortedBy: sortedBy)
        #expect(names(surface, table) == ["boat scene", "intro take 3", "spring path"])
        click(surface, at: try heading(table, 2))
        #expect(sortedBy.value == TableSort("Length", ascending: true))
        #expect(names(surface, table) == ["intro take 3", "boat scene", "spring path"])
        click(surface, at: try heading(table, 2))
        #expect(sortedBy.value == TableSort("Length", ascending: false))
        #expect(names(surface, table) == ["spring path", "boat scene", "intro take 3"])
        // Another column starts with the smallest first.
        click(surface, at: try heading(table, 0))
        #expect(sortedBy.value == TableSort("Name", ascending: true))
        #expect(names(surface, table) == ["boat scene", "intro take 3", "spring path"])
        // A column that does not sort leaves the order.
        click(surface, at: try heading(table, 1))
        #expect(sortedBy.value == TableSort("Name", ascending: true))
        // The app's list is as it was, and the app can sort too.
        #expect(list.rows == Self.clips)
        sortedBy.value = TableSort("Length", ascending: false)
        #expect(names(surface, table) == ["spring path", "boat scene", "intro take 3"])
        sortedBy.value = nil
        #expect(names(surface, table) == ["boat scene", "intro take 3", "spring path"])
    }

    // `selected` holds places in the list, whatever the order the rows show in.
    // "Rows that are equal keep the list's order", and a sort is the same sort however many
    // rows there are: held against the system's own, made to keep equal rows by their places.
    @Test func equalRowsKeepTheirOrderInASortOfAnyLength() {
        for count in [0, 1, 2, 3, 7, 64, 100, 1000, 4097] {
            let rows = (0..<count).map { ($0 * 7919) % 13 }
            let order = TableOrder(ListValue(rows))
            order.sort { $0 < $1 }
            let wanted = rows.indices.sorted { rows[$0] < rows[$1] || (rows[$0] == rows[$1] && $0 < $1) }
            #expect((0..<count).map(order.held) == wanted, "\(count) rows")
            order.sort { $0 > $1 }
            let turned = rows.indices.sorted { rows[$0] > rows[$1] || (rows[$0] == rows[$1] && $0 < $1) }
            #expect((0..<count).map(order.held) == turned, "\(count) rows, the other way")
        }
    }

    @Test func whatIsSelectedStaysOnItsThingWhenTheRowsAreSortedAndChanged() throws {
        let list = ListValue(Self.clips)
        let selected = Value<Int?>(nil)
        let sortedBy = Value<TableSort?>(TableSort("Length", ascending: false))
        let (surface, table) = try show(list, selected: selected, sortedBy: sortedBy)
        #expect(names(surface, table) == ["spring path", "boat scene", "intro take 3"])
        // The first row that shows is the third of the list.
        click(surface, at: try cell(table, row: 0, column: 0))
        #expect(selected.value == 2)
        #expect(
            table.rows.items.map { item -> Bool in
                if case .row(_, _, let isSelected, _, _) = item.role { return isSelected }
                return false
            } == [true, false, false])
        // The arrow keys walk the rows as they show.
        #expect(surface.keyPressed(.down) && selected.value == 0)
        // A row put into the list is sorted into its place, and the selection stays on its thing.
        list.insert(Clip(name: "credits", kind: "clip", seconds: 600), at: 0)
        #expect(names(surface, table) == ["spring path", "credits", "boat scene", "intro take 3"])
        #expect(selected.value == 1 && list.rows[1].name == "boat scene")
        list.remove(at: 0)
        #expect(selected.value == 0 && names(surface, table) == ["spring path", "boat scene", "intro take 3"])
        // Unsorted, a change of the list is a change of those rows.
        sortedBy.value = nil
        list.insert(Clip(name: "credits", kind: "clip", seconds: 600), at: 0)
        #expect(
            selected.value == 1 && names(surface, table) == ["credits", "boat scene", "intro take 3", "spring path"])
    }

    // "The sorted column shows an arrow." A heading: "name, sorted ascending, column heading".
    @Test func theSortedHeadingShowsAnArrowAndIsSpoken() throws {
        let sortedBy = Value<TableSort?>(nil)
        let (surface, table) = try show(ListValue(Self.clips), sortedBy: sortedBy)
        func inkAfterTheTitle() throws -> Bool {
            surface.layoutSubtreeIfNeeded()
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let box = try #require(table.columns.box(of: 0))
            let title = look.fonts.width(
                of: look.shown("Name"), family: look.theme[.fontMono], size: look.theme[.textBody], bold: false,
                evenDigits: true, kept: false)
            let ink = look.theme[.ink]
            let wanted = [ink.red, ink.green, ink.blue].map { UInt8(($0 * 255).rounded()) }
            // The arrow stands after the title, in ink; an unsorted heading has nothing there.
            let start = table.frame.minX + box.start + pad + title + look.theme[.space2]
            let (icon, top) = (look.theme[.sizeIcon], table.head.frame.midY - look.theme[.sizeIcon] / 2)
            for x in stride(from: Int(start * 2), to: Int((start + icon) * 2), by: 1) {
                for y in stride(from: Int(top * 2), to: Int((top + icon) * 2), by: 1)
                where Array(picture.pixel(x, y).prefix(3)) == wanted { return true }
            }
            return false
        }
        #expect(try !inkAfterTheTitle())
        var item = try #require(table.head.items.first)
        #expect(item.name == "Name" && item.value.isEmpty)
        sortedBy.value = TableSort("Name")
        #expect(try inkAfterTheTitle())
        item = try #require(table.head.items.first)
        guard case .columnHeading(ascending: true) = item.role else {
            Issue.record("the heading is not told as sorted ascending")
            return
        }
        #expect(item.value == "sorted ascending")
        sortedBy.value = TableSort("Name", ascending: false)
        #expect(table.head.items.first?.value == "sorted descending")
        // A press by a screen reader sorts, as a click does.
        table.head.items.last?.press?()
        #expect(sortedBy.value == TableSort("Length"))
    }

    // "Drag a heading's edge to size it", never under "its smallest width".
    @Test func anEdgeIsDraggedToSizeItsColumn() throws {
        let (surface, table) = try show(ListValue(Self.clips))
        let length = try #require(table.columns.box(of: 2))
        let kind = try #require(table.columns.box(of: 1))
        #expect(kind.width == 80 && length.width == 90 && length.start + length.width == table.frame.width)
        // The edge between kind and length.
        let edge = CGPoint(x: table.frame.minX + kind.start + kind.width, y: table.head.frame.midY)
        drag(surface, from: edge, to: CGPoint(x: edge.x + 30, y: edge.y))
        surface.layoutSubtreeIfNeeded()
        #expect(table.columns.box(of: 1)?.width == 110)
        // The cells follow their column.
        let cells = try #require(table.rows.rows[0]?.cells)
        let moved = try #require(table.columns.box(of: 1))
        #expect(moved.start == kind.start - 30)
        #expect(cells.children.count == 3 && cells.children[1].frame.minX == table.frame.minX + moved.start + pad)
        // Not under the smallest width: `size.target` where the app gave none.
        let now = try #require(table.columns.box(of: 1))
        let at = CGPoint(x: table.frame.minX + now.start + now.width, y: edge.y)
        drag(surface, from: at, to: CGPoint(x: at.x - 500, y: edge.y))
        #expect(table.columns.box(of: 1)?.width == look.theme[.sizeTarget])
        // A sized column has not sorted the table, and escape during a drag puts the width back.
        let third = try #require(table.columns.box(of: 1))
        let grip = CGPoint(x: table.frame.minX + third.start + third.width, y: edge.y)
        surface.pointerDown(at: grip)
        surface.pointerDragged(to: CGPoint(x: grip.x + 40, y: grip.y))
        #expect(table.columns.box(of: 1)?.width == look.theme[.sizeTarget] + 40)
        #expect(surface.keyPressed(.escape))
        #expect(table.columns.box(of: 1)?.width == look.theme[.sizeTarget])
        surface.pointerUp(at: grip)
    }

    // "Drag the heading to move the column."
    @Test func aHeadingIsDraggedToMoveItsColumn() throws {
        let sortedBy = Value<TableSort?>(nil)
        let (surface, table) = try show(ListValue(Self.clips), sortedBy: sortedBy)
        drag(surface, from: try heading(table, 2), to: try heading(table, 0))
        #expect(titles(surface, table) == ["Length", "Name", "Kind"])
        // A drag sorts nothing.
        #expect(sortedBy.value == nil)
        #expect(table.rows.items.first?.name == "04:12, boat scene, clip")
    }

    // CONTROLS, "Hint": "While dragging, it says what letting go will do." For a row that is moved, for a
    // heading that is moved and for a heading's edge, in the hint line of the window itself.
    @Test func whileARowAHeadingOrAnEdgeIsDraggedTheHintSaysWhatLettingGoWillDo() throws {
        let table = Table(
            ListValue(Self.clips), columns: columns(), selected: Value<Int?>(nil), named: "Clips", reorder: true)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 240))
        let root = Column {
            table
            Hint(Value("ready"))
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find<T: Node>(_ kind: T.Type, _ node: Node) -> T? {
            node as? T ?? node.children.lazy.compactMap { find(kind, $0) }.first
        }
        let (node, hint) = (try #require(find(TableNode.self, root)), try #require(find(HintNode.self, root)))
        /// What the hint says while the button is down at the end of a drag, and after it is let go.
        func held(from: CGPoint, to: CGPoint) -> [String] {
            surface.pointerDown(at: from)
            surface.pointerDragged(to: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2))
            surface.pointerDragged(to: to)
            let line = hint.shown.line
            surface.pointerUp(at: to)
            return [line, hint.shown.line == line ? "still said" : "gone"]
        }
        let first = try cell(node, row: 0, column: 0)
        let below = CGPoint(x: first.x, y: first.y + 2 * look.theme[.sizeRow])
        #expect(held(from: first, to: below) == [Words.dropRow, "gone"])
        let kind = try #require(node.columns.box(of: 1))
        let edge = CGPoint(x: node.frame.minX + kind.start + kind.width, y: node.head.frame.midY)
        #expect(held(from: edge, to: CGPoint(x: edge.x + 30, y: edge.y)) == [Words.dropWidth, "gone"])
        #expect(held(from: try heading(node, 2), to: try heading(node, 0)) == [Words.dropColumn, "gone"])
    }

    // The interface says what the pointer will do next. A heading says that a click sorts and a drag moves, and its
    // edge that a drag changes the width.
    @Test func aHeadingSaysWhatAClickAndADragWillDo() throws {
        let (surface, table) = try show(ListValue(Self.clips))
        let kind = try heading(table, 1)
        let local = CGPoint(x: kind.x - table.head.frame.minX, y: kind.y - table.head.frame.minY)
        #expect(
            table.head.told(at: local)
                == Told(name: "Kind", key: nil, line: "Drag to move this column."))
        let length = try heading(table, 2)
        #expect(
            table.head.told(at: CGPoint(x: length.x - table.head.frame.minX, y: local.y))
                == Told(name: "Length", key: nil, line: "Click to sort by this column. Drag to move it."))
        let box = try #require(table.columns.box(of: 1))
        #expect(
            table.head.told(at: CGPoint(x: box.start + box.width, y: local.y))
                == Told(name: "Kind", key: nil, line: "Drag to change the width of this column."))
        _ = surface
    }

    // CONTROLS, "Table": "The sorted column shows an arrow." A table sorted by a column that is hidden then would
    // stand in an order no heading explains: the sorting ends with the column.
    @Test func hidingTheColumnTheTableIsSortedByEndsTheSorting() throws {
        let sortedBy = Value<TableSort?>(TableSort("Length", ascending: true))
        let (surface, table) = try show(ListValue(Self.clips), sortedBy: sortedBy)
        #expect(table.rows.items.first?.name != "boat scene, clip, 04:12")
        surface.menuAsked(at: try heading(table, 0))
        surface.layoutSubtreeIfNeeded()
        let menu = try #require(surface.overlay as? MenuNode)
        menu.items[2].press?()
        surface.layoutSubtreeIfNeeded()
        #expect(titles(surface, table) == ["Name", "Kind"] && sortedBy.value == nil)
        #expect(table.rows.items.first?.name == "boat scene, clip")
    }

    // "Spoken: 'intro take 3, voice, 00:48, row 2 of 3'", also while one of its cells is typed in.
    @Test func aRowKeepsItsSpokenNameWhileACellIsTypedIn() throws {
        let (surface, node) = try show(ListValue(Self.clips), edited: true)
        click(surface, at: try cell(node, row: 1, column: 0))
        let before = node.rows.items.map(\.name)
        surface.keyPressed(.return)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor != nil && node.rows.items.map(\.name) == before)
        // The field that is typed in is told too: a screen reader reads what is typed.
        let told = surface.accessibilityChildren() ?? []
        #expect(told.contains { ($0 as AnyObject) === surface.editor })
        #expect(surface.editor?.accessibilityLabel() == "Name")
        surface.keyPressed(.escape)
        surface.layoutSubtreeIfNeeded()
        #expect(node.rows.items.map(\.name) == before)
    }

    // SPEC 23: "What a scroll cuts off is not in the tree until it is scrolled into view." A heading that is partly
    // out of the table is told, and ringed, with the box that shows: its middle is a place to click it.
    @Test func aHeadingIsToldWithTheBoxThatShows() throws {
        let (surface, table) = try show(ListValue(Self.clips))
        let room = CGRect(origin: .zero, size: table.head.frame.size)
        table.columns.size(0, to: room.width, look.theme)
        let (name, total) = (try #require(table.columns.box(of: 0)).width, table.columns.total)
        try #require(total > room.width)
        surface.focus(table.head)
        #expect(table.head.items.allSatisfy { room.contains($0.box) })
        table.columns.slide(to: total - room.width)
        let shift = table.columns.shift
        try #require(shift > 0 && shift < name)
        #expect(table.head.items.map(\.name) == ["Name", "Kind", "Length"])
        #expect(table.head.items.first?.box == CGRect(x: 0, y: 0, width: name - shift, height: room.height))
        #expect(table.head.ringBox == table.head.items.first?.box)
        // Wholly out of the table, it is not told at all.
        table.columns.size(1, to: room.width, look.theme)
        table.columns.slide(to: name)
        #expect(!table.head.items.contains { $0.name == "Name" })
        #expect(room.contains(table.head.ringBox))
        _ = surface
    }

    // "Right-click the heading row to show or hide columns: every column is listed there with a tick."
    @Test func aRightClickListsEveryColumnWithATick() throws {
        let (surface, table) = try show(ListValue(Self.clips))
        surface.menuAsked(at: try heading(table, 1))
        surface.layoutSubtreeIfNeeded()
        var menu = try #require(surface.overlay as? MenuNode)
        #expect(menu.items.map(\.name) == ["Name", "Kind", "Length"])
        #expect(menu.items.map(\.value) == ["ticked, 1 of 3", "ticked, 2 of 3", "ticked, 3 of 3"])
        // The keys are the menu's: down, down, return hides "kind".
        #expect(surface.focused === table.head)
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        surface.keyPressed(.return)
        #expect(surface.overlay == nil && titles(surface, table) == ["Name", "Length"])
        #expect(table.rows.items.first?.name == "boat scene, 04:12")
        // It is listed still, without its tick, and comes back.
        surface.menuAsked(at: try heading(table, 0))
        surface.layoutSubtreeIfNeeded()
        menu = try #require(surface.overlay as? MenuNode)
        #expect(menu.items.map(\.value) == ["ticked, 1 of 3", "2 of 3", "ticked, 3 of 3"])
        menu.items[1].press?()
        #expect(titles(surface, table) == ["Name", "Kind", "Length"])
        // The last column that shows cannot be hidden.
        table.columns.toggle(0)
        table.columns.toggle(1)
        table.columns.toggle(2)
        #expect(titles(surface, table) == ["Length"])
    }

    // Nothing needs a drag as its only way: the heading row by keyboard.
    @Test func theKeyboardSortsSizesMovesAndHidesFromTheHeadingRow() throws {
        let sortedBy = Value<TableSort?>(nil)
        let (surface, table) = try show(ListValue(Self.clips), sortedBy: sortedBy)
        surface.keyPressed(.tab)
        #expect(surface.focused === table.head)
        #expect(table.head.items.map(\.hasFocus) == [true, false, false])
        #expect(surface.keyPressed(.space) && sortedBy.value == TableSort("Name"))
        #expect(surface.keyPressed(.return) && sortedBy.value == TableSort("Name", ascending: false))
        #expect(surface.keyPressed(.right))
        #expect(table.head.items.map(\.hasFocus) == [false, true, false])
        // The ring is round the heading the keyboard is on.
        let kind = try #require(table.columns.box(of: 1))
        #expect(table.head.ringBox.minX == kind.start && table.head.ringBox.width == kind.width)
        // Option with an arrow sizes it by a step.
        #expect(surface.keyPressed(Key.right.holding(.option)))
        #expect(table.columns.box(of: 1)?.width == 80 + look.theme[.space4])
        #expect(surface.keyPressed(Key.left.holding(.option)))
        #expect(table.columns.box(of: 1)?.width == 80)
        // Option and shift move it, and the keyboard stays with it.
        #expect(surface.keyPressed(Key.left.holding([.option, .shift])))
        #expect(titles(surface, table) == ["Kind", "Name", "Length"])
        #expect(table.head.items.map(\.hasFocus) == [true, false, false])
        // The down arrow opens the list of the columns; escape closes it.
        #expect(surface.keyPressed(.down))
        surface.layoutSubtreeIfNeeded()
        #expect((surface.overlay as? MenuNode)?.items.map(\.name) == ["Kind", "Name", "Length"])
        #expect(surface.keyPressed(.escape) && surface.overlay == nil)
        // The next tab goes to the rows.
        surface.keyPressed(.tab)
        #expect(surface.focused === table.rows)
    }

    // "Its alignment (numbers to the end)."
    @Test func aColumnAlignedToTheEndHasItsCellsAndItsTitleThere() throws {
        let (_, table) = try show(ListValue(Self.clips))
        let cells = try #require(table.rows.rows[1]?.cells)
        let (name, length) = (try #require(table.columns.box(of: 0)), try #require(table.columns.box(of: 2)))
        #expect(Double(cells.children[0].frame.minX) == Double(table.frame.minX) + name.start + pad)
        #expect(Double(cells.children[2].frame.maxX) == Double(table.frame.minX) + length.start + length.width - pad)
        #expect(cells.children[2].frame.width < length.width - 2 * pad)
    }

    // "Cells can be edited where the app allows it: return or double-click starts, return commits, escape
    // cancels, tab goes to the next cell." "Left and right between cells when editing is on."
    // The outline of the cell return will edit is on the row the keyboard is on, at once.
    @Test func theCellOutlineIsOnTheRowTheKeyboardWalkedTo() throws {
        let (surface, node) = try show(ListValue(Self.clips), edited: true)
        click(surface, at: try cell(node, row: 0, column: 0))
        #expect(node.rows.rows[0]?.mark != nil)
        surface.keyPressed(.down)
        #expect(node.rows.rows[0]?.mark == nil && node.rows.rows[1]?.mark != nil)
    }

    // Every action can be undone. What is typed into a cell and taken is one step.
    @Test func aCellThatWasEditedIsPutBackByUndo() throws {
        let list = ListValue(Self.clips)
        let (surface, node) = try show(list, edited: true)
        surface.history = History(.builtIn)
        click(surface, at: try cell(node, row: 1, column: 0))
        surface.keyPressed(.return)
        try type("intro take 4", into: surface)
        surface.keyPressed(.return)
        #expect(list.rows[1].name == "intro take 4")
        surface.undo(nil)
        #expect(list.rows[1].name == "intro take 3")
        surface.redo(nil)
        #expect(list.rows[1].name == "intro take 4")
    }

    // Nothing gets lost. A table whose rows change by themselves, as a queue does, keeps what is typed into a cell of
    // another row, and the typing stays with its row.
    @Test func whatIsTypedInACellStaysWhileOtherRowsChange() throws {
        let list = ListValue(Self.clips)
        let (surface, node) = try show(list, edited: true)
        click(surface, at: try cell(node, row: 1, column: 0))
        surface.keyPressed(.return)
        try type("intro take 4", into: surface)
        list.append(Clip(name: "new last", kind: "clip", seconds: 1))
        list.replace(at: 0, with: Clip(name: "new first", kind: "clip", seconds: 2))
        list.insert(Clip(name: "before all", kind: "clip", seconds: 3), at: 0)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor?.string == "intro take 4" && surface.editing === node.rows)
        #expect(surface.keyPressed(.return) && list.rows[2].name == "intro take 4" && list.rows[1].name == "new first")
        // The row that is typed in is taken away: the typing ends and nothing else is written.
        surface.keyPressed(.return)
        try type("gone", into: surface)
        let before = list.rows.count
        list.remove(at: 2)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor == nil && list.rows.count == before - 1 && !list.rows.contains { $0.name == "gone" })
    }

    // SPEC 5: "Nothing ever overlaps or is cut without a way to reach it." A cell's text is cut at its
    // column's edge, however narrow the column is: it never lies over the next column.
    @Test func aCellsTextNeverLiesOverTheNextColumn() throws {
        let (surface, table) = try show(ListValue(Self.clips), width: 150)
        surface.layoutSubtreeIfNeeded()
        func texts(_ node: Node) -> [TextNode] {
            ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(texts)
        }
        let name = try #require(table.columns.box(of: 0))
        let end = table.frame.minX + name.start + name.width
        var cut = 0
        for text in texts(table.rows) where text.written == "intro take 3" || text.written == "boat scene" {
            #expect(text.frame.maxX <= end + 0.01 && text.rows.allSatisfy { $0.count <= 1 })
            // The way to reach it. SPEC 10: "The full text is in the tooltip and is what the screen reader
            // speaks."
            guard text.rows.first != text.written else { continue }
            cut += 1
            #expect(text.told(at: nil)?.line == text.written && text.items.first?.name == text.written)
        }
        #expect(cut > 0, "no cell's text was cut, so the way to a cut text was not read")
    }

    // "The sorted column shows an arrow": in its own heading. In a column too narrow for it the arrow is cut
    // at the column's edge, as the cells under it are, and never stands before the next heading's name.
    @Test func theSortArrowOfANarrowColumnNeverLiesOverTheNextHeading() throws {
        let sortedBy = Value<TableSort?>(TableSort("Name", ascending: true))
        let (surface, table) = try show(ListValue(Self.clips), sortedBy: sortedBy)
        table.columns.size(0, to: 24, look.theme)
        surface.layoutSubtreeIfNeeded()
        let (name, kind) = (try #require(table.columns.box(of: 0)), try #require(table.columns.box(of: 1)))
        #expect(name.width < pad + pad + look.theme[.sizeIcon])
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let (top, bottom) = (Int(table.head.frame.minY * 2) + 2, Int(table.head.frame.maxY * 2) - 6)
        let ground = picture.pixel(Int((table.frame.maxX - 2) * 2), top)
        let before = Int((table.frame.minX + kind.start) * 2)..<Int((table.frame.minX + kind.start + pad) * 2)
        let marked = before.filter { x in (top..<bottom).contains { picture.pixel(x, $0) != ground } }
        #expect(marked.isEmpty)
    }

    @Test func aCellIsEditedByReturnAndByADoubleClick() throws {
        let list = ListValue(Self.clips)
        let selected = Value<Int?>(nil)
        let opened = Value<[Int]>([])
        let (surface, node) = try show(list, selected: selected, edited: true) { opened.value.append($0) }
        let rows = node.rows
        click(surface, at: try cell(node, row: 1, column: 0))
        #expect(surface.focused === rows && selected.value == 1 && surface.editor == nil)
        // Return starts in the cell the keyboard is on, with the cell's text selected.
        #expect(surface.keyPressed(.return))
        #expect(surface.editor?.string == "intro take 3" && surface.editing === rows)
        try type("intro take 4", into: surface)
        // Return takes it.
        #expect(surface.keyPressed(.return))
        #expect(surface.editor == nil && list.rows[1].name == "intro take 4" && surface.focused === rows)
        // Escape leaves the cell as it was.
        surface.keyPressed(.return)
        try type("gone", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(surface.editor == nil && list.rows[1].name == "intro take 4")
        // What the app refuses is not taken.
        surface.keyPressed(.return)
        try type("", into: surface)
        surface.keyPressed(.return)
        #expect(list.rows[1].name == "intro take 4")
        // Right goes to the next cell; the kind cannot be edited, so return there opens the row.
        #expect(surface.keyPressed(.right) && rows.cell == 1)
        #expect(surface.keyPressed(.return) && surface.editor == nil && opened.value == [1])
        #expect(surface.keyPressed(.right) && rows.cell == 2)
        #expect(surface.keyPressed(.right) && rows.cell == 2)
        // The length is edited as its number of seconds.
        surface.keyPressed(.return)
        #expect(surface.editor?.string == "48")
        try type("50", into: surface)
        surface.keyPressed(.return)
        #expect(list.rows[1].seconds == 50)
        // A double click starts where it lands.
        click(surface, at: try cell(node, row: 2, column: 0))
        click(surface, at: try cell(node, row: 2, column: 0), clicks: 2)
        #expect(surface.editor?.string == "spring path" && selected.value == 2 && rows.cell == 0)
        // Leaving takes what was typed.
        try type("spring road", into: surface)
        surface.focus(nil)
        #expect(surface.editor == nil && list.rows[2].name == "spring road")
    }

    // "Tab goes to the next cell."
    @Test func tabTakesTheCellAndGoesToTheNextThatCanBeEdited() throws {
        let list = ListValue(Self.clips)
        let (surface, table) = try show(list, edited: true)
        click(surface, at: try cell(table, row: 0, column: 0))
        surface.keyPressed(.return)
        try type("boat scene 2", into: surface)
        // Past the kind, which cannot be edited, to the length of the same row.
        #expect(surface.keyPressed(.tab))
        #expect(list.rows[0].name == "boat scene 2" && surface.editor?.string == "252" && table.rows.cell == 2)
        #expect(surface.focused === table.rows)
        // Then to the first cell of the next row.
        #expect(surface.keyPressed(.tab))
        #expect(surface.editor?.string == "intro take 3" && table.rows.cell == 0 && table.rows.edited?.place == 1)
        // And back with shift.
        #expect(surface.keyPressed(Key.tab.holding(.shift)))
        #expect(surface.editor?.string == "252" && table.rows.edited?.place == 0)
        // A key that writes is the text view's; the arrow keys move no row while a cell is typed in.
        #expect(!surface.keyPressed(.down) && !surface.keyPressed(Key("x")))
        surface.keyPressed(.escape)
        #expect(surface.editor == nil)
    }

    // The cell that is typed in has the text view in its box, on the ground of a field.
    @Test func theCellThatIsTypedInGivesWayToTheTextView() throws {
        let (surface, table) = try show(ListValue(Self.clips), edited: true)
        click(surface, at: try cell(table, row: 1, column: 0))
        let row = try #require(table.rows.rows[1])
        // The keyboard's cell is marked while the table has the focus.
        let name = try #require(table.columns.box(of: 0))
        let mark = try #require(row.mark)
        #expect(Double(mark.box.minX) == name.start && Double(mark.box.width) == name.width && !mark.isEdited)
        surface.keyPressed(.return)
        surface.layoutSubtreeIfNeeded()
        #expect(row.mark?.isEdited == true && row.cells?.children.count == 2)
        let host = try #require(surface.editor?.host)
        #expect(Double(host.frame.minX) == Double(table.frame.minX) + name.start + pad)
        #expect(host.frame.midY > row.frame.minY && host.frame.midY < row.frame.maxY)
        surface.keyPressed(.escape)
        #expect(row.mark?.isEdited == false && row.cells?.children.count == 3)
    }

    // "clips, table, 3 rows, 3 columns", then "intro take 3, voice, 00:48, row 2 of 3".
    @Test func aTableIsSpokenWithItsRowsAndItsColumns() throws {
        let (surface, table) = try show(ListValue(Self.clips))
        surface.layoutSubtreeIfNeeded()
        let item = try #require(table.rows.items.dropFirst().first)
        #expect(item.name == "intro take 3, voice, 00:48" && item.value == "row 2 of 3")
        guard case .row(1, 3, false, "Clips", .table(columns: 3)) = item.role else {
            Issue.record("the row is not told as a row of a table of three columns")
            return
        }
        #expect(Words.table(rows: 3, columns: 3) == "3 rows, 3 columns")
        #expect(Words.table(rows: 1, columns: 1) == "1 row, 1 column")
        // The system is told a table.
        let children = try #require(surface.accessibilityChildren())
        let tables = children.compactMap { $0 as? NSAccessibilityElement }.filter { $0.accessibilityRole() == .table }
        #expect(tables.count == 1 && tables.first?.accessibilityLabel() == "Clips")
        #expect(tables.first?.accessibilityValue() as? String == "3 rows, 3 columns")
        let headings = children.compactMap { $0 as? NSAccessibilityElement }.filter {
            $0.accessibilitySubrole() == .sortButton
        }
        #expect(headings.map { $0.accessibilityLabel() } == ["Name", "Kind", "Length"])
        #expect(headings.first?.accessibilityRoleDescription() == "column heading")
    }

    // "Empty: an empty state (see Messages), never a blank box."
    @Test func anEmptyTableShowsItsHeadingsAndItsEmptyState() throws {
        let (surface, table) = try show(ListValue<Clip>([]))
        func texts(_ node: Node) -> [String] {
            ((node as? TextNode).map { [$0.written] } ?? []) + node.children.flatMap(texts)
        }
        #expect(titles(surface, table) == ["Name", "Kind", "Length"])
        #expect(texts(table.rows) == ["Nothing here yet"])
        #expect(table.rows.children.first is EmptyStateNode)
        #expect(!table.rows.takesFocus)
    }
    // CONTROLS, "Scroll": "Scroll bars ... show while scrolling or when the pointer is over the area." The
    // table's own area is its columns: its bar shows while the pointer is over a heading or a row, and goes
    // when the pointer leaves the table.
    @Test func theBarAlongTheBottomShowsWhileThePointerIsOverTheTableAndGoesWhenItLeaves() throws {
        let (surface, table) = try show(ListValue(Self.clips), width: 150)
        let bar = try #require(table.children.last as? ScrollBarNode)
        #expect(!bar.shows)
        surface.pointerMoved(to: try heading(table, 0))
        surface.layoutSubtreeIfNeeded()
        #expect(bar.shows)
        surface.pointerMoved(to: try cell(table, row: 0, column: 0))
        surface.layoutSubtreeIfNeeded()
        #expect(bar.shows)
        surface.pointerMoved(to: nil)
        surface.layoutSubtreeIfNeeded()
        #expect(!bar.shows)
    }

    // CONTROLS, "Table" and "Scroll": columns that need more room than the table has are scrolled sideways,
    // the heading row and the cells together, with a bar along the bottom. SPEC 5: "Nothing ever overlaps or
    // is cut without a way to reach it."
    @Test func columnsThatNeedMoreRoomThanTheTableHasScrollSideways() throws {
        let (surface, table) = try show(ListValue(Self.clips), edited: true, width: 150)
        let columns = table.columns
        let bar = try #require(table.children.last as? ScrollBarNode)
        // The name has its smallest width, 24; the kind 80; the length 90: 44 more than the table.
        #expect(columns.boxes.map(\.width) == [24, 80, 90] && columns.boxes[0].start == 0)
        #expect(!bar.shows)
        #expect(table.scroll(by: CGSize(width: -20, height: 0)))
        surface.layoutSubtreeIfNeeded()
        #expect(columns.boxes.map(\.start) == [-20, 4, 84])
        func find(_ node: Node) -> TableCellsNode? {
            node as? TableCellsNode ?? node.children.lazy.compactMap(find).first
        }
        let cells = try #require(find(table.rows))
        #expect(Double(cells.children[1].frame.minX) == Double(table.frame.minX) + 4 + pad)
        #expect(bar.shows && bar.axis == .across && bar.frame.maxY == table.frame.maxY)
        // It stops where the last column ends with the table.
        #expect(table.scroll(by: CGSize(width: -500, height: 0)))
        #expect(columns.boxes[2].start + columns.boxes[2].width == 150)
        #expect(!table.scroll(by: CGSize(width: -10, height: 0)))
        // The cell the keyboard goes to comes into view, and so does the heading it goes to.
        surface.focus(table.rows)
        surface.keyPressed(.down)
        surface.keyPressed(.left)
        #expect(table.rows.cell == 0 && columns.boxes[0].start == 0)
        surface.keyPressed(.right)
        surface.keyPressed(.right)
        #expect(table.rows.cell == 2 && columns.shift == 44)
        // A cell that is typed in shows whole.
        table.rows.cell = 0
        surface.keyPressed(.return)
        #expect(surface.editor != nil && columns.shift == 0)
        surface.keyPressed(.escape)
        #expect(table.scroll(by: CGSize(width: -500, height: 0)))
        surface.focus(table.head)
        surface.keyPressed(.right)
        surface.keyPressed(.right)
        #expect(columns.boxes[2].start + columns.boxes[2].width == 150)
        // Left and right scroll a table whose cells are not edited. One that is read from the right moves
        // the same way under the same scroll.
        let (plain, narrow) = try show(ListValue(Self.clips), width: 150)
        plain.focus(narrow.rows)
        plain.keyPressed(.right)
        #expect(narrow.columns.shift == look.theme[.sizeRow])
        plain.keyPressed(.left)
        #expect(narrow.columns.shift == 0)
        plain.mirrored = true
        plain.layoutSubtreeIfNeeded()
        #expect(narrow.columns.boxes[0].start == 126)
        // Its first column stands at the right edge: what does not fit lies to the left.
        #expect(!narrow.scroll(by: CGSize(width: -20, height: 0)))
        #expect(narrow.scroll(by: CGSize(width: 20, height: 0)))
        #expect(narrow.columns.boxes[0].start == 146 && narrow.columns.shift == 20)
        // A table that has room for its columns takes no scroll sideways.
        let (_, wide) = try show(ListValue(Self.clips))
        #expect(!wide.scroll(by: CGSize(width: -20, height: 0)))
    }

    // CONTROLS, "Table, editing": leaving takes what was typed. A row that is typed in may leave the view without a
    // scroll or a press, as when the window is made small or rows are put in before it: what was typed is taken, and
    // the row that is shown in its place later is spoken with its own words.
    @Test(.timeLimit(.minutes(10)), arguments: [true, false])
    func aCellWhoseRowLeavesTheViewIsTaken(shrinks: Bool) async throws {
        let list = ListValue((0..<30).map { Clip(name: "clip \($0)", kind: "clip", seconds: $0) })
        let selected = Value<Int?>(nil)
        let (surface, table) = try show(list, selected: selected, edited: true)
        let history = History(.builtIn)
        surface.history = history
        click(surface, at: try cell(table, row: 5, column: 0))
        surface.keyPressed(.return)
        try type("changed", into: surface)
        if shrinks {
            // The row that is chosen stays in sight, and is typed in further. Once another is chosen it may leave.
            surface.setFrameSize(CGSize(width: 400, height: 4 * pitch))
            surface.layoutSubtreeIfNeeded()
            #expect(table.rows.rows[5] != nil && surface.editor != nil && list.rows[5].name == "clip 5")
            selected.value = 0
            surface.layoutSubtreeIfNeeded()
            #expect(surface.editor != nil)
            surface.setFrameSize(CGSize(width: 400, height: 2 * pitch))
        } else {
            history.run("add") {
                for number in 0..<20 { list.insert(Clip(name: "new \(number)", kind: "clip", seconds: 1), at: 0) }
            }
        }
        surface.layoutSubtreeIfNeeded()
        let place = shrinks ? 5 : 25
        #expect(table.rows.rows[place] == nil)
        while surface.editor != nil, !Task.isCancelled { await Task.yield() }
        #expect(list.rows[place].name == "changed" && list.rows.count { $0.name == "changed" } == 1)
        for _ in 0..<8 {
            let spoken = names(surface, table)
            let places = table.rows.items.compactMap { item -> Int? in
                if case .row(let at, _, _, _, _) = item.role { at } else { nil }
            }
            #expect(!places.isEmpty && spoken == places.map { list.rows[$0].name })
            _ = table.rows.scroll(by: CGSize(width: 0, height: -pitch), phase: .changed, momentum: false)
        }
        // It is a step of undo of its own, after the change that took the row out of the view.
        surface.undo(nil)
        #expect(list.rows[place].name == "clip 5")
        if !shrinks {
            surface.undo(nil)
            #expect(list.rows.count == 30 && list.rows[5].name == "clip 5")
        }
    }
}
