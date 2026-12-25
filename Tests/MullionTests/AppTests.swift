import AppKit
import Foundation
import Testing

@testable import Mullion

// SPEC section 4 on the running demo app, through the test driver (section 23): the window's size, a second
// window, the settings that are kept, a theme file, and the layout page of section 5.

/// An app as section 1 writes one, with nothing but its window: every other property has its default.
private struct Sample: App {
    var window: Window {
        Window("sample", width: 360) {
            Rule()
        } status: {
            Spacer()
        }
    }
}

/// An app that names its own theme and keeps its texts in a bundle of its own, as a Swift package does.
private struct Worded: App {
    var window: Window { Window("worded") {} }
    var theme: ThemeChoice { .pinned("light") }
    var words: Bundle { .module }
}

@MainActor @Suite struct AppDefaults {
    // Section 4: "`words` Where the app's table of texts is (section 10). Default: the app's own bundle".
    // What the app names reaches the look that every text is looked up with.
    @Test func theAppsTableOfTextsIsItsOwnBundleUnlessItNamesAnother() throws {
        #expect(Sample().words === Bundle.main)
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        Program.take(Sample(), into: look)
        #expect(look.words === Bundle.main && look.theme.name == "dark")
        Program.take(Worded(), into: look)
        #expect(look.words === Bundle.module && look.words !== Bundle.main && look.theme.name == "light")
    }

    // The table of section 4: "theme: follow the system, with light by day and dark by night; settings: on;
    // undo: .builtIn". The tokens are Mullion's own unless the app lays its files over them (section 9).
    @Test func anAppNamesItsWindowAndGetsTheRest() throws {
        let app = Sample()
        #expect(app.theme == .followSystem(day: "light", night: "dark"))
        #expect(app.settings)
        #expect(app.undo == .builtIn)
        #expect(try app.tokens.themeNames == ["dark", "light", "dark-contrast", "light-contrast"])
        #expect(app.window.keptName == "sample")
    }
}

@Suite struct DemoWindow {
    // SPEC 23, `size`: "The window keeps its smallest size and stays inside its screen".
    @Test func aCommandSetsTheWindowsSizeAndNeverUnderWhatItsContentNeeds() throws {
        let app = try DrivenApp(["--page", "layout"])
        func size() throws -> [Double] { [try app.number("width"), try app.number("height")] }
        #expect(try size() == [720, 590])
        let narrow = try #require(try app.tree().first { $0.name == "fill" }?.box)
        #expect(try app.send("size 900 700") == ["ok"])
        #expect(try size() == [900, 700])
        // Section 5: a part that fills takes the room that is left.
        let wide = try #require(try app.tree().first { $0.name == "fill" }?.box)
        #expect(wide.width == narrow.width + 180)
        #expect(try app.send("size 1 1") == ["ok"])
        let least = try size()
        #expect(least[0] > 100 && least[0] < 720 && least[1] > 100 && least[1] < 590)
        // "Nothing ever overlaps or is cut without a way to reach it": at its smallest the window still holds
        // every part of the first row, side by side.
        let row = try app.tree().filter { ["hug", "fill", "fixed, 96", "fill, at most 120"].contains($0.name) }
        let boxes = row.compactMap(\.box)
        #expect(boxes.count == 4)
        #expect(zip(boxes, boxes.dropFirst()).allSatisfy { $0.maxX <= $1.minX })
        #expect(boxes.allSatisfy { $0.minX >= 0 && $0.maxX <= least[0] })
        let form = "error wrong values. Write it as: size <width> <height>"
        for wrong in ["size", "size 5", "size 5 5 5", "size 0 5", "size -5 5", "size 5 0.5", "size 5 5 ⌘", "size a b"] {
            #expect(try app.send(wrong) == [form], "\(wrong)")
        }
        #expect(try app.send("size 100001 5") == ["error a number is too large: 100000 is the largest"])
        #expect(try size() == least)
        // The smallest size is a sharp line: one point under it is not taken, one point over it is.
        try app.ok("size \(Int(least[0]) - 1) \(Int(least[1]) - 1)")
        #expect(try size() == least)
        try app.ok("size \(Int(least[0]) + 1) \(Int(least[1]) + 1)")
        #expect(try size() == [least[0] + 1, least[1] + 1])
        // "The window … stays inside its screen, so the size it took is read from `stats`."
        try app.ok("size 100000 100000")
        let most = try #require(NSScreen.main).visibleFrame.size
        let taken = try size()
        #expect(taken[0] <= Double(most.width) && taken[1] <= Double(most.height))
        #expect(taken[0] >= 720 && taken[1] >= 590 && taken[0] < 100_000)
    }

