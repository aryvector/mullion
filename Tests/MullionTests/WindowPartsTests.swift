import Foundation
import Testing

// The window parts, held on the part tree through the test driver: the control that undoes sits in the same place;
// each advanced way is one click from its simple one and back; everything hidden is listed in the layout menu. The
// demo's page of panels is the window they are made on.
// Messages without toasts: no layer lies above the app's content other than the five of SPEC 14 (tooltip, menu,
// command search, dialog, the picture of a thing being dragged), and none of them appears without the user's pointer
// or key.

@Suite struct WindowParts {
    private static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private func panels() throws -> DrivenApp {
        let app = try DrivenApp(["--page", "panels"])
        try app.ok("wait")
        return app
    }

    private func line(_ role: String, _ name: String, in app: DrivenApp) throws -> TreeLine {
        try #require(try app.tree().first { $0.role == role && $0.name == name }, "no \(role) named \(name)")
    }

    private func box(_ role: String, _ name: String, in app: DrivenApp) throws -> CGRect {
        try #require(try line(role, name, in: app).box)
    }

    private func click(_ box: CGRect, right: Bool = false, in app: DrivenApp) throws {
        try app.ok("click \(Int(box.midX)) \(Int(box.midY))" + (right ? " right" : ""))
        try app.ok("wait")
    }

    /// Clicks the tab "stage", goes one part on and comes back: the bar has its keys only when a key brought the keyboard.
    private func reachStageByKey(in app: DrivenApp) throws {
        try click(try box("AXRadioButton/AXTabButton", "stage", in: app), in: app)
        try app.ok("key tab")
        try app.ok("key ⇧tab")
        #expect(try line("AXRadioButton/AXTabButton", "stage", in: app).states.isSuperset(of: ["selected", "focused"]))
    }

    /// The lines of the menu that is open: each with its name and what is said of it besides its place.
    private func menu(of app: DrivenApp) throws -> [String] {
        try app.tree().filter { $0.role == "AXMenuItem" }.map { line in
            let said = withoutPlace(line.value ?? "")
            return said.isEmpty ? line.name : "\(line.name), \(said)"
        }
    }

    private func layout(of app: DrivenApp) throws -> [String] {
        try click(try box("AXMenuButton", "Layout", in: app), in: app)
        return try menu(of: app)
    }

    /// The panels that show, each a group that folds: one of a stack is the panel in front.
    private func groups(of app: DrivenApp) throws -> [String] {
        try app.tree().filter {
            $0.role == "AXGroup" && $0.depth == 2 && !$0.name.isEmpty
                && !$0.states.isDisjoint(with: ["expanded", "collapsed"])
        }.map(\.name)
    }

    // Whatever undoes an action sits exactly where the action was started. SPEC 8: "fold a panel: the arrow at the
    // start of its title; the same arrow, in the same spot".
    @Test func theFoldArrowOpensWhereItFolded() throws {
        let app = try panels()
        let arrow = try box("AXButton", "Fold kinds", in: app)
        // CONTROLS, "Panel": "Spoken: 'kinds, 3, group, expanded'." The tree says which of the two it is.
        #expect(try line("AXGroup", "kinds", in: app).states.contains("expanded"))
        try click(arrow, in: app)
        #expect(try box("AXButton", "Unfold kinds", in: app) == arrow)
        #expect(try line("AXGroup", "kinds", in: app).states.contains("collapsed"))
        try click(arrow, in: app)
        #expect(try box("AXButton", "Fold kinds", in: app) == arrow)
    }

    // The same in the layout menu: the line that hides a panel shows it again, and the line that resets a workspace
    // undoes the reset. SPEC 8: "A reset can be undone from the same menu item."
    @Test func theLayoutMenuUndoesOnTheLineThatDid() throws {
        let app = try panels()
        #expect(
            try layout(of: app).prefix(5) == [
                "kinds, shown", "themes, folded", "stage, shown", "motion, shown", "parts, shown",
            ])
        let parts = try box("AXMenuItem", "parts", in: app)
        try click(parts, in: app)
        #expect(try groups(of: app) == ["kinds", "themes", "stage"])
        #expect(try layout(of: app)[4] == "parts, hidden")
        #expect(try box("AXMenuItem", "parts", in: app) == parts)
        try click(parts, in: app)
        #expect(try groups(of: app) == ["kinds", "themes", "stage", "parts"])

