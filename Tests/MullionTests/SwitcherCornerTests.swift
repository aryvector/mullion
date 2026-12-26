import AppKit
import Testing

@testable import Mullion

// The corners of `Switcher`, `Tabs(front:)` and `Part.opensMenu`: values that are set while parts are built or let go of,
// one value for several places, and panels that are hidden, float or are shut away.

@MainActor @Suite struct ValuesThatShowPartsInCorners {
    let look: Look
    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }
    func show(_ window: Window, store: Desk.Store? = nil, floats: ((Window) -> Void)? = nil) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 400))
        surface.commands = CommandBook { [Command("add.box", name: "Box") {}, Command("add.text", name: "Text") {}] }
        surface.deskStore = store
        surface.followWindow = floats
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        return surface
    }
    func show(@Parts _ parts: () -> [any Part]) -> Surface {
        let parts = parts()
        return show(Window("app") { Column { for part in parts { part } } })
    }
    func all<N: Node>(_ kind: N.Type, in node: Node?) -> [N] {
        guard let node else { return [] }
        return ((node as? N).map { [$0] } ?? []) + node.children.flatMap { all(kind, in: $0) }
    }
    func first<N: Node>(_ kind: N.Type, in surface: Surface) throws -> N {
        try #require(all(kind, in: surface.root).first)
    }
    func panels(_ surface: Surface) -> [String] { surface.root?.panels.map(\.panel.id) ?? [] }
    func lay(_ s: Surface...) { for surface in s { surface.layoutSubtreeIfNeeded() } }

    /// The texts of the content, without the window's title.
    func texts(_ s: Surface) -> [TextNode] { all(TextNode.self, in: s.root).filter { !$0.items.isEmpty } }
    func names(_ s: Surface) -> [String] { texts(s).compactMap { $0.items.first?.name } }

    /// The gap between two texts with nothing between them.
    var plainGap: Double {
        let t = texts(
            show {
                Text("one")
                Text("three")
            })
        return t[1].frame.minY - t[0].frame.maxY
    }

    func tabs(_ front: Value<String>, _ current: Value<String> = Value("edit", undo: false)) -> Window {
        Window("app") {
            Workspaces(current: current) {
                Workspace("edit") {
                    Split {
                        Panel("stage") { Text("stage") }
                        Panel("media") { Text("media") }
                        Tabs(front: front) {
                            Panel("clip") { Text("clip") }
                            Panel("elements") { Text("elements") }
                        }
                    }
                }
                Workspace("color") { Panel("scopes") { Text("scopes") } }
            }
        }
    }

    @Test func nestedEmptySwitcherLeavesNoGap() throws {
        let (a, b) = (Value(true), Value(false))
        let s = show {
            Text("one")
            Switcher(a) { if $0 { Switcher(b) { if $0 { Text("two") } } } }
            Text("three")
        }
        let t = texts(s)
        let between = t[1].frame.minY - t[0].frame.maxY
        #expect(abs(between - plainGap) <= 1, "gap \(between), wanted \(plainGap)")
    }

    // The value changes while the parts for it are built.
    @Test func aValueSetWhileBuildingShowsTheLastState() throws {
        let kind = Value("a")
        let s = show {
            Switcher(kind) { k in
                let _ = { if k == "b" { kind.value = "c" } }()
                Text("shows \(k)")
            }
        }
        kind.value = "b"
        lay(s)
        #expect(kind.value == "c")
        #expect(names(s) == ["shows c"], "\(names(s))")
    }

    // The same at the first build, through what a real part does: `Tabs(front:)` names its first tab.
    @Test func aValueSetInTheFirstBuildShows() throws {
        let tab = Value("", undo: false)
        let s = show {
            Switcher(tab) { t in
                Text("tab \(t)")
                Tabs(front: tab) {
                    Panel("a") {}
                    Panel("b") {}
                }
            }
        }
        #expect(tab.value == "a")
        #expect(names(s).contains("tab a"), "\(names(s))")
    }

    @Test func nestedOnOneValueDirectly() throws {
        let item = Value<Int?>(1)
        var inner: [Int?] = []
        let s = show {
            Switcher(item) { i in
                if i != nil {
                    Switcher(item) { i in
                        let _ = inner.append(i)
                        Text("x")
                    }
                }
            }
        }
        item.value = nil
        lay(s)
        #expect(!inner.contains(nil), "\(inner)")
    }

    @Test func nodesAndWatchersGo() throws {
        let (kind, tab, text, asks) = (Value(0), Value("a", undo: false), Value("t"), Value(false, undo: false))
        weak var old: Node?
        let s = show(
            Window("app") {
                Panel("inspector") {
                    Switcher(kind) { k in
                        if k % 2 == 0 {
                            Tabs(front: tab) {
                                Panel("a") {
                                    TextField("Name", text: text)
                                    Button("m", menu: Menu(["add.box"])).opensMenu(when: asks)
                                }
                                Panel("b") { Text(text) }
                            }
                        } else {
                            Text("none")
                        }
                    }
                }
            })
        old = try first(DeskNode.self, in: s)
        for i in 1...20 {
            if i % 2 == 1 {
                s.focus(try first(TextFieldNode.self, in: s))
                asks.value = true
                lay(s)
            }
            kind.value = i
            lay(s)
        }
        #expect(old == nil)
        #expect(
            tab.watcherCount == 1 && text.watcherCount == 1 && kind.watcherCount == 1 && asks.watcherCount == 1,
            "\(tab.watcherCount) \(text.watcherCount) \(kind.watcherCount) \(asks.watcherCount)")
        kind.value = 1
        lay(s)
        #expect(tab.watcherCount == 0 && text.watcherCount == 0 && asks.watcherCount == 0)
        s.adopt(nil)
        #expect(kind.watcherCount == 0)
    }

    @Test func aHiddenStackComesBackByItsValue() throws {
        let front = Value("clip", undo: false)
        let s = show(tabs(front))
        let desk = try #require(s.desk?.desk)
        front.value = "elements"
        desk.setHidden("clip", true)
        desk.setHidden("elements", true)
        lay(s)
        #expect(panels(s) == ["stage", "media"])
        front.value = "elements"
        lay(s)
        #expect(panels(s).contains("elements"), "value \(front.value), shows \(panels(s))")
    }

    @Test func aPanelTheUserStackedInFrontGivesWay() throws {
        let front = Value("clip", undo: false)
        let s = show(tabs(front))
        let desk = try #require(s.desk?.desk)
        desk.change { $0.stack("media", on: "clip") }
        lay(s)
        #expect(panels(s) == ["stage", "media"])
        front.value = "clip"
        lay(s)
        #expect(panels(s) == ["stage", "clip"], "value \(front.value), shows \(panels(s))")
    }

    @Test func aFloatingPanelNamed() throws {
        let front = Value("clip", undo: false)
        var floated: [Window] = []
        let s = show(tabs(front)) { floated.append($0) }
        let desk = try #require(s.desk?.desk)
        desk.setFloating("elements", true)
        lay(s)
        front.value = "elements"
        lay(s)
        #expect(
            front.value == "elements", "value \(front.value), shows \(panels(s)), floats \(desk.space!.now.floating)")
    }

    @Test func resetAndUndoReset() throws {
        let front = Value("clip", undo: false)
        let s = show(tabs(front))
        let desk = try #require(s.desk?.desk)
        front.value = "elements"
        lay(s)
        desk.resetOrUndo()
        lay(s)
        #expect(front.value == "clip" && panels(s).last == "clip")
        #expect(desk.canUndoReset)
        desk.resetOrUndo()
        lay(s)
        #expect(front.value == "elements" && panels(s).last == "elements")
    }

    @Test func undoOfACommandThatSetIt() throws {
        let front = Value("clip")
        let s = show(tabs(front))
        let history = History(.builtIn)
        history.run("show elements") { front.value = "elements" }
        lay(s)
        #expect(history.count == 1)
        history.undo()
        lay(s)
        #expect(front.value == "clip" && panels(s).last == "clip")
        history.redo()
        lay(s)
        #expect(front.value == "elements" && panels(s).last == "elements")
    }

    // A nested Tabs in a window with workspaces: what is kept of the workspace that shows.
    @Test func nestedTabsKeepTheWorkspaceThatShows() throws {
        var kept: (current: String?, spaces: [String: Desk.Kept]) = (nil, [:])
        let store = Desk.Store(read: { kept }, write: { kept = ($0, kept.spaces.merging($1) { $1 }) })
        let (tab, current) = (Value("one", undo: false), Value("edit", undo: false))
        let s = show(
            Window("app") {
                Workspaces(current: current) {
                    Workspace("edit") { Panel("stage") {} }
                    Workspace("color") {
                        Panel("inspector") {
                            Tabs(front: tab) {
                                Panel("one") {}
                                Panel("two") {}
                            }
                        }
                    }
                }
            }, store: store)
        current.value = "color"
        lay(s)
        #expect(kept.current == "color")
        tab.value = "two"
        lay(s)
        #expect(kept.current == "color", "kept \(kept.current ?? "nil")")
    }

    @Test func twoWindowsOneAsk() throws {
        let asks = Value(false, undo: false)
        func w() -> Surface { show { Button("Add", menu: Menu(["add.box"])).opensMenu(when: asks) } }
        let (a, b) = (w(), w())
        asks.value = true
        lay(a, b)
        #expect([a.overlay, b.overlay].compactMap { $0 }.count == 1)
    }

    @Test func menuAndKeyboardInOneStepInAScroll() throws {
        let (asks, keys) = (Value(false, undo: false), Value(false, undo: false))
        let s = show(
            Window("app") {
                Scroll {
                    Spacer().height(.fixed(1500))
                    TextField("Name", text: Value("")).takesKeyboard(when: keys)
                    Spacer().height(.fixed(1500))
                    Button("Add", menu: Menu(["add.box"])).opensMenu(when: asks)
                }
            })
        keys.value = true
        asks.value = true
        lay(s)
        let menu = try #require(s.overlay as? MenuStack)
        let open = menu.covering.first?.height ?? 0
        s.needsLayout = true
        lay(s)
        #expect((menu.covering.first?.height ?? 0) > 10, "after a second layout")
        #expect(open > 10, "in the first frame")
        #expect((menu.covering.first?.height ?? 0) > 10, "\(menu.covering)")
        #expect(s.bounds.intersects(try first(ButtonNode.self, in: s).frame))
    }

    // The same tabs in two workspaces (or windows) on one value, each with another of them floating.
    @Test func twoStacksWithAnotherPanelFloatingEach() throws {
        let front = Value("clip", undo: false)
        func space(_ name: String) -> Workspace {
            Workspace(name) {
                Tabs(front: front) {
                    Panel("clip") {}
                    Panel("elements") {}
                }
            }
        }
        let current = Value("edit", undo: false)
        let s = show(
            Window("app") {
                Workspaces(current: current) {
                    space("edit")
                    space("color")
                }
            }
        ) { _ in }
        let desk = try #require(s.desk?.desk)
        desk.setFloating("clip", true)
        #expect(front.value == "clip", "it shows, in a window of its own")
        current.value = "color"
        desk.setFloating("elements", true)
        lay(s)
        #expect(front.value == "clip" || front.value == "elements")
    }

    @Test func twoWindowsWithAnotherPanelFloatingEach() throws {
        let front = Value("clip", undo: false)
        func window() -> Window {
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Tabs(front: front) {
                            Panel("clip") {}
                            Panel("elements") {}
                        }
                    }
                }
            }
        }
        let (a, b) = (show(window()) { _ in }, show(window()) { _ in })
        try #require(a.desk?.desk).setFloating("clip", true)
        try #require(b.desk?.desk).setFloating("elements", true)
        lay(a, b)
        #expect(front.value == "clip" || front.value == "elements")
    }

    // Milder: clip floats in one workspace; in the other the user clicks it.
    @Test func aTabThatFloatsInTheOtherWorkspaceCanBeOpened() throws {
        let front = Value("clip", undo: false)
        func space(_ name: String) -> Workspace {
            Workspace(name) {
                Tabs(front: front) {
                    Panel("clip") {}
                    Panel("elements") {}
                    Panel("third") {}
                }
            }
        }
        let current = Value("edit", undo: false)
        let s = show(
            Window("app") {
                Workspaces(current: current) {
                    space("edit")
                    space("color")
                }
            }
        ) { _ in }
        let desk = try #require(s.desk?.desk)
        desk.setFloating("clip", true)
        current.value = "color"
        lay(s)
        desk.change { $0.bringToFront("clip") }
        lay(s)
        #expect(panels(s) == ["clip"], "\(panels(s)) value \(front.value)")
    }

    // A stack in an area the user shut with its line: the value names the panel in front already.
    @Test func aStackInAShutAreaOpensByItsValue() throws {
        let front = Value("clip", undo: false)
        let s = show(
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Area("left", folds: true) {
                                Tabs(front: front) {
                                    Panel("clip") { Text("c") }
                                    Panel("elements") { Text("e") }
                                }
                            }
                            Area("stage") { Panel("stage") { Text("s") } }
                        }
                    }
                }
            })
        let desk = try #require(s.desk?.desk)
        front.value = "elements"
        lay(s)
        desk.change { a in a.share([0, 1], at: []) }
        lay(s)
        #expect(!names(s).contains("e"))
        front.value = "clip"
        lay(s)
        #expect(names(s).contains("c"), "another one opens it: \(names(s))")
        desk.change { a in a.share([0, 1], at: []) }
        lay(s)
        front.value = "clip"
        lay(s)
        #expect(names(s).contains("c"), "the one it names already: \(names(s))")
    }
}
