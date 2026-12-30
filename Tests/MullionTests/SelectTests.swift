import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Select" and "Menu". A menu is drawn on the surface of its window, over the other parts.

@MainActor @Suite struct Selects {
    let look: Look
    static let cases = ["As written", "Lowercase", "Uppercase", "Title case"]

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(height: Double = 300, @Parts _ parts: () -> [any Part]) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: height))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func leaves(_ node: Node) -> [Node] { node.children.isEmpty ? [node] : node.children.flatMap(leaves) }
        return (surface, leaves(root))
    }

    private func menu(of surface: Surface) throws -> MenuNode {
        surface.layoutSubtreeIfNeeded()
        return try #require(surface.overlay as? MenuNode)
    }

    private func pixel(_ surface: Surface, _ x: Double, _ y: Double) throws -> [UInt8] {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return picture.pixel(Int(x * 2), Int(y * 2))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    // "States: closed (shows the selected option and an arrow)." "Spoken: 'case, pop-up button, lowercase'."
    @Test func aClosedSelectShowsAndSpeaksItsOption() throws {
        let selected = Value(1)
        let (surface, nodes) = show { Select("Case", options: Self.cases, selected: selected) }
        let select = try #require(nodes.first as? SelectNode)
        #expect(surface.overlay == nil && select.resting == "lowercase")
        let item = try #require(select.items.first)
        guard case .popUp = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Case" && item.value == "Lowercase")
        selected.value = 3
        #expect(select.resting == "title case")
    }

    // An app shows what an option would do while it is lit: nothing before the first move, and nothing once the menu is
    // closed, however it closed. What was chosen is set before the trying ends.
    @Test func theLitOptionIsTriedUntilTheMenuCloses() throws {
        let (selected, tried) = (Value(1), Value<Int?>(nil, undo: false))
        let (surface, nodes) = show { Select("Case", options: Self.cases, selected: selected, tried: tried) }
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(tried.value == nil)
        surface.keyPressed(.down)
        #expect(tried.value == 2)
        surface.keyPressed(.escape)
        #expect(tried.value == nil && selected.value == 1)
        surface.keyPressed(.space)
        let menu = try menu(of: surface)
        let row = menu.row(3)
        surface.pointerMoved(to: CGPoint(x: menu.frame.minX + row.midX, y: menu.frame.minY + row.midY))
        #expect(tried.value == 3)
        surface.closeMenu()
        #expect(tried.value == nil && selected.value == 1)
        surface.keyPressed(.space)
        surface.keyPressed(.down)
        var chosen: [Int] = []
        let watch = tried.watch { chosen.append(selected.value) }
        surface.keyPressed(.return)
        withExtendedLifetime(watch) { #expect(tried.value == nil && chosen == [2]) }
        #expect((nodes.first as? SelectNode)?.resting == "uppercase")
    }

    // "Keys: space, return or down opens it. In the menu: arrows move, … return selects, escape closes and
    // keeps the old option."
    @Test func theKeysOpenTheMenuMoveInItAndSelect() throws {
        let selected = Value(1)
        let (surface, _) = show { Select("Case", options: Self.cases, selected: selected) }
        surface.keyPressed(.tab)
        for opener in [Key.space, .return, .down] {
            #expect(surface.keyPressed(opener))
            #expect(try menu(of: surface).highlighted == 1)
            #expect(surface.keyPressed(.escape))
            #expect(surface.overlay == nil && selected.value == 1)
        }
        surface.keyPressed(.space)
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        // The last one is the last: down stays on it.
        surface.keyPressed(.down)
        #expect(try menu(of: surface).highlighted == 3 && selected.value == 1)
        surface.keyPressed(.up)
        surface.keyPressed(.return)
        #expect(selected.value == 2 && surface.overlay == nil)
        // The select kept the focus.
        #expect(surface.focused is SelectNode)
        surface.keyPressed(.space)
        surface.keyPressed(.home)
        #expect(try menu(of: surface).highlighted == 0)
        surface.keyPressed(.end)
        #expect(try menu(of: surface).highlighted == 3)
    }

    // "Typing jumps to a name."
    @Test func typingJumpsToAName() throws {
        let selected = Value(0)
        let (surface, _) = show { Select("Case", options: Self.cases, selected: selected) }
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        surface.keyPressed(Key("u"))
        #expect(try menu(of: surface).highlighted == 2)
        // After a pause the next letter starts a new name.
        surface.beats.fireAll()
        surface.keyPressed(Key("t"))
        #expect(try menu(of: surface).highlighted == 3)
        // Letters typed in a row are the start of one name.
        surface.beats.fireAll()
        surface.keyPressed(Key("a"))
        surface.keyPressed(Key("s"))
        #expect(try menu(of: surface).highlighted == 0)
        // A letter that starts no name leaves the menu as it is.
        surface.beats.fireAll()
        surface.keyPressed(Key("z"))
        #expect(try menu(of: surface).highlighted == 0 && surface.overlay != nil)
    }

    // "Pointer: click opens. The menu opens with the selected option under the pointer where room allows."
    // Menu: "The item under the pointer or the arrow keys is filled. A ticked item has a tick at its start."
    @Test func aClickOpensTheMenuWithTheSelectedOptionOverTheSelect() throws {
        let selected = Value(2)
        var presses = 0
        let (surface, nodes) = show {
            Button("Above") { presses += 1 }
            Spacer().height(.fixed(60))
            Select("Case", options: Self.cases, selected: selected)
        }
        let select = try #require(nodes.last as? SelectNode)
        let box = select.box.offsetBy(dx: select.frame.minX, dy: select.frame.minY)
        let middle = CGPoint(x: box.midX, y: box.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        let menu = try menu(of: surface)
        let row = menu.row(2).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)
        #expect(row.contains(middle) && surface.bounds.contains(menu.frame))
        #expect(menu.frame.width >= box.width)
        // The row the pointer is over is filled; the others stand on `color.raised`.
        surface.pointerMoved(to: CGPoint(x: row.midX, y: row.minY - 10))
        #expect(menu.highlighted == 1)
        #expect(try pixel(surface, row.maxX - 4, row.minY - 10) == bytes(.solid))
        #expect(try pixel(surface, row.maxX - 4, row.midY) == bytes(.raised))
        // The menu speaks as one: its name, then each item, the selected one ticked.
        let items = menu.items
        #expect(
            items.map(\.name) == Self.cases && items.map(\.value) == ["1 of 4", "2 of 4", "ticked, 3 of 4", "4 of 4"])
        // A click on a row selects it.
        let first = menu.row(0).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)
        surface.pointerDown(at: CGPoint(x: first.midX, y: first.midY))
        surface.pointerUp(at: CGPoint(x: first.midX, y: first.midY))
        #expect(selected.value == 0 && surface.overlay == nil && presses == 0)
    }

    // Menu: it "closes on a click outside". The click closes the menu and presses nothing.
    @Test func aClickOutsideClosesTheMenuAndPressesNothing() throws {
        let selected = Value(0)
        var presses = 0
        let (surface, nodes) = show {
            Select("Case", options: Self.cases, selected: selected)
            Spacer().height(.fixed(160))
            Button("Below") { presses += 1 }
        }
        let button = try #require(nodes.last)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        _ = try menu(of: surface)
        let outside = CGPoint(x: button.frame.midX, y: button.frame.midY)
        surface.pointerDown(at: outside)
        surface.pointerUp(at: outside)
        #expect(surface.overlay == nil && presses == 0 && selected.value == 0)
        surface.pointerDown(at: outside)
        surface.pointerUp(at: outside)
        #expect(presses == 1)
    }

    // A menu never leaves its window: near an edge it is moved in, and where it is taller than the window it
    // shows the part around the item the keys are on.
    @Test func aMenuStaysInsideItsWindow() throws {
        let selected = Value(0)
        let many = (1...20).map { "Option \($0)" }
        let (surface, _) = show(height: 120) { Select("Pick", options: many, selected: selected) }
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        let menu = try menu(of: surface)
        #expect(surface.bounds.contains(menu.frame))
        surface.keyPressed(.end)
        surface.layoutSubtreeIfNeeded()
        let last = menu.row(19).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)
        #expect(menu.frame.contains(last))
        surface.keyPressed(.home)
        surface.layoutSubtreeIfNeeded()
        #expect(menu.frame.contains(menu.row(0).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)))
    }

    // A menu that shows a part of itself keeps off the window's edge, so that its outline is whole, and says
    // where the part lies: a thin bar in `color.edge` at its far edge (CONTROLS, "Scroll": "thin, in
    // `color.edge`").
    @Test func aMenuThatIsCutKeepsOffTheEdgeAndShowsWhereItIs() throws {
        let many = (1...20).map { "Option \($0)" }
        let (surface, _) = show(height: 160) { Select("Pick", options: many, selected: Value(0)) }
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        let menu = try menu(of: surface)
        let theme = look.theme
        let gap = theme[.space2]
        #expect(surface.bounds.insetBy(dx: gap, dy: gap).contains(menu.frame))
        let x = menu.frame.maxX - theme[.space1] - theme[.lineFocus] / 2
        let (top, bottom) = (menu.frame.minY + theme[.space1] + 3, menu.frame.maxY - theme[.space1] - 3)
        #expect(try pixel(surface, x, top) == bytes(.edge))
        #expect(try pixel(surface, x, bottom) != bytes(.edge))
        surface.keyPressed(.end)
        #expect(try pixel(surface, x, top) != bytes(.edge))
        #expect(try pixel(surface, x, bottom) == bytes(.edge))
        // A menu that shows all of itself has no bar.
        surface.keyPressed(.escape)
        let (whole, _) = show { Select("Case", options: Self.cases, selected: Value(0)) }
        whole.keyPressed(.tab)
        whole.keyPressed(.space)
        let all = try self.menu(of: whole)
        let far = all.frame.maxX - theme[.space1] - theme[.lineFocus] / 2
        #expect(try pixel(whole, far, all.frame.maxY - theme[.space1] - 3) == bytes(.raised))
    }

    // Select: "The menu opens with the selected option under the pointer where room allows." It stays with
    // its select when the window is given another size while it is open.
    @Test func anOpenMenuStaysWithItsSelectWhenTheWindowChangesSize() throws {
        let (surface, nodes) = show {
            Spacer()
            Select("Case", options: Self.cases, selected: Value(1))
            Spacer()
        }
        let select = try #require(nodes.dropFirst().first as? SelectNode)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        let menu = try menu(of: surface)
        func liesOver() -> Bool {
            let lit = menu.row(1).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)
            let box = select.box.offsetBy(dx: select.frame.minX, dy: select.frame.minY)
            return lit.contains(CGPoint(x: box.midX, y: box.midY))
        }
        #expect(liesOver())
        let before = select.frame
        surface.setFrameSize(CGSize(width: 300, height: 220))
        surface.layoutSubtreeIfNeeded()
        #expect(select.frame != before && surface.overlay === menu && liesOver())
    }

    // The ring of a select does not stick out beside the menu that lies over it.
    @Test func noRingShowsBesideAMenuThatLiesOverItsSelect() throws {
        let (surface, nodes) = show { Select("Case", options: Self.cases, selected: Value(0)) }
        let select = try #require(nodes.first as? SelectNode)
        let box = select.box.offsetBy(dx: select.frame.minX, dy: select.frame.minY)
        let beside = (x: box.minX - 1.5 * look.theme[.lineFocus], y: box.midY)
        surface.keyPressed(.tab)
        #expect(try pixel(surface, beside.x, beside.y) == bytes(.focus))
        surface.keyPressed(.space)
        _ = try menu(of: surface)
        #expect(try pixel(surface, beside.x, beside.y) == bytes(.bg))
        surface.keyPressed(.escape)
        surface.layoutSubtreeIfNeeded()
        #expect(try pixel(surface, beside.x, beside.y) == bytes(.focus))
    }

    @Test func tabClosesTheMenuAndASelectThatIsOffOpensNone() throws {
        let (selected, on) = (Value(0), Value(true))
        let (surface, nodes) = show {
            Select("Case", options: Self.cases, selected: selected, when: on)
            Button("Other") {}
        }
        let select = try #require(nodes.first as? SelectNode)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(surface.overlay != nil)
        surface.keyPressed(.tab)
        #expect(surface.overlay == nil && surface.focused === nodes.last)
        on.value = false
        let middle = CGPoint(x: select.frame.midX, y: select.frame.minY + select.box.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(surface.overlay == nil)
    }

    // "Mixed": the word in `color.muted`, no option ticked, and the first select sets all.
    @Test func aMixedSelectTicksNoOption() throws {
        let (selected, mixed) = (Value(1), Value(true))
        let (surface, nodes) = show { Select("Case", options: Self.cases, selected: selected, mixed: mixed) }
        let select = try #require(nodes.first as? SelectNode)
        #expect(select.resting == "mixed" && select.items.first?.value == "mixed")
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(try menu(of: surface).items.allSatisfy { withoutPlace($0.value).isEmpty })
    }

    // Menu: dividers and items that are off are passed over by the keys; a key stands at the end of its item.
    @Test func theKeysPassOverDividersAndItemsThatAreOff() throws {
        let (surface, _) = show { Rule() }
        var chosen: [Int] = []
        let rows = [
            MenuRow(name: "Lowercase", isTicked: true), .divider, MenuRow(name: "Rename", key: .command("r")),
            MenuRow(name: "Remove", isOff: true), MenuRow(name: "Reveal"),
        ]
        let menu = MenuNode(rows, named: "Case", least: 0, highlighted: 0) {
            chosen.append($0)
        } close: {
        }
        surface.open(menu, for: try #require(surface.root)) { size, _ in CGRect(origin: .zero, size: size) }
        surface.layoutSubtreeIfNeeded()
        #expect(menu.key(.down) && menu.highlighted == 2)
        #expect(menu.key(.down) && menu.highlighted == 4)
        #expect(menu.key(.up) && menu.highlighted == 2)
        #expect(menu.key(.return) && chosen == [2])
        // A click on an item that is off chooses nothing.
        let off = menu.row(3)
        surface.pointerDown(at: CGPoint(x: off.midX, y: off.midY))
        surface.pointerUp(at: CGPoint(x: off.midX, y: off.midY))
        #expect(chosen == [2])
        let items = menu.items
        #expect(items.count == 4 && items[1].value == "2 of 4, command R" && items[2].isOff)
        // A divider is thinner than an item.
        #expect(menu.row(1).height < menu.row(0).height)
    }

    // A text area that has the keyboard holds the system's text view, which lies over everything the surface
    // draws. One that a menu covers gives way while the menu is open, and the surface draws its lines under
    // the menu; an area without the keyboard is the surface's own drawing.
    @Test func aMenuCoversATextAreaUnderIt() throws {
        let (surface, nodes) = show {
            TextArea("Notes", text: Value("one\ntwo\nthree"))
            Select("Case", options: ["as written", "lowercase", "uppercase", "title"], selected: Value(3))
        }
        let area = try #require(nodes.first { $0 is TextAreaNode })
        let select = try #require(nodes.compactMap { $0 as? SelectNode }.first)
        surface.focus(area)
        let host = try #require(surface.editor?.host)
        #expect(!host.isHidden)
        // The menu opens over the area, which keeps the keyboard.
        let rows = [MenuRow(name: "one"), MenuRow(name: "two")]
        let over = MenuNode(rows, named: "over", least: 200, highlighted: 0) { _ in
        } close: {
        }
        surface.open(over, for: area) { size, _ in CGRect(origin: area.frame.origin, size: size) }
        surface.layoutSubtreeIfNeeded()
        let menu = try #require(surface.overlay)
        #expect(menu.frame.intersects(host.frame) && host.isHidden && surface.editor?.host === host)
        surface.closeOverlay()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay == nil && !host.isHidden)
        // Without the keyboard no view of the system's lies over a menu.
        surface.focus(select)
        surface.keyPressed(.down)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay != nil && surface.subviews.isEmpty)
    }

    // "Mixed": "the first change sets the value for all of them", also to the option the value holds already.
    @Test func fromMixedASelectTellsTheOptionItHoldsAlready() throws {
        let (selected, mixed) = (Value(0), Value(true))
        var told = 0
        let watch = selected.watch { told += 1 }
        let (surface, _) = show { Select("Case", options: Self.cases, selected: selected, mixed: mixed) }
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        surface.keyPressed(.return)
        #expect(surface.overlay == nil && selected.value == 0 && told == 1)
        _ = watch
    }

    // Menu: "on `color.raised` with an outline in `color.muted`. … A ticked item has a tick at its start. Keys
    // are at the end." "Spoken: 'menu, 5 items', then 'lowercase, ticked, 2 of 5'": each item is told as one
    // of its menu, and the system counts them.
    @Test func aMenuHasItsOutlineATickAtTheStartAndAKeyAtTheEnd() throws {
        let (surface, _) = show { Rule() }
        let rows = [
            MenuRow(name: "Lowercase", isTicked: true), MenuRow(name: "Rename", key: .command("r")),
            MenuRow(name: "Reveal"),
        ]
        let menu = MenuNode(rows, named: "Case", least: 200, highlighted: 2) { _ in
        } close: {
        }
        surface.open(menu, for: try #require(surface.root)) { size, _ in CGRect(origin: .zero, size: size) }
        surface.layoutSubtreeIfNeeded()
        let frame = menu.frame
        #expect(try pixel(surface, frame.minX + 0.25, frame.midY) == bytes(.muted))
        #expect(try pixel(surface, frame.maxX - 0.25, frame.midY) == bytes(.muted))
        #expect(try pixel(surface, frame.midX, frame.minY + 0.25) == bytes(.muted))
        #expect(try pixel(surface, frame.midX, frame.maxY - 0.25) == bytes(.muted))
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let raised = bytes(.raised)
        func drawn(_ box: CGRect) -> Int {
            (Int(box.minY * 2)..<Int(box.maxY * 2)).reduce(0) { sum, y in
                sum + (Int(box.minX * 2)..<Int(box.maxX * 2)).count { picture.pixel($0, y) != raised }
            }
        }
        // The room at the start of a row holds the tick of the ticked row and nothing in the next.
        let (side, mark) = (look.theme[.space3], look.theme[.sizeIcon])
        func start(_ row: Int) -> CGRect {
            CGRect(x: side, y: menu.row(row).midY - mark / 2, width: mark, height: mark)
        }
        #expect(drawn(start(0)) >= 8 && drawn(start(1)) == 0)
        // The key stands at the end of its row, and the row before it has nothing there.
        func end(_ row: Int) -> CGRect {
            let box = menu.row(row).insetBy(dx: 0, dy: 3)
            return CGRect(x: box.maxX - side - 30, y: box.minY, width: 30, height: box.height)
        }
        #expect(drawn(end(1)) >= 8 && drawn(end(0)) == 0)
        let items = menu.items
        #expect(items.map(\.name) == ["Lowercase", "Rename", "Reveal"])
        #expect(items.map(\.value) == ["ticked, 1 of 3", "2 of 3, command R", "3 of 3"])
        for item in items {
            guard case .menuItem(_, of: "Case", _) = item.role else {
                Issue.record("\(item.name) is spoken as \(item.role)")
                continue
            }
        }
    }

    // "A menu never opens under a moving pointer by itself".
    @Test func aPointerThatMovesOverASelectOpensNothing() throws {
        let (surface, nodes) = show { Select("Case", options: Self.cases, selected: Value(1)) }
        let select = try #require(nodes.first as? SelectNode)
        for x in stride(from: select.frame.minX - 4, through: select.frame.maxX + 4, by: 6) {
            surface.pointerMoved(to: CGPoint(x: x, y: select.frame.midY))
            surface.beats.fireAll()
        }
        #expect(surface.overlay == nil)
    }

    // CONTROLS, "Menu": a menu closes and what was under it goes on. A text area that is typed in while a menu opens
    // over it has the keyboard again once the menu is closed, and the menu has every key while it is open.
    @Test(arguments: [false, true]) func aTextAreaHasTheKeyboardAgainAfterAMenu(pressed: Bool) throws {
        let text = Value("one")
        var ran = 0
        let (surface, nodes) = show { TextArea("Notes", text: text) }
        surface.commands = CommandBook { [Command("a", name: "First") { ran += 1 }, Command("b", name: "Second") {}] }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        let area = try #require(nodes.first { $0 is TextAreaNode })
        surface.focus(area)
        let editor = try #require(surface.editor)
        #expect(window.firstResponder === editor)
        surface.open(Menu(["a", "b"]), at: CGRect(origin: area.frame.origin, size: .zero), for: area)
        surface.layoutSubtreeIfNeeded()
        let menus = try #require(surface.overlay as? MenuStack)
        #expect(editor.host?.isHidden == true && window.firstResponder === surface)
        func event(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: surface.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        if pressed {
            let menu = try #require(menus.menus.first)
            let row = menu.row(0).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)
            let point = CGPoint(x: row.midX, y: row.midY)
            surface.mouseDown(with: try event(.leftMouseDown, at: point))
            // The press leaves the keyboard with the surface while the area is hidden.
            #expect(window.firstResponder === surface)
            surface.mouseUp(with: try event(.leftMouseUp, at: point))
        } else {
            let down = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                    charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
            window.sendEvent(down)
        }
        #expect(surface.overlay == nil && ran == (pressed ? 1 : 0))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.editor === editor && editor.host?.isHidden == false && window.firstResponder === editor)
        withExtendedLifetime(window) {}
    }

    // CONTROLS, "Select": "One that fills takes the room there is: in less than its longest option the option it shows
    // is cut, and whole in its tooltip." The menu has room for the longest all the same.
    @Test func aSelectThatFillsIsCutWhereItsRoomIsShort() throws {
        let long = "Fit, at its own size at the most, in the middle"
        let options = ["Fill", long]
        let whole = try #require(
            show { Select("Case", options: options, selected: Value(1)) }.nodes.first as? SelectNode)
        let (surface, nodes) = show {
            Select("Case", options: options, selected: Value(1)).width(.fill)
        }
        let select = try #require(nodes.first as? SelectNode)
        #expect(whole.frame.width > 300 && select.frame.width == 300 - 2 * look.theme[.space6])
        #expect(select.request.least.width < 80)
        // Drawn, nothing reaches past its box, and the arrow stands alone.
        let bar = onBox(select).insetBy(dx: 0, dy: 6)
        let before = bar.maxX - look.theme[.space3] - look.theme[.sizeIcon] - look.theme[.space2]
        let ground = try pixel(surface, before, bar.midY)
        for y in stride(from: bar.minY, to: bar.maxY, by: 0.5) { #expect(try pixel(surface, before, y) == ground) }
        #expect(select.told(at: nil)?.name == select.resting)
        surface.focus(select)
        #expect(surface.keyPressed(.down))
        #expect(try menu(of: surface).frame.width > 250)
    }

    private func onBox(_ select: SelectNode) -> CGRect { select.onSurface(select.box) }
}
