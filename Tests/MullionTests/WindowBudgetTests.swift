import AppKit
import Testing

@testable import Mullion
@testable import thousand

// Every control has its own resource budget and test. The lines of the window parts and of the messages (CONTROLS,
// "Panel": "a folded or hidden panel costs no layout, no drawing and no watching"; "Scroll": "scrolling moves what is
// drawn already; only newly shown strips are drawn"). Each is held to a line SPEC 15 has already: one frame of a
// scroll, one changed control, or one frame of 8.3 ms for a change of the whole window. The window is one of 400
// controls in four panels, with a second workspace of 100.
// Run alone: MULLION_BUDGETS=1 swift test --filter Budget

@MainActor private func freshLook() throws -> Look {
    try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
}

@MainActor private struct Desktop {
    let surface: Surface
    let said = Value("ready")
    let warns = Value("")
    let asks = Value(false)

    init(_ look: Look) {
        let window = Thousand.window(said: said, warns: warns, asks: asks)
        surface = Surface(look: look, size: Thousand.windowSize)
        surface.commands = CommandBook { [] }
        surface.adopt(Chrome.node(for: window))
        surface.drawNow()
    }

    func find<T: Node>(_ kind: T.Type, in node: Node? = nil, where fits: (T) -> Bool = { _ in true }) -> T? {
        guard let node = node ?? surface.root else { return nil }
        if let found = node as? T, fits(found) { return found }
        for child in node.children {
            if let found = find(kind, in: child, where: fits) { return found }
        }
        return nil
    }

    /// The main thread's processor time of one change, to its last layer drawn.
    func spent(_ change: () -> Void) -> Double {
        let started = Measure.threadNanoseconds()
        change()
        surface.drawNow()
        return Double(Measure.threadNanoseconds() - started) / 1e6
    }
}

private let frame = 8.3
/// The most of the main thread that a frame may take while input is handled: 4 ms in the median, 8.3 ms at worst.
private let input = 4.0
private let made =
    "\(Budget.build), main-thread processor time from the change to the last layer drawn; a surface of 1700 by 1100 "
    + "points in no window that holds 400 controls in four panels, and 100 in a second workspace"