    // SPEC 23: "`window <title>` chooses the window that the next commands go to; at start it is the first window."
    @Test func aCommandChoosesAmongTwoWindows() throws {
        let app = try DrivenApp(["--tool"])
        #expect(try app.stats()["width"] == "720")
        #expect(try app.send("window \"demo tool\"") == ["ok"])
        #expect(try app.stats()["width"] == "240")
        #expect(try app.stats()["height"] == "160")
        let tool = try app.ok("tree")
        #expect(tool.first?.hasPrefix("AXWindow") == true && tool.first?.contains("\"demo tool\"") == true)
        #expect(tool.contains { $0.contains("AXStaticText \"tool\"") })
        // The two windows share the app's theme: a key in the first one dresses both. A switch redraws every window
        // within one frame: each window draws all of its layers once more, in one frame.
        func drawn(_ title: String) throws -> (frames: Double, draws: Double, tiles: Double) {
            try app.ok("window \(title)")
            try app.ok("wait")
            return (try app.number("frames"), try app.number("draws"), try app.number("tiles"))
        }
        try app.ok("window mullion demo")
        try app.ok("key 1")
        let before = (main: try drawn("mullion demo"), tool: try drawn("demo tool"))
        #expect(try app.send("window mullion demo") == ["ok"])
        try app.ok("key 2")
        #expect(try app.stats()["theme"] == "light")
        let after = (main: try drawn("mullion demo"), tool: try drawn("demo tool"))
        #expect(after.main.frames == before.main.frames + 1 && after.tool.frames == before.tool.frames + 1)
        #expect(after.main.draws == before.main.draws + before.main.tiles)
        #expect(after.tool.draws == before.tool.draws + before.tool.tiles)
        #expect(try app.stats()["theme"] == "light")
        #expect(try app.stats()["drawn"] == "true")
        #expect(try app.send("window nobody") == ["error no window has that title"])
        // After an error the commands still go where they went.
        #expect(try app.stats()["width"] == "240")
    }

    // Section 1: "The window remembers its place and size." Section 4, `settings`: "one readable text file".
    // SPEC 23: "its own ... scratch settings folder (`--settings <folder>`)".
    @Test func theThemeTheTextSizeAndTheWindowsSizeAreKeptBetweenRuns() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = try DrivenApp(["--settings", folder.path])
        try first.ok("key 2")
        try first.ok("key c")
        /// Where everything stands: parts as wide as their text stand elsewhere at another text size.
        func boxes(_ app: DrivenApp) throws -> [CGRect] { try app.tree().compactMap(\.box) }
        try first.ok("size 800 640")
        let usual = try boxes(first)
        try first.ok("key t")
        let small = try boxes(first)
        #expect(small != usual)
        let before = try first.stats()
        #expect(before["theme"] == "light-contrast")
        try first.write(["quit"])
        #expect(first.hasEnded(within: 5))
        let file = folder.appendingPathComponent("settings.json")
        let kept = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(kept.contains("\"theme\" : \"light\""))
        #expect(kept.contains("\"mullion demo\""))

