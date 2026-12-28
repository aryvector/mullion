import AppKit
import Testing

@testable import Mullion

// SPEC 11: a custom part says at each move whether it takes what is dragged over it, and lets something be dragged out
// of it. An area takes drops as a whole. Files of another app come the same way. In the test's own process.

/// What a track of the tests was asked and told.
@MainActor final class TrackLog {
    var asked: [Drop] = []
    var told: [String] = []
}

/// A custom part that takes what is dragged onto its left 100 points, and gives its name out from there on.
struct Track: CustomPart {
    let log: TrackLog
    var takesInput = true

    func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 100) }
    func draw(_ painter: Painter, in size: CGSize) {}
    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "track") }
    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        switch input {
        case .press: log.told.append("press")
        case .drag(let point, let held): log.told.append("drag \(Int(point.x)) \(held.rawValue)")
        case .release: log.told.append("release")
        case .cancel: log.told.append("cancel")
        default: return false
        }
        return takesInput
    }
    func dropHint(_ drop: Drop, in size: CGSize, _ theme: Theme) -> String? {
        log.asked.append(drop)
        return drop.point.x < 100 ? (drop.held.contains(.command) ? "On top." : "At \(Int(drop.point.x)).") : nil
    }
    func dropLeft() { log.told.append("left") }
    func drop(_ drop: Drop, in size: CGSize, _ theme: Theme) {
        log.told.append("dropped \(Int(drop.point.x)) \(drop.held.contains(.command) ? "on top" : "in line")")
    }
    func lifts(at point: CGPoint, in size: CGSize, _ theme: Theme) -> String? { point.x >= 100 ? "tile" : nil }
}

/// The system's drag of files, as a window is told of it.
@MainActor final class SystemDrag: NSObject, @preconcurrency NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("mullion-tests-\(UUID().uuidString)"))
    var draggingLocation = CGPoint.zero
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

@MainActor @Suite struct Drags {
    let look: Look
    let log = TrackLog()

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private var pitch: Double { look.theme[.sizeRow] }

    private func find<N: Node>(_ kind: N.Type, in node: Node) -> N? {
        node as? N ?? node.children.lazy.compactMap { self.find(kind, in: $0) }.first
    }