extension Budgets {
    @Test(.enabled(if: Budget.on)) @MainActor func foldingAndOpeningAPanel() throws {
        let desktop = Desktop(try freshLook())
        let panel = try #require(desktop.find(PanelNode.self) { $0.panel.id == "kinds" })
        try Budget.hold(
            [
                Budget.Line(name: "folding a panel of 100 controls", limit: frame, unit: "ms"),
                Budget.Line(name: "opening a panel of 100 controls", limit: frame, unit: "ms"),
            ], conditions: made
        ) {
            var (folds, opens): ([Double], [Double]) = ([], [])
            for _ in 0..<12 {
                folds.append(desktop.spent { panel.set(folded: true) })
                #expect(panel.body == nil)
                opens.append(desktop.spent { panel.set(folded: false) })
                #expect(panel.body != nil)
            }
            return [folds, opens]
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func switchingTheWorkspace() throws {
        let desktop = Desktop(try freshLook())
        let desk = try #require(desktop.surface.desk?.desk)
        try Budget.hold(
            [
                Budget.Line(name: "switching to a workspace of 100 controls", limit: frame, unit: "ms"),
                Budget.Line(name: "switching to a workspace of 400 controls", limit: frame, unit: "ms"),
            ], conditions: made + "; each workspace was shown once before"
        ) {
            var (small, large): ([Double], [Double]) = ([], [])
            for _ in 0..<12 {
                small.append(desktop.spent { desk.show("design") })
                #expect(desktop.surface.panels.map(\.panel.id) == ["canvas"])
                large.append(desktop.spent { desk.show("edit") })
                #expect(desktop.surface.panels.count == 4)
            }
            return [small, large]
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func movingTheLineBetweenTwoPanels() throws {
        let desktop = Desktop(try freshLook())
        let split = try #require(desktop.find(SplitNode.self))
        try Budget.hold(
            "moving the line between two areas of a window of 400 controls: one step", limit: input, unit: "ms",
            worst: frame, guarded: frame,
            conditions: made + "; the line goes 8 points one way and back, the areas on both sides laid out again"
        ) {
            (0..<24).map { round in
                let before = split.children[0].frame.width + (round % 2 == 0 ? 8 : -8)
                let (drawn, at) = (desktop.surface.counts.draws, split.children[0].frame.width)
                let spent = desktop.spent { split.set(line: 0, before: before) }
                #expect(split.children[0].frame.width != at && desktop.surface.counts.draws > drawn)
                return spent
            }
        }
    }

    // SPEC 15: "Scrolling a 100,000-row list: one frame: 2 ms, and no frame missed." An area of the size of a
    // panel, with 100 controls of which two dozen show, is held to the 2 ms; an area that shows 440 of 1,000
    // controls at once to "no frame missed". A scroll places the parts again and measures none (CONTROLS,
    // "Scroll").
    @Test(.enabled(if: Budget.on)) @MainActor func scrollingAnAreaOfControls() throws {
        let kinds = ["text", "button", "tick box", "switch", "slider", "number field"]
        let panel = Surface(look: try freshLook(), size: CGSize(width: 300, height: 400))
        panel.adopt(
            Scroll { Column(gap: .space1) { for number in 0..<100 { Thousand.control(kinds[number % 6], number) } } }
                .build())
        let large = Surface(look: try freshLook(), size: CGSize(width: 800, height: 600))
        large.adopt(Scroll { Thousand.page(following: Value(0)) }.build())
        let frames = 30
        @MainActor func run(_ surface: Surface) throws -> (middle: Double, slowest: Double) {
            let scroll = try #require(surface.root as? ScrollNode)
            _ = scroll.scroll(by: CGSize(width: 0, height: 100_000))
            surface.drawNow()
            let each = (0..<frames).map { _ in
                let (drawn, started) = (surface.counts.draws, Measure.threadNanoseconds())
                let moved = scroll.scroll(by: CGSize(width: 0, height: -12))
                surface.drawNow()
                let spent = Double(Measure.threadNanoseconds() - started) / 1e6
                #expect(moved && surface.counts.draws > drawn, "the area did not scroll, or drew nothing")
                #expect(surface.counts.measured == 0, "a scroll measured parts again")
                return spent
            }.sorted()
            return (each[frames / 2], each[frames - 1])
        }
        for surface in [panel, large] { surface.drawNow() }
        try Budget.hold(
            [
                Budget.Line(name: "scrolling an area of 100 controls, 24 in view: one frame", limit: 2, unit: "ms"),
                Budget.Line(
                    name: "scrolling an area of 1,000 controls, 440 in view: one frame", limit: input, unit: "ms",
                    guarded: frame),
                Budget.Line(
                    name: "scrolling an area of 1,000 controls, 440 in view: the slowest of \(frames) frames",
                    limit: frame, unit: "ms"),
            ],
            conditions: "\(Budget.build), main-thread processor time from the scroll to the last layer drawn; surfaces "
                + "of 300 by 400 and of 800 by 600 points in no window, 12 points a frame, back to the start "
                + "before each run"
        ) {
            var (small, middle, slowest): ([Double], [Double], [Double]) = ([], [], [])
            for _ in 0..<Budget.fewestRuns {
                small.append(try run(panel).middle)
                let run = try run(large)
                middle.append(run.middle)
                slowest.append(run.slowest)
            }
            return [small, middle, slowest]
        }
    }

    // SPEC 15: "Time to draw one changed control: 1 ms." What the status line says is one changed control.
    @Test(.enabled(if: Budget.on)) @MainActor func theStatusLineSaysSomethingElse() throws {
        let desktop = Desktop(try freshLook())
        try Budget.hold(
            "the status line's text changes, in a window of 400 controls", limit: 1, unit: "ms", conditions: made
        ) {
            (1...20).map { round in
                let laid = desktop.surface.counts.layouts
                let spent = desktop.spent { desktop.said.value = "saved \(round)" }
                #expect(desktop.surface.counts.layouts == laid, "a new text in the status line laid the window out")
                return spent
            }
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func aMessageAndADialogAppear() throws {
        let desktop = Desktop(try freshLook())
        try Budget.hold(
            [
                Budget.Line(name: "an inline message appears above 100 controls", limit: frame, unit: "ms"),
                Budget.Line(name: "a dialog opens over a window of 400 controls", limit: frame, unit: "ms"),
                Budget.Line(name: "a dialog closes over a window of 400 controls", limit: frame, unit: "ms"),
            ], conditions: made
        ) {
            var (message, opens, closes): ([Double], [Double], [Double]) = ([], [], [])
            for _ in 0..<12 {
                message.append(desktop.spent { desktop.warns.value = "The export stopped: the disk is full." })
                _ = desktop.spent { desktop.warns.value = "" }
                opens.append(desktop.spent { desktop.surface.answer { desktop.asks.value = true } })
                #expect(desktop.surface.overlay != nil)
                closes.append(desktop.spent { desktop.asks.value = false })
                #expect(desktop.surface.overlay == nil)
            }
            return [message, opens, closes]
        }
    }

    // Every control has its own resource budget and test. A hint and a tooltip stand once in a window, so a thousand
    // of them is no reading: what they cost comes with the pointer. Each is one changed part, held to SPEC 15's "Time
    // to draw one changed control: 1 ms".
    @Test(.enabled(if: Budget.on)) @MainActor func theHintAndTheTooltipFollowThePointer() throws {
        let desktop = Desktop(try freshLook())
        let surface = desktop.surface
        let hint = try #require(desktop.find(HintNode.self))
        let panel = try #require(desktop.find(PanelNode.self) { $0.panel.id == "stage" })
        func middle(_ node: Node) -> CGPoint { CGPoint(x: node.frame.midX, y: node.frame.midY) }
        func hinted(_ number: Int) throws -> CGPoint {
            try middle(#require(desktop.find(ButtonNode.self, in: panel) { $0.items.first?.name == "\(number)" }))
        }
        let (first, second) = (try hinted(1), try hinted(5))
        // A text says nothing of itself: over it the hint shows the app's own line, and a tooltip goes.
        let plain = try middle(#require(desktop.find(TextNode.self, in: panel) { $0.items.first?.name == "44" }))
        try Budget.hold(
            [
                Budget.Line(
                    name: "a pointer move that changes the hint, in a window of 400 controls", limit: 1, unit: "ms"),
                Budget.Line(name: "a tooltip appears, in a window of 400 controls", limit: 1, unit: "ms"),
                Budget.Line(name: "a tooltip goes as the pointer leaves, and the hint with it", limit: 1, unit: "ms"),
            ], conditions: made + "; the pointer goes from one button with a hint to another, rests, and leaves"
        ) {
            var (moves, shows, goes): ([Double], [Double], [Double]) = ([], [], [])
            for round in 0..<20 {
                _ = desktop.spent { surface.pointerMoved(to: round % 2 == 0 ? first : second) }
                let laid = surface.counts.layouts
                moves.append(desktop.spent { surface.pointerMoved(to: round % 2 == 0 ? second : first) })
                #expect(hint.shown.name == (round % 2 == 0 ? "5" : "1") && surface.counts.layouts == laid)
                #expect(surface.tip == nil)
                shows.append(desktop.spent { surface.beats.fireAll() })
                #expect(surface.tip?.frame.isEmpty == false, "no tooltip showed")
                goes.append(desktop.spent { surface.pointerMoved(to: plain) })
                #expect(surface.tip == nil && hint.shown.name.isEmpty)
            }
            return [moves, shows, goes]
        }
    }

    // The disk has a limit beside the processor. Writes while editing, background work included, are at most 5 MB a
    // second over any 10 s, and one edit writes at most 64 KB. SPEC 4: "The file is written when a setting is chosen
    // …, whole and in one step, and only when something changed." A line that is dragged is chosen once, when it is
    // let go, and a panel that is moved once: so the settings file is written once for each, whatever the steps of
    // the drag. The rate is read where it is highest: lines let go and panels moved one after the other with no rest,
    // faster than a hand does it. Under 5 MB in every second there is under it over any 10 s.
    @Test(.enabled(if: Budget.on)) @MainActor func theSettingsFileWhilePanelsAreMovedAndLinesDragged() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        let settings = Settings(folder: folder)
        let desktop = Desktop(try freshLook())
        let surface = desktop.surface
        let desk = try #require(surface.desk?.desk)
        desk.attach(settings.deskStore)
        var last: Int?
        /// How often the file was put in place since the last asking: a write is a new file that takes the
        /// old one's place.
        func written() -> Int {
            settings.wait()
            let now = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.systemFileNumber] as? Int
            defer { last = now }
            return now == last ? 0 : 1
        }
        func size() -> Double {
            Double(((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int) ?? .max) / 1024
        }
        try Budget.hold(
            [
                Budget.Line(
                    name: "writes of the settings file for a line dragged 60 steps and let go", limit: 1, unit: "writes"
                ),
                Budget.Line(
                    name: "writes of the settings file for a panel moved to another area", limit: 1, unit: "writes"),
                Budget.Line(
                    name: "the settings file after it, of a window of five panels in two workspaces", limit: 64,
                    unit: "KB"),
                Budget.Line(
                    name: "written to the disk while lines are let go and panels moved with no rest between",
                    limit: 5, unit: "MB a second", worst: 5),
            ],
            conditions: "\(Budget.build); a new file takes the old one's place for each write, counted after every "
                + "step once the queue that writes is empty; " + made
        ) {
            var (drags, moves, sizes, rates): ([Double], [Double], [Double], [Double]) = ([], [], [], [])
            for round in 0..<12 {
                let started = ContinuousClock.now
                let line = try #require(desktop.find(SplitLineNode.self))
                let from = CGPoint(x: line.frame.midX, y: line.frame.midY)
                var count = 0
                // Across and down by the same steps: the line moves whichever way its split runs.
                func at(_ step: Int) -> CGPoint {
                    let far = Double(round % 2 == 0 ? step : -step)
                    return CGPoint(x: from.x + far, y: from.y + far)
                }
                surface.pointerDown(at: from)
                for step in 1...60 {
                    surface.pointerDragged(to: at(step))
                    surface.drawNow()
                    count += written()
                }
                #expect(count == 0, "the file was written while the line was held")
                surface.pointerUp(at: at(60))
                drags.append(Double(count + written()))
                #expect(drags.last == 1, "a line that was let go was not kept")
                desk.change { round % 2 == 0 ? $0.stack("parts", on: "stage") : $0.put("parts", at: .right) }
                surface.drawNow()
                moves.append(Double(written()))
                sizes.append(size())
                // Both writes of the round, each the whole file, over the time the round took.
                let took = ContinuousClock.now - started
                let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
                rates.append((drags[round] + moves[round]) * size() / 1024 / seconds)
            }
            return [drags, moves, sizes, rates]
        }
    }

    // Memory is the footprint, graphics included. The window's parts are held to the line of every control, 16 KB a
    // part: 400 controls and the fifteen parts of the window itself, its panels, lines, tabs, message, dialog and
    // status line. The pixels of its layers are the graphics memory, inside the footprint: one copy of the window's
    // area at most, and less where nothing is drawn. The whole process is held to an empty window's 24 MB, those
    // pixels and the parts.
    @Test(.enabled(if: Budget.on)) func theMemoryOfAWindowOfPanels() throws {
        let parts = 415 * 16.0 / 1024
        let read = try FreshProcess.window()
        try Budget.hold(
            [
                Budget.Line(
                    name: "memory of a window of 400 controls in four panels, above its pixels and an empty surface",
                    limit: parts, unit: "MB"),
                Budget.Line(
                    name: "graphics memory of that window: the pixels its layers hold", limit: read.area, unit: "MB"),
                Budget.Line(
                    name: "footprint of the process that shows that window, its pixels inside",
                    limit: 24 + read.area + parts, unit: "MB"),
            ],
            conditions: "\(Budget.build); the footprint from a process of its own for every run, beside one that "
                + "shows a surface of the same size drawn full, each less the pixels of its own layers; a surface "
                + "of 1700 by 1100 points at scale 2 in no window, whose whole area is "
                + String(format: "%.1f", read.area) + " MB of pixels; a second workspace of 100 controls that "
                + "was never shown"
        ) { [read.above, read.pixels, read.whole] }
    }

    // The main thread, per frame of input: 4 ms median, 8.3 ms worst. A timeline is zoomed by a pinch with the pointer on
    // it: each frame changes what the hint and the tooltip may say, and the part is asked what lies there.
    @Test(.enabled(if: Budget.on)) @MainActor func aPartOfManyItemsThatChangesUnderThePointer() throws {
        let zoom = Value(1.0)
        @MainActor func shown(_ count: Int) throws -> Surface {
            let surface = Surface(look: try freshLook(), size: CGSize(width: 800, height: 200))
            surface.adopt(
                Column {
                    ManyItems(count: count, zoom: zoom)
                    Hint()
                }.build())
            surface.drawNow()
            return surface
        }
        let (many, few) = (try shown(2_000), try shown(20))
        let on = CGPoint(x: 300, y: 20)
        func run(_ surface: Surface) -> Double {
            let each = (0..<60).map { step in
                let started = Measure.threadNanoseconds()
                zoom.value = 1 + Double(step % 30) / 1_000
                surface.drawNow()
                return Double(Measure.threadNanoseconds() - started) / 1e6
            }.sorted()
            return each[30]
        }
        let what = "a custom part of 2,000 items changes: one frame"
        let line = Budget.Line(name: "", limit: 4, unit: "ms", worst: frame, guarded: 2 * frame)
        try Budget.hold(
            [
                line.named("\(what), the pointer elsewhere"), line.named("\(what), under the pointer"),
                line.named("\(what), under the pointer with its tooltip"),
                line.named("a custom part of 20 items changes: one frame, under the pointer"),
            ],
            conditions: "\(Budget.build), main-thread processor time from the change of its zoom to the last layer "
                + "drawn, the median of 60 frames; a surface of 800 by 200 points in no window"
        ) {
            var times = Array(repeating: [Double](), count: 4)
            for _ in 0..<Budget.fewestRuns {
                many.pointerMoved(to: nil)
                times[0].append(run(many))
                many.pointerMoved(to: on)
                times[1].append(run(many))
                many.beats.fireAll()
                #expect(many.tip != nil)
                times[2].append(run(many))
                #expect(many.tip != nil)
                few.pointerMoved(to: on)
                times[3].append(run(few))
            }
            return times
        }
    }
}

/// A timeline of many clips side by side, which draws those that show.
private struct ManyItems: CustomPart {
    let count: Int
    let zoom: Value<Double>

    private func box(_ place: Int, _ size: CGSize) -> CGRect {
        CGRect(x: Double(place) * 40 * zoom.value, y: 0, width: 38 * zoom.value, height: size.height)
    }

    func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 800, height: 40) }

    func draw(_ painter: Painter, in size: CGSize) {
        for place in 0..<min(count, Int(size.width / (40 * zoom.value)) + 1) { painter.fill(box(place, size), .card) }
    }

    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            name: "timeline", value: "\(count) clips",
            items: (0..<count).map { place in
                ReaderItem(
                    .button, name: "clip \(place)", value: "\(place) to \(place + 1) seconds", hint: "selects the clip",
                    box: box(place, size))
            })
    }

    var follows: [Follow] { [Follow(zoom)] }
}
