import Foundation
import Testing

@testable import Mullion

// SPEC section 4, `settings`: "one readable text file in the user's app folder", and section 16: "A bad file …
// is never trusted. … Settings are written safely: to a new file that then replaces the old one".

@MainActor @Suite struct SettingsFile {
    let folder: URL
    var file: URL { folder.appendingPathComponent("settings.json") }

    init() throws { folder = try scratchFolder() }

    private func text() throws -> String { String(decoding: try Data(contentsOf: file), as: UTF8.self) }

    private func write(_ text: String) throws { try Data(text.utf8).write(to: file) }

    private func identity() throws -> Int {
        try #require(try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int)
    }

    // SPEC 15: "The main thread never waits. No file is read ... on it after start." A choice is written by a thread
    // of its own; the end of the app waits for it.
    @Test func theFileIsWrittenAwayFromTheMainThread() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(folder: folder)
        settings.keep(.pinned("light"), contrast: false, textStep: nil)
        settings.save()
        settings.wait()
        #expect(settings.writesOnMain.withLock { $0 } == 0)
        #expect(Settings(folder: folder).kept.choice == .pinned("light"))
        #expect(settings.problems.isEmpty)
    }

    @Test func whatIsKeptIsReadBackByTheNextRun() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = Settings(folder: folder)
        #expect(first.kept == Kept())
        first.keep(.pinned("light"), contrast: true, textStep: 2)
        first.keep(window: "notes", CGRect(x: -40, y: 50.5, width: 420, height: 300))
        first.save()
        first.wait()
        #expect(first.problems.isEmpty)
        let second = Settings(folder: folder)
        #expect(second.kept.choice == .pinned("light"))
        #expect(second.kept.contrast == true)
        #expect(second.kept.text == 2)
        #expect(second.window("notes") == CGRect(x: -40, y: 50.5, width: 420, height: 300))
        #expect(second.window("other") == nil)
        second.keep(.followSystem(day: "light", night: "dark-contrast"), contrast: false, textStep: nil)
        second.save()
        second.wait()
        let third = Settings(folder: folder)
        #expect(third.kept.choice == .followSystem(day: "light", night: "dark-contrast"))
        #expect(third.kept.text == nil)
        #expect(third.window("notes") != nil)
    }

    // "One readable text file": a person can open it and see what is kept, each setting on a line of its own.
    @Test func theFileIsTextAPersonCanRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(folder: folder)
        settings.keep(.pinned("dark"), contrast: false, textStep: 1)
        settings.keep(window: "notes", CGRect(x: 10, y: 20, width: 300, height: 200))
        settings.save()
        settings.wait()
        let lines = try text().split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains("\"format\" : 1,"))
        #expect(lines.contains("\"theme\" : \"dark\","))
        #expect(lines.contains("\"text\" : 1,"))
        #expect(lines.contains("\"notes\" : ["))
    }

    // "To a new file that then replaces the old one": each save is a new file under the old name, and a
    // setting that did not change writes nothing (SPEC 4: "The file is written when a setting is chosen").
    @Test func aSaveSwapsANewFileInAndAnUnchangedSettingWritesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(folder: folder)
        settings.save()
        settings.wait()
        #expect(!FileManager.default.fileExists(atPath: file.path), "nothing was chosen, so nothing is kept")
        settings.keep(.pinned("dark"), contrast: false, textStep: nil)
        settings.save()
        settings.wait()
        let first = try identity()
        settings.save()
        settings.wait()
        #expect(try identity() == first)
        settings.keep(.pinned("light"), contrast: false, textStep: nil)
        settings.save()
        settings.wait()
        #expect(try identity() != first)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
    }

    // "A broken file gives a plain message and leaves the current state as it was."
    @Test func aBrokenFileStartsTheAppWithItsUsualSettingsAndIsKeptAside() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("{ \"format\": 1, \"theme\": ")
        let settings = Settings(folder: folder)
        #expect(settings.kept == Kept())
        #expect(settings.problems.count == 1)
        #expect(try text() == "{ \"format\": 1, \"theme\": ", "reading changes nothing on the disk")
        settings.keep(.pinned("light"), contrast: false, textStep: nil)
        settings.save()
        settings.wait()
        let aside = folder.appendingPathComponent("settings.broken.json")
        #expect(String(decoding: try Data(contentsOf: aside), as: UTF8.self) == "{ \"format\": 1, \"theme\": ")
        #expect(Settings(folder: folder).kept.choice == .pinned("light"))
    }

    // SPEC 16: "A broken file gives a plain message and leaves the current state as it was." SPEC 8: "A panel
    // id that no longer exists is skipped." One value that this library could not have written is left out and
    // named, and what the file holds beside it is used: an odd number does not cost the user their theme.
    @Test func aValueThatCannotBeIsLeftOutAndNamedAndTheRestOfTheFileIsUsed() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let odd = """
            { "format": 1, "theme": "light", "text": 1.15, "contrast": 1, "keySet": "Left hand",
              "windows": { "w": [1], "v": [1, 2, 3, 4] },
              "workspaces": { "edit": { "saved": 5 }, "cut": {} } }
            """
        try write(odd)
        let settings = Settings(folder: folder)
        #expect(settings.kept.choice == .pinned("light") && settings.kept.keySet == "Left hand")
        #expect(settings.kept.text == nil && settings.kept.contrast == nil)
        #expect(settings.window("v") == CGRect(x: 1, y: 2, width: 3, height: 4) && settings.window("w") == nil)
        #expect(settings.kept.workspaces.map { Array($0.keys) } == ["cut"])
        let said = Words.settingsPartly("contrast, text, windows.w, workspaces.edit", "settings.broken.json")
        #expect(settings.problems == [said])
        #expect(try text() == odd, "reading changes nothing on the disk")
        // The file as it was is kept aside once the settings are written again.
        settings.keep(.pinned("dark"), contrast: false, textStep: nil)
        settings.save()
        settings.wait()
        let aside = folder.appendingPathComponent("settings.broken.json")
        #expect(String(decoding: try Data(contentsOf: aside), as: UTF8.self) == odd)
        let next = Settings(folder: folder)
        #expect(next.problems.isEmpty && next.kept.choice == .pinned("dark") && next.window("v") != nil)
    }

    // SPEC 4: "A value that cannot be read, as a text size that is no whole number or a share under nothing, is
    // left out and named on the error output; the rest of the file is used." A share under nothing or one
    // given as text costs that share, and a panel given twice in a stack costs the second of them: the
    // layout, and the panels folded beside it, are used, and the line names the place of what was left out.
    @Test(arguments: [
        ("{ \"tabs\": [\"kinds\"], \"share\": -1 }, { \"tabs\": [\"parts\"] }", "across[0].share"),
        ("{ \"tabs\": [\"kinds\"], \"share\": \"half\" }, { \"tabs\": [\"parts\"] }", "across[0].share"),
        ("{ \"tabs\": [\"kinds\"] }, { \"tabs\": [\"parts\", \"parts\"] }", "across[1].tabs[1]"),
    ]) func aBadValueInALayoutCostsTheSmallestPartThatHoldsItAndNotTheLayout(areas: String, place: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(
            """
            { "format": 1, "theme": "light", "workspaces": {
              "edit": { "now": { "folded": ["parts"], "layout": { "across": [\(areas)] } } },
              "cut": { "now": { "hidden": ["kinds"] } } } }
            """)
        let settings = Settings(folder: folder)
        let edit = settings.kept.workspaces?["edit"]?.now
        #expect(edit?.folded == ["parts"] && edit?.root?.ids == ["kinds", "parts"])
        #expect(edit?.root?.areas.map(\.share) == [1, 1])
        #expect(settings.kept.workspaces?["cut"]?.now?.hidden == ["kinds"])
        #expect(settings.kept.choice == .pinned("light"))
        let said = Words.settingsPartly("workspaces.edit.now.layout." + place, "settings.broken.json")
        #expect(settings.problems == [said])
    }

    // SPEC 4: "every number finite and inside its range"; CONTROLS, Settings file: "A value that cannot be read is
    // left out and named, and the rest of the file is used." A number too large to be one costs only itself,
    // as a number too large for its place does.
    @Test(arguments: ["1e309", "-1e309", "1e999", "1e300", "-720", "100000000000000000000000"])
    func aNumberTooLargeToReadCostsOnlyItsValue(number: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(
            "{ \"format\": 1, \"theme\": \"light\", \"text\": 2, \"windows\": { \"mullion demo\": [10, 10, \(number), 590] } }"
        )
        let settings = Settings(folder: folder)
        #expect(settings.kept.choice == .pinned("light") && settings.kept.text == 2 && settings.kept.windows == nil)
        #expect(settings.problems == [Words.settingsPartly("windows", "settings.broken.json")])
        // A whole number is a text size, the nearest one.
        guard number != "-720" else { return }
        try write("{ \"format\": 1, \"theme\": \"light\", \"text\": \(number), \"contrast\": true }")
        let text = Settings(folder: folder)
        #expect(text.kept.choice == .pinned("light") && text.kept.contrast == true && text.kept.text == nil)
        #expect(text.problems == [Words.settingsPartly("text", "settings.broken.json")])
    }

    // SPEC 16: "A broken file gives a plain message." A name out of the file is no plain word: what hides or breaks
    // a line in it is left out of the message, and it is cut, as a name out of a tokens file is.
    @Test func aNameOutOfTheFileIsCleanedAndCutInTheMessage() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let long = String(repeating: "n", count: 4_000)
        try write(
            #"{ "format": 1, "windows": { "ok": [1, 2, 3, 4], "a\u202E\n\u001B\#(long)": [1] } }"#)
        let settings = Settings(folder: folder)
        let name = "a" + String(repeating: "n", count: TokenNames.longestName - 1)
        #expect(settings.problems == [Words.settingsPartly("windows." + name, "settings.broken.json")])
        #expect(settings.window("ok") != nil)
    }

    // The same: a file that is wrong in many places names the first eight and says how many more there are.
    @Test func aFileWrongInManyPlacesNamesTheFirstAndCountsTheRest() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let bad = (10..<73).map { "\"w\($0)\": [1]" }.joined(separator: ", ")
        try write("{ \"format\": 1, \"windows\": { \(bad), \"ok\": [1, 2, 3, 4] } }")
        let settings = Settings(folder: folder)
        let named = (10..<18).map { "windows.w\($0)" }.joined(separator: ", ")
        #expect(
            settings.problems == [Words.settingsPartly(named + " and 55 more", "settings.broken.json")])
    }

    // SPEC 4: "the rest of the file is used." One window too many is a value the file cannot hold, and costs
    // the windows alone: the theme beside them is used.
    @Test func oneWindowTooManyCostsTheWindowsAndNotTheRestOfTheFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let windows = (0...Kept.mostWindows).map { "\"w\($0)\": [1, 2, 3, 4]" }.joined(separator: ", ")
        try write("{ \"format\": 1, \"theme\": \"light\", \"windows\": { \(windows) } }")
        let settings = Settings(folder: folder)
        #expect(settings.kept.choice == .pinned("light") && settings.kept.windows == nil)
        #expect(settings.problems == [Words.settingsPartly("windows", "settings.broken.json")])
    }

    // SPEC 4: "It is read as hostile input." A name given twice is a file this library did not write: which of
    // the two is meant is not for a reader to guess, so the file is broken and set aside like any other.
    @Test func aFileThatGivesANameTwiceIsBroken() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("{ \"format\": 1, \"theme\": \"dark\", \"theme\": \"light\" }")
        let settings = Settings(folder: folder)
        #expect(settings.kept == Kept() && settings.problems == [Words.settingsBroken("settings.broken.json")])
    }

    // SPEC 16: "A broken file gives a plain message." A message may quote a name out of a file, and a file may
    // hold characters that steer a terminal: on the error output each is written as its number.
    @Test func aMessageWritesACharacterThatSteersATerminalAsItsNumber() {
        let said = Program.plain("theme \u{1B}[31mred\u{1B}]0;title\u{07} dark\u{0} a\u{2028}b\u{200B}c é")
        #expect(said == "theme \\u{1B}[31mred\\u{1B}]0;title\\u{7} dark\\u{0} a\\u{2028}b\\u{200B}c é")
    }

    // SPEC 17, for a file with a format: an older app refuses a newer file and does not touch it.
    // A newer format may write a value in a way this one cannot read: the file is still newer, not broken.
    @Test(arguments: [
        "{ \"format\": 2, \"theme\": \"light\", \"later\": [1, 2] }", "{ \"format\": 2, \"text\": \"large\" }",
        "{ \"format\": 3, \"windows\": [] }",
    ]) func aFileOfANewerFormatIsLeftAsItIs(newer: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(newer)
        let settings = Settings(folder: folder)
        #expect(settings.kept == Kept())
        #expect(settings.problems.count == 1)
        settings.keep(.pinned("dark"), contrast: true, textStep: 0)
        settings.save()
        settings.wait()
        #expect(try text() == newer)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["settings.json"])
    }

    // SPEC 16: "Each length and value is checked."
    @Test(arguments: [
        "", "[]", "7", "null", "{}x", "{ \"format\": 0 }", "{ \"format\": \"1\" }", "{ \"format\": 1.5 }",
        "{ \"format\": 1, \"theme\": 5 }", "{ \"format\": 1, \"text\": \"big\" }",
        "{ \"format\": 1, \"contrast\": 1 }", "{ \"format\": 1, \"windows\": [] }",
        "{ \"format\": 1, \"windows\": { \"w\": [1, 2, 3] } }",
        "{ \"format\": 1, \"windows\": { \"w\": [1, 2, 3, 4, 5] } }",
        "{ \"format\": 1, \"windows\": { \"w\": [1, 2, 0, 4] } }",
        "{ \"format\": 1, \"windows\": { \"w\": [1, 2, 3, -4] } }",
        "{ \"format\": 1, \"windows\": { \"w\": [100001, 2, 3, 4] } }",
        "{ \"format\": 1, \"windows\": { \"w\": [1e999, 2, 3, 4] } }",
        "{ \"format\": 1, \"windows\": { \"w\": [\"1\", 2, 3, 4] } }",
        "{ \"format\": 1, \"theme\": \"\(String(repeating: "n", count: 65))\" }",
        "{ \"format\": 1, \"windows\": { \"\(String(repeating: "n", count: 65))\": [1, 2, 3, 4] } }",
        "{ \"format\": 1, \"windows\": { \((0..<65).map { "\"w\($0)\": [1, 2, 3, 4]" }.joined(separator: ", ")) } }",
        String(repeating: "[", count: 100_000),
    ]) func aFileWithAValueThatCannotBeIsNotTaken(text: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(text)
        let settings = Settings(folder: folder)
        #expect(settings.kept == Kept())
        #expect(settings.problems.count == 1)
    }

    // A file is hostile input. A name from the file stands in a menu, in the name field of a save panel and in
    // messages. The name of a kept arrangement or of a shortcut set that is empty, that hides or breaks a line, or
    // that is given twice is none this library wrote.
    @Test func aNameFromTheFileThatIsEmptyHiddenOrGivenTwiceIsNotSound() {
        let spot = Arrangement(root: Arrangement.Spot(tabs: ["a"], front: "a"))
        func kept(_ names: String...) -> Desk.Kept {
            Desk.Kept(now: nil, saved: names.map { Desk.Saved(name: $0, arrangement: spot) })
        }
        #expect(kept("arrangement 1", "arrangement 2").isSound)
        #expect(!kept("").isSound && !kept("one\u{202E}").isSound && !kept("one\ntwo").isSound)
        #expect(!kept("one", "one").isSound)
        func set(_ name: String, from: String? = nil) -> SetFile {
            var file = SetFile(ShortcutSet(name, keys: [:]))
            file.from = from
            return file
        }
        #expect(set("mine").isSound && set("mine", from: "left hand").isSound)
        #expect(!set("mi\u{7}ne").isSound && !set("mine", from: "\u{200F}").isSound)
        var settings = Kept()
        settings.keySets = [set("mine"), set("yours")]
        #expect(settings.isSound)
        settings.keySets = [set("mine"), set("mine")]
        #expect(!settings.isSound)
    }

    @Test func whatIsNoPlainFileOrTooLargeIsNotRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // A file over the limit, with a sound start: it is refused by its size, not read.
        try write("{ \"format\": 1 }" + String(repeating: " ", count: Settings.largestFile))
        #expect(Settings(folder: folder).problems.count == 1)
        try FileManager.default.removeItem(at: file)
        // A folder, and a pipe that nobody writes to: reading one could wait for ever.
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        #expect(Settings(folder: folder).problems.count == 1)
        try FileManager.default.removeItem(at: file)
        #expect(mkfifo(file.path, 0o600) == 0)
        #expect(Settings(folder: folder).problems.count == 1)
        // No file at all is no problem: the app has its usual settings.
        try FileManager.default.removeItem(at: file)
        #expect(Settings(folder: folder).problems.isEmpty)
    }

    // SPEC 22.9: "Every file reader assumes its input is hostile": it never crashes, hangs or over-reads.
    // Seeded: a failure can be run again.
    @Test(.timeLimit(notBack)) func brokenAndCraftedFilesNeverCrashTheReader() throws {
        let time = OwnTime()
        defer { try? FileManager.default.removeItem(at: folder) }
        let sound = Settings(folder: folder)
        sound.keep(.followSystem(day: "light", night: "dark"), contrast: true, textStep: 3)
        sound.keep(window: "notes", CGRect(x: 10, y: 20, width: 300, height: 200))
        sound.save()
        sound.wait()
        let good = [UInt8](try Data(contentsOf: file))
        var random = SeededRandom(state: 0x5E77)
        let pieces = [
            "{", "}", "[", "]", "\"", ":", ",", "1e999", "-0", "null", "\\u0000", "\"windows\"", "9999999999999999999",
            "1e309", "-1e309", "1e300", "1e-400", "-720",
        ]
        for round in 0..<2_000 {
            var bytes = good
            switch round % 5 {
            case 0:
                for _ in 0..<Int.random(in: 1...8, using: &random) {
                    bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
                }
            case 1: bytes.removeLast(Int.random(in: 1..<bytes.count, using: &random))
            case 2:
                let piece = [UInt8](pieces[Int.random(in: 0..<pieces.count, using: &random)].utf8)
                bytes.insert(contentsOf: piece, at: Int.random(in: 0...bytes.count, using: &random))
            case 3: bytes = [UInt8](crafted(String(decoding: good, as: UTF8.self), &random))
            default:
                bytes = (0..<Int.random(in: 0...512, using: &random)).map { _ in
                    UInt8.random(in: 0...255, using: &random)
                }
            }
            try Data(bytes).write(to: file)
            try readKept(Data(bytes))
            let read = Settings(folder: folder)
            // Whatever the file held: what is taken from it is sound, or it is the usual settings.
            #expect(read.kept.isSound)
            // Read whole and nothing said; or one line said, and what is used is the rest of the file or the
            // usual settings.
            #expect(read.problems.count <= 1)
            read.keep(.pinned("dark"), contrast: false, textStep: nil)
            read.save()
            read.wait()
        }
        time.isUnder(.seconds(60))
    }

    // "`settings`: on" is the default; an app that turns them off keeps nothing, and a driven app without a scratch
    // folder never touches a person's own (SPEC 23).
    @Test func anAppWithoutSettingsAndADrivenAppWithoutAScratchFolderKeepNothing() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let none = Settings(folder: nil)
        none.keep(.pinned("dark"), contrast: true, textStep: 1)
        none.save()
        none.wait()
        #expect(none.problems.isEmpty)
        #expect(Program.settingsFolder(keeps: false, driven: false, scratch: folder) == nil)
        #expect(Program.settingsFolder(keeps: true, driven: true, scratch: nil) == nil)
        #expect(Program.settingsFolder(keeps: true, driven: true, scratch: folder) == folder)
        #expect(Program.settingsFolder(keeps: true, driven: false, scratch: folder) == folder)
        // Not driven and no scratch folder: a folder named after the app, in the user's folder for app data.
        let own = Program.settingsFolder(keeps: true, driven: false, scratch: nil)
        #expect(own?.lastPathComponent == (Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName))
        #expect(own?.deletingLastPathComponent().lastPathComponent == "Application Support")
    }

    // What the user chose before wins over what the app starts with. A theme that is gone is passed over.
    @Test func aRunningAppWearsWhatWasKeptAndKeepsWhatIsChosen() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("{ \"format\": 1, \"theme\": \"light\", \"contrast\": true, \"text\": 2 }")
        let tokens = try TokenSet.bundled()
        let look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
        let program = Program(look: look, settings: Settings(folder: folder), undo: .builtIn, driven: true)
        #expect(look.theme.name == "light-contrast")
        #expect(look.textStep == 2)
        #expect(look.theme[.textBody] == 11 * 1.15)
        // A choice is kept at once, not only when the app quits.
        look.choose(.pinned("dark"))
        program.settings.wait()
        #expect(Settings(folder: folder).kept.choice == .pinned("dark"))
        look.setTextStep(nil)
        program.settings.wait()
        #expect(Settings(folder: folder).kept.text == nil)
        #expect(program.settings.problems.isEmpty)

        try write("{ \"format\": 1, \"theme\": \"gone\" }")
        let other = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
        _ = Program(look: other, settings: Settings(folder: folder), undo: .builtIn, driven: true)
        #expect(other.theme.name == "dark")
        #expect(other.choice == .followSystem(day: "light", night: "dark"))
    }

    // SPEC 4: "A settings file that names themes that are gone, or a text size no theme has, is said on the error
    // output and in the window": each name that is gone, also one the theme in use does not hang on. CONTROLS,
    // "Hint": "a problem of the settings file shows here". Each is said once.
    @Test(arguments: [
        ("\"day\": \"gone-day\", \"night\": \"gone-night\"", ["gone-day", "gone-night"]),
        ("\"day\": \"light\", \"night\": \"gone-night\"", ["gone-night"]),
        ("\"day\": \"gone\", \"night\": \"gone\"", ["gone"]), ("\"night\": \"gone-night\"", ["gone-night"]),
        ("\"theme\": \"dark\", \"night\": \"gone-night\"", ["gone-night"]),
        (
            "\"theme\": \"gone-theme\", \"text\": 99, \"contrast\": \"much\"",
            ["gone-theme", "text size 99", "under: contrast."]
        ), ("\"theme\": \"dark\", \"text\": 1", []),
    ]) func whatTheSettingsNameAndNoThemeHasIsSaidInTheWindow(file: String, said: [String]) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write("{ \"format\": 1, \(file) }")
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let program = Program(look: look, settings: Settings(folder: folder), undo: .builtIn, driven: true)
        program.open(Window("notes", width: 300, height: 200) {})
        let notice = try #require(program.hosts.first).surface.notice
        #expect(notice.isEmpty == said.isEmpty)
        for words in said { #expect(notice.components(separatedBy: words).count == 2, "\(words) once in: \(notice)") }
        // A window opened later says the same.
        program.open(Window("more", width: 300, height: 200) {})
        #expect(program.hosts.last?.surface.notice == notice)
        program.settings.wait()
    }

    // "The file is written when a setting is chosen, when a window closes and when the app quits". Section 4:
    // "It quits when the last window closes".
    @Test func theFileIsWrittenWhenAWindowCloses() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let program = Program(look: look, settings: Settings(folder: folder), undo: .builtIn, driven: true)
        program.open(Window("notes", width: 300, height: 200) {})
        let host = try #require(program.hosts.first)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        host.window.close()
        #expect(program.hosts.isEmpty)
        program.settings.wait()
        #expect(Settings(folder: folder).window("notes")?.size == CGSize(width: 300, height: 200))
        #expect(program.applicationShouldTerminateAfterLastWindowClosed(.shared))
    }

    // SPEC 4: "A value that cannot be read … is left out and named on the error output; the rest of the file is
    // used." A panel given twice in a stack costs the second of them, and not the stack's front and share.
    @Test func aPanelGivenTwiceInAStackCostsItAndNotTheStacksFrontAndShare() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try write(
            """
            { "format": 1, "workspaces": { "edit": { "now": { "layout": { "across": [
              { "tabs": ["kinds"] },
              { "tabs": ["stage", "motion", "stage"], "front": "motion", "share": 2.5 } ] } } } } }
            """)
        let settings = Settings(folder: folder)
        let stack = settings.kept.workspaces?["edit"]?.now?.root?.areas.last
        #expect(stack?.ids == ["stage", "motion"] && stack?.front == "motion" && stack?.share == 2.5)
        let said = Words.settingsPartly("workspaces.edit.now.layout.across[1].tabs[2]", "settings.broken.json")
        #expect(settings.problems == [said])
    }
}
