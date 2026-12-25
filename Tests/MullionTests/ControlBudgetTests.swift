import AppKit
import Testing

@testable import Mullion
@testable import thousand

// SPEC section 15, the lines that count controls, measured on 1,000 simple controls: "text, button, tick box,
// switch", 250 of each.
// Run alone: MULLION_BUDGETS=1 swift test --filter Budget

/// 1,000 controls in 40 rows of 25 on a surface they fill: a text, a button, a tick box and a switch by turns,
/// each with a name of its own. The first text follows `value`.
@MainActor private func thousandControls(_ look: Look, following value: Value<Int>) -> Surface {
    let surface = Surface(look: look, size: CGSize(width: 1700, height: 1100))
    surface.adopt(Thousand.page(following: value).build())
    surface.drawNow()
    return surface
}

@MainActor private func freshLook() throws -> Look {
    try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
}

extension Budgets {
    // "Memory per control, averaged over 1,000 simple controls: 16 KB." Memory is the process footprint as macOS
    // counts it. So the line is the footprint the thousand add above a surface of the same size that one box draws
    // full, each of the two read in a process of its own: the pixels of the area are the window's cost, with a
    // control on it or without, and are in both alike. The bytes held from the allocator are read beside it, in this
    // process, where they are exact.
    @Test(.enabled(if: Budget.on)) @MainActor func memoryPerControl() throws {
        try Budget.hold(
            [
                Budget.Line(
                    name: "memory per control: footprint of 1,000 controls above the same surface drawn full",
                    limit: 16, unit: "KB"),
                Budget.Line(name: "bytes held from the allocator per control, of 1,000", limit: 16, unit: "KB"),
                Budget.Line(
                    name: "footprint of a process that shows the same surface drawn full", limit: 40, unit: "MB"),
            ],
            conditions: "\(Budget.build); 1,000 controls (text, button, tick box, switch; 250 of each) laid out and "
                + "drawn at scale 2 on a surface in no window, as large as they want to be; the first and third "
                + "line each from a process of its own for every run, the same tiles of pixels in both; the "
                + "second in the test's own process, a new look and surface for each run"
        ) {
            let fresh = try FreshProcess.thousand(of: "mixed")
            var held: [Double] = []
            for _ in 0..<10 {
                let look = try freshLook()
                let heap = Measure.heapInUse()
                let surface = thousandControls(look, following: Value(0))
                held.append(Double(Measure.heapInUse() - heap) / 1000 / 1024)
                #expect(surface.counts.draws > 0, "nothing was drawn")
            }
            return [fresh.above, held, fresh.full]
        }
    }

    // Every control has a resource budget and a test of its own. Each kind alone, a thousand of it, held to the two
    // lines SPEC 15 gives a control: 16 KB, and 100 ms to create and first draw the thousand. A select is measured
    // closed: its menu is there only while it is open. A picture shows pixels the app holds; one from a file has its
    // own lines in the picture tests. A text area is among them: at rest it holds no text view of the system's, which
    // is lent to the area that has the keyboard (its typing lines are speed lines).
    @Test(
        .enabled(if: Budget.on),
        arguments: Thousand.kinds)
    @MainActor func aThousandOfOneKind(kind: String) throws {
        @MainActor func thousand(_ look: Look) -> Surface {
            let surface = Surface(look: look, size: CGSize(width: 3400, height: 2200))
            surface.commands = CommandBook { Thousand.commands }
            surface.adopt(Thousand.page(of: kind).build())
            surface.drawNow()
            return surface
        }
        _ = thousand(try freshLook())
        try Budget.hold(
            [
                Budget.Line(
                    name: "memory per \(kind): footprint of 1,000 above the same surface drawn full", limit: 16,
                    unit: "KB"),
                Budget.Line(name: "bytes held from the allocator per \(kind), of 1,000", limit: 16, unit: "KB"),
                Budget.Line(name: "time to create and first draw 1,000 of \(kind)", limit: 100, unit: "ms"),
            ],
            conditions: "\(Budget.build); the footprint from a process of its own for every run, beside one that "
                + "shows a surface of the same size drawn full; in the test's own process the bytes held from "
                + "the allocator and the main-thread processor time, from the first part made to the last "
                + "layer drawn, a new look and surface for each run"
        ) {
            let fresh = try FreshProcess.thousand(of: kind)
            var (held, spent): ([Double], [Double]) = ([], [])
            for _ in 0..<10 {
                let look = try freshLook()
                let (before, started) = (Measure.heapInUse(), Measure.threadNanoseconds())
                let surface = thousand(look)
                spent.append(Double(Measure.threadNanoseconds() - started) / 1e6)
                held.append(Double(Measure.heapInUse() - before) / 1000 / 1024)
                #expect(surface.counts.draws > 0, "nothing was drawn")
            }
            return [fresh.above, held, spent]
        }
    }

