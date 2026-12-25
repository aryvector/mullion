import AppKit
import Testing

@testable import Mullion

// SPEC section 15: "Delay from a key event's own time to its letter committed to the layer tree, in a text
// field: over 100 key presses: median 8.3 ms, one frame; worst 16.7 ms, two; 2 ms of it processor time on the
// main thread." CONTROLS, "Text field", cost: "memory per field". "Text area", cost: "typing delay with 10,000
// lines of text in it".
// Run alone: MULLION_BUDGETS=1 swift test --filter Budget

/// A window that is never put on the screen, with these parts in a column and the first field in focus.
@MainActor private func typingWindow(
    @Parts _ parts: () -> [any Part]
) throws -> (window: NSWindow, surface: Surface) {
    let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
    let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
    let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered,
        defer: false)
    window.contentView = surface
    surface.adopt(Column(parts).padding(.space6).build())
    surface.drawNow()
    surface.keyPressed(.tab)
    return (window, surface)
}

/// Presses a letter key 100 times, each as a key event sent to the window, and gives for each press the time
/// from the event's own time until the window has drawn and its layers are handed over, and the processor
/// time the main thread spent on it, both in milliseconds.
@MainActor private func hundredPresses(
    _ window: NSWindow, _ surface: Surface
) throws -> (delay: [Double], work: [Double]) {
    var (delay, work): ([Double], [Double]) = ([], [])
    for _ in 0..<100 {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                isARepeat: false, keyCode: 0))
        let started = Measure.threadNanoseconds()
        window.sendEvent(event)
        surface.drawNow()
        window.displayIfNeeded()
        CATransaction.flush()
        work.append(Double(Measure.threadNanoseconds() - started) / 1e6)
        delay.append((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000)
    }
    return (delay, work)
}

private func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

/// - Parameter empty: takes out what was typed, before each try: a press costs more the longer the text, and a second
///   try, after a noisy one, would start with the first one's 1,000 letters.
@MainActor private func holdTyping(
    _ what: String, in window: NSWindow, _ surface: Surface, empty: @MainActor () -> Void = {},
    typed: @MainActor () -> Int
) throws {
    let conditions =
        "\(Budget.build), in the test's own process; a key event sent to a window that is not on the screen; from "
        + "the event's own time until the surface and the text view have drawn and the layers are handed over; "
        + "ten runs of 100 presses; no wait for the screen's next frame is in it"
    try Budget.hold(
        [
            Budget.Line(name: "key press to letter in \(what), median of 100 presses", limit: 8.3, unit: "ms"),
            Budget.Line(name: "key press to letter in \(what), worst of 100 presses", limit: 16.7, unit: "ms"),
            Budget.Line(name: "main-thread processor time of one key press in \(what)", limit: 2, unit: "ms"),
        ], conditions: conditions
    ) {
        var (medians, worsts, works): ([Double], [Double], [Double]) = ([], [], [])
        empty()
        for _ in 0..<10 {
            let before = typed()
            let (delay, work) = try hundredPresses(window, surface)
            #expect(typed() == before + 100, "the presses did not arrive as letters")
            medians.append(middle(delay))
            worsts.append(delay.max() ?? .infinity)
            works.append(middle(work))
        }
        return [medians, worsts, works]
    }
}

extension Budgets {
    @Test(.enabled(if: Budget.on)) @MainActor func aKeyPressInATextField() throws {
        let text = Value("")
        let (window, surface) = try typingWindow { TextField("Title", text: text) }
        try holdTyping("a text field", in: window, surface, empty: { text.value = "" }, typed: { text.value.count })
    }

    @Test(.enabled(if: Budget.on)) @MainActor func aKeyPressInATextAreaOfTenThousandLines() throws {
        let lines = (1...10_000).map { "line \($0) of the notes" }.joined(separator: "\n")
        let text = Value(lines)
        let (window, surface) = try typingWindow { TextArea("Notes", text: text, lines: 3...8) }
        // Typed at the end, where the text before the press and the one after it are alike the longest.
        let view = try #require(window.firstResponder as? NSTextView)
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        try holdTyping("a text area of 10,000 lines", in: window, surface) { text.value.count }
    }

