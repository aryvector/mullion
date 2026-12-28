import Foundation
import Testing

@testable import Mullion

// SPEC 15, "No leaks": the system's leak check on the demo app after it was worked, and on the test process.

// The system's tool cannot read the memory of a process that runs under the address or the thread checker
// ("target process is using Thread Sanitizer which doesn't work with memory analysis tools"), so under either
// the suite is not run. The plain run is the leak check. The size-limit test of the tokens reader asks it too.
let underAChecker = (0..<_dyld_image_count()).contains { index in
    guard let name = _dyld_get_image_name(index) else { return false }
    let path = String(cString: name)
    return path.contains("libclang_rt.asan") || path.contains("libclang_rt.tsan")
}

@Suite(.enabled(if: !underAChecker)) struct Leaks {
    @Test func theDemoAppLeaksNothingAfterItWasWorked() throws {
        let app = try DrivenApp()
        for round in 0..<40 {
            try app.ok("key \(round % 4 + 1)")
            try app.ok("wait")
        }
        try app.ok("key c")
        try app.ok("key 0")
        try app.ok("click 100 90")
        try app.ok("drag 300 400 340 440")
        try app.ok("scroll 0 -12")
        try app.ok("tree")
        try app.ok("shot \(app.folder.appendingPathComponent("s.png").path)")
        try app.ok("wait")
        let (status, report) = try runTool("/usr/bin/leaks", ["\(app.processIdentifier)"])
        #expect(report.contains(" 0 leaks for 0 total leaked bytes"), "\(report.suffix(1500))")
        #expect(status == 0)
    }

    // Every other page of the demo, worked as a user works it: the keyboard through every control, a text
    // typed and taken, a menu opened and closed, the pointer over, down and dragged.
    @Test(arguments: [
        "text", "buttons", "choices", "fields", "keys", "layout", "lists", "commands", "shortcuts", "look", "panels",
        "messages", "more", "own", "hello", "empty",
    ])
    func aPageOfTheDemoLeaksNothingAfterItWasWorked(page: String) throws {
        let app = try DrivenApp(["--page", page])
        try app.ok("wait")
        for step in 0..<24 {
            try app.ok("key tab")
            switch step % 4 {
            // Typed where a field has the focus; the driver refuses it anywhere else.
            case 0: try app.send("text \"12\"")
            case 1: try app.ok("key return")
            case 2: try app.ok("key ↓")
            default: try app.ok("key escape")
            }
        }
        try app.ok("key ⇧tab")
        try app.ok("key space")
        // The window of "hello" is as small as its words.
        let (spot, drag) = page == "hello" ? ("40 40", "20 40 80 50") : ("200 200", "100 300 260 340")
        try app.ok("move \(spot)")
        try app.ok("click \(spot)")
        try app.ok("drag \(drag)")
        try app.ok("scroll 0 -12")
        try app.ok("key 1")
        try app.ok("tree")
        try app.ok("shot \(app.folder.appendingPathComponent("s.png").path)")
        try app.ok("wait")
        let (status, report) = try runTool("/usr/bin/leaks", ["\(app.processIdentifier)"])
        #expect(report.contains(" 0 leaks for 0 total leaked bytes"), "\(report.suffix(1500))")
        #expect(status == 0)
    }

    // The library's own code as the other tests use it, in this process. What a test still holds is not a leak.
    // Which tests ran before this one is not fixed, so two fields are typed in here: each makes a text view of
    // the system's and gives it back, and its undo list has to come through.
    // A part of the app's own stands in a window meanwhile, with a reading worked out inside its `follows`: the tool calls
    // what only holds itself a leak, also where it goes with the part.
    @MainActor @Test func theTestProcessLeaksNothing() throws {
        let level = Value(1.0)
        let part = CustomNode(Worked(level: level))
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        autoreleasepool {
            let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
            surface.show(
                Column {
                    TextField("First", text: Value("one"))
                    TextField("Second", text: Value("two"))
                })
            surface.layoutSubtreeIfNeeded()
            surface.keyPressed(.tab)
            surface.keyPressed(.tab)
        }
        let (status, report) = try withExtendedLifetime(part) {
            try runTool("/usr/bin/leaks", ["\(ProcessInfo.processInfo.processIdentifier)"])
        }
        #expect(report.contains(" 0 leaks for 0 total leaked bytes"), "\(report.suffix(1500))")
        #expect(status == 0)
    }

    // SPEC 15, "No leaks": "A part that leaves the tree is freed, with its watchers." A field gets the system's
    // text view while it is typed in and gives it back after, so a thousand fields typed in keep no more of
    // the system's records than one. The bytes they may hold come from the long run's line (16 MB), shared over the
    // fields an hour of its script types in: about 73,000 (four a pass, 3,046 passes in ten minutes), so 230 bytes
    // each. The demo app is read, not this process, where other tests make and free memory at the same time. The
    // field is command search's, as in the long run.
    @Test func aThousandFieldsTypedInHoldNoMoreThanOne() throws {
        let app = try DrivenApp(["--page", "panels"])
        try app.ok("wait")
        func typeIn(_ fields: Int) throws {
            for _ in 0..<fields {
                try app.ok("key ⌘⇧p")
                try app.ok("key escape")
            }
            try app.ok("wait")
        }
        try typeIn(10)
        let (heldBefore, countedBefore) = (try app.number("heap"), try counted(Self.typedIn, in: app))
        try typeIn(1000)
        let (heldAfter, kinds) = (try app.number("heap"), try kinds(in: app))
        let countedAfter = counted(Self.typedIn, in: kinds)
        #expect(countedBefore["FieldEditor"] ?? 0 > 0, "command search was typed in")
        for (name, before) in countedBefore {
            #expect(countedAfter[name] ?? 0 <= before, "\(name): \(before) before, \(countedAfter[name] ?? 0) after")
        }
        // Read on a busy Mac it can count what macOS has not sent yet, two records of its `InputAnalytics` for each field:
        // the memory by kind says so, or what else it is.
        #expect(
            heldAfter - heldBefore <= 1000 * 230,
            "\(heldAfter - heldBefore) bytes more; the memory by kind, the most first:\n\(kinds.prefix(6000))")
    }

    // SPEC 15: "No leaks", and memory does not grow without bound. A window resized between widths at which its
    // messages wrap otherwise, as a pull on its corner does, keeps no more of the system's tracking areas after 300
    // sizes than after the first six.
    @Test func aWindowResizedAgainAndAgainKeepsNoMoreOfTheSystemsTrackingAreas() throws {
        let app = try DrivenApp(["--page", "fields"])
        func resize(_ rounds: Int) throws {
            for _ in 0..<rounds {
                for size in ["340 665", "1800 1100", "720 590"] { try app.ok("size \(size)") }
            }
            try app.ok("wait")
        }
        try resize(2)
        let before = try counted(["NSTrackingArea"], in: app)["NSTrackingArea"] ?? 0
        try resize(100)
        let after = try counted(["NSTrackingArea"], in: app)["NSTrackingArea"] ?? 0
        #expect(before > 0 && after <= before, "\(before) tracking areas before, \(after) after")
    }

    // The same for command search: opened, typed in and closed again and again in a window it grows while open, it
    // keeps no more of the system's tracking areas than after the first six.
    @Test func commandSearchOpenedAgainAndAgainKeepsNoMoreOfTheSystemsTrackingAreas() throws {
        let app = try DrivenApp(["--page", "empty", "--still"])
        try app.ok("size 1 1")
        func search(_ rounds: Int) throws {
            for _ in 0..<rounds {
                for line in ["key ⇧⌘P", "text \"zoom\"", "key escape"] { try app.ok(line) }
            }
            try app.ok("wait")
        }
        try search(6)
        let before = try counted(["NSTrackingArea"], in: app)["NSTrackingArea"] ?? 0
        try search(100)
        let after = try counted(["NSTrackingArea"], in: app)["NSTrackingArea"] ?? 0
        #expect(before > 0 && after <= before, "\(before) tracking areas before, \(after) after")
    }

    /// The text views of the library and the system's records of what a view's values depend on.
    private static let typedIn = ["FieldEditor", "NSKeyValueDependency", "NSKeyValueDependencyContext"]

    /// The objects of these classes, as the system's `heap` counts them in the app.
    private func counted(_ names: [String], in app: DrivenApp) throws -> [String: Int] {
        counted(names, in: try kinds(in: app))
    }

    /// The memory of the app by kind, as the system's `heap` lists it, the most bytes first.
    private func kinds(in app: DrivenApp) throws -> String {
        let report = try runTool("/usr/bin/heap", ["-sortBySize", "\(app.processIdentifier)"]).output
        return report.range(of: "   COUNT ").map { String(report[$0.lowerBound...]) } ?? report
    }

    private func counted(_ names: [String], in report: String) -> [String: Int] {
        var counts: [String: Int] = [:]
        for line in report.split(separator: "\n") {
            let words = line.split(separator: " ")
            guard words.count > 3, let count = Int(words[0]) else { continue }
            let name = String(words[3])
            if names.contains(name) {
                counts[name] = count
            }
        }
        return counts
    }
}
