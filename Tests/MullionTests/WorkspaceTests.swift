import AppKit
import Testing

@testable import Mullion

// SPEC 8, "Panels and workspaces"; CONTROLS, "Tabs", "Layout menu", "Workspace tabs".

@MainActor @Suite struct WorkspacesOfAWindow {
    let look: Look
    let watched = Value("the stage")

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// [kinds over themes] | stage+motion | parts, and a second workspace with one panel.
    private func window(current: Value<String>? = nil) -> Window {
        Window("app") {
            Workspaces(current: current) {
                Workspace("edit", key: Key("1", [.option, .shift])) {
                    Split {
                        Area("side", smallest: 120, folds: true) {
                            Split(.down) {
                                Panel("kinds", count: Value(3)) { Text("window") }
                                Panel("themes") { Text("dark") }
                            }
                        }
                        Area("middle", share: 3) {
                            Tabs {
                                Panel("stage") { Text(watched) }
                                Panel("motion") { Text("curves") }
                            }
                        }
                        Panel("parts") { Text("title bar") }
                    }
                }
                Workspace("design") { Panel("canvas") { Text("drawing") } }
            }
        } status: {
            Hint()
        }
    }

    private func show(
        _ window: Window, store: Desk.Store? = nil, floats: ((Window) -> Void)? = nil, book: CommandBook? = nil
    ) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.commands = book ?? CommandBook { [] }
        surface.deskStore = store
        surface.followWindow = floats
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    private func panel(_ id: String, _ surface: Surface) throws -> PanelNode {
        try #require(surface.desk?.panels.first { $0.panel.id == id })
    }

    private func now(_ surface: Surface) -> Arrangement { surface.desk?.desk.space?.now ?? Arrangement() }

    /// The tree in one line: `[a | b]` side by side, `[a / b]` one over the other, `a+b` tabs.
    private func shape(_ surface: Surface) -> String {
        func shape(_ spot: Arrangement.Spot) -> String {
            if spot.isStack { return spot.tabs.joined(separator: "+") }
            return "[" + spot.areas.map(shape).joined(separator: spot.isAcross ? " | " : " / ") + "]"
        }
        return now(surface).root.map(shape) ?? "-"
    }

    private func click(_ surface: Surface, at point: CGPoint) {
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
    }

    private func middle(_ box: CGRect) -> CGPoint { CGPoint(x: box.midX, y: box.midY) }

    /// A point on the title of a panel, past its arrow; or on its tab.
    private func grip(_ id: String, _ surface: Surface) throws -> CGPoint {
        let node = try #require(surface.desk?.panels.first { $0.panel.id == id || $0.tabs.contains(id) })
        if let tabs = node.bar as? TabBarNode, let place = node.tabs.firstIndex(of: id) {
            return middle(tabs.boxes[place].offsetBy(dx: tabs.frame.minX, dy: tabs.frame.minY))
        }
        return CGPoint(x: node.head.frame.minX + node.head.arrowBox.maxX + 12, y: node.head.frame.midY)
    }

