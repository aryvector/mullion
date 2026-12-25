import Foundation
import Testing

@testable import Mullion

// SPEC section 9: the tokens file, the themes, and the checks both are held to.

private let colourNames = [
    "color.bg", "color.card", "color.raised", "color.track", "color.ink", "color.muted", "color.off", "color.line",
    "color.edge", "color.accent", "color.solid", "color.on-solid", "color.tint", "color.focus", "color.warn",
    "color.bad",
]

// [foreground, background, floor], as SPEC 9 words it ("on each surface").
private let pairs: [(String, String, Double)] = [
    ("color.ink", "color.bg", 4.5), ("color.ink", "color.card", 4.5), ("color.ink", "color.raised", 4.5),
    ("color.muted", "color.bg", 4.5), ("color.muted", "color.card", 4.5), ("color.muted", "color.raised", 4.5),
    ("color.accent", "color.bg", 4.5), ("color.accent", "color.card", 4.5), ("color.accent", "color.raised", 4.5),
    ("color.on-solid", "color.solid", 4.5),
    ("color.warn", "color.bg", 4.5), ("color.warn", "color.card", 4.5), ("color.warn", "color.raised", 4.5),
    ("color.bad", "color.bg", 4.5), ("color.bad", "color.card", 4.5), ("color.bad", "color.raised", 4.5),
    ("color.edge", "color.bg", 3), ("color.edge", "color.card", 3), ("color.edge", "color.raised", 3),
    ("color.focus", "color.bg", 3), ("color.focus", "color.card", 3), ("color.focus", "color.raised", 3),
]

/// A small full set, for tests that change one thing.
func sampleSet(base: String = "", dark: String = "", extra: String = "", format: Int = 1) -> Data {
    let text = """
        {
          "format": \(format),
          "name": "sample",
          "base": {
            "font.mono": "JetBrains Mono", "font.prose": "Georgia",
            "text.small": 10.5, "text.body": 11, "text.title": 12, "text.prose": 14, "text.large": 16,
            "text.lineheight": 1.4, "text.steps": [0.9, 1, 1.15, 1.3], "text.case": "lower", "text.heading.prefix": "//",
            "space.0": 0, "space.1": 2, "space.2": 4, "space.3": 6, "space.4": 8, "space.5": 10, "space.6": 12,
            "space.7": 16, "space.8": 24, "space.9": 32,
            "size.bar": 30, "size.head": 28, "size.status": 24, "size.row": 24, "size.control": 22, "size.main": 28,
            "size.tick": 12, "size.icon": 14, "size.target": 24,
            "line.thin": 1, "line.focus": 2, "line.icon": 1.25, "radius": 0, "window.frame": "system",
            "motion.fast": 80, "motion.base": 140, "motion.slow": 220, "motion.blink": 1000,
            "motion.ease": "cubic-bezier(0.2, 0, 0, 1)"\(base.isEmpty ? "" : ",\n    " + base)
          },
          "themes": {
            "dark": {
              "scheme": "dark",
              "color.bg": "#0e0e0e", "color.card": "#151515", "color.raised": "#151515", "color.track": "#1e1e1e",
              "color.ink": "#e8e6df", "color.muted": "#8a8a8a", "color.off": "#5a5a5a", "color.line": "#2a2a2a",
              "color.edge": "#6b6b6b", "color.accent": "#c6ff00", "color.solid": "#c6ff00", "color.on-solid": "#0e0e0e",
              "color.tint": "rgba(198, 255, 0, 0.08)", "color.focus": "#c6ff00", "color.warn": "#ffb84d",
              "color.bad": "#ff7a6b"\(dark.isEmpty ? "" : ",\n      " + dark)
            }
          }\(extra.isEmpty ? "" : ",\n  " + extra)
        }
        """
    return Data(text.utf8)
}

private func problem(_ body: () throws -> Void) -> TokenProblem? {
    do { try body() } catch { return error as? TokenProblem }
    return nil
}

@Suite struct BundledTokens {
    let set: TokenSet

    init() throws { set = try TokenSet.bundled() }

    @Test func fourThemesShip() {
        #expect(set.themeNames == ["dark", "light", "dark-contrast", "light-contrast"])
        #expect(set.notes.isEmpty)
    }