        let second = try DrivenApp(["--settings", folder.path])
        let after = try second.stats()
        #expect(after["theme"] == "light-contrast")
        #expect(after["width"] == "800" && after["height"] == "640")
        #expect(after["place"] == before["place"])
        // The text size was kept too: the smallest step. A row keeps its height of 24 points, as every size a
        // pointer has to hit does, so the size is read from where the parts stand.
        let row = try #require(try second.tree().first { $0.name == "dark" }?.box)
        #expect(row.height == 24)
        #expect(try boxes(second) == small)
    }

    // SPEC 23, `size`: "as a pull on its corner would". The smallest height is that of the width the window
    // gets: from a narrow window, which is tall because its messages wrap, a wider and lower size is taken at
    // once.
    @Test func aWindowMadeWiderMayBeLowerThanItHadToBeWhileNarrow() throws {
        let app = try DrivenApp(["--page", "fields"])
        #expect(try app.send("size 1 1") == ["ok"])
        let narrow = try app.number("height")
        #expect(narrow > 590)
        #expect(try app.send("size 720 590") == ["ok"])
        #expect(try app.number("width") == 720 && app.number("height") == 590)
    }

    // Section 4: "It is read as hostile input: … every number finite and inside its range." "A broken file
    // gives a plain message." A theme that is gone and a text size no theme has are said, the app starts with
    // what it has, and the file that is written next holds what the app uses. "A window's size is whole points":
    // this one has room for the largest text and the line that says the problem.
    @Test func aSettingsFileThatAsksForWhatIsNotThereIsSaidAndPutRight() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        let asked = """
            { "format": 1, "theme": "purple", "text": 99, "windows": { "mullion demo": [40, 40, 800.4, 700.6] } }
            """
        try Data(asked.utf8).write(to: file)
        let app = try DrivenApp(["--settings", folder.path])
        let stats = try app.stats()
        #expect(stats["theme"] == "dark")
        #expect(stats["width"] == "800" && stats["height"] == "701")
        try app.write(["quit"])
        #expect(app.hasEnded(within: 5))
        #expect(app.errors.contains("No tokens file gives a theme that the settings name: purple."))
        #expect(app.errors.contains("The settings ask for text size 99."))
        let kept = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        #expect(!kept.contains("purple") && !kept.contains("99"))
    }

    @Test func settingsWithoutAFolderAreSaidAndTheAppDoesNotStart() throws {
        let app = try DrivenApp(["--settings"])
        #expect(app.hasEnded(within: 5))
        #expect(app.status != 0)
        #expect(app.errors.contains("--settings needs a folder after it"))
        #expect(app.allAnswers.isEmpty)
    }

    private func themeFile(_ text: String, in folder: URL) throws -> String {
        let file = folder.appendingPathComponent("theme.json")
        try Data(text.utf8).write(to: file)
        return file.path
    }

    // The demo page finds the row of a click by where the row is drawn, not by `size.row`. The rows are the options
    // of a `Choice`, each as tall as `size.target`: with a theme whose targets are 40 points tall, a click on the
    // second option as it is drawn picks the second theme.
    @Test func aClickFindsItsRowInAThemeWithTallerRows() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"roomy\", \"parent\": \"dark\", \"base\": { \"size.target\": 40 } }",
            in: folder)
        let app = try DrivenApp(["--theme", file])
        #expect(try app.stats()["theme"] == "roomy")
        let rows = try app.tree().filter { $0.role == "AXRadioButton" }
        // Under the title bar (30), the padding (12), the heading (28) and the gap (8): rows of 40 points.
        #expect(
            rows.prefix(2).compactMap(\.box).map { [$0.minX, $0.minY, $0.height] } == [[12, 78, 40], [12, 118, 40]])
        // 150 is in the second row of 40 points; with rows of 24 points it would be the fourth.
        try app.ok("click 20 150")
        #expect(try app.stats()["theme"] == "light")
    }

    // SPEC 4, `window.frame`: `drawn`, "three square line buttons at the end of the title bar: minimise, zoom,
    // close", spoken as the system's are named, and taking clicks as the system's do. Through the driver: the
    // tree as a screen reader gets it, and a click on close, which ends an app with one window.
    @Test func aDrawnFrameShowsItsThreeButtonsAndCloseClosesTheWindow() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\", \"base\": { \"window.frame\": \"drawn\" } }",
            in: folder)
        let app = try DrivenApp(["--theme", file])
        #expect(try app.stats()["theme"] == "square")
        let buttons = try app.tree().filter { $0.role == "AXButton" && $0.depth == 2 }.prefix(3)
        #expect(buttons.map(\.name) == ["Minimise", "Zoom", "Close"])
        // Mullion resizes a drawn window itself, a driven one too: none of the three is off.
        #expect(buttons.map { $0.states.contains("off") } == [false, false, false])
        let close = try #require(buttons.last?.box)
        try app.ok("click \(Int(close.midX)) \(Int(close.midY))")
        #expect(app.hasEnded(within: 5))
        #expect(app.status == 0)
    }

    // SPEC 4: a `drawn` window minimises as a `system` one does, "built and tested". The press on the drawn button,
    // in the demo's own process: the window says it is minimised and no longer shown, the system's window list says
    // it left the screen (CGWindow.h: `kCGWindowIsOnscreen`, "true if the window is ordered on screen"), and the app
    // and its window are still there. Nothing the driver has brings it back. Before the press the window's own word
    // is read, not the list: whether a window is on screen there is the whole Mac's to say, and a test does not read
    // what else is on the machine.
    @Test func aDrawnFrameMinimisesItsWindow() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\", \"base\": { \"window.frame\": \"drawn\" } }",
            in: folder)
        let app = try DrivenApp(["--theme", file])
        func onScreen() -> [Bool] {
            let all = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? []
            return all.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier }
                .map { $0[kCGWindowIsOnscreen as String] as? Bool ?? false }
        }
        let before = try app.stats()
        #expect(before["shown"] == "true" && before["minimised"] == "false", "\(before)")
        let minimise = try #require(try app.tree().first { $0.role == "AXButton" && $0.name == "Minimise" }?.box)
        try app.ok("click \(Int(minimise.midX)) \(Int(minimise.midY))")
        // The system minimises the window a moment after the press, and the window server tells of it after that.
        #expect(try app.comes { try $0.stats()["minimised"] == "true" })
        let after = try app.stats()
        #expect(after["shown"] == "false", "\(after)")
        #expect(try app.comes { _ in onScreen() == [false] }, "\(onScreen())")
        try app.ok("window \"mullion demo\"")
        #expect(!app.hasEnded(within: 0.5))
    }

    // SPEC 4: "A settings file that names themes that are gone, … is said on the error output". The theme of the
    // demo's `--theme` is not gone: a second start with it and the same settings has nothing to say.
    @Test func aSecondStartWithTheSameThemeFileKnowsTheKeptTheme() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile("{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\" }", in: folder)
        let settings = folder.appendingPathComponent("settings")
        try FileManager.default.createDirectory(at: settings, withIntermediateDirectories: true)
        for _ in 0..<2 {
            let app = try DrivenApp(["--settings", settings.path, "--theme", file])
            #expect(try app.stats()["theme"] == "square")
            try app.write(["quit"])
            #expect(app.hasEnded(within: 5))
            #expect(app.errors.isEmpty, "\(app.errors)")
        }
        let kept = try String(contentsOf: settings.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(kept.contains("square"))
    }

    // SPEC 4: "It quits when the last window closes, unless the app says otherwise." A window minimised first
    // and closed after is the last window too, in either frame.
    @Test(arguments: [false, true]) func theAppQuitsWhenItsLastWindowClosesAfterAMinimise(drawn: Bool) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\", \"base\": { \"window.frame\": \"drawn\" } }",
            in: folder)
        let app = try DrivenApp(drawn ? ["--theme", file] : [])
        try app.ok("key ⌘M")
        // The app may quit before it answers.
        try app.write(["key ⌘W"])
        // The Dock takes one window at a time, about a second each, from every app that minimises just then, and the
        // system holds the app until its own is done (measured on macOS 27): ten at once took up to 8.2 s.
        #expect(app.hasEnded(within: 30))
        #expect(app.status == 0)
    }

    // SPEC 23: "Everything else takes the same path as real input", and the driver reaches only the app's own
    // windows: a panel of the system's, put on a driven window as a sheet, can be neither seen nor answered, and
    // it holds the window and the app's quit. So the shortcuts editor of a driven window opens none, and says
    // why where its other messages show.
    @Test(arguments: ["Export…", "Import…"]) func aDrivenWindowOpensNoFilePanelAndSaysWhy(button: String) throws {
        let app = try DrivenApp(["--page", "shortcuts"])
        let box = try #require(try app.tree().first { $0.role == "AXButton" && $0.name == button }?.box)
        try app.ok("click \(Int(box.midX)) \(Int(box.midY))")
        try app.ok("wait")
        let tree = try app.tree()
        #expect(!tree.contains { $0.role.hasPrefix("AXSheet") })
        let said = "A window worked by the test driver shows no file panel, so no set is exported or imported here."
        #expect(tree.contains { $0.name == said || $0.value == said })
        try app.write(["quit"])
        #expect(app.hasEnded(within: 5))
    }

    // SPEC 4: a `drawn` window is resized "from every edge and corner" and zoomed. Mullion does both itself, so
    // a driven window of that frame is zoomed and resized by its edge as a person's is: a drag from the last point of
    // the content to the right widens it by as much.
    @Test func aDrivenWindowOfTheDrawnFrameIsZoomedAndResizedFromItsEdge() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\", \"base\": { \"window.frame\": \"drawn\" } }",
            in: folder)
        let app = try DrivenApp(["--theme", file, "--page", "hello"])
        let zoom = try #require(try app.tree().first { $0.role == "AXButton" && $0.name == "Zoom" })
        #expect(!zoom.states.contains("off"))
        let (wide, tall) = (try app.number("width"), try app.number("height"))
        try app.ok("drag \(Int(wide) - 1) \(Int(tall) / 2) \(Int(wide) + 39) \(Int(tall) / 2)")
        #expect(try app.number("width") == wide + 40)
        #expect(try app.number("height") == tall)
        // The press reached the window's content, where Mullion takes hold of the edge: not the system.
        #expect(try app.number("down") == 1)
        // The bar's end moves with the edge, and zoom with it: it is found again before each press.
        func pressZoom() throws {
            let box = try #require(try app.tree().first { $0.role == "AXButton" && $0.name == "Zoom" }?.box)
            try app.ok("click \(Int(box.midX)) \(Int(box.midY))")
        }
        try pressZoom()
        #expect(try app.number("width") > wide + 40)
        try pressZoom()
        #expect(try app.number("width") == wide + 40)
        // The command does what the button does: command search finds it on, and return runs it.
        try app.ok("key ⇧⌘P")
        try app.ok("text \"zoom\"")
        let row = try #require(try app.tree().first { $0.role == "AXRow" && $0.name == "Zoom" })
        #expect(!row.states.contains("off"), "\(row.states)")
        try app.ok("key return")
        #expect(try app.number("width") > wide + 40)
    }

    // SPEC 4: "Mullion resizes it from every edge and corner". A drag of an edge by some points moves that edge
    // by as many and leaves the edges across from it where they were, also where the window's corner moves with
    // the pull: the left and the top edge.
    @Test func aDragOfEachEdgeAndCornerOfADrivenDrawnWindowMovesItByThePull() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\", \"base\": { \"window.frame\": \"drawn\" } }",
            in: folder)
        let app = try DrivenApp(["--theme", file])
        struct Frame: Equatable { var x, y, width, height: Int }
        func frame() throws -> Frame {
            let stats = try app.stats()
            let place = (stats["place"] ?? "").split(separator: ",").compactMap { Int($0) }
            return Frame(
                x: place.first ?? -1, y: place.last ?? -1, width: Int(stats["width"] ?? "") ?? -1,
                height: Int(stats["height"] ?? "") ?? -1)
        }
        // Each edge or corner by where it is pressed, in points of the content from its top leading corner, and
        // which way it is pulled out: across and down.
        let edges: [(name: String, at: (x: Double, y: Double), out: (x: Int, y: Int))] = [
            ("left", (0, 0.5), (-1, 0)), ("right", (1, 0.5), (1, 0)), ("top", (0.5, 0), (0, -1)),
            ("bottom", (0.5, 1), (0, 1)), ("top left", (0, 0), (-1, -1)), ("top right", (1, 0), (1, -1)),
            ("bottom left", (0, 1), (-1, 1)), ("bottom right", (1, 1), (1, 1)),
        ]
        for (name, at, out) in edges {
            for pull in [10, -10, 40, -40] {
                let before = try frame()
                let x = Int(at.x * Double(before.width - 1))
                let y = Int(at.y * Double(before.height - 1))
                try app.ok("drag \(x) \(y) \(x + out.x * pull) \(y + out.y * pull)")
                // The screen counts up from the bottom: a pull out at the bottom lowers the window's place.
                var expected = before
                expected.width += abs(out.x) * pull
                expected.height += abs(out.y) * pull
                if out.x < 0 { expected.x -= pull }
                if out.y > 0 { expected.y -= pull }
                let after = try frame()
                #expect(after == expected, "\(name), \(pull): \(before) to \(after)")
            }
        }
        try app.write(["quit"])
        #expect(app.hasEnded(within: 5))
    }

    // SPEC 23, "Out of sight", and SPEC 7: "each command of the library's that can be off says why". In a driven
    // window of the system's frame the system gives no zoom: it zooms only a window it resizes by its edge. Full
    // screen would take a Space of the screen, so no driven window goes there, in either frame. Command search shows
    // both off, with the reason.
    @Test(arguments: [false, true]) func aDrivenWindowSaysWhyItHasNoFullScreenAndNoSystemZoom(drawn: Bool) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1, \"name\": \"square\", \"parent\": \"dark\", \"base\": { \"window.frame\": \"drawn\" } }",
            in: folder)
        // A window tall enough for the line under the rows that are found.
        let app = try DrivenApp(drawn ? ["--theme", file] : [])
        func found(_ typed: String, _ name: String) throws -> (off: Bool, told: [String]) {
            try app.ok("key ⇧⌘P")
            try app.ok("text \"\(typed)\"")
            let tree = try app.tree()
            let row = try #require(tree.first { $0.role == "AXRow" && $0.name == name })
            try app.ok("key escape")
            return (row.states.contains("off"), tree.filter { $0.role == "AXStaticText" }.map(\.name))
        }
        let full = try found("full", "Enter or Exit Full Screen")
        #expect(full.off && full.told.contains(Words.fullScreenOff), "\(full)")
        let zoom = try found("zoom", "Zoom")
        // The drawn frame is zoomed by Mullion, a driven one too.
        #expect(zoom.off == !drawn)
        if !drawn { #expect(zoom.told.contains(Words.zoomOff), "\(zoom)") }
        try app.write(["quit"])
        #expect(app.hasEnded(within: 5))
    }

    // Section 9: "A broken file does not load... and says what is wrong and on which line."
    @Test func aBrokenThemeFileIsSaidWithItsLine() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try themeFile(
            "{ \"format\": 1,\n \"name\": \"torn\",\n \"parent\": \"dark\",\n \"color.accent\": \"#12\" }", in: folder)
        let app = try DrivenApp(["--theme", file])
        #expect(app.hasEnded(within: 5))
        #expect(app.status == 1)
        #expect(app.errors.contains("line 4: color.accent must be a colour"))
    }

    // The page is placed again when its rows get another height while it is shown. Section 5, "Text can grow": "rows,
    // bars and controls grow with it. … Layout is done again".
    @Test func thePageIsPlacedAgainWhenTheRowsGrowWhileItIsShown() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        let before = try app.stats()
        // T three times: the steps 0.9, 1 and 1.15 of the text size.
        for _ in 0..<3 { try app.ok("key t") }
        try app.ok("wait")
        let after = try app.stats()
        // "No part rebuilt": the same parts were measured and placed, once for each step.
        #expect(after["measured"] == before["measured"])
        #expect(Int(after["layouts"] ?? "") == (Int(before["layouts"] ?? "") ?? 0) + 3)
        let rows = try app.tree().filter { $0.role == "AXRadioButton" }.compactMap(\.box)
        // The bar is 34.5 points now, the heading 32.2 and a row 27.6: the second row starts 27.6 under the first.
        #expect(rows.count == 5)
        #expect(rows[0].height == 28 && rows[1].minY - rows[0].minY == 28 || rows[1].minY - rows[0].minY == 27)
        try app.ok("click \(Int(rows[1].midX)) \(Int(rows[1].midY))")
        #expect(try app.stats()["theme"] == "light")
        // Nothing is clipped: the last colour of the page still lies inside the window, which grew for it.
        let last = try #require(try app.tree().last { $0.name.hasPrefix("color.") }?.box)
        #expect(last.maxY <= (try app.number("height")))
    }
}

