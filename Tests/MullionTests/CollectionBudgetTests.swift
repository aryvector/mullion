import AppKit
import Testing

@testable import Mullion
@testable import thousand

// SPEC section 15, the lines of a collection: "Scrolling a 100,000-row list: one frame", "Memory of that list
// against a 100-row list". Every control has a resource budget and a test of its own, so a tree and a table are held
// to the same lines as a list, and a table also to the lines of its own order.
// Run alone: MULLION_BUDGETS=1 swift test --filter Budget

/// A collection of a kind over the rows, laid out and drawn on a surface in no window.
@MainActor private func shown(
    _ kind: String, _ rows: ListValue<Int>, sortedBy: Value<TableSort?>? = nil,
    reads: (@MainActor (Int) -> String)? = nil, moves: Bool = false
) throws -> (surface: Surface, rows: RowsNode) {
    let own = Data(#"{ "format": 1, "base": { "app.size.wide": 96, "app.size.tall": 72 } }"#.utf8)
    let tokens = try TokenSet.bundled().adding(appTokens: own)
    let look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
    let surface = Surface(look: look, size: ManyRows.size)
    let root = ManyRows.page(kind, rows, sortedBy: sortedBy, reads: reads, moves: moves).build()
    surface.adopt(root)
    surface.drawNow()
    func find(_ node: Node) -> RowsNode? { node as? RowsNode ?? node.children.lazy.compactMap(find).first }
    return (surface, try #require(find(root)))
}

private let frames = 120
/// The time of one frame at 120 a second, in milliseconds: a frame that takes longer is missed.
private let frame = 8.3
/// SPEC 15: "each piece of the look 2 ms on the main thread", for typing to jump.
private let piece = 2.0

extension Budgets {
    // The main thread, per frame, while playing or handling input: 4 ms median, 8.3 ms worst. A letter typed to jump
    // looks for the first row that starts with what was typed, for a time it sets itself, and goes on at the next
    // beat. The longest ways: a letter no row starts with, when every row is asked for its text, and a second letter
    // no row has after a first one that every row starts with.
    @Test(.enabled(if: Budget.on), arguments: ManyRows.kinds)
    @MainActor func typingToJumpInAHundredThousandRows(kind: String) throws {
        let numbers = ListValue(ManyRows.numbers())
        let (surface, rows) = try shown(kind, numbers, reads: { "row \($0)" })
        surface.focus(rows)
        func spent(_ work: () -> Void) -> Double {
            let started = Measure.threadNanoseconds()
            work()
            surface.drawNow()
            return Double(Measure.threadNanoseconds() - started) / 1e6
        }
        func press(_ letter: Character) -> Double { spent { #expect(surface.keyPressed(Key(letter))) } }
        // SPEC 15: "each piece of the look 2 ms on the main thread", every piece, in either build.
        let line = Budget.Line(name: "", limit: piece, unit: "ms", worst: piece)
        let what = "typed to jump in a \(kind) of 100,000 rows"
        try Budget.hold(
            [
                line.named("a letter \(what), no row starting with it: the press"),
                line.named("a letter \(what), no row starting with it: the longest beat that looks further"),
                line.named("a second letter \(what), every row starting with the first: the press or a beat after it"),
            ],
            conditions: "\(Budget.build), main-thread processor time from the key press or the beat to the last "
                + "layer drawn; 100,000 rows that read \"row\" and their number, made at every asking; x for the "
                + "first two lines; r, then x for the third, of which the x and every beat that looks further "
                + "after it are read, and the longest is taken; before the first press of each run a row is "
                + "put in and drawn, so that every row is asked for its text once a run"
        ) {
            var (none, further, second): ([Double], [Double], [Double]) = ([], [], [])
            for round in 0..<20 {
                numbers.insert(ManyRows.most + round, at: 0)
                surface.drawNow()
                none.append(press("x"))
                var beats: [Double] = []
                while let beat = rows.seeks { beats.append(spent { surface.beats.fireNow(beat) }) }
                #expect(beats.count > 1 && rows.sought == rows.count, "the rows were not looked through in beats")
                further.append(beats.max() ?? 0)
                rows.typed = ""
                _ = press("r")
                var after = [press("x")]
                while let beat = rows.seeks { after.append(spent { surface.beats.fireNow(beat) }) }
                second.append(after.max() ?? 0)
                rows.typed = ""
            }
            return [none, further, second]
        }
    }

    // An instant action (a key, a click, a tool change, a toggle) has 0.05 s from the event to the result committed
    // on screen, in wall time. The longest way of a letter typed to jump: the rows changed, so each is asked for its
    // text again, and the only row that starts with the letter is the last. The look goes on piece by piece, as in a
    // window that shows, and the time is read on the wall clock from the key to the frame that shows the row. Jumps
    // typed one after another make the pieces slower as the run goes on, as they do for a person who types jump after
    // jump, so a run is a series of jumps back to back, and its value is the slowest of them. A jump takes whole
    // pieces, each looked for and then a rest, so a run reads near one count of pieces or the next: three runs in a
    // row count when they agree within one piece and one rest; if not, all three are taken again; if still not, the
    // test fails.
    @Test(.enabled(if: Budget.on), arguments: ManyRows.kinds)
    @MainActor func typingToJumpIsOnTheScreenInAnInstant(kind: String) throws {
        let numbers = ListValue(ManyRows.numbers())
        let last = -1
        let jumps = 16
        let (surface, rows) = try shown(
            kind, numbers, reads: { $0 == last ? "zed" : "row \($0)" })
        surface.focus(rows)
        surface.beats.isShowing = true
        defer { surface.beats.isShowing = false }
        let step = rows.seekTime + RowsNode.seekRest
        // Counted over every run, so that each jump finds the one row it was given.
        var round = 0
        func run() throws -> Budget.Reading? {
            try Budget.hold(
                [
                    Budget.Line(
                        name: "a letter typed to jump in a \(kind) of 100,000 rows: from the key to the row on "
                            + "screen, the slowest of \(jumps) jumps back to back",
                        limit: 50, unit: "ms", worst: 50, guarded: 200)
                ],
                conditions: "\(Budget.build), wall time from the key press to the last layer drawn with the row "
                    + "selected; the only row that starts with the letter is the last of 100,000; before each jump "
                    + "a row is put in and drawn, so that every row is asked for its text; the pieces of the look "
                    + "come by the surface's own clock, on the main run loop; a surface of 400 by 600 points in no "
                    + "window; a run is \(jumps) jumps one after another with nothing between them, and its value "
                    + "is the slowest; the runs follow one another in one process; a jump's time comes in whole "
                    + "pieces of \(rows.seekTime) ms looked for and a rest of \(RowsNode.seekRest) ms each"
            ) {
                var slowest: [Double] = []
                for _ in 0..<Budget.fewestRuns {
                    var series: [Double] = []
                    for _ in 0..<jumps {
                        if round > 0 { numbers.remove(at: numbers.rows.count - 1) }
                        numbers.insert(ManyRows.most + round, at: 0)
                        numbers.append(last)
                        round += 1
                        rows.typed = ""
                        surface.drawNow()
                        let started = ContinuousClock.now
                        #expect(surface.keyPressed(Key("z")))
                        while rows.seeks != nil, ContinuousClock.now - started < .seconds(2) {
                            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.0005))
                        }
                        surface.drawNow()
                        let took = ContinuousClock.now - started
                        #expect(rows.lead == rows.count - 1, "the letter did not find the last row")
                        series.append(
                            Double(took.components.attoseconds) / 1e15 + Double(took.components.seconds) * 1e3)
                    }
                    slowest.append(series.max() ?? 0)
                }
                return [slowest]
            }?.first
        }
        for attempt in 1...2 {
            var readings: [Budget.Reading] = []
            for _ in 0..<3 {
                // A busy Mac: the number waits, as `hold` has said.
                guard let reading = try run() else { return }
                readings.append(reading)
            }
            let agreed = Budget.agree(readings, widenedBy: step)
            print("budget: \(kind): three runs in a row, try \(attempt): \(agreed ? "agree" : "do not agree")")
            if agreed { return }
        }
        Issue.record("three runs in a row did not agree twice within one piece and one rest (\(step) ms)")
    }

    // The line of a frame again, for the key that is pressed most in a collection: an arrow goes to the next row,
    // which is then the selected one, the app's value with it. Every press is held to the slowest a frame may be, and
    // the wall clock is read beside the processor's: with nothing to wait for, the two agree.
    @Test(.enabled(if: Budget.on), arguments: ManyRows.kinds)
    @MainActor func anArrowKeyInAHundredThousandRows(kind: String) throws {
        let (surface, rows) = try shown(kind, ListValue(ManyRows.numbers()))
        surface.focus(rows)
        let name = "an arrow key in a \(kind) of 100,000 rows"
        try Budget.hold(
            [
                // SPEC 15: "4 ms, the slowest press 8.3 ms", in either build: a debug build has no guard of its own.
                Budget.Line(name: name, limit: 4, unit: "ms", worst: frame),
                Budget.Line(name: "\(name): the slowest of \(frames) presses", limit: frame, unit: "ms", worst: frame),
                Budget.Line(name: "\(name), in wall time", limit: 4, unit: "ms"),
                // 4 ms median, 8.3 ms worst, in wall time too.
                Budget.Line(
                    name: "\(name), in wall time: the slowest of \(frames) presses", limit: frame, unit: "ms",
                    worst: frame),
            ],
            conditions: "\(Budget.build), main-thread processor time from the key press to the last layer drawn, "
                + "and for the third and fourth lines the wall clock's time over the same; down, from the row "
                + "before; a surface of 400 by 600 points in no window; \(frames) presses a run, of which the "
                + "median is read, and for the second and fourth lines the slowest"
        ) {
            var (middle, slowest, wall, wallSlowest): ([Double], [Double], [Double], [Double]) = ([], [], [], [])
            func median(_ values: [Double]) -> Double {
                let sorted = values.sorted()
                return (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            }
            for _ in 0..<Budget.fewestRuns {
                var (spent, passed): ([Double], [Double]) = ([], [])
                for _ in 0..<frames {
                    let (started, clock) = (Measure.threadNanoseconds(), ContinuousClock.now)
                    #expect(surface.keyPressed(.down))
                    surface.drawNow()
                    spent.append(Double(Measure.threadNanoseconds() - started) / 1e6)
                    passed.append(Double((ContinuousClock.now - clock).components.attoseconds) / 1e15)
                }
                middle.append(median(spent))
                slowest.append(spent.max() ?? 0)
                wall.append(median(passed))
                wallSlowest.append(passed.max() ?? 0)
            }
            #expect(rows.picked.rows.count == 1, "the arrow selected no row")
            return [middle, slowest, wall, wallSlowest]
        }
    }

    // The line of a frame once more, for a key that changes the rows: "move up" takes the selected row one place
    // back, in the app's list and in the collection, as one step of undo. It starts at the last row, where the list
    // before it is longest. In "tree of one row" every row stands inside one unfolded row, and in "tree in its last
    // row" the rows that move stand inside the last of 100,000 rows, as many of them as a run has presses.
    @Test(.enabled(if: Budget.on), arguments: ["list", "tree", "table", "tree of one row", "tree in its last row"])
    @MainActor func aRowMovedInAHundredThousandRows(kind: String) throws {
        let (surface, rows) = try shown(kind, ListValue(ManyRows.numbers()), moves: true)
        // The walks to the row a row is in, and to the end of the rows inside it, pass up to 100,000 rows:
        // code that is not optimised takes 28 ms for them (measured), so a debug build has a guard of its own.
        let guarded: Double? = kind == "tree of one row" ? 40 : nil
        surface.commands = CommandBook { [] }
        surface.history = History(.builtIn)
        surface.focus(rows)
        #expect(surface.keyPressed(.end))
        let name = "a row moved up in a \(kind) of 100,000 rows"
        try Budget.hold(
            [
                Budget.Line(name: name, limit: 4, unit: "ms", worst: frame, guarded: guarded),
                Budget.Line(
                    name: "\(name): the slowest of \(frames) presses", limit: frame, unit: "ms", worst: frame,
                    guarded: guarded),
            ],
            conditions: "\(Budget.build), main-thread processor time from the key press to the last layer drawn; "
                + "option, command and up with the last row selected at the start, each press one step of the "
                + "window's undo; a surface of 400 by 600 points in no window; \(frames) presses a run, of which "
                + "the median is read, and for the second line the slowest"
        ) {
            var (middle, slowest): ([Double], [Double]) = ([], [])
            for _ in 0..<Budget.fewestRuns {
                var spent: [Double] = []
                for _ in 0..<frames {
                    let started = Measure.threadNanoseconds()
                    #expect(surface.keyPressed(Key.up.holding([.option, .command])))
                    surface.drawNow()
                    spent.append(Double(Measure.threadNanoseconds() - started) / 1e6)
                }
                spent.sort()
                middle.append((spent[frames / 2 - 1] + spent[frames / 2]) / 2)
                slowest.append(spent[frames - 1])
                // The few rows inside the last row are soon at their top: the last of them is taken again.
                if kind == "tree in its last row" { #expect(surface.keyPressed(.end)) }
            }
            #expect(rows.picked.rows.count == 1, "the moved row is no longer the selected one")
            return [middle, slowest]
        }
    }

    // "Scrolling a 100,000-row list: one frame: 2 ms, and no frame missed."
    @Test(.enabled(if: Budget.on), arguments: ManyRows.kinds + ["list in columns"])
    @MainActor func scrollingAHundredThousandRows(kind: String) throws {
        let (surface, rows) = try shown(kind, ListValue(ManyRows.numbers()))
        #expect(rows.lanes == (kind == "list in columns" ? 4 : 1))
        let step = CGSize(width: 0, height: -3 * rows.pitch)
        try Budget.hold(
            [
                Budget.Line(name: "scrolling a \(kind) of 100,000 rows: one frame", limit: 2, unit: "ms"),
                // "No frame missed": the slowest frame of every run, not only their median.
                Budget.Line(
                    name: "scrolling a \(kind) of 100,000 rows: the slowest of \(frames) frames", limit: frame,
                    unit: "ms", worst: frame),
            ],
            conditions: "\(Budget.build), main-thread processor time from the scroll to the last layer drawn; "
                + "\(frames) frames a run, each three rows further, the first line their median; a surface of 400 "
                + "by 600 points in no window; scrolled back to the start before each run"
        ) {
            var (middle, slowest): ([Double], [Double]) = ([], [])
            for _ in 0..<Budget.fewestRuns {
                _ = rows.scroll(by: CGSize(width: 0, height: Double(ManyRows.most) * rows.pitch))
                surface.drawNow()
                var (spent, moved): ([Double], Int) = ([], 0)
                for _ in 0..<frames {
                    let (drawn, started) = (surface.counts.draws, Measure.threadNanoseconds())
                    let scrolled = rows.scroll(by: step)
                    surface.drawNow()
                    spent.append(Double(Measure.threadNanoseconds() - started) / 1e6)
                    if scrolled && surface.counts.draws > drawn { moved += 1 }
                }
                #expect(moved == frames, "a scroll moved nothing, or drew nothing")
                spent.sort()
                middle.append((spent[frames / 2 - 1] + spent[frames / 2]) / 2)
                slowest.append(spent[frames - 1])
            }
            return [middle, slowest]
        }
    }

    // CONTROLS, "List", cost: "one row inserted in the middle". SPEC 6: "A list part with 100,000 rows that
    // gets one new row draws one row." A tree puts the row into the rows that show, and a table in the list's
    // own order passes the change on, as a list does. A sorted table sorts its rows again when the list
    // changes: that is the line of the sort below.
    @Test(.enabled(if: Budget.on), arguments: ManyRows.kinds.filter { $0 != "sorted table" })
    @MainActor func oneRowInsertedInTheMiddle(kind: String) throws {
        let list = ListValue(ManyRows.numbers())
        let (surface, rows) = try shown(kind, list)
        #expect(rows.scroll(by: CGSize(width: 0, height: -Double(ManyRows.most / 2) * rows.pitch)))
        surface.drawNow()
        try Budget.hold(
            "one row inserted in the middle of a \(kind) of 100,000 rows, in view", limit: 2, unit: "ms",
            conditions: "\(Budget.build), main-thread processor time from the list's change to the last layer drawn; "
                + "the row is put three rows under the first one in view"
        ) {
            (0..<20).map { round in
                let place = Int(rows.offset / rows.pitch) + 3
                let (drawn, started) = (surface.counts.draws, Measure.threadNanoseconds())
                list.insert(ManyRows.most + round, at: place)
                surface.drawNow()
                let spent = Double(Measure.threadNanoseconds() - started) / 1e6
                #expect(surface.counts.draws > drawn, "the new row was not drawn")
                return spent
            }
        }
    }

    // A table keeps an order of its own beside the list: what a click on a heading costs with 100,000 rows. The app's
    // comparison is asked about 1.7 million times, and a debug build spends most of the time on the way to it: a
    // small program of the same shape took 126 ms as a debug build and 9.9 ms as a release build. The table's own
    // merge asks the app once for each pair, and the line is the 0.05 s of a click, held in an optimised build.
    @Test(.enabled(if: Budget.on)) @MainActor func sortingAHundredThousandRows() throws {
        let sortedBy = Value<TableSort?>(nil)
        let (surface, _) = try shown("table", ListValue(ManyRows.numbers()), sortedBy: sortedBy)
        try Budget.hold(
            "a table of 100,000 rows sorted by another order", limit: 50, unit: "ms", guarded: 200,
            conditions: "\(Budget.build), main-thread processor time from the change of the order to the last layer "
                + "drawn; whole numbers in no order, compared by the app's own closure; ascending and descending "
                + "by turns"
        ) {
            (0..<Budget.fewestRuns).map { round in
                let (drawn, started) = (surface.counts.draws, Measure.threadNanoseconds())
                sortedBy.value = TableSort(ManyRows.sorted, ascending: round % 2 == 0)
                surface.drawNow()
                let spent = Double(Measure.threadNanoseconds() - started) / 1e6
                #expect(surface.counts.draws > drawn, "the sorted rows were not drawn")
                return spent
            }
        }
    }

    // "Memory of that list against a 100-row list: the same, within 1 MB." The process holds the 100,000 numbers
    // whichever count it shows: they are the app's, and are in both. A tree keeps the rows that show in a list
    // of its own, the thing and 2 bytes a row, and a sorted table two numbers a row: each has the line of what
    // it keeps.
    @Test(
        .enabled(if: Budget.on),
        arguments: zip(ManyRows.kinds, [1.0, 2, 1, 2]))
    @MainActor func memoryAgainstAHundredRows(kind: String, limit: Double) throws {
        try Budget.hold(
            "memory of a \(kind) of 100,000 rows above the same of 100 rows", limit: limit, unit: "MB",
            conditions: "\(Budget.build); the footprint of a process that shows the collection on a surface of 400 "
                + "by 600 points in no window, a process of its own for every reading, each of them holding the "
                + "same 100,000 numbers"
        ) {
            try (0..<Budget.fewestRuns).map { _ in
                let many = try FreshProcess.show(["rows", kind, "\(ManyRows.most)"])
                let few = try FreshProcess.show(["rows", kind, "100"])
                guard let large = many["footprint"], let small = few["footprint"], large > 0, small > 0,
                    (many["draws"] ?? 0) > 0, (few["draws"] ?? 0) > 0
                else { throw FreshProcess.Problem(description: "thousand rows \(kind) gave no reading") }
                #expect(many["tiles"] == few["tiles"], "not measured: the two surfaces hold other pixels")
                return (large - small) / FreshProcess.kilobyte / FreshProcess.kilobyte
            }
        }
    }

    // SPEC 10: "Text that does not fit is cut". The names of real rows are longer than the numbers above, and where to
    // cut them is searched for: for the rows that come into view at a scroll, and for all in view as the window's
    // edge is dragged, which is input: 4 ms median, 8.3 ms worst.
    @Test(.enabled(if: Budget.on)) @MainActor func rowsWhoseNamesAreCut() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: ManyRows.size)
        let end = String(repeating: "of the long talk ", count: 6)
        let root = Column {
            List(ListValue(ManyRows.numbers()), selected: Value<Int?>(nil), named: "Names") { number in
                Text(String("clip \(number) \(end)".prefix(100)))
            }
        }.build()
        surface.adopt(root)
        surface.drawNow()
        func find<T: Node>(_ node: Node, _ kind: T.Type) -> T? {
            node as? T ?? node.children.lazy.compactMap { find($0, kind) }.first
        }
        let rows = try #require(find(root, RowsNode.self))
        #expect(find(root, TextNode.self)?.rows.first?.hasSuffix("…") == true)
        func spent(_ work: () -> Void) -> Double {
            let (drawn, started) = (surface.counts.draws, Measure.threadNanoseconds())
            work()
            surface.drawNow()
            #expect(surface.counts.draws > drawn, "nothing was drawn")
            return Double(Measure.threadNanoseconds() - started) / 1e6
        }
        try Budget.hold(
            [
                Budget.Line(
                    name: "scrolling a list of 100,000 names of 100 letters, each cut: one frame", limit: 2, unit: "ms",
                    guarded: frame),
                Budget.Line(
                    name: "scrolling a list of 100,000 names of 100 letters, each cut: the slowest of \(frames) frames",
                    limit: frame, unit: "ms", worst: frame, guarded: 2 * frame),
                Budget.Line(
                    name: "that list at another width: one frame, each name in view cut anew", limit: 4, unit: "ms",
                    worst: frame, guarded: 2 * frame),
            ],
            conditions: "\(Budget.build), main-thread processor time from the scroll or the new width to the last "
                + "layer drawn; \(frames) frames a run, each three rows further, or one point wider or narrower than "
                + "the last; a surface of 400 by 600 points in no window"
        ) {
            var (middle, slowest, widths): ([Double], [Double], [Double]) = ([], [], [])
            for _ in 0..<Budget.fewestRuns {
                _ = rows.scroll(by: CGSize(width: 0, height: Double(ManyRows.most) * rows.pitch))
                surface.drawNow()
                let scrolls = (0..<frames).map { _ in
                    spent { _ = rows.scroll(by: CGSize(width: 0, height: -3 * rows.pitch)) }
                }.sorted()
                middle.append(scrolls[frames / 2])
                slowest.append(scrolls[frames - 1])
                let sized = (1...frames).map { step in
                    let wide = ManyRows.size.width - Double(step <= frames / 2 ? step : frames - step)
                    return spent { surface.setFrameSize(CGSize(width: wide, height: ManyRows.size.height)) }
                }.sorted()
                widths.append(sized[frames / 2])
            }
            return [middle, slowest, widths]
        }
    }
}
