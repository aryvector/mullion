import Foundation
import Testing

// SPEC section 15, the budget lines that can be measured so far, on the demo app in a debug build.
// Run alone: MULLION_BUDGETS=1 swift test --filter Budget

private let megabyte = 1_048_576.0

@Suite(.serialized) struct Budgets {
    /// The arguments that make the demo wear a frame: none for the system's, a theme file for a drawn one
    /// (SPEC 4: "The token `window.frame` has two settings. Both are built and tested."), and the words its
    /// budget lines add.
    private static func frame(_ frame: String) throws -> (arguments: [String], named: String) {
        guard frame == "drawn" else { return ([], "") }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-drawn-\(getpid()).json")
        let theme = #"{ "format": 1, "name": "drawn", "parent": "dark", "base": { "window.frame": "drawn" } }"#
        try Data(theme.utf8).write(to: file)
        return (["--theme", file.path], ", in a drawn frame")
    }

    // "Memory of an app with one empty window: 24 MB."
    @Test(.enabled(if: Budget.on), arguments: ["system", "drawn"]) func anEmptyWindowsMemory(frame: String) throws {
        let (arguments, named) = try Self.frame(frame)
        try Budget.hold(
            "memory of an app with one empty window\(named)", limit: 24, unit: "MB",
            conditions: "\(Budget.build), warm (the program and its fonts were started before), ten apps at once, "
                + "each read 2 s after its window is up, nothing drawn in it"
        ) {
            let apps = try (0..<10).map { _ in try DrivenApp(["--page", "empty"] + arguments) }
            for app in apps { try app.ok("wait") }
            Thread.sleep(forTimeInterval: 2)
            return try apps.map { try $0.number("footprint") / megabyte }
        }
    }

    // "Start to first frame of the small window in section 1: 200 ms." The demo's page `hello` is that window,
    // line for line.
    @Test(.enabled(if: Budget.on), arguments: ["system", "drawn"]) func startToFirstFrame(frame: String) throws {
        let (arguments, named) = try Self.frame(frame)
        // The first start after a build is slower; it is the warm start that the line names.
        try DrivenApp(["--page", "hello"] + arguments).ok("wait")
        try Budget.hold(
            "start to first frame of the small window in section 1\(named)", limit: 200, unit: "ms",
            conditions: "\(Budget.build), warm (started once before, so the system holds the program and its fonts), "
                + "one app at a time a second apart, from the start of the process"
        ) {
            try (0..<12).map { _ in
                // Measured: each start keeps the system's own services busy for a moment (about 3 cores while
                // apps start back to back). A second apart, each start is measured alone.
                Thread.sleep(forTimeInterval: 1)
                let app = try DrivenApp(["--page", "hello"] + arguments)
                defer { app.end() }
                try app.ok("wait")
                return try app.number("first-frame-ms")
            }
        }
    }

    // "Processor use of an idle window over 60 seconds: 30 ms, 0 frames drawn." The demo's first page, and its
    // page of panels in three workspaces: "a folded or hidden panel costs no layout, no drawing and no watching"
    // (CONTROLS, "Panel"), and neither does one that shows while nothing changes.
    @Test(.enabled(if: Budget.on), arguments: ["tokens", "panels"])
    func anIdleWindow(page: String) throws {
        var drawn = [Double]()
        try Budget.hold(
            "processor use of an idle window over 60 s, the demo's page \(page)", limit: 30, unit: "ms",
            conditions: "\(Budget.build), ten apps at once, all threads of each, with the reading of its own numbers, "
                + "the page drawn once and its text laid out"
        ) {
            let apps = try (0..<10).map { _ in try DrivenApp(["--page", page]) }
            defer { for app in apps { app.end() } }
            for app in apps { try app.ok("wait") }
            Thread.sleep(forTimeInterval: 2)
            let before = try apps.map { try $0.stats() }
            Thread.sleep(forTimeInterval: 60)
            let after = try apps.map { try $0.stats() }
            func change(_ name: String) -> [Double] {
                zip(before, after).map { (Double($1[name] ?? "") ?? .infinity) - (Double($0[name] ?? "") ?? 0) }
            }
            drawn = change("draws")
            return change("cpu-ms")
        }
        #expect(drawn == [Double](repeating: 0, count: 10), "an idle window drew")
    }

