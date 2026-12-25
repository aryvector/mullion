import Foundation
import Testing

// SPEC 18: each of the three samples "builds on every change"; SPEC 17: a change of the public list is approved when
// they build against it. Each is built against this checkout, in a build folder of its own inside this
// package's, so that a second run builds only what changed and nothing is written into `Samples/`.
// One at a time: two builds in one folder wait for each other, and SwiftPM's notice of it would stand before
// the path that `--show-bin-path` answers.

@Suite(.serialized, .enabled(if: !underAChecker)) struct Samples {
    /// The package's own folder: this file is in `Tests/MullionTests`.
    private static let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    @Test(arguments: ["hello", "tasks", "panels"]) func aSampleBuildsAgainstThisCheckout(name: String) throws {
        let (status, output) = try Self.build(name)
        #expect(status == 0, "\(name): \(output.suffix(2000))")
    }

    private static func build(_ name: String, _ more: [String] = []) throws -> (status: Int32, output: String) {
        let scratch = package.appendingPathComponent(".build/samples/\(name)")
        return try runTool(
            "/usr/bin/xcrun",
            [
                "swift", "build", "--package-path", package.appendingPathComponent("Samples/\(name)").path,
                "--scratch-path", scratch.path,
            ] + more)
    }

    // SPEC 2: "add task" has the key ⌘N; SPEC 7: "A button made from a command shows the name and the key." The task
    // typed into "new task" goes to the end of the list by that key.
    @Test func theTasksSampleAddsTheTypedTaskByItsKey() throws {
        try #require(try Self.build("tasks").status == 0)
        let folder = try Self.build("tasks", ["--show-bin-path"]).output.split(separator: "\n").last ?? ""
        let app = try DrivenApp(["--still"], app: URL(fileURLWithPath: String(folder)).appendingPathComponent("tasks"))
        try app.ok("wait")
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
        try #require(try Self.build("tasks").status == 0)
        let folder = try Self.build("tasks", ["--show-bin-path"]).output.split(separator: "\n").last ?? ""
        let app = try DrivenApp(["--still"], app: URL(fileURLWithPath: String(folder)).appendingPathComponent("tasks"))
        try app.ok("wait")
        let field = try #require(try app.tree().first { $0.name == "new task" }?.box)
        try app.ok("click \(Int(field.midX)) \(Int(field.midY))")
        try app.ok("text \"tidy the rows\"")
        try app.ok("key return")
        let tree = try app.tree()
        #expect(tree.contains { $0.role == "AXRow" && $0.name.hasPrefix("tidy the rows") })
        #expect(tree.first { $0.name == "new task" }?.value == "")
    }
}