    @Test func everyThemeHasEveryName() throws {
        for name in set.themeNames {
            let theme = try #require(set.theme(name))
            for colour in colourNames { #expect(theme.color(named: colour) != nil, "\(name) lacks \(colour)") }
        }
    }

    @Test func schemesAreRead() throws {
        #expect(try #require(set.theme("dark")).scheme == .dark)
        #expect(try #require(set.theme("light-contrast")).scheme == .light)
    }

    // Each built-in theme passes the contrast floors of SPEC section 9.
    @Test func everyThemeMeetsTheContrastFloors() throws {
        for name in set.themeNames {
            let theme = try #require(set.theme(name))
            for (fg, bg, floor) in pairs {
                let ratio = try #require(theme.color(named: fg)).contrast(with: try #require(theme.color(named: bg)))
                #expect(ratio >= floor, "\(name): \(fg) on \(bg) is \(ratio), needs \(floor)")
            }
            // a selected row without focus: accent text on the tint, laid over each surface
            let tint = try #require(theme.color(named: "color.tint"))
            for bg in ["color.bg", "color.card"] {
                let over = tint.over(try #require(theme.color(named: bg)))
                let ratio = try #require(theme.color(named: "color.accent")).contrast(with: over)
                #expect(ratio >= 4.5, "\(name): accent on tint over \(bg) is \(ratio)")
            }
            #expect(set.contrastFailures(in: name).isEmpty)
        }
    }

    @Test func baseValuesAreServedByToken() throws {
        let dark = try #require(set.theme("dark"))
        #expect(dark[.space4] == 8)
        #expect(dark[.sizeBar] == 30)
        #expect(dark[.textBody] == 11)
        #expect(dark[.motionFast] == 80)
        #expect(dark[.fontMono] == "JetBrains Mono")
        #expect(dark[.bg] == Color(red: 14 / 255, green: 14 / 255, blue: 14 / 255, alpha: 1))
        #expect(dark.textCase == .lower)
        #expect(dark.windowFrame == .system)
        #expect(dark.textSteps == [0.9, 1, 1.15, 1.3])
        #expect(dark.ease == Ease(x1: 0.2, y1: 0, x2: 0, y2: 1))
    }
}

@Suite struct TokenFiles {
    @Test func aNewerFormatIsRefusedWithAClearMessage() {
        let found = problem { _ = try TokenSet(tokens: sampleSet(format: 2)) }
        #expect(found?.message.contains("format 2") == true)
        #expect(found?.message.contains("newer") == true)
    }

    @Test func anUnknownNameIsReportedAndSkipped() throws {
        let set = try TokenSet(tokens: sampleSet(base: "\"size.wobble\": 3"))
        #expect(set.notes.count == 1)
        #expect(set.notes.first?.message.contains("size.wobble") == true)
        #expect(set.theme("dark") != nil)
    }

    @Test func aWrongValueIsABrokenFileAndNamesItsLine() {
        let data = sampleSet(dark: "\"color.extra\": 1").replacingFirst(
            "\"color.bg\": \"#0e0e0e\"", with: "\"color.bg\": \"#0e0e\"")
        let found = problem { _ = try TokenSet(tokens: data) }
        let text = String(decoding: data, as: UTF8.self)
        let line = text.components(separatedBy: "\n").firstIndex { $0.contains("\"color.bg\"") }.map { $0 + 1 }
        #expect(found?.line == line)
        #expect(found?.message.contains("color.bg") == true)
    }

    @Test func aMissingNameIsABrokenFile() {
        let data = sampleSet().replacingFirst("\"color.card\": \"#151515\", ", with: "")
        let found = problem { _ = try TokenSet(tokens: data) }
        #expect(found?.message.contains("color.card") == true)
    }

    @Test func textThatIsNotJSONNamesTheLine() {
        let found = problem { _ = try TokenSet(tokens: Data("{\n  \"format\": 1,\n  \"base\": {,}\n}".utf8)) }
        #expect(found?.line == 3)
    }

    @Test(arguments: [
        ("#0e0e0e", Color(red: 14 / 255, green: 14 / 255, blue: 14 / 255, alpha: 1)),
        ("#C6FF0080", Color(red: 198 / 255, green: 1, blue: 0, alpha: 128 / 255)),
        ("rgba(198, 255, 0, 0.08)", Color(red: 198 / 255, green: 1, blue: 0, alpha: 0.08)),
        ("rgba(0,0,0,1)", Color(red: 0, green: 0, blue: 0, alpha: 1)),
    ])
    func colourFormsAreRead(text: String, expected: Color) {
        #expect(Color(token: text) == expected)
    }

    @Test(arguments: [
        "", "#", "#12345", "#1234567", "#gggggg", "rgb(1,2,3)", "rgba(256, 0, 0, 1)", "rgba(1, 2, 3, 1.5)",
        "rgba(1, 2, 3)", "rgba(1, 2, 3, 4, 5)", "red", "rgba(-1, 0, 0, 1)", "rgba(1e400, 0, 0, 1)", "#0e0e0e ",
        // a part that is no number makes the whole text wrong; it is not left out and the rest counted
        "rgba(1, 2, 3, x, 0.5)", "rgba(1-2, 10, 20, 30, 1)", "rgba(1, 2, 3, , 1)", "rgba(1, 2, 3, 1,)",
        "rgba(,1, 2, 3, 1)",
    ])
    func otherColourFormsAreRefused(text: String) {
        #expect(Color(token: text) == nil)
    }

    @Test(arguments: [
        "\"motion.ease\": \"ease-in\"", "\"text.case\": \"upper\"", "\"window.frame\": \"round\"",
        "\"text.steps\": [1, 2, 3]", "\"text.steps\": [1, 2, 3, \"4\"]", "\"space.4\": \"8\"", "\"space.4\": -1",
        "\"font.mono\": 3", "\"text.body\": 0", "\"motion.ease\": \"cubic-bezier(0.2, 0, 0)\"",
        // SPEC 9, "a number at most 100,000": a length, a size and a text size of Mullion's own.
        "\"space.4\": 100001", "\"size.row\": 100001", "\"text.body\": 100001",
        "\"motion.ease\": \"cubic-bezier(0,,0,1,1)\"", "\"motion.ease\": \"cubic-bezier(0, a, 0, 1, 1)\"",
    ])
    func wrongWordsAndShapesAreRefused(change: String) throws {
        let name = String(change.split(separator: ":")[0]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        let right = String(decoding: sampleSet(), as: UTF8.self)
        // put the wrong value in place of the right one: a string, a list or a number
        let value = "\"" + NSRegularExpression.escapedPattern(for: name) + "\": (\"[^\"]*\"|\\[[^\\]]*\\]|[^,\\n]+)"
        // Swift's own pattern search: Foundation's replace with a pattern leaks a character set now and then when
        // several threads use it at once, and the leak test of this process then fails.
        let wrong = right.replacing(try Regex(value), with: change)
        #expect(wrong != right)
        let found = problem { _ = try TokenSet(tokens: Data(wrong.utf8)) }
        #expect(found != nil, "\(change) was accepted")
        #expect(found?.message.contains(name) == true, "\(found?.message ?? "") does not name \(name)")
    }

    @Test func aFileOverTheSizeLimitIsRefused() {
        let found = problem { _ = try TokenSet(tokens: Data(repeating: 0x20, count: TokenSet.largestFile + 1)) }
        #expect(found?.message.contains("large") == true)
    }

    // SPEC 16: a file is refused by its size before it is read whole.
    @Test func aFileOnDiskIsReadUpToTheLimitAndNoFurther() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let large = folder.appendingPathComponent("large.json")
        try Data(repeating: 0x20, count: TokenSet.largestFile + 1).write(to: large)
        #expect(problem { _ = try TokenSet.contents(of: large) }?.message.contains("large") == true)
        #expect(problem { _ = try TokenSet.contents(of: folder.appendingPathComponent("none.json")) } != nil)
        #expect(problem { _ = try TokenSet.contents(of: folder) } != nil)

        let set = try TokenSet.bundled()
        let app = folder.appendingPathComponent("app.json")
        try Data("{ \"format\": 1, \"base\": { \"app.guide\": 3 } }".utf8).write(to: app)
        #expect(try set.adding(appTokensAt: app).theme("dark")?.number(named: "app.guide") == 3)
        let theme = folder.appendingPathComponent("dusk.json")
        try Data("{ \"format\": 1, \"name\": \"dusk\", \"parent\": \"dark\" }".utf8).write(to: theme)
        #expect(try set.adding(themeAt: theme).themeNames.last == "dusk")
        #expect(problem { _ = try set.adding(themeAt: large) }?.message.contains("large") == true)
    }

    // SPEC 16, never a hang: what is no plain file is refused before it is read. Reading a pipe that nobody
    // writes to would wait for ever; so would opening it.
    @Test(.timeLimit(notBack)) func aPipeInPlaceOfAFileIsRefusedAtOnce() throws {
        let time = OwnTime()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pipe = folder.appendingPathComponent("theme.json")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        let set = try TokenSet.bundled()
        #expect(problem { _ = try set.adding(themeAt: pipe) }?.message == Words.notAFile)
        #expect(problem { _ = try set.adding(appTokensAt: pipe) }?.message == Words.notAFile)
        #expect(problem { _ = try set.adding(themeAt: URL(fileURLWithPath: "/dev/null")) }?.message == Words.notAFile)
        time.isUnder(.seconds(60), waits: true)
    }

    // SPEC 9 "Limits of a file": the notes of the file read last are kept, and the oldest go when there are too
    // many; and a name is plain: nothing in it hides or breaks a line.
    @Test func theNewestNotesAreKeptAndNamesArePlain() throws {
        let unknown = (0..<500).map { "\"x.\($0)\": 1" }.joined(separator: ", ")
        let full = try TokenSet(tokens: sampleSet(base: unknown))
        #expect(full.notes.count == TokenSet.mostNotes)
        let theme = Data("{ \"format\": 1, \"name\": \"dusk\", \"parent\": \"dark\", \"late.one\": 1 }".utf8)
        let more = try full.adding(theme: theme)
        #expect(more.notes.count == TokenSet.mostNotes)
        #expect(more.notes.last?.message.contains("late.one") == true)
        #expect(more.notes.first?.message.contains("x.1") == true)

        // A line break, a character that turns the reading direction, one that cannot be seen, 65 characters.
        for name in ["a\\nb", "a\\u202Eb", "a\\u200Bb", String(repeating: "é", count: 65)] {
            let file = Data("{ \"format\": 1, \"name\": \"\(name)\", \"parent\": \"dark\" }".utf8)
            #expect(problem { _ = try full.adding(theme: file) } != nil, "the name \(name) was taken")
        }
        let longest = Data(
            "{ \"format\": 1, \"name\": \"\(String(repeating: "é", count: 64))\", \"parent\": \"dark\" }".utf8)
        #expect(try full.adding(theme: longest).themeNames.count == full.themeNames.count + 1)
        // SPEC 9: the 64 are code points. A letter outside the first plane is one, though it is two units of
        // UTF-16 and four bytes; a letter with a mark above it written apart is two.
        for (letter, most) in [("𝒜", 64), ("e\u{301}", 32)] {
            func named(_ count: Int) -> Data {
                Data(
                    "{ \"format\": 1, \"name\": \"\(String(repeating: letter, count: count))\", \"parent\": \"dark\" }"
                        .utf8)
            }
            #expect(try full.adding(theme: named(most)).themeNames.count == full.themeNames.count + 1)
            #expect(problem { _ = try full.adding(theme: named(most + 1)) } != nil, "\(most + 1) of \(letter)")
        }
        // An unknown name is shown in a note without what would break the line it is shown on.
        let odd = try TokenSet(tokens: sampleSet(base: "\"x\\ny\\u202Ez\": 1"))
        #expect(odd.notes.first?.message.contains("xyz") == true)
    }

    // SPEC 9: "A wrong value counts as a broken file", also for the set's own name.
    @Test func aSetsNameMustBeAShortText() {
        for wrong in ["3", "[]", "\"\"", "\"" + String(repeating: "n", count: 65) + "\""] {
            let file = sampleSet().replacingFirst("\"name\": \"sample\"", with: "\"name\": \(wrong)")
            #expect(
                problem { _ = try TokenSet(tokens: file) }?.message.contains("name") == true, "\(wrong) was accepted")
        }
    }

    // A number written beside a theme file's colours is not noted as "not known", which would be true of the reader
    // and wrong to the person: the name is known, and stands in the wrong place.
    @Test func aKnownNameInTheWrongPlaceOfAThemeFileIsSaidAsThat() throws {
        let file = """
            { "format": 1, "name": "roomy", "parent": "dark", "size.row": 40,
              "base": { "color.accent": "#ff8800", "space.4": 10 } }
            """
        let set = try TokenSet.bundled().adding(theme: Data(file.utf8))
        let theme = try #require(set.theme("roomy"))
        // Neither was taken, and the rest of the file was.
        #expect(theme[.sizeRow] == 24)
        #expect(theme[.accent] == (try #require(set.theme("dark")))[.accent])
        #expect(theme[.space4] == 10)
        #expect(
            set.notes.map(\.message) == [
                "size.row is the same for every colour of a theme. Write it inside \"base\". It was skipped.",
                "color.accent is a colour. Write it beside \"base\", not inside it. It was skipped.",
            ])
        #expect(set.notes.map(\.line) == [1, 2])
    }

