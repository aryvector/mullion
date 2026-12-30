import AppKit
import Testing

@testable import Mullion

// SPEC section 4, `Window.Compact`: one window that is small while the app shows a start page or a form, and has its own
// size for work. Neither size takes the place of the other.

@MainActor @Suite struct CompactWindows {
    let look: Look
    let settings = Settings(folder: nil)
    /// What the window shows: a page of its own, or the work.
    let page = Value<String?>("start", undo: false)
    let rows = ListValue((0..<3).map { "project \($0)" })

    init() throws {
        look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
    }

    private var window: Window {
        let (page, rows) = (page, rows)
        return Window(
            "w", width: 900, height: 600, smallestWidth: 700, smallestHeight: 500, remember: .named("main"),
            compact: page.map { page in page.map { .init(width: $0 == "form" ? 300 : 480, largestHeight: 320) } }
        ) {
            Workspaces(current: Value("start", undo: false), when: page.map { $0 == nil }) {
                Workspace(page: "start") {
                    Switcher(page) { page in
                        if page == "form" {
                            Text("name")
                        } else if page == "start" {
                            List(rows, selected: Value<Int?>(nil), named: "projects") { Text($0) }
                        }
                    }
                }
            }
        }
    }

    private func open(_ page: String?) throws -> (program: Program, host: WindowHost) {
        self.page.value = page
        let program = Program(
            look: look, settings: settings, undo: .builtIn, driven: true, commands: CommandBook { [] })
        program.open(window)
        let host = try #require(program.hosts.first)
        host.surface.layoutSubtreeIfNeeded()
        return (program, host)
    }

    private func turn(_ host: WindowHost, to page: String?) {
        self.page.value = page
        host.surface.layoutSubtreeIfNeeded()
    }

    /// The place of a window's title bar.
    private func bar(_ window: NSWindow) -> CGPoint { CGPoint(x: window.frame.minX, y: window.frame.maxY) }

    @Test(arguments: ["dark", "drawn"]) func aSmallWindowIsAsHighAsItsContentAndFollowsIt(theme: String) throws {
        if theme == "drawn" {
            let drawn = #"{ "format": 1, "name": "drawn", "parent": "dark", "base": { "window.frame": "drawn" } }"#
            let tokens = try TokenSet.bundled().adding(theme: Data(drawn.utf8))
            let look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
            look.choose(.pinned("drawn"))
            let host = WindowHost(window, look: look, undo: .builtIn, driven: true, kept: nil)
            defer { host.window.close() }
            #expect(host.window.frame.width == 480 && host.window.frame.height < 200)
            // Its edges are not Mullion's to pull either.
            #expect(host.surface.frameEdges(at: CGPoint(x: 1, y: 60)).isEmpty)
            return
        }
        let (_, host) = try open("start")
        defer { host.window.close() }
        let (window, row) = (host.window, look.theme[.sizeRow])
        let (small, top) = (window.frame.size, bar(window))
        #expect(small.width == 480 && small.height < 200, "\(small)")
        // Two more rows make it two rows higher, below its title bar.
        rows.append("project 3")
        rows.append("project 4")
        host.surface.layoutSubtreeIfNeeded()
        #expect(window.frame.size == CGSize(width: 480, height: small.height + 2 * row))
        #expect(bar(window) == top)
        // Up to its largest height, where the list scrolls.
        for number in 5..<60 { rows.append("project \(number)") }
        host.surface.layoutSubtreeIfNeeded()
        #expect(window.frame.size == CGSize(width: 480, height: 320) && bar(window) == top)
        // A form is as wide as it is told.
        turn(host, to: "form")
        #expect(window.frame.width == 300 && window.frame.height < 200 && bar(window) == top)
    }

    @Test func itsOwnSizeComesBackAndHoldsItsSmallestSizeAgain() throws {
        let (program, host) = try open(nil)
        let window = host.window
        defer { window.close() }
        #expect(window.frame.size == CGSize(width: 900, height: 600))
        window.setFrame(CGRect(x: 140, y: 150, width: 820, height: 540), display: false)
        host.surface.layoutSubtreeIfNeeded()
        let (own, top) = (window.frame, bar(window))
        turn(host, to: "start")
        #expect(window.frame.width == 480 && window.frame.height < 200 && bar(window) == top)
        // Nobody resizes or zooms it while it is small, and what is remembered is its own size.
        let small = window.frame
        host.resize(to: CGSize(width: 640, height: 500))
        window.performZoom(nil)
        #expect(host.windowWillResize(window, to: CGSize(width: 700, height: 700)) == small.size)
        #expect(window.frame == small)
        program.keep()
        #expect(settings.window("main") == own)
        // Moved by its title bar while it is small, it still goes back to the place it was left at.
        window.setFrameOrigin(CGPoint(x: 300, y: 300))
        turn(host, to: nil)
        #expect(window.frame == own)
        host.resize(to: CGSize(width: 100, height: 100))
        #expect(window.frame.size == CGSize(width: 700, height: 500))
    }