@Suite struct DemoLayoutPage {
    // Section 5, `Scroll`: "shows part of something bigger". Section 13: what is cut off is not handed to the
    // screen reader as if it were on screen.
    @Test func aScrolledAreaMovesAndHandsOverOnlyWhatShows() throws {
        let app = try DrivenApp(["--page", "layout"])
        func rows() throws -> [String: CGRect] {
            Dictionary(
                try app.tree().filter { $0.name.hasPrefix("row ") }.compactMap { line in
                    line.box.map { (line.name, $0) }
                },
                uniquingKeysWith: { first, _ in first })
        }
        let before = try rows()
        let third = try #require(before["row 3"])
        #expect(before["row 40"] == nil)
        // The pointer is put over the scrolled area, then the wheel turns the content up by 40 points.
        try app.ok("click 500 300")
        try app.ok("scroll 0 -40")
        try app.ok("wait")
        #expect(try rows()["row 3"] == third.offsetBy(dx: 0, dy: -40))
        try app.ok("scroll 0 -5000")
        try app.ok("wait")
        let end = try rows()
        #expect(end["row 1"] == nil)
        let last = try #require(end["row 40"])
        // The content stops at its end: the last row ends where the scrolled area does, above the padding
        // (12) and the status line (24) of a window 590 points tall.
        #expect(last.maxY == 554)
    }

    // Section 6: "Only watchers redraw." SPEC 15: "One redraw per frame at most, and only of the areas that
    // changed." N changes one small box in the status line.
    @Test func oneChangedBoxDrawsItsOwnLayerAndNothingElse() throws {
        let app = try DrivenApp(["--page", "layout"])
        try app.ok("wait")
        let before = try app.stats()
        try app.ok("key n")
        try app.ok("wait")
        let after = try app.stats()
        #expect(try app.tree().first { $0.name == "changes" }?.value == "1")
        func change(_ name: String) -> Int { (Int(after[name] ?? "") ?? 0) - (Int(before[name] ?? "") ?? 0) }
        #expect(change("draws") == 1)
        #expect(change("layouts") == 0)
        // What is drawn again on that layer: the status line under the box, and the box.
        #expect(change("painted") == 2)
        #expect((Int(before["tiles"] ?? "") ?? 0) > 8)
    }
}
