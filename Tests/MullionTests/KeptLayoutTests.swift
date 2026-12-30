import AppKit
import Testing
import os

@testable import Mullion

// SPEC 8: "Arrangements are saved as readable text in the settings file, by panel id." SPEC 16: "A bad file
// (theme, settings, shortcut set, arrangement) is never trusted." Here the arrangements go through the
// settings file itself, written by one run and read by the next.

@MainActor @Suite struct KeptLayouts {
    typealias Spot = Arrangement.Spot

    let look: Look
    let folder: URL
    var file: URL { folder.appendingPathComponent(Settings.fileName) }

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
        folder = try scratchFolder()
    }

    /// [kinds over themes] | stage | parts: a split inside a split, whose first area folds.
    private var window: Window {
        Window("app") {
            Workspaces {
                Workspace("edit") {
                    Split {
                        Area("side", smallest: 120, folds: true) {
                            Split(.down) {
                                Panel("kinds") { Text("window") }
                                Panel("themes") { Text("dark") }
                            }
                        }
                        Area("middle", share: 3) { Panel("stage") { Text("the stage") } }
                        Panel("parts") { Text("title bar") }
                    }
                }
                Workspace("design") { Panel("canvas") { Text("drawing") } }
            }
        }
    }

    /// The window as one run of the app shows it, with the settings of the folder.
    /// Another window of the same run has its settings and its commands.
    private func run(
        _ shown: Window? = nil, beside other: (surface: Surface, settings: Settings)? = nil
    ) -> (surface: Surface, settings: Settings) {
        let settings = other?.settings ?? Settings(folder: folder)
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.commands = other?.surface.commands ?? CommandBook { [] }
        surface.deskStore = settings.deskStore
        surface.adopt(Chrome.node(for: shown ?? window))
        surface.layoutSubtreeIfNeeded()
        return (surface, settings)
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    private func shown(_ surface: Surface) -> [String] { surface.desk?.panels.map(\.panel.id) ?? [] }

    private func states(_ surface: Surface) throws -> [String: String] {
        let desk = try #require(surface.desk?.desk)
        let rows = desk.layoutEntries(look: look).map(\.row).filter { $0.said != nil }
        return Dictionary(rows.map { ($0.name, $0.said ?? "") }) { first, _ in first }
    }

    @Test func aSplitInsideASplitAndAKeptArrangementAreReadBackByTheNextRun() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = run()
        let desk = try #require(first.surface.desk?.desk)
        desk.saveOrRemove()
        desk.change { $0.put("parts", at: .bottom, of: "kinds") }
        first.settings.wait()
        #expect(first.settings.problems.isEmpty)

        let second = run()
        #expect(second.settings.problems.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(Settings.setAsideName).path))
        let again = try #require(second.surface.desk?.desk)
        #expect(again.saved.map(\.name) == ["Arrangement 1"])
        #expect(again.space?.now == desk.space?.now)
        #expect(shown(second.surface) == ["kinds", "parts", "themes", "stage"])
    }

    // An area that is no longer than its panels want is so in the next run too, until the user moves its line; and its least
    // length, a token of the app's, is kept by name. Neither is believed of a file where the app says nothing of it.
    @Test func anAreaThatHugsAndItsLeastLengthAreReadBackByTheNextRun() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        func window(hugs: Bool = true) -> Window {
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split(.down) {
                            Split {
                                Panel("source") { Text("a file") }
                                Panel("viewer") { Text("picture") }
                            }
                            if hugs {
                                Area("low", smallest: .sizeBar, hugs: true) { Panel("timeline") { box(80, 60) } }
                            } else {
                                Panel("timeline") { box(80, 60) }
                            }
                        }
                    }
                }
            }
        }
        func split(_ surface: Surface) throws -> SplitNode { try #require(find(SplitNode.self, in: surface.root)) }
        let first = run(window())
        let short = try split(first.surface).lengths[1]
        #expect(short < 150 && short > 60)
        // Kept with another change of the arrangement: it still hugs.
        let upper = try #require(find(SplitNode.self, in: split(first.surface).holders[0]))
        upper.set(line: 0, before: 200)
        first.settings.wait()
        #expect(try String(contentsOf: file, encoding: .utf8).contains("size.bar"))
        let second = run(window())
        #expect(second.settings.problems.isEmpty)
        #expect(try split(second.surface).lengths[1] == short)
        // The line is moved: the length is the user's from here on, in the next run too.
        try split(second.surface).set(line: 0, before: 150)
        second.settings.wait()
        second.surface.layoutSubtreeIfNeeded()
        let long = try split(second.surface).lengths[1]
        #expect(long > short + 50)
        let third = run(window())
        #expect(try abs(split(third.surface).lengths[1] - long) < 1)
        // A double-click in that run brings the app's own back.
        try split(third.surface).reset()
        third.surface.layoutSubtreeIfNeeded()
        #expect(try split(third.surface).lengths[1] == short)
        third.settings.wait()
        // An app whose area says neither gets neither from the file, also not a token that nothing gives.
        let text = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(
            of: "size.bar", with: "app.size.gone")
        try text.write(to: file, atomically: true, encoding: .utf8)
        #expect(try split(run(window(hugs: false)).surface).lengths[1] > short + 50)
        #expect(try split(run(window()).surface).lengths[1] > 60)
    }

    // SPEC 8: "two windows with workspaces of one name share their arrangements". What the user keeps under a
    // workspace's name is one list, whichever window it is kept, shown or removed in: nothing done in one window
    // takes an arrangement kept in the other out of the file, and each command runs in both.
    @Test func twoWindowsOfOneWorkspaceShareTheArrangementsTheUserKeeps() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = run()
        let second = run(beside: first)
        let (one, two) = (try #require(first.surface.desk?.desk), try #require(second.surface.desk?.desk))
        func names(_ desk: Desk) -> [String] { desk.layoutEntries(look: look).map(\.row.name) }
        func inFile() throws -> [String]? {
            first.settings.wait()
            return Settings(folder: folder).kept.workspaces?["edit"]?.saved?.map(\.name)
        }
        one.change { $0.put("parts", at: .left) }
        one.saveOrRemove()
        let kept = one.space?.now
        // A panel folded, another workspace and back, a reset: none of them is about what the user keeps.
        two.fold("kinds", true)
        #expect(try inFile() == ["Arrangement 1"])
        two.show("design")
        two.show("edit")
        two.resetOrUndo()
        #expect(try inFile() == ["Arrangement 1"])
        // The second window lists it, and one kept there comes after it.
        #expect(names(two).contains("Arrangement 1"))
        two.change { $0.put("stage", at: .bottom) }
        two.saveOrRemove()
        #expect(try inFile() == ["Arrangement 1", "Arrangement 2"])
        #expect(names(one).contains("Arrangement 2"))
        let book = try #require(first.surface.commands)
        #expect(book.run("view.arrangement.edit.Arrangement 1", on: second.surface) && two.space?.now == kept)
        // Removed in the window it was not kept in, it is gone from both, and the other stays.
        two.saveOrRemove()
        one.fold("themes", true)
        #expect(try inFile() == ["Arrangement 2"] && !names(one).contains("Arrangement 1"))
        #expect(book.find("view.arrangement.edit.Arrangement 1") == nil)
        #expect(book.run("view.arrangement.edit.Arrangement 2", on: first.surface))
    }

    // SPEC 8: "Arrangements are saved as readable text in the settings file, by panel id." SPEC 4: the file
    // "is read as hostile input", so it holds splits inside splits only so deep. The deepest arrangement that
    // is sound is one the file can hold, as the arrangement on screen and as a kept one.
    @Test func theDeepestArrangementThatIsSoundIsOneTheFileHolds() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var spot = Spot(tabs: ["p0"], front: "p0")
        for depth in 1...Arrangement.deepest {
            spot = Spot(
                areas: [spot, Spot(tabs: ["p\(depth)"], front: "p\(depth)")], isAcross: depth.isMultiple(of: 2))
        }
        let deep = Arrangement(root: spot)
        #expect(deep.isSound)
        let kept = Desk.Kept(now: deep, saved: [Desk.Saved(name: "deep", arrangement: deep)])
        let settings = Settings(folder: folder)
        settings.keep(workspace: "edit", ["edit": kept])
        settings.save()
        settings.wait()
        let read = Settings(folder: folder)
        #expect(read.problems.isEmpty && read.kept.workspaces?["edit"] == kept)
    }

    // "A panel that is folded beside others keeps its width", in the next run too: the panel was not open there yet.
    @Test func aFoldedPanelIsAsWideInTheNextRunAsItWasOpen() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        /// The panel was widened by what it held; at the start of a run it holds less.
        func app(_ smallest: Double) -> Window {
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Area("side", share: 0.01) { Panel("tools", smallest: smallest) { Text("a tool") } }
                            Panel("stage") { Text("the stage") }
                        }
                    }
                }
            }
        }
        func side(_ surface: Surface) throws -> (panel: PanelNode, wide: Double) {
            surface.layoutSubtreeIfNeeded()
            let panel = try #require(surface.desk?.panels.first { $0.panel.id == "tools" })
            return (panel, panel.frame.width)
        }
        let first = run(app(400))
        let open = try side(first.surface).wide
        let tools = try side(first.surface).panel
        tools.set(folded: true)
        #expect(try side(first.surface).wide == open)
        first.settings.wait()
        let second = run(app(100))
        #expect(second.settings.problems.isEmpty)
        #expect(try side(second.surface).panel.isFolded && side(second.surface).wide == open)
        second.settings.wait()
        // A file of an earlier version has no widths, and opens.
        var written = try #require(String(data: Data(contentsOf: file), encoding: .utf8))
        let widths = try #require(written.range(of: #",?\s*"widths"\s*:\s*\{[^}]*\}"#, options: .regularExpression))
        written.removeSubrange(widths)
        try Data(written.utf8).write(to: file)
        let third = run(app(100))
        #expect(third.settings.problems.isEmpty)
        #expect(try side(third.surface).panel.isFolded && side(third.surface).wide < open)
    }

    // Finding 205: "It follows its parts as they grow, and does not shrink again until the split has another width", also
    // where another workspace was shown meanwhile, and in the next run.
    @Test func anAreaThatGrewIsAsLongAfterAnotherWorkspaceAndInTheNextRun() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // Each run has a window and values of its own: one window keeps one desk, which writes to its first settings.
        func app(_ tall: Value<Double>, _ front: Value<String>) -> Window {
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split(.down) {
                            Panel("viewer") { Text("picture") }
                            Area("low", hugs: true) {
                                Tabs(front: front) {
                                    Panel("timeline") { Switcher(tall) { box(80, $0) } }
                                    Panel("mixer") { box(80, 30) }
                                }
                            }
                        }
                    }
                    Workspace("export") { Panel("list") { Text("files") } }
                }
            }
        }
        func low(_ surface: Surface) throws -> Double {
            surface.layoutSubtreeIfNeeded()
            return try #require(find(SplitNode.self, in: surface.root)?.lengths.last)
        }
        var (tall, front) = (Value(60.0), Value("timeline"))
        let first = run(app(tall, front))
        let desk = try #require(first.surface.desk?.desk)
        let short = try low(first.surface)
        tall.value = 160
        #expect(try low(first.surface) == short + 100)
        tall.value = 60
        #expect(try low(first.surface) == short + 100)
        desk.show("export")
        first.surface.layoutSubtreeIfNeeded()
        desk.show("edit")
        #expect(try low(first.surface) == short + 100)
        // It grows on from there, and the app's end writes it though nothing was arranged since.
        tall.value = 180
        #expect(try low(first.surface) == short + 120)
        tall.value = 60
        _ = try low(first.surface)
        desk.write()
        first.settings.wait()

        (tall, front) = (Value(60.0), Value("timeline"))
        let second = run(app(tall, front))
        #expect(second.settings.problems.isEmpty)
        #expect(try low(second.surface) == short + 120)
        // Another panel in front of the stack is another area: as long as that one wants, and so after a visit elsewhere.
        front.value = "mixer"
        #expect(try low(second.surface) == short - 30)
        let again = try #require(second.surface.desk?.desk)
        again.show("export")
        second.surface.layoutSubtreeIfNeeded()
        again.show("edit")
        #expect(try low(second.surface) == short - 30)
        front.value = "timeline"
        #expect(try low(second.surface) == short)
        // In another width what it had grown to is over, for good.
        tall.value = 160
        _ = try low(second.surface)
        tall.value = 60
        #expect(try low(second.surface) == short + 100)
        again.write()
        second.settings.wait()
        #expect(try String(contentsOf: file, encoding: .utf8).contains("\"grown\""))
        second.surface.setFrameSize(CGSize(width: 700, height: 500))
        #expect(try low(second.surface) == short)
        second.surface.setFrameSize(CGSize(width: 800, height: 500))
        #expect(try low(second.surface) == short)
        again.show("export")
        again.show("edit")
        #expect(try low(second.surface) == short)
        second.settings.wait()
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("\"grown\""))
        // "Reset this workspace" is the start again.
        again.change { $0.put("viewer", at: .bottom, of: "timeline") }
        again.change { $0.put("viewer", at: .top, of: "timeline") }
        tall.value = 160
        _ = try low(second.surface)
        tall.value = 60
        _ = try low(second.surface)
        again.setHidden("mixer", true)
        again.resetOrUndo()
        #expect(try low(second.surface) == short)
    }

    // The same through a whole program: a window is made without a size and laid out as wide as it was, and the program's end
    // notes what grew.
    @Test func anAreaThatGrewIsAsLongWhenTheProgramStartsAgain() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let tall = Value(60.0)
        func start() throws -> (program: Program, low: Double) {
            let program = Program(look: look, settings: Settings(folder: folder), undo: .builtIn, driven: true)
            program.open(
                Window("app", width: 640, height: 480) {
                    Workspaces {
                        Workspace("edit") {
                            Split(.down) {
                                Panel("viewer") { Text("picture") }
                                Area("low", hugs: true) { Panel("timeline") { Switcher(tall) { box(80, $0) } } }
                            }
                        }
                    }
                })
            return (program, try low(program))
        }
        func low(_ program: Program) throws -> Double {
            let surface = try #require(program.hosts.first?.surface)
            surface.drawNow()
            return try #require(find(SplitNode.self, in: surface.root)?.lengths.last)
        }
        let (first, short) = try start()
        tall.value = 160
        #expect(try low(first) == short + 100)
        tall.value = 60
        #expect(try low(first) == short + 100)
        first.keep()
        first.settings.wait()
        for host in first.hosts { host.window.close() }
        let (second, long) = try start()
        #expect(second.settings.problems.isEmpty && long == short + 100)
        for host in second.hosts { host.window.close() }
    }

    // Nothing gets lost. An area the line folded away is part of the arrangement: what the user does after it is
    // kept, the next run starts with the area folded, and the layout menu is the one place that brings its panels
    // back.
    @Test func anAreaFoldedAwayByItsLineIsKeptAndComesBackFromTheLayoutMenu() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = run()
        // The line between the side column and the stage.
        let line = try #require(find(SplitNode.self, in: first.surface.desk)?.lines.first)
        first.surface.focus(line)
        #expect(first.surface.keyPressed(.home))
        first.surface.layoutSubtreeIfNeeded()
        #expect(shown(first.surface) == ["stage", "parts"])
        #expect(
            try states(first.surface) == ["kinds": "folded", "themes": "folded", "stage": "shown", "parts": "shown"])
        first.surface.desk?.desk.setHidden("parts", true)
        first.settings.wait()
        #expect(first.settings.problems.isEmpty)

        let second = run()
        #expect(second.settings.problems.isEmpty)
        #expect(second.settings.kept.workspaces?["edit"]?.now?.hidden == ["parts"])
        #expect(shown(second.surface) == ["stage"])
        // The line is still there, and the menu opens the area.
        #expect(find(SplitNode.self, in: second.surface.desk)?.lines.count == 1)
        let desk = try #require(second.surface.desk?.desk)
        let kinds = try #require(desk.layoutEntries(look: look).first { $0.row.name == "kinds" })
        kinds.run?()
        second.surface.layoutSubtreeIfNeeded()
        #expect(shown(second.surface) == ["kinds", "themes", "stage"])
        #expect(try states(second.surface)["kinds"] == "shown")
        let side = try #require(second.surface.desk?.panels.first)
        #expect(side.frame.width >= 120)
    }

    // SPEC 8: "A reset can be undone … Each keeps its own arrangement." Inside a workspace the arrangement
    // says whether a panel is folded, also for a panel with a `folded` value of the app's: the value follows,
    // and the layout menu says what shows.
    @Test func theArrangementDecidesTheFoldOfAPanelWithAValueOfItsOwn() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        func app(_ folded: Value<Bool>) -> Window {
            Window("app") {
                Workspace("edit") {
                    Split(.down) {
                        Panel("kinds") { Text("window") }
                        Panel("themes", folded: folded) { Text("dark") }
                    }
                }
            }
        }
        func themes(_ surface: Surface) throws -> PanelNode {
            try #require(surface.desk?.panels.first { $0.panel.id == "themes" })
        }
        let folded = Value(true, undo: false)
        let first = run(app(folded))
        let desk = try #require(first.surface.desk?.desk)
        #expect(try themes(first.surface).isFolded)
        try themes(first.surface).set(folded: false)
        #expect(try !folded.value && states(first.surface)["themes"] == "shown")
        desk.resetOrUndo()
        #expect(try themes(first.surface).isFolded && folded.value)
        #expect(try states(first.surface)["themes"] == "folded")
        desk.resetOrUndo()
        #expect(try !themes(first.surface).isFolded && !folded.value)
        first.settings.wait()
        // The next run: the app writes its value as before, and the file says the panel was open.
        let again = Value(true, undo: false)
        let second = run(app(again))
        #expect(try !themes(second.surface).isFolded && !again.value)
        #expect(try states(second.surface)["themes"] == "shown")
    }

    // Errors are never swallowed. What the file cannot hold is said, once, and the rest stays.
    @Test func whatTheFileCannotHoldIsSaidAndNotDroppedInSilence() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(folder: folder)
        settings.keep(.pinned("light"), contrast: false, textStep: nil)
        let twice = Arrangement(root: Spot(tabs: ["a", "a"], front: "a"))
        settings.keep(workspace: "edit", ["edit": Desk.Kept(now: twice, saved: nil)])
        settings.keep(workspace: "edit", ["edit": Desk.Kept(now: twice, saved: nil)])
        #expect(settings.problems.count == 1 && settings.kept.workspaces == nil)
        #expect(settings.kept.choice == .pinned("light"))
    }

    // The reader takes a file of one megabyte at the most: a file that would be larger is not written, the
    // reason is said, and the file of before stays for the next start.
    @Test func aFileTheNextStartCouldNotReadIsNotWritten() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(folder: folder)
        settings.keep(.pinned("light"), contrast: false, textStep: nil)
        settings.save()
        settings.wait()
        let before = try Data(contentsOf: file)
        let keys = Dictionary(uniqueKeysWithValues: (0..<4000).map { ("clip.command.number.\($0)", [Key("k")]) })
        settings.keep(keySet: "Set 0", own: (0..<12).map { ShortcutSet("Set \($0)", keys: keys) })
        #expect(settings.kept.keySets?.count == 12)
        // The app is told on the thread that wrote, before the write has ended.
        let said = OSAllocatedUnfairLock(initialState: [String]())
        settings.failed = { problem in said.withLock { $0.append(problem) } }
        settings.save()
        settings.wait()
        #expect(try Data(contentsOf: file) == before)
        #expect(said.withLock { $0 } == [Words.settingsNotKept(Words.settingsTooMuch)])
        let next = Settings(folder: folder)
        #expect(next.problems.isEmpty && next.kept.choice == .pinned("light"))
    }

    // SPEC 16: "A broken file gives a plain message and leaves the current state as it was." A second
    // broken file does not take the place of the first one that was kept aside.
    @Test func aSecondBrokenFileIsKeptBesideTheFirst() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        for text in ["first {", "second {"] {
            try Data(text.utf8).write(to: file)
            let settings = Settings(folder: folder)
            #expect(settings.problems.count == 1)
            settings.keep(.pinned("light"), contrast: false, textStep: nil)
            settings.save()
            settings.wait()
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(names == ["settings.broken.2.json", "settings.broken.json", "settings.json"])
        let kept = try names.dropLast().map {
            String(decoding: try Data(contentsOf: folder.appendingPathComponent($0)), as: UTF8.self)
        }
        #expect(kept == ["second {", "first {"])
    }

    // The file reader is fuzzed with broken input, and must never crash, hang or over-read. The good file holds
    // workspaces, kept arrangements and a shortcut set, so that changed bytes reach their readers. Seeded: a failure
    // can be run again.
    @Test(.timeLimit(notBack)) func brokenFilesOfLayoutsAndSetsNeverCrashTheReader() throws {
        let time = OwnTime()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = run()
        let desk = try #require(first.surface.desk?.desk)
        desk.change { $0.stack("parts", on: "stage") }
        desk.saveOrRemove()
        desk.setHidden("themes", true)
        desk.fold("kinds", true)
        first.settings.keep(
            keySet: "Left hand", own: [ShortcutSet("Left hand", keys: ["edit.undo": [Key("u", .command)]])])
        first.settings.save()
        first.settings.wait()
        let good = [UInt8](try Data(contentsOf: file))
        #expect(good.count > 400)
        let start = try #require(desk.space?.start)
        var random = SeededRandom(state: 0x1A70)
        var (taken, reached) = (0, 0)
        for round in 0..<3_000 {
            // Bytes changed anywhere, or whole values: chains, long lists and names, numbers too large to be one.
            let isCrafted = round % 3 == 0
            let data =
                isCrafted ? crafted(String(decoding: good, as: UTF8.self), &random) : Data(mutate(good, &random))
            try data.write(to: file)
            if try readKept(data) != nil, isCrafted { reached += 1 }
            let read = Settings(folder: folder)
            #expect(read.kept.isSound)
            // Read whole and nothing said; or one line said, and what is used is the rest of the file or the
            // usual settings.
            #expect(read.problems.count <= 1)
            for kept in (read.kept.workspaces ?? [:]).values {
                taken += 1
                // What a workspace takes from the file is fitted to its own panels, whatever the file said.
                for arrangement in [kept.now].compactMap({ $0 }) + (kept.saved ?? []).map(\.arrangement) {
                    let fitted = arrangement.fitted(to: start)
                    #expect(fitted.isSound && Set(fitted.ids) == Set(start.ids))
                }
            }
        }
        // Some broken files are still settings with a workspace: a changed digit in a share is one.
        #expect(taken > 0)
        // Most crafted files are read value by value; the others nest too deep.
        #expect(reached > 500, "\(reached) of 1,000")
        time.isUnder(.seconds(60))
    }
}