    // A switch redraws every window within one frame. This is the demo's first page in its window, every layer of it,
    // with the window's own parts. SPEC 15's line "theme switch on a window with 1,000 controls" is not this one:
    // `ControlBudgetTests.swift` measures it.
    @Test(.enabled(if: Budget.on)) func aThemeSwitchOfTheDemoPage() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        try app.ok("wait")
        try Budget.hold(
            "theme switch of the demo's first page, content and the window's own parts", limit: 8.3, unit: "ms",
            conditions: "\(Budget.build), main-thread processor time from the change to the last tile drawn, "
                + "dark to light and back, text laid out before"
        ) {
            try (0..<20).map { round in
                try app.ok("key \(round % 2 == 0 ? 2 : 1)")
                try app.ok("wait")
                return try app.number("switch-ms")
            }
        }
    }

    // The same switch from a fresh start, when nothing of the other theme was ever drawn: each run is a new
    // app and its first switch.
    @Test(.enabled(if: Budget.on)) func theFirstThemeSwitchOfAFreshApp() throws {
        try Budget.hold(
            "first theme switch of a fresh app, the demo's first page", limit: 8.3, unit: "ms",
            conditions: "\(Budget.build), main-thread processor time, one app at a time a second apart, dark to light"
        ) {
            try (0..<10).map { _ in
                Thread.sleep(forTimeInterval: 1)
                let app = try DrivenApp()
                defer { app.end() }
                try app.ok("key 1")
                try app.ok("wait")
                try app.ok("key 2")
                try app.ok("wait")
                return try app.number("switch-ms")
            }
        }
    }

    // SPEC 15 "No leaks" and "every cache has a limit". Three lines from one run of ten apps, each read right
    // after a switch was drawn.
    //
    // Measured: the system keeps up to three copies of every layer that is drawn again, and a fourth while it hands
    // one back (its own region list, read with layers of 6.15 MB: 19.1 MB kept and 6.3 MB "owned unmapped"). It lets
    // go of them at a time of its own choosing, so the footprint flips between levels a copy apart with no change in
    // the code, at rest and right after a switch. A window's are the small ones of the grid, 512 by 256 pixels of
    // 4 bytes each, and only where something is drawn; the app says how many it holds.
    // - One switch: the spec's line for a window that changes, 8 MB above the same window at rest.
    // - Switched over and over: no line of SPEC 15 names a redraw of the whole window in every frame. Held to
    //   the four copies the system may hold and 1 MB more, so a copy kept by the library on top of them fails.
    // - Growth is read where the system's copies are not counted: the bytes the app holds from the allocator.
    //   They were flat from the 440th switch to the 1,240th and rose by 0.06 MB at most from the 40th to the
    //   440th. Held to a tenth of a megabyte over 400 switches, which 0.3 KB lost per switch would break.
    @Test(.enabled(if: Budget.on)) func memoryAfterSwitches() throws {
        let layers = try pixelsHeld(by: []) / megabyte
        try Budget.hold(
            [
                Budget.Line(
                    name: "memory right after one theme switch, above the window at rest", limit: 8, unit: "MB"),
                Budget.Line(
                    name: "memory right after 440 theme switches, above the window at rest",
                    limit: 4 * layers + 1, unit: "MB"),
                Budget.Line(
                    name: "the app's own allocations after 440 theme switches, above the same after its first 40",
                    limit: 0.1, unit: "MB"),
            ],
            conditions: "\(Budget.build), warm (started before; the text cache holds the page's lines from the second "
                + "switch on), ten apps at once, the demo's first page (\(shown(layers)) MB of pixels in its layers)"
        ) {
            let apps = try (0..<10).map { _ in try DrivenApp() }
            defer { for app in apps { app.end() } }
            func read(_ field: String) throws -> [Double] { try apps.map { try $0.number(field) / megabyte } }
            func switchAll(_ rounds: Range<Int>) throws {
                for round in rounds {
                    for app in apps {
                        try app.ok("key \(round % 2 == 0 ? 2 : 1)")
                        try app.ok("wait")
                    }
                }
            }
            for app in apps { try app.ok("wait") }
            Thread.sleep(forTimeInterval: 5)
            let atRest = try read("footprint")
            try switchAll(0..<1)
            let afterOne = try read("footprint")
            try switchAll(1..<40)
            let heapAfterFirst = try read("heap")
            try switchAll(40..<440)
            return [
                zip(afterOne, atRest).map { $0 - $1 }, zip(try read("footprint"), atRest).map { $0 - $1 },
                zip(try read("heap"), heapAfterFirst).map { $0 - $1 },
            ]
        }
    }
}