    private func drag(_ id: String, to point: CGPoint, on surface: Surface, letGo: Bool = true) throws {
        let from = try grip(id, surface)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: from.x + 20, y: from.y + 20))
        surface.pointerDragged(to: point)
        surface.layoutSubtreeIfNeeded()
        if letGo {
            surface.pointerUp(at: point)
            surface.layoutSubtreeIfNeeded()
        }
    }

    // MARK: A page among the workspaces

    private func paged(_ current: Value<String>, when opens: Reading<Bool>? = nil) -> Window {
        Window("app", titleCommand: "go.start") {
            Workspaces(current: current, when: opens) {
                Workspace(page: "start") {
                    Heading("Start")
                    Button("New") {}
                }
                Workspace("edit") {
                    Split {
                        Panel("stage") { Text("the picture") }
                        Panel("parts") { Text("title bar") }
                    }
                }
                Workspace("design") { Panel("canvas") { Text("drawing") } }
            }
        }
    }

    private func can(_ id: String, _ surface: Surface) throws -> Bool {
        let book = try #require(surface.commands)
        return book.allows(try #require(book.find(id)), on: surface)
    }

    // "any parts, as they are, in a column with the padding of a window's content": where a window without workspaces has
    // them.
    @Test func aPageShowsItsPartsAsAWindowDoesAndHasNoPanel() throws {
        let current = Value("start", undo: false)
        let surface = show(paged(current))
        let plain = show(
            Window("app") {
                Heading("Start")
                Button("New") {}
            })
        let (made, usual) = (
            try #require(find(ButtonNode.self, in: surface.desk)), try #require(find(ButtonNode.self, in: plain.root))
        )
        #expect(made.frame == usual.frame && surface.desk?.panels.isEmpty == true)
        #expect(!surface.panelsAroundFocus.contains { _ in true })
        // No tab of its own, and none is marked: the others are there, and the layout button in its place, off.
        let tabs = try #require(find(WorkspaceTabsNode.self, in: surface.root))
        let button = try #require(find(LayoutButtonNode.self, in: surface.root))
        func told() -> [String] {
            tabs.items.map {
                guard case .tab(let place, let count, let selected) = $0.role else { return "?" }
                return "\($0.name) \(place)/\(count)\(selected ? " selected" : "")"
            }
        }
        #expect(told() == ["edit 1/2", "design 2/2"])
        #expect(button.isOff && button.items.first?.isOff == true)
        let place = button.frame
        #expect(surface.desk?.openLayoutMenu() == false && surface.overlay == nil)
        #expect(try !can(Desk.layout, surface) && !can(Desk.move, surface))
        current.value = "edit"
        surface.layoutSubtreeIfNeeded()
        #expect(told() == ["edit 1/2 selected", "design 2/2"] && !button.isOff && button.frame == place)
        #expect(try can(Desk.layout, surface))
        #expect(surface.desk?.panels.map(\.panel.id) == ["stage", "parts"])
    }

    // Editor 213: files dropped anywhere on the window. The part under the pointer is asked first, and the title bar has
    // its tabs all the same.
    @Test func workspacesTakeWhatNoPartInThemTakes() throws {
        var taken: [String] = []
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Panel("stage") { Text("the picture").width(.fill).height(.fill) }
                            Panel("parts") {
                                Text("a list").width(.fill).height(.fill).takesDrops { _ in
                                    "Into the list."
                                } drop: { _ in
                                    taken.append("list")
                                }
                            }
                        }
                    }
                    Workspace("design") { Panel("canvas") { Text("drawing") } }
                }.takesDrops { _ in
                    "Anywhere."
                } drop: { _ in
                    taken.append("window")
                }
            })
        let tabs = try #require(find(WorkspaceTabsNode.self, in: surface.root))
        #expect(tabs.items.count == 2 && find(LayoutButtonNode.self, in: surface.root) != nil)
        let files = Dragged.files([URL(fileURLWithPath: "/Users/you/a.mov")])
        for (id, says) in [("stage", "Anywhere."), ("parts", "Into the list.")] {
            let panel = try #require(surface.desk?.panels.first { $0.panel.id == id })
            #expect(surface.carry(files, to: middle(panel.frame)))
            #expect(surface.carried?.hint == says)
            surface.letGo()
        }
        #expect(taken == ["window", "list"])
    }

    // By key: from a page the arrow keys go to the first tab, "next workspace" too, and the page's own command goes back.
    @Test func aPageIsLeftAndComeBackToByKey() throws {
        let current = Value("start", undo: false)
        let surface = show(paged(current))
        let tabs = try #require(find(WorkspaceTabsNode.self, in: surface.root))
        surface.focus(tabs)
        #expect(tabs.items.map(\.hasFocus) == [true, false])
        #expect(surface.keyPressed(.right) && current.value == "edit")
        #expect(surface.commands?.run("view.workspace.start", on: surface) == true && current.value == "start")
        #expect(surface.keyPressed(.left) && current.value == "edit")
        current.value = "start"
        #expect(surface.commands?.run(Desk.next, on: surface) == true && current.value == "edit")
        // They go round the workspaces that have a tab.
        #expect(surface.commands?.run(Desk.next, on: surface) == true && current.value == "design")
        #expect(surface.commands?.run(Desk.next, on: surface) == true && current.value == "edit")
        // The keyboard is not left on a part of a page that went.
        current.value = "start"
        surface.layoutSubtreeIfNeeded()
        surface.focus(find(ButtonNode.self, in: surface.desk))
        current.value = "edit"
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused == nil)
    }

    // "While it reads false the title bar has no tabs and no layout button, and the commands … are off."
    @Test func workspacesThatWaitHaveNoTabsAndNoLayoutButton() throws {
        let (current, opens) = (Value("start", undo: false), Value(false, undo: false))
        let surface = show(paged(current, when: opens))
        func bar() -> [Bool] {
            [
                find(LayoutButtonNode.self, in: surface.root) != nil,
                find(WorkspaceTabsNode.self, in: surface.root) != nil,
            ]
        }
        #expect(bar() == [false, false])
        for id in ["view.workspace.edit", Desk.next, Desk.layout, Desk.move] {
            #expect(try !can(id, surface), "\(id)")
            #expect(surface.commands?.run(id, on: surface) != true, "\(id)")
        }
        let next = try #require(surface.commands?.find(Desk.next))
        #expect(next.offHintIn?(surface) == Words.workspacesShut)
        #expect(current.value == "start" && surface.desk?.openLayoutMenu() == false)
        #expect(try can("view.workspace.start", surface))
        // A document opens: both are there, as the app shows the workspace.
        opens.value = true
        current.value = "edit"
        surface.layoutSubtreeIfNeeded()
        #expect(bar() == [true, true] && find(LayoutButtonNode.self, in: surface.root)?.isOff == false)
        #expect(try can("view.workspace.design", surface) && can(Desk.layout, surface))
        try openLayout(surface)
        surface.closeOverlay()
        // It closes with the keyboard on the tabs, which go.
        surface.focus(find(WorkspaceTabsNode.self, in: surface.root))
        (current.value, opens.value) = ("start", false)
        surface.layoutSubtreeIfNeeded()
        #expect(bar() == [false, false] && surface.focused == nil)
    }

    // What the user did with the panels is not lost at a start without a document, where the layout button is left out.
    @Test func whatTheUserHidStaysHiddenAfterAStartOnAPage() throws {
        var hidden = Arrangement()
        hidden.root = Arrangement.Spot(
            areas: [
                Arrangement.Spot(tabs: ["stage"], front: "stage"), Arrangement.Spot(tabs: ["parts"], front: "parts"),
            ],
            isAcross: true)
        hidden.hidden = ["parts"]
        var filed: [String: Desk.Kept] = ["edit": Desk.Kept(now: hidden), "start": Desk.Kept(now: hidden)]
        let store = Desk.Store(read: { ("start", filed) }, write: { filed = $1 })
        let (current, opens) = (Value("start", undo: false), Value(false, undo: false))
        let surface = show(paged(current, when: opens), store: store)
        #expect(find(ButtonNode.self, in: surface.desk) != nil, "the page, whatever the file keeps under its name")
        opens.value = true
        current.value = "edit"
        surface.layoutSubtreeIfNeeded()
        #expect(surface.desk?.panels.map(\.panel.id) == ["stage"])
        #expect(filed["edit"]?.now?.hidden == ["parts"] && filed["start"] == nil)
    }

    // The last run ended in a workspace: it does not come back while it waits, and a page does.
    @Test(arguments: ["edit", "start"]) func aStartWhileTheWorkspacesWaitShowsAPage(last: String) throws {
        let kept = ["edit": Desk.Kept(now: nil, saved: [Desk.Saved(name: "mine", arrangement: Arrangement())])]
        let store = Desk.Store(read: { (last, kept) }, write: { _, _ in })
        let (current, opens) = (Value("start", undo: false), Value(false, undo: false))
        let surface = show(paged(current, when: opens), store: store)
        #expect(current.value == "start" && surface.desk?.panels.isEmpty == true)
        // A kept arrangement is off for the same reason as its workspace.
        let mine = try #require(surface.commands?.find("view.arrangement.edit.mine"))
        #expect(surface.commands?.allows(mine, on: surface) == false)
        #expect(mine.offHintIn?(surface) == Words.workspacesShut)
        // Where they do not wait, the one that showed last comes back.
        let open = Value("start", undo: false)
        _ = show(paged(open), store: store)
        #expect(open.value == last)
    }

    // SPEC 7: "A key press goes to the first of these that has a use for it: the focused part, its panel, the window …":
    // so to a command of that panel before a button of another one. A list that jumps by typing leaves it space at rest.
    @Test(arguments: [Key.space, Key("k")]) func aCommandOfThePanelWithTheKeyboardGoesBeforeAButtonElsewhere(key: Key) {
        let (ran, picked, can) = (Value<[String]>([]), Value<Int?>(0), Value(true))
        func itself(_ name: String) -> String { name }
        let jumps: (@MainActor (String) -> String)? = key == Key.space ? itself : nil
        let names = ListValue(["a", "b"])
        let book = CommandBook {
            [Command("list.mark", name: "Mark", keys: [key], when: can, panel: "list") { ran.value.append("mark") }]
        }
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("w") {
                        Split {
                            Panel("stage") { Button("Play", key: key) { ran.value.append("play") } }
                            Panel("list") {
                                List(names, selected: picked, named: "Names", typeToJump: jumps) { name in
                                    Text(name, verbatim: true)
                                }
                            }
                        }
                    }
                }
            }, book: book)
        surface.focus(find(RowsNode.self, in: surface.root))
        #expect(surface.keyPressed(key) && ran.value == ["mark"])
        // One that cannot run has no use for the key.
        can.value = false
        #expect(surface.keyPressed(key) && ran.value == ["mark", "play"])
        can.value = true
        surface.focus(nil)
        #expect(surface.keyPressed(key) && ran.value.last == "play")
    }

    // "With `takesReturn: false` it does not, where return is another command's."
    @Test(arguments: [true, false]) func returnIsTheMainButtonsUnlessItLeavesIt(takes: Bool) throws {
        let ran = Value<[String]>([])
        let book = CommandBook {
            [
                Command("file.new", name: "New", keys: [.command("n")]) { ran.value.append("new") },
                Command("file.open", name: "Open", keys: [.return]) { ran.value.append("open") },
            ]
        }
        let surface = show(
            Window("app") {
                if takes {
                    Button(command: "file.new", style: .main)
                } else {
                    Button(command: "file.new", style: .main, takesReturn: false)
                }
            }, book: book)
        let button = try #require(find(ButtonNode.self, in: surface.root))
        #expect(surface.keyPressed(.return) && ran.value == [takes ? "new" : "open"])
        #expect(button.items.first?.isDefault == takes)
        // With the keyboard on it, return is its own as for every button, and its key is its command's.
        ran.value = []
        surface.focus(button)
        #expect(surface.keyPressed(.return) && surface.keyPressed(.command("n")) && ran.value == ["new", "new"])
    }

    // Finding 200: a field commits its number with return and hands the key on. The main button of another panel, made from an
    // action of the app's own, ran with it: an export began.
    @Test(arguments: [true, false]) func returnInAFieldLeavesAButtonThatDoesNotTakeIt(takes: Bool) throws {
        let (runs, wide) = (Value(0), Value(10.0))
        let button = Button("Export", style: .main) { runs.value += 1 }
        let surface = show(
            Window("app") {
                Row {
                    Panel("Size") { NumberField("Width", number: wide, range: 0...100, step: 1) }
                    Panel("File") { takes ? button : button.takesReturn(false) }
                }
            })
        let field = try #require(find(NumberFieldNode.self, in: surface.root))
        let export = try #require(find(ButtonNode.self, in: surface.root))
        surface.focus(field)
        _ = surface.keyPressed(.return)
        #expect(runs.value == (takes ? 1 : 0))
        #expect(export.items.first?.isDefault == takes)
        // With the keyboard on it, return is its own as for every button.
        surface.focus(export)
        runs.value = 0
        #expect(surface.keyPressed(.return) && runs.value == 1)
    }

    // MARK: A title that runs a command

    @Test func aTitleRunsItsCommandAndTheRestOfTheBarMovesTheWindow() throws {
        let (can, runs) = (Value(true), Value(0))
        let book = CommandBook {
            [
                Command(
                    "go.start", name: "Go to Start", keys: [.command("0")], hint: "Shows the start page.", when: can
                ) {
                    runs.value += 1
                }
            ]
        }
        let surface = show(paged(Value("edit", undo: false)), book: book)
        let title = try #require(find(TitleNode.self, in: surface.root))
        let text = try #require(find(TextNode.self, in: title))
        let bare = show(window())
        let usual = try #require(find(TextNode.self, in: bare.root))
        #expect(text.frame == usual.frame, "the title stands where it always does: \(text.frame), \(usual.frame)")
        #expect(title.frame.height >= look.theme[.sizeTarget])
        // To a screen reader a button, with the command's name; and by pointer, by key and by a press of a screen reader.
        let item = try #require(title.items.first)
        guard case .button = item.role else { return #expect(Bool(false), "\(item.role)") }
        #expect(item.name == "Go to Start" && !item.isOff && title.items.count == 1)
        #expect(
            title.told(at: nil) == Told(name: "Go to Start", key: .command("0"), line: "Shows the start page."))
        #expect(surface.keyPressed(.tab) && surface.focused === title)
        #expect(surface.keyPressed(.space) && surface.keyPressed(.return) && runs.value == 2)
        click(surface, at: middle(title.frame))
        #expect(runs.value == 3)
        item.press?()
        #expect(runs.value == 4)
        // Off, it is a title like any other: no button, no stop of the keyboard, and it moves the window.
        #expect(surface.pointerDown(at: middle(title.frame)))
        surface.pointerUp(at: middle(title.frame))
        can.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(title.items.isEmpty && title.told(at: nil) == nil && text.frame == usual.frame)
        #expect(!surface.pointerDown(at: middle(title.frame)))
        surface.pointerUp(at: middle(title.frame))
        surface.focus(nil)
        #expect(surface.keyPressed(.tab) && surface.focused !== title && runs.value == 5)
    }

    // A command the app does not have leaves the title a title.
    @Test func aTitleWithoutItsCommandIsATitle() throws {
        let surface = show(paged(Value("edit", undo: false)))
        #expect(try #require(find(TitleNode.self, in: surface.root)).items.isEmpty)
    }

    /// The lines of the menu that is open: its name, its mark and the word at its end.
    private func lines(_ surface: Surface) -> [String] {
        surface.layoutSubtreeIfNeeded()
        guard let menu = (surface.overlay as? MenuStack)?.menus.last else { return [] }
        return menu.items.map { "\($0.name): \(withoutPlace($0.value))" }
    }

    private func choose(_ name: String, _ surface: Surface) throws {
        let menu = try #require((surface.overlay as? MenuStack)?.menus.last)
        let item = try #require(menu.items.first { $0.name == name })
        let press = try #require(item.press)
        press()
        surface.layoutSubtreeIfNeeded()
    }

    private func openLayout(_ surface: Surface) throws {
        let button = try #require(find(LayoutButtonNode.self, in: surface.root))
        click(surface, at: middle(button.frame))
        #expect(button.isOpen)
    }

    /// A part that counts how often it is made.
    private struct Counted: Part {
        final class Made { var count = 0 }
        let made: Made
        var body: any Part {
            made.count += 1
            return Text("made")
        }
    }

    // SPEC 15: "A part is created when first shown. A workspace that was never opened costs nothing." Nothing of it
    // is made at the start, nor by what lists the workspaces and their panels, until it is opened itself. The
    // same for a panel behind another tab.
    @Test func aWorkspaceThatWasNeverOpenedHasMadeNothing() throws {
        let (shown, behind, unopened) = (Counted.Made(), Counted.Made(), Counted.Made())
        let watched = Value("a")
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Tabs {
                            Panel("stage") { Counted(made: shown) }
                            Panel("motion") { Counted(made: behind) }
                        }
                    }
                    Workspace("design") {
                        Panel("canvas", note: watched) {
                            Counted(made: unopened)
                            Text(watched)
                        }
                    }
                }
            })
        #expect(shown.count == 1 && behind.count == 0 && unopened.count == 0)
        #expect(watched.watcherCount == 0)
        try openLayout(surface)
        surface.keyPressed(.escape)
        surface.layoutSubtreeIfNeeded()
        look.choose(.pinned("light"))
        surface.layoutSubtreeIfNeeded()
        #expect(shown.count == 1 && behind.count == 0 && unopened.count == 0)
        let desk = try #require(surface.desk?.desk)
        #expect(desk.show("design"))
        surface.layoutSubtreeIfNeeded()
        #expect(unopened.count == 1 && behind.count == 0 && watched.watcherCount > 0)
    }

    // "A workspace is a named arrangement of panels." The panels fill the window between the title bar and the status
    // line, and no layer lies over them that the user did not ask for.
    @Test func theWorkspaceThatShowsIsBuiltFromItsArrangement() throws {
        let surface = show(window())
        let desk = try #require(surface.desk)
        #expect(desk.panels.map(\.panel.id) == ["kinds", "themes", "stage", "parts"])
        #expect(shape(surface) == "[[kinds / themes] | stage+motion | parts]")
        #expect(desk.frame.minX == 0 && Double(desk.frame.width) == 800)
        #expect(Double(desk.frame.minY) == look.theme[.sizeBar])
        let (kinds, themes, stage, parts) = (
            try panel("kinds", surface), try panel("themes", surface), try panel("stage", surface),
            try panel("parts", surface)
        )
        #expect(kinds.frame.minX == 0 && themes.frame.minY >= kinds.frame.maxY && themes.frame.minX == 0)
        #expect(stage.frame.minX >= kinds.frame.maxX && parts.frame.minX >= stage.frame.maxX)
        #expect(Double(parts.frame.maxX) == 800)
        // Shares of 1, 3 and 1.
        #expect(abs(stage.frame.width - 3 * kinds.frame.width) < 4)
        #expect(surface.overlay == nil)
        // The layout button is in the title bar, right before the workspace tabs.
        let button = try #require(find(LayoutButtonNode.self, in: surface.root))
        let tabs = try #require(find(WorkspaceTabsNode.self, in: surface.root))
        #expect(button.frame.maxX <= tabs.frame.minX && tabs.frame.maxX > 780)
        #expect(Double(button.frame.maxY) <= look.theme[.sizeBar])
    }

    /// Compares what the window's own layers hold with the window drawn anew.
    private func compare(_ surface: Surface, after what: String) throws {
        surface.drawNow()
        let image = try #require(surface.picture())
        let (layers, whole) = (try held(by: surface, ground: look.theme[.bg].cgColor), try #require(Picture(image)))
        let off = layers.pixelsOff(from: whole)
        #expect(off == 0, "\(what): \(off ?? -1) pixels")
    }

    // SPEC 15: "Only watchers redraw", and all that changed is drawn: after a switch the window's own layers hold what the
    // window shows, with nothing of the workspace before, also in a scrolled area, a mover and a workspace in a panel.
    @Test func afterASwitchTheLayersHoldTheNewWorkspaceAlone() throws {
        struct Line: CustomPart {
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }
            func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "line") }
            var movers: [Mover] {
                [
                    Mover(
                        Value(20.0), box: { at, size, _ in CGRect(x: at, y: 0, width: 2, height: size.height) },
                        draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
                ]
            }
        }
        let window = Window("app") {
            Workspaces {
                Workspace("edit") {
                    Split {
                        Panel("long") { Scroll { Column { for row in 0..<200 { Text("row \(row)") } } } }
                        Panel("line") { Line() }
                        Panel("inner") {
                            Scroll {
                                Column {
                                    Tabs {
                                        Panel("one") { Text("first") }
                                        Panel("two") { Text("second") }
                                    }
                                    for row in 0..<200 { Text("under \(row)") }
                                }
                            }
                        }
                    }
                }
                Workspace("design") { Panel("canvas") { Text("drawing") } }
            }
        }
        let surface = show(window)
        let desk = try #require(surface.desk?.desk)
        surface.drawNow()
        for name in ["design", "edit", "design", "edit"] {
            #expect(desk.show(name))
            try compare(surface, after: name)
        }
        // A set of tabs in an area that scrolls, so it stands on that area's own layers, built anew by itself.
        let inner = try #require(find(DeskNode.self, in: panel("inner", surface).body))
        for tab in ["two", "one"] {
            inner.desk.change { $0.bringToFront(tab) }
            #expect(find(PanelNode.self, in: inner)?.panel.id == tab)
            try compare(surface, after: tab)
        }
    }

    // CONTROLS, "True of every control": "Its focus ring is `line.focus` in `color.focus`, outside its edge." A part
    // that lies at the window's edge or wall to wall with the next part has its ring just inside its edge, where
    // nothing cuts it. A panel's bar is such a part.
    @Test func theRingOfAPanelsTitleIsNotCutByTheWindowsEdge() throws {
        let surface = show(window())
        surface.layoutSubtreeIfNeeded()
        for held in try #require(surface.desk?.panels) {
            let bar = held.bar
            #expect(bar.frame.contains(bar.ring(in: surface.look.theme)))
            #expect(surface.bounds.contains(bar.ring(in: surface.look.theme)))
        }
    }

    // "Tabs: only the front one is shown and only it does work." "Keys: left and right change the front
    // tab. Pointer: click to bring to front." "Spoken: 'stage, tab, 1 of 2, selected'."
    @Test func panelsStackedAsTabsShowTheOneInFront() throws {
        let surface = show(window())
        func spoken(_ bar: PanelBarNode) -> [String] {
            bar.items.map { item in
                guard case .tab(let place, let count, let selected) = item.role else { return item.name }
                return "\(item.name), tab, \(place) of \(count)" + (selected ? ", selected" : "")
            }
        }
        // No panel is held on to here: a panel that left the window is let go of.
        #expect(
            try spoken(panel("stage", surface).bar) == [
                "stage, tab, 1 of 2, selected", "motion, tab, 2 of 2", "Fold stage",
            ])
        #expect(watched.watcherCount == 1)
        click(surface, at: try grip("motion", surface))
        #expect(surface.desk?.panels.map(\.panel.id) == ["kinds", "themes", "motion", "parts"])
        #expect(
            try spoken(panel("motion", surface).bar) == [
                "stage, tab, 1 of 2", "motion, tab, 2 of 2, selected", "Fold motion",
            ])
        #expect(try find(TextNode.self, in: panel("motion", surface).body) != nil)
        // The panel behind does no work.
        #expect(watched.watcherCount == 0)
        // The keyboard is on the bar of tabs. After the click left is no key of the bar, and reached by a key it brings the
        // first to the front again.
        #expect(try surface.focused === panel("motion", surface).bar)
        #expect(try !surface.keyPressed(.left) && surface.focused === panel("motion", surface).bar)
        try surface.focus(panel("motion", surface).bar)
        #expect(surface.keyPressed(.left))
        #expect(try surface.focused === panel("stage", surface).bar && watched.watcherCount == 1)
        #expect(surface.keyPressed(.right) && surface.desk?.panels.contains { $0.panel.id == "motion" } == true)
    }

    // "Move a panel: drag its title to another edge or onto another panel." "Stack panels as tabs: drop one title
    // onto another; drag the tab out." A panel dropped on an edge goes beside, on the middle it becomes a tab, and
    // outside it becomes a window.
    @Test func aPanelIsDraggedByItsTitle() throws {
        var floated: [Window] = []
        let surface = show(window()) { floated.append($0) }
        let desk = try #require(surface.desk)
        var stage = try panel("stage", surface).frame
        // Over the left quarter of the stage: beside it. The mark shows where, and escape gives it up.
        try drag("parts", to: CGPoint(x: stage.minX + 20, y: stage.midY), on: surface, letGo: false)
        #expect(desk.aim == .beside("stage", .left))
        let mark = try #require(find(DropMarkNode.self, in: desk))
        #expect(mark.frame.minX == stage.minX && abs(mark.frame.width - stage.width / 2) < 1)
        // The drop mark is the one thing over the content now, and it is gone with the drag.
        #expect(surface.layersOver == ["drop"])
        #expect(surface.keyPressed(.escape) && desk.aim == nil && find(DropMarkNode.self, in: desk) == nil)
        #expect(surface.layersOver.isEmpty)
        surface.pointerUp(at: CGPoint(x: stage.minX + 20, y: stage.midY))
        #expect(shape(surface) == "[[kinds / themes] | stage+motion | parts]")
        try drag("parts", to: CGPoint(x: stage.minX + 20, y: stage.midY), on: surface)
        #expect(shape(surface) == "[[kinds / themes] | parts | stage+motion]")
        #expect(try surface.focused === panel("parts", surface).head)
        // On the middle of another panel: a tab, in front.
        try drag("parts", to: middle(try panel("themes", surface).frame), on: surface)
        #expect(shape(surface) == "[[kinds / themes+parts] | stage+motion]")
        #expect(desk.panels.map(\.panel.id) == ["kinds", "parts", "stage"])
        // The tab is dragged out, to the bottom edge of the workspace.
        try drag("parts", to: CGPoint(x: desk.frame.midX, y: desk.frame.maxY - 4), on: surface)
        #expect(shape(surface) == "[[[kinds / themes] | stage+motion] / parts]")
        // A panel is not dropped on itself.
        try drag("parts", to: middle(try panel("parts", surface).frame), on: surface)
        #expect(shape(surface) == "[[[kinds / themes] | stage+motion] / parts]")
        // A tab that is dropped beside its own stack leaves it.
        stage = try panel("stage", surface).frame
        try drag("motion", to: CGPoint(x: stage.maxX - 20, y: stage.midY), on: surface)
        #expect(shape(surface) == "[[[kinds / themes] | stage | motion] / parts]")
        // Out of the window it floats, in a window of its own that is open while its value says so.
        try drag("motion", to: CGPoint(x: -40, y: 200), on: surface)
        #expect(now(surface).floating == ["motion"] && !desk.panels.contains { $0.panel.id == "motion" })
        #expect(floated.map(\.title) == ["motion"] && floated.first?.shown?.value == true)
        #expect(floated.first?.kind == .tool)
        // The layout menu says where it is, and choosing it asks for its window again: it comes to the front.
        var asked = 0
        let watch = floated.first?.shown?.watch { asked += 1 }
        try openLayout(surface)
        #expect(lines(surface).contains("motion: in its own window"))
        try choose("motion", surface)
        #expect(asked == 1 && now(surface).hidden.isEmpty && floated.first?.shown?.value == true)
        _ = watch
        // Closed by its own button it is hidden, and the layout menu has it.
        floated.first?.shown?.value = false
        #expect(now(surface).hidden == ["motion"])
        try openLayout(surface)
        #expect(lines(surface).contains("motion: hidden"))
        try choose("motion", surface)
        // The same window opens again: a panel has one window, however often it floats.
        #expect(now(surface).hidden.isEmpty && floated.count == 1 && floated.first?.shown?.value == true)
        // "Dock" brings it back where it stood.
        desk.desk.setFloating("motion", false)
        #expect(floated.first?.shown?.value == false && now(surface).hidden.isEmpty)
        #expect(shape(surface) == "[[[kinds / themes] | stage | motion] / parts]")
        #expect(desk.panels.contains { $0.panel.id == "motion" })
    }

    // A folded or hidden panel does no work. SPEC 8: "Its parts are not laid out, not drawn, and their values are not
    // watched." A panel that floats is shown, in a window of its own: it works there, once.
    @Test func aHiddenPanelWatchesNothingAndAFloatingOneWatchesOnce() throws {
        var floated: [Window] = []
        let surface = show(window()) { floated.append($0) }
        #expect(watched.watcherCount == 1)
        surface.menuAsked(at: try grip("stage", surface))
        surface.layoutSubtreeIfNeeded()
        try choose("Hide", surface)
        surface.layoutSubtreeIfNeeded()
        #expect(now(surface).hidden == ["stage"] && watched.watcherCount == 0)
        #expect(surface.desk?.panels.contains { $0.panel.id == "stage" } == false)
        try openLayout(surface)
        try choose("stage", surface)
        surface.layoutSubtreeIfNeeded()
        #expect(now(surface).hidden.isEmpty && watched.watcherCount == 1)

        surface.menuAsked(at: try grip("stage", surface))
        surface.layoutSubtreeIfNeeded()
        try choose("Float", surface)
        surface.layoutSubtreeIfNeeded()
        // The main window lets go of it; the window it floats in is the one place that watches.
        #expect(now(surface).floating == ["stage"] && watched.watcherCount == 0)
        let own = show(try #require(floated.first))
        #expect(watched.watcherCount == 1)
        own.adopt(Column {}.build())
        surface.desk?.desk.setFloating("stage", false)
        surface.layoutSubtreeIfNeeded()
        #expect(watched.watcherCount == 1)
    }

    // "Stack panels as tabs: drop one title onto another." A title is a tab's place, at any point of it;
    // a tab let go on the bar of its own stack stays in it.
    @Test func aTitleDroppedOnATitleStacksAsATab() throws {
        let surface = show(window())
        var bar = try panel("kinds", surface).bar.frame
        try drag("parts", to: CGPoint(x: bar.minX + 30, y: bar.midY), on: surface)
        #expect(shape(surface) == "[[kinds+parts / themes] | stage+motion]")
        bar = try panel("themes", surface).bar.frame
        try drag("motion", to: CGPoint(x: bar.maxX - 8, y: bar.minY + 2), on: surface)
        #expect(shape(surface) == "[[kinds+parts / themes+motion] | stage]")
        bar = try panel("motion", surface).bar.frame
        try drag("motion", to: CGPoint(x: bar.minX + 12, y: bar.midY), on: surface)
        #expect(shape(surface) == "[[kinds+parts / themes+motion] | stage]")
    }

    // "A menu with move, float, hide and help." "Hide a panel: 'hide' in its menu; the layout menu lists every panel
    // with a tick." Everything hidden is listed in the layout menu.
    @Test func thePanelsMenuHidesItAndTheLayoutMenuBringsItBack() throws {
        let surface = show(window())
        let before = try panel("parts", surface).frame
        surface.menuAsked(at: try grip("parts", surface))
        surface.layoutSubtreeIfNeeded()
        #expect(lines(surface) == ["Move To: ", "Float: ", "Hide: "])
        try choose("Hide", surface)
        #expect(surface.overlay == nil && now(surface).hidden == ["parts"])
        #expect(surface.desk?.panels.map(\.panel.id) == ["kinds", "themes", "stage"])
        #expect(shape(surface) == "[[kinds / themes] | stage+motion | parts]")
        try openLayout(surface)
        #expect(
            lines(surface) == [
                "kinds: shown", "themes: shown", "stage: shown", "motion: shown", "parts: hidden",
                "Save This Arrangement: ", "Reset This Workspace: ",
            ])
        try choose("parts", surface)
        #expect(now(surface).hidden.isEmpty)
        #expect(try panel("parts", surface).frame == before)
    }

    // A panel can start hidden: listed without a tick, brought back by the menu or by the value that names the panel in
    // front, hidden again by a reset. Outside workspaces nothing would bring it back, so there it shows.
    @Test func aPanelThatStartsHiddenComesBackByTheMenuAndByItsName() throws {
        let front = Value("", undo: false)
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Panel("stage") { Text("the stage") }
                            Area("why", share: 0.25) {
                                Tabs(front: front) { Panel("reasons", hidden: true) { Text("why") } }
                            }
                        }
                    }
                }
            })
        func seen() -> [String]? { surface.desk?.panels.map(\.panel.id) }
        #expect(seen() == ["stage"] && front.value.isEmpty)
        try openLayout(surface)
        #expect(lines(surface).prefix(2) == ["stage: shown", "reasons: hidden"])
        try choose("reasons", surface)
        #expect(seen() == ["stage", "reasons"] && front.value == "reasons")
        let wide = try panel("reasons", surface).frame.width / (panel("stage", surface).frame.width)
        #expect(abs(wide - 0.25) < 0.01, "it has the share the app gave it: \(wide)")
        surface.desk?.desk.resetOrUndo()
        #expect(seen() == ["stage"] && front.value.isEmpty)
        front.value = "reasons"
        surface.layoutSubtreeIfNeeded()
        #expect(seen() == ["stage", "reasons"])

        let alone = show(
            Window("tabs") {
                Tabs {
                    Panel("one", hidden: true) { Text("1") }
                    Panel("two") { Text("2") }
                }
            })
        #expect(find(DeskNode.self, in: alone.root)?.panels.map(\.panel.id) == ["one"])
    }

    // An app hides a panel and brings it back with its `shown`, which is told as well when the user does either.
    @Test func anAppHidesAPanelAndBringsItBack() throws {
        let (front, steps) = (Value("", undo: false), Value(false, undo: false))
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Panel("stage") { Text("the stage") }
                            Tabs(front: front) {
                                Panel("media") { Text("clips") }
                                Panel("first steps", shown: steps) { Text("one") }
                            }
                        }
                    }
                    Workspace("sound") { Panel("mixer") { Text("faders") } }
                }
            })
        let desk = try #require(surface.desk?.desk)
        func seen() -> [String]? { surface.desk?.panels.map(\.panel.id) }
        #expect(seen() == ["stage", "media"] && now(surface).hidden == ["first steps"], "false from the start: hidden")
        steps.value = true
        #expect(seen() == ["stage", "first steps"] && front.value == "first steps")
        steps.value = false
        #expect(seen() == ["stage", "media"] && front.value == "media" && now(surface).hidden == ["first steps"])
        #expect(shape(surface) == "[stage | media+first steps]", "it keeps its place")
        // The user does either.
        desk.setHidden("first steps", false)
        #expect(steps.value)
        desk.setHidden("first steps", true)
        #expect(!steps.value)
        front.value = "first steps"
        #expect(steps.value && seen() == ["stage", "first steps"])
        desk.resetOrUndo()
        #expect(!steps.value && seen() == ["stage", "media"])
        // From another workspace: it is there when its own shows.
        desk.show("sound")
        steps.value = true
        #expect(seen() == ["mixer"])
        desk.show("edit")
        #expect(seen() == ["stage", "first steps"])
    }

    // "A shown panel has a tick, a folded one a dash and the word 'folded', a hidden one no mark." "The
    // button stays lit while the menu is open, and the menu closes from the same button." "Spoken: 'layout,
    // menu button', then 'history, hidden', 'mixer, folded', 'media, shown'."
    @Test func theLayoutMenuListsEveryPanelWithItsState() throws {
        let surface = show(window())
        let themes = try panel("themes", surface)
        themes.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(now(surface).folded == ["themes"])
        let button = try #require(find(LayoutButtonNode.self, in: surface.root))
        #expect(button.items.first?.name == "Layout")
        if case .menuButton(let open)? = button.items.first?.role {
            #expect(!open)
        } else {
            Issue.record("no menu button")
        }
        click(surface, at: middle(button.frame))
        #expect(button.isOpen)
        #expect(lines(surface).prefix(3) == ["kinds: shown", "themes: folded", "stage: shown"])
        // The same button closes it, and a press on it while the menu is open opens no second one.
        click(surface, at: middle(button.frame))
        #expect(!button.isOpen && surface.overlay == nil)
        // The hint of the button, for the status line.
        #expect(button.told(at: nil)?.line == "Tick a panel to show it. Every hidden panel is listed here.")
        // By command.
        #expect(surface.commands?.run(Desk.layout, on: surface) == true && button.isOpen)
    }

    // CONTROLS, "Layout menu": "Commands that the app adds stand at the end, under a divider, as the lines of any menu."
    @Test func theAppsOwnCommandsStandAtTheEndOfTheLayoutMenu() throws {
        let (isEasy, canGo, ran) = (Value(false), Value(true), Value(0))
        let book = CommandBook {
            [
                Command(
                    "view.easy", name: "Easy Mode", key: .command("e"), hint: "Shows less.", offHint: "Not now.",
                    when: canGo, on: isEasy
                ) {
                    ran.value += 1
                }
            ]
        }
        func shown(_ menu: Menu?) throws -> Surface {
            let spaces = Workspaces { Workspace("edit") { Panel("stage") { Text("picture") } } }
            let surface = show(Window("app") { menu.map { spaces.layoutMenu(adding: $0) } ?? spaces }, book: book)
            try openLayout(surface)
            return surface
        }
        func rows(_ surface: Surface) -> [MenuRow] { (surface.overlay as? MenuStack)?.menus.last?.rows ?? [] }

        // Without the call, with an empty menu and with a command the app does not have, nothing is added, no divider either.
        let usual = lines(try shown(nil))
        #expect(usual.last == "Reset This Workspace: ")
        for menu in [Menu([]), Menu(["view.gone"]), Menu([.divider])] {
            let surface = try shown(menu)
            #expect(lines(surface) == usual && rows(surface).last?.isDivider == false)
        }

        let surface = try shown(Menu(["view.gone", "view.easy"]))
        #expect(lines(surface).dropLast() == usual[...] && rows(surface).suffix(2).first?.isDivider == true)
        #expect(rows(surface).last?.name == "Easy Mode" && rows(surface).last?.key == .command("e"))
        #expect(rows(surface).last?.isTicked == false && rows(surface).last?.line?() == "Shows less.")
        try choose("Easy Mode", surface)
        #expect(ran.value == 1 && surface.overlay == nil, "a press runs it and closes the menu")

        // The tick and "off" are those of the command as the menu opens. By key too: up goes to the last line that can be chosen.
        isEasy.value = true
        try openLayout(surface)
        #expect(rows(surface).last?.isTicked == true)
        #expect(surface.keyPressed(.up) && surface.keyPressed(.return) && ran.value == 2)
        canGo.value = false
        try openLayout(surface)
        #expect(rows(surface).last?.isOff == true && rows(surface).last?.line?() == "Not now.")
    }

    // "A reset can be undone from the same menu item, which reads 'undo reset' until the layout changes
    // again. This undo belongs to the layout menu, apart from the app's history."
    @Test func aResetIsUndoneFromTheSameLine() throws {
        let surface = show(window())
        let desk = try #require(surface.desk?.desk)
        try openLayout(surface)
        // Nothing to reset yet.
        #expect(surface.desk.map { _ in desk.layoutEntries(look: look).last?.row.isOff } == true)
        surface.closeOverlay()
        desk.change { $0.put("parts", at: .left) }
        try openLayout(surface)
        #expect(lines(surface).last == "Reset This Workspace: ")
        try choose("Reset This Workspace", surface)
        #expect(shape(surface) == "[[kinds / themes] | stage+motion | parts]")
        try openLayout(surface)
        #expect(lines(surface).last == "Undo Reset: ")
        try choose("Undo Reset", surface)
        #expect(shape(surface) == "[parts | [kinds / themes] | stage+motion]")
        // After a reset, a change of the layout ends the undo.
        desk.resetOrUndo()
        desk.fold("kinds", true)
        #expect(!desk.canUndoReset)
        #expect(desk.layoutEntries(look: look).last?.row.name == "Reset This Workspace")
    }

    // "The saved arrangements, 'save this arrangement'."
    @Test func anArrangementIsKeptUsedAndTakenOffTheList() throws {
        let surface = show(window())
        let desk = try #require(surface.desk?.desk)
        desk.change { $0.put("parts", at: .left) }
        try openLayout(surface)
        try choose("Save This Arrangement", surface)
        #expect(surface.keyPressed(.return))
        surface.layoutSubtreeIfNeeded()
        try openLayout(surface)
        // The arrangement on screen is the kept one: it has the tick, and the same line takes it off again.
        #expect(
            lines(surface).suffix(3) == ["Arrangement 1: ticked", "Remove Arrangement 1: ", "Reset This Workspace: "])
        surface.closeOverlay()
        desk.resetOrUndo()
        try openLayout(surface)
        #expect(lines(surface).suffix(3) == ["Arrangement 1: ", "Save This Arrangement: ", "Undo Reset: "])
        try choose("Arrangement 1", surface)
        #expect(shape(surface) == "[parts | [kinds / themes] | stage+motion]")
        try openLayout(surface)
        try choose("Remove Arrangement 1", surface)
        #expect(desk.saved.isEmpty)
    }

    // Finding 123 (b): "save this arrangement" asks for a name, and the next number stands in the field.
    @Test func anArrangementIsKeptUnderANameOfOnesOwn() throws {
        let surface = show(window())
        let desk = try #require(surface.desk?.desk)
        let button = try #require(find(LayoutButtonNode.self, in: surface.root))
        func type(_ text: String) throws {
            let editor = try #require(surface.editor)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        func open() throws -> NamingNode {
            try openLayout(surface)
            try choose("Save This Arrangement", surface)
            return try #require((surface.overlay as? MenuStack)?.naming)
        }
        desk.change { $0.put("parts", at: .left) }
        // Beside its button, with the number selected and the keyboard in the field.
        var naming = try open()
        #expect(surface.layersOver == ["menu"] && surface.focused === naming.controls[0])
        #expect(surface.editor?.string == "Arrangement 1" && surface.editor?.selectedRange().length == 13)
        #expect(surface.bounds.contains(naming.frame) && naming.frame.minY >= button.frame.maxY - 1)
        #expect((surface.overlay as? MenuStack)?.menus.allSatisfy { !$0.frame.intersects(naming.frame) } == true)
        // Escape keeps nothing, and the keyboard is on the button again.
        #expect(surface.keyPressed(.escape) && surface.overlay == nil && desk.saved.isEmpty)
        #expect(surface.focused === button)
        // Without a name it says so and stays, by return and by its button alike.
        naming = try open()
        try type("  ")
        #expect(surface.keyPressed(.return) && naming.surface === surface)
        let field = try #require(naming.controls[0] as? EntryNode)
        #expect(field.problem == "Type a name.")
        #expect(surface.keyPressed(.tab) && surface.focused === naming.controls[1])
        #expect(surface.keyPressed(.space) && naming.surface === surface && surface.focused === field)
        try type(" logging ")
        #expect(surface.keyPressed(.return) && surface.overlay == nil)
        #expect(desk.saved.map(\.name) == ["logging"] && surface.focused === button)
        #expect(surface.commands?.find("view.arrangement.edit.logging")?.name == "logging in edit")
        // The same name again is refused, whatever its capitals. A press beside it closes it.
        desk.resetOrUndo()
        surface.layoutSubtreeIfNeeded()
        naming = try open()
        #expect(surface.editor?.string == "Arrangement 1")
        try type("Logging")
        #expect(surface.keyPressed(.keypadEnter) && naming.surface === surface)
        #expect((naming.controls[0] as? EntryNode)?.problem?.hasPrefix("Another arrangement") == true)
        try type(String(repeating: "a", count: TokenNames.longestName + 1))
        #expect(surface.keyPressed(.return) && naming.surface === surface)
        #expect((naming.controls[0] as? EntryNode)?.problem?.hasPrefix("A name has at most") == true)
        // Another line of the menu is chosen past it: the field goes with the keyboard, and the line does its work.
        try choose("Undo Reset", surface)
        #expect(surface.overlay == nil && surface.focused === button && surface.editor?.string != "a")
        desk.resetOrUndo()
        surface.layoutSubtreeIfNeeded()
        naming = try open()
        click(surface, at: CGPoint(x: 5, y: surface.bounds.maxY - 5))
        #expect(surface.overlay == nil && desk.saved.count == 1)
        try openLayout(surface)
        try choose("logging", surface)
        #expect(shape(surface) == "[parts | [kinds / themes] | stage+motion]")
    }

    // "Workspaces sit as tabs in the title bar. Each keeps its own arrangement." "The current one is filled
    // with `color.solid` and bold." "Keys: a command per workspace, and 'next workspace'." "Spoken: 'design,
    // tab, 2 of 3, selected'."
    @Test func workspacesAreTabsInTheTitleBar() throws {
        let current = Value("edit", undo: false)
        let surface = show(window(current: current))
        let tabs = try #require(find(WorkspaceTabsNode.self, in: surface.root))
        func spoken() -> [String] {
            tabs.items.map { item in
                guard case .tab(let place, let count, let selected) = item.role else { return "?" }
                return "\(item.name), tab, \(place) of \(count)" + (selected ? ", selected" : "")
            }
        }
        #expect(spoken() == ["edit, tab, 1 of 2, selected", "design, tab, 2 of 2"])
        surface.desk?.desk.change { $0.put("parts", at: .left) }
        let box = tabs.boxes[1].offsetBy(dx: tabs.frame.minX, dy: tabs.frame.minY)
        click(surface, at: middle(box))
        #expect(current.value == "design" && surface.desk?.panels.map(\.panel.id) == ["canvas"])
        #expect(spoken() == ["edit, tab, 1 of 2", "design, tab, 2 of 2, selected"])
        let image = try #require(surface.picture())
        let solid = look.theme[.solid]
        // Five points in: the click brought the keyboard too, and the ring's line stands between two and four.
        #expect(
            try #require(Picture(image)).pixel(Int(box.minX * 2) + 10, Int(box.minY * 2) + 10)
                == [solid.red, solid.green, solid.blue, solid.alpha].map { UInt8(($0 * 255).rounded()) })
        // The parts of the workspace that left are let go of.
        #expect(watched.watcherCount == 0)
        // A command for each workspace, with its key and a tick while it shows; and "next workspace".
        let book = try #require(surface.commands)
        #expect(book.find("view.workspace.edit")?.name == "Workspace edit")
        #expect(book.find("view.workspace.design")?.on?.value == true)
        #expect(surface.keyPressed(Key("1", [.option, .shift])) && current.value == "edit")
        // Each workspace kept its own arrangement.
        #expect(shape(surface) == "[parts | [kinds / themes] | stage+motion]")
        #expect(book.run(Desk.next, on: surface) && current.value == "design")
        #expect(book.run(Desk.next, on: surface) && current.value == "edit")
        // By keyboard on the tabs: right and left.
        surface.focus(tabs)
        #expect(surface.keyPressed(.right) && current.value == "design")
        #expect(surface.keyPressed(.left) && current.value == "edit")
    }

    // "Arrangements are saved as readable text in the settings file, by panel id. A panel id that no longer
    // exists is skipped; a new panel appears at its default place."
    @Test func eachWorkspaceKeepsItsArrangementInTheSettings() throws {
        var kept: (current: String?, spaces: [String: Desk.Kept]) = (nil, [:])
        let store = Desk.Store {
            kept
        } write: {
            kept = ($0, $1)
        }
        let surface = show(window(), store: store)
        let desk = try #require(surface.desk?.desk)
        // As the app wrote it, nothing is kept.
        desk.fold("kinds", true)
        desk.fold("kinds", false)
        #expect(kept.spaces["edit"]?.now == nil)
        desk.change { $0.stack("parts", on: "kinds") }
        desk.saveOrRemove()
        desk.show("design")
        #expect(kept.current == "design" && kept.spaces["edit"]?.now == desk.spaces[0].now)
        #expect(kept.spaces["edit"]?.saved?.map(\.name) == ["Arrangement 1"] && kept.spaces["design"]?.now == nil)
        // The next start: the same workspace shows, with its panels where they were.
        let again = show(window(), store: store)
        #expect(again.desk?.desk.current.value == "design")
        again.desk?.desk.show("edit")
        again.layoutSubtreeIfNeeded()
        #expect(shape(again) == "[[kinds+parts / themes] | stage+motion]")
        #expect(again.desk?.desk.saved.count == 1)
        // A kept arrangement with a panel the app no longer has, and without one it has now.
        var old = Arrangement(root: .init(tabs: ["stage", "gone"], front: "gone"))
        old.hidden = ["gone"]
        kept = ("edit", ["edit": Desk.Kept(now: old, saved: nil)])
        let fitted = show(window(), store: store)
        #expect(Set(now(fitted).ids) == ["kinds", "themes", "stage", "motion", "parts"])
        #expect(now(fitted).hidden.isEmpty && shape(fitted).contains("stage+motion"))
        // A file that this library could not have written is passed over.
        kept = ("nothing", ["edit": Desk.Kept(now: Arrangement(root: .init(tabs: ["stage", "stage"])), saved: nil)])
        let passed = show(window(), store: store)
        #expect(shape(passed) == "[[kinds / themes] | stage+motion | parts]")
        #expect(passed.desk?.desk.current.value == "edit")
    }

    // SPEC 7: "A command added later, such as a saved arrangement with its own key, appears in the menu bar,
    // command search and the shortcuts editor at once." SPEC 8: the layout menu's lines are commands.
    @Test func eachKeptArrangementHasACommand() throws {
        var kept: (current: String?, spaces: [String: Desk.Kept]) = (nil, [:])
        let store = Desk.Store {
            kept
        } write: {
            kept = ($0, $1)
        }
        let surface = show(window(), store: store)
        let (desk, book) = (try #require(surface.desk?.desk), try #require(surface.commands))
        let id = "view.arrangement.edit.Arrangement 1"
        #expect(book.find(id) == nil)
        desk.change { $0.put("parts", at: .left) }
        desk.saveOrRemove()
        let command = try #require(book.find(id))
        #expect(command.name == "Arrangement 1 in edit" && command.group == "view")
        // From another workspace and another arrangement, the command shows its workspace with it.
        desk.resetOrUndo()
        desk.show("design")
        #expect(book.run(id, on: surface) && desk.current.value == "edit")
        surface.layoutSubtreeIfNeeded()
        #expect(shape(surface) == "[parts | [kinds / themes] | stage+motion]")
        // The next start has the command of each arrangement the settings kept.
        let again = show(window(), store: store)
        #expect(again.commands?.find(id) != nil)
        // Removed from the layout menu, the arrangement takes its command with it.
        desk.saveOrRemove()
        #expect(book.find(id) == nil && desk.saved.isEmpty)
    }

    /// Gives the first kept arrangement of "edit" a key of the user's and presses it from another arrangement.
    private func pressKeyOfKept(on surface: Surface) throws -> String {
        let (desk, book) = (try #require(surface.desk?.desk), try #require(surface.commands))
        let id = "view.arrangement.edit.Arrangement 1"
        let key = Key("9", [.command, .option])
        if book.keys(of: id) != [key] { book.shortcuts.assign([key], to: id, among: book.all, book.resolved) }
        desk.show("edit")
        desk.change { $0.put("parts", at: .right) }
        #expect(surface.keyPressed(key))
        surface.layoutSubtreeIfNeeded()
        return shape(surface)
    }

    // SPEC 8: "Each kept arrangement has a command … and it goes when the arrangement is removed", and the
    // commands of workspaces "are about the workspace that stands in the window": a `Tabs` inside one of its
    // panels takes none of them away, at the start, when the panels are built again, or when it is shown.
    @Test func aTabsInsideAPanelLeavesTheCommandsOfTheKeptArrangements() throws {
        var kept: (current: String?, spaces: [String: Desk.Kept]) = (nil, [:])
        let store = Desk.Store {
            kept
        } write: {
            kept = ($0, $1)
        }
        func app() -> Window {
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Panel("outer") {
                                Tabs {
                                    Panel("a") { Text("first") }
                                    Panel("b") { Text("second") }
                                }
                            }
                            Panel("parts") { Text("title bar") }
                        }
                    }
                    Workspace("design") { Panel("canvas") { Text("drawing") } }
                }
            }
        }
        let surface = show(app(), store: store)
        let desk = try #require(surface.desk?.desk)
        desk.change { $0.put("parts", at: .left) }
        desk.saveOrRemove()
        #expect(try pressKeyOfKept(on: surface) == "[parts | outer]")
        desk.show("design")
        #expect(try pressKeyOfKept(on: surface) == "[parts | outer]")
        let again = show(app(), store: store)
        #expect(try pressKeyOfKept(on: again) == "[parts | outer]")
    }

    // The app has one list of commands for all its windows: a window that opens, and what is kept or removed
    // in it, is about its own workspaces.
    @Test func aSecondWindowLeavesTheCommandsOfTheKeptArrangementsOfTheFirst() throws {
        let canvas = Panel("canvas") { Text("drawing") }
        let notes = Panel("notes") { Text("words") }
        let others = [
            Window("second") {
                Tabs {
                    canvas
                    notes
                }
            },
            Window("second") { Workspace("edit.2") { notes } },
            Window("second") {
                Workspaces {
                    Workspace("write") { canvas }
                    Workspace("read") { notes }
                }
            },
        ]
        for other in others {
            let first = show(window())
            let (desk, book) = (try #require(first.desk?.desk), try #require(first.commands))
            desk.change { $0.put("parts", at: .left) }
            desk.saveOrRemove()
            let second = show(other, book: book)
            #expect(try pressKeyOfKept(on: first) == "[parts | [kinds / themes] | stage+motion]")
            let its = try #require(second.desk?.desk)
            let id = "view.arrangement.\(its.current.value).Arrangement 1"
            its.saveOrRemove()
            #expect(book.find(id) != nil)
            #expect(try pressKeyOfKept(on: first) == "[parts | [kinds / themes] | stage+motion]")
            // A window that opens later leaves those that are not in the settings file too.
            _ = show(Window("third") { Tabs { notes } }, book: book)
            #expect(book.find(id) != nil)
            its.saveOrRemove()
            #expect(book.find(id) == nil)
            #expect(try pressKeyOfKept(on: first) == "[parts | [kinds / themes] | stage+motion]")
        }
    }

    // SPEC 15: a part that joins the window and brings no command does not have the menu bar filled again.
    @Test func aTabsThatIsBuiltAgainTellsNobodyThatTheCommandsChanged() throws {
        let surface = show(
            Window("app") {
                Workspace("edit") { Panel("outer") { Tabs { Panel("a") { Text("first") } } } }
            },
            store: Desk.Store {
                (nil, [:])
            } write: { _, _ in
            })
        var told = 0
        let watch = surface.commands?.watch { told += 1 }
        surface.desk?.build()
        #expect(told == 0)
        _ = watch
    }

    // CONTROLS, "Panel": "folded (only its title bar)". In a split from the top down the panels round a
    // folded one have its room, and the line beside it still moves them.
    @Test func aFoldedPanelInAColumnIsAsTallAsItsTitleBar() throws {
        let surface = show(window())
        let (kinds, themes) = (try panel("kinds", surface), try panel("themes", surface))
        let whole = themes.frame.maxY - kinds.frame.minY
        kinds.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(Double(kinds.frame.height) == look.theme[.sizeHead])
        #expect(abs(themes.frame.maxY - kinds.frame.minY - whole) < 1 && themes.frame.height > whole - 40)
        kinds.set(folded: false)
        surface.layoutSubtreeIfNeeded()
        #expect(abs(kinds.frame.height - themes.frame.height) < 2)
    }

    // "Resize: drag the line between two panels." The shares the user gave are a part of the arrangement.
    @Test func aLineThatIsDraggedIsKeptInTheArrangement() throws {
        let surface = show(window())
        // The first line of the outer split: between the side and the middle.
        let line = try #require((surface.desk?.children.first as? SplitNode)?.lines.first)
        let from = middle(line.frame)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: from.x + 80, y: from.y))
        surface.pointerUp(at: CGPoint(x: from.x + 80, y: from.y))
        surface.layoutSubtreeIfNeeded()
        let shares = try #require(now(surface).root?.areas.map(\.share))
        #expect(abs(shares.reduce(0, +) - 5) < 0.001 && shares[0] > 1.3 && shares[1] < 2.7 && abs(shares[2] - 1) < 0.01)
        #expect(try abs(panel("kinds", surface).frame.width - 240) < 2)
    }

    // Every action can be undone. An area that folded for want of room is built again when the room is back: from the
    // arrangement as it is then, with the shares the user gave the split inside it.
    @Test func anAreaThatUnfoldsHasTheSharesTheUserGaveInsideIt() throws {
        let surface = show(window())
        let (kinds, themes) = (try panel("kinds", surface), try panel("themes", surface))
        let line = try #require(find(SplitLineNode.self, in: kinds.parent?.parent))
        let from = middle(line.frame)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: from.x, y: from.y + 80))
        surface.pointerUp(at: CGPoint(x: from.x, y: from.y + 80))
        surface.layoutSubtreeIfNeeded()
        let tall = try panel("kinds", surface).frame.height
        #expect(tall > themes.frame.height + 100)
        // No room for the side: it folds, and its panels are let go.
        surface.setFrameSize(CGSize(width: 260, height: 500))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.desk?.panels.contains { $0.panel.id == "kinds" } == false)
        surface.setFrameSize(CGSize(width: 800, height: 500))
        surface.layoutSubtreeIfNeeded()
        #expect(try abs(panel("kinds", surface).frame.height - tall) < 2)
    }

    // SPEC 5: an area that may fold does so "when the window is too small", the last first; but not the one whose panel
    // was asked for last: what the user or the app asks for shows.
    @Test func theAreaOfThePanelAskedForLastIsTheLastToFold() throws {
        let (past, isFolded) = (Value("source"), Value(false))
        let surface = show(
            Window("app") {
                Workspace("edit") {
                    Split {
                        Area("past", smallest: 200, folds: true) {
                            Tabs(front: past) {
                                Panel("source") { Text("clip") }
                                Panel("history") { Text("steps") }
                            }
                        }
                        Area("stage", smallest: 300) { Panel("stage") { Text("picture") } }
                        Area("form", smallest: 200, folds: true) { Panel("form", folded: isFolded) { Text("size") } }
                    }
                }
            })
        func shown(at width: Double) -> [String] {
            surface.setFrameSize(CGSize(width: width, height: 500))
            surface.layoutSubtreeIfNeeded()
            return surface.desk?.panels.map(\.panel.id) ?? []
        }
        let kept = now(surface)
        #expect(shown(at: 800) == ["source", "stage", "form"])
        // The last first. It says that it is folded, so the app can ask for it; the arrangement keeps it open.
        #expect(shown(at: 600) == ["source", "stage"] && isFolded.value && now(surface) == kept)
        isFolded.value = false
        #expect(shown(at: 600) == ["stage", "form"] && !isFolded.value && past.value.isEmpty)
        #expect(now(surface) == kept)
        // The same for tabs, by their name; the one that has no room says so again.
        past.value = "history"
        #expect(shown(at: 600) == ["history", "stage"] && isFolded.value && past.value == "history")
        // With room for all, all are there and say so.
        #expect(shown(at: 800) == ["history", "stage", "form"] && !isFolded.value && past.value == "history")
        #expect(shown(at: 600) == ["history", "stage"])
        #expect(shown(at: 350) == ["stage"] && past.value.isEmpty && isFolded.value)
        #expect(shown(at: 600) == ["history", "stage"] && past.value == "history")
        // The panels are built again while it has no room still: it says so again, and can be asked for.
        past.value = "source"
        #expect(shown(at: 600) == ["source", "stage"] && isFolded.value)
        isFolded.value = false
        #expect(shown(at: 600) == ["stage", "form"])
        past.value = "history"
        #expect(shown(at: 600) == ["history", "stage"])
        // Asked for by what changes nothing else, as the layout menu's row of a panel that shows already.
        let last = now(surface)
        surface.desk?.desk.setHidden("form", false)
        #expect(shown(at: 600) == ["stage", "form"] && !isFolded.value && now(surface) == last)
    }

    // Editor's finding 206. CONTROLS, "Layout menu": "every panel of the workspace with its state". One whose area folded for
    // want of room is folded, and choosing its row brings it, as "tick a panel to show it" says.
    @Test func thePanelThatFoldedForWantOfRoomIsFoldedInTheLayoutMenuAndOnePressBringsIt() throws {
        let surface = show(
            Window("app") {
                Workspace("edit") {
                    Split {
                        Area("past", smallest: 200, folds: true) {
                            Tabs {
                                Panel("source") { Text("clip") }
                                Panel("history") { Text("steps") }
                            }
                        }
                        Area("stage", smallest: 300) { Panel("stage") { Text("picture") } }
                        Area("form", smallest: 200, folds: true) { Panel("form") { Text("size") } }
                    }
                }
            })
        surface.setFrameSize(CGSize(width: 600, height: 500))
        surface.layoutSubtreeIfNeeded()
        let desk = try #require(surface.desk?.desk)
        func panels() -> [String] { surface.desk?.panels.map(\.panel.id) ?? [] }
        func row(_ id: String) throws -> MenuEntry {
            try #require(desk.layoutEntries(look: look).first { $0.row.name == id })
        }
        func press(_ id: String) throws {
            let run = try #require(try row(id).run)
            run()
            surface.layoutSubtreeIfNeeded()
        }
        #expect(panels() == ["source", "stage"])
        #expect(try !row("form").row.isTicked && row("form").row.isDashed && row("form").row.said == "folded")
        #expect(try row("form").row.note == "folded" && row("source").row.said == "shown")
        try press("form")
        #expect(panels() == ["stage", "form"] && now(surface).hidden.isEmpty)
        #expect(
            try row("form").row.isTicked && row("source").row.said == "folded" && row("history").row.said == "folded")
        // A tab that stood behind another comes to the front.
        try press("history")
        #expect(panels() == ["history", "stage"] && now(surface).hidden.isEmpty)
        // Folded by its arrow before the room went: the press opens it.
        desk.fold("history", true)
        try press("form")
        #expect(panels() == ["stage", "form"])
        try press("source")
        #expect(panels() == ["source", "stage"] && now(surface).folded.isEmpty)
        // One that shows is hidden by its row, as before.
        try press("source")
        #expect(now(surface).hidden == ["source"])
    }

    // SPEC 5, as above, with one `folded` for all tabs of a stack: the desk telling the one in front that it is open is no
    // request for the others.
    @Test func tabsThatShareTheirFoldedAskForNothingWhileTheyAreTold() throws {
        let (areFolded, isFolded) = (Value(false), Value(false))
        let surface = show(
            Window("app") {
                Workspace("edit") {
                    Split {
                        Area("cuts", smallest: 200, folds: true) {
                            Tabs {
                                Panel("map", folded: areFolded) { Text("map") }
                                Panel("numbers", folded: areFolded) { Text("numbers") }
                                Panel("record", folded: areFolded) { Text("record") }
                            }
                        }
                        Area("stage", smallest: 300) { Panel("stage") { Text("picture") } }
                        Area("form", smallest: 200, folds: true) { Panel("form", folded: isFolded) { Text("size") } }
                    }
                }
            })
        let desk = try #require(surface.desk?.desk)
        func shown() -> [String] {
            surface.setFrameSize(CGSize(width: 600, height: 500))
            surface.layoutSubtreeIfNeeded()
            return surface.desk?.panels.map(\.panel.id) ?? []
        }
        #expect(shown() == ["map", "stage"] && isFolded.value)
        desk.change(focus: "form") { _ in }
        #expect(shown() == ["stage", "form"] && desk.asked == "form" && areFolded.value && !isFolded.value)
        // Built again while the stack has no room still.
        surface.desk?.build()
        #expect(shown() == ["stage", "form"] && desk.asked == "form" && areFolded.value)
        // The app's own false is a request still.
        areFolded.value = false
        #expect(shown() == ["map", "stage"] && !areFolded.value && isFolded.value)
    }

    // SPEC 8: "An area of a workspace with a share of 0 that may fold starts folded away, as in a split."
    @Test func anAreaOfAWorkspaceWithAShareOfNothingStartsFoldedAway() throws {
        let surface = show(
            Window("app") {
                Workspace("edit") {
                    Split {
                        Area("side", share: 0, smallest: 120, folds: true) { Panel("kinds") { Text("window") } }
                        Panel("stage") { Text("picture") }
                    }
                }
            })
        #expect(surface.desk?.panels.map(\.panel.id) == ["stage"])
        // The line is there, and brings the area back.
        #expect(find(SplitNode.self, in: surface.desk)?.lines.count == 1)
    }

    // SPEC 8: a workspace arranges its own panels. A `Tabs` inside one of them arranges its own: the window's
    // layout menu and a dragged panel are about the workspace that stands in the window.
    @Test func aWorkspaceLeavesThePanelsOfTabsInsideOneOfItsPanelsAlone() throws {
        let surface = show(
            Window("app") {
                Workspace("edit") {
                    Panel("outer") {
                        Tabs {
                            Panel("a") { Text("first") }
                            Panel("b") { Text("second") }
                        }
                    }
                }
            })
        let desk = try #require(find(DeskNode.self, in: surface.root))
        #expect(surface.desk === desk, "the window's desk is the one that stands in the window")
        // The one panel of a workspace has nowhere else to go: no edge of the workspace takes it.
        #expect(desk.target(for: "outer", at: CGPoint(x: desk.frame.minX + 2, y: desk.frame.midY)) == nil)
    }

    // SPEC 15: "The main thread never waits", and nothing is written that is not needed: a line that is
    // dragged is kept once, when it is let go. Escape gives the drag up, and the arrangement is as it was.
    @Test func aDraggedLineIsKeptOnceWhenItIsLetGoAndNotAtAllAfterEscape() throws {
        var writes = 0
        let store = Desk.Store {
            (nil, [:])
        } write: { _, _ in
            writes += 1
        }
        let surface = show(window(), store: store)
        let line = try #require((surface.desk?.children.first as? SplitNode)?.lines.first)
        let (from, start) = (middle(line.frame), now(surface))
        surface.pointerDown(at: from)
        for step in 1...8 { surface.pointerDragged(to: CGPoint(x: from.x + Double(step) * 10, y: from.y)) }
        #expect(writes == 0)
        #expect(surface.keyPressed(.escape))
        surface.pointerUp(at: CGPoint(x: from.x + 80, y: from.y))
        surface.layoutSubtreeIfNeeded()
        #expect(writes == 0 && now(surface) == start)
        #expect(try abs(panel("kinds", surface).frame.width - 160) < 2)
        surface.pointerDown(at: from)
        for step in 1...8 { surface.pointerDragged(to: CGPoint(x: from.x + Double(step) * 10, y: from.y)) }
        surface.pointerUp(at: CGPoint(x: from.x + 80, y: from.y))
        #expect(writes == 1 && now(surface) != start)
    }

    // "Everything here works from the keyboard: next panel, previous panel, fold, move, and the layout menu
    // are commands." The move menu lists every place a drag reaches.
    @Test func aPanelIsMovedByTheKeyboard() throws {
        let surface = show(window())
        let book = try #require(surface.commands)
        #expect(!book.run(Desk.move, on: surface))
        surface.focus(try panel("parts", surface).head)
        #expect(book.run(Desk.move, on: surface))
        surface.layoutSubtreeIfNeeded()
        #expect(lines(surface) == ["Left Of: ", "Right Of: ", "Above: ", "Below: ", "As a Tab With: "])
        // Down to "left of", right into its list, down to the second panel, return.
        for key in [Key.down, .right] { #expect(surface.keyPressed(key)) }
        #expect(lines(surface) == ["kinds: ", "themes: ", "stage: ", "motion: ", "All Panels: "])
        for key in [Key.down, .return] { #expect(surface.keyPressed(key)) }
        surface.layoutSubtreeIfNeeded()
        #expect(shape(surface) == "[[kinds / [parts | themes]] | stage+motion]")
        #expect(try surface.overlay == nil && surface.focused === panel("parts", surface).head)
        // "As a tab with" leaves out the tabs a panel is stacked with already.
        #expect(
            surface.desk?.desk.moveEntries(for: "stage", look: look).last?.items.map(\.row.name)
                == ["kinds", "parts", "themes"])
    }

    // A window without workspaces has no layout button; one workspace has no tabs.
    // SPEC 8: "Everything here works from the keyboard: next panel, previous panel, fold, move, and the
    // layout menu are commands", also with one workspace. "The layout menu … is the one obvious place a
    // lost panel comes back from": a workspace or tabs that stand alone in a window have the button too,
    // and where no button is, the menu of a panel does not offer to hide or to float it.
    @Test func theLayoutMenuIsThereWhereverAPanelCanBeHidden() throws {
        let one = show(Window("one") { Workspaces { Workspace("all") { Panel("kinds") { Text("window") } } } })
        #expect(one.commands?.find(Desk.layout) != nil && one.commands?.find(Desk.move) != nil)
        #expect(one.commands?.find(Desk.next) == nil)
        let alone = show(
            Window("alone") {
                Workspace("all") {
                    Panel("kinds") { Text("window") }
                    Panel("themes") { Text("dark") }
                }
            })
        #expect(find(LayoutButtonNode.self, in: alone.root) != nil && alone.commands?.find(Desk.layout) != nil)
        alone.menuAsked(at: try grip("kinds", alone))
        #expect(lines(alone) == ["Move To: ", "Float: ", "Hide: "])
        let tabs = show(
            Window("tabs") {
                Tabs {
                    Panel("stage") { Text("the stage") }
                    Panel("motion") { Text("curves") }
                }
            })
        #expect(find(LayoutButtonNode.self, in: tabs.root) != nil)
        let deep = show(
            Window("deep") {
                Column {
                    Workspace("all") {
                        Panel("kinds") { Text("window") }
                        Panel("themes") { Text("dark") }
                    }
                }
            })
        #expect(find(LayoutButtonNode.self, in: deep.root) == nil)
        deep.menuAsked(at: try grip("kinds", deep))
        #expect(lines(deep) == ["Move To: "])
    }

    // Anything hidden comes back from one obvious place, and a file is hostile input. Where no layout button is, no
    // panel is hidden or floats, whatever the settings file says: nothing there would bring it back.
    @Test func whereNoLayoutMenuIsTheFileHidesNoPanel() throws {
        var hidden = Arrangement(root: Arrangement.Spot(tabs: ["kinds", "themes"], front: "kinds"))
        hidden.hidden = ["kinds"]
        hidden.floating = ["themes"]
        let store = Desk.Store {
            ("all", ["all": Desk.Kept(now: hidden, saved: nil)])
        } write: { _, _ in
        }
        func content() -> any Part {
            Workspace("all") {
                Panel("kinds") { Text("window") }
                Panel("themes") { Text("dark") }
            }
        }
        var floated = 0
        let deep = show(Window("deep") { Column { content() } }, store: store) { _ in floated += 1 }
        #expect(find(LayoutButtonNode.self, in: deep.root) == nil)
        #expect(now(deep).hidden.isEmpty && now(deep).floating.isEmpty && floated == 0)
        // The tabs the file gave stay: only what cannot be brought back is passed over.
        #expect(shape(deep) == "kinds+themes" && deep.desk?.panels.count == 1)
        // With the button, the file is taken as it is: the layout menu lists both.
        let alone = show(Window("alone") { content() }, store: store) { _ in floated += 1 }
        #expect(now(alone).hidden == ["kinds"] && now(alone).floating == ["themes"])
    }

    // SPEC 7, `when`: "Off greys out every control that uses it." The app has one list of commands for all its
    // windows: the commands of a window's workspaces are off in a window that has none.
    @Test func theCommandsOfWorkspacesAreOffInAWindowWithoutThem() throws {
        let surface = show(window())
        let book = try #require(surface.commands)
        let plain = Surface(look: look, size: CGSize(width: 400, height: 300))
        plain.commands = book
        plain.adopt(Column { Button("Add") {} }.build())
        plain.layoutSubtreeIfNeeded()
        for id in [Desk.layout, Desk.move, Desk.next, "view.workspace.design"] {
            let command = try #require(book.find(id))
            #expect(book.allows(command, on: surface), "\(id)")
            #expect(!book.allows(command, on: plain), "\(id)")
        }
    }

    // CONTROLS, "True of every control": "Off" follows the command, also one that goes by what the window shows.
    @Test func aControlMadeFromACommandOfWorkspacesIsOffWhereThatIs() throws {
        let (current, opens) = (Value("edit", undo: false), Value(true, undo: false))
        @Parts func bar() -> [any Part] {
            Button(command: Desk.next)
            Button(command: Desk.layout)
            Switch(command: "view.workspace.design")
            ToolStrip([Desk.move], selected: Value(""), showsNames: Value(false), hasNamesItem: false)
        }
        func off(_ surface: Surface) -> [Bool] {
            func controls(_ node: Node) -> [ControlNode] {
                ((node as? ControlNode).map { [$0] } ?? []) + node.children.flatMap(controls)
            }
            return controls(surface.root ?? Node()).filter { $0 is ButtonNode || $0 is SwitchNode }.map(\.isOff)
        }
        let window = Window("app") {
            Workspaces(current: current, when: opens) {
                Workspace(page: "start") { Text("welcome") }
                Workspace("edit") { Panel("stage") { Text("the picture") } }
                Workspace("design") { Panel("canvas") { Text("drawing") } }
            }
        } bar: {
            for part in bar() { part }
        }
        let surface = show(window)
        let strip = try #require(find(ToolStripNode.self, in: surface.root))
        #expect(off(surface) == [false, false, false] && strip.items.map(\.isOff) == [false])
        // A page has no panels to arrange, and there is a workspace to go to.
        current.value = "start"
        #expect(off(surface) == [false, true, false] && strip.items.map(\.isOff) == [true])
        let layout = try #require(buttons(surface).first { $0.isOff })
        #expect(layout.told(at: nil)?.line == look.written(Words.noPanelsHere))
        opens.value = false
        #expect(off(surface) == [true, true, true])
        #expect(layout.told(at: nil)?.line == look.written(Words.workspacesShut))
        opens.value = true
        current.value = "edit"
        #expect(off(surface) == [false, false, false] && strip.items.map(\.isOff) == [false])
        // In a window without workspaces they are off from the start, and say why.
        let plain = Surface(look: look, size: CGSize(width: 400, height: 300))
        plain.commands = surface.commands
        plain.adopt(Column(bar).build())
        plain.layoutSubtreeIfNeeded()
        #expect(off(plain) == [true, true, true])
        #expect(try #require(buttons(plain).first).told(at: nil)?.line == look.written(Words.workspacesOff))
    }

    private func buttons(_ surface: Surface) -> [ButtonNode] {
        func all(_ node: Node) -> [ButtonNode] {
            ((node as? ButtonNode).map { [$0] } ?? []) + node.children.flatMap(all)
        }
        return surface.root.map(all) ?? []
    }

    // One workspace beside a page: from the page it is the next one, and from itself there is none.
    @Test func thereIsNoNextWorkspaceWhereOneShowsAlone() throws {
        let current = Value("edit", undo: false)
        let surface = show(
            Window("app") {
                Workspaces(current: current) {
                    Workspace(page: "start") { Text("welcome") }
                    Workspace("edit") { Panel("stage") { Text("the picture") } }
                }
            })
        let desk = try #require(surface.desk?.desk)
        #expect(try !can(Desk.next, surface) && !desk.showNext() && current.value == "edit")
        current.value = "start"
        #expect(try can(Desk.next, surface) && desk.showNext() && current.value == "edit")
    }

    // The lines of the layout menu are of the workspace it was opened in.
    @Test func theLayoutMenuClosesAsAnotherWorkspaceShows() throws {
        let surface = show(window())
        try openLayout(surface)
        #expect(surface.overlay != nil)
        surface.desk?.desk.show("design")
        #expect(surface.overlay == nil)
    }

    // "The full text is in the tooltip" (spec section 10), also of a title that a press does something for.
    @Test func aTitleWithACommandThatIsCutIsWholeInItsTooltip() throws {
        let long = "a very long name of a project that nobody would write in full, but somebody did"
        let book = CommandBook { [Command("go.start", name: "Go to Start", hint: "Shows the start page.") {}] }
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = book
        surface.adopt(Chrome.node(for: Window(long, titleCommand: "go.start") { Text("the picture") }))
        surface.layoutSubtreeIfNeeded()
        let title = try #require(find(TitleNode.self, in: surface.root))
        let there = title.told(at: CGPoint(x: 20, y: title.frame.height / 2))
        #expect(there?.name == long && there?.line == look.written("Shows the start page."))
        #expect(title.told(at: nil)?.name == "Go to Start")
    }

    // A screen reader calls the line of a split by what stands beside it, as its title reads now.
    @Test func theLineOfASplitHasTheNameItsPanelHasNow() throws {
        let name = Value("clip 1")
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Panel(name, id: "clip") { Text("the picture") }
                            Panel("parts") { Text("title bar") }
                        }
                    }
                }
            })
        let split = try #require(find(SplitNode.self, in: surface.root))
        #expect(split.name(of: 0) == look.written("clip 1"))
        name.value = "clip 2"
        #expect(split.name(of: 0) == look.written("clip 2"))
    }

    // CONTROLS, "Tabs": a stack folds as one by the arrow at the start of its bar, or by space, and a tab that is
    // brought to its front opens it.
    @Test func aStackOfTabsFoldsAndATabOpensIt() throws {
        let surface = show(window())
        let stage = try panel("stage", surface)
        let (bar, tall) = (stage.bar, stage.frame.height)
        let arrow = middle(bar.arrowBox.offsetBy(dx: bar.frame.minX, dy: bar.frame.minY))
        click(surface, at: arrow)
        #expect(stage.isFolded && now(surface).folded == ["stage", "motion"] && watched.watcherCount == 0)
        #expect(bar.items.last?.name == "Unfold stage")
        // The same arrow in the same spot opens it.
        #expect(middle(bar.arrowBox.offsetBy(dx: bar.frame.minX, dy: bar.frame.minY)) == arrow)
        click(surface, at: arrow)
        #expect(!stage.isFolded && now(surface).folded.isEmpty && stage.frame.height == tall)
        #expect(surface.focused === bar && !surface.keyPressed(.space) && !stage.isFolded)
        surface.focus(bar)
        #expect(surface.keyPressed(.space) && stage.isFolded)
        click(surface, at: try grip("motion", surface))
        #expect(try !panel("motion", surface).isFolded && now(surface).folded.isEmpty)
    }

    // CONTROLS, "Panel": a click on a title, a tab or the arrow gives the keyboard to the panel: the keys are its commands'
    // and not the bar's, until the keyboard comes to the bar by a key.
    @Test(arguments: ["stage", "motion", "kinds"]) func keysAfterAClickOnABarAreThePanels(id: String) throws {
        var played: [String] = []
        let book = CommandBook {
            ["stage", "motion", "kinds"].flatMap { name in
                [
                    Command("play.\(name)", name: "Play", key: .space, panel: name) { played.append(name) },
                    Command("next.\(name)", name: "Next", key: .right, panel: name) { played.append("next \(name)") },
                    Command("back.\(name)", name: "Back", key: .left, panel: name) { played.append("back \(name)") },
                ]
            }
        }
        let surface = show(window(), book: book)
        surface.layoutSubtreeIfNeeded()
        click(surface, at: try grip(id, surface))
        let bar = try panel(id, surface).bar
        #expect(surface.focused === bar && surface.keyPressed(.space))
        #expect(try played == [id] && !panel(id, surface).isFolded)
        #expect(surface.keyPressed(.right) && surface.keyPressed(.left) && surface.focused === bar)
        #expect(played == [id, "next \(id)", "back \(id)"])
        played = [id]
        // The arrow folds by the pointer, and the next space still plays.
        let arrow = middle(bar.arrowBox.offsetBy(dx: bar.frame.minX, dy: bar.frame.minY))
        click(surface, at: arrow)
        #expect(bar.isFolded && surface.keyPressed(.space) && played == [id, id] && bar.isFolded)
        click(surface, at: arrow)
        // Reached by tab, the bar has its keys, also where a click had put the keyboard on it before.
        #expect(surface.keyPressed(.tab) && surface.focused !== bar)
        #expect(surface.keyPressed(Key.tab.holding(.shift)) && surface.focused === bar)
        #expect(surface.keyPressed(.space) && bar.isFolded && surface.keyPressed(.return) && !bar.isFolded)
        #expect(played == [id, id])
    }

    // CONTROLS, "Panel": where the app brings a panel forward, hides one or shows one, nobody asked for a title: the keys go
    // on to the commands. A title that had the keyboard by a key has it after that too, with its keys.
    @Test(arguments: [false, true]) func keysAfterTheAppChangedThePanelsAreTheCommands(fromTitle: Bool) throws {
        var played = 0
        let front = Value("stage")
        let kinds = Value(true)
        let book = CommandBook { [Command("play", name: "Play", key: .space) { played += 1 }] }
        let surface = Surface(look: look, size: CGSize(width: 900, height: 500))
        surface.commands = book
        surface.adopt(
            Workspaces {
                Workspace("edit") {
                    Split {
                        Panel("kinds", shown: kinds) { Text("rows") }
                        Tabs(front: front) {
                            Panel("stage") { Button("Add") {} }
                            Panel("motion") { Text("curves") }
                        }
                    }
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let stage = try panel("stage", surface)
        surface.focus(fromTitle ? stage.bar : try #require(find(ButtonNode.self, in: stage)))
        func press(_ id: String) throws {
            surface.layoutSubtreeIfNeeded()
            let now = try panel(id, surface)
            #expect(surface.focused === now.bar && surface.keyPressed(.space))
            #expect(now.isFolded == fromTitle, "\(id)")
            if fromTitle { #expect(surface.keyPressed(.space) && !now.isFolded) }
        }
        front.value = "motion"
        try press("motion")
        kinds.value = false
        try press("motion")
        kinds.value = true
        try press("motion")
        #expect(played == (fromTitle ? 0 : 3))
        // Reached by tab, the title has its keys.
        #expect(surface.keyPressed(.tab) && surface.keyPressed(Key.tab.holding(.shift)))
        #expect(try surface.focused === panel("motion", surface).bar)
        #expect(try surface.keyPressed(.space) && panel("motion", surface).isFolded)
    }

    // CONTROLS, "Tabs": "The names that have no room are in a menu after the others. The one in front always shows." The
    // count or the note keeps its room before the other names do, and the tabs widen no panel.
    @Test(arguments: [false, true]) func tabsThatHaveNoRoomAreInAMenu(noted: Bool) throws {
        let names = ["inspector", "adjustments", "effects", "motion", "audio"]
        let note = Value(noted ? "session-01.mkv" : "")
        func show(_ width: Double) throws -> (surface: Surface, bar: TabBarNode) {
            let surface = Surface(look: look, size: CGSize(width: width, height: 300))
            surface.commands = CommandBook { [] }
            surface.adopt(
                Split {
                    Tabs { for name in names { Panel(name, note: note) { Text(name) } } }
                    Panel("viewer") { Text("picture") }
                }.build())
            surface.layoutSubtreeIfNeeded()
            let bar = try #require(find(TabBarNode.self, in: surface.root))
            #expect(abs(bar.frame.width - width / 2) <= 1)
            return (surface, bar)
        }
        let wide = try show(2000).bar
        #expect(wide.more == nil && !wide.boxes.contains(where: \.isNull))
        for width in stride(from: 300.0, through: 1400, by: 100) {
            let (_, bar) = try show(width)
            let shown = bar.boxes.indices.filter { !bar.boxes[$0].isNull }
            // Those that show have their whole names; only the one in front is ever cut.
            #expect(shown.first == 0 && shown.dropFirst().allSatisfy { bar.boxes[$0].width == wide.boxes[$0].width })
            #expect((bar.more == nil) == (shown.count == names.count))
            #expect((bar.more ?? bar.boxes[shown.last ?? 0]).maxX <= bar.frame.width)
            #expect(bar.items.count == names.count + 1, "a screen reader still meets every tab, and the arrow")
            #expect(shown == Array(shown.indices), "the first ones that fit")
        }
        #expect(try show(700).bar.boxes.filter { !$0.isNull }.count < 5)
        // The menu lists those that do not show, and brings one to the front.
        let (surface, bar) = try show(500)
        let sign = try #require(bar.more)
        #expect(bar.told(at: middle(sign))?.name == Words.morePanels)
        click(surface, at: bar.onSurface(middle(sign)))
        let menu = try #require(surface.overlay as? MenuStack)
        let hidden = names.filter { bar.boxes[names.firstIndex(of: $0) ?? 0].isNull }
        #expect(menu.menus.flatMap(\.items).map(\.name).filter(names.contains) == hidden)
        _ = surface.keyPressed(.down)
        _ = surface.keyPressed(.return)
        surface.layoutSubtreeIfNeeded()
        let after = try #require(find(TabBarNode.self, in: surface.root))
        #expect(after.owner?.panel.id == hidden.first)
        #expect(!after.boxes[names.firstIndex(of: hidden[0]) ?? 0].isNull)
        // A longer note is cut to the room the names leave, and moves none of them.
        let (other, tabs) = try show(1200)
        let before = tabs.boxes
        note.value = "a much longer note than the one before it was, by many words"
        other.layoutSubtreeIfNeeded()
        #expect(tabs.boxes == before)
    }

    // CONTROLS, "Tabs": "Each name keeps its place whatever is in front, and only the width says how many show."
    @Test func aTabThatComesToTheFrontMovesNoOther() throws {
        let names = ["media", "elements", "text", "effects", "sound"]
        let (front, shown) = (Value("media"), Value(0))
        let asks = Value(true, undo: false)
        for width in stride(from: 300.0, through: 1300, by: 100) {
            front.value = "media"
            let surface = Surface(look: look, size: CGSize(width: width, height: 300))
            surface.commands = CommandBook { [] }
            surface.adopt(
                Split {
                    Tabs(front: front) {
                        Panel("media", note: Value("12 files")) { Text("media") }
                        Panel("elements") {
                            Text("elements")
                        } actions: {
                            Button("import from a folder") {}.onScreen { _ in shown.value += 1 }
                            SearchField("find", text: Value(""), short: true).takesKeyboard(when: asks)
                        }
                        Panel("text") {
                            Text("text")
                        } leading: {
                            Button("a") {}
                        }
                        Panel("effects") { Text("effects") }
                        Panel("sound") { Text("sound") }
                    }
                }.build())
            surface.layoutSubtreeIfNeeded()
            #expect(asks.value && shown.value == 0, "the actions that do not show are only measured")
            func boxes() throws -> [CGRect] { try #require(find(TabBarNode.self, in: surface.root)).boxes }
            let first = try boxes()
            #expect(!first[0].isNull)
            for name in names where name != "elements" {
                front.value = name
                surface.layoutSubtreeIfNeeded()
                let (now, place) = (try boxes(), try #require(names.firstIndex(of: name)))
                #expect(!now[place].isNull)
                for other in names.indices where other != place && !now[other].isNull {
                    #expect(now[other] == first[other], "\(names[other]) at \(width) with \(name) in front")
                }
                if !first[place].isNull { #expect(now == first) }
            }
            front.value = "elements"
            surface.layoutSubtreeIfNeeded()
            let bar = try #require(find(TabBarNode.self, in: surface.root))
            if !first[1].isNull { #expect(bar.boxes == first) }
            let end = (bar.more ?? .zero).maxX
            #expect(end + bar.taken <= bar.frame.width || width < 500)
            (asks.value, shown.value) = (true, 0)
        }
    }

    // CONTROLS, "Tabs": "Inside a panel, a boxed row as a choice is, without an arrow. The panel around them folds."
    @Test func tabsInsideAPanelAreABoxedRow() throws {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = CommandBook { Standard.commands }
        let front = Value("picture", undo: false)
        surface.adopt(
            Panel("inspector", padding: .space0) {
                Tabs(front: front, style: .row) {
                    Panel("picture") { Button("one") {} }
                    Panel("effects", padding: .space0) { Button("two") {} }
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let inspector = try #require(surface.root as? PanelNode)
        func bar() throws -> TabBarNode { try #require(find(TabBarNode.self, in: surface.root)) }
        let (edge, head) = (look.theme[.space6], look.theme[.sizeHead])
        #expect(try bar().frame.minX == edge && bar().frame.minY == head + edge && bar().arrowBox == .zero)
        #expect(try bar().frame.maxX == 400 - edge && bar().items.count == 2)
        let one = try #require(find(ButtonNode.self, in: surface.root)).frame
        // Under the row a gap with a line at its foot, which stay where they are when the parts under them scroll.
        let under = look.theme[.space4] + look.theme[.lineThin]
        #expect(try one.minX == edge && one.minY == bar().frame.maxY + under + edge)
        let row = try #require(bar().owner)
        #expect(row.paints && !inspector.paints)
        // A click on the other name brings it: its parts go from edge to edge, right under the line.
        click(surface, at: try bar().onSurface(middle(try bar().boxes[1])))
        #expect(front.value == "effects")
        let two = try #require(find(ButtonNode.self, in: surface.root)).frame
        #expect(try two.minX == 0 && two.minY == bar().frame.maxY + under)
        // Space has nothing to fold on it, the arrows change the tab, and the command folds the panel around them.
        let tabs = try bar()
        surface.focus(tabs)
        _ = surface.keyPressed(.space)
        #expect(tabs.owner?.isFolded == false && surface.focused === tabs)
        #expect(surface.keyPressed(.left) && front.value == "picture")
        surface.focus(try bar())
        #expect(surface.commands?.run(Standard.foldPanel, on: surface) == true && inspector.isFolded)
    }

    // CONTROLS, "Workspace tabs": "a line before each, from the top of the bar to its foot, up to the window's edge."
    @Test(arguments: [false, true]) func workspaceTabsReachTheEdgesOfTheBar(mirrored: Bool) throws {
        let desk = Desk([Workspace("edit") { Panel("a") {} }, Workspace("export") { Panel("b") {} }], current: nil)
        let bar = LineNode(bar: .sizeBar, edge: .bottom)
        let (button, tabs) = (LayoutButtonNode(desk), WorkspaceTabsNode(desk))
        bar.adopt([Spacer().build(), button, tabs])
        let surface = Surface(look: look, size: CGSize(width: 500, height: 60))
        surface.mirrored = mirrored
        let root = LineNode(.down, gap: .space0, align: .start)
        root.adopt([bar])
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        #expect(mirrored ? tabs.frame.minX == 0 : tabs.frame.maxX == 500)
        #expect(tabs.frame.minY == bar.frame.minY && tabs.frame.height == look.theme[.sizeBar])
        let gap = mirrored ? button.frame.minX - tabs.frame.maxX : tabs.frame.minX - button.frame.maxX
        #expect(gap == look.theme[.space4] && button.frame.height < bar.frame.height)
    }

    // A panel that is folded beside others keeps the width it had: the arrow of the next one stays where it is.
    @Test func aFoldedPanelKeepsItsWidth() throws {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 300))
        surface.adopt(
            Split {
                Area("one", share: 0.1) { Panel("one") { Button("a button with a long name") {} } }
                Panel("two") { Text("two") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let one = try #require(find(PanelNode.self, in: surface.root))
        let wide = one.frame.width
        one.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(one.frame.width == wide && one.frame.width > 200)
    }

    // It keeps that width as far as there is room, gives it up where the user drags the line, and has it also after the
    // workspace was built anew.
    @Test func aFoldedPanelPushesNobodyOut() throws {
        let long = String(repeating: "a word and another ", count: 12)
        let surface = Surface(look: look, size: CGSize(width: 1200, height: 300))
        surface.adopt(
            Split {
                Panel("one") { Text(long, lines: .wrap) }
                Panel("two") { Text("two") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(find(SplitNode.self, in: surface.root))
        // The line beside a text that wraps moves at once, open and folded.
        split.set(line: 0, before: 300)
        surface.layoutSubtreeIfNeeded()
        #expect(abs(split.lengths[0] - 300) <= 1)
        split.reset()
        find(PanelNode.self, in: surface.root)?.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        surface.setFrameSize(CGSize(width: 500, height: 300))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths.allSatisfy { abs($0 - 249.5) <= 1 }, "\(split.lengths)")
        split.set(line: 0, before: 150)
        surface.layoutSubtreeIfNeeded()
        #expect(abs(split.lengths[0] - 150) <= 1)
    }

    @Test func aFoldedPanelKeepsItsWidthWhenTheWorkspaceIsBuiltAnew() throws {
        let surface = Surface(look: look, size: CGSize(width: 900, height: 400))
        surface.commands = CommandBook { [] }
        surface.adopt(
            Workspaces {
                Workspace("edit") {
                    Split {
                        Area("one", share: 0.1) { Panel("one") { Button("a button with a long name") {} } }
                        Panel("two") { Text("two") }
                        Split(.down) {
                            Panel("three") { Text("three") }
                            Panel("four") { Text("four") }
                        }
                    }
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let desk = try #require(surface.desk)
        func wide() -> Double { Double(desk.panels.first?.frame.width ?? 0) }
        let open = wide()
        desk.panels.first?.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(wide() == open && open > 200)
        desk.desk.setHidden("four", true)
        surface.layoutSubtreeIfNeeded()
        #expect(wide() == open && desk.panels.first?.isFolded == true)
    }

    // A stack that stands in an area folds as a panel does, in a workspace and outside of one: the arrow is in the same
    // place folded and open, and nothing beside it moves.
    @Test(arguments: [false, true]) func aStackInAnAreaHasItsArrowInTheSamePlace(inWorkspace: Bool) throws {
        let split = Split {
            Area("media", share: 0.1) {
                Tabs {
                    Panel("media") { Button("a button with a long name") {} }
                    Panel("elements") { Text("elements") }
                }
            }
            Area("viewer") { Panel("viewer") { Text("picture") } }
        }
        let surface = Surface(look: look, size: CGSize(width: 700, height: 300))
        surface.commands = CommandBook { [] }
        surface.adopt((inWorkspace ? Workspaces { Workspace("edit") { split } } as any Part : split).build())
        surface.layoutSubtreeIfNeeded()
        func stack() throws -> PanelNode { try #require(find(TabBarNode.self, in: surface.root)?.owner) }
        func arrow() throws -> CGPoint {
            let bar = try stack().bar
            return middle(bar.arrowBox.offsetBy(dx: bar.frame.minX, dy: bar.frame.minY))
        }
        let (place, wide) = (try arrow(), try stack().frame.width)
        #expect(wide > 200)
        click(surface, at: place)
        #expect(try stack().isFolded && arrow() == place && stack().frame.width == wide)
        click(surface, at: place)
        #expect(try !stack().isFolded && arrow() == place && stack().frame.width == wide)
    }

    // A folded stack stays folded when the tab in front goes, and a click on the one in front opens it.
    @Test func aFoldedStackIsFoldedWhicheverTabIsInFront() throws {
        let surface = show(window())
        try panel("stage", surface).set(folded: true)
        surface.layoutSubtreeIfNeeded()
        click(surface, at: try grip("stage", surface))
        #expect(try !panel("stage", surface).isFolded && now(surface).folded.isEmpty)
        try panel("stage", surface).set(folded: true)
        surface.desk?.desk.setHidden("stage", true)
        surface.layoutSubtreeIfNeeded()
        #expect(try panel("motion", surface).isFolded)
    }

    // CONTROLS, "Panel": "Properties: `id`; title; `count` or `note` *value*". The count or the note of the
    // panel in front starts after the names in the tab bar. It follows its value there as in a title bar: the bar
    // writes the new count, and is drawn again.
    @Test func theCountOfThePanelInFrontOfAStackFollowsItsValue() throws {
        let count = Value(3)
        let surface = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Tabs {
                            Panel("stage", count: count) { Text("clips") }
                            Panel("motion") { Text("curves") }
                        }
                    }
                }
            })
        surface.drawNow()
        let stage = try #require(surface.desk?.panels.first { $0.panel.id == "stage" })
        #expect(stage.bar is TabBarNode && stage.head.afterTitle(look) == "3")
        let drawn = surface.counts.draws
        surface.drawNow()
        #expect(surface.counts.draws == drawn)
        count.value = 4
        surface.drawNow()
        #expect(stage.head.afterTitle(look) == "4")
        #expect(surface.counts.draws > drawn, "the tab bar was not drawn again")
    }

    // SPEC 7: a command "appears in the menu bar, command search and the shortcuts editor at once". The
    // commands of workspaces are the library's: in the view menu they stand with the library's others, before
    // the app's own, and their names are the library's words.
    @Test func theCommandsOfWorkspacesStandWithTheLibrarysInTheMenuBar() throws {
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        let book = CommandBook { [Command("view.zoom", name: "Zoom in") {}] }
        surface.commands = book
        surface.adopt(Chrome.node(for: window()))
        surface.layoutSubtreeIfNeeded()
        let menus = Menus(book: book, appName: "Tasks", written: { "app's \($0)" }, surface: { surface })
        let view = try #require(menus.bar.items.compactMap(\.submenu).first { $0.title == Words.viewMenu })
        let titles = view.items.map(\.title)
        let layout = try #require(titles.firstIndex(of: Words.layout), "\(titles)")
        let zoom = try #require(titles.firstIndex(of: "app's Zoom in"), "\(titles)")
        #expect(layout < zoom, "\(titles)")
    }

    @Test func theTitleBarHasTheWorkspacePartsOnlyWhereTheyAreOfUse() throws {
        let plain = show(Window("plain") { Panel("kinds") { Text("window") } })
        #expect(find(LayoutButtonNode.self, in: plain.root) == nil && plain.desk == nil)
        let one = show(Window("one") { Workspaces { Workspace("all") { Panel("kinds") { Text("window") } } } })
        #expect(find(LayoutButtonNode.self, in: one.root) != nil && find(WorkspaceTabsNode.self, in: one.root) == nil)
        #expect(one.commands?.find(Desk.next) == nil)
        // With every panel hidden the workspace says where they are, and its button brings them back
        // (CONTROLS, "Empty state": "and the button that does it").
        one.desk?.desk.setHidden("kinds", true)
        one.layoutSubtreeIfNeeded()
        let empty = try #require(find(EmptyStateNode.self, in: one.desk))
        let button = try #require(find(ButtonNode.self, in: empty))
        #expect(button.items.first?.name == "Reset This Workspace")
        one.pointerDown(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        one.pointerUp(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        one.layoutSubtreeIfNeeded()
        #expect(find(EmptyStateNode.self, in: one.desk) == nil && find(PanelNode.self, in: one.desk) != nil)
    }

    // SPEC 8: "resize … double-click the line for the default size". The default is the app's own: the
    // shares the workspace was written with, also after a line was dragged and the panels were built again.
    // A split the user made by moving a panel has no size of the app's: its areas get the same share each.
    @Test func aDoubleClickOnALineGivesTheAppsOwnSizesBack() throws {
        let surface = show(window())
        let desk = try #require(surface.desk?.desk)
        func outer() throws -> SplitNode { try #require(find(SplitNode.self, in: surface.desk)) }
        func line(_ split: SplitNode) throws -> SplitLineNode {
            try #require(split.children.lazy.compactMap { $0 as? SplitLineNode }.first)
        }
        func lengths(_ split: SplitNode) -> [Double] {
            split.holders.map { $0.frame.width == split.frame.width ? $0.frame.height : $0.frame.width }
        }
        func doubleClick(_ line: SplitLineNode) {
            surface.pointerDown(at: middle(line.frame), clicks: 2)
            surface.pointerUp(at: middle(line.frame))
            surface.layoutSubtreeIfNeeded()
        }
        let own = lengths(try outer())
        try outer().set(line: 0, before: own[0] + 80)
        surface.layoutSubtreeIfNeeded()
        let dragged = lengths(try outer())
        #expect(dragged[0] == own[0] + 80)
        // The panels are built again, from the arrangement as the user left it.
        desk.setHidden("motion", true)
        desk.setHidden("motion", false)
        surface.layoutSubtreeIfNeeded()
        let built = lengths(try outer())
        #expect(abs(built[0] - own[0] - 80) <= 1)
        doubleClick(try line(try outer()))
        let back = lengths(try outer())
        #expect(zip(back, own).allSatisfy { abs($0 - $1) <= 1 }, "\(back) \(own)")
        // And they are kept so: built once more, the sizes are the app's still.
        desk.setHidden("motion", true)
        desk.setHidden("motion", false)
        surface.layoutSubtreeIfNeeded()
        let still = lengths(try outer())
        #expect(zip(still, own).allSatisfy { abs($0 - $1) <= 1 }, "\(still) \(own)")

        // A split the user made: parts under the stage.
        desk.change { $0.put("parts", at: .bottom, of: "stage") }
        surface.layoutSubtreeIfNeeded()
        func made() throws -> SplitNode {
            let stage = try panel("stage", surface)
            return try #require(stage.parent?.parent as? SplitNode)
        }
        try made().set(line: 0, before: lengths(try made())[0] + 60)
        desk.setHidden("motion", true)
        desk.setHidden("motion", false)
        surface.layoutSubtreeIfNeeded()
        let uneven = lengths(try made())
        #expect(abs(uneven[0] - uneven[1]) > 100)
        doubleClick(try line(try made()))
        let even = lengths(try made())
        #expect(abs(even[0] - even[1]) <= 1, "\(even)")
    }
}