    // "Time to create and first draw 1,000 controls: 100 ms."
    @Test(.enabled(if: Budget.on)) @MainActor func creatingAndDrawingAThousandControls() throws {
        try Budget.hold(
            "time to create and first draw 1,000 controls", limit: 100, unit: "ms",
            conditions: "\(Budget.build), main-thread processor time from the first part made to the last layer "
                + "drawn; a new look for each run, so no line was laid out before; the faces were loaded before"
        ) {
            _ = thousandControls(try freshLook(), following: Value(0))
            return try (0..<10).map { _ in
                let look = try freshLook()
                let started = Measure.threadNanoseconds()
                let surface = thousandControls(look, following: Value(0))
                let spent = Double(Measure.threadNanoseconds() - started) / 1e6
                #expect(surface.counts.draws > 0, "nothing was drawn")
                return spent
            }
        }
    }

    // "Time to draw one changed control: 1 ms."
    @Test(.enabled(if: Budget.on)) @MainActor func drawingOneChangedControl() throws {
        let value = Value(0)
        let surface = thousandControls(try freshLook(), following: value)
        try Budget.hold(
            "time to draw one changed control among 1,000", limit: 1, unit: "ms",
            conditions: "\(Budget.build), main-thread processor time from the value's change to its layer drawn"
        ) {
            (1...20).map { round in
                let (drawn, laid) = (surface.counts.draws, surface.counts.layouts)
                let started = Measure.threadNanoseconds()
                value.value = round
                surface.drawNow()
                let spent = Double(Measure.threadNanoseconds() - started) / 1e6
                #expect(surface.counts.draws == drawn + 1, "one change drew more than its own layer")
                #expect(surface.counts.layouts == laid, "one change laid the tree out again")
                return spent
            }
        }
    }

    // "Theme switch on a window with 1,000 controls: 8.3 ms: one frame." Each switch redraws every window within one
    // frame, so the slowest run is held to the frame too. In a window, with the window's own parts: the thousand are
    // its content under its title bar, and the clock runs until the system has taken every change of the window.
    @Test(.enabled(if: Budget.on)) @MainActor func aThemeSwitchOfAThousandControls() throws {
        let look = try freshLook()
        look.choose(.pinned("dark"))
        let host = WindowHost(
            Window("w", width: 1700, height: 1100) { Thousand.page(following: Value(0)) }, look: look, undo: .builtIn,
            driven: true, kept: nil)
        host.show(driven: true)
        let surface = host.surface
        @MainActor func drawn() {
            surface.drawNow()
            host.window.displayIfNeeded()
            CATransaction.flush()
        }
        // Both themes were worn once before, as in a window that has been in use.
        for theme in ["light", "dark"] {
            look.choose(.pinned(theme))
            drawn()
        }
        let size = surface.bounds.size
        try #require(size.width >= 1700 && size.height >= 1000, "the screen is too small for the thousand: \(size)")
        defer { host.window.close() }
        try Budget.hold(
            "theme switch on a window with 1,000 controls", limit: 8.3, unit: "ms", worst: 8.3, guarded: 8.3,
            conditions: "\(Budget.build), main-thread processor time from the change until the last layer is drawn and "
                + "the system has taken the window's changes, dark to light and back, text laid out before; a "
                + "window of \(Int(size.width)) by \(Int(size.height)) points with its title bar, below the desktop"
        ) {
            (0..<20).map { round in
                let (draws, laid) = (surface.counts.draws, surface.counts.layouts)
                let started = Measure.threadNanoseconds()
                look.choose(.pinned(round % 2 == 0 ? "light" : "dark"))
                drawn()
                let spent = Double(Measure.threadNanoseconds() - started) / 1e6
                #expect(surface.counts.draws > draws, "the switch drew nothing")
                #expect(surface.counts.layouts == laid, "the switch laid the tree out again")
                return spent
            }
        }
    }
}