extension Budgets {
    // "Memory while something changes every frame, above the same window at rest": 8 MB. One box of the layout page
    // follows a value that changes 600 times, each change drawn before the next: ten seconds of a change in every
    // frame.
    @Test(.enabled(if: Budget.on)) func memoryWhileSomethingChangesEveryFrame() throws {
        var layers = [Double]()
        try Budget.hold(
            "memory while something changes every frame, above the window at rest", limit: 8, unit: "MB",
            conditions: "\(Budget.build), warm, ten apps at once, the demo's layout page, one box of it changed "
                + "600 times and drawn each time, read right after the last"
        ) {
            let apps = try (0..<10).map { _ in try DrivenApp(["--page", "layout"]) }
            defer { for app in apps { app.end() } }
            for app in apps { try app.ok("wait") }
            Thread.sleep(forTimeInterval: 5)
            let atRest = try apps.map { try $0.number("footprint") / megabyte }
            let drawnBefore = try apps.map { try $0.number("draws") }
            for _ in 0..<600 {
                for app in apps {
                    try app.ok("key n")
                    try app.ok("wait")
                }
            }
            layers = zip(try apps.map { try $0.number("draws") }, drawnBefore).map { $0 - $1 }
            return zip(try apps.map { try $0.number("footprint") / megabyte }, atRest).map { $0 - $1 }
        }
        // The grid is why the line holds: each change drew the one layer under the box, not the window.
        #expect(layers == [Double](repeating: 600, count: 10), "layers drawn in 600 changes: \(layers)")
    }
}

/// The bytes of the layers that the demo holds once its page is drawn.
private func pixelsHeld(by arguments: [String]) throws -> Double {
    let app = try DrivenApp(arguments)
    defer { app.end() }
    try app.ok("wait")
    return try app.number("tiles") * 512 * 256 * 4
}

private func shown(_ number: Double) -> String { String(format: "%.1f", number) }

// The harness itself, on every run. Inside the suite of the budgets, so that in a budget run its tests take
// their turn with the measurements: one of them keeps a core busy, and none may do that beside a measurement.
extension Budgets {
    @Suite struct Harness {
        @Test func aNumberFromFewerThanTenRunsIsRefused() throws {
            #expect(throws: Budget.Refused.self) { try Budget.Reading([Double](repeating: 1, count: 9)) }
            #expect(throws: Budget.Refused.self) { try Budget.Reading([]) }
            #expect(try Budget.Reading([Double](repeating: 1, count: 10)).runs == 10)
        }

        @Test func theMedianAndTheSpreadAreTheMiddleAndTheEnds() throws {
            let odd = try Budget.Reading([9, 1, 5, 3, 7, 11, 13, 2, 4, 6, 8])
            #expect(odd.median == 6)
            #expect(odd.low == 1)
            #expect(odd.high == 13)
            let even = try Budget.Reading([1, 2, 3, 4, 5, 6, 7, 8, 9, 100])
            #expect(even.median == 5.5)
            #expect(even.high == 100)
        }

        // Three runs in a row agree when each median lies inside the others' spreads widened by one step on each
        // side. The three readings of the table (an optimised build, 11.2, 14.9 and 14.9 ms) disagree unwidened and
        // agree within a piece and a rest, 4.25 ms.
        @Test func runsAgreeWhenEachMedianIsInsideTheOthersSpreadsWidenedByAStep() throws {
            let table = try [
                Budget.Reading([11.0] + [Double](repeating: 11.2, count: 9)),
                Budget.Reading([11.2] + [Double](repeating: 14.9, count: 8) + [15.3]),
                Budget.Reading([11.1] + [Double](repeating: 14.9, count: 8) + [15.2]),
            ]
            #expect(!Budget.agree(table, widenedBy: 0))
            #expect(Budget.agree(table, widenedBy: 4.25))
            let apart = try [table[0], Budget.Reading([19.9] + [Double](repeating: 20, count: 8) + [23.4])]
            #expect(!Budget.agree(apart, widenedBy: 4.25))
            // Every pair is held both ways, and the widened ends count as inside.
            let ten = try Budget.Reading([10] + [Double](repeating: 10, count: 8) + [11])
            let fifteen = try Budget.Reading([Double](repeating: 15, count: 10))
            #expect(Budget.agree([ten, fifteen], widenedBy: 5))
            #expect(!Budget.agree([ten, fifteen], widenedBy: 4))
            #expect(Budget.agree([ten], widenedBy: 0))
        }