    // CONTROLS, "Text area", cost: "only the visible lines are laid out", also where the text is one line without an
    // end in sight. A fast wheel moves some 15 rows for one event, and that is one piece of input.
    @Test(.enabled(if: Budget.on)) @MainActor func scrollingInATextAreaOfOneLongLine() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let words = [
            ("ASCII", "seven words stand here in a row "), ("other letters", "sieben Wörter stehen in der Reihe"),
        ]
        let areas = try words.map { kind, some in
            let long = String(repeating: some, count: 1_000_000 / some.utf16.count)
            let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
            let node = TextArea("Notes", text: Value(long), lines: 3...8).build()
            surface.adopt(node)
            surface.drawNow()
            return (kind, surface, try #require(node as? TextAreaNode))
        }
        try Budget.hold(
            areas.flatMap { kind, _, _ in
                ["up", "down"].map {
                    Budget.Line(
                        name: "scrolling 15 rows \($0) in a text area of one line of 1,000,000 characters, \(kind)",
                        limit: 4, unit: "ms", worst: 8.3)
                }
            },
            conditions: "\(Budget.build), main-thread processor time from the scroll to the last layer drawn; an "
                + "area at rest, some 300 rows down in its text, scrolled up and down in turn"
        ) {
            areas.flatMap { _, surface, area in
                @MainActor func scroll(_ rows: Double) -> Double {
                    let started = Measure.threadNanoseconds()
                    let by = CGSize(width: 0, height: rows * surface.areaLines().pitch)
                    #expect(area.scroll(by: by, phase: .changed, momentum: false), "the area did not scroll")
                    surface.drawNow()
                    return Double(Measure.threadNanoseconds() - started) / 1e6
                }
                _ = (scroll(-300), scroll(15))
                let runs = (0..<10).map { _ in (down: scroll(-15), up: scroll(15)) }
                return [runs.map(\.up), runs.map(\.down)]
            }
        }
    }

    // CONTROLS, "Text field", cost: "memory per field". Held to SPEC 15's line for a control and read as that
    // line is: the footprint 1,000 fields add above a surface of the same size drawn full, each read in a
    // process of its own (memory is the process footprint), and the allocator's bytes beside it.
    @Test(.enabled(if: Budget.on)) @MainActor func memoryPerTextField() throws {
        let size = CGSize(width: 1700, height: 2000)
        @MainActor func look() throws -> Look {
            try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        }
        try Budget.hold(
            [
                Budget.Line(
                    name: "memory per text field: footprint of 1,000 at rest above the same surface drawn full",
                    limit: 16, unit: "KB"),
                Budget.Line(
                    name: "bytes held from the allocator per text field, of 1,000 at rest", limit: 16, unit: "KB"),
            ],
            conditions: "\(Budget.build); 1,000 text fields with a label and a text, laid out and drawn at scale 2 on "
                + "a surface in no window; none has the focus, so none has the system's text view; the first "
                + "line from a process of its own for every run, beside one that shows the same surface drawn "
                + "full; the second in the test's own process, a new look and surface for each run"
        ) {
            let fresh = try FreshProcess.thousand(of: "text field")
            var held: [Double] = []
            for _ in 0..<10 {
                let worn = try look()
                let heap = Measure.heapInUse()
                let surface = Surface(look: worn, size: size)
                let page = Column(gap: .space1) {
                    for row in 0..<40 {
                        Row(gap: .space3) {
                            for column in 0..<25 { TextField("Name", text: Value("\(row * 25 + column)")) }
                        }
                    }
                }
                surface.adopt(page.build())
                surface.drawNow()
                held.append(Double(Measure.heapInUse() - heap) / 1000 / 1024)
                #expect(surface.counts.draws > 0, "nothing was drawn")
            }
            return [fresh.above, held]
        }
    }
}