    /// A collection 200 points wide with the track beside it and the status line's hint below.
    private func show(_ collection: any Part, _ target: any Part) throws -> (Surface, HintNode, CGPoint) {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        let root = Column(gap: .space0) {
            Row(gap: .space0) {
                collection.width(.fixed(200)).height(.fixed(150))
                target
            }
            Hint()
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let track = try #require(find(CustomNode.self, in: root))
        return (surface, try #require(find(HintNode.self, in: root)), track.frame.origin)
    }

    private func letters(_ selected: Value<IndexSet>, reorder: Bool = false, dragsOut: Bool = true) -> any Part {
        List(
            ListValue(["a", "b", "c", "d"]), selected: selected, named: "Letters", reorder: reorder, dragsOut: dragsOut
        ) { Text($0, verbatim: true) }
    }

    @Test func aCustomPartIsAskedAtEachMoveAndToldWhatWasLetGoOnIt() throws {
        let (surface, hint, track) = try show(letters(Value([])), Track(log: log))
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(log.asked == [Drop(.rows([0], of: "Letters"), at: CGPoint(x: 30, y: 40))])
        #expect(hint.shown.line == "At 30." && surface.shown == .taking)
        surface.pointerDragged(to: CGPoint(x: track.x + 50, y: track.y + 40))
        #expect(hint.shown.line == "At 50." && log.told.isEmpty)
        // Where it takes nothing it hears that the drag left, once.
        surface.pointerDragged(to: CGPoint(x: track.x + 150, y: track.y + 40))
        surface.pointerDragged(to: CGPoint(x: track.x + 160, y: track.y + 40))
        #expect(log.told == ["left"] && surface.shown == .carrying && hint.shown.line != "At 50.")
        surface.pointerDragged(to: CGPoint(x: track.x + 60, y: track.y + 40))
        surface.pointerUp(at: CGPoint(x: track.x + 60, y: track.y + 40))
        #expect(log.told == ["left", "dropped 60 in line"] && surface.shown != .taking)
        #expect(surface.carried == nil && hint.shown.line != "At 60.")
    }

    // The same for what is dragged over any area that scrolls, along its own axis: the part under the point is asked again
    // once others stand there.
    @Test(arguments: [Axis.down, .across], [false, true]) func anAreaScrollsUnderWhatIsDraggedToItsEdge(
        axis: Axis, mirrored: Bool
    ) throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.mirrored = mirrored
        let wide = axis == .across
        let root = Column {
            Scroll(axis) {
                if wide {
                    Row(gap: .space0) { for _ in 0..<5 { Track(log: log) } }
                } else {
                    Column(gap: .space0) { for _ in 0..<5 { Track(log: log) } }
                }
            }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let area = try #require(find(ScrollNode.self, in: root))
        let files = Dragged.files([URL(fileURLWithPath: "/Users/you/a.mov")])
        func beat() throws { surface.beats.fireNow(try #require(surface.atEdge?.next)) }
        let box = area.frame
        let far = mirrored ? box.minX + 3 : box.maxX - 3
        let near = mirrored ? box.maxX - 3 : box.minX + 3
        let (end, start) =
            wide
            ? (CGPoint(x: far, y: box.midY), CGPoint(x: near, y: box.midY))
            : (CGPoint(x: box.midX, y: box.maxY - 3), CGPoint(x: box.midX, y: box.minY + 3))
        surface.carry(files, to: CGPoint(x: box.midX, y: box.midY))
        #expect(surface.atEdge == nil)
        surface.carry(files, to: start)
        #expect(surface.atEdge == nil, "there is nothing before the start")
        surface.carry(files, to: end)
        #expect(area.offset == 0)
        let asked = log.asked.count
        try beat()
        #expect(area.offset == pitch && log.asked.count > asked && surface.carried != nil)
        for _ in 0..<60 where surface.atEdge != nil { try beat() }
        #expect(surface.atEdge == nil && area.offset > pitch)
        let last = area.offset
        surface.carry(files, to: start)
        try beat()
        #expect(area.offset == last - pitch)
        surface.callOffCarry()
        #expect(surface.atEdge == nil)
    }

    // What was dragged came from a part that is gone: nothing goes on by itself.
    @Test func anAreaStopsWhenWhatADragCameFromIsGone() throws {
        let (shows, selected) = (Value(true), Value(IndexSet()))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        let root = Row(gap: .space0) {
            Switcher(shows) { shows in
                if shows { self.letters(selected).width(.fixed(100)).height(.fixed(150)) }
            }
            List(ListValue((0..<50).map { "\($0)" }), selected: Value<Int?>(nil), named: "Other") { Text($0) }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        surface.pointerDown(at: CGPoint(x: 20, y: 100))
        surface.pointerDragged(to: CGPoint(x: 200, y: 197))
        surface.beats.fireNow(try #require(surface.atEdge?.next))
        #expect(surface.atEdge != nil && surface.carried != nil)
        shows.value = false
        surface.layoutSubtreeIfNeeded()
        surface.beats.fireNow(try #require(surface.atEdge?.next))
        #expect(surface.atEdge == nil && surface.carried == nil)
    }

    @Test func escapeAndGoingBackCallTheDropOff() throws {
        let (surface, _, track) = try show(letters(Value([])), Track(log: log))
        let over = CGPoint(x: track.x + 30, y: track.y + 40)
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: over)
        #expect(surface.keyPressed(.escape) && log.told == ["left"])
        surface.pointerDragged(to: CGPoint(x: over.x + 5, y: over.y))
        surface.pointerUp(at: over)
        #expect(log.told == ["left"] && surface.carried == nil)
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: over)
        surface.pointerDragged(to: CGPoint(x: 20, y: pitch / 2))
        surface.pointerUp(at: CGPoint(x: 20, y: pitch / 2))
        #expect(log.told == ["left", "left"])
    }

    @Test func aKeyThatIsPressedWhileThePointerRestsIsAskedAboutAgain() throws {
        let (surface, hint, track) = try show(letters(Value([])), Track(log: log))
        let over = CGPoint(x: track.x + 30, y: track.y + 40)
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: over)
        surface.heldChanged(to: .command)
        #expect(hint.shown.line == "On top." && log.asked.count == 2)
        surface.heldChanged(to: .command)
        #expect(log.asked.count == 2)
        surface.pointerUp(at: over)
        #expect(log.told == ["dropped 30 on top"])
        // A drag of the part's own is told of it as another move to the same place.
        log.told = []
        surface.heldChanged(to: [])
        surface.pointerDown(at: over)
        surface.pointerDragged(to: CGPoint(x: over.x + 10, y: over.y))
        surface.heldChanged(to: .option)
        surface.pointerUp(at: over)
        surface.heldChanged(to: [])
        #expect(log.told == ["press", "drag 40 0", "drag 40 \(Key.Held.option.rawValue)", "release"])
    }

    // Several selected rows are one drag, in the order of the list. A click on one of them still selects it alone.
    @Test func theSelectedRowsAreDraggedTogether() throws {
        let selected = Value<IndexSet>([0, 2, 3])
        let (surface, _, track) = try show(letters(selected), Track(log: log))
        let row = CGPoint(x: 20, y: 2.5 * pitch)
        surface.pointerDown(at: row)
        #expect(selected.value == [0, 2, 3])
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(log.asked.last?.what == .rows([0, 2, 3], of: "Letters"))
        surface.pointerUp(at: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(selected.value == [0, 2, 3])
        surface.pointerDown(at: row)
        surface.pointerUp(at: row)
        #expect(selected.value == [2])
    }

    // ⌘ at the press may be meant for the drop. So it adds a row or takes one out when the button is let go without a
    // drag, and what is dragged is the row under the pointer, with the selected ones where it is one of them.
    @Test(arguments: [(1, [1]), (2, [0, 2])]) func aRowIsDraggedWithCommandHeld(place: Int, dragged: [Int]) throws {
        let (selected, all) = (Value<IndexSet>([0, 2]), IndexSet(dragged))
        let (surface, _, track) = try show(letters(selected), Track(log: log))
        let row = CGPoint(x: 20, y: (Double(place) + 0.5) * pitch)
        let over = CGPoint(x: track.x + 30, y: track.y + 40)
        surface.held = .command
        surface.pointerDown(at: row)
        #expect(selected.value == [0, 2])
        surface.pointerDragged(to: over)
        #expect(log.asked.last?.what == .rows(all, of: "Letters") && selected.value == all)
        surface.pointerUp(at: over)
        #expect(log.told == ["dropped 30 on top"] && selected.value == all)
        // A click with it adds the row or takes it out.
        surface.pointerDown(at: row)
        surface.pointerUp(at: row)
        #expect(selected.value == all.symmetricDifference([place]))
    }

    @Test func rowsAreDraggedOutOnlyWhereTheAppAllowsIt() throws {
        for (reorder, dragsOut) in [(false, false), (false, true), (true, false)] {
            log.asked = []
            let (surface, _, track) = try show(
                letters(Value([]), reorder: reorder, dragsOut: dragsOut), Track(log: log))
            surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
            surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
            #expect(log.asked.isEmpty == !(reorder || dragsOut), "\(reorder) \(dragsOut)")
            surface.pointerUp(at: CGPoint(x: track.x + 30, y: track.y + 40))
        }
    }

    // The app shows a file that is pressed in the tabs of the area beside the list. The list keeps its parts, so the press
    // goes on as a drag; and so it does where the user brings a tab forward.
    @Test func aPressThatBringsATabForwardBesideTheListGoesOnAsADrag() throws {
        let (list, selected) = (ListValue(["one", "two"]), Value<IndexSet>([]))
        let (front, log) = (Value("history", undo: false), TrackLog())
        let window = Window("app") {
            Workspaces {
                Workspace("edit") {
                    Split {
                        Panel("files") {
                            List(list, selected: selected, named: "Files", dragsOut: true) { Text($0, verbatim: true) }
                                .onChange(of: selected) { if !$0.isEmpty { front.value = "source" } }
                        }
                        Tabs(front: front) {
                            Panel("history") { Text("history") }
                            Panel("source") { Track(log: log) }
                        }
                    }
                }
            }
        }
        let surface = Surface(look: look, size: CGSize(width: 900, height: 400))
        surface.adopt(Chrome.node(for: window))
        surface.drawNow()
        let root = try #require(surface.root)
        let rows = try #require(find(RowsNode.self, in: root))
        surface.pointerDown(at: CGPoint(x: rows.frame.minX + 20, y: rows.frame.minY + pitch / 2))
        surface.drawNow()
        #expect(front.value == "source" && find(RowsNode.self, in: root) === rows)
        #expect(try #require(surface.stale()).isEmpty)
        let track = try #require(find(CustomNode.self, in: root))
        surface.pointerDragged(to: CGPoint(x: track.frame.minX + 20, y: track.frame.minY + 20))
        #expect(surface.carried != nil)
        surface.pointerUp(at: CGPoint(x: track.frame.minX + 20, y: track.frame.minY + 20))
        #expect(log.told.last?.hasPrefix("dropped") == true, "\(log.told)")
        // The keyboard goes with the tabs the user is on, and the list stays.
        surface.focus(find(TabBarNode.self, in: root))
        #expect(try #require(surface.focused).key(.left))
        surface.drawNow()
        #expect(front.value == "history" && find(RowsNode.self, in: root) === rows)
        #expect(surface.focused === find(TabBarNode.self, in: root))
        #expect(try #require(surface.stale()).isEmpty)
        // Folded tabs open with the one that is named, and the list stays too.
        find(TabBarNode.self, in: root)?.owner?.set(folded: true)
        surface.drawNow()
        front.value = "source"
        surface.drawNow()
        #expect(find(TabBarNode.self, in: root)?.owner?.isFolded == false && find(RowsNode.self, in: root) === rows)
        #expect(try #require(surface.stale()).isEmpty)
    }

    // A folder is a row of the same list as the files that go into it: what it holds is handed the rows. Where the rows can
    // be moved they go to a gap of the list, and the folder takes nothing. A list with more to show scrolls meanwhile.
    @Test(arguments: [false, true]) func aRowIsDroppedOnWhatAnotherRowOfTheListHolds(reorder: Bool) throws {
        var taken: [Dragged] = []
        let (list, selected) = (ListValue((0..<40).map(String.init)), Value<IndexSet>([]))
        let collection = List(list, selected: selected, named: "Files", reorder: reorder, dragsOut: true) { name in
            if ["2", "9"].contains(name) {
                Row {
                    Text(name, verbatim: true)
                    Spacer()
                }.takesDrops {
                    if case .rows = $0 { "Into \(name)." } else { nil }
                } drop: {
                    taken.append($0)
                }
            } else {
                Text(name, verbatim: true)
            }
        }
        let (surface, hint, _) = try show(collection, Track(log: log))
        let root = try #require(surface.root)
        let rows = try #require(find(RowsNode.self, in: root))
        func row(_ place: Double) -> CGPoint { CGPoint(x: 20, y: rows.frame.minY + (place + 0.5) * pitch) }
        surface.pointerDown(at: row(0))
        // A press that barely moves is a click.
        surface.pointerDragged(to: CGPoint(x: 20, y: row(0).y + 2))
        #expect(surface.carried == nil)
        surface.pointerDragged(to: row(2))
        #expect((surface.carried?.hint == "Into 2.") == !reorder && (hint.shown.line == "Into 2.") == !reorder)
        #expect((surface.dropBox != nil) == !reorder && (rows.drag?.gap != nil) == reorder)
        // A row that takes nothing: nothing is outlined, and letting go there drops nothing.
        surface.pointerDragged(to: row(1))
        #expect(surface.dropBox == nil)
        guard !reorder else { return surface.pointerUp(at: row(2)) }
        surface.pointerDragged(to: row(2))
        surface.pointerUp(at: row(2))
        #expect(taken == [.rows([0], of: "Files")] && list.rows.count == 40 && surface.carried == nil)
        surface.pointerDown(at: row(0))
        surface.pointerDragged(to: row(1))
        surface.pointerUp(at: row(1))
        #expect(taken.count == 1)
        // The folder further down is reached: by the edge the list scrolls, and the part that comes there is asked.
        surface.pointerDown(at: row(0))
        surface.pointerDragged(to: row(1))
        let edge = CGPoint(x: 20, y: rows.frame.maxY - 2)
        surface.pointerDragged(to: edge)
        for _ in 0..<40 where surface.carried?.hint != "Into 9." {
            surface.beats.fireNow(try #require(surface.atEdge?.next))
        }
        surface.pointerUp(at: edge)
        #expect(taken == [.rows([0], of: "Files"), .rows([0], of: "Files")] && rows.offset > 0)
    }

    // `ListValue` places, whatever the table shows; a sorted table's rows can be dragged out, and not moved.
    @Test func aSortedTableGivesThePlacesOfTheList() throws {
        let columns = [TableColumn<String>("Letter", sorts: { $0 < $1 }, cell: { Text($0, verbatim: true) })]
        let table = Table(
            ListValue(["c", "a", "b"]), columns: columns, selected: Value<Int?>(nil),
            sortedBy: Value(TableSort("Letter")), named: "Letters", dragsOut: true)
        let (surface, _, track) = try show(table, Track(log: log))
        surface.pointerDown(at: CGPoint(x: 20, y: 1.5 * pitch))
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(log.asked.last?.what == .rows([1], of: "Letters"))
        surface.pointerUp(at: CGPoint(x: track.x + 30, y: track.y + 40))
    }

    @Test func somethingIsDraggedOutOfACustomPart() throws {
        var taken: [Dragged] = []
        let area = EmptyState("Nothing here", "Drag a tile here.") { Button("Add") {} }
            .takesDrops {
                if case .part(let name) = $0 { "Let go to add \(name)." } else { nil }
            } drop: {
                taken.append($0)
            }
        let (surface, hint, track) = try show(area, Track(log: log))
        let start = CGPoint(x: track.x + 150, y: track.y + 40)
        surface.pointerDown(at: start)
        // A press that barely moves is a click.
        surface.pointerDragged(to: CGPoint(x: start.x + 1, y: start.y))
        #expect(log.told == ["press"] && surface.carried == nil)
        surface.pointerDragged(to: CGPoint(x: 50, y: 40))
        #expect(log.told == ["press", "cancel"] && hint.shown.line == "Let go to add tile.")
        surface.pointerUp(at: CGPoint(x: 50, y: 40))
        #expect(taken == [.part("tile")] && log.told == ["press", "cancel"])
        // Escape: nothing is taken, and the rest of the press does nothing.
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: 50, y: 40))
        #expect(surface.keyPressed(.escape))
        surface.pointerDragged(to: CGPoint(x: 60, y: 40))
        #expect(surface.carried == nil)
        surface.pointerUp(at: CGPoint(x: 60, y: 40))
        #expect(taken.count == 1 && log.told == ["press", "cancel", "press", "cancel"])
        // Without a drag it is the part's own press.
        surface.pointerDown(at: start)
        surface.pointerUp(at: start)
        #expect(log.told.suffix(2) == ["press", "release"])
    }

    // The nearest part that takes it does: the part at its own places, the area around it elsewhere. The area is
    // outlined in the accent colour, and only while it is the one that takes.
    @Test func anAreaTakesWhatThePartInItDoesNot() throws {
        var taken: [Dragged] = []
        let area = Track(log: log).padding(.space4)
            .takesDrops { _ in
                "In the panel."
            } drop: {
                taken.append($0)
            }
        let (surface, hint, track) = try show(letters(Value([])), area)
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(hint.shown.line == "At 30." && surface.dropBox == nil)
        surface.pointerDragged(to: CGPoint(x: track.x + 150, y: track.y + 40))
        #expect(hint.shown.line == "In the panel." && log.told == ["left"])
        let box = try #require(surface.dropBox)
        #expect(box.contains(CGRect(origin: track, size: CGSize(width: 200, height: 100))))
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let accent = look.theme[.accent]
        #expect(
            picture.pixel(Int(box.minX * 2) + 1, Int(box.midY * 2))
                == [accent.red, accent.green, accent.blue, 1].map { UInt8(($0 * 255).rounded()) })
        surface.pointerUp(at: CGPoint(x: track.x + 150, y: track.y + 40))
        #expect(taken == [.rows([0], of: "Letters")] && surface.dropBox == nil)
    }

    // The same on the custom part itself: its own answer first, then the area it was made into.
    @Test func aCustomPartThatIsAnAreaTooHearsOneEndOfEachHover() throws {
        var taken = 0
        let both = Track(log: log).takesDrops { _ in
            "Anywhere."
        } drop: { _ in
            taken += 1
        }
        let (surface, hint, track) = try show(letters(Value([])), both)
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(surface.dropBox == nil)
        surface.pointerDragged(to: CGPoint(x: track.x + 150, y: track.y + 40))
        #expect(log.told == ["left"] && hint.shown.line == "Anywhere." && surface.dropBox != nil)
        surface.pointerUp(at: CGPoint(x: track.x + 150, y: track.y + 40))
        #expect(taken == 1 && log.told == ["left"])
    }

    @Test func filesOfAnotherAppAreKnownWhileTheyAreOverAPart() throws {
        let (surface, hint, track) = try show(letters(Value([])), Track(log: log))
        #expect(surface.registeredDraggedTypes.contains(.fileURL))
        let drag = SystemDrag()
        defer { drag.draggingPasteboard.releaseGlobally() }
        let files = ["/Users/you/one.mov", "/Users/you/two.wav"].map { URL(fileURLWithPath: $0) }
        drag.draggingPasteboard.clearContents()
        #expect(drag.draggingPasteboard.writeObjects(files as [NSURL]))
        drag.draggingLocation = surface.convert(CGPoint(x: 20, y: 20), to: nil)
        #expect(surface.draggingEntered(drag) == [] && log.asked.isEmpty)
        drag.draggingLocation = surface.convert(CGPoint(x: track.x + 30, y: track.y + 40), to: nil)
        #expect(surface.draggingUpdated(drag) == .copy)
        #expect(log.asked.last?.what == .files(files) && log.asked.last?.point == CGPoint(x: 30, y: 40))
        #expect(hint.shown.line == "At 30.")
        surface.draggingExited(drag)
        #expect(log.told == ["left"] && surface.carried == nil)
        #expect(surface.draggingEntered(drag) == .copy && surface.performDragOperation(drag))
        surface.draggingEnded(drag)
        #expect(log.told == ["left", "dropped 30 in line"])
        // A drag of something else is nothing to the window.
        drag.draggingPasteboard.clearContents()
        drag.draggingPasteboard.setString("text", forType: .string)
        #expect(surface.draggingEntered(drag) == [] && surface.draggingUpdated(drag) == [])
        #expect(!surface.performDragOperation(drag))
    }

    // With ⌘ held the system offers a drag as "generic" and with ⌃ as "link". A drag that offers none of these shows no
    // hint either.
    @Test func filesAreTakenWithKeysHeldToo() throws {
        let (surface, _, track) = try show(letters(Value([])), Track(log: log))
        let drag = SystemDrag()
        defer { drag.draggingPasteboard.releaseGlobally() }
        drag.draggingPasteboard.clearContents()
        #expect(drag.draggingPasteboard.writeObjects([URL(fileURLWithPath: "/Users/you/one.mov") as NSURL]))
        drag.draggingLocation = surface.convert(CGPoint(x: track.x + 30, y: track.y + 40), to: nil)
        for word in [NSDragOperation.generic, .link] {
            drag.draggingSourceOperationMask = word
            #expect(surface.draggingEntered(drag) == word)
        }
        drag.draggingSourceOperationMask = .move
        #expect(surface.draggingUpdated(drag) == [] && surface.carried == nil)
    }

    // The rows of a scrolled list reach on under the part below it, where nobody sees them.
    @Test func rowsInAScrolledAreaAreDroppedOnWhatStandsBesideIt() throws {
        let list = List(ListValue((0..<60).map(String.init)), selected: Value<Int?>(nil), named: "L", dragsOut: true) {
            Text($0, verbatim: true)
        }
        let surface = Surface(look: look, size: CGSize(width: 500, height: 300))
        surface.adopt(
            Column(gap: .space0) {
                Scroll { list }.height(.fixed(100))
                Track(log: log)
            }.build())
        surface.layoutSubtreeIfNeeded()
        let root = try #require(surface.root)
        let track = try #require(find(CustomNode.self, in: root)).frame
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.minX + 30, y: track.minY + 40))
        surface.pointerUp(at: CGPoint(x: track.minX + 30, y: track.minY + 40))
        #expect(log.told == ["dropped 30 in line"])
    }

    // The app's list changes while a row is held, as when files come in: what is dropped is the row that was taken.
    @Test func aDragKeepsItsRowsWhenTheListChanges() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value<IndexSet>([])
        let (surface, _, track) = try show(
            List(list, selected: selected, named: "L", dragsOut: true) { Text($0, verbatim: true) }, Track(log: log))
        let over = CGPoint(x: track.x + 30, y: track.y + 40)
        surface.pointerDown(at: CGPoint(x: 20, y: 2.5 * pitch))
        surface.pointerDragged(to: over)
        list.remove(at: 0)
        #expect(surface.carried?.what == .rows([1], of: "L"))
        surface.layoutSubtreeIfNeeded()
        surface.pointerUp(at: over)
        #expect(selected.value == [1] && log.asked.last?.what == .rows([1], of: "L"))
        // Its row is gone: nothing is dropped.
        surface.pointerDown(at: CGPoint(x: 20, y: 1.5 * pitch))
        surface.pointerDragged(to: over)
        log.told = []
        list.remove(at: 1)
        surface.layoutSubtreeIfNeeded()
        surface.pointerUp(at: over)
        #expect(log.told == ["left"] && surface.carried == nil)
    }

