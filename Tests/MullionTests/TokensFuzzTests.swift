import Foundation
import Testing

@testable import Mullion
@testable import thousand

// SPEC sections 16 and 22.9: a file reader is fed broken input and must not crash, hang or over-read.
// The toolchain has no built-in fuzzer, so this is our own loop: seeded, so a failure can be run again.

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {  // SplitMix64
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func mutate(_ bytes: [UInt8], _ random: inout SeededRandom) -> [UInt8] {
    var out = bytes
    let interesting: [[UInt8]] = [
        Array("{".utf8), Array("}".utf8), Array("[".utf8), Array("]".utf8), Array("\"".utf8), Array("\\".utf8),
        Array(",".utf8), Array(":".utf8), Array("\\u".utf8), Array("\\ud800".utf8), Array("1e999".utf8),
        Array("-".utf8), Array("null".utf8), Array("rgba(".utf8), Array("#".utf8), [0], [0xFF], [0xC0, 0x80],
        Array("99999999999999999999999".utf8), Array(repeating: UInt8(ascii: "["), count: 64),
    ]
    for _ in 0..<Int.random(in: 1...4, using: &random) {
        guard !out.isEmpty else { break }
        let at = Int.random(in: 0..<out.count, using: &random)
        switch Int.random(in: 0..<6, using: &random) {
        case 0: out[at] = UInt8.random(in: 0...255, using: &random)
        case 1: out.remove(at: at)
        case 2: out.insert(contentsOf: interesting.randomElement(using: &random) ?? [], at: at)
        case 3: out.removeSubrange(at..<min(out.count, at + Int.random(in: 1...40, using: &random)))
        case 4: out.insert(contentsOf: out[at..<min(out.count, at + Int.random(in: 1...40, using: &random))], at: at)
        default: out.swapAt(at, Int.random(in: 0..<out.count, using: &random))
        }
    }
    return out
}

/// That Mullion "never crashes, hangs or reads past the end of a file" (SPEC 16) is held, for the hang, by the
/// processor time the test's own thread spends from the test's first line to its last: the readers work on the
/// thread that calls them. A test's time limit is counted from when
/// the test was told to start, with its wait for a free thread among all the tests of a run, so the limit on
/// each of these tests is long and stops nothing: it names a test that has not come back after ten minutes.
/// Under the address checker the thread's processor time also holds its turns at the lock of that checker's
/// allocator. A reading far over the time alone has two places to look: what the reader allocates, and what the
/// tests beside it allocate.
struct OwnTime {
    private let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    private let wall = SuspendingClock.now

    /// Holds the thread's processor time since the test's first line to the bound, and prints it, with the
    /// time by the clock, for the report of a run.
    /// - Parameter waits: true for a test of a reader that could wait, as for a pipe: processor time does not
    ///   see a wait, so the time by the clock is held to the bound as well.
    func isUnder(
        _ bound: Duration, waits: Bool = false, _ test: String = #function,
        _ place: SourceLocation = #_sourceLocation
    ) {
        let took = Duration.nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
        let passed = SuspendingClock.now - wall
        print("own time of \(test): \(took) of \(bound) on its thread, \(passed) by the clock")
        #expect(took < bound, "the work itself took \(took) of processor time", sourceLocation: place)
        if waits { #expect(passed < bound, "the test took \(passed) by the clock", sourceLocation: place) }
    }
}

/// The limit that names a test which has not come back. See `OwnTime`.
let notBack = TimeLimitTrait.Duration.minutes(10)

@Suite struct TokensFuzz {
    /// Reads the bytes as each kind of file. The reader must come back, with a set or with a problem.
    private func read(_ bytes: [UInt8], over base: TokenSet) -> Int {
        let data = Data(bytes)
        var loaded = 0
        if (try? TokenSet(tokens: data)) != nil { loaded += 1 }
        if (try? base.adding(appTokens: data)) != nil { loaded += 1 }
        if (try? base.adding(theme: data)) != nil { loaded += 1 }
        return loaded
    }

    // The check of a test's own time, checked: a bound of nothing is always passed, and that is an issue.
    @Test func aBoundOfNothingIsPassedAndThatIsAnIssue() {
        withKnownIssue { OwnTime().isUnder(.zero) }
    }

    @Test(.timeLimit(notBack)) func brokenFilesNeverCrashOrHang() throws {
        let time = OwnTime()
        let base = try TokenSet.bundled()
        let url = try #require(TokenSet.bundledURL)
        let seeds: [[UInt8]] = [
            Array(try Data(contentsOf: url)),
            Array(sampleSet()),
            Array(
                "{ \"format\": 1, \"name\": \"dusk\", \"parent\": \"dark\", \"scheme\": \"dark\", \"color.accent\": \"#ffcc00\", \"base\": { \"radius\": 2 } }"
                    .utf8),
            Array(
                "{ \"format\": 1, \"name\": \"app\", \"base\": { \"app.guide\": 3 }, \"themes\": { \"dark\": { \"app.c\": \"#112233\" } } }"
                    .utf8),
        ]
        var random = SeededRandom(state: 0x4D75_6C6C_696F_6E)
        var loaded = 0
        for round in 0..<6000 {
            loaded += read(mutate(seeds[round % seeds.count], &random), over: base)
        }
        // Most changes break a file; some must still load, or the loop is not reaching the reader's later stages.
        #expect(loaded > 0)
        time.isUnder(.seconds(120))
    }

    @Test(.timeLimit(notBack)) func everyCutOfAValidFileIsHandled() throws {
        let time = OwnTime()
        let base = try TokenSet.bundled()
        let bytes = Array(sampleSet())
        for end in 0..<bytes.count { _ = read(Array(bytes[..<end]), over: base) }
        time.isUnder(.seconds(60))
    }

    @Test(.timeLimit(notBack)) func deepAndLongInputsAreRefusedQuickly() throws {
        let time = OwnTime()
        let base = try TokenSet.bundled()
        #expect(read(Array(repeating: UInt8(ascii: "["), count: 200_000), over: base) == 0)
        #expect(read(Array(repeating: UInt8(ascii: "{"), count: 200_000), over: base) == 0)
        #expect(
            read(Array(("{\"format\":1,\"name\":\"" + String(repeating: "a", count: 300_000) + "\"}").utf8), over: base)
                == 0)
        #expect(read(Array(("{\"format\":" + String(repeating: "9", count: 100_000) + "}").utf8), over: base) == 0)
        time.isUnder(.seconds(60))
    }

    // SPEC 16, never a hang: a file just under the size limit, full of names, is read within two seconds by
    // each of the three readers, on the bundled set of four themes. The processor time of this thread is
    // counted; the readers run on the calling thread, and one that moved its work to another thread would
    // need another clock here. Under the address or the thread checker the files are still read, for the
    // checker's sake, and the two seconds are not held: there the checker's own work is most of the time, and
    // other tests count through the lock of its allocator. The 60 s of `OwnTime` are held in every run. The
    // plain run holds the two seconds.
    @Test(.timeLimit(notBack)) func aFileAtTheSizeLimitFullOfNamesIsReadQuickly() throws {
        let time = OwnTime()
        let set = try TokenSet.bundled()
        func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
        /// As many `"<prefix>.<n>": <value>` members as fit into `bytes`.
        func members(_ prefix: String, _ value: String, bytes: Int) -> String {
            var (text, index) = ("", 0)
            while text.utf8.count < bytes {
                text += "\(index == 0 ? "" : ",")\"\(prefix).\(index)\":\(value)"
                index += 1
            }
            return text
        }
        let limit = TokenSet.largestFile - 4096

        // A full set with unknown names: each is noted and skipped.
        let full = sampleSet(base: members("x", "1", bytes: limit - 4096))
        #expect(full.count > limit - 8192 && full.count <= TokenSet.largestFile)
        var start = now()
        #expect(try TokenSet(tokens: full).notes.count == TokenSet.mostNotes)
        var took = now() - start
        #expect(underAChecker || took < 2, "a full set of \(full.count) bytes took \(took) s")

        // An app's file with as many colours in each theme as fit.
        let each = members("app.c", "\"#112233\"", bytes: limit / set.themeNames.count)
        let app = Data(
            ("{\"format\":1,\"themes\":{" + set.themeNames.map { "\"\($0)\":{\(each)}" }.joined(separator: ",") + "}}")
                .utf8)
        #expect(app.count > limit - 8192 && app.count <= TokenSet.largestFile)
        start = now()
        let withApp = try set.adding(appTokens: app)
        took = now() - start
        #expect(withApp.theme("light")?.color(named: "app.c.0") != nil)
        #expect(underAChecker || took < 2, "an app file of \(app.count) bytes took \(took) s")

        // A theme file that changes every one of those names, and names as many unknown ones again.
        let theme = Data(
            ("{\"format\":1,\"name\":\"big\",\"parent\":\"dark\"," + members("app.c", "\"#445566\"", bytes: limit / 2)
                + "," + members("y", "2", bytes: limit / 2 - 4096) + "}").utf8)
        #expect(theme.count <= TokenSet.largestFile)
        start = now()
        #expect(try withApp.adding(theme: theme).theme("big") != nil)
        took = now() - start
        #expect(underAChecker || took < 2, "a theme file of \(theme.count) bytes took \(took) s")
        time.isUnder(.seconds(60))
    }
}

// SPEC section 16: a theme file is hostile input, and one that is read must not end the app or stop it later, when
// its numbers are worked with. A size may be next to nothing or `TokenNames.largestNumber`, a space may be nothing.
@Suite struct ThemesOfAnySize {
    /// The names of numbers in a theme, in the groups that are worked with together. "text.steps" is a list of four.
    nonisolated private static let groups: [[String]] = {
        let lengths = TokenNames.base.filter { $0.kind == .length || $0.kind == .size }.map(\.name)
        let text = TokenNames.textSizes
        return [
            text, ["text.lineheight"], text + ["text.lineheight"], lengths.filter { $0.hasPrefix("space.") },
            lengths.filter { $0.hasPrefix(TokenNames.sizePrefix) }, lengths, lengths + ["text.steps"],
        ]
    }()

    nonisolated private static func file(_ names: [String], _ number: String) -> Data {
        let members = names.map { "\"\($0)\": " + ($0 == "text.steps" ? "[1, 1, 1, \(number)]" : number) }
        return Data(
            #"{ "format": 1, "name": "flat", "parent": "dark", "base": { \#(members.joined(separator: ", ")) } }"#
                .utf8)
    }

    // In a process of its own: a number no `Int` holds ends the process it is met in. Under the thread checker even an
    // empty process of its own ends by a signal (Swift 6.4), so under a checker the work is done in this one.
    @Test(.timeLimit(notBack), arguments: ["1e-300", "1e-17", "100000"])
    func everyKindOfPartIsDrawnAndWorkedInOne(number: String) async throws {
        guard !underAChecker else { return try await Self.workInEach(number) }
        await #expect(processExitsWith: .success) { [number] in try await Self.workInEach(number) }
    }

    nonisolated private static func workInEach(_ number: String) async throws {
        // A part of the app's own that makes a size of the theme's is told of one no window shows, and goes on.
        let goOn: @Sendable (String) -> Void = { _ in }
        try await Mistake.$heard.withValue(goOn) {
            for names in groups { try await work(in: file(names, number)) }
        }
    }

    @Test(arguments: ["1e17", "1e300"]) func aNumberPastTheLargestIsNotRead(number: String) throws {
        let base = try TokenSet.bundled()
        for names in Self.groups {
            #expect(throws: TokenProblem.self) { try base.adding(theme: Self.file(names, number)) }
        }
    }

    /// Shows every kind of control, a wrapped and a cut text, a list and a table, each alone in a small window, rests
    /// the pointer on it for its tooltip, walks through it by keys, and opens command search over it.
    @MainActor private static func work(in file: Data) throws {
        let look = try #require(
            Look(tokens: try TokenSet.bundled().adding(theme: file), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("flat"))
        look.setTextStep(3)
        let long = String(repeating: "seven words stand here in a row ", count: 40)
        let rows = ListValue(Array(0..<ManyRows.most))
        var pages = Thousand.kinds.map { kind in Column { Thousand.control(kind, 1).hint(long) } }
        pages += ManyRows.kinds.map { ManyRows.page($0, rows) }
        pages.append(Column { Text(long, lines: .wrap) })
        pages.append(Column { Text(long) })
        for page in pages {
            let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
            surface.commands = CommandBook { Thousand.commands }
            surface.adopt(page.padding(.space6).build())
            surface.drawNow()
            var leaf = try #require(surface.root)
            while let first = leaf.children.first { leaf = first }
            let middle = CGPoint(x: leaf.frame.midX, y: leaf.frame.midY)
            for place in [middle, CGPoint(x: 1, y: 1), CGPoint(x: 200, y: 150)] {
                surface.pointerMoved(to: place)
                surface.beats.fireAll()
                surface.drawNow()
            }
            for key: Key in [.tab, .down, .pageDown, .end, .tab] {
                surface.keyPressed(key)
                surface.drawNow()
            }
            surface.openSearch()
            surface.drawNow()
            surface.pointerMoved(to: CGPoint(x: 200, y: 150))
            surface.beats.fireAll()
            surface.drawNow()
            #expect(surface.picture() != nil)
        }
    }
}
