import Foundation
import Testing

@testable import Mullion

/// Spec section 16, a mistake in app code: "In a release build it is reported to the app, and the library
/// carries on in the safest way".
@MainActor @Suite(.serialized) struct Mistakes {
    /// What an app was told through `App.mistake(_:)`, and whether each came on the main thread. `next` is
    /// called after each, so that a test awaits the call itself.
    @MainActor final class Told {
        var lines: [String] = []
        var onMain = true
        var next: (() -> Void)?

        func add(_ line: String) {
            lines.append(line)
            onMain = onMain && Thread.isMainThread
            wake()
        }

        /// Calls `next` once: a line that comes and a cancel can both wake the same wait.
        private func wake() {
            let call = next
            next = nil
            call?()
        }

        /// Waits until `count` lines were told.
        func wait(for count: Int) async {
            while lines.count < count, !Task.isCancelled {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { done in next = { done.resume() } }
                } onCancel: {
                    Task { @MainActor in self.wake() }
                }
            }
        }
    }

    /// An app with two commands of one id, the first mistake section 16 names.
    struct Mistaken: App {
        let told: Told
        init() { told = Told() }
        init(told: Told) { self.told = told }
        var window: Window { Window("mistaken") { Text("a") } }
        var settings: Bool { false }
        var commands: [Command] {
            [Command("clip.cut", name: "cut first") {}, Command("clip.cut", name: "cut second") {}]
        }
        func mistake(_ message: String) { told.add(message) }
    }

    /// What a release build does where a debug build stops: the test plays that build here.
    static let release: @Sendable (String) -> Void = { Mistake.report($0) }

    // The limit ends a wait that hangs. It counts the time in the queue for the main thread too, which is long when
    // every test runs at once under a checker.
    @Test(.timeLimit(.minutes(10))) func aMistakeFoundWhileTheAppStartsReachesTheApp() async {
        let told = Told()
        let program = Mistake.$heard.withValue(Self.release) {
            Program.start(Mistaken(told: told), driven: true, scratch: nil)
        }
        await told.wait(for: 1)
        #expect(told.lines == [Words.commandTwice("clip.cut")])
        #expect(told.onMain)
        // The safest way: the second command of the id is ignored, the first stands.
        #expect(program.commands.find("clip.cut")?.name == "cut first")
    }

    @Test(.timeLimit(.minutes(10))) func aMistakeIsToldOnceHoweverOftenItIsFoundAndSaidOnTheErrorOutput() async throws {
        let (told, said) = (Told(), Heard())
        let app = Mistaken(told: told)
        let watch = Mistake.Watch(say: { said.add($0) }, tell: { app.mistake($0) })
        let theme = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
            .theme
        // A token is looked up at every frame that draws with it.
        Mistake.$heard.withValue(Self.release) {
            for _ in 0..<10 { _ = theme[Token<Double>("space.gone")] }
        }
        // Another mistake after them, from another thread: once it is told, every one before it was told too.
        await Task.detached { Mistake.report("the last") }.value
        await told.wait(for: 2)
        let lines = [Words.noToken("space.gone", in: theme.name), "the last"]
        #expect(told.lines == lines && told.onMain)
        #expect(said.all == lines)
        withExtendedLifetime(watch) {}
    }

    @Test func aWatchThatWasLetGoOfHearsNothing() async {
        let said = Heard()
        var watch: Mistake.Watch? = Mistake.Watch(say: { said.add($0) }, tell: { _ in })
        watch = nil
        Mistake.report("after its end")
        #expect(said.all.isEmpty && watch == nil)
    }

    /// What a test hears of the mistakes in `work`.
    private func heard(_ work: () -> Void) -> [String] {
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        Mistake.$heard.withValue(hear, operation: work)
        return heard.all
    }

    // The theme an app starts with is a name in its code: one no file gives is said, also where the system's setting
    // asks for the other of the two now, and the app wears its usual theme.
    @Test(arguments: [
        (ThemeChoice.pinned("dusk"), ["dusk"]), (.followSystem(day: "dawn"), ["dawn"]),
        (.followSystem(day: "dawn", night: "dusk"), ["dawn", "dusk"]), (.followSystem(), []), (.pinned("light"), []),
    ]) func aThemeNoFileGivesIsAMistake(choice: ThemeChoice, missing: [String]) throws {
        struct Themed: App {
            var theme = ThemeChoice.followSystem()
            var window: Window { Window("themed") { Text("a") } }
        }
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        #expect(heard { Program.take(Themed(theme: choice), into: look) } == missing.map(Words.themeNotKnown))
        #expect(look.theme.name == (choice == .pinned("light") ? "light" : "dark"))
    }

    // A button that reads "stop" stops something: with `running` and one block, which is then the action, a press
    // would do nothing.
    @Test func aRunningButtonWithoutAStopIsAMistake() {
        #expect(heard { _ = Button("Export", running: Value(false)) {} } == [Words.buttonWithoutStop("Export")])
        #expect(heard { _ = Button("Export", running: Value(false), stop: {}) {} }.isEmpty)
        #expect(heard { _ = Button("Export") {} }.isEmpty)
    }

    // SPEC 7: "an id that is no standard command is said as a mistake of the app", for a command that is taken away
    // as for one that is renamed. A workspace's own command comes with its window, after the app's list is read.
    @Test func aCommandTakenAwayThatTheLibraryDoesNotHaveIsAMistake() {
        #expect(
            heard { _ = CommandBook { [Command.remove("edit.undoo")] } } == [Words.nothingRemoved("edit.undoo")])
        var book: CommandBook?
        #expect(heard { book = CommandBook { [Command.remove("edit.undo")] } }.isEmpty)
        #expect(book?.find("edit.undo") == nil && book?.find("edit.redo") != nil)
        let early = heard {
            book = CommandBook { [Command.remove("view.workspace.edit")] }
            book?.add([Command("view.workspace.edit", name: "edit") {}])
        }
        #expect(early.isEmpty && book?.find("view.workspace.edit") == nil)
    }

    // SPEC 7: "a standard command is renamed or rebound with `Command.standard(id, name:, keys:)`", one that comes
    // with a window of workspaces too: it has the app's name and keys as soon as it is there.
    @Test func aCommandThatComesWithAWindowIsRenamedWhenItComes() {
        var book: CommandBook?
        let early = heard {
            book = CommandBook { [Command.standard("view.layout", name: "arrange", keys: [.command("l")])] }
            book?.add([Command("view.layout", name: "layout") {}])
        }
        #expect(early.isEmpty)
        #expect(book?.find("view.layout")?.name == "arrange" && book?.keys(of: "view.layout") == [.command("l")])
        #expect(
            heard { _ = CommandBook { [Command.standard("view.layuot", name: "arrange")] } }
                == [Words.commandNotLibrarys("view.layuot")])
    }

    // A token no file gave is a mistake like any other: a test hears it where a debug build would stop.
    @Test func aTokenNoFileGaveIsAMistake() throws {
        let theme = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
            .theme
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        Mistake.$heard.withValue(hear) { _ = theme[Token<Double>("space.gone")] }
        #expect(heard.all.count == 1)
        #expect(heard.all.first?.contains("space.gone") == true)
    }
}