    // A click on one of several selected rows selects that row, also when the list changes before it is let go.
    @Test func aClickSelectsTheRowThatWasPressedWhenTheListChanges() throws {
        let list = ListValue(["a", "b", "c", "d"])
        let selected = Value<IndexSet>([0, 1, 3])
        let (surface, _, _) = try show(
            List(list, selected: selected, named: "L", dragsOut: true) { Text($0, verbatim: true) }, Track(log: log))
        surface.pointerDown(at: CGPoint(x: 20, y: 3.5 * pitch))
        list.remove(at: 0)
        surface.layoutSubtreeIfNeeded()
        surface.pointerUp(at: CGPoint(x: 20, y: 3.5 * pitch))
        #expect(selected.value == [2])
    }

    // An empty state that takes rows takes files as well, each with its own answer.
    @Test func whatAPartTookBeforeItStillTakes() {
        var (rows, files) = (0, 0)
        let state = EmptyState("None", "Drag here.") {
            Button("Add") {}
        }
        .takesRows(hint: "Rows.") { _, _ in rows += 1 }
        .takesDrops {
            if case .files = $0 { "Files." } else { nil }
        } drop: { _ in
            files += 1
        }
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        surface.adopt(state.build())
        surface.layoutSubtreeIfNeeded()
        let at = CGPoint(x: 20, y: 20)
        surface.carry(.rows([0], of: "L"), to: at)
        #expect(surface.carried?.hint == "Rows." && surface.letGo() && rows == 1 && files == 0)
        surface.carry(.files([]), to: at)
        #expect(surface.carried?.hint == "Files." && surface.letGo() && rows == 1 && files == 1)
    }

