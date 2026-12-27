import AppKit
import Testing

@testable import Mullion

// SPEC 3 and 8: parts that show for a value, the tab in front as a value, and a menu that a value opens.

@MainActor @Suite struct PartsThatShowForAValue {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(_ window: Window, store: Desk.Store? = nil, floats: ((Window) -> Void)? = nil) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 400))
        surface.commands = CommandBook { [Command("add.box", name: "Box") {}, Command("add.text", name: "Text") {}] }
        surface.deskStore = store
        surface.followWindow = floats
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func show(@Parts _ parts: () -> [any Part]) -> Surface {
        let parts = parts()
        return show(Window("app") { Column { for part in parts { part } } })
    }

    private func all<N: Node>(_ kind: N.Type, in node: Node?) -> [N] {
        guard let node else { return [] }
        return ((node as? N).map { [$0] } ?? []) + node.children.flatMap { all(kind, in: $0) }
    }

    private func first<N: Node>(_ kind: N.Type, in surface: Surface) throws -> N {
        try #require(all(kind, in: surface.root).first)
    }

    /// The titles of the panels that show.
    private func panels(_ surface: Surface) -> [String] { surface.root?.panels.map(\.panel.id) ?? [] }

    // MARK: Switcher

    @Test func onlyThePartsOfTheValueThereIsAreBuilt() throws {
        let (kind, name, size) = (Value("clip"), Value("a"), Value("b"))
        var built: [String] = []
        let surface = show {
            Switcher(kind) { kind in
                let _ = built.append(kind)
                switch kind {
                case "clip": Text(name)
                case "box": Text(size)
                default: Text("nothing selected")
                }
            }
        }
        #expect(built == ["clip"] && name.watcherCount == 1 && size.watcherCount == 0)
        kind.value = "box"
        surface.layoutSubtreeIfNeeded()
        #expect(built == ["clip", "box"] && name.watcherCount == 0 && size.watcherCount == 1)
        kind.value = "box"
        #expect(built.count == 2)
        surface.adopt(nil)
        #expect(size.watcherCount == 0 && kind.watcherCount == 0)
    }

    // A reading that was worked out from another belongs to nobody but the part.
    @Test func itFollowsAReadingThatNobodyKeeps() throws {
        let selected = Value<Int?>(nil)
        let surface = show { Switcher(selected.map { $0 != nil }) { if $0 { Button("Remove") {} } } }
        #expect(all(ButtonNode.self, in: surface.root).isEmpty)
        selected.value = 3
        surface.layoutSubtreeIfNeeded()
        #expect(try first(ButtonNode.self, in: surface).frame.width > 0)
    }

    @Test(arguments: [Axis.down, .across]) func withNoPartsItLeavesNoGap(axis: Axis) throws {
        let says = Value(false)
        let line = LineNode(axis, gap: .space4, align: .start)
        let parts: [any Part] = [Text("one"), Switcher(says) { if $0 { Text("two") } }, Text("three")]
        line.adopt(parts.build())
        let around = LineNode(.down, gap: .space0, align: .start)
        around.adopt([line])
        let surface = Surface(look: look, size: CGSize(width: 600, height: 400))
        surface.adopt(around)
        surface.layoutSubtreeIfNeeded()
        let (one, three) = (line.children[0], line.children[2])
        let gap = look.theme[.space4]
        func between() -> Double {
            axis == .down ? three.frame.minY - one.frame.maxY : three.frame.minX - one.frame.maxX
        }
        #expect(abs(between() - gap) <= 1)
        let hugged = line.frame.size[axis]
        says.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(between() > 2 * gap && line.frame.size[axis] > hugged + gap)
        says.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(abs(between() - gap) <= 1 && line.frame.size[axis] == hugged)
    }

    @Test func aFieldThatGoesTakesItsTextAndTheKeyboardGoesToTheTitle() throws {
        let (kind, name) = (Value("clip"), Value("old"))
        let surface = show(
            Window("app") {
                Panel("inspector") {
                    Switcher(kind) { if $0 == "clip" { TextField("Name", text: name) } else { Text("nothing") } }
                }
            })
        let field = try first(TextFieldNode.self, in: surface)
        surface.focus(field)
        let editor = try #require(surface.editor)
        editor.selectAll(nil)
        editor.insertText("new", replacementRange: NSRange(location: NSNotFound, length: 0))
        kind.value = "none"
        surface.layoutSubtreeIfNeeded()
        #expect(name.value == "new" && surface.editing == nil)
        #expect(try surface.focused === first(PanelNode.self, in: surface).bar)
    }

    // A field that goes may set a value of the app's, which may change what is to show once more: the last state shows.
    @Test(arguments: ["box", "clip"]) func aFieldThatGoesMayChangeTheValueAgain(then: String) throws {
        let (kind, refused) = (Value("clip"), Value(false))
        let surface = show {
            Text("around").onChange(of: refused) { if !$0 { kind.value = then } }
            Switcher(kind) { kind in
                switch kind {
                case "clip": NumberField("Height", number: Value(500), range: 0...400, refused: refused)
                case "box": Button("box") {}
                default: Text("nothing")
                }
            }
        }
        #expect(refused.value)
        kind.value = "none"
        surface.layoutSubtreeIfNeeded()
        #expect(kind.value == then)
        #expect(all(ButtonNode.self, in: surface.root).count == (then == "box" ? 1 : 0))
        #expect(all(NumberFieldNode.self, in: surface.root).count == (then == "clip" ? 1 : 0))
    }

    // A part has the box in it that it has without it: one that hugs, and one that fills.
    @Test func aPartHasTheSameBoxAsWithoutIt() throws {
        let kind = Value(1)
        let plain = show(Window("app") { Panel("one") { Scroll { Rule() }.width(.fill) } })
        let surface = show(Window("app") { Panel("one") { Switcher(kind) { _ in Scroll { Rule() }.width(.fill) } } })
        for value in [1, 2] {
            kind.value = value
            surface.layoutSubtreeIfNeeded()
            let (box, wanted) = (try first(ScrollNode.self, in: surface), try first(ScrollNode.self, in: plain))
            #expect(box.frame == wanted.frame && box.frame.height > 200 && box.frame.width > 400)
        }
    }

    @Test func aMenuOfAPartThatGoesIsClosed() throws {
        let kind = Value(1)
        let surface = show {
            Switcher(kind) { if $0 == 1 { Button("More", menu: Menu(["add.box"])) } else { Text("two") } }
        }
        try first(ButtonNode.self, in: surface).act()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is MenuStack)
        kind.value = 2
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay == nil)
    }

    // MARK: The tab in front

    @Test func aValueNamesTheTabInFront() throws {
        let front = Value("b", undo: false)
        let folded = Value(false)
        let surface = show {
            Tabs(front: front) {
                Panel("a") { Button("in a") {} }
                Panel("b", folded: folded) { Text("in b") }
                Panel("c") { Text("in c") }
            }
        }
        #expect(panels(surface) == ["b"])
        front.value = "a"
        surface.layoutSubtreeIfNeeded()
        #expect(panels(surface) == ["a"] && surface.focused == nil)
        // The user brings another to the front, and the value says so.
        let bar = try first(TabBarNode.self, in: surface)
        surface.focus(bar)
        #expect(bar.key(.right))
        surface.layoutSubtreeIfNeeded()
        #expect(front.value == "b" && panels(surface) == ["b"])
        // The keyboard was in the panel that goes: it is on the tabs.
        front.value = "a"
        surface.layoutSubtreeIfNeeded()
        surface.focus(try first(ButtonNode.self, in: surface))
        front.value = "c"
        surface.layoutSubtreeIfNeeded()
        #expect(try surface.focused === first(TabBarNode.self, in: surface))
        // A name of no tab changes nothing.
        front.value = "elsewhere"
        surface.layoutSubtreeIfNeeded()
        #expect(panels(surface) == ["c"])
        front.value = "b"
        surface.layoutSubtreeIfNeeded()
        // A folded stack opens with the tab that is brought to the front, and by the value of the one that is there.
        try first(PanelNode.self, in: surface).set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(folded.value)
        folded.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(try !first(PanelNode.self, in: surface).isFolded)
        try first(PanelNode.self, in: surface).set(folded: true)
        front.value = "a"
        surface.layoutSubtreeIfNeeded()
        #expect(try !first(PanelNode.self, in: surface).isFolded)
    }

    // CONTROLS, "Tabs": "The value is empty while none of the panels shows, and so while the stack is folded: the app then
    // brings any of them back by its name, also the one that was in front."
    @Test func aFoldedStackOpensAlsoForTheTabThatIsInFrontAlready() throws {
        let front = Value("b", undo: false)
        let surface = show {
            Tabs(front: front) {
                Panel("a") { Text("in a") }
                Panel("b") { Text("in b") }
            }
        }
        func fold(_ folded: Bool) throws {
            try first(PanelNode.self, in: surface).set(folded: folded)
            surface.layoutSubtreeIfNeeded()
        }
        try fold(true)
        #expect(front.value == "")
        front.value = "b"
        surface.layoutSubtreeIfNeeded()
        #expect(try !first(PanelNode.self, in: surface).isFolded && panels(surface) == ["b"] && front.value == "b")
        // Opened by its arrow, it says again which one shows.
        try fold(true)
        try fold(false)
        #expect(front.value == "b" && panels(surface) == ["b"])
    }

    @Test func aStackThatStartsFoldedOpensForItsTabToo() throws {
        let (front, folded) = (Value("b", undo: false), Value(true))
        let surface = show {
            Tabs(front: front) {
                Panel("a", folded: folded) { Text("in a") }
                Panel("b", folded: folded) { Text("in b") }
            }
        }
        #expect(try front.value == "" && first(PanelNode.self, in: surface).isFolded)
        front.value = "b"
        surface.layoutSubtreeIfNeeded()
        #expect(try !first(PanelNode.self, in: surface).isFolded && panels(surface) == ["b"] && front.value == "b")
        #expect(!folded.value)
    }

    @Test func aValueThatNamesNoTabTakesTheNameOfTheFirst() throws {
        let front = Value("", undo: false)
        let surface = show {
            Tabs(front: front) {
                Panel("a") {}
                Panel("b") {}
            }
        }
        #expect(front.value == "a" && panels(surface) == ["a"])
    }

    /// Two workspaces, with tabs in the first.
    private func window(_ front: Value<String>, current: Value<String>) -> Window {
        Window("app") {
            Workspaces(current: current) {
                Workspace("edit") {
                    Split {
                        Panel("stage") { Text("stage") }
                        Tabs(front: front) {
                            Panel("clip") { Text("clip") }
                            Panel("elements") { Text("elements") }
                        }
                    }
                }
                Workspace("export") { Panel("queue") { Text("queue") } }
            }
        }
    }

    @Test func aTabThatIsHiddenOrInAnotherWorkspaceComesToTheFrontToo() throws {
        let (front, current) = (Value("clip", undo: false), Value("edit", undo: false))
        let surface = show(window(front, current: current))
        let desk = try #require(surface.desk?.desk)
        front.value = "elements"
        desk.setHidden("elements", true)
        surface.layoutSubtreeIfNeeded()
        #expect(front.value == "clip" && panels(surface) == ["stage", "clip"])
        front.value = "elements"
        surface.layoutSubtreeIfNeeded()
        #expect(panels(surface) == ["stage", "elements"])
        // The workspace that shows stays: the tab is in front when its own shows again.
        current.value = "export"
        front.value = "clip"
        surface.layoutSubtreeIfNeeded()
        #expect(panels(surface) == ["queue"])
        current.value = "edit"
        surface.layoutSubtreeIfNeeded()
        #expect(panels(surface) == ["stage", "clip"] && front.value == "clip")
        // Alone beside its stack, a panel that shows is in front, and the value may go on naming it.
        desk.change { $0.put("elements", at: .left) }
        front.value = "elements"
        surface.layoutSubtreeIfNeeded()
        #expect(front.value == "elements" && panels(surface) == ["elements", "stage", "clip"])
    }

    @Test func theTabThatWasInFrontIsKeptAndTheValueSaysSo() throws {
        var kept: (current: String?, spaces: [String: Desk.Kept]) = (nil, [:])
        let store = Desk.Store(read: { kept }, write: { kept = ($0, $1) })
        let front = Value("clip", undo: false)
        let surface = show(window(front, current: Value("edit", undo: false)), store: store)
        front.value = "elements"
        surface.layoutSubtreeIfNeeded()
        let new = Value("clip", undo: false)
        let again = show(window(new, current: Value("edit", undo: false)), store: store)
        #expect(new.value == "elements" && panels(again) == ["stage", "elements"])
    }

    // The tabs in a part that is let go of are docked again when they come back: no window of the old ones is left.
    @Test func aPanelThatFloatsOutOfTabsThatGoCloses() throws {
        let kind = Value(1)
        var floated: [Window] = []
        let surface = show(
            Window("app") {
                Switcher(kind) { kind in
                    if kind == 1 {
                        Tabs {
                            Panel("a") { Text("a") }
                            Panel("b") { Text("b") }
                        }
                    } else {
                        Text("two")
                    }
                }
            }
        ) { floated.append($0) }
        try first(DeskNode.self, in: surface).desk.setFloating("b", true)
        surface.layoutSubtreeIfNeeded()
        let shown = try #require(floated.first?.shown)
        #expect(shown.value)
        kind.value = 2
        surface.layoutSubtreeIfNeeded()
        #expect(!shown.value)
    }

    // MARK: A menu that a value opens

    @Test func aValueOpensTheMenuOfAButton() throws {
        let (asks, folded) = (Value(false, undo: false), Value(true))
        let surface = show {
            TextField("Name", text: Value(""))
            Panel("elements", folded: folded) {
                Row {
                    Text("a text has no menu")
                    Button("Add", menu: Menu(["add.box", "add.text"]))
                }.opensMenu(when: asks)
            }
        }
        let field = try first(TextFieldNode.self, in: surface)
        surface.focus(field)
        asks.value = true
        surface.layoutSubtreeIfNeeded()
        // It waits for a part that does not show yet.
        #expect(surface.overlay == nil && asks.value)
        folded.value = false
        surface.layoutSubtreeIfNeeded()
        let button = try first(ButtonNode.self, in: surface)
        let menu = try #require(surface.overlay as? MenuStack)
        #expect(!asks.value && surface.overlayOwner === button)
        let covered = try #require(menu.covering.first)
        #expect(covered.minY >= button.frame.midY && abs(covered.minX - button.frame.minX) < 20)
        #expect(surface.keyPressed(.escape))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay == nil && surface.focused === field)
        asks.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is MenuStack && !asks.value)
    }

    // CONTROLS, "Menu": "One that a value opened closes for a sign that starts none of its names, and the part with the
    // keyboard gets the sign."
    @Test func aSignNoNameStartsWithGoesToThePartWithTheKeyboard() throws {
        let (asks, text) = (Value(false, undo: false), Value(""))
        let surface = show {
            TextField("Time", text: text)
            Button("Forms", menu: Menu(["add.box", "add.text"])).opensMenu(when: asks)
        }
        let field = try first(TextFieldNode.self, in: surface)
        surface.focus(field)
        func open() {
            asks.value = true
            surface.layoutSubtreeIfNeeded()
        }
        open()
        #expect(surface.overlay is MenuStack)
        // "b" starts "Box" and is the menu's; the arrows are too.
        #expect(surface.keyPressed(Key("b")) && surface.keyPressed(.down) && surface.overlay is MenuStack)
        surface.closeOverlay()
        open()
        // Not taken by the surface: the text view that asked types it.
        #expect(!surface.keyPressed(Key("1")) && surface.overlay == nil && surface.focused === field)
        // A menu that was opened by a press on its button keeps every key.
        let button = try first(ButtonNode.self, in: surface)
        surface.pointerDown(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        surface.pointerUp(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.keyPressed(Key("1")) && surface.overlay is MenuStack)
    }

    @Test func aButtonOutOfSightIsScrolledToFirst() throws {
        let asks = Value(false, undo: false)
        let surface = show(
            Window("app") {
                Scroll {
                    Spacer().height(.fixed(2000))
                    Button("Add", menu: Menu(["add.box"])).opensMenu(when: asks)
                    Spacer().height(.fixed(2000))
                }
            })
        asks.value = true
        surface.layoutSubtreeIfNeeded()
        let button = try first(ButtonNode.self, in: surface)
        #expect(surface.bounds.contains(button.frame) && surface.overlay is MenuStack && !asks.value)
        // Under the button, or over it where there is no room under it.
        let covered = try #require((surface.overlay as? MenuStack)?.covering.first)
        #expect(abs(covered.minX - button.frame.minX) < 20 && covered.insetBy(dx: 0, dy: -20).intersects(button.frame))
    }

    @Test func aSelectAndAPartsOwnMenuOpenToo() throws {
        let (one, two, off) = (Value(false, undo: false), Value(false, undo: false), Value(false, undo: false))
        let surface = show {
            Select("Kind", options: ["a", "b"], selected: Value(0)).opensMenu(when: one)
            Text("text").menu(Menu(["add.box"])).opensMenu(when: two)
            Select("Off", options: ["a", "b"], selected: Value(0), when: Value(false)).opensMenu(when: off)
        }
        one.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is MenuNode && !one.value)
        two.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is MenuStack && !two.value)
        surface.closeOverlay()
        off.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay == nil && !off.value)
    }

    @Test func noMenuOpensBehindADialog() throws {
        let (asks, shown) = (Value(false, undo: false), Value(false, undo: false))
        let surface = show {
            Button("ask") { shown.value = true }
            Button("Add", menu: Menu(["add.box"])).opensMenu(when: asks)
            Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
        }
        let button = try first(ButtonNode.self, in: surface)
        surface.pointerDown(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        surface.pointerUp(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is DialogNode)
        asks.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is DialogNode && shown.value && !asks.value)
    }

    // MARK: On screen

    /// What is told of a part of 20 by 20 points in a panel.
    private func seen(_ told: Value<[Bool]>) -> any Part {
        Made { Node() }.width(.fixed(20)).height(.fixed(20)).onScreen { told.value.append($0) }
    }

    @Test func aPartIsToldWhenItComesOnScreenAndWhenItGoesOff() throws {
        let (told, front, folded, there) = (Value<[Bool]>([]), Value("a", undo: false), Value(false), Value(true))
        let surface = show {
            Switcher(there) { there in
                if there {
                    Tabs(front: front) {
                        Panel("a", folded: folded) { seen(told) }
                        Panel("b", folded: folded) { Text("in b") }
                    }
                }
            }
        }
        func did(_ work: () -> Void) -> [Bool] {
            told.value = []
            work()
            surface.layoutSubtreeIfNeeded()
            return told.value
        }
        // A window that is not on the screen yet.
        #expect(told.value == [])
        #expect(did { surface.runsUnseen = true } == [true])
        #expect(did { surface.runsUnseen = false } == [false], "a window that is minimised, hidden or covered")
        #expect(did { surface.runsUnseen = true } == [true])
        #expect(did { surface.layoutIsStale() } == [])
        #expect(did { front.value = "b" } == [false])
        #expect(did { front.value = "a" } == [true])
        #expect(did { folded.value = true } == [false])
        #expect(did { folded.value = false } == [true])
        #expect(did { there.value = false } == [false])
        #expect(did { there.value = true }.last == true)
    }

    // Told as the window closes, and once, whoever holds the window or the surface after.
    @Test func aPartIsToldThatItsWindowClosed() {
        let told = Value<[Bool]>([])
        let host = WindowHost(
            Window("app") { seen(told) }, look: look, undo: .builtIn, driven: true, kept: nil)
        host.surface.runsUnseen = true
        host.surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true])
        host.window.close()
        #expect(told.value == [true, false])
        host.surface.layoutIsStale()
        host.surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true, false])
    }

    @Test func aWorkspaceThatDoesNotShowHasNothingOnScreen() throws {
        let (told, current) = (Value<[Bool]>([]), Value("one", undo: false))
        let surface = show(
            Window("app") {
                Workspaces(current: current) {
                    Workspace("one") { Panel("a") { seen(told) } }
                    Workspace("two") { Panel("b") { Text("in b") } }
                }
            })
        surface.runsUnseen = true
        #expect(told.value == [true])
        current.value = "two"
        surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true, false])
        current.value = "one"
        surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true, false, true])
    }

    @Test func aPartThatIsScrolledAwayIsOffScreen() throws {
        let told = Value<[Bool]>([])
        let surface = show {
            Scroll {
                seen(told)
                for _ in 0..<60 { Text("more") }
            }
        }
        surface.runsUnseen = true
        let area = try first(ScrollNode.self, in: surface)
        #expect(told.value == [true])
        area.move(to: 10)
        surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true])
        area.move(to: 100)
        surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true, false])
        area.move(to: 0)
        surface.layoutSubtreeIfNeeded()
        #expect(told.value == [true, false, true])
    }

    // Told once the rows have their places, so that the app may take the row off the list there. A row less above moves the
    // others up, and the next goes off in its turn: `most` is where the app stops.
    @Test(arguments: [3, 30]) func whatIsToldOfARowThatLeavesMayChangeTheList(most: Int) throws {
        let list = ListValue(Array(0..<30))
        var left: [Int] = []
        let surface = show(
            Window("app") {
                List(list, selected: Value<Int?>(nil), named: "Rows") { row in
                    Text("\(row)", verbatim: true).onScreen { shows in
                        guard !shows, left.count < most, let place = list.rows.firstIndex(of: row) else { return }
                        left.append(row)
                        list.remove(at: place)
                    }
                }
            })
        surface.runsUnseen = true
        let rows = try first(RowsNode.self, in: surface)
        rows.move(to: (most == 3 ? 3 : 100) * rows.pitch)
        surface.layoutSubtreeIfNeeded()
        if most == 3 { #expect(left.sorted() == [0, 1, 2]) }
        #expect(!left.isEmpty && list.rows == (0..<30).filter { !left.contains($0) })
        // The rows that stand are rows of the list, each once.
        let places = rows.children.compactMap { ($0 as? RowNode)?.place }
        #expect(places.allSatisfy(list.rows.indices.contains) && Set(places).count == places.count, "\(places)")
    }

    // MARK: A panel's title that follows a value

    // As the name of a file may be: it is cut, and the panel beside it keeps its room. Whole in the tooltip.
    @Test func aLongTitleThatFollowsAValueIsCutAndPushesNobodyAway() throws {
        let title = Value("clip")
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("w") {
                        Split {
                            Panel(title, id: "a") { Text("x") }
                            Panel("b") { Text("y") }
                        }
                    }
                }
            })
        func widths() -> [CGFloat] { surface.desk?.panels.map(\.frame.width) ?? [] }
        let before = widths()
        title.value = String(repeating: "a long clip name ", count: 12)
        surface.layoutSubtreeIfNeeded()
        #expect(widths() == before && before.count == 2)
        _ = surface.picture()
        let head = try first(PanelHeadNode.self, in: surface)
        #expect(head.told(at: CGPoint(x: head.arrowBox.maxX + 10, y: 5))?.name == title.value)
        // One that stands alone has the tooltip only while it is cut.
        let alone = show { Panel(title, id: "a") { Text("x") } }
        _ = alone.picture()
        let bar = try first(PanelHeadNode.self, in: alone)
        let point = CGPoint(x: bar.arrowBox.maxX + 10, y: 5)
        #expect(bar.told(at: point)?.name == title.value)
        title.value = "clip"
        alone.layoutSubtreeIfNeeded()
        _ = alone.picture()
        #expect(bar.told(at: point) == nil)
    }

    @Test func aPanelsTitleFollowsAValueInItsBarItsTabAndItsWindow() throws {
        let title = Value("clip")
        func bar(_ surface: Surface) -> String {
            surface.root?.panels.first.map { $0.bar.items.map(\.name).joined(separator: ", ") } ?? ""
        }
        let alone = show { Panel(title.map { "Style of \($0)" }, id: "style") { Text("x") } }
        #expect(bar(alone).contains("Style of clip") && panels(alone) == ["style"])
        var floated: [Window] = []
        let stacked = show(
            Window("app") {
                Workspaces {
                    Workspace("w") {
                        Tabs {
                            Panel(title.map { "Style of \($0)" }, id: "style") { Text("x") }
                            Panel("b") { Text("in b") }
                        }
                    }
                }
            }
        ) { floated.append($0) }
        #expect(bar(stacked).contains("Style of clip"))
        title.value = "a title with a longer name"
        for surface in [alone, stacked] {
            surface.layoutSubtreeIfNeeded()
            #expect(bar(surface).contains("Style of a title with a longer name"), "\(bar(surface))")
        }
        stacked.desk?.desk.change { $0.floating.insert("style") }
        stacked.desk?.desk.settleFloats()
        let window = try #require(floated.first)
        let host = WindowHost(window, look: look, undo: .builtIn, driven: true, kept: nil)
        #expect(host.window.title == "Style of a title with a longer name")
        title.value = "box"
        #expect(host.window.title == "Style of box" && host.surface.name == "Style of box")
        // The same window opened again has the title of now.
        let again = WindowHost(window, look: look, undo: .builtIn, driven: true, kept: nil)
        #expect(again.window.title == "Style of box" && again.surface.name == "Style of box")
    }
}
