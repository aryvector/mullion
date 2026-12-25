import Foundation
import Mullion
import Testing

// SPEC 18: each of the ten samples "builds on every change"; SPEC 17: a change of the public list is approved when
// they build against it. Each is built against this checkout, in a build folder of its own inside this
// package's, so that a second run builds only what changed and nothing is written into `Samples/`.
// One at a time: two builds in one folder wait for each other.

@Suite(.serialized, .enabled(if: !underAChecker)) struct Samples {
    /// The package's own folder: this file is in `Tests/MullionTests`.
    private static let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private static let names = [
        "hello", "tasks", "panels", "timer", "recipes", "budget", "palette", "console", "trip", "habits",
    ]

    @Test(arguments: names) func aSampleBuildsAgainstThisCheckout(name: String) throws {
        let (status, output) = try Self.build(name)
        #expect(status == 0, "\(name): \(output.suffix(2000))")
        #expect(!output.contains("warning:"), "\(name): \(output.suffix(2000))")
    }

    // The gallery shows every sample, and no picture or link of the two readmes leads nowhere.
    @Test func everySampleStandsInTheGalleryAndEveryLinkLeadsSomewhere() throws {
        let gallery = try String(contentsOf: Self.package.appendingPathComponent("Samples/README.md"), encoding: .utf8)
        let folders = try FileManager.default.contentsOfDirectory(
            atPath: Self.package.appendingPathComponent("Samples").path
        )
        .filter { !$0.contains(".") }
        #expect(Set(folders) == Set(Self.names))
        for name in Self.names { #expect(gallery.contains("\n## \(name)\n"), "\(name)") }
        for file in ["README.md", "Samples/README.md"] {
            let page = Self.package.appendingPathComponent(file)
            let text = try String(contentsOf: page, encoding: .utf8)
            for found in text.matches(of: /(?:\]\(|src=")([^)#"]+)[)"]/) {
                let target = page.deletingLastPathComponent().appendingPathComponent(String(found.1))
                #expect(FileManager.default.fileExists(atPath: target.path), "\(file): \(found.1)")
            }
        }
    }

    private static func build(_ name: String) throws -> (status: Int32, output: String) {
        let scratch = package.appendingPathComponent(".build/samples/\(name)")
        return try runTool(
            "/usr/bin/xcrun",
            [
                "swift", "build", "--package-path", package.appendingPathComponent("Samples/\(name)").path,
                "--scratch-path", scratch.path,
            ])
    }

    /// The sample, built and driven, with its window drawn once.
    private static func start(_ name: String) throws -> DrivenApp {
        try #require(try build(name).status == 0)
        // SwiftPM's own link to the folder of the debug build.
        let app = try DrivenApp(
            ["--still"], app: package.appendingPathComponent(".build/samples/\(name)/debug/\(name)"))
        try app.ok("wait")
        return app
    }

    // SPEC 2: "add task" has the key ⌘N; SPEC 7: "A button made from a command shows the name and the key." The task
    // typed into "new task" goes to the end of the list by that key.
    @Test func theTasksSampleAddsTheTypedTaskByItsKey() throws {
        let app = try Self.start("tasks")
        let field = try #require(try app.tree().first { $0.name == "new task" }?.box)
        try app.ok("click \(Int(field.midX)) \(Int(field.midY))")
        try app.ok("text \"fix the ring\"")
        try app.ok("key ⌘n")
        let tree = try app.tree()
        #expect(tree.contains { $0.role == "AXRow" && $0.name.hasPrefix("fix the ring") })
        let button = try #require(tree.first { $0.role == "AXButton" && $0.name == "add task" })
        #expect(button.value == "command N")
    }

    // "add task" is the one action the window is for, so it is its main button, and return in the field presses it.
    @Test func theTasksSampleAddsTheTypedTaskOnReturn() throws {
        let app = try Self.start("tasks")
        let field = try #require(try app.tree().first { $0.name == "new task" }?.box)
        try app.ok("click \(Int(field.midX)) \(Int(field.midY))")
        try app.ok("text \"tidy the rows\"")
        try app.ok("key return")
        let tree = try app.tree()
        #expect(tree.contains { $0.role == "AXRow" && $0.name.hasPrefix("tidy the rows") })
        #expect(tree.first { $0.name == "new task" }?.value == "")
    }

    /// What a sample is for, done by the keyboard: the commands, and the name and value of what then stands there.
    struct Use: CustomTestStringConvertible {
        let sample: String
        let commands: [String]
        let name: String
        let value: String
        var testDescription: String { sample + ": " + commands.joined(separator: ", ") }
    }

    @Test(arguments: [
        Use(sample: "timer", commands: ["key tab", "key →", "key ↑"], name: "Time left", value: "31:00"),
        Use(sample: "timer", commands: ["click 170 162"], name: "Time left", value: "25:00"),
        Use(sample: "timer", commands: ["click 270 162"], name: "Time left", value: "15:00"),
        Use(sample: "recipes", commands: ["key tab", "key ↓"], name: "Tomato soup", value: ""),
        Use(
            sample: "budget", commands: ["click 100 356", "text \"lamp\"", "key return"], name: "spent",
            value: "1257 of 1500"),
        Use(sample: "budget", commands: ["click 100 142", "key delete"], name: "spent", value: "457 of 1500"),
        Use(
            sample: "budget", commands: ["click 100 142", "key delete", "key ⌘z"], name: "spent", value: "1237 of 1500"),
        Use(sample: "palette", commands: ["key ⌘r"], name: "Colour 1", value: "7.0 to 1"),
        Use(
            sample: "console", commands: ["click 100 340", "text \"flip amber\"", "key return"], name: "rebma",
            value: "4 of 4"),
        Use(
            sample: "trip", commands: ["key tab", "text \"By the sea\"", "key return"],
            name: "Note: By the sea. The island by train. People: 2. Nights: 4. With breakfast.", value: ""),
        Use(
            // One time more than there are rows.
            sample: "budget", commands: (0..<7).flatMap { _ in ["click 100 142", "key delete"] },
            name: "spent", value: "0 of 1500"),
        Use(
            sample: "budget",
            commands: ["click 100 356", "text \"lamp\"", "click 480 356", "text \"-5\"", "key return"],
            name: "spent", value: "1237 of 1500"),
        Use(
            sample: "console",
            commands: ["click 100 340"] + Array(repeating: ["text \"HELP\"", "key return"], count: 4).joined(),
            name: "clear        an empty screen", value: "22 of 22"),
        Use(sample: "habits", commands: ["key ⌘n", "key tab", "key return"], name: "Week", value: "0 of 35 done"),
        Use(sample: "habits", commands: ["key ⌘n", "key return"], name: "Week", value: "14 of 35 done"),
        Use(
            sample: "habits", commands: ["key tab", "key tab", "key →", "key space"], name: "Week",
            value: "13 of 35 done"),
    ])
    func aSampleDoesWhatItIsFor(use: Use) throws {
        let app = try Self.start(use.sample)
        for command in use.commands { try app.ok(command) }
        let tree = try app.tree()
        #expect(tree.contains { $0.name == use.name && $0.value == use.value }, "\(tree.map { ($0.name, $0.value) })")
    }

    // The one sample that works on its own while nobody touches it: it counts, and it stands still when it is stopped.
    @Test func theTimerSampleCountsDownAndStops() throws {
        let app = try Self.start("timer")
        let left = { try app.tree().first { $0.name == "Time left" }?.value }
        try app.ok("key return")
        let end = Date.now + 10
        while try left() == "25:00", Date.now < end { Thread.sleep(forTimeInterval: 0.1) }
        let stop = try #require(try app.tree().first { $0.role == "AXButton" && $0.name.lowercased() == "stop" }?.box)
        try app.ok("click \(Int(stop.midX)) \(Int(stop.midY))")
        let stopped = try #require(try left())
        #expect(stopped.hasPrefix("24:5"))
        Thread.sleep(forTimeInterval: 1.5)
        #expect(try left() == stopped)
        // Escape stops it too, wherever the keys go.
        try app.ok("key return")
        #expect(try app.tree().contains { $0.role == "AXButton" && $0.name.lowercased() == "stop" })
        try app.ok("key escape")
        #expect(try app.tree().contains { $0.role == "AXButton" && $0.name == "Start" })
    }

    // SPEC 9, the contrast floors: a sample is what an app copies, so its theme passes them all.
    @Test(arguments: ["panels", "timer", "recipes", "palette", "console", "trip", "habits"])
    func aSamplesThemePassesTheContrastFloors(name: String) throws {
        let folder = Self.package.appendingPathComponent("Samples/\(name)/Sources/\(name)")
        let file = try #require(
            try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let texts = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\"\"\"")
            .filter { $0.contains("\"format\": 1") }
        var tokens = try TokenSet.bundled()
        for text in texts where !text.contains("\"parent\"") { tokens = try tokens.adding(appTokens: Data(text.utf8)) }
        let theme = try #require(texts.first { $0.contains("\"parent\"") })
        tokens = try tokens.adding(theme: Data(theme.utf8))
        let worn = try #require(tokens.themeNames.last)
        #expect(tokens.contrastFailures(in: worn).isEmpty, "\(tokens.contrastFailures(in: worn))")
        #expect(tokens.notes.isEmpty)
    }
}
