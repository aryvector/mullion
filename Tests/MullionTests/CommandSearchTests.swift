import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Command search": "One key opens a field over the window. Typing filters every command by name;
// the letters that matched are marked. Each row shows the name, its group and its key. Return runs the first or
// the selected row. Escape closes. Commands that cannot run now are listed last, dimmed, with the reason in
// their hint. … An app can add sources: rows with a name, a group and an action, listed under the commands, such
// as help pages."

@MainActor @Suite struct CommandSearches {
    let look: Look
    static let key = Key("p", [.command, .shift])

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(
        _ commands: @escaping @MainActor () -> [Command], rows: @escaping @MainActor () -> [SearchRow] = { [] },
        @Parts _ parts: () -> [any Part]
    ) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.commands = CommandBook(rows: rows, commands)
        surface.history = History(.builtIn)
        surface.adopt(Column(parts).padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    @discardableResult private func open(_ surface: Surface) throws -> CommandSearchNode {
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        return try #require(surface.overlay as? CommandSearchNode)
    }

    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// The app's own commands, without the library's: three that can run and one that cannot.
    private func clips(_ ran: @escaping @MainActor (String) -> Void) -> @MainActor () -> [Command] {
        {
            [
                Command("clip.split", name: "Split clip", key: Key("k")) { ran("split") },
                Command("clip.slip", name: "Slip clip") { ran("slip") },
                Command(
                    "clip.paste", name: "Paste clip", hint: "Copy a clip first.", when: Reading(false)
                ) { ran("paste") },
                Command("file.export", name: "Export", key: .command("e")) { ran("export") },
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
    }

    // SPEC 7: "A renamed or rebound command still does what it did", in the field of command search too: undo, redo and
    // select all on keys without ⌘, which the menu bar may never be offered, work on the text typed there. The window's
    // own step behind the search is not reached.
    @Test func undoRedoAndSelectAllOnOtherKeysWorkOnTheTextOfTheSearch() throws {
        let made = Value(0)
        let (undo, redo, all) = (Key.function(5), Key.function(6), Key("j", .control))
        let commands: @MainActor () -> [Command] = {
            [
                Command("clip.add", name: "Add clip", key: Key("k")) { made.value += 1 },
                .standard(Standard.undo, keys: [undo]), .standard(Standard.redo, keys: [redo]),
                .standard(Standard.selectAll, keys: [all]),
            ]
        }
        let surface = show(commands) { Text("clips") }
        surface.keyPressed(Key("k"))
        #expect(made.value == 1)
        try open(surface)
        #expect(surface.keyPressed(undo) && made.value == 1)
        try type("one", into: surface)
        let editor = try #require(surface.editor)
        #expect(surface.keyPressed(all) && editor.selectedRange() == NSRange(location: 0, length: 3))
        #expect(surface.keyPressed(undo) && editor.string.isEmpty)
        #expect(surface.keyPressed(redo) && editor.string == "one")
        #expect(surface.keyPressed(undo) && surface.keyPressed(undo) && editor.string.isEmpty)
        #expect(made.value == 1 && surface.overlay is CommandSearchNode)
    }

    // CONTROLS, "Search field": a text field, with "the system's own editing keys". ⌘ with an arrow is one: it goes to
    // the end of the line that the arrow names, and selects on the way with shift.
    @Test func theTextViewsKeysWithCommandWorkInItsField() throws {
        let surface = show(clips { _ in }) { Button("Other") {} }
        try open(surface)
        try type("abcd", into: surface)
        let editor = try #require(surface.editor)
        for (key, code, held, there) in [
            (NSLeftArrowFunctionKey, 123, NSEvent.ModifierFlags.command, NSRange(location: 0, length: 0)),
            (NSRightArrowFunctionKey, 124, .command, NSRange(location: 4, length: 0)),
            (NSLeftArrowFunctionKey, 123, [.command, .shift], NSRange(location: 0, length: 2)),
        ] {
            editor.setSelectedRange(NSRange(location: 2, length: 0))
            let sign = String(Character(try #require(UnicodeScalar(key))))
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: held.union([.function, .numericPad]), timestamp: 0,
                windowNumber: 0, context: nil, characters: sign, charactersIgnoringModifiers: sign, isARepeat: false,
                keyCode: UInt16(code))
            editor.keyDown(with: try #require(event))
            #expect(editor.selectedRange() == there)
        }
    }

    @Test func itsKeyOpensAFieldOverTheWindowAndEscapeClosesIt() throws {
        // The key is that of the library's own command: where an app took the command away, nothing opens.
        let without = show(clips { _ in }) { Button("Other") {} }
        #expect(!without.keyPressed(Self.key) && without.overlay == nil)
        let one: @MainActor () -> [Command] = { [Command("clip.split", name: "Split clip") {}] }
        let surface = show(one) { Button("Other") {} }
        surface.keyPressed(.tab)
        let before = try #require(surface.focused)
        #expect(surface.keyPressed(Self.key))
        surface.layoutSubtreeIfNeeded()
        let search = try #require(surface.overlay as? CommandSearchNode)
        // The keyboard is in the field, and the field lies over the window, inside it.
        #expect(surface.editing != nil && surface.editing?.parent === search)
        #expect(surface.bounds.contains(search.frame))
        #expect(surface.keyPressed(.escape))
        #expect(surface.overlay == nil && surface.editor == nil && surface.focused === before)
    }

    @Test func typingFiltersEveryCommandByNameAndMarksTheLettersThatMatched() throws {
        let surface = show(clips { _ in }) { Text("clips") }
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        let search = try #require(surface.overlay as? CommandSearchNode)
        #expect(search.found.map(\.name) == ["Split clip", "Slip clip", "Export", "Paste clip"])
        try type("sl", into: surface)
        // "Slip clip" starts with the letters, so it is first; the other two hold them apart, in order.
        #expect(search.found.map(\.name) == ["Slip clip", "Split clip", "Paste clip"])
        #expect(search.found.map(\.marks) == [[0, 1], [0, 2], [2, 7]])
        try type("x", into: surface)
        #expect(search.found.isEmpty)
        // Capitals and small letters are one letter to the search.
        surface.editor?.string = ""
        try type("EXP", into: surface)
        #expect(search.found.map(\.name) == ["Export"] && search.found.first?.marks == [0, 1, 2])
    }

    @Test func eachRowSaysItsNameItsGroupAndItsKey() throws {
        let surface = show(clips { _ in }) { Text("clips") }
        let search = try open(surface)
        let rows = search.rows.items
        #expect(rows.map(\.name) == ["Split clip", "Slip clip", "Export", "Paste clip"])
        #expect(rows.map(\.value) == ["clip, K", "clip", "File, command E", "clip"])
        guard case .row(place: 2, count: 4, selected: false, of: "Commands", in: .list) = rows[2].role else {
            Issue.record("a row does not say its place in the list of commands")
            return
        }
    }

    @Test func returnRunsTheFirstRowOrTheSelectedOneAndClosesTheField() throws {
        var ran: [String] = []
        let surface = show(clips { ran.append($0) }) { Text("clips") }
        try open(surface)
        try type("clip", into: surface)
        #expect(surface.keyPressed(.return) && ran == ["split"] && surface.overlay == nil)
        let search = try open(surface)
        #expect(surface.keyPressed(.down) && surface.keyPressed(.down) && surface.keyPressed(.up))
        #expect(search.lit == 1)
        #expect(surface.keyPressed(.return) && ran == ["split", "slip"] && surface.overlay == nil)
        // A click on a row runs it too; a press beside the field closes it and runs nothing.
        let again = try open(surface)
        let row = again.rows.items[2].box.offsetBy(dx: again.rows.frame.minX, dy: again.rows.frame.minY)
        surface.pointerDown(at: CGPoint(x: row.midX, y: row.midY))
        surface.pointerUp(at: CGPoint(x: row.midX, y: row.midY))
        #expect(ran == ["split", "slip", "export"] && surface.overlay == nil)
        try open(surface)
        surface.pointerDown(at: CGPoint(x: 5, y: 495))
        #expect(ran.count == 3 && surface.overlay == nil)
    }

    // SPEC 4: a drawn window has "the same keys and the same menu commands: … minimise, zoom, full screen", and
    // the menu "window (minimise, zoom, the open windows)"; SPEC 7: "typing filters every command by name".
    // The three are commands of the window: search finds them, and each runs in the window it is asked in.
    @Test func minimiseZoomAndFullScreenAreFoundAndRunInTheirWindow() throws {
        let book = CommandBook { [] }
        let names = Dictionary(uniqueKeysWithValues: book.all.map { ($0.id, $0.name) })
        #expect(names["window.minimise"] == "Minimise" && names["window.zoom"] == "Zoom")
        #expect(names["window.fullScreen"] == "Enter or Exit Full Screen")
        #expect(book.keys(of: "window.minimise") == [.command("m")])
        let host = WindowHost(
            Window("w", width: 400, height: 300) { Button("in the window") {} }, look: look, undo: .builtIn,
            driven: false, kept: nil
        ) { $0.commands = book }
        host.show(driven: true)
        defer { host.window.close() }
        let before = host.window.frame
        try open(host.surface)
        try type("zoom", into: host.surface)
        #expect(host.surface.keyPressed(.return))
        #expect(host.window.frame != before)
    }

    // CONTROLS, "Command search": "Return runs the first or the selected row", also a command of the system's
    // chain, as undo and select all are. SPEC 7, the order a key is offered in: "3. The window. 4. The app."
    // Such a command runs in the window it was asked in, which need not be the one in front: each of two
    // windows takes back its own last command, and select all goes to the part that had the keyboard there.
    @Test func aCommandOfTheSystemsChainRunsInTheWindowItWasAskedIn() throws {
        func window(_ tasks: ListValue<String>, _ chosen: Value<IndexSet>) -> (Surface, NSWindow) {
            let commands: @MainActor () -> [Command] = {
                [Command("task.add", name: "Add task", key: .command("n")) { tasks.append("build") }]
            }
            let surface = show(commands) { List(tasks, selected: chosen, named: "Tasks", row: { Text($0) }) }
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.contentView = surface
            return (surface, window)
        }
        func ask(_ name: String, in surface: Surface) throws {
            try open(surface)
            try type(name, into: surface)
            #expect(surface.keyPressed(.return) && surface.overlay == nil, "\(name) did not run")
        }
        let (behind, inFront) = (ListValue(["write"]), ListValue(["measure"]))
        let (chosenBehind, chosenInFront) = (Value(IndexSet()), Value(IndexSet()))
        let (back, backWindow) = window(behind, chosenBehind)
        // The window that was made last is the later one in the app's list of windows.
        let (front, frontWindow) = window(inFront, chosenInFront)
        #expect(back.keyPressed(.command("n")) && front.keyPressed(.command("n")))
        #expect(behind.rows.count == 2 && inFront.rows.count == 2)
        try ask("undo", in: back)
        #expect(behind.rows == ["write"] && inFront.rows.count == 2)
        try ask("redo", in: back)
        #expect(behind.rows.count == 2 && inFront.rows.count == 2)
        try ask("undo", in: front)
        #expect(inFront.rows == ["measure"] && behind.rows.count == 2)
        // The list of the window behind has the keyboard there, and gets it back when the field closes.
        #expect(back.keyPressed(.tab))
        try ask("select all", in: back)
        #expect(chosenBehind.value == IndexSet(0..<2) && chosenInFront.value.isEmpty)
        withExtendedLifetime((backWindow, frontWindow)) {}
    }

    // CONTROLS, "Command search": "Return runs the first or the selected row." SPEC 6: "A text field has its own
    // undo while you type in it." A command is run where it was listed: "undo", listed by the window's step
    // while a text field had the keyboard behind the search, takes that step back, and the field's own undo,
    // emptied when the field took the keyboard again, is not the one asked.
    @Test func undoAskedWhileAFieldHadTheKeyboardTakesBackTheWindowsStep() throws {
        let tasks = ListValue(["write"])
        let commands: @MainActor () -> [Command] = {
            [Command("task.add", name: "Add task", key: .command("n")) { tasks.append("build") }]
        }
        let surface = show(commands) { TextField("new task", text: Value("")) }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        #expect(surface.keyPressed(.command("n")) && tasks.rows == ["write", "build"])
        #expect(surface.keyPressed(.tab))
        #expect(window.firstResponder === surface.editor)
        try open(surface)
        try type("undo", into: surface)
        #expect(surface.keyPressed(.return) && surface.overlay == nil)
        #expect(tasks.rows == ["write"])
        withExtendedLifetime(window) {}
    }

    // SPEC 6: "A text field has its own undo while you type in it." With nothing typed it has no step: the undo
    // key then takes back the window's step, as "undo" of command search does.
    @Test func theUndoKeyInAFieldWithNothingTypedTakesBackTheWindowsStep() throws {
        let tasks = ListValue(["write"])
        let commands: @MainActor () -> [Command] = {
            [Command("task.add", name: "Add task", key: .command("n")) { tasks.append("build") }]
        }
        let surface = show(commands) { TextField("new task", text: Value("")) }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        #expect(surface.keyPressed(.command("n")) && tasks.rows == ["write", "build"])
        #expect(surface.keyPressed(.tab))
        #expect(window.firstResponder === surface.editor)
        #expect(surface.keyPressed(.command("z")))
        #expect(tasks.rows == ["write"])
        // Once something is typed, the key is the field's: it takes back the typing, not the window's step.
        #expect(surface.keyPressed(.command("n")) && tasks.rows == ["write", "build"])
        let editor = try #require(surface.editor)
        editor.insertText("x", replacementRange: editor.selectedRange())
        #expect(!surface.keyPressed(.command("z")))
        #expect(tasks.rows == ["write", "build"])
        withExtendedLifetime(window) {}
    }

    // CONTROLS, "Search field": "Spoken: 'search commands, search field', and the number of results when it
    // changes." Command search is such a field: what it finds is said as it is typed in.
    @Test func theNumberOfCommandsFoundIsSaidWhenItChanges() throws {
        let surface = show(clips { _ in }) { Text("clips") }
        let search = try open(surface)
        try type("s", into: surface)
        #expect(search.found.count == 3 && surface.said == "3 results")
        try type("x", into: surface)
        #expect(search.found.isEmpty && surface.said == "0 results")
    }

    @Test func commandsThatCannotRunAreLastAndOffAndTheirHintGivesTheReason() throws {
        var ran: [String] = []
        let surface = show(clips { ran.append($0) }) { Text("clips") }
        let search = try open(surface)
        try type("clip", into: surface)
        #expect(search.found.map(\.name) == ["Split clip", "Slip clip", "Paste clip"])
        #expect(search.rows.items.map(\.isOff) == [false, false, true])
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        // The line under the rows holds the hint of the row the keys are on.
        #expect(search.rows.hint == "Copy a clip first." && surface.said == "Paste clip, Copy a clip first.")
        #expect(surface.keyPressed(.return) && ran.isEmpty && surface.overlay === search)
    }

    // docs/commands.md: "With `listedAs` command search still finds them, under those that can run and without their key".
    // "Choosing one closes the search, runs `showing` and then the command. One that is off by then does not run, and the
    // hint says why."
    @Test func aHiddenCommandIsFoundWithWhereItIsAndLeadsThere() throws {
        let (isSimple, hasCurve, isAway) = (Value(true), Value(false), Value(false))
        var ran: [String] = []
        func comeBack() {
            ran.append("shown")
            isSimple.value = isAway.value
        }
        let commands: @MainActor () -> [Command] = {
            clips { ran.append($0) }() + [
                Command("curve.add", name: "Add to clip", key: Key("a"), hint: "A new point.") { ran.append("add") },
                Command(
                    "curve.clear", name: "Clear the clip", offHint: "There is no curve.", when: hasCurve.map { $0 }
                ) { ran.append("clear") },
                Command("curve.old", name: "Old clip", listed: false) { ran.append("old") },
                Command("other.gone", name: "Gone clip") { ran.append("gone") },
                Command.hide(while: isSimple.map { $0 }, listedAs: "in the full app", showing: comeBack) {
                    $0.hasPrefix("curve.")
                },
                Command.hide(while: isSimple.map { $0 }) { $0.hasPrefix("other.") },
            ]
        }
        let page: @MainActor () -> [SearchRow] = { [SearchRow("Clip page", group: "Help") { ran.append("page") }] }
        let surface = show(commands, rows: page) { Text("clips") }
        let book = try #require(surface.commands)
        func search(_ text: String) throws -> CommandSearchNode {
            let search = try open(surface)
            try type(text, into: surface)
            return search
        }
        let all = try search("clip")
        #expect(
            all.found.map(\.name) == [
                "Split clip", "Slip clip", "Add to clip", "Clear the clip", "Paste clip", "Clip page",
            ])
        #expect(all.found[2].groupShown == look.shown("in the full app") && all.found[2].key == nil)
        #expect(all.rows.items.map(\.isOff).prefix(6) == [false, false, false, false, true, false])
        #expect(all.rows.items[2].value == "in the full app" && book.find("curve.add") == nil)
        surface.closeOverlay()

        // The way first, the command once.
        _ = try search("add to clip")
        #expect(surface.keyPressed(.return) && ran == ["shown", "add"] && surface.overlay == nil && !isSimple.value)
        let back = try search("add to clip")
        #expect(back.found[0].key == Key("a") && back.found[0].groupShown != look.shown("in the full app"))
        surface.closeOverlay()

        // One that is off once it is back does nothing and says why, by a key and by a click.
        for isClicked in [false, true] {
            (isSimple.value, ran) = (true, [])
            let search = try search("clear")
            if isClicked { search.rows.items[0].press?() } else { surface.keyPressed(.return) }
            #expect(ran == ["shown"] && surface.toldNow?.line == "There is no curve." && surface.overlay == nil)
        }
        surface.keyPressed(.escape)
        #expect(surface.refused == nil)
        // It is asked after `showing`.
        (isSimple.value, hasCurve.value, ran) = (true, true, [])
        _ = try search("clear")
        #expect(surface.keyPressed(.return) && ran == ["shown", "clear"])

        // The way leads nowhere: the command stays hidden and does not run.
        (isSimple.value, isAway.value, ran) = (true, true, [])
        _ = try search("add to clip")
        #expect(surface.keyPressed(.return) && ran == ["shown"] && surface.refused == nil)
    }

    // SPEC 5: "Nothing ever overlaps or is cut without a way to reach it". A reason longer than the line under
    // the rows is not cut with "…": it takes as many lines as it needs, all inside the search, and the rows
    // above it stay where they were.
    @Test func aReasonLongerThanItsLineIsShownWholeOnMoreLines() throws {
        let reason =
            "The system zooms only a window it resizes, and it does not resize a window worked by the test driver. "
            + "Switch to a theme with the drawn frame to zoom it."
        let commands: @MainActor () -> [Command] = {
            [Command("wide", name: "Widen", offHint: reason, when: Reading(false)) {}]
        }
        let surface = show(commands) { Text("wide") }
        // As wide as the window of the demo's page `hello`: there the window holds the search's width.
        surface.setFrameSize(CGSize(width: 360, height: 300))
        let search = try open(surface)
        try type("widen", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(search.rows.hint == reason)
        // At the theme's size, then at the largest step of the text size: the lines are broken again.
        for step in [nil, look.theme.textSteps.indices.last] {
            if let step {
                look.setTextStep(step)
                surface.layoutSubtreeIfNeeded()
            }
            let tape = Tape()
            let painter = Painter(onto: tape, theme: look.theme, scale: 2, fonts: look.fonts)
            search.rows.draw(painter)
            let drawn: [(text: String, y: Double)] = tape.marks.compactMap {
                if case .text(let text, _, let at, _) = $0 { return (text, at.y) }
                return nil
            }
            // What is drawn in the box the tree gives the reason, under the rows.
            let under = try #require(search.rows.items.first { $0.name == reason }?.box.minY)
            let lines = drawn.filter { $0.y > under }
            let room = search.rows.frame.width - 2 * look.theme[.space4]
            #expect(lines.count > 1, "the reason is drawn on \(lines.count) line")
            #expect(lines.map(\.text).joined(separator: " ") == reason)
            #expect(!lines.contains { $0.text.contains(Words.cutMark) })
            let wide = lines.map { painter.width(of: $0.text, size: .textSmall) }
            #expect(wide.allSatisfy { $0 <= room }, "lines \(wide) wider than \(room), step \(step ?? -1)")
            #expect(lines.allSatisfy { $0.y < search.rows.frame.height }, "a line is drawn below the search's rows")
            #expect(surface.bounds.contains(search.frame))
        }
    }

    // SPEC 5, as built: in a right-to-left window "a text … stand[s] at the mirrored place", as a wrapped text's
    // lines start at the right. The reason under the rows wraps there too, each line from the right edge, and is
    // whole in the tree.
    @Test func aReasonOnMoreLinesStartsEachLineAtTheRightInARightToLeftWindow() throws {
        let reason = Words.zoomOff
        let commands: @MainActor () -> [Command] = {
            [Command("wide", name: "Widen", offHint: reason, when: Reading(false)) {}]
        }
        let surface = show(commands) { Text("wide") }
        surface.mirrored = true
        surface.setFrameSize(CGSize(width: 360, height: 300))
        let search = try open(surface)
        try type("widen", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(search.rows.isTurned && search.rows.hint == reason)
        let box = try #require(search.rows.items.first { $0.name == reason }?.box)
        #expect(surface.bounds.contains(search.rows.onSurface(box)))
        // Drawn as the surface draws a part that is turned round: about its own middle.
        let tape = Tape()
        var painter = Painter(onto: tape, theme: look.theme, scale: 2, fonts: look.fonts)
        painter.isRightToLeft = true
        painter.flip = search.rows.frame.width
        search.rows.draw(painter)
        let lines: [(text: String, x: Double)] = tape.marks.compactMap {
            if case .text(let text, _, let at, _) = $0, at.y > box.minY { return (text, at.x) }
            return nil
        }
        #expect(lines.count > 1 && lines.map(\.text).joined(separator: " ") == reason)
        // Each line ends at the right edge less the search's side, on a whole pixel; the short last one leaves
        // its room at the left.
        let end = search.rows.frame.width - look.theme[.space4]
        for line in lines {
            let right = line.x + painter.width(of: line.text, size: .textSmall)
            #expect(abs(right - end) <= 0.5, "\(line.text) ends at \(right), not at \(end)")
        }
        let last = try #require(lines.last)
        #expect(last.x > look.theme[.space4] + 1, "the last line starts at the left edge")
    }

    // SPEC 4: a window is "never under its content's smallest size. When the content's smallest size grows … the
    // window grows with it." SPEC 5: "Nothing ever overlaps or is cut without a way to reach it." A main window
    // that holds one label and was given no height is lower than the search's field and the line under its rows.
    // While the search is open the window holds them, with the library's longest reason, at the theme's size
    // and at the largest text step, and it goes back to its size when the search closes.
    @Test func aLowMainWindowGrowsToHoldTheSearchsFieldAndReasonAndGoesBackWhenItCloses() throws {
        let book = CommandBook { [] }
        // A window worked by the test driver in the system's frame has no zoom, and says why in this line.
        let longest = Words.zoomOff
        let reasons = book.all.map(\.offHint) + [Words.fullScreenOff, Words.fullScreenOffInTool]
        #expect(reasons.allSatisfy { $0.count < longest.count })
        for width in [nil, 360.0] {
            let host = WindowHost(
                Window("w", width: width) { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
            ) { $0.commands = book }
            host.show(driven: true)
            defer { host.window.close() }
            let surface = host.surface
            for step in [nil, look.theme.textSteps.indices.last] {
                if let step { look.setTextStep(step) }
                surface.layoutSubtreeIfNeeded()
                let before = surface.bounds.size
                let search = try open(surface)
                try type("zoom", into: surface)
                surface.layoutSubtreeIfNeeded()
                let seen = "width \(width ?? -1), step \(step ?? -1), window \(surface.bounds)"
                let lit = try #require(search.found.indices.contains(search.lit) ? search.found[search.lit] : nil)
                #expect(lit.name == "Zoom" && lit.isOff && search.rows.hint == longest, "\(seen)")
                let field = try #require(search.children.first)
                // The window grows to hold the field and the line, and no row: the line names the row.
                let line = Words.listed(lit.name, longest)
                let reason = try #require(search.rows.items.first { $0.name == line }?.box, "\(seen)")
                for (part, box) in [
                    ("search", search.frame), ("field", field.onSurface(field.ringBox)),
                    ("reason", search.rows.onSurface(reason)),
                ] {
                    #expect(surface.bounds.contains(box), "\(seen): the \(part) at \(box)")
                }
                // Every line of the reason is drawn inside the box the tree gives it.
                let tape = Tape()
                let painter = Painter(onto: tape, theme: look.theme, scale: 2, fonts: look.fonts)
                search.rows.draw(painter)
                let lines: [(text: String, y: Double)] = tape.marks.compactMap {
                    if case .text(let text, _, let at, _) = $0, at.y > reason.minY { return (text, at.y) }
                    return nil
                }
                // In a narrow window a word longer than the room is broken inside it: every letter is drawn.
                let letters = { (text: String) in text.filter { !$0.isWhitespace } }
                let drawn = letters(lines.map(\.text).joined())
                #expect(lines.count > 1 && drawn == letters(lit.shown + longest), "\(seen)")
                #expect(lines.allSatisfy { $0.y < reason.maxY }, "\(seen): a line under the reason's box")
                let grown = surface.bounds.size
                surface.keyPressed(.escape)
                surface.layoutSubtreeIfNeeded()
                #expect(surface.bounds.size == before, "\(seen): back to its size from \(grown)")
            }
            look.setTextStep(nil)
        }
    }

    // CONTROLS, Command search, as built: "The hint or the reason is never cut", and a low window "grows to hold
    // them while the search is open". A frame set from outside, as the system's tiling or "Fill" sets it, is not
    // asked of `windowWillResize`: a window left lower than the field and the line under the rows grows once to
    // hold them, with the library's longest reason at the largest text step.
    @Test func aWindowSetLowFromOutsideWhileTheSearchIsOpenGrowsToHoldItsFieldAndReason() throws {
        let host = WindowHost(
            Window("w", width: 360, height: 300) { Text("one label") }, look: look, undo: .builtIn, driven: true,
            kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let (window, surface) = (host.window, host.surface)
        look.setTextStep(look.theme.textSteps.indices.last)
        defer { look.setTextStep(nil) }
        surface.layoutSubtreeIfNeeded()
        let search = try open(surface)
        try type("zoom", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(search.rows.hint == Words.zoomOff)
        let low = window.frameRect(forContentRect: CGRect(x: 0, y: 0, width: 360, height: 40)).size
        window.setFrame(CGRect(origin: window.frame.origin, size: low), display: false)
        surface.layoutSubtreeIfNeeded()
        let field = try #require(search.children.first)
        // No row fits there, so the line names the row the keys are on.
        let line = Words.listed(Words.zoom, Words.zoomOff)
        let reason = try #require(search.rows.items.first { $0.name == line }?.box)
        for (part, box) in [("field", field.onSurface(field.ringBox)), ("reason", search.rows.onSurface(reason))] {
            #expect(surface.bounds.contains(box), "the \(part) at \(box) in \(surface.bounds)")
        }
        #expect(surface.bounds.width == 360)
    }

    // CONTROLS, Command search, as built: "Where not even one row fits, none shows, and the keys still move
    // through the rows and say each one." SPEC 5: "Nothing ever overlaps or is cut without a way to reach it."
    // There the line under the rows names the row the keys are on before its reason, a short name ("Zoom") as a
    // name its row would cut, and the tree reads the line as it is drawn.
    @Test func whereNoRowFitsTheLineUnderTheRowsNamesTheLitRowOnScreenAndInTheTree() throws {
        let host = WindowHost(
            Window("w", width: 360, height: 300) { Text("one label") }, look: look, undo: .builtIn, driven: true,
            kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let surface = host.surface
        for (typed, name) in [("zoom", Words.zoom), ("full screen", Words.fullScreen)] {
            let search = try open(surface)
            try type(typed, into: surface)
            host.resize(to: CGSize(width: 250, height: 1))
            surface.layoutSubtreeIfNeeded()
            let lit = try #require(search.found.indices.contains(search.lit) ? search.found[search.lit] : nil)
            let (reason, seen) = (search.rows.hint, "\(typed), window \(surface.bounds)")
            #expect(lit.name == name && lit.isOff && !reason.isEmpty, "\(seen)")
            // No row shows: the line is all the tree has of the rows.
            let line = try #require(search.rows.items.last)
            #expect(search.rows.items.count == 1, "\(seen): \(search.rows.items.map(\.name))")
            #expect(line.name == Words.listed(lit.name, reason), "\(seen): the tree reads \(line.name)")
            #expect(surface.bounds.contains(search.rows.onSurface(line.box)), "\(seen): the line at \(line.box)")
            let tape = Tape()
            search.rows.draw(Painter(onto: tape, theme: look.theme, scale: 2, fonts: look.fonts))
            let drawn: [String] = tape.marks.compactMap {
                if case .text(let text, _, let at, _) = $0, at.y >= line.box.minY { return text }
                return nil
            }
            let letters = { (text: String) in text.filter { !$0.isWhitespace } }
            #expect(letters(drawn.joined()) == letters(lit.shown + reason), "\(seen): drawn \(drawn)")
            surface.keyPressed(.escape)
            surface.layoutSubtreeIfNeeded()
        }
    }

    // CONTROLS, "Dialog": "The window behind is dimmed and takes no input until the dialog closes." Command search
    // asked for in a tool window opens in a main window, and leaves one that shows a dialog as it is.
    @Test func commandSearchAskedForInAToolWindowLeavesAnOpenDialogOpen() throws {
        let (shown, book) = (Value(false), CommandBook { [] })
        // The first main window that shows is asked: one of another test is put away meanwhile.
        let others = NSApplication.shared.windows.filter { !($0 is NSPanel) && $0.isVisible }
        for window in others { window.orderOut(nil) }
        defer { for window in others { window.orderFrontRegardless() } }
        let main = WindowHost(
            Window("main", width: 400, height: 300) {
                Button("Ask") { shown.value = true }
                Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
            }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = book }
        let tool = WindowHost(
            Window("tool", kind: .tool) { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = book }
        for host in [main, tool] {
            host.show(driven: true)
            host.surface.layoutSubtreeIfNeeded()
        }
        defer { for host in [main, tool] { host.window.close() } }
        main.surface.keyPressed(.tab)
        main.surface.keyPressed(.space)
        let dialog = try #require(main.surface.overlay as? DialogNode)
        book.run(Standard.search, on: tool.surface)
        #expect(main.surface.overlay === dialog && shown.value && tool.surface.overlay == nil)
        // Answered, the window takes the search.
        shown.value = false
        book.run(Standard.search, on: tool.surface)
        #expect(main.surface.overlay is CommandSearchNode)
    }

    // CONTROLS, Command search, as built: "When the search closes, the window has the size and place it was last
    // given by anyone but the search". A low window the search grew, then resized while the search is open, keeps
    // the size it was given.
    @Test func aLowWindowTheSearchGrewKeepsASizeGivenWhileTheSearchIsOpen() throws {
        let host = WindowHost(
            Window("w") { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let surface = host.surface
        surface.layoutSubtreeIfNeeded()
        let before = surface.bounds.size
        try open(surface)
        try type("zoom", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.bounds.height > before.height, "the search did not grow the window")
        let given = CGSize(width: 400, height: 300)
        host.resize(to: given)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.bounds.size == given)
        surface.keyPressed(.escape)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.bounds.size == given, "the window went back to \(surface.bounds.size)")
    }

    // The same with the size given by the smallest that holds the search, as `size 1 1` of the driver gives it:
    // where no row fits, the line under the rows names the lit row, a line more.
    @Test func aLowWindowGivenItsSmallestSizeWhileTheSearchIsOpenKeepsItWhenItCloses() throws {
        let host = WindowHost(
            Window("w") { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let surface = host.surface
        // As wide as the demo's smallest window, where the rows found below wrap their line.
        let smallest = CGSize(width: 172, height: 1)
        for typed in ["undo", "copy", "switch theme"] {
            host.resize(to: smallest)
            try open(surface)
            try type("zoom", into: surface)
            surface.layoutSubtreeIfNeeded()
            surface.editor?.string = ""
            try type(typed, into: surface)
            // Laid out first, with rows that fit and a line that does not name the lit row.
            surface.layoutSubtreeIfNeeded()
            host.resize(to: smallest)
            surface.layoutSubtreeIfNeeded()
            let given = surface.bounds.size
            surface.keyPressed(.escape)
            surface.layoutSubtreeIfNeeded()
            #expect(surface.bounds.size == given, "\(typed): given \(given), closed to \(surface.bounds.size)")
        }
    }

    // The same where the window's own content needs more height than the search has when it closes: the smallest
    // size is then the same before and after, and the window goes back all the same, each time.
    @Test func aWindowTheSearchGrewGoesBackWhereItsContentIsTallerThanTheSearchThatCloses() throws {
        let host = WindowHost(
            Window("w", width: 172) { for line in 0..<5 { Text("line \(line)") } }, look: look, undo: .builtIn,
            driven: true, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let surface = host.surface
        surface.layoutSubtreeIfNeeded()
        let before = surface.bounds.size
        for round in 1...2 {
            try open(surface)
            try type("zoom", into: surface)
            surface.layoutSubtreeIfNeeded()
            #expect(surface.bounds.height > before.height, "round \(round): the search did not grow the window")
            surface.editor?.string = ""
            try type("minimise", into: surface)
            surface.layoutSubtreeIfNeeded()
            surface.keyPressed(.escape)
            surface.layoutSubtreeIfNeeded()
            #expect(surface.bounds.size == before, "round \(round): closed to \(surface.bounds.size)")
        }
    }

    // CONTROLS, Command search: "the letters that matched are marked." SPEC 5: "Nothing ever overlaps or is cut
    // without a way to reach it." A row whose name is too long for its room is cut, and keeps the marks of the
    // letters that show; the whole name of the row the keys are on is in the line under the rows, where the
    // keyboard and the pointer, which lights the row under it, both reach it.
    @Test func aCutNameKeepsItsMarksAndTheLineUnderTheRowsGivesItWhole() throws {
        let name = "Export the whole timeline as one long movie file for sharing with everybody you know"
        let commands: @MainActor () -> [Command] = {
            [Command("file.export", name: name, key: .command("e"), hint: "Writes a file.", group: "File") {}]
                + Standard.commands.map(\.id).map(Command.remove)
        }
        let surface = show(commands) { Text("one label") }
        let search = try open(surface)
        try type("exp", into: surface)
        surface.layoutSubtreeIfNeeded()
        let row = try #require(search.found.first)
        #expect(row.name == name && row.marks == [0, 1, 2])
        let tape = Tape()
        search.rows.draw(Painter(onto: tape, theme: look.theme, scale: 2, fonts: look.fonts))
        let rowTall = try #require(search.rows.items.first?.box.height)
        let texts: [(text: String, y: Double, bold: Bool)] = tape.marks.compactMap {
            guard case .text(let text, let font, let at, _) = $0 else { return nil }
            return (text, at.y, CTFontGetSymbolicTraits(font).contains(.traitBold))
        }
        let drawn = texts.filter { $0.y < rowTall && $0.text != row.groupShown && $0.text != row.key?.signs }
        let shown = drawn.map(\.text).joined()
        #expect(shown.hasSuffix(Words.cutMark) && row.shown.hasPrefix(shown.dropLast()), "\(shown)")
        #expect(drawn.contains { $0.bold && $0.text == String(row.shown.prefix(3)) }, "no mark on \(drawn)")
        let under = texts.filter { $0.y >= rowTall }.map(\.text)
        let letters = { (text: String) in text.filter { !$0.isWhitespace } }
        #expect(letters(under.joined()) == letters(row.shown + "Writes a file."), "\(under)")
        // The tree reads the line as it is drawn.
        #expect(search.rows.items.last?.name == Words.listed(name, "Writes a file."))
        // A name that is not cut is not said twice.
        let short: @MainActor () -> [Command] = {
            [Command("file.export", name: "Export", hint: "Writes a file.") {}]
                + Standard.commands.map(\.id).map(Command.remove)
        }
        let other = show(short) { Text("one label") }
        let found = try open(other)
        try type("exp", into: other)
        other.layoutSubtreeIfNeeded()
        let saidOnce = Tape()
        found.rows.draw(Painter(onto: saidOnce, theme: look.theme, scale: 2, fonts: look.fonts))
        let lines: [String] = saidOnce.marks.compactMap {
            if case .text(let text, _, let at, _) = $0, at.y >= rowTall { return text }
            return nil
        }
        #expect(lines == ["Writes a file."], "\(lines)")
    }

    // The same right to left: a name, cut or not, stands at the right edge less the search's side, its letters keep
    // their order, and the letters that matched are marked, the first at the left of the name as in the word.
    @Test func aMarkedNameCutOrNotStandsAtTheRightInARightToLeftWindow() throws {
        let long = "Export the whole timeline as one long movie file for sharing with everybody you know"
        let commands: @MainActor () -> [Command] = {
            [
                Command("file.export", name: long, hint: "Writes a file.") {},
                Command("file.out", name: "Export") {},
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
        let surface = show(commands) { Text("one label") }
        surface.mirrored = true
        surface.setFrameSize(CGSize(width: 360, height: 500))
        let search = try open(surface)
        try type("exp", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(search.rows.isTurned)
        let tape = Tape()
        var painter = Painter(onto: tape, theme: look.theme, scale: 2, fonts: look.fonts)
        painter.isRightToLeft = true
        painter.flip = search.rows.frame.width
        search.rows.draw(painter)
        let end = search.rows.frame.width - look.theme[.space4]
        for name in [long, "Export"] {
            let row = try #require(search.found.first { $0.name == name })
            #expect(row.marks == [0, 1, 2])
            let box = try #require(search.rows.items.first { $0.name == name }?.box)
            let runs: [(text: String, x: Double, bold: Bool)] = tape.marks.compactMap {
                guard case .text(let text, let font, let at, _) = $0, box.minY <= at.y, at.y < box.maxY,
                    text != row.groupShown
                else {
                    return nil
                }
                return (text, at.x, CTFontGetSymbolicTraits(font).contains(.traitBold))
            }
            .sorted { $0.x < $1.x }
            let shown = runs.map(\.text).joined()
            if name == long {
                #expect(shown.hasSuffix(Words.cutMark) && row.shown.hasPrefix(shown.dropLast()), "\(shown)")
            } else {
                #expect(shown == row.shown)
            }
            let first = try #require(runs.first)
            #expect(first.bold && first.text == String(row.shown.prefix(3)), "\(runs)")
            #expect(runs.dropFirst().allSatisfy { !$0.bold }, "\(runs)")
            let last = try #require(runs.last)
            let right = last.x + painter.width(of: last.text, bold: last.bold)
            #expect(abs(right - end) <= 0.5, "\(name) ends at \(right), not at \(end)")
        }
    }

    // SPEC 10, the same for the line that repeats a search nothing matches.
    @Test func aLongSearchWithoutAMatchIsWholeInItsTooltip() throws {
        let surface = show(clips { _ in }) { Text("one label") }
        let search = try open(surface)
        try type("zq", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(search.rows.told(at: CGPoint(x: 20, y: 5)) == nil)
        try type(String(repeating: "zq", count: 100), into: surface)
        surface.layoutSubtreeIfNeeded()
        let said = try #require(search.rows.items.first)
        surface.pointerMoved(to: search.rows.onSurface(CGPoint(x: said.box.midX, y: said.box.midY)))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        #expect(tip.told.line == look.shown(said.name) && said.name.contains("zqzqzq"))
        #expect(!tip.frame.isEmpty && !tip.frame.intersects(search.rows.onSurface(said.box)), "\(tip.frame)")
    }

    // SPEC 10: "Text that does not fit is cut with "…" at the end … The full text is in the tooltip." CONTROLS,
    // Tooltip: "It shows after the pointer rests … It goes when the pointer leaves or a key is pressed. It never
    // covers the control it belongs to." A cut row name has its tooltip under the pointer, besides the line under
    // the rows the keyboard reaches.
    @Test func aCutNameHasItsWholeTextInATooltipThatCoversNotItsRow() throws {
        let name = "Export the whole timeline as one long movie file for sharing with everybody you know"
        let commands: @MainActor () -> [Command] = {
            [
                Command("file.export", name: name, key: .command("e"), hint: "Writes a file.", group: "File") {},
                Command("file.print", name: "Print", hint: "Prints it.", group: "File") {},
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
        let surface = show(commands) { Text("one label") }
        surface.setFrameSize(CGSize(width: 360, height: 500))
        let search = try open(surface)
        try type("p", into: surface)
        surface.layoutSubtreeIfNeeded()
        let box = { (named: String) in try #require(search.rows.items.first { $0.name == named }?.box) }
        let (cut, whole) = (search.rows.onSurface(try box(name)), search.rows.onSurface(try box("Print")))
        // On the name of the row that is not cut: no tooltip comes.
        surface.pointerMoved(to: CGPoint(x: whole.minX + 20, y: whole.midY))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.tip == nil)
        // On the cut one: its whole name, after the pointer rests.
        surface.pointerMoved(to: CGPoint(x: cut.minX + 20, y: cut.midY))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        let shown = try #require(search.found.first { $0.name == name }?.shown)
        #expect(tip.told.line == shown && tip.told.name.isEmpty)
        #expect(!tip.frame.isEmpty && !tip.frame.intersects(cut) && surface.bounds.contains(tip.frame), "\(tip.frame)")
        #expect(surface.layersOver.contains("tooltip") && surface.overlay === search)
        // It goes at the next key, which the search takes.
        surface.keyPressed(.down)
        #expect(surface.tip == nil && surface.overlay === search)
    }

    // "Commands that cannot run now are listed last, dimmed": so are the system's own, such as undo with
    // nothing to take back, as the menu bar shows them.
    @Test func aCommandOfTheSystemsThatCannotRunNowIsOffToo() throws {
        let count = Value(0)
        let commands: @MainActor () -> [Command] = {
            [
                Command("count.up", name: "Count up") { count.value += 1 },
                Command(
                    "count.down", name: "Count down", hint: "Takes one off.", offHint: "The count is at nought.",
                    when: count.map { $0 > 0 }
                ) { count.value -= 1 },
            ]
        }
        let surface = show(commands) { Text("count") }
        func rows() throws -> [Found] {
            let search = try open(surface)
            defer { surface.keyPressed(.escape) }
            return search.found
        }
        func undoIsOff(_ rows: [Found]) -> Bool? { rows.first { $0.name == "Undo" }?.isOff }
        // Nothing was done yet: undo is off, and after every command that can run.
        var listed = try rows()
        #expect(undoIsOff(listed) == true)
        let firstOff = try #require(listed.firstIndex { $0.isOff })
        #expect(!listed[firstOff...].contains { !$0.isOff })
        #expect(listed.first { $0.name == "Count up" }?.isOff == false)
        // CONTROLS, "Command search": "listed last, dimmed, with the reason in their hint."
        #expect(listed.first { $0.name == "Undo" }?.told == "Nothing to undo.")
        #expect(listed.first { $0.name == "Count down" }?.told == "The count is at nought.")
        #expect(listed.first { $0.name == Words.nextPanel }?.told == "This window has no panels.")
        surface.commands?.run("count.up", on: surface)
        listed = try rows()
        #expect(undoIsOff(listed) == false)
        #expect(listed.first { $0.name == "Count down" }?.told == "Takes one off.")
    }

    @Test func rowsTheAppAddsAreListedUnderTheCommandsAndRunTheirAction() throws {
        var opened: [String] = []
        let pages: @MainActor () -> [SearchRow] = {
            [
                SearchRow("Split a clip in two", group: "Help") { opened.append("splitting") },
                SearchRow("Export presets", group: "Help") { opened.append("presets") },
            ]
        }
        let surface = show(clips { _ in }, rows: pages) { Text("clips") }
        let search = try open(surface)
        #expect(search.found.suffix(2).map(\.name) == ["Split a clip in two", "Export presets"])
        try type("exp", into: surface)
        #expect(search.found.map(\.name) == ["Export", "Export presets"])
        #expect(search.rows.items.map(\.value) == ["File, command E", "Help"])
        surface.keyPressed(.down)
        #expect(surface.keyPressed(.return) && opened == ["presets"] && surface.overlay == nil)
    }

    // A page that holds the word is over a command that only has its letters somewhere.
    @Test func aNameThatHoldsTheLettersApartComesAfterEveryOneThatHoldsThemTogether() throws {
        let commands: @MainActor () -> [Command] = {
            [
                Command("window.add", name: "Follow a new clip") {},
                Command("clip.lower", name: "Lower the slow one", when: Reading(false)) {},
                Command("clip.low", name: "Set it low", when: Reading(false)) {},
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
        let pages: @MainActor () -> [SearchRow] = { [SearchRow("Lowest places", group: "Help") {}] }
        let surface = show(commands, rows: pages) { Text("clips") }
        let search = try open(surface)
        try type("lowe", into: surface)
        #expect(search.found.map(\.name) == ["Lower the slow one", "Lowest places", "Follow a new clip"])
    }

    // A question finds the names by the words that say something: the most of them first, whatever their order, and also a
    // longer form of a word. A question of other words finds nothing.
    @Test(arguments: [
        ("how do I fade", ["Fade the sound"]), ("sound fades", ["Fade the sound"]),
        ("where do I add a caption?", ["Add captions"]), ("add cap", ["Add captions"]),
        ("split the clip in two", ["Split a clip in two"]), ("how can I juggle", []),
        ("split clip", ["Split clip", "Split a clip in two"]),
        ("clip", ["Split clip", "Slip clip", "Paste clip", "Split a clip in two"]),
    ])
    func aQuestionFindsTheNamesThatHoldItsWords(typed: String, names: [String]) throws {
        let pages: @MainActor () -> [SearchRow] = {
            ["Split a clip in two", "Fade the sound", "Join the sound", "Add captions"].map {
                SearchRow($0, group: "Help", action: {})
            }
        }
        let surface = show(clips { _ in }, rows: pages) { Text("clips") }
        let search = try open(surface)
        try type(typed, into: surface)
        #expect(search.found.map(\.name) == names)
    }

    // A name that has every word that says something is found also where another one holds the letters side by side, and one that
    // can run comes before one that cannot. A name with only some of the words is not.
    @Test func aNameWithAllTheWordsIsFoundBesideOneWithTheTypedLetters() throws {
        let commands: @MainActor () -> [Command] = {
            [
                Command("thumbnail.card", name: "Add a card", when: Value(false)) {},
                Command("element.card", name: "Add card") {},
                Command("title.add", name: "Add title") {},
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
        let surface = show(commands) { Text("clips") }
        let search = try open(surface)
        try type("add a card", into: surface)
        #expect(search.found.map(\.name) == ["Add card", "Add a card"])
        #expect(search.found.first?.marks == [0, 1, 2, 4, 5, 6, 7])
    }

    @Test func whileItIsOpenAKeyWritesIntoTheFieldAndRunsNoCommand() throws {
        var ran: [String] = []
        let surface = show(clips { ran.append($0) }) { Button("Other") {} }
        let search = try open(surface)
        // "k" is the key of "Split clip": in the field it is a letter. The field's own keys stay its own.
        #expect(!surface.keyPressed(Key("k")) && !surface.keyPressed(.command("a")) && !surface.keyPressed(.left))
        #expect(surface.keyPressed(.command("e")) && ran.isEmpty)
        // Tab stays in the field: there is nothing else to go to while it is open.
        #expect(surface.keyPressed(.tab) && surface.editing?.parent === search)
    }

    @Test func aListLongerThanTheFieldShowsFollowsTheRowTheKeysAreOn() throws {
        let many: @MainActor () -> [Command] = {
            (0..<200).map { Command("clip.c\($0)", name: "clip \($0)") {} }
                + Standard.commands.map(\.id).map(Command.remove)
        }
        let surface = show(many) { Text("clips") }
        let search = try open(surface)
        // Only the rows that show are told and drawn: what it costs does not follow how many commands there are.
        #expect(search.rows.items.count == CommandSearchNode.most)
        for _ in 0..<50 { surface.keyPressed(.down) }
        #expect(search.lit == 50)
        let shown = search.rows.items.map(\.name)
        #expect(shown.count == CommandSearchNode.most && shown.contains("clip 50"))
        for _ in 0..<500 { surface.keyPressed(.down) }
        #expect(search.lit == 199 && search.rows.items.last?.name == "clip 199")
    }

    // CONTROLS, Command search, as built: "In a short window the gap above it shrinks and fewer rows show; the
    // arrow keys and the wheel move the list". On the last row, after a row whose reason filled the window the
    // search grew, the rows before it fill the room, as many as one step earlier.
    @Test func onTheLastRowTheRowsBeforeItFillTheRoomOfTheList() throws {
        let host = WindowHost(
            Window("w") { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let surface = host.surface
        host.resize(to: CGSize(width: 1, height: 1))
        let search = try open(surface)
        try type("o", into: surface)
        host.resize(to: CGSize(width: 1, height: 1))
        surface.layoutSubtreeIfNeeded()
        let names = Set(search.found.map(\.name))
        let shown = { search.rows.items.map(\.name).filter(names.contains) }
        for _ in search.found.indices {
            surface.keyPressed(.down)
            surface.layoutSubtreeIfNeeded()
        }
        let (last, window) = (shown(), surface.bounds.size)
        #expect(search.lit == search.found.count - 1 && last.last == search.found.last?.name)
        surface.keyPressed(.up)
        surface.keyPressed(.up)
        surface.layoutSubtreeIfNeeded()
        let before = shown()
        #expect(surface.bounds.size == window && before.count > 1, "\(before) in \(surface.bounds)")
        #expect(last.count == before.count, "on the last row \(last), two rows before \(before)")
    }

    @Test func whereNothingMatchesTheListSaysSo() throws {
        let surface = show(clips { _ in }) { Text("clips") }
        let search = try open(surface)
        try type("zebra", into: surface)
        #expect(search.found.isEmpty && search.rows.items.map(\.name) == ["No commands match “zebra”"])
        #expect(surface.keyPressed(.return) && surface.overlay === search)
    }

    // SPEC 13: focus is "always visible". The field of command search lies in the layer over the window: its
    // ring and what is typed into it are drawn on that layer, not under it.
    @Test func theFieldsRingAndItsTextShowOverTheLayerOfTheSearch() throws {
        let surface = show(clips { _ in }) { Text("clips") }
        try open(surface)
        try type("sp", into: surface)
        surface.layoutSubtreeIfNeeded()
        let field = try #require(surface.focused)
        let ring = field.ring(in: look.theme)
        let focus = look.theme[.focus]
        let ink = [focus.red, focus.green, focus.blue, focus.alpha].map { UInt8(($0 * 255).rounded()) }
        let first = try #require(surface.picture())
        let short = try #require(Picture(first))
        #expect(short.pixel(Int(ring.midX * 2), Int(ring.minY * 2) + 1) == ink)
        try type("lit", into: surface)
        surface.layoutSubtreeIfNeeded()
        let second = try #require(surface.picture())
        let long = try #require(Picture(second))
        // The line of the field, inside its ring: other letters, other pixels.
        let row = Int(ring.midY * 2)
        let differs = (Int(ring.minX * 2) + 8..<Int(ring.maxX * 2) - 8).contains {
            short.pixel($0, row) != long.pixel($0, row)
        }
        #expect(differs, "what is typed does not show in the picture")
    }
}

// How a name is held against what was typed.
@Suite struct NameMatches {
    @Test func lettersMatchInOrderAndTheBestPlaceWins() {
        func marks(_ typed: String, _ name: String) -> [Int]? {
            NameMatch(typed).places(in: Array(name.lowercased()))?.marks
        }
        #expect(marks("spl", "split clip") == [0, 1, 2])
        #expect(marks("clip", "split clip") == [6, 7, 8, 9])
        #expect(marks("sc", "split clip") == [0, 6])
        #expect(marks("lc", "split clip") == [2, 6])
        #expect(marks("cs", "split clip") == nil)
        #expect(marks("", "split clip") == [])
        // A space in what was typed stands for nothing: "sp cl" is "spcl".
        #expect(marks("sp cl", "split clip") == [0, 1, 6, 7])
        // One typed as it stands in the name is found there, side by side.
        #expect(marks("split  cl", "undo split clip") == [5, 6, 7, 8, 9, 11, 12])
    }

    @Test func theWordsOfAQuestionAreMarkedWhereTheyStand() {
        func words(_ typed: String, _ name: String) -> (Int, [Int]) {
            let held = NameMatch(typed).words(in: Array(name.lowercased()))
            return (held.count, held.marks)
        }
        #expect(words("how do i fade", "fade the sound") == (1, [0, 1, 2, 3]))
        #expect(words("sound fades", "fade the sound") == (2, [0, 1, 2, 3, 9, 10, 11, 12, 13]))
        #expect(words("fade", "fade the sound") == (0, []))
        #expect(words("how to", "how to start") == (2, [0, 1, 2, 4, 5]))
    }

    @Test func aNameThatStartsWithWhatWasTypedComesBeforeOneThatHoldsItLater() throws {
        func rank(_ typed: String, _ name: String) throws -> Int {
            try #require(NameMatch(typed).places(in: Array(name.lowercased()))).rank
        }
        #expect(try rank("ex", "export") < rank("ex", "open export"))
        #expect(try rank("ex", "open export") < rank("ex", "next"))
        #expect(try rank("ex", "next") < rank("ex", "edit box"))
    }
}
