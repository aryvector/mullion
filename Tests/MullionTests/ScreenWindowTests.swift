import AppKit
import Testing

@testable import Mullion

// SPEC section 4: "A window over the whole screen, for one thing to look at." `Window.Kind.screen`. No window here is
// ever in sight: the program is a driven one. What only a person's app does (the menu bar and the Dock go, the window
// leaves with the app) no test can see.
@MainActor @Suite struct ScreenWindows {
    let look: Look
    let program: Program
    let shown = Value(false)

    init() throws {
        look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
    }

    /// The app's main window, and one over the whole screen that `shown` opens. The hosts of both.
    private func open(_ commands: [Command] = [], @Parts _ content: () -> [any Part] = { [box(10, 10)] }) throws -> (
        main: WindowHost, screen: WindowHost
    ) {
        let program =
            commands.isEmpty
            ? program
            : Program(
                look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true,
                commands: CommandBook { commands })
        program.follow([
            Window("main", width: 300, height: 200) { box(10, 10) },
            Window("viewer", width: 50, kind: .screen, shown: shown, content) {
                Text("in the bar")
            } status: {
                Text("in the status line")
            },
        ])
        try #require(program.hosts.count == 1)
        shown.value = true
        return (try #require(program.hosts.first), try #require(program.hosts.last))
    }

    private func close(_ hosts: (main: WindowHost, screen: WindowHost)) {
        hosts.screen.window.close()
        hosts.main.window.close()
    }

    @Test func itCoversTheWholeScreenOfTheMainWindowWithItsPartsAlone() throws {
        let hosts = try open { Column { box(10, 10) }.width(.fill).height(.fill) }
        defer { close(hosts) }
        let screen = try #require(hosts.main.window.screen)
        let window = hosts.screen.window
        #expect(window.frame == screen.frame && hosts.screen.surface.bounds.size == screen.frame.size)
        // No title bar and no status line: the strip beside the camera, and then the part up to every edge.
        let root = try #require(hosts.screen.surface.root)
        let camera = Double(screen.safeAreaInsets.top)
        let (wide, high) = (Double(screen.frame.width), Double(screen.frame.height))
        #expect(root.children.count == 2)
        #expect(root.children[0].frame == CGRect(x: 0, y: 0, width: wide, height: camera))
        let part = try #require(root.children[1].children.first)
        #expect(part.frame == CGRect(x: 0, y: camera, width: wide, height: high - camera))
        // No theme gives it a frame, and nobody resizes, zooms or moves it.
        #expect(!window.styleMask.contains(.titled) && !window.styleMask.contains(.resizable))
        #expect(hosts.screen.surface.frameEdges(at: CGPoint(x: 1, y: high / 2)).isEmpty)
        hosts.screen.resize(to: CGSize(width: 100, height: 100))
        window.performZoom(nil)
        #expect(window.frame == screen.frame)
        #expect(hosts.screen.keptName == nil && hosts.main.keptName == "main")
    }

    @Test func aThemeWornMeanwhileOrATextMadeLargerLeavesItAsItIs() throws {
        let hosts = try open { Text("a text that is far wider than fifty points") }
        defer { close(hosts) }
        let frame = hosts.screen.window.frame
        look.setTextStep(look.theme.textSteps.count - 1)
        hosts.screen.themeChanged(to: look.theme)
        hosts.screen.surface.drawNow()
        #expect(hosts.screen.window.frame == frame && !hosts.screen.window.styleMask.contains(.titled))
    }

    @Test func theKeyboardGoesBackToTheWindowItCameFromHoweverItCloses() throws {
        // No window of a test is ever the key window: the driver notes which one was given the keyboard.
        Driver.isRunning = true
        defer { Driver.isRunning = false }
        let hosts = try open()
        defer { close(hosts) }
        #expect(Driver.keyed === hosts.screen.window)
        hosts.screen.surface.keyPressed(.escape)
        #expect(!shown.value && !hosts.screen.window.isVisible && Driver.keyed === hosts.main.window)
        // ⌘W closes it too.
        shown.value = true
        let again = try #require(program.hosts.last)
        #expect(again !== hosts.main)
        #expect(Driver.keyed === again.window)
        again.window.performClose(nil)
        #expect(Driver.keyed === hosts.main.window)
        #expect(!shown.value && program.hosts.count == 1 && hosts.main.window.isVisible)
    }

    // "Escape closes it where no part in it takes the key: before a command of the app that has it."
    @Test func escapeIsAPartsFirstAndNeverACommandsOfTheApp() throws {
        var ran: [String] = []
        var pressed = 0
        let takes = Value(true)
        let hosts = try open([
            Command("app.leave", name: "leave", keys: [.escape]) { ran.append("leave") },
            Command("app.play", name: "play", keys: [.space]) { ran.append("play") },
        ]) {
            Button("Stop", key: .escape, when: takes.map { $0 }) { pressed += 1 }
        }
        defer { close(hosts) }
        hosts.screen.surface.keyPressed(.space)
        #expect(ran == ["play"])
        hosts.screen.surface.keyPressed(.escape)
        #expect(pressed == 1 && shown.value)
        takes.value = false
        hosts.screen.surface.keyPressed(.escape)
        #expect(!shown.value && pressed == 1 && ran == ["play"])
        // In the main window the key is the command's.
        hosts.main.surface.keyPressed(.escape)
        #expect(ran == ["play", "leave"] && hosts.main.window.isVisible)
    }

    // MARK: Beside the app's work

    /// The main window on the first of two made-up screens, and one that `shown` opens over the screen `on` names.
    private func beside(_ on: Value<String?>, _ onClose: (@MainActor () -> Bool)? = nil) throws -> (
        main: WindowHost, here: Screen, there: Screen
    ) {
        let here = CGRect(x: 0, y: 0, width: 3000, height: 2000)
        let screens = [
            Screen(id: "here", name: "Built-in", frame: here),
            Screen(id: "there", name: "Large one", frame: CGRect(x: 3000, y: 100, width: 1920, height: 1080)),
        ]
        program.screens = { screens }
        program.follow([
            Window("main", width: 300, height: 200) { box(10, 10) },
            Window("video", kind: .screen, onClose: onClose, shown: shown, on: on) {
                Column { box(10, 10) }.width(.fill).height(.fill)
            },
        ])
        return (try #require(program.hosts.first), screens[0], screens[1])
    }

    private var video: WindowHost? { program.hosts.first(where: \.isBeside) }

    @Test func oneBesideTheWorkCoversItsScreenAndTakesTheKeyboardFromNobody() throws {
        Driver.isRunning = true
        defer { Driver.isRunning = false }
        let on = Value<String?>("there")
        let (main, _, there) = try beside(on)
        defer { main.window.close() }
        main.window.makeKey()
        #expect(Screen.free.value == [there] && video == nil)
        shown.value = true
        let window = try #require(video).window
        #expect(window.frame == there.frame && !window.canBecomeKey && !window.canBecomeMain)
        #expect(Driver.keyed === main.window && program.hosts.first === main)
        shown.value = false
        #expect(video == nil && Driver.keyed === main.window)
    }

    // "It goes with a screen that is unplugged … and comes back with it, and `shown` stays as it was."
    @Test func itGoesWithItsScreenAndComesBackWithIt() throws {
        let on = Value<String?>("there")
        var asked = 0
        let (main, here, there) = try beside(on) {
            asked += 1
            return false
        }
        defer { main.window.close() }
        shown.value = true
        program.screens = { [here] }
        program.readScreens()
        #expect(video == nil && shown.value && Screen.free.value.isEmpty && asked == 0)
        // Plugged in again at another place and size, and then given another size.
        for frame in [
            CGRect(x: -2560, y: 0, width: 2560, height: 1440), CGRect(x: -1280, y: 0, width: 1280, height: 720),
        ] {
            program.screens = { [here, Screen(id: there.id, name: there.name, frame: frame)] }
            program.readScreens()
            #expect(video?.window.frame == frame && shown.value)
        }
        // Switched off while the screen is away, it stays off.
        program.screens = { [here] }
        program.readScreens()
        shown.value = false
        program.screens = { [here, there] }
        program.readScreens()
        #expect(video == nil && !shown.value)
    }

    // It never lies over the window the work is in.
    @Test func itMakesRoomForAMainWindowThatIsTakenToItsScreen() throws {
        let on = Value<String?>("there")
        let (main, here, there) = try beside(on)
        defer { main.window.close() }
        shown.value = true
        // The screens change places under the window: the system leaves no window where the Mac has no screen.
        let swapped = [
            Screen(id: here.id, name: here.name, frame: there.frame),
            Screen(id: there.id, name: there.name, frame: here.frame),
        ]
        program.screens = { swapped }
        program.readScreens()
        #expect(Screen.free.value == [swapped[0]] && video == nil && shown.value)
        on.value = "here"
        #expect(video?.window.frame == there.frame)
        program.screens = { [here, there] }
        program.readScreens()
        #expect(video == nil && Screen.free.value == [there])
        on.value = "there"
        #expect(video?.window.frame == there.frame)
        on.value = "one that was never there"
        #expect(video == nil && shown.value)
        shown.value = false
    }

    // "The app does not stay open for it alone."
    @Test func theAppHasNoWindowWhereOnlyThisOneIsLeft() throws {
        let (main, _, _) = try beside(Value("there"))
        shown.value = true
        #expect(!program.isWithoutWindow && video != nil)
        main.window.close()
        #expect(program.isWithoutWindow)
        shown.value = false
        #expect(program.hosts.isEmpty)
    }
}

/// `Screen.free`, from where screens and windows lie.
@Suite struct FreeScreens {
    private let screens = [
        Screen(id: "b", name: "right", frame: CGRect(x: 100, y: 0, width: 100, height: 100)),
        Screen(id: "a", name: "left", frame: CGRect(x: 0, y: 0, width: 100, height: 100)),
        Screen(id: "c", name: "below", frame: CGRect(x: 0, y: -100, width: 100, height: 100)),
    ]

    private func free(_ windows: CGRect...) -> [String] { Screen.free(of: screens, beside: windows).map(\.id) }

    @Test func aWindowIsOnTheScreenThatHasTheMostOfIt() {
        #expect(free() == ["c", "a", "b"])
        #expect(free(CGRect(x: 80, y: 10, width: 50, height: 50)) == ["c", "a"])
        #expect(free(CGRect(x: 60, y: 10, width: 50, height: 50)) == ["c", "b"])
        #expect(free(CGRect(x: 10, y: 10, width: 5, height: 5), CGRect(x: 10, y: -50, width: 5, height: 5)) == ["b"])
        // One that lies on none takes none.
        #expect(free(CGRect(x: 900, y: 900, width: 50, height: 50)) == ["c", "a", "b"])
    }
}