        // Something to reset: the first panel is folded.
        try click(try box("AXButton", "Fold kinds", in: app), in: app)
        #expect(try layout(of: app).first == "kinds, folded")
        let reset = try box("AXMenuItem", "Reset This Workspace", in: app)
        try click(reset, in: app)
        #expect(try layout(of: app).first == "kinds, shown")
        #expect(try box("AXMenuItem", "Undo Reset", in: app) == reset)
        try click(reset, in: app)
        #expect(try layout(of: app).first == "kinds, folded")
        #expect(try box("AXMenuItem", "Reset This Workspace", in: app) == reset)
    }

    // Every advanced ability is reachable from the place where its simple version lives, in one click, and that click
    // leads back. The simple way is the title: its arrow, its tab. One click on the layout button gives every
    // arrangement, and the same click closes it; one click on a title gives move, float and hide.
    @Test func theAdvancedWaysAreOneClickFromTheTitlesAndBack() throws {
        let app = try panels()
        let button = try box("AXMenuButton", "Layout", in: app)
        try click(button, in: app)
        #expect(try menu(of: app).suffix(2) == ["Save This Arrangement", "Reset This Workspace"])
        try click(button, in: app)
        #expect(try menu(of: app).isEmpty)

        let title = try box("AXGroup", "parts", in: app)
        try click(title, right: true, in: app)
        #expect(try menu(of: app) == ["Move To", "Float", "Hide"])
        try app.ok("key escape")
        #expect(try menu(of: app).isEmpty)
        // A tab is a title too.
        try click(try box("AXRadioButton/AXTabButton", "motion", in: app), right: true, in: app)
        #expect(try menu(of: app) == ["Move To", "Float", "Hide"])
    }

    // Anything hidden, folded, moved or closed comes back from one obvious place, and each workspace can be reset. A
    // panel hidden from its own menu, one that is folded and one behind another tab are all lines of the layout menu,
    // in every workspace.
    @Test func everythingHiddenIsListedInTheLayoutMenu() throws {
        let app = try panels()
        try click(try box("AXGroup", "parts", in: app), right: true, in: app)
        try click(try box("AXMenuItem", "Hide", in: app), in: app)
        #expect(try groups(of: app) == ["kinds", "themes", "stage"])
        #expect(
            try layout(of: app).prefix(5) == [
                "kinds, shown", "themes, folded", "stage, shown", "motion, shown", "parts, hidden",
            ])
        // The reset brings it back where it stood.
        try click(try box("AXMenuItem", "Reset This Workspace", in: app), in: app)
        #expect(try groups(of: app) == ["kinds", "themes", "stage", "parts"])
        // Another workspace lists its own panels, and the first keeps what was done in it.
        try app.ok("key ⌥⇧1")
        try app.ok("wait")
        #expect(try layout(of: app).prefix(2) == ["viewer, shown", "timeline, shown"])
        try click(try box("AXMenuItem", "timeline", in: app), in: app)
        #expect(try layout(of: app).prefix(2) == ["viewer, shown", "timeline, hidden"])
        try app.ok("key escape")
        try app.ok("key ⌥⇧2")
        try app.ok("wait")
        #expect(try groups(of: app) == ["kinds", "themes", "stage", "parts"])
    }

    // Every page of the demo, left alone while its clock runs, has nothing over its content: no menu, no dialog, no
    // command search, no tooltip, no drop mark, no window of its own and nothing laid over the content another way.
    // Read from the running window, with `stats`. The movers of a custom part and a hosted view are content, in their
    // part's box (SPEC 11): the page `own` has both.
    @Test(arguments: [
        "hello", "layout", "fields", "buttons", "choices", "keys", "lists", "commands", "shortcuts", "look",
        "panels", "messages", "text", "own",
    ])
    func noLayerShowsOnAPageThatIsLeftAlone(page: String) throws {
        let app = try DrivenApp(["--page", page])
        for _ in 0..<3 { try app.ok("wait") }
        let roles = Set(try app.tree().map(\.role))
        #expect(roles.isDisjoint(with: ["AXMenuItem", "AXMenu"]), "\(roles)")
        #expect(try app.stats()["layers"] == "none")
    }

    // No layer lies above the app's content other than the five, and none of them appears without the user's pointer
    // or key. Each of the five is over the content after the step that asks for it, alone, and gone after the step
    // that ends it.
    @Test func eachLayerIsThereAfterItsStepAndGoneAfterTheNext() throws {
        let app = try DrivenApp(["--page", "panels"])
        try app.ok("wait")
        func layers() throws -> String? { try app.stats()["layers"] }
        #expect(try layers() == "none")
        // A menu, by the system's menu key on a panel's title.
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        #expect(try layers() == "menu")
        try app.ok("key escape")
        #expect(try layers() == "none")
        // Command search, by its key.
        try app.ok("key ⇧⌘p")
        #expect(try layers() == "search")
        try app.ok("key escape")
        #expect(try layers() == "none")
        // The drop mark shows only while a title is held: `WorkspaceTests.aPanelIsDraggedByItsTitle` reads it.
        // A tooltip, for the part the keyboard is on, and gone when the keyboard leaves the window's parts.
        let messages = try DrivenApp(["--page", "messages"])
        try messages.ok("wait")
        try messages.ok("key tab")
        for _ in 0..<3 { try messages.ok("wait") }
        #expect(try messages.stats()["layers"] == "tooltip")
        // CONTROLS, "Tooltip": "It goes when the pointer leaves or a key is pressed." Escape moves nothing:
        // the tooltip goes and stays away, and is back when the keyboard comes to the part again.
        try messages.ok("key escape")
        #expect(try messages.stats()["layers"] == "none")
        for _ in 0..<3 { try messages.ok("wait") }
        #expect(try messages.stats()["layers"] == "none")
        try messages.ok("key ⇧tab")
        try messages.ok("key tab")
        for _ in 0..<3 { try messages.ok("wait") }
        #expect(try messages.stats()["layers"] == "tooltip")
        // The dialog, after the press that asks. The tooltip ends with it.
        try click(try box("AXButton", "Remove every clip…", in: messages), in: messages)
        #expect(try messages.stats()["layers"] == "dialog")
        try messages.ok("key escape")
        #expect(try messages.stats()["layers"]?.contains("dialog") == false)
    }

    // SPEC 7: "open the menu for this … the system's context-menu key, ⌃↩ unless the user changed it". The
    // key is the system's: it calls the window, and the window opens the menu of the part with the keyboard.
    @Test func theSystemsMenuKeyOpensTheMenuOfThePartWithTheKeyboard() throws {
        let app = try DrivenApp(["--page", "panels"])
        try app.ok("wait")
        // The pointer was elsewhere last: the menu opens at the part the keyboard is on all the same.
        try app.ok("move 600 300")
        try app.ok("key ⌃tab")
        #expect(try !app.tree().contains { $0.role == "AXMenuItem" })
        try app.ok("key ⌃return")
        let (title, first) = (try box("AXGroup", "kinds", in: app), try box("AXMenuItem", "Move To", in: app))
        #expect(title.minX...title.maxX ~= first.minX && first.minY < 120)
        // CONTROLS, "Panel": "a menu with move, float, hide and help."
        let menu = try app.tree().filter { $0.role == "AXMenuItem" }.map(\.name)
        #expect(menu == ["Move To", "Float", "Hide", "Help for kinds"])
    }

    // CONTROLS, "Command search": "One key opens a field over the window." A panel that floats has a small window of
    // its own, with no room for the names: asked for there, the search opens in the main window.
    @Test func commandSearchAskedForInAFloatingPanelOpensInTheMainWindow() throws {
        let app = try panels()
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        try click(try box("AXMenuItem", "Float", in: app), in: app)
        try app.ok("window kinds")
        try app.ok("key ⇧⌘p")
        #expect(try !app.tree().contains { $0.role == "AXTextField/AXSearchField" })
        try app.ok("window mullion demo")
        #expect(try app.tree().contains { $0.role == "AXTextField/AXSearchField" && $0.name == "Search commands" })
    }

    // SPEC 4: "A tool window takes the keyboard only while a part in it needs keys." SPEC 8: "Everything here works
    // from the keyboard". A list pressed in a panel that floats has the arrows, home and tab, and the main window gets
    // none of them. A press on a button there leaves the keys with the main window that has them.
    @Test func aListInAFloatingPanelHasTheKeys() throws {
        let app = try panels()
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        try click(try box("AXMenuItem", "Float", in: app), in: app)
        func main() throws -> [String] {
            try app.ok("window mullion demo")
            let lines = try app.tree().filter { !$0.states.isDisjoint(with: ["focused", "selected"]) }.map(\.name)
            try app.ok("window kinds")
            return lines
        }
        func focused() throws -> [String] {
            try app.tree().filter { $0.states.contains("focused") && $0.depth > 0 }.map(\.name)
        }
        try reachStageByKey(in: app)
        let first = try main()
        try click(try box("AXButton", "Add", in: app), in: app)
        try app.ok("key →")
        let before = try main()
        #expect(first.contains("stage") && !before.contains("stage") && before.contains("motion"))
        try click(try box("AXRow", "label", in: app), in: app)
        for (key, row) in [("↓", "lower third"), ("↑", "label"), ("home", "window")] {
            try app.ok("key \(key)")
            #expect(try focused() == [row], "\(key)")
        }
        try app.ok("key tab")
        #expect(try focused() != ["window"])
        // The menu of the panel, which the panel's title opens.
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        #expect(try !menu(of: app).isEmpty)
        try app.ok("key escape")
        #expect(try menu(of: app).isEmpty)
        #expect(try main() == before)
    }

    // SPEC 4: "A tool window takes the keyboard only while a part in it needs keys." One that opens takes none: the
    // main window has the arrows and tab still, without a click, however the panel came to float.
    @Test(arguments: ["its menu", "a drag", "the layout menu", "dock and back", "a new start"])
    func aPanelThatFloatsLeavesTheKeyboardWithTheMainWindow(by way: String) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        func start() throws -> DrivenApp {
            let app = try DrivenApp(["--page", "panels", "--settings", folder.path])
            try app.ok("wait")
            return app
        }
        var app = try start()
        try reachStageByKey(in: app)
        let title = try box("AXGroup", "kinds", in: app)
        let place = "\(Int(title.minX) + 40) \(Int(title.minY) + 14)"
        if way == "a drag" {
            try app.ok("drag \(place) \(Int(title.minX) + 40) 900")
        } else {
            try app.ok("click \(place) right")
            try click(try box("AXMenuItem", "Float", in: app), in: app)
        }
        if way == "the layout menu" {
            try app.ok("window kinds")
            try click(try box("AXRow", "label", in: app), in: app)
            try app.ok("key ⌘w")
            try app.ok("window mullion demo")
            _ = try layout(of: app)
            try click(try box("AXMenuItem", "kinds", in: app), in: app)
        } else if way == "dock and back" {
            try app.ok("window kinds")
            let fold = try box("AXButton", "Fold kinds", in: app)
            try app.ok("click \(Int(fold.maxX) + 12) \(Int(fold.midY)) right")
            try click(try box("AXMenuItem", "Dock", in: app), in: app)
            try app.ok("window mullion demo")
            let docked = try box("AXGroup", "kinds", in: app)
            try app.ok("click \(Int(docked.minX) + 40) \(Int(docked.minY) + 14) right")
            try click(try box("AXMenuItem", "Float", in: app), in: app)
        } else if way == "a new start" {
            try app.ok("quit")
            #expect(app.hasEnded(within: 10))
            app = try start()
        }
        func focused(in window: String) throws -> [String] {
            try app.ok("window \(window)")
            return try app.tree().filter { $0.states.contains("focused") && $0.depth > 0 }.map(\.name)
        }
        // The title of a panel that floats may keep a focus of its own: no key moves it.
        let (inPanel, inMain) = (try focused(in: "kinds"), try focused(in: "mullion demo"))
        try app.ok("window kinds")
        if way == "its menu" {
            try app.ok("key →")
            try app.ok("window mullion demo")
            #expect(try line("AXRadioButton/AXTabButton", "motion", in: app).states.contains("selected"))
            try app.ok("window kinds")
        }
        try app.ok("key tab")
        #expect(try focused(in: "kinds") == inPanel)
        let after = try focused(in: "mullion demo")
        #expect(!after.isEmpty && after != inMain && after != ["motion"])
    }

    // SPEC 23: "A tool window that was chosen gets it only while it has the keyboard, as a person's does". That holds for
    // a key the driver offers to the window itself too.
    @Test func aKeyForAPanelWithoutTheKeyboardGoesToTheWindowThatHasIt() throws {
        let app = try panels()
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        try click(try box("AXMenuItem", "Float", in: app), in: app)
        try click(try box("AXRadioButton/AXTabButton", "stage", in: app), in: app)
        // The panel's title has the focus there still, and a menu for this key.
        try app.ok("window kinds")
        try app.ok("key ⌃return")
        #expect(try menu(of: app).isEmpty)
        try click(try box("AXRow", "label", in: app), in: app)
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        #expect(try !menu(of: app).isEmpty)
    }

    // SPEC 4: a menu has the keyboard while it is open, and the window that had it before gets it back as it closes. The
    // menu of a panel that floats is opened by a right click on its title while the main window has the keys.
    @Test(arguments: ["escape", "a press beside it"]) func theKeysGoBackAsTheMenuOfAFloatingPanelCloses(by way: String)
        throws
    {
        let app = try panels()
        func title() throws -> String {
            let title = try app.tree().first { $0.name == "kinds" && $0.states.contains("expanded") }
            let box = try #require(title?.box)
            return "\(Int(box.minX) + 40) \(Int(box.minY) + 14)"
        }
        try app.ok("click \(title()) right")
        try click(try box("AXMenuItem", "Float", in: app), in: app)
        try reachStageByKey(in: app)
        try app.ok("window kinds")
        try app.ok("click \(title()) right")
        #expect(try !menu(of: app).isEmpty)
        try app.ok("key ↓")
        #expect(try app.tree().contains { $0.role == "AXMenuItem" && $0.states.contains("selected") })
        try app.ok(way == "escape" ? "key escape" : "click 2 190")
        #expect(try menu(of: app).isEmpty)
        try app.ok("key →")
        try app.ok("window mullion demo")
        #expect(try line("AXRadioButton/AXTabButton", "motion", in: app).states.contains("selected"))
    }

    // CONTROLS, "Menu": it "closes on a click outside", in another window of the app too, and that press does there
    // what it does without a menu.
    @Test(arguments: [false, true]) func aMenuClosesOnAClickInAnotherWindow(asked: Bool) throws {
        let app = try panels()
        try app.ok("key ⌘,")
        if asked {
            let title = try box("AXGroup", "kinds", in: app)
            try app.ok("click \(Int(title.minX) + 40) \(Int(title.minY) + 14) right")
        } else {
            try click(try box("AXMenuButton", "Layout", in: app), in: app)
        }
        #expect(try !menu(of: app).isEmpty)
        try app.ok("window Settings")
        let field = try #require(try app.tree().first { $0.role == "AXTextField/AXSearchField" }?.box)
        try click(field, in: app)
        try app.ok("text \"undo\"")
        #expect(try app.tree().contains { $0.role == "AXTextField/AXSearchField" && $0.value == "undo" })
        try app.ok("window mullion demo")
        #expect(try menu(of: app).isEmpty)
    }

    // CONTROLS, "Split": "Spoken: 'splitter between kinds and stage, 190 points'." The line over a folded
    // panel cannot move, and still says how long the area before it is.
    @Test func theLineOverAFoldedPanelSaysTheLengthOfTheAreaBeforeIt() throws {
        let app = try panels()
        let kinds = try box("AXGroup", "kinds", in: app)
        let line = try line("AXSplitter", "Between kinds and themes", in: app)
        let said = try #require(line.value?.split(separator: " ").first.flatMap { Double($0) })
        let top = try #require(line.box).midY
        #expect(said > 100 && abs(said - (top - kinds.minY)) <= 1)
    }

    // Every action can be undone. The kind a press on "Add" made is taken back by ⌘Z.
    @Test func theKindThatWasAddedIsTakenBackByUndo() throws {
        let app = try panels()
        func kinds() throws -> Int { try app.tree().filter { $0.role == "AXRow" }.count }
        let before = try kinds()
        try click(try box("AXButton", "Add", in: app), in: app)
        #expect(try kinds() == before + 1)
        try app.ok("key ⌘z")
        #expect(try kinds() == before)
    }

    // Nothing gets lost. The demo's messages come back by a button of the page, a step that is taken says what it
    // did, and what it made possible is on.
    @Test func theDemosMessagesSayWhatHappenedAndComeBack() throws {
        let app = try DrivenApp(["--page", "messages"])
        try app.ok("wait")
        func names(_ role: String) throws -> [String] { try app.tree().filter { $0.role == role }.map(\.name) }
        func isOff(_ name: String) throws -> Bool { try line("AXButton", name, in: app).states.contains("off") }
        #expect(try isOff("Export"))
        try click(try box("AXButton", "Bring in recordings", in: app), in: app)
        #expect(try names("AXStaticText").contains("the demo has no recordings to bring in"))
        try click(try box("AXLink", "Free up space", in: app), in: app)
        #expect(try names("AXStaticText").contains("space was freed: export can run again"))
        #expect(try !isOff("Export") && !names("AXLink").contains("Free up space"))
        try click(try box("AXButton", "Dismiss", in: app), in: app)
        #expect(try !names("AXButton").contains("Dismiss"))
        try click(try box("AXButton", "Show the messages again", in: app), in: app)
        #expect(try names("AXButton").contains("Dismiss") && names("AXLink").contains("Free up space"))
        #expect(try isOff("Export"))
    }

    // CONTROLS, "Title bar": "The parts in the bar are reached by tab like any others." SPEC 13: focus order
    // is reading order, so the bar's parts come first: the layout button, the workspace tabs, then the panels.
    @Test func tabReachesThePartsOfTheTitleBarFirst() throws {
        let app = try panels()
        func focused() throws -> [String] {
            try app.tree().filter { $0.states.contains("focused") }.map { "\($0.role) \($0.name)" }
        }
        try app.ok("key tab")
        #expect(try focused() == ["AXMenuButton Layout"])
        try app.ok("key tab")
        #expect(try focused() == ["AXRadioButton/AXTabButton design"])
        try app.ok("key tab")
        #expect(try focused() == ["AXGroup kinds"])
        try app.ok("key ⇧tab")
        try app.ok("key ⇧tab")
        #expect(try focused() == ["AXMenuButton Layout"])
    }

    // SPEC 7: "close window ⌘W". The window of a panel that floats closes by it, and the panel is then in
    // the layout menu as hidden: nothing is lost.
    @Test func closingTheWindowOfAFloatingPanelHidesThePanel() throws {
        let app = try panels()
        try app.ok("key ⌃tab")
        try app.ok("key ⌃return")
        try click(try box("AXMenuItem", "Float", in: app), in: app)
        try app.ok("window kinds")
        try click(try box("AXRow", "label", in: app), in: app)
        try app.ok("key ⌘w")
        #expect(try app.send("window kinds") == ["error no window has that title"])
        try app.ok("window mullion demo")
        try click(try box("AXMenuButton", "Layout", in: app), in: app)
        #expect(try withoutPlace(line("AXMenuItem", "kinds", in: app).value ?? "") == "hidden")
    }

    // The same after a press that gives the panel's window no keyboard, as on its title: it closes and not the main window
    // behind it, which goes on.
    @Test func afterAPressOnATitleCloseWindowClosesThePanelsWindow() throws {
        let app = try panels()
        try click(try box("AXGroup", "parts", in: app), right: true, in: app)
        try click(try box("AXMenuItem", "Float", in: app), in: app)
        func pressTitle() throws {
            try app.ok("window parts")
            let title = try app.tree().last { $0.role == "AXGroup" && $0.name == "parts" }?.box
            try click(try #require(title), in: app)
        }
        try pressTitle()
        // The key goes to the window that has the keyboard, the main one.
        try app.ok("key ⌘w")
        #expect(try app.send("window parts") == ["error no window has that title"])
        try app.ok("window mullion demo")
        try click(try box("AXMenuButton", "Layout", in: app), in: app)
        #expect(try withoutPlace(line("AXMenuItem", "parts", in: app).value ?? "") == "hidden")
    }

    // CONTROLS, "Panel": "a menu with move, float, hide and help." SPEC 8: "float a panel … or 'float' in its menu |
    // 'dock' in its menu, or reset". Whatever undoes an action sits exactly where the action was started: "Dock" is
    // the line of the menu that "Float" was.
    @Test func dockStandsOnTheLineWhereFloatStoodAndAResetDocksToo() throws {
        let app = try panels()
        try click(try box("AXGroup", "kinds", in: app), right: true, in: app)
        #expect(try menu(of: app) == ["Move To", "Float", "Hide", "Help for kinds"])
        try app.ok("key escape")
        func float() throws -> [TreeLine] {
            try click(try box("AXGroup", "parts", in: app), right: true, in: app)
            let lines = try app.tree().filter { $0.role == "AXMenuItem" }
            try click(try #require(lines.first { $0.name == "Float" }?.box), in: app)
            return lines
        }
        let docked = try float()
        #expect(docked.map(\.name) == ["Move To", "Float", "Hide"])
        #expect(try groups(of: app) == ["kinds", "themes", "stage"])
        // The panel's own window: the same three lines, and "Dock" is the second, as "Float" was.
        // (The window's own group has the panel's name too: the panel's title is the last of that name.)
        try app.ok("window parts")
        let title = try app.tree().last { $0.role == "AXGroup" && $0.name == "parts" }?.box
        try click(try #require(title), right: true, in: app)
        let floating = try app.tree().filter { $0.role == "AXMenuItem" }
        #expect(floating.map(\.name) == ["Move To", "Dock", "Hide"])
        // A panel that floats is beside no other: "move to" is there and off, so that no line changes its place.
        #expect(floating.map { $0.states.contains("off") } == [true, false, false])
        #expect(
            floating.map { ($0.box?.minY ?? 0) - (floating.first?.box?.minY ?? 0) }
                == docked.map { ($0.box?.minY ?? 0) - (docked.first?.box?.minY ?? 0) })
        try click(try #require(floating.first { $0.name == "Dock" }?.box), in: app)
        #expect(try app.send("window parts") == ["error no window has that title"])
        try app.ok("window mullion demo")
        #expect(try groups(of: app) == ["kinds", "themes", "stage", "parts"])
        // A reset docks it too.
        _ = try float()
        #expect(try groups(of: app) == ["kinds", "themes", "stage"])
        try click(try box("AXMenuButton", "Layout", in: app), in: app)
        try click(try box("AXMenuItem", "Reset This Workspace", in: app), in: app)
        try app.ok("key escape")
        #expect(try groups(of: app) == ["kinds", "themes", "stage", "parts"])
        #expect(try app.send("window parts") == ["error no window has that title"])
    }

    // The same for a drag: what was dragged is dragged back, and everything stands where it stood. A tab is pulled
    // out by its title and put back by its title; an area is folded by its line and unfolded by the same line, which
    // waits at the edge.
    @Test func aTabPulledOutAndAnAreaFoldedComeBackByWhatMovedThem() throws {
        let app = try panels()
        func places() throws -> [String] {
            try app.tree().filter {
                ["AXRadioButton/AXTabButton", "AXSplitter"].contains($0.role)
                    || $0.role == "AXGroup" && !$0.states.isDisjoint(with: ["expanded", "collapsed"])
                        // The stack's group has the name of the tab in front: the one dropped last.
                        && !["stage", "motion"].contains($0.name)
            }
            .map { "\($0.role) \($0.name) \($0.box.map { "\($0)" } ?? "")" }
        }
        let first = try places()
        let motion = try box("AXRadioButton/AXTabButton", "motion", in: app)
        try app.ok("drag \(Int(motion.midX)) \(Int(motion.midY)) 560 400")
        try app.ok("wait")
        // Out of the stack: a panel of its own, with a title of its own.
        let title = try box("AXGroup", "motion", in: app)
        let tabs = try app.tree().filter { $0.role == "AXRadioButton/AXTabButton" }.map(\.name)
        #expect(!tabs.contains("motion"))
        let stage = try box("AXGroup", "stage", in: app)
        try app.ok("drag \(Int(title.midX)) \(Int(title.midY)) \(Int(stage.midX)) \(Int(stage.midY))")
        try app.ok("wait")
        #expect(try places() == first)

        let line = try box("AXSplitter", "Between kinds and stage", in: app)
        try app.ok("drag \(Int(line.midX)) 300 2 300")
        try app.ok("wait")
        #expect(try groups(of: app) == ["motion", "parts"])
        let folded = try self.line("AXSplitter", "Between kinds and stage", in: app)
        #expect(folded.value == "0 points" && folded.box?.minX == 0)
        try app.ok("drag 3 300 \(Int(line.midX)) 300")
        try app.ok("wait")
        #expect(try places() == first)
    }

    // CONTROLS, "Tabs": a panel dropped onto a stack comes to its front. A drop is a new act and not an undo, and the
    // panel just dropped is the one the user works with. The stack's group is named after its front panel.
    @Test func aTabDroppedBackOntoItsStackComesToTheFront() throws {
        let app = try panels()
        let motion = try box("AXRadioButton/AXTabButton", "motion", in: app)
        try app.ok("drag \(Int(motion.midX)) \(Int(motion.midY)) 560 400")
        try app.ok("wait")
        let title = try box("AXGroup", "motion", in: app)
        let stage = try box("AXGroup", "stage", in: app)
        try app.ok("drag \(Int(title.midX)) \(Int(title.midY)) \(Int(stage.midX)) \(Int(stage.midY))")
        try app.ok("wait")
        let tree = try app.tree()
        let tabs = tree.filter { $0.role == "AXRadioButton/AXTabButton" && ["stage", "motion"].contains($0.name) }
        #expect(tabs.map { "\($0.name) \($0.states.contains("selected"))" } == ["stage false", "motion true"])
        let groups = tree.filter { $0.role == "AXGroup" && ["stage", "motion"].contains($0.name) }
        #expect(groups.map(\.name) == ["motion"])
    }

    // SPEC 8: "Each keeps its own arrangement, and each can be reset on its own." A reset in one workspace
    // leaves what was changed in another.
    @Test func aResetOfOneWorkspaceLeavesTheOthersAsTheyAre() throws {
        let app = try panels()
        try click(try box("AXGroup", "parts", in: app), right: true, in: app)
        try click(try box("AXMenuItem", "Hide", in: app), in: app)
        #expect(try groups(of: app) == ["kinds", "themes", "stage"])
        // The other workspace: one of its panels is hidden, then it is reset.
        try app.ok("key ⌥⇧1")
        try app.ok("wait")
        #expect(try layout(of: app).prefix(2) == ["viewer, shown", "timeline, shown"])
        try click(try box("AXMenuItem", "timeline", in: app), in: app)
        #expect(try layout(of: app).prefix(2) == ["viewer, shown", "timeline, hidden"])
        try click(try box("AXMenuItem", "Reset This Workspace", in: app), in: app)
        #expect(try layout(of: app).prefix(2) == ["viewer, shown", "timeline, shown"])
        try app.ok("key escape")
        // The first one kept its own: "parts" is still hidden there, and its own reset brings it back.
        try app.ok("key ⌥⇧2")
        try app.ok("wait")
        #expect(try groups(of: app) == ["kinds", "themes", "stage"])
        #expect(try layout(of: app)[4] == "parts, hidden")
        try click(try box("AXMenuItem", "Reset This Workspace", in: app), in: app)
        #expect(try groups(of: app) == ["kinds", "themes", "stage", "parts"])
    }

    // CONTROLS, "Menu": "Pointer: a menu never opens under a moving pointer by itself." Not over the button
    // that opens one, and not over a line that has a menu of its own: each waits for a click.
    @Test func noMenuOpensUnderAPointerThatOnlyMoves() throws {
        let app = try DrivenApp(["--page", "commands", "--still"])
        try app.ok("wait")
        func lines() throws -> [String] { try app.tree().filter { $0.role == "AXMenuItem" }.map(\.name) }
        let button = try box("AXMenuButton", "Clip", in: app)
        try app.ok("move \(Int(button.midX)) \(Int(button.midY))")
        for _ in 0..<3 { try app.ok("wait") }
        #expect(try lines().isEmpty)
        try click(button, in: app)
        let first = try lines()
        #expect(first == ["Split clip", "Snap", "Paste clip", "Tool"])
        let tool = try box("AXMenuItem", "Tool", in: app)
        try app.ok("move \(Int(tool.midX)) \(Int(tool.midY))")
        for _ in 0..<3 { try app.ok("wait") }
        try app.ok("move \(Int(tool.midX) + 3) \(Int(tool.midY) + 2)")
        for _ in 0..<3 { try app.ok("wait") }
        #expect(try lines() == first)
        try click(tool, in: app)
        #expect(try lines() == first + ["Play", "Record", "Zoom", "Lock"])
    }

    @Test func aDialogShowsAfterAPressAndNotBefore() throws {
        let app = try DrivenApp(["--page", "messages"])
        try app.ok("wait")
        func buttons() throws -> [String] { try app.tree().filter { $0.role == "AXButton" }.map(\.name) }
        let atRest = try buttons()
        #expect(
            atRest == ["Bring in recordings", "Dismiss", "Remove every clip…", "Export", "Show the messages again"])
        try click(try box("AXButton", "Remove every clip…", in: app), in: app)
        #expect(try buttons() == ["Keep the clips", "Remove 12 clips"])
        try app.ok("key escape")
        #expect(try buttons() == atRest)
    }

    // A layer over the content is the surface's overlay or its tooltip, and the library hands the overlay over in
    // these files alone: menus, the dialog and command search. The picture of a thing being dragged is a part of its
    // own list or workspace. A new file here is a new layer: it is one of the five of SPEC 14, or it is not built.
    @Test func onlyMenusTheDialogAndCommandSearchAreOpenedOverTheContent() throws {
        let folder = Self.repository.appendingPathComponent("Sources/Mullion")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var opens: Set<String> = []
        var sets: Set<String> = []
        // The other ways to put something over a window's content: a window or a panel of the system's, a
        // view or a layer laid in. Each is held to the files that make the windows, the text fields' own
        // views, the tiles' layer, the system's colour picker and its file dialogs. The library's own window
        // classes, which wear either frame (`FrameWindow.swift`), are made as the system's are.
        var others: [String: Set<String>] = [:]
        let ways = [
            "window": "(NS|Frame)(Window|Panel|Popover|Alert)\\(|addChildWindow|beginSheet|orderFront\\(",
            "view": "addSubview\\(", "layer": "addSublayer\\(|insertSublayer\\(",
        ]
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let code = text.components(separatedBy: "\n").map { line in
                line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
            }
            let name = file.lastPathComponent
            if code.contains(where: { $0.range(of: "surface\\??\\.open\\(", options: .regularExpression) != nil }) {
                opens.insert(name)
            }
            if code.contains(where: {
                $0.range(of: "\\boverlay = (?!nil)|\\(tip, tipOwner\\) = \\(new", options: .regularExpression) != nil
            }) {
                sets.insert(name)
            }
            for (way, shape) in ways
            where code.contains(where: { $0.range(of: shape, options: .regularExpression) != nil }) {
                others[way, default: []].insert(name)
            }
        }
        #expect(others["window"] == ["ColorPicker.swift", "SetFiles.swift", "WindowHost.swift"])
        // SPEC 11: "A system view can be hosted", and "Things that move sit on their own layer": the hosted
        // view and the layers of a custom part's movers. Both lie in their part's box and open nothing.
        #expect(others["view"] == ["Editing.swift", "EditingAreas.swift", "Hosted.swift"])
        // CONTROLS, "Scroll", Cost: the strips of a scrolled area are its content, on layers that move with it.
        #expect(others["layer"] == ["CustomNode.swift", "Strips.swift", "Surface.swift"])
        #expect(
            opens == [
                "Button.swift", "ColorField.swift", "DeskMenus.swift", "DeskNode.swift", "Dialog.swift", "Node.swift",
                "PanelBar.swift", "Select.swift", "TableHead.swift",
            ])
        #expect(sets == ["Overlay.swift", "SurfaceHints.swift"])
        // No public item makes a layer by another name.
        let list = try String(contentsOf: Self.repository.appendingPathComponent("public-api.txt"), encoding: .utf8)
        let other = "(?i)toast|popover|overlay|banner|popup|snackbar|notification|alert|sheet|hud"
        #expect(list.range(of: other, options: .regularExpression) == nil)
    }
}