    @Test func startedSmallItsOwnSizeIsTheOneItWasLeftWithOrItsStartingSize() throws {
        // Nothing kept: nothing is kept of the small one, and the first of its own is the starting size.
        let (program, host) = try open("start")
        program.keep()
        #expect(settings.window("main") == nil)
        turn(host, to: nil)
        #expect(host.window.frame.size == CGSize(width: 900, height: 600))
        let room = try #require(host.window.screen).visibleFrame
        #expect(room.contains(host.window.frame))
        host.window.setFrame(CGRect(x: 120, y: 130, width: 800, height: 520), display: false)
        let own = host.window.frame
        turn(host, to: "start")
        host.window.close()
        #expect(settings.window("main") == own)
        // The next run starts small where the title bar was, and gives that size back.
        let (_, next) = try open("start")
        defer { next.window.close() }
        #expect(next.window.frame.width == 480 && next.window.frame.height < 200)
        #expect(bar(next.window) == CGPoint(x: own.minX, y: own.maxY))
        turn(next, to: nil)
        #expect(next.window.frame == own)
    }

    // The window is told as the system tells it, and never goes to full screen.
    @Test func inFullScreenItStaysAsItIsUntilItLeaves() throws {
        let (program, host) = try open(nil)
        let window = host.window
        defer { window.close() }
        window.setFrame(CGRect(x: 100, y: 120, width: 820, height: 540), display: false)
        let (own, screen) = (window.frame, try #require(window.screen).frame)
        let told = Notification(name: NSWindow.willEnterFullScreenNotification, object: window)
        func goes() {
            host.windowWillEnterFullScreen(told)
            window.setFrame(screen, display: false)
            host.windowDidEnterFullScreen(told)
        }
        func leaves(to frame: CGRect) {
            window.setFrame(frame, display: false)
            host.windowDidExitFullScreen(told)
            host.surface.layoutSubtreeIfNeeded()
        }
        goes()
        turn(host, to: "start")
        #expect(window.frame.size == screen.size)
        program.keep()
        #expect(settings.window("main") == own)
        leaves(to: own)
        #expect(window.frame.width == 480 && window.frame.height < 200)
        let small = window.frame
        goes()
        turn(host, to: nil)
        #expect(window.frame.size == screen.size)
        program.keep()
        #expect(settings.window("main") == own)
        leaves(to: small)
        #expect(window.frame == own)
    }

    // Command search makes a small window higher, and it is as high as its content again after.
    @Test func theSearchFitsInASmallWindow() throws {
        let (_, host) = try open("form")
        defer { host.window.close() }
        host.surface.commands = CommandBook { (0..<9).map { Command("a.\($0)", name: "do \($0)") {} } }
        let small = host.window.frame
        host.surface.openSearch()
        host.surface.layoutSubtreeIfNeeded()
        #expect(host.window.frame.height > small.height)
        host.surface.keyPressed(.escape)
        host.surface.layoutSubtreeIfNeeded()
        #expect(host.window.frame == small)
    }
}

/// `App.ran(_:)`: the app is told which of its commands ran, wherever it was run from.
@MainActor @Suite struct CommandsThatRan {
    final class Told { var ids: [String] = [] }

    struct Tasks: App {
        let told: Told
        let can = Value(false, undo: false)
        init() { told = Told() }
        init(told: Told) { self.told = told }
        var window: Window {
            Window("tasks") { Button(command: "task.add") }
        }
        var settings: Bool { false }
        var commands: [Command] {
            [
                Command("task.add", name: "add", keys: [.command("n")]) { [told] in told.ids.append("did it") },
                Command("task.off", name: "off", when: can) {},
            ]
        }
        func ran(_ command: String) { told.ids.append(command) }
    }

