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
}