    // A file of nothing but unknown names loads, and keeps a fixed number of notes at most.
    @Test func notesHaveALimit() throws {
        let unknown = (0..<500).map { "\"x.\($0)\": 1" }.joined(separator: ", ")
        let set = try TokenSet(tokens: sampleSet(base: unknown))
        #expect(set.notes.count == TokenSet.mostNotes)
        #expect(set.notes.first?.message.contains("x.0") == true)
    }
}

@Suite struct AppTokensAndThemes {
    let set: TokenSet

    init() throws { set = try TokenSet.bundled() }

    private func appFile(_ body: String) -> Data { Data("{ \"format\": 1, \"name\": \"sample\", \(body) }".utf8) }

    @Test func anAppAddsItsOwnNames() throws {
        let themes = set.themeNames.map { "\"\($0)\": { \"app.clip.voice\": \"#336699\" }" }.joined(separator: ", ")
        let more = try set.adding(
            appTokens: appFile("\"base\": { \"app.guide\": 3, \"app.mark\": \"#ff0000\" }, \"themes\": { \(themes) }"))
        let dark = try #require(more.theme("dark"))
        #expect(dark[Token<Double>("app.guide")] == 3)
        #expect(dark[Token<Color>("app.mark")] == Color(red: 1, green: 0, blue: 0, alpha: 1))
        #expect(
            dark[Token<Color>("app.clip.voice")]
                == Color(red: 0x33 / 255, green: 0x66 / 255, blue: 0x99 / 255, alpha: 1))
        #expect(dark[.bg] == set.theme("dark")?[.bg])
    }

    @Test func anAppFileCannotReplaceAMullionName() {
        let found = problem { _ = try set.adding(appTokens: appFile("\"base\": { \"space.4\": 99 }")) }
        #expect(found?.message.contains("space.4") == true)
    }

    @Test func anAppColourMustBeInEveryTheme() {
        let found = problem {
            _ = try set.adding(appTokens: appFile("\"themes\": { \"dark\": { \"app.clip.voice\": \"#336699\" } }"))
        }
        #expect(found?.message.contains("app.clip.voice") == true)
    }

    @Test func aCustomThemeGivesOnlyWhatItChanges() throws {
        let file = Data(
            """
            { "format": 1, "name": "dusk", "parent": "dark", "scheme": "dark",
              "color.accent": "#ffcc00", "base": { "radius": 2, "font.mono": "Menlo" } }
            """.utf8)
        let more = try set.adding(theme: file)
        #expect(more.themeNames.last == "dusk")
        let dusk = try #require(more.theme("dusk"))
        let dark = try #require(set.theme("dark"))
        #expect(dusk[.accent] == Color(red: 1, green: 0xcc / 255, blue: 0, alpha: 1))
        #expect(dusk[.bg] == dark[.bg])
        #expect(dusk[.radius] == 2)
        #expect(dusk[.fontMono] == "Menlo")
        #expect(dark[.radius] == 0)
    }

    @Test func aThemeWithAnUnknownParentIsRefused() {
        let file = Data("{ \"format\": 1, \"name\": \"x\", \"parent\": \"nowhere\", \"scheme\": \"dark\" }".utf8)
        let found = problem { _ = try set.adding(theme: file) }
        #expect(found?.message.contains("nowhere") == true)
    }

    @Test func aThemeThatFailsTheFloorsStillLoadsAndNamesThePairs() throws {
        let file = Data(
            "{ \"format\": 1, \"name\": \"faint\", \"parent\": \"dark\", \"scheme\": \"dark\", \"color.muted\": \"#333333\" }"
                .utf8)
        let more = try set.adding(theme: file)
        #expect(more.theme("faint") != nil)
        let failures = more.contrastFailures(in: "faint")
        #expect(failures.map(\.foreground) == ["color.muted", "color.muted", "color.muted"])
        #expect(failures.map(\.background) == ["color.bg", "color.card", "color.raised"])
        #expect(failures.allSatisfy { $0.floor == 4.5 && $0.ratio < 4.5 })
    }

    // SPEC 9: warn and bad "on each surface", focus at 3 to 1: what floats counts like the window and the bars.
    @Test func aThemeThatFailsOnlyOnWhatFloatsNamesThosePairs() throws {
        let file = Data(
            "{ \"format\": 1, \"name\": \"float\", \"parent\": \"dark\", \"color.raised\": \"#b98a45\" }".utf8)
        let failures = try set.adding(theme: file).contrastFailures(in: "float")
        #expect(!failures.isEmpty)
        #expect(failures.allSatisfy { $0.background == "color.raised" })
        let failed = Set(failures.map(\.foreground))
        #expect(failed.isSuperset(of: ["color.warn", "color.bad", "color.focus"]), "\(failed)")
    }

    // The tint lies over a card that may itself be see-through: both are judged as they show on the window.
    @Test func theTintOverASeeThroughCardIsJudgedAsItShows() throws {
        let file = Data(
            "{ \"format\": 1, \"name\": \"glass\", \"parent\": \"dark\", \"color.card\": \"rgba(255, 255, 255, 0.02)\" }"
                .utf8)
        let failures = try set.adding(theme: file).contrastFailures(in: "glass")
        #expect(!failures.contains { $0.background.contains("color.tint") }, "\(failures)")
        // And the pair is judged at all: on a card of the accent's own colour the accent cannot be read, and the
        // failure names the tint over the card.
        let lime = Data(
            "{ \"format\": 1, \"name\": \"lime\", \"parent\": \"dark\", \"color.card\": \"#c6ff00\" }".utf8)
        let named = try set.adding(theme: lime).contrastFailures(in: "lime")
        #expect(named.contains { $0.foreground == "color.accent" && $0.background == "color.tint over color.card" })
    }

    // A name that is given twice is shown plain and short in the message, like any other name from a file.
    @Test func aNameGivenTwiceIsShownPlainInItsMessage() {
        let long = String(repeating: "n", count: 300)
        for name in ["a\\u202Eb", "a\\nb", long] {
            // Given twice, and given with no colon after it: the two messages that show a name of the file.
            for file in ["{ \"\(name)\": 1, \"\(name)\": 2 }", "{ \"\(name)\" 1 }"] {
                let message = problem { _ = try TokenSet(tokens: Data(file.utf8)) }?.message ?? ""
                #expect(!message.isEmpty && message.count < 200, "\(message.count)")
                #expect(message.contains("a") && (message.contains("b") || message.contains("nnn")), "\(message)")
                #expect(
                    message.unicodeScalars.allSatisfy {
                        ![.control, .format, .lineSeparator].contains($0.properties.generalCategory)
                    })
            }
        }
    }

    // A see-through colour is judged as it shows on its surface, not as if it were solid.
    @Test func aSeeThroughColourIsJudgedAsItShows() throws {
        let file = Data(
            """
            { "format": 1, "name": "ghost", "parent": "dark", "color.ink": "#ffffff10",
              "color.muted": "rgba(138, 138, 138, 0.2)" }
            """.utf8)
        let more = try set.adding(theme: file)
        let failures = more.contrastFailures(in: "ghost")
        #expect(failures.contains { $0.foreground == "color.ink" && $0.background == "color.bg" })
        #expect(failures.first { $0.foreground == "color.ink" }.map { $0.ratio < 1.5 } == true)
        // The same ink, solid, passes.
        let solid = try set.adding(theme: file.replacingFirst("#ffffff10", with: "#ffffff"))
        #expect(!solid.contrastFailures(in: "ghost").contains { $0.foreground == "color.ink" })
        // The correction for more contrast counts what shows as well: a see-through muted text, with solid ink
        // to move toward, is moved until what shows reaches its floor.
        let corrected = try #require(solid.theme("ghost", moreContrast: true))
        #expect(solid.theme("ghost")?[.muted].alpha == 0.2)
        #expect(corrected[.muted].over(corrected[.bg]).contrast(with: corrected[.bg]) >= 7)
    }

    // SPEC 9: "only a theme can change one"; a theme changes an app's name too, and keeps its kind.
    @Test func aThemeFileChangesAnAppsName() throws {
        let themes = set.themeNames.map { "\"\($0)\": { \"app.clip.voice\": \"#336699\" }" }.joined(separator: ", ")
        let withApp = try set.adding(appTokens: appFile("\"base\": { \"app.guide\": 3 }, \"themes\": { \(themes) }"))
        func theme(_ body: String) -> Data {
            Data("{ \"format\": 1, \"name\": \"dusk\", \"parent\": \"dark\", \(body) }".utf8)
        }
        let more = try withApp.adding(theme: theme("\"app.clip.voice\": \"#112233\", \"base\": { \"app.guide\": 5 }"))
        let dusk = try #require(more.theme("dusk"))
        #expect(dusk[Token<Color>("app.clip.voice")] == Color(red: 0x11 / 255, green: 0x22 / 255, blue: 0x33 / 255))
        #expect(dusk[Token<Double>("app.guide")] == 5)
        #expect(more.theme("dark")?[Token<Double>("app.guide")] == 3)
        // A name keeps its kind, and a colour stays with the colours.
        #expect(
            problem { _ = try withApp.adding(theme: theme("\"app.clip.voice\": 3")) }?.message.contains(
                "app.clip.voice") == true)
        #expect(problem { _ = try withApp.adding(theme: theme("\"base\": { \"app.guide\": \"wide\" }")) } != nil)
        // An app name the app never gave is unknown: reported and skipped.
        let other = try withApp.adding(theme: theme("\"app.never\": \"#000000\""))
        #expect(other.notes.contains { $0.message.contains("app.never") })
    }

    // SPEC 9: "An app file cannot replace a Mullion name", wherever in the file it tries.
    @Test func anAppFileCannotReplaceAMullionNameInsideATheme() {
        let found = problem {
            _ = try set.adding(appTokens: appFile("\"themes\": { \"dark\": { \"color.bg\": \"#000000\" } }"))
        }
        #expect(found?.message.contains("color.bg") == true)
        #expect(found?.line == 1)
    }

    @Test func moreContrastWearsTheTwin() throws {
        #expect(try #require(set.theme("dark", moreContrast: true)).name == "dark-contrast")
        #expect(try #require(set.theme("light", moreContrast: true)).name == "light-contrast")
        #expect(try #require(set.theme("dark-contrast", moreContrast: true)).name == "dark-contrast")
    }

    // A name that only ends like a twin's is no twin: with nothing to be the twin of, it is corrected like any
    // other theme.
    @Test func aThemeThatOnlyEndsLikeATwinIsCorrectedToo() throws {
        let file = Data(
            "{ \"format\": 1, \"name\": \"low-contrast\", \"parent\": \"dark\", \"color.muted\": \"#3a3a3a\" }".utf8)
        let more = try set.adding(theme: file)
        let plain = try #require(more.theme("low-contrast"))
        #expect(plain[.muted].contrast(with: plain[.bg]) < 7)
        let corrected = try #require(more.theme("low-contrast", moreContrast: true))
        #expect(corrected[.muted].contrast(with: corrected[.bg]) >= 7)
        // A real twin is still given as it is.
        let twin = try #require(set.theme("dark-contrast"))
        #expect(try #require(set.theme("dark-contrast", moreContrast: true))[.muted] == twin[.muted])
    }

    // SPEC 9 "Limits of a file": a number at most 100,000, an app's own too, and the heights of an ease.
    @Test(arguments: [
        "\"base\": { \"app.guide\": 100001 }", "\"base\": { \"app.guide\": -1e308 }",
        "\"base\": { \"app.guide\": 1e300 }", "\"base\": { \"motion.ease\": \"cubic-bezier(0.2, 1e300, 0.2, 1)\" }",
        "\"base\": { \"motion.ease\": \"cubic-bezier(0.2, 0, 0.2, -100001)\" }",
    ])
    func aNumberBeyondTheLimitIsRefused(body: String) throws {
        #expect(throws: TokenProblem.self) { _ = try set.adding(appTokens: Data("{ \"format\": 1, \(body) }".utf8)) }
        // A theme file changes the same names, under the same limit.
        let withApp = try set.adding(appTokens: Data("{ \"format\": 1, \"base\": { \"app.guide\": 3 } }".utf8))
        let theme = Data("{ \"format\": 1, \"name\": \"n\", \"parent\": \"dark\", \(body) }".utf8)
        #expect(throws: TokenProblem.self) { _ = try withApp.adding(theme: theme) }
    }

    @Test func anAppsNumberAtTheLimitIsTaken() throws {
        let file = Data(
            "{ \"format\": 1, \"base\": { \"app.far\": -100000, \"app.near\": 0.5, \"app.top\": 100000 } }".utf8)
        let theme = try #require(try set.adding(appTokens: file).theme("dark"))
        #expect(theme.number(named: "app.far") == -100_000)
        #expect(theme.number(named: "app.top") == 100_000)
    }

    // The same limit for Mullion's own lengths, sizes and text sizes when a theme file changes them.
    @Test func aThemesNumberIsHeldToTheLimitToo() throws {
        func theme(_ change: String) -> Data {
            Data("{ \"format\": 1, \"name\": \"wide\", \"parent\": \"dark\", \"base\": { \(change) } }".utf8)
        }
        let wide = try #require(try set.adding(theme: theme("\"space.4\": 100000")).theme("wide"))
        #expect(wide.number(named: "space.4") == 100_000)
        for change in ["\"space.4\": 100001", "\"size.row\": 100001", "\"text.body\": 100001"] {
            let found = problem { _ = try set.adding(theme: theme(change)) }
            #expect(found?.message.contains("to 100") == true, "\(change) was taken, or its limit is not said")
        }
    }

    @Test func aThemeWithoutATwinIsCorrectedForTheAppOnly() throws {
        let file = Data(
            "{ \"format\": 1, \"name\": \"dusk\", \"parent\": \"dark\", \"scheme\": \"dark\", \"color.accent\": \"#ffcc00\" }"
                .utf8)
        let more = try set.adding(theme: file)
        let plain = try #require(more.theme("dusk"))
        let corrected = try #require(more.theme("dusk", moreContrast: true))
        #expect(corrected.name == "dusk")
        // SPEC 9: "moved toward color.ink until it reaches": on the way from its start to the text colour, and
        // no further than the first step that reaches its floor.
        let (ink, window) = (plain[.ink], plain[.bg])
        for (token, floor) in [(Token<Color>.muted, 7.0), (.edge, 4.5), (.line, 4.5)] {
            let (start, moved) = (plain[token], corrected[token])
            #expect(moved.contrast(with: window) >= floor)
            let steps = (0...Floors.correctionSteps).map {
                start.mixed(with: ink, by: Double($0) / Double(Floors.correctionSteps))
            }
            let taken = try #require(steps.firstIndex(of: moved), "\(token.name) is not on the way to the text colour")
            #expect(taken > 0, "\(token.name) was not moved")
            #expect(
                steps[taken - 1].contrast(with: window) < floor, "\(token.name) was moved further than it had to be")
        }
        #expect(corrected[.accent] == plain[.accent])
        // the theme itself is not changed
        #expect(try #require(more.theme("dusk"))[.muted] == plain[.muted])
        #expect(plain[.muted].contrast(with: plain[.bg]) < 7)
    }
}

extension Data {
    func replacingFirst(_ target: String, with replacement: String) -> Data {
        var text = String(decoding: self, as: UTF8.self)
        if let range = text.range(of: target) { text.replaceSubrange(range, with: replacement) }
        return Data(text.utf8)
    }
}