    // Escape while something is only pressed: it is not dragged off later in the same press.
    @Test func escapeBeforeALiftHasMovedCallsItOff() throws {
        let (surface, _, track) = try show(letters(Value([])), Track(log: log))
        surface.pointerDown(at: CGPoint(x: track.x + 150, y: track.y + 40))
        #expect(surface.keyPressed(.escape))
        surface.pointerDragged(to: CGPoint(x: track.x + 50, y: track.y + 40))
        #expect(surface.carried == nil)
        surface.pointerUp(at: CGPoint(x: track.x + 50, y: track.y + 40))
        #expect(log.told == ["press", "cancel"])
    }

    // The list that the rows came from is gone, as with a panel that folds: the drag ends at the next move.
    @Test func aDragEndsWhenWhatItCameFromIsGone() throws {
        let folded = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 500, height: 300))
        surface.adopt(
            Column(gap: .space0) {
                Panel("list", folded: folded) { letters(Value([])).height(.fixed(60)) }
                Track(log: log).takesDrops { _ in
                    "Here."
                } drop: { _ in
                    log.told.append("area")
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let root = try #require(surface.root)
        let rows = try #require(find(RowsNode.self, in: root)).frame
        let track = try #require(find(CustomNode.self, in: root)).frame
        surface.pointerDown(at: CGPoint(x: rows.minX + 20, y: rows.minY + 5))
        surface.pointerDragged(to: CGPoint(x: track.minX + 150, y: track.minY + 40))
        #expect(surface.dropBox != nil)
        folded.value = true
        surface.layoutSubtreeIfNeeded()
        surface.pointerDragged(to: CGPoint(x: 490, y: 290))
        #expect(surface.dropBox == nil && surface.carried == nil)
        surface.pointerUp(at: CGPoint(x: 490, y: 290))
        #expect(log.told.isEmpty)
    }

    // Many selected rows of a sorted table are worked out once for a drag, not at each move of the pointer.
    @Test func theRowsOfADragAreWorkedOutOnce() throws {
        let table = Table(
            ListValue(Array(0..<20)),
            columns: [TableColumn("N", sorts: { $0 > $1 }, cell: { Text("\($0)", verbatim: true) })],
            selected: Value<IndexSet>(IndexSet(0..<20)), sortedBy: Value<TableSort?>(TableSort("N")), named: "T",
            dragsOut: true)
        let (surface, _, track) = try show(table, Track(log: log))
        let root = try #require(surface.root)
        let rows = try #require(find(RowsNode.self, in: root))
        surface.pointerDown(at: CGPoint(x: 20, y: rows.frame.minY + pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        let held = try #require(rows.carriedRows)
        #expect(held == IndexSet(0..<20))
        surface.pointerDragged(to: CGPoint(x: track.x + 40, y: track.y + 40))
        #expect(rows.carriedRows == held)
        surface.pointerUp(at: CGPoint(x: track.x + 40, y: track.y + 40))
        #expect(rows.carriedRows == nil && log.told == ["dropped 40 in line"])
    }

    // The part that something is dragged over goes away under it, as with a panel that folds: it hears that the drag left.
    @Test func aPartThatGoesAwayUnderADragHearsThatItLeft() throws {
        let folded = Value(false)
        let (surface, _, track) = try show(
            letters(Value([])), Panel("track", folded: folded) { Track(log: log) }.width(.fixed(260)))
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.x + 30, y: track.y + 40))
        folded.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(log.told == ["left"])
        surface.pointerUp(at: CGPoint(x: track.x + 30, y: track.y + 40))
        #expect(log.told == ["left"] && surface.carried == nil)
    }

    // What a drop changes is one step of undo, as a move of rows is. An older step that is undone keeps it so.
    @Test func aDropIsOneStepOfUndo() throws {
        let (clips, count) = (ListValue<String>([]), Value(0))
        let area = Track(log: log).takesDrops { _ in
            "Here."
        } drop: { _ in
            clips.append("new")
            count.value += 1
        }
        let (surface, _, track) = try show(letters(Value([])), area)
        let history = History(.builtIn(steps: 10))
        surface.history = history
        surface.pointerDown(at: CGPoint(x: 20, y: pitch / 2))
        surface.pointerDragged(to: CGPoint(x: track.x + 150, y: track.y + 40))
        surface.pointerUp(at: CGPoint(x: track.x + 150, y: track.y + 40))
        #expect(clips.rows == ["new"] && history.undoName == "Drop")
        history.undo()
        #expect(clips.rows.isEmpty && count.value == 0)
        history.redo()
        #expect(clips.rows == ["new"] && count.value == 1)
    }
}