    @Test func theAppIsToldTheIdAfterTheCommandRan() throws {
        let told = Told()
        let program = Program.start(Tasks(told: told), driven: true, scratch: nil)
        program.open(Tasks(told: told).window)
        let surface = try #require(program.hosts.first).surface
        defer { program.hosts.first?.window.close() }
        surface.layoutSubtreeIfNeeded()
        // A key, a line of the menu bar or a row of command search, and a button.
        _ = program.commands.press(.command("n"), on: surface)
        #expect(program.commands.run("task.add", on: surface))
        let button = try #require(find(ButtonNode.self, in: surface.root))
        button.act()
        #expect(told.ids == ["did it", "task.add", "did it", "task.add", "did it", "task.add"])
        // One that is off did not run, and one of Mullion's own is none of the app's.
        #expect(!program.commands.run("task.off", on: surface))
        program.commands.run(Standard.search, on: surface)
        #expect(told.ids.count == 6)
    }
}

/// `App.tokensVersion`: the app says that its themes are others now.
@MainActor @Suite struct ChangedTokens {
    final class Shelf {
        var accent: String? = "#ff8800"
        var isBroken = false
    }

    struct Tasks: App {
        let shelf = Shelf()
        let version = Value(0, undo: false)
        var window: Window { Window("tasks") { Text("no tasks") } }
        var theme: ThemeChoice { .pinned("dark") }
        var tokensVersion: Reading<Int>? { version }
        var tokens: TokenSet {
            get throws {
                if shelf.isBroken { return try TokenSet.bundled().adding(theme: Data("{".utf8)) }
                guard let accent = shelf.accent else { return try TokenSet.bundled() }
                let file =
                    #"{ "format": 1, "name": "mine", "parent": "dark", "scheme": "dark", "color.accent": "\#(accent)" }"#
                return try TokenSet.bundled().adding(theme: Data(file.utf8))
            }
        }
    }

    @Test func theTokensAreReadAgainWhenTheAppCountsUp() throws {
        let app = Tasks()
        let program = Program.start(app, driven: true, scratch: nil)
        program.look.choose(.pinned("mine"))
        let first = program.look.theme[.accent]
        app.shelf.accent = "#00ff88"
        #expect(program.look.theme[.accent] == first)
        app.version.value += 1
        let second = program.look.theme[.accent]
        #expect(second != first && program.look.theme.name == "mine")
        app.shelf.isBroken = true
        app.version.value += 1
        #expect(program.look.theme[.accent] == second, "tokens that cannot be read change nothing")
        app.shelf.isBroken = false
        app.shelf.accent = nil
        app.version.value += 1
        #expect(program.look.choice == .pinned("dark") && !program.look.tokens.themeNames.contains("mine"))
    }
}

/// `App.lookIsChanged`: a page of the app's settings says whether the look is another than the first, and puts that back.
@MainActor @Suite struct ChangedLooks {
    struct Tasks: App {
        var changed = Value(false, undo: false)
        var window: Window { Window("tasks") { Text("no tasks") } }
        var theme: ThemeChoice { .pinned("dark") }
        var lookIsChanged: Value<Bool>? { changed }
    }

    @Test func theAppIsToldThatTheLookIsAnotherAndPutsTheFirstOneBack() throws {
        let app = Tasks()
        let look = Program.start(app, driven: true, scratch: nil).look
        withExtendedLifetime(look) { #expect(!app.changed.value) }
        let program = Program.start(app, driven: true, scratch: nil)
        let choices: [(Look) -> Void] = [
            { $0.choose(.pinned("light")) }, { $0.choose(.followSystem()) }, { $0.switchMoreContrast(true) },
            { $0.setTextStep($0.theme.textSteps.count - 1) },
        ]
        for choose in choices {
            choose(program.look)
            #expect(app.changed.value)
            app.changed.value = false
            #expect(!program.look.isChanged && program.look.choice == .pinned("dark") && program.look.textStep == nil)
            #expect(!app.changed.value && !program.look.showsMoreContrast)
        }
        // Chosen back by hand it is the first look again, and the app cannot call it changed.
        program.look.choose(.pinned("light"))
        program.look.choose(.pinned("dark"))
        #expect(!app.changed.value)
        app.changed.value = true
        #expect(!app.changed.value)
    }

    // What the user chose at an earlier start counts from the first moment on.
    @Test func aChoiceKeptInTheSettingsIsAChange() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "look-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = Program.start(Tasks(), driven: true, scratch: folder)
        first.look.choose(.pinned("light"))
        first.settings.wait()
        let app = Tasks()
        let next = Program.start(app, driven: true, scratch: folder)
        #expect(app.changed.value && next.look.choice == .pinned("light"))
    }
}
