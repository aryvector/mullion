import AppKit
import Carbon.HIToolbox
import Testing

@testable import Mullion

// SPEC section 23: the test driver, worked the way whoever drives an app works it, on the demo app.

@Suite struct TestDriver {
    @Test func everyCommandIsAnsweredWithOkOrWithErrorAndItsReason() throws {
        let app = try DrivenApp()
        #expect(try app.send("wait") == ["ok"])
        #expect(try app.send("key 2") == ["ok"])
        #expect(try app.send("nonsense").last?.hasPrefix("error ") == true)
        #expect(try app.send("click 10").last?.hasPrefix("error ") == true)
        #expect(try app.send("key ⌘").last?.hasPrefix("error ") == true)
        #expect(try app.send("key notakey").last?.hasPrefix("error ") == true)
        #expect(try app.send("text \"abc\"").last == "error nothing that takes text has the focus")
        #expect(try app.send("window nowhere").last?.hasPrefix("error ") == true)
        #expect(try app.send("window mullion demo") == ["ok"])
        #expect(try app.send(String(repeating: "x", count: 5000)) == ["error the command is too long"])
        // After every error the app still answers.
        #expect(try app.send("wait") == ["ok"])
    }

    // "ok, or error and the reason": what is written wrongly is refused with the way to write it, never taken
    // as something else, and never ends the app.
    @Test(arguments: [
        "double", "double shot /tmp/x.png", "double double click 1 1", "wait now", "stats 1", "tree all", "quit later",
        "click", "click 1", "click 1 2 3", "click 1 2 left", "click 1 2 right right", "click nan nan", "click inf 5",
        "click 1e300 1", "drag 1 2 3", "drag 1 2 3 4 5", "scroll 1", "scroll nan 0", "scroll 1e10 0",
        "scroll 0 -inf", "key", "key a b", "shot", "shot /tmp/x.jpg", "shot /tmp/x", "shot /tmp/x.PNG", "key ⌘⌘k",
        "click 1 1 ⌘⌘", "drag 1 1 2 2 ⇧⌘⇧", "window", "text abc", "",
        "   ", "key 1\u{07}", "wait\twait", "key 1\u{85}", "wait\u{2028}", "click 0x10 5", "click +5 5", "click 1e2 5",
        "text hello", "double key 1", "double wait", "window \"nowhere\"", "key f13", "key f0",
        // The smallest whole number after the f, a point with no digit on one side of it, a place outside the
        // window, and characters that cannot be seen.
        "key f-9223372036854775808", "click 10. 5", "click .5 5", "click -5 5", "click 720 560", "drag -5 5 10 10",
        "key \u{200B}1", "\u{FEFF}wait", "frob\u{200E}", "window 2026123", "shot 1234567",
    ])
    func whatIsWrittenWronglyIsRefusedAndTheAppGoesOn(command: String) throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        let answer = try app.send(command)
        #expect(answer.count == 1)
        #expect(answer.first?.hasPrefix("error ") == true, "\"\(command)\" was answered with \(answer)")
        // No byte of a bad line is copied into the answers.
        let breaks: [Unicode.GeneralCategory] = [.control, .lineSeparator, .paragraphSeparator, .format]
        #expect(
            app.allAnswers.unicodeScalars.allSatisfy { $0 == "\n" || !breaks.contains($0.properties.generalCategory) })
        let stats = try app.stats()
        #expect(stats["theme"] == "dark")
        #expect(stats["pid"] == "\(app.processIdentifier)")
    }

    // SPEC 23, `stats`: "events taken by kind", also the presses and keys that a text view takes itself.
    @Test func eventsThatATextViewTakesAreCounted() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        let notes = try #require(try app.tree().first { $0.role == "AXTextArea" && $0.name == "Notes" }?.box)
        let before = try app.stats()
        for _ in 1...2 { try app.ok("click \(Int(notes.midX)) \(Int(notes.midY))") }
        try app.ok("key a")
        let after = try app.stats()
        func change(_ name: String) -> Int { (Int(after[name] ?? "") ?? 0) - (Int(before[name] ?? "") ?? 0) }
        #expect(change("down") == 2 && change("up") == 2 && change("keys") == 1)
    }

    // docs/test-driver.md, "What was left on the screen": `ok` alone where the screen is right, and what it left out.
    @Test func staleSaysThatTheScreenIsRightAndWhatItLeftOut() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        #expect(try app.send("stale") == ["ok"])
        try app.ok("key tab")
        let answer = try app.send("stale")
        #expect(answer.count == 2 && answer.last == "ok")
        #expect(answer.first?.hasPrefix("without the text typed in ") == true, "\(answer)")
    }

    // The y of a window goes down, and a name with a quote stays on its line.
    @MainActor @Test func aStaleBoxIsWrittenFromTheTopWithItsName() {
        let lines = Driver.lines(
            stale: [("a \"b\"", CGRect(x: 312, y: 96, width: 220, height: 40))],
            without: [("the view map", CGRect(x: 0.5, y: 10, width: 20, height: 20))])
        #expect(lines == ["stale 312,96 220x40 \"a \\\"b\\\"\"", "without the view map 1,10 20x20"])
    }

    // SPEC 23, `tree`: "its box … in points of the window's content". A box is written by its edges, each to
    // the nearest point, so two boxes that meet at half a point are written side by side, and neither runs
    // past the one that holds them.
    @Test func aBoxIsWrittenByItsEdges() {
        let content = CGRect(x: 100, y: 50, width: 720, height: 590)
        let left = CGRect(x: 112, y: 411, width: 347.5, height: 22)
        let right = CGRect(x: 460.5, y: 411, width: 347.5, height: 22)
        #expect(Driver.written(left, in: content) == "12,207 348x22")
        #expect(Driver.written(right, in: content) == "361,207 347x22")
    }

    @Test func aWrongCommandIsAnsweredWithTheWayToWriteIt() throws {
        let app = try DrivenApp()
        #expect(
            try app.send("click 1") == [
                "error wrong values. Write it as: [double] click <x> <y> [right] [keys]"
            ])
        #expect(try app.send("frobnicate 1 2") == ["error unknown command: frobnicate"])
        // SPEC 23 names the forms: the command's own way of writing it, for whatever was wrong with it.
        #expect(try app.send("text hello") == ["error wrong values. Write it as: text \"<characters>\""])
        let click = "error wrong values. Write it as: [double] click <x> <y> [right] [keys]"
        #expect(try app.send("double key 1") == [click])
        #expect(try app.send("double") == [click])
        #expect(try app.send("click 0x10 5") == [click])
        #expect(try app.send("key notakey") == ["error that key is not known: notakey"])
        #expect(try app.send("click 100001 5") == ["error a number is too large: 100000 is the largest"])
        #expect(try app.send("shot /tmp/x.jpg") == ["error a shot is a PNG file: give a path that ends in .png"])
        #expect(try app.send("") == ["error the line is empty"])
        // A word that looks like a number is a title or a path where the command takes one.
        #expect(try app.send("window 2026123") == ["error no window has that title"])
        #expect(try app.send("shot 1234567") == ["error a shot is a PNG file: give a path that ends in .png"])
        // A picture that cannot be written names its whole path, whose end tells one shot from another.
        let nowhere = app.folder.appendingPathComponent("no such folder/and none inside it/the shot.png").path
        #expect(try app.send("shot \"\(nowhere)\"") == ["error the picture could not be written to \(nowhere)"])
        #expect(try app.send("click 10. 5") == [click])
        // "a control or format character … is written as its number": written, not dropped.
        #expect(try app.send("key \u{200B}1") == ["error that key is not known: \\u{200B}1"])
        // A space that is not the plain one is written as its number, like a character that cannot be seen.
        #expect(try app.send("frob\u{A0}x\u{3000}") == ["error unknown command: frob\\u{A0}x\\u{3000}"])
        #expect(try app.send("click -5 5") == ["error that place is outside the window's content"])
        #expect(try app.send("click 720 560") == ["error that place is outside the window's content"])
        #expect(try app.send("scroll 0 -12") == ["ok"])
    }

    // SPEC 23: "Points are counted from the top left corner of the window's content". A click on the very
    // edge of the content is a click on the content: it does not take hold of the window's edge and resize it.
    @Test func aClickOnTheContentsEdgeReachesTheContentAndResizesNothing() throws {
        let app = try DrivenApp()
        let shot = app.folder.appendingPathComponent("edge.png").path
        let before = try app.send("shot \(shot)")
        for command in ["double click 0 280", "double click 719 280", "click 0 45", "click 719 589"] {
            try app.ok(command)
        }
        #expect(try app.number("down") == 6)
        #expect(try app.send("shot \(shot)") == before)
        // "a drag may end beyond it, as a real one may": it is made, and its press is counted.
        #expect(try app.send("drag 10 100 900 900") == ["ok"])
        #expect(try app.number("down") == 7)
        #expect(try app.number("up") == 7)
    }

    // SPEC 23, a driven window: "a press on its title bar is counted as a pull on the window (`window-drags`) and the
    // window stays".
    @Test func aPressOnTheTitleBarIsAPullOnTheWindowAndADrivenWindowStays() throws {
        let app = try DrivenApp()
        let before = try app.stats()
        for command in ["click 0.5 0.5", "click 300 10", "double click 300 10", "drag 300 10 400 300"] {
            #expect(try app.send(command) == ["ok"])
        }
        let after = try app.stats()
        // Five presses: two clicks, the two of the double-click, and the one that starts the drag.
        #expect(after["window-drags"] == "5")
        #expect(after["theme"] == before["theme"])
        #expect(after["width"] == "720" && after["height"] == "590")
        #expect(after["place"] == before["place"])
    }

    // SPEC 23: "a control or format character, and a space that is not the plain one, is written as its number".
    // The plain space is not.
    @Test func aWordIsShownWithItsUnseenCharactersAsNumbers() {
        #expect(Driver.shown("a b\u{A0}c\u{200B}\u{07}") == "a b\\u{A0}c\\u{200B}\\u{7}")
        #expect(Driver.shown(String(repeating: "x", count: 40)).count == Driver.longestShown)
    }

    // A theme's name may hold a space, so it is the last pair of the line and cannot be taken for another.
    @Test func theThemesNameIsTheLastPairOfTheStatsLine() throws {
        let app = try DrivenApp()
        #expect(try app.send("stats").first?.split(separator: " ").last == "theme=dark")
    }

    // An answers file that cannot be written is said at the start, not once for every command.
    @Test func anAppWhoseAnswersFileCannotBeWrittenSaysSoAndEnds() throws {
        let app = try DrivenApp(answersIsAFolder: true)
        #expect(app.hasEnded(within: 5))
        #expect(app.errors.contains("the answers file cannot be written"))
        #expect(app.status == 1)
    }

    // A pipe named as the answers file would hold the app for ever at its first answer: nobody reads it.
    @Test func anAppWhoseAnswersFileIsAPipeSaysSoAndEnds() throws {
        let app = try DrivenApp(answersIsThePipe: true)
        #expect(app.hasEnded(within: 5))
        #expect(app.errors.contains("the answers file cannot be written"))
        #expect(app.status == 1)
    }

    // SPEC 23: "A command written wrongly is answered with `error wrong values. Write it as: ` and the command's
    // form from the table below". The table of the spec itself is read, so the two cannot drift apart.
    @Test func everyCommandOfTheSpecsTableAnswersAWrongLineWithItsForm() throws {
        let spec = try String(contentsOf: Self.repository.appendingPathComponent("SPEC.md"), encoding: .utf8)
        let section = try #require(spec.components(separatedBy: "\n| Command | What it does |\n").last)
        let forms = section.split(separator: "\n").dropFirst().prefix { $0.hasPrefix("| `") }.compactMap {
            $0.split(separator: "`", maxSplits: 2, omittingEmptySubsequences: false).dropFirst().first.map(String.init)
        }
        // The row of the gestures holds three forms, and has a test of its own below.
        let built = forms.filter { !$0.hasPrefix("gesture") }
        #expect(built.count == 15, "the table has other rows than this test knows: \(built)")
        let app = try DrivenApp()
        for form in built {
            let word = form.replacingOccurrences(of: "[double] ", with: "").prefix { $0 != " " }
            // A command that takes values is sent without any; one that takes none is sent with one.
            let wrong = form.contains("<") ? String(word) : "\(word) 1"
            #expect(try app.send(wrong) == ["error wrong values. Write it as: \(form)"], "\(wrong)")
        }
        #expect(try app.send("wait") == ["ok"])
    }

    private static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    // SPEC 23, the key names: each name makes its own key, and `enter` is the keypad's key, not the return key.
    @Test func eachKeyNameMakesItsOwnKey() throws {
        func key(_ word: Substring) throws -> DriverKey { try #require(DriverKey(word), "\(word)") }
        for name: Substring in ["enter", "⌤"] {
            #expect(try key(name).code == UInt16(kVK_ANSI_KeypadEnter))
            #expect(try key(name).flags.contains(.numericPad))
        }
        for name: Substring in ["return", "↩"] {
            #expect(try key(name).code == UInt16(kVK_Return))
            #expect(try !key(name).flags.contains(.numericPad))
        }
        for name: Substring in ["esc", "escape", "⎋"] { #expect(try key(name).code == UInt16(kVK_Escape)) }
        #expect(try key("f1").code == UInt16(kVK_F1))
        #expect(try key("f12").code == UInt16(kVK_F12))
        #expect(try key("f1").characters.unicodeScalars.first?.value == UInt32(NSF1FunctionKey))
        #expect(try key("f12").characters.unicodeScalars.first?.value == UInt32(NSF12FunctionKey))
        #expect(try key("⌘⇧f5").flags.isSuperset(of: [.command, .shift, .function]))
        #expect(try key("tab").code == UInt16(kVK_Tab))
        #expect(try key("space").code == UInt16(kVK_Space))
    }

    // A line may end as a tool on another system ends it; quotes around a path are not part of it.
    @Test func lineEndsAndQuotesAreTakenAsMeant() throws {
        let app = try DrivenApp()
        #expect(try app.send("key 2\r") == ["ok"])
        #expect(try app.stats()["theme"] == "light")
        let file = app.folder.appendingPathComponent("a shot.png")
        #expect(try app.send("shot \"\(file.path)\"") == ["ok 1440x1180"])
        #expect(Picture(file: file) != nil)
        #expect(try app.send("window \"mullion demo\"") == ["ok"])
        // The limit is 4,096 bytes of command: a carriage return after them is not one of them.
        let longest = "wait" + String(repeating: " ", count: 4092)
        #expect(longest.utf8.count == 4096)
        #expect(try app.send(longest + "\r") == ["ok"])
        #expect(try app.send(longest) == ["ok"])
        #expect(try app.send(longest + " ") == ["error the command is too long"])
        #expect(try app.send(longest + " \r") == ["error the command is too long"])
        #expect(try app.send("wait") == ["ok"])
    }

    // The keys with a name: `esc` is `escape`, `enter` is the keypad's key, and `f1` to `f12` can be pressed.
    @Test func keysWithANameArePressed() throws {
        let app = try DrivenApp()
        let keys = ["esc", "escape", "enter", "return", "tab", "space", "f1", "f12", "⌘f5", "←", "pagedown"]
        for key in keys { #expect(try app.send("key \(key)") == ["ok"], "key \(key)") }
        #expect(try app.number("keys") == Double(keys.count))
    }

    // "reads commands, one per line": a writer that keeps the pipe open is answered line by line.
    @Test func aWriterThatKeepsThePipeOpenIsAnsweredLineByLine() throws {
        let app = try DrivenApp()
        let answers = try app.sendKeepingThePipeOpen(["key 2", "stats", "key 1", "nonsense", "wait"])
        #expect(
            answers.map { $0.last?.split(separator: " ").first.map(String.init) } == ["ok", "ok", "ok", "error", "ok"])
        #expect(answers[1].last?.contains("theme=light") == true)
        #expect(try app.stats()["theme"] == "dark")
    }

    // Writers that come back to back, none waiting for its answer: no command is lost, and the answers come in
    // the order the commands were written.
    @Test func writersBackToBackLoseNothing() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        for round in 0..<40 { try app.write(["key \(round % 2 == 0 ? 2 : 1)", "stats"]) }
        var themes: [String] = []
        for _ in 0..<40 {
            #expect(try app.answer(to: "key") == ["ok"])
            let stats = try app.answer(to: "stats").last ?? ""
            themes.append(stats.contains("theme=light") ? "light" : stats.contains("theme=dark") ? "dark" : "?")
        }
        #expect(themes == (0..<40).map { $0 % 2 == 0 ? "light" : "dark" })
        #expect(try app.number("keys") == 41)
    }

    // One writer, many lines at once, one of them too long: each gets its answer, in order.
    @Test func manyLinesAtOnceAreEachAnswered() throws {
        let app = try DrivenApp()
        let long = String(repeating: "y", count: 3 * Driver.longestCommand)
        try app.write(["key 2", long, "", "key 1"] + [String](repeating: "wait", count: 600))
        #expect(try app.answer(to: "key 2") == ["ok"])
        #expect(try app.answer(to: "long") == ["error the command is too long"])
        #expect(try app.answer(to: "") == ["error the line is empty"])
        #expect(try app.answer(to: "key 1") == ["ok"])
        for _ in 0..<600 { #expect(try app.answer(to: "wait") == ["ok"]) }
        #expect(try app.stats()["theme"] == "dark")
    }

    // "A command is answered when the app has handled every event it made" (docs/test-driver.md): the system's list of
    // words, which F5 opens in a text and which waits for a person, does not open in a driven window.
    @Test func aKeyThatOpensTheSystemsListOfWordsIsAnswered() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("key tab")
        try app.ok("text \"abc def abc\"")
        for _ in 0..<6 {
            try app.ok("key f5")
            try app.ok("text \"a\"")
        }
        try app.write(["quit"])
        #expect(app.hasEnded(within: 5))
    }

    // What is named after --drive must be a pipe. Anything else is said on the error output, and the app ends.
    @Test func anAppStartedOnWhatIsNoPipeSaysSoAndEnds() throws {
        let app = try DrivenApp(pipeIsAFile: true)
        #expect(app.hasEnded(within: 5))
        // "the app says so on its error output, writes nothing to the answers file, and ends with a status that is
        // not 0".
        #expect(app.errors.contains("the pipe cannot be read"))
        #expect(app.status == 1)
        #expect(app.allAnswers.isEmpty)
    }

    // The tests work the demo built with them, never one left by another build.
    @Test func theDemoStartedIsTheOneBuiltBesideTheTests() {
        let beside = try? FileManager.default.contentsOfDirectory(atPath: DrivenApp.products.path)
        #expect(beside?.contains { $0.hasSuffix(".xctest") } == true)
        #expect(beside?.contains("demo") == true)
    }

    // The driver needs both of its files. With one of them the app does not start as if nothing was asked.
    @Test func anAppStartedWithThePipeButNoAnswersFileSaysSoAndEnds() throws {
        let app = try DrivenApp(namesAnswers: false)
        #expect(app.hasEnded(within: 5))
        #expect(app.errors.contains("--drive <pipe> --answers <file>"))
        #expect(app.status == 1)
    }

    @Test func anAppStartedWithTheAnswersFileButNoPipeSaysSoAndEnds() throws {
        let app = try DrivenApp(namesPipe: false)
        #expect(app.hasEnded(within: 5))
        #expect(app.errors.contains("--drive <pipe> --answers <file>"))
        #expect(app.status == 1)
        #expect(app.allAnswers.isEmpty)
    }

    // The cutting of the pipe's bytes into lines, on its own.
    @Test func bytesFromThePipeAreCutIntoLinesOfALimitedLength() {
        var lines = CommandLines(longest: 8)
        #expect(lines.take(Array("wait\nke".utf8)) == ["wait"])
        #expect(lines.take(Array("y 1\n\nstats\n".utf8)) == ["key 1", "", "stats"])
        // A line over the limit comes out once, as nil, and the rest of it is let go.
        #expect(lines.take(Array("123456789abcdef".utf8)) == [nil])
        #expect(lines.take(Array("more of it\nwait\n".utf8)) == ["wait"])
        #expect(lines.take([]) == [])
        // A carriage return before the line's end is not part of the line, and does not count toward the limit.
        #expect(lines.take(Array("12345678\r\n123456789\r\n\r\n".utf8)) == ["12345678", nil, ""])
        // Bytes that are no text become a line all the same, and never trap. The limit counts the bytes as they
        // came: eight of them are a line, though as text they are three times as long.
        #expect(lines.take([0xff, 0xfe, 0x0a]).count == 1)
        #expect(lines.take(Array(repeating: 0xff, count: 8) + [0x0a]) == [String(repeating: "\u{FFFD}", count: 8)])
        #expect(lines.take(Array(repeating: 0xff, count: 9) + [0x0a]) == [nil])
    }

    // "Many writers, one after another": each send opens the pipe, writes one line and closes it.
    @Test func manyWritersOneAfterAnotherAreAnsweredInOrder() throws {
        let app = try DrivenApp()
        for round in 1...20 {
            try app.ok("key \(round % 2 == 0 ? 1 : 2)")
            #expect(try app.stats()["theme"] == (round % 2 == 0 ? "dark" : "light"))
        }
        #expect(try app.number("keys") == 20)
    }

    /// The process the system holds in front, asked of the system's own tool: this process turns no run loop, so
    /// what AppKit knows of other apps here may be old.
    private func appInFront() throws -> Int32 {
        let front = try runTool("/usr/bin/lsappinfo", ["front"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        let told = try runTool("/usr/bin/lsappinfo", ["info", "-only", "pid", front]).output
        // The tool writes `pid = <number>`. Only the digits right after that are the number.
        let number = told.range(of: "pid = ").map { told[$0.upperBound...].prefix(while: \.isNumber) }
        return try #require(number.flatMap { Int32($0) }, "no app is in front: \(front) \(told)")
    }

    /// Seconds after which the system has long decided whether a started app goes in front (measured: 0.5).
    private let startIsOver = 3.0

    // "Out of sight": shown below the desktop, no Dock icon, no focus taken, and still it takes events.
    @Test func aDrivenAppIsOutOfSightAndTakesNoFocus() throws {
        let started = Date()
        let app = try DrivenApp()
        func isOutOfSight() throws {
            let stats = try app.stats()
            #expect(stats["below-desktop"] == "true")
            #expect(stats["dock"] == "false")
            #expect(stats["active"] == "false")
            #expect(stats["key-window"] == "false")
            // And from outside the app: the system does not hold it in front.
            #expect(try appInFront() != app.processIdentifier)
        }
        try isOutOfSight()
        // And it stays so while it is worked: input takes no focus and brings nothing to the front.
        for command in [
            "click 300 400", "double click 300 400", "key 2", "drag 300 400 340 440", "scroll 0 -12", "wait",
        ] {
            try app.ok(command)
            try isOutOfSight()
        }
        // The system puts a freshly started app in front some time after its start, not at once. So the test
        // keeps looking until that time is well over.
        while Date() < started.addingTimeInterval(startIsOver) {
            try app.ok("click 300 400")
            try isOutOfSight()
        }
    }

    // "It never moves the real pointer": after a click and a drag the real pointer is not where they went.
    @Test func theRealPointerIsNotMoved() throws {
        let app = try DrivenApp()
        // Two places, so that the real pointer cannot happen to rest on both.
        for place in ["311 207", "523 419"] {
            try app.ok("click \(place)")
            let end = place.replacingOccurrences(of: " ", with: ",")
            #expect(try app.stats()["pointer"] != end)
            try app.ok("drag 20 20 \(place)")
            #expect(try app.stats()["pointer"] != end)
        }
    }

    // SPEC 23: "Points are counted from the top left corner of the window's content, in a right-to-left window too".
    @Test(arguments: [[], ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"]])
    func aClickLandsWhereTheTreeSaysTheThingIs(_ arguments: [String]) throws {
        let app = try DrivenApp(arguments)
        try app.ok("key 1")
        let light = try #require(try app.tree().first { $0.name == "light" })
        let box = try #require(light.box)
        try app.ok("click \(Int(box.midX)) \(Int(box.midY))")
        #expect(try app.stats()["theme"] == "light")
        // One point above the row belongs to the row before it.
        try app.ok("click \(Int(box.midX)) \(Int(box.minY) - 1)")
        #expect(try app.stats()["theme"] == "dark")
        let stats = try app.stats()
        #expect(stats["down"] == "2")
        #expect(stats["up"] == "2")
    }

    // "Every line gets exactly one answer." The system's own menu of a text that is typed in runs a loop of its own
    // until a person closes it. A driven app closes it at once and says so, and goes on.
    @Test func theSystemsOwnMenuOfATextIsClosedAndAnsweredAsAnError() throws {
        let app = try DrivenApp(["--page", "fields"])
        func middle(of name: String) throws -> String {
            let field = try app.tree().first { $0.name == name && $0.role.hasPrefix("AXText") }
            let box = try #require(field?.box)
            return "\(Int(box.midX)) \(Int(box.midY))"
        }
        for name in ["Notes", "Filled"] {
            // Without the keyboard the part is drawn by the kit, and has no menu.
            try app.ok("click \(middle(of: name)) right")
            try app.ok("click \(middle(of: name))")
            // With it, its box is the line that is typed in.
            let place = try middle(of: name)
            for line in ["click \(place) right", "click \(place) ⌃", "drag \(place) \(place) ⌃", "key ⌃return"] {
                #expect(try app.send(line) == [Driver.systemMenu], "\(name): \(line)")
            }
            // SPEC 7: "open the menu for this" is the command of that key, and does the same from command search.
            try app.ok("key ⇧⌘p")
            try app.ok("text \"open the menu for\"")
            #expect(try app.send("key return") == [Driver.systemMenu], "\(name): command search")
            // What follows is answered as itself, once, and typing goes on.
            try app.ok("key a")
            try app.ok("wait")
        }
        try app.ok("quit")
        #expect(app.hasEnded(within: 10))
    }

    @Test func clicksKeysDragsAndScrollsArriveAsEvents() throws {
        let app = try DrivenApp()
        try app.ok("click 300 400")
        try app.ok("double click 300 400")
        try app.ok("click 300 400 right")
        try app.ok("click 300 400 ⌘⇧")
        try app.ok("drag 300 400 340 440")
        try app.ok("scroll 0 -12")
        try app.ok("key ⌘k")
        try app.ok("key space")
        try app.ok("key ⇧←")
        let stats = try app.stats()
        // One click, a double click (two presses), one with held keys, and the press of the drag.
        #expect(stats["down"] == "5")
        #expect(stats["up"] == "5")
        #expect(stats["right"] == "1")
        #expect(stats["dragged"] == "8")
        // A scroll comes with its phases: it begins, it moves, it ends.
        #expect(stats["scroll"] == "3")
        // ⌘K is offered to the menu bar first; no menu has it, so it reaches the page like the other two.
        #expect(stats["keys"] == "3")
        // None of it is one of the page's own keys or on a row: the theme did not change.
        #expect(stats["theme"] == (try DrivenApp().stats()["theme"]))
    }

    @Test func aShotIsAPNGOfTheContentAtScaleTwo() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        let file = app.folder.appendingPathComponent("shot.png")
        // The whole window as Mullion draws it: 720 by 590 points, its title bar included.
        #expect(try app.send("shot \(file.path)") == ["ok 1440x1180"])
        let picture = try #require(Picture(file: file))
        #expect(picture.width == 1440)
        #expect(picture.height == 1180)
        // The title bar is on `color.card`, and under it is the window colour of the dark theme, exactly.
        #expect(picture.pixel(4, 4) == [0x15, 0x15, 0x15, 0xff])
        #expect(picture.pixel(4, 70) == [0x0e, 0x0e, 0x0e, 0xff])
        // "In sRGB": the accent's bytes are the token's own. In the display's colours they would be others; a
        // grey would not show the difference.
        let swatch = try #require(try app.tree().first { $0.name == "color.accent" }?.box)
        #expect(picture.pixel(Int(swatch.minX * 2) + 8, Int(swatch.midY * 2)) == [0xc6, 0xff, 0x00, 0xff])
        #expect(try app.send("shot /nowhere/at/all.png").last?.hasPrefix("error ") == true)
    }

    @Test func theTreeGivesRoleNameValueStateAndPlaceOneElementALine() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        let lines = try app.ok("tree")
        #expect(lines.last == "ok")
        #expect(lines.first?.hasPrefix("AXWindow") == true)
        #expect(lines.contains("    AXHeading \"tokens\" value=\"1\" at 12,42 348x28"))
        // An option is as wide as its mark and its name; the group is as wide as its widest option.
        #expect(lines.contains("    AXRadioGroup \"theme\" at 12,78 133x120"))
        #expect(lines.contains("      AXRadioButton \"dark\" value=\"1 of 5, selected\" selected at 12,78 47x24"))
        #expect(lines.contains("      AXRadioButton \"light\" value=\"2 of 5, not selected\" at 12,102 53x24"))
        #expect(lines.contains("    AXCheckBox/AXSwitch \"more contrast\" value=\"off\" at 12,215 148x24"))
        #expect(lines.contains("    AXStaticText \"color.bg\" value=\"#0e0e0e\" at 364,78 344x24"))
        // Indented by depth: the page is inside the window, its items inside the page.
        let tree = try app.tree()
        let page = try #require(tree.first { $0.role == "AXGroup" && $0.name == "mullion demo" })
        #expect(page.depth == 1)
        #expect(page.states.contains("focused"))
        #expect(tree.filter { $0.role == "AXStaticText" }.allSatisfy { $0.depth == 2 })
    }

    // A command sent before the window was first laid out finds everything in its place all the same.
    @Test func theFirstCommandAfterStartFindsThePageLaidOut() throws {
        for _ in 0..<5 {
            let app = try DrivenApp()
            let tree = try app.tree()
            #expect(tree.filter { $0.role == "AXRadioButton" }.count == 5)
            #expect(tree.filter { $0.role == "AXRadioButton" }.allSatisfy { $0.box != nil })
        }
    }

    // `wait` "answers once every value change has been drawn".
    @Test func waitAnswersWhenEverythingIsDrawn() throws {
        let app = try DrivenApp()
        for key in ["2", "1", "3", "4"] {
            try app.ok("key \(key)")
            try app.ok("wait")
            #expect(try app.stats()["drawn"] == "true")
        }
    }

    // A name or a value can never end its line or pass for the answer's last line.
    @Test func namesAndValuesInTheTreeAreWrittenSoThatALineStaysALine() throws {
        let odd = "next\u{85}line, line\u{2028}end, part\u{2029}end, up\u{B}tab, form\u{C}feed, nought\u{0}"
        for text in ["plain", "say \"hello\"", "two\nlines", "ok", "a\\b", "\r\nok\n", "ends with \\", "", odd] {
            let written = Driver.escaped(text)
            #expect(written.unicodeScalars.allSatisfy { $0 == " " || !$0.properties.isWhitespace && $0.value >= 32 })
            let line = try #require(TreeLine("    AXStaticText \"\(written)\" value=\"\(written)\" focused at 1,2 3x4"))
            #expect(line.name == text)
            #expect(line.value == text)
            #expect(line.states == ["focused"])
            #expect(line.box == CGRect(x: 1, y: 2, width: 3, height: 4))
        }
    }

    // SPEC 23: "`gesture magnify <amount> <x> <y>`, `gesture smart <x> <y>`, `gesture swipe <left, right, up or down>`: a
    // trackpad gesture. It enters at Mullion's own input layer, one step below the system's event". A line
    // written wrongly is answered with the three forms of the table's row.
    @Test func aGestureIsAnsweredAndAWrongOneWithItsForms() throws {
        let spec = try String(contentsOf: Self.repository.appendingPathComponent("SPEC.md"), encoding: .utf8)
        let row = try #require(spec.split(separator: "\n").first { $0.hasPrefix("| `gesture magnify") })
        let forms = row.split(separator: "|")[0].split(separator: "`").filter { $0.hasPrefix("gesture") }
        #expect(forms.count == 3)
        let use = "error wrong values. Write it as: \(forms[0]), \(forms[1]) or \(forms[2])"
        let app = try DrivenApp(["--page", "own", "--still"])
        try app.ok("wait")
        for wrong in [
            "gesture", "gesture magnify", "gesture magnify 0.2 10", "gesture magnify much 10 10", "gesture smart 10",
            "gesture swipe", "gesture swipe across", "gesture swipe left now", "gesture turn 1 2",
            "gesture magnify 99999999 10 10",
        ] {
            #expect(try app.send(wrong) == [use], "\(wrong)")
        }
        for right in ["gesture magnify 0.2 100 150", "gesture smart 100 150", "gesture swipe left", "gesture swipe up"]
        {
            #expect(try app.send(right) == ["ok"], "\(right)")
        }
    }

    @Test func quitEndsTheApp() throws {
        let app = try DrivenApp()
        try app.ok("quit")
        #expect(app.hasEnded(within: 5))
    }

    // SPEC 23: "`quit` Ends the app, as its Quit command does." "`quit` is the last line that is answered: the app
    // ends with it." "After an error the app goes on." While a dialog is open the Quit command does not end the
    // app, so `quit` is not answered `ok`: it says what stood in the way, and a later `quit` ends the app.
    @Test func quitWhileADialogIsOpenSaysTheAppGoesOn() throws {
        let app = try DrivenApp(["--page", "messages"])
        try app.ok("click 83 534")
        #expect(try app.tree().contains { $0.role == "AXSheet" || $0.name.hasPrefix("Remove every clip") })
        let said = try app.send("quit")
        #expect(said.last?.hasPrefix("error the app did not quit") == true)
        #expect(!app.hasEnded(within: 1))
        try app.ok("key escape")
        try app.ok("quit")
        #expect(app.hasEnded(within: 5))
    }
}