        // Quiet is an average under 2.0 cores with no one-second sample over 4.0.
        @Test func quietIsUnderTwoCoresWithNoSecondOverFour() {
            #expect(Budget.isQuiet(average: 1.99, peak: 4.0))
            #expect(!Budget.isQuiet(average: 2.0, peak: 2.0))
            #expect(!Budget.isQuiet(average: 0.5, peak: 4.01))
        }

        @Test func loadIsCountedInCores() {
            let second = UInt64(sysconf(_SC_CLK_TCK))
            #expect(Load.cores(from: 0, to: 3 * second, over: 1) == 3)
            #expect(Load.cores(from: 100, to: 100 + second, over: 2) == 0.5)
            #expect(Load.cores(from: 5, to: 4, over: 1) == 0)
            #expect(Load.cores(from: 0, to: 3 * second, less: 1, over: 1) == 2)
            #expect(Load.cores(from: 0, to: second, less: 5, over: 1) == 0)
            #expect(Load.busyTicks() > 0)
        }

        // The test's own work is not someone else's: the time its own busy thread got is counted as its own.
        // The thread spins until that much was counted, however little of a core the other tests leave it; a
        // count that never comes ends the wait and fails.
        @Test func theTestsOwnWorkIsCountedAsItsOwn() {
            let before = Load.ownSeconds()
            let end = Date().addingTimeInterval(20)
            var spin = 0.0
            while Load.ownSeconds() - before <= 0.7, Date() < end { spin += 1 }
            #expect(spin > 0)
            #expect(Load.ownSeconds() - before > 0.7)
        }

        /// Processor seconds of this process's apps that have ended.
        private static func endedSeconds() -> Double {
            var usage = rusage()
            guard getrusage(RUSAGE_CHILDREN, &usage) == 0 else { return 0 }
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }

        // A line of a few milliseconds is over before the system's counters move: the Mac is watched on until they do.
        @Test func aBusyMacIsSeenAlsoInAShortMeasurement() throws {
            let other = Process()
            other.executableURL = URL(fileURLWithPath: "/bin/sh")
            other.arguments = ["-c", "while [ $SECONDS -lt 6 ]; do :; done"]
            try other.run()
            defer {
                other.terminate()
                other.waitUntilExit()
            }
            Thread.sleep(forTimeInterval: 1)
            let (start, ended, load) = (Date(), Self.endedSeconds(), Load())
            let before = try #require(Load.seconds(of: other.processIdentifier))
            let average = load.stop().average
            let used = try #require(Load.seconds(of: other.processIdentifier)) - before
            // As below: what apps of other tests of this run took off as they ended is put back.
            let seen = average * Date().timeIntervalSince(start) + Self.endedSeconds() - ended
            #expect(seen > 0.4 * used && seen > 0, "\(seen) core seconds seen of \(used) used")
        }

        // What another busy process used is seen as load. Held against what that process did use, not against a
        // whole core: in a run where every core is taken by the tests themselves it gets less than one.
        @Test func anotherBusyProcessIsSeen() throws {
            let start = Date()
            let load = Load()
            let other = Process()
            // A loop that ends by itself after five seconds: a test run that is stopped before `terminate` leaves
            // no busy process behind.
            other.executableURL = URL(fileURLWithPath: "/bin/sh")
            other.arguments = ["-c", "while [ $SECONDS -lt 5 ]; do :; done"]
            try other.run()
            let ended = Self.endedSeconds()
            Thread.sleep(forTimeInterval: 1.5)
            let used = try #require(Load.seconds(of: other.processIdentifier))
            let (average, peak) = load.stop()
            let passed = Date().timeIntervalSince(start)
            let seen = average * passed
            // What apps of other tests of this run used in all their life is taken off as "own" when they end
            // inside the measurement: it is put back here, so that this test holds beside them too. A budget run
            // takes one test at a time, and there this is nought.
            let takenOff = Self.endedSeconds() - ended
            other.terminate()
            // Its time is counted here, and not inside the test that comes next.
            other.waitUntilExit()
            // One process on one core: it cannot have used more than the time that passed.
            #expect(used > 0.2 && used < passed + 0.1, "the other process used \(used) s in \(passed) s")
            #expect(
                seen + takenOff > 0.8 * used, "\(seen) core seconds seen and \(takenOff) taken off, of \(used) used")
            #expect(peak >= average)
        }
    }
}
