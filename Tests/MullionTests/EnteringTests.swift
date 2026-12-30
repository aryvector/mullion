import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Text field". Spec section 19: text entry is the system's own text view, which Mullion puts into
// the box of the field that has the focus. Spec section 7: a text field takes letters and its editing keys.

@MainActor @Suite struct Entering {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(@Parts _ parts: () -> [any Part]) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func leaves(_ node: Node) -> [Node] { node.children.isEmpty ? [node] : node.children.flatMap(leaves) }
        return (surface, leaves(root))
    }

    /// Typing, as the input system hands it over at the end of composing.
    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // CONTROLS, "Text field": what is typed stays as it is typed. macOS writes a long dash for two hyphens, curly quotes for
    // straight ones and a phrase for "omw", with its own settings as they are at first. By real key presses: a text handed
    // over by a call it leaves alone. A plain text view beside it shows that it would have changed this one.
    @Test func whatIsTypedStaysAsItIsTyped() async throws {
        let (line, lines) = (Value(""), Value(""))
        let (surface, _) = show {
            TextField("Command", text: line)
            TextArea("Commands", text: lines)
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.borderless], backing: .buffered,
            defer: true)
        let plain = NSTextView(frame: CGRect(x: 0, y: 200, width: 300, height: 200))
        plain.isRichText = false
        window.contentView?.addSubview(surface)
        window.contentView?.addSubview(plain)
        let typed = "walk --slowly \"a\" 'b' omw  two. go "
        // The main thread is let go of between two keys: what the system changes comes in there.
        func press(into view: NSTextView) async throws {
            window.makeFirstResponder(view)
            for letter in typed.map(String.init) {
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: letter,
                    charactersIgnoringModifiers: letter, isARepeat: false, keyCode: letter == " " ? 49 : 0)
                view.keyDown(with: try #require(event))
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        for value in [line, lines] {
            surface.keyPressed(.tab)
            let editor = try #require(surface.editor)
            try await press(into: editor)
            try await press(into: plain)
            // The system looks at a text a moment after it was typed: once it has changed the plain one it is done.
            let end = Date().addingTimeInterval(5)
            while plain.string.contains("--") || plain.string.contains("omw"), Date() < end {
                try await Task.sleep(for: .milliseconds(50))
            }
            // On a Mac whose owner has switched this off the plain one stays as well.
            if NSSpellChecker.isAutomaticDashSubstitutionEnabled {
                #expect(!plain.string.contains("--"), "it proves nothing")
            }
            #expect(value.value == typed && editor.string == typed)
            #expect(editor.inlinePredictionType == .no && editor.mathExpressionCompletionType == .no)
            plain.string = ""
        }
    }

    // CONTROLS, "Text field": a text that is typed in "scrolls and is not cut". However long it is, the end that is typed
    // at shows, and so does the start once the cursor is there.
    @Test(arguments: [4000, 6000, 20_000]) func aVeryLongTextShowsWhileItIsTypedIn(letters: Int) throws {
        let (surface, nodes) = show { TextField("Name", text: Value("")) }
        let field = try #require(nodes.first as? EntryNode)
        func inked() throws -> Int {
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let box = field.onSurface(field.box).insetBy(dx: 3, dy: 3)
            let ink = look.theme[.ink].cgColor.components?.first.map { UInt8($0 * 255) } ?? 0
            return (Int(box.minY * 2)..<Int(box.maxY * 2)).reduce(0) { sum, y in
                sum
                    + (Int(box.minX * 2)..<Int(box.maxX * 2)).count { x in
                        abs(Int(picture.pixel(x, y)[0]) - Int(ink)) < 24
                    }
            }
        }
        surface.keyPressed(.tab)
        try type(String(repeating: "word ", count: letters / 5), into: surface)
        surface.layoutSubtreeIfNeeded()
        let editor = try #require(surface.editor)
        for place in [letters, letters / 2, 0] {
            editor.setSelectedRange(NSRange(location: place, length: 0))
            editor.scrollRangeToVisible(editor.selectedRange())
            #expect(try inked() > 200, "at \(place)")
        }
    }

    // CONTROLS, "Text field": "focus (ring and cursor)". In a text wider than its box the cursor shows wherever it goes:
    // at the end while letters are typed, and at each step along the text and back, at every text size and in a text that
    // is read from the right.
    @Test(
        arguments: 0..<4,
        [
            "some plain words that go on", "שלום לכל העולם ומה שיש בו", "abc שלום לכל העולם ומה שיש",
            "שלום לכל some plain words on",
            "שלום 1234567890 1234567890",
        ])
    func theCursorShowsAllAlongATextWiderThanItsField(step: Int, text: String) throws {
        try #require(look.theme.textSteps.count == 4)
        look.setTextStep(step)
        // Of so many widths one lets a letter end just where the box does.
        for wide in 116...124 {
            let (surface, nodes) = show { TextField("Name", text: Value("")).width(.fixed(Double(wide))) }
            let field = try #require(nodes.first as? EntryNode)
            let ink = Int((look.theme[.ink].cgColor.components?.first ?? 1) * 255)
            /// True when a column is of the ink from the top of the line to its foot: no letter is so tall.
            func shows() throws -> Bool {
                surface.layoutSubtreeIfNeeded()
                let image = try #require(surface.picture())
                let picture = try #require(Picture(image))
                let box = field.onSurface(field.box)
                let rows = Int(box.midY * 2) - 12..<Int(box.midY * 2) + 12
                return (Int(box.minX * 2) + 4..<Int(box.maxX * 2) - 4).contains { x in
                    rows.allSatisfy { abs(Int(picture.pixel(x, $0)[0]) - ink) < 120 }
                }
            }
            surface.keyPressed(.tab)
            let editor = try #require(surface.editor)
            for (place, letter) in text.enumerated() {
                try type(String(letter), into: surface)
                #expect(try shows(), "\(wide) wide, after \(place + 1) letters")
            }
            for (name, move) in [("back", editor.moveBackward), ("on", editor.moveForward)] {
                for _ in text {
                    move(nil)
                    #expect(try shows(), "\(wide) wide, \(name) to \(editor.selectedRange().location)")
                }
            }
            #expect(editor.selectedRange().location == text.count)
        }
    }

    // The end of a text that is read from the right is at its left: the field stays there while it is typed in. A short
    // text, of either kind, is not scrolled.
    @Test(arguments: [("ש", 60, true), ("ש", 5, false), ("s", 60, true), ("s", 5, false)])
    func aFieldShowsTheEndOfItsTextWhicheverWayItIsRead(letter: String, count: Int, wider: Bool) throws {
        let (surface, _) = show { TextField("Name", text: Value("")).width(.fixed(120)) }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        for typed in 1...count {
            try type(letter, into: surface)
            let shows = try #require(editor.enclosingScrollView).documentVisibleRect
            let isShown = abs(letter == "s" ? editor.bounds.maxX - shows.maxX : shows.minX) < 0.5
            #expect(isShown, "after \(typed) letters: \(shows) of \(editor.bounds)")
        }
        #expect((editor.bounds.width > 120) == wider)
    }

    // SPEC 7: "A key that nothing takes does nothing", and "A renamed or rebound command still does what it did": undo and
    // redo on keys that write a letter in the system's text view, pressed once more than there are steps, and a command
    // that is off. The step that was undone can still be done again.
    @Test(arguments: [false, true]) func aKeyOfACommandThatCannotRunNowWritesNothing(area: Bool) throws {
        let (surface, _) = show {
            if area { TextArea("Notes", text: Value("abcd")) } else { TextField("Name", text: Value("abcd")) }
        }
        let held: Key.Held = [.control, .option]
        surface.commands = CommandBook {
            [
                .standard(Standard.undo, keys: [Key("z", held)]), .standard(Standard.redo, keys: [Key("y", held)]),
                Command("c.off", name: "off", key: Key("k", held), when: Reading(false)) {},
                Command("c.send", name: "send", key: Key.return.holding(.control), when: Reading(false)) {},
            ]
        }
        let window = NSWindow(contentRect: surface.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        defer { window.close() }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        func press(
            _ code: UInt16, _ letter: String, writes sign: String, held: NSEvent.ModifierFlags = [.control, .option]
        ) throws {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: held, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: sign, charactersIgnoringModifiers: letter,
                isARepeat: false, keyCode: code)
            // As the text view gets it: the system hands no key press to a window that is not the front one.
            editor.keyDown(with: try #require(event))
        }
        editor.selectAll(nil)
        try type("one", into: surface)
        for _ in 0..<3 {
            try press(6, "z", writes: "Ω")
            #expect(editor.string == "abcd")
        }
        for _ in 0..<3 {
            try press(16, "y", writes: "¥")
            #expect(editor.string == "one")
        }
        try press(40, "k", writes: "˚")
        #expect(editor.string == "one")
        try press(36, "\r", writes: "\r", held: .control)
        #expect(editor.string == "one")
    }

    // SPEC 13: "Colour | Never the only sign." CONTROLS, "Text field": "empty (placeholder in `color.muted`),
    // filled". In every theme a placeholder and the same text typed differ in their shape, not only in their
    // colour: in dark-contrast the two greys are close. The ink of each is held as a mask, which a change of colour
    // alone leaves as it is.
    @Test(arguments: ["dark", "light", "dark-contrast", "light-contrast"])
    func aPlaceholderDiffersFromTypedTextByMoreThanItsColour(theme: String) throws {
        look.choose(.pinned(theme))
        let (surface, nodes) = show {
            TextField("Title", text: Value(""), placeholder: "untitled")
            TextField("Title", text: Value("untitled"))
        }
        let fields = nodes.compactMap { $0 as? EntryNode }
        try #require(fields.count == 2)
        let picture = try held(by: surface, ground: look.theme[.bg].cgColor)
        let scale = Painter.pictureScale
        func mask(_ field: EntryNode) -> [Bool] {
            // The inside of the box, clear of its outline.
            let box = field.onSurface(field.box).insetBy(dx: 3, dy: 3)
            let (left, top) = (Int(box.minX * scale), Int(box.minY * scale))
            let ground = picture.pixel(left, top)
            return (top..<Int(box.maxY * scale)).flatMap { y in
                (left..<Int(box.maxX * scale)).map { x in
                    zip(picture.pixel(x, y), ground).contains { abs(Int($0) - Int($1)) > 24 }
                }
            }
        }
        let (empty, filled) = (mask(fields[0]), mask(fields[1]))
        let inked = filled.filter { $0 }.count
        let apart = zip(empty, filled).filter { $0 != $1 }.count
        #expect(inked > 100 && apart * 4 > inked, "\(theme): \(apart) pixels apart of \(inked)")
    }

    // CONTROLS, "Text field": "empty (placeholder in `color.muted`)"; "Search field": its label "shown inside the
    // empty field". An empty field keeps its placeholder while it has the keyboard, as the system's own fields do,
    // until something is typed; a search field, which shows no label above it, so keeps its name on screen. A screen
    // reader hears the name all the while.
    @Test func anEmptyFieldKeepsItsPlaceholderWithTheKeyboardUntilSomethingIsTyped() throws {
        let (surface, nodes) = show {
            Row {
                TextField("Title", text: Value(""), placeholder: "untitled")
                TextField("Kept", text: Value(""), placeholder: "on return", commit: .whenDone)
            }
            SearchField("Search commands", text: Value(""))
        }
        let fields = nodes.compactMap { $0 as? EntryNode }
        try #require(fields.count == 3)
        let scale = Painter.pictureScale
        func mask(_ field: EntryNode) throws -> [Bool] {
            let picture = try held(by: surface, ground: look.theme[.bg].cgColor)
            // The inside of the box, clear of its outline and of the ring around it.
            let box = field.onSurface(field.box).insetBy(dx: 3, dy: 3)
            let (left, top) = (Int(box.minX * scale), Int(box.minY * scale))
            let ground = picture.pixel(left, top)
            return (top..<Int(box.maxY * scale)).flatMap { y in
                (left..<Int(box.maxX * scale)).map { x in
                    zip(picture.pixel(x, y), ground).contains { abs(Int($0) - Int($1)) > 24 }
                }
            }
        }
        for (field, name) in zip(fields, ["Title", "Kept", "Search commands"]) {
            let rest = try mask(field)
            surface.focus(field)
            let editor = try #require(surface.editor)
            let focused = try mask(field)
            let inked = rest.filter { $0 }.count
            // The text view's cursor is a line of pixels; the placeholder is a word.
            let apart = zip(rest, focused).filter { $0 != $1 }.count
            #expect(inked > 100 && apart * 10 < inked, "\(name): \(apart) pixels apart of \(inked) with the keyboard")
            #expect(editor.accessibilityLabel() == name)
            try type("a", into: surface)
            let typed = zip(rest, try mask(field)).filter { $0 != $1 }.count
            #expect(typed * 2 > inked, "\(name): \(typed) pixels apart of \(inked) after a letter")
            // Escape puts back the empty text, and the placeholder with it.
            surface.keyPressed(.escape)
            let back = zip(rest, try mask(field)).filter { $0 != $1 }.count
            #expect(editor.string.isEmpty && back * 10 < inked, "\(name): \(back) pixels apart after escape")
        }
    }

    @Test func theFieldWithTheFocusHoldsTheSystemsTextViewAndTypingWritesTheValue() throws {
        let name = Value("world")
        let (surface, nodes) = show {
            TextField("Your name", text: name)
            Button("Greet") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        #expect(surface.editor == nil)
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        let host = try #require(editor.host)
        #expect(host.superview === surface)
        // It lies inside the field's box, above the layers Mullion draws on.
        let box = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY)
        #expect(box.contains(host.frame))
        // It has a size of its own: at least the box, and as tall as a line.
        #expect(editor.frame.width >= host.frame.width && editor.frame.height >= host.frame.height)
        #expect(host.frame.height > 0 && host.frame.width > 100)
        #expect(editor.isAccessibilityEnabled())
        // Tab selects what the field holds, so typing replaces it.
        #expect(editor.string == "world" && editor.selectedRange() == NSRange(location: 0, length: 5))
        try type("you", into: surface)
        #expect(name.value == "you")
        try type(" two", into: surface)
        #expect(name.value == "you two")
        surface.keyPressed(.tab)
        #expect(surface.editor == nil && name.value == "you two")
    }

    // "`commit`: on every key, or on return and on leaving the field."
    @Test func aFieldThatCommitsWhenDoneKeepsItsValueUntilReturnOrLeaving() throws {
        let title = Value("old")
        let (surface, _) = show {
            TextField("Title", text: title, commit: .whenDone)
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        try type("new", into: surface)
        #expect(title.value == "old")
        surface.keyPressed(.return)
        #expect(title.value == "new")
        // Return leaves all of the text selected, as the system's own fields do. The cursor goes to its end.
        let editor = try #require(surface.editor)
        #expect(editor.selectedRange() == NSRange(location: 0, length: 3))
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        try type("er", into: surface)
        #expect(title.value == "new")
        surface.keyPressed(.tab)
        #expect(title.value == "newer")
    }

    // "Escape puts back the text the field had when it got focus."
    @Test func escapePutsBackTheTextTheFieldHadWhenItGotFocus() throws {
        let name = Value("first")
        let (surface, _) = show { TextField("Name", text: name) }
        surface.keyPressed(.tab)
        // With nothing typed escape is not the field's key: a dialog around it may close.
        #expect(!surface.keyPressed(.escape))
        try type("second", into: surface)
        #expect(name.value == "second")
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "first" && surface.editor?.string == "first")
        #expect(surface.focused != nil)
    }

    // "Return commits ... Escape puts back the text the field had when it got focus." Return keeps the focus,
    // so the text to put back is still the one from when the focus came, in the field and in the value.
    @Test(arguments: [TextField.Commit.everyKey, .whenDone])
    func escapeAfterReturnPutsBackTheTextTheFieldHadWhenItGotFocus(commit: TextField.Commit) throws {
        let name = Value("first")
        var told: [String] = []
        let watch = name.watch { told.append(name.value) }
        let (surface, _) = show { TextField("Name", text: name, commit: commit) }
        surface.keyPressed(.tab)
        try type("second", into: surface)
        surface.keyPressed(.return)
        #expect(name.value == "second")
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "first" && surface.editor?.string == "first" && told.last == "first")
        #expect(surface.focused != nil)
        // Nothing is left to put back: escape goes on to the window.
        #expect(!surface.keyPressed(.escape))
        // Typed again after a return, and not yet taken: escape still goes back to the first text.
        try type("third", into: surface)
        surface.keyPressed(.return)
        try type("fourth", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "first" && surface.editor?.string == "first")
        // The text of the focus is kept until the focus goes: the next focus starts from what is there then.
        try type("fifth", into: surface)
        surface.focus(nil)
        surface.keyPressed(.tab)
        #expect(name.value == "fifth" && !surface.keyPressed(.escape))
        _ = watch
    }

    // "Return commits, then presses the window's main button if there is one."
    @Test func returnCommitsAndThenPressesTheMainButton() throws {
        let (name, line) = (Value(""), Value(""))
        let (surface, _) = show {
            TextField("Your name", text: name, commit: .whenDone)
            Button("Greet", style: .main, key: .return) { line.value = "hello, \(name.value)" }
        }
        surface.keyPressed(.tab)
        try type("world", into: surface)
        #expect(surface.keyPressed(.return))
        #expect(line.value == "hello, world")
    }

    // Spec section 7: "The part with focus (a text field takes letters and its own editing keys)."
    @Test func aKeyThatWritesGoesToTheFieldAndNotToAPartThatHasItAsItsOwn() throws {
        var presses = 0
        let (surface, _) = show {
            TextField("Name", text: Value(""))
            Button("Add", key: Key("a")) { presses += 1 }
            Button("Run", key: .command("r")) { presses += 10 }
        }
        #expect(surface.keyPressed(Key("a")) && presses == 1)
        surface.keyPressed(.tab)
        // Not taken here, so the text view writes the letter. Space, delete and the arrows are its keys too.
        #expect(!surface.keyPressed(Key("a")) && presses == 1)
        #expect(!surface.keyPressed(.space) && !surface.keyPressed(.left) && !surface.keyPressed(.delete))
        // A key with command held writes nothing: it still reaches the part that has it.
        #expect(surface.keyPressed(.command("r")) && presses == 11)
    }

    // "A problem never blocks typing. … It appears when the user stops typing or leaves the field, not at the
    // first key." States: "problem (outline in `color.bad` and a message under the field with a mark)".
    @Test func aProblemShowsAfterAPauseAndNeverBlocksTyping() throws {
        let name = Value("")
        let (surface, nodes) = show {
            TextField("Name", text: name) { $0.contains("/") ? "A name cannot hold a slash. Remove it." : nil }
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        let calm = field.frame.height
        surface.keyPressed(.tab)
        try type("a/b", into: surface)
        #expect(name.value == "a/b" && field.problem == nil)
        // The user stopped typing.
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        #expect(field.problem == "A name cannot hold a slash. Remove it.")
        #expect(field.frame.height > calm)
        #expect(surface.said == "A name cannot hold a slash. Remove it.")
        // Once the text is right the message goes at once, with no wait.
        let editor = try #require(surface.editor)
        editor.selectAll(nil)
        try type("ab", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(field.problem == nil && Double(field.frame.height) == Double(calm))
        // Leaving the field shows a problem without a wait.
        try type("/", into: surface)
        #expect(field.problem == nil)
        surface.keyPressed(.tab)
        #expect(field.problem != nil && name.value == "ab/")
    }

    // "States: empty (placeholder in `color.muted`), filled." "Spoken: 'title, text field, the spring path'."
    @Test func aFieldAtRestShowsItsTextOrItsPlaceholderAndIsSpokenWithItsLabel() throws {
        let title = Value("")
        let (_, nodes) = show { TextField("Title", text: title, placeholder: "Untitled") }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.resting.text == "untitled" && field.resting.ink.name == Token<Color>.muted.name)
        var item = try #require(field.items.first)
        guard case .textField = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Title" && item.value == "")
        title.value = "The Spring Path"
        // What the user wrote is shown as written, whatever case the theme gives labels.
        #expect(field.resting.text == "The Spring Path" && field.resting.ink.name == Token<Color>.ink.name)
        item = try #require(field.items.first)
        #expect(item.value == "The Spring Path")
    }

    @Test func aFieldThatIsOffTakesNoFocusAndAFieldTurnedOffLetsGoOfIt() throws {
        let (on, name) = (Value(false), Value("kept"))
        let (surface, _) = show { TextField("Name", text: name, when: on) }
        surface.keyPressed(.tab)
        #expect(surface.focused == nil && surface.editor == nil)
        on.value = true
        surface.keyPressed(.tab)
        #expect(surface.editor != nil)
        on.value = false
        #expect(surface.focused == nil && surface.editor == nil && name.value == "kept")
    }

    // "Mixed": it shows the word in `color.muted`, and the first change sets the value for all.
    @Test func aMixedFieldShowsTheWordAndStartsEmpty() throws {
        let (name, mixed) = (Value("one"), Value(true))
        let (surface, nodes) = show { TextField("Name", text: name, mixed: mixed) }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.resting.text == "mixed" && field.resting.ink.name == Token<Color>.muted.name)
        #expect(field.items.first?.value == "mixed")
        surface.keyPressed(.tab)
        #expect(surface.editor?.string == "")
        try type("all", into: surface)
        // Things that differ are set when the typing is done, so that escape can still leave them as they are.
        #expect(name.value == "one")
        surface.keyPressed(.return)
        #expect(name.value == "all")
    }

    // "Escape puts back the text the field had when it got focus." A mixed field had no one text: escape
    // leaves every thing with its own, and none with an empty one.
    @Test func escapeInAMixedFieldLeavesTheThingsAsTheyAre() throws {
        let (name, mixed) = (Value("one"), Value(true))
        var told = 0
        let watch = name.watch { told += 1 }
        let (surface, _) = show {
            TextField("Name", text: name, mixed: mixed)
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        try type("x", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "one" && told == 0 && surface.editor?.string == "")
        surface.keyPressed(.tab)
        #expect(name.value == "one" && told == 0)
        // "The first change sets the value for all of them", also when it is the text the value holds already.
        surface.keyPressed(.tab)
        try type("one", into: surface)
        surface.keyPressed(.return)
        #expect(name.value == "one" && told == 1)
        _ = watch
    }

    // CONTROLS, Escape: "Escape in a text field or a text area puts back the text of the focus also after a return
    // took another one, in the field and in the value; a second escape is the window's. A field of things that
    // differed, and a number field, go back to what stood before the typing." After a return gave the things one
    // text, escape while the field has the keyboard puts back each value the return changed, the app's own among
    // them, and the field is mixed again. So also where the app keeps its values out of the history.
    @Test(arguments: [true, false])
    func escapeAfterAReturnInAMixedFieldPutsBackWhatStoodBeforeTheTyping(undo: Bool) throws {
        let (name, mixed, other) = (Value("one", undo: undo), Value(true, undo: undo), Value("two", undo: undo))
        // The app gives its things the text, and they differ no more.
        let watch = name.watch {
            other.value = name.value
            mixed.value = false
        }
        let (surface, nodes) = show {
            TextField("Name", text: name, mixed: mixed)
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("all", into: surface)
        surface.keyPressed(.return)
        #expect(name.value == "all" && other.value == "all" && !mixed.value)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "one" && other.value == "two" && mixed.value && surface.editor?.string == "")
        #expect(!surface.keyPressed(.escape))
        surface.keyPressed(.tab)
        #expect(name.value == "one" && other.value == "two" && field.resting.text == "mixed")
        _ = watch
    }

    // Things that differ get one text from a text that was typed and still stands when the field is left.
    // Typing that was taken back, by undo or by deleting, is no change: each thing keeps its own text.
    @Test func typingTakenBackInAMixedFieldLeavesTheThingsAsTheyAre() throws {
        let (name, mixed) = (Value("one"), Value(true))
        var told = 0
        let watch = name.watch { told += 1 }
        let (surface, nodes) = show {
            TextField("Name", text: name, mixed: mixed)
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("hey", into: surface)
        let editor = try #require(surface.editor)
        editor.insertText("", replacementRange: NSRange(location: 0, length: 3))
        #expect(editor.string == "")
        surface.keyPressed(.tab)
        #expect(name.value == "one" && told == 0 && field.resting.text == "mixed")
        _ = watch
    }

    // "It appears when the user stops typing or leaves the field": escape ends the typing, and the text it
    // puts back is checked as it stands.
    @Test func escapeShowsTheProblemOfTheTextItPutsBack() throws {
        let name = Value("a/b")
        let (surface, nodes) = show { TextField("Name", text: name) { $0.contains("/") ? "No slash." : nil } }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        #expect(field.problem == "No slash.")
        try type("ab", into: surface)
        #expect(field.problem == nil)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "a/b" && field.problem == "No slash.")
    }

    // The text view wears the theme, follows the field when the window is resized, and shows a value that
    // was set from elsewhere.
    @Test func theTextViewWearsTheThemeAndFollowsTheFieldAndItsValue() throws {
        let name = Value("abc")
        let (surface, nodes) = show { TextField("Name", text: name) }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        func ink() -> [Double] {
            guard let color = editor.textColor?.usingColorSpace(.sRGB) else { return [] }
            return [color.redComponent, color.greenComponent, color.blueComponent].map { ($0 * 255).rounded() }
        }
        func wanted() -> [Double] {
            let color = look.theme[.ink]
            return [color.red, color.green, color.blue].map { ($0 * 255).rounded() }
        }
        #expect(ink() == wanted())
        #expect(Double(editor.font?.pointSize ?? 0) == look.theme[.textBody])
        look.choose(.pinned("light"))
        surface.layoutSubtreeIfNeeded()
        #expect(ink() == wanted())
        let before = try #require(editor.host).frame
        surface.setFrameSize(CGSize(width: 400, height: 200))
        surface.layoutSubtreeIfNeeded()
        let after = try #require(editor.host).frame
        #expect(Double(after.width) == Double(before.width) + 100)
        #expect(field.box.width == field.frame.width)
        name.value = "set elsewhere"
        #expect(editor.string == "set elsewhere")
    }

    // A picture of the window holds what the text view holds, where it stands.
    @Test func aPictureShowsWhatIsBeingTyped() throws {
        let (surface, nodes) = show { TextField("Name", text: Value("")) }
        let field = try #require(nodes.first as? EntryNode)
        func inked() throws -> Int {
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let box = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY).insetBy(dx: 2, dy: 2)
            let ground = picture.pixel(Int(box.midX * 2), Int(box.midY * 2))
            var count = 0
            for y in Int(box.minY * 2)..<Int(box.maxY * 2) {
                for x in Int(box.minX * 2)..<Int(box.maxX * 2) where picture.pixel(x, y) != ground { count += 1 }
            }
            return count
        }
        surface.keyPressed(.tab)
        // The empty field shows a cursor and nothing else.
        let empty = try inked()
        #expect(empty > 0)
        try type("MMMM", into: surface)
        #expect(try inked() > empty + 40)
    }

    // With "reduce motion" on, nothing slides, fades, blinks or bounces. The cursor is a view of the system's inside
    // the text view; one is put there here, as the system does in a window that has the keyboard. The system sets it
    // to blink again at every change of the cursor.
    @Test func theCursorStandsStillWhileMotionIsReduced() throws {
        let (surface, _) = show { TextField("Name", text: Value("")) }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        let cursor = NSTextInsertionIndicator(frame: .zero)
        editor.addSubview(cursor)
        cursor.displayMode = .automatic
        try type("ab", into: surface)
        #expect(cursor.displayMode != .visible)
        look.reducesMotion = true
        #expect(cursor.displayMode == .visible)
        cursor.displayMode = .automatic
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        #expect(cursor.displayMode == .visible)
        // A cursor the system hid stays hidden, and beside a selection it is the system's again.
        cursor.displayMode = .hidden
        editor.updateInsertionPointStateAndRestartTimer(true)
        #expect(cursor.displayMode == .hidden)
        cursor.displayMode = .automatic
        editor.updateInsertionPointStateAndRestartTimer(true)
        editor.setSelectedRange(NSRange(location: 0, length: 2))
        #expect(cursor.displayMode == .automatic)
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(cursor.displayMode == .visible)
        look.reducesMotion = false
        #expect(cursor.displayMode == .automatic)
    }

    // The system's text view draws the text where the painter drew it at rest: nothing jumps when the field
    // gets the focus. Read from what the view itself draws in a window.
    @Test func theTextStandsWhereItStoodWhenTheFieldGetsTheFocus() throws {
        let (surface, nodes) = show { TextField("Name", text: Value("Hxgp")) }
        let field = try #require(nodes.first as? EntryNode)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        // Where the painter's text has ink, in points of the surface.
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let inside = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY).insetBy(dx: 2, dy: 2)
        let ground = picture.pixel(Int(inside.maxX * 2) - 1, Int(inside.midY * 2))
        var rest = CGRect.null
        for y in Int(inside.minY * 2)..<Int(inside.maxY * 2) {
            for x in Int(inside.minX * 2)..<Int(inside.maxX * 2) where picture.pixel(x, y) != ground {
                rest = rest.union(CGRect(x: Double(x) / 2, y: Double(y) / 2, width: 0.5, height: 0.5))
            }
        }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        let host = try #require(editor.host)
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        let drawn = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: drawn)
        let scale = Double(drawn.pixelsWide) / Double(host.bounds.width)
        var typed = CGRect.null
        for y in 0..<drawn.pixelsHigh {
            for x in 0..<drawn.pixelsWide where (drawn.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 {
                typed = typed.union(
                    CGRect(
                        x: Double(host.frame.minX) + Double(x) / scale, y: Double(host.frame.minY) + Double(y) / scale,
                        width: 1 / scale, height: 1 / scale))
            }
        }
        #expect(!rest.isNull && !typed.isNull)
        #expect(abs(rest.minX - typed.minX) <= 0.5 && abs(rest.maxX - typed.maxX) <= 1)
        #expect(abs(rest.minY - typed.minY) <= 0.5 && abs(rest.maxY - typed.maxY) <= 0.5)
    }

    // CONTROLS, "Number field": "`align: .end` puts the number before the unit." At rest, while it is typed in, and as it
    // grows and shrinks: the end of the text stays where it is, and a click before a short number puts the cursor there.
    @Test(arguments: [Align.center, .end]) func aTextStandsWhereItIsAlignedAtRestAndWhileItIsTyped(align: Align) throws
    {
        let number = Value(42.0)
        let (surface, nodes) = show { NumberField("Size", number: number, unit: "MB", align: align) }
        let field = try #require(nodes.first as? EntryNode)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        let inside = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY).insetBy(dx: 2, dy: 2)
        /// The first and the last point of the row of the box that hold ink before the unit.
        func ink() throws -> (first: Double, last: Double) {
            surface.layoutSubtreeIfNeeded()
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let ground = picture.pixel(Int(inside.minX * 2), Int(inside.midY * 2))
            let unit = surface.look.fonts.width(
                of: "mb", family: surface.look.theme[.fontMono], size: surface.look.theme[.textBody], bold: false)
            let end = inside.maxX - unit - surface.look.theme[.space3]
            let columns = (Int(inside.minX * 2)..<Int(end * 2)).filter { x in
                (Int(inside.minY * 2)..<Int(inside.maxY * 2)).contains { picture.pixel(x, $0) != ground }
            }
            let (first, last) = (try #require(columns.first), try #require(columns.last))
            return (Double(first) / 2, Double(last) / 2)
        }
        let rest = try ink()
        #expect(rest.first > inside.midX - 30)
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        let host = try #require(editor.host)
        let line = editor.line
        /// Where the text ends in the window, and how far it is scrolled in its view.
        func end() -> (at: Double, scrolled: Double) {
            let wide = surface.look.fonts.width(
                of: editor.string, family: surface.look.theme[.fontMono], size: surface.look.theme[.textBody],
                bold: false)
            let scrolled = Double(editor.enclosingScrollView?.documentVisibleRect.minX ?? 0)
            return (host.box.minX - scrolled + wide, scrolled)
        }
        func free(_ wide: Double) -> Double { align == .end ? line.maxX : line.midX + wide / 2 }
        #expect(abs(end().at - rest.last) <= 2)
        for typed in ["7", "71", "712.5", "71"] {
            editor.selectAll(nil)
            editor.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
            let now = end()
            let wide = now.at + now.scrolled - host.box.minX
            #expect(abs(now.at - free(wide)) < 0.01 && now.scrolled == 0, "\(typed)")
            #expect(editor.string == typed)
        }
        // One that is wider than its box fills it, with the cursor at its end in view.
        editor.insertText(String(repeating: "1", count: 80), replacementRange: NSRange(location: 2, length: 0))
        #expect(host.box.width == line.width && end().scrolled > 0)
        editor.selectAll(nil)
        editor.insertText("71", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(end().scrolled == 0 && host.box.width < line.width)
        // A press in the box before the text is one on the text: it is no smaller to hit than another.
        #expect(line.contains(CGPoint(x: line.minX + 1, y: line.midY)) && host.box.minX > line.minX + 1)
        // Escape puts the old number back in its place.
        surface.keyPressed(.escape)
        #expect(editor.string == "42" && number.value == 42 && end().scrolled == 0)
        surface.focus(nil)
        let again = try ink()
        #expect(again == rest)
    }

    // A value that is wrong before anyone typed shows its problem too: when the field first shows, and when
    // the value is set from elsewhere.
    @Test func aValueThatIsWrongAtRestShowsItsProblem() throws {
        let name = Value("a/b")
        let (surface, nodes) = show { TextField("Name", text: name) { $0.contains("/") ? "No slash." : nil } }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.problem == "No slash." && surface.said == "")
        name.value = "ab"
        #expect(field.problem == nil)
        name.value = "a/"
        #expect(field.problem == "No slash.")
    }

    // "The message says what is wrong and how to fix it": all of it is shown, on as many lines as the
    // field's width makes of it. No word is cut off.
    @Test func aLongMessageIsWrappedUnderTheFieldAndNeverCut() throws {
        let text = "A name cannot hold a slash, a colon or a line break. Remove them, then press return."
        let (surface, nodes) = show { TextField("Name", text: Value("a/b")) { _ in text }.width(.fixed(140)) }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.message.count > 2 && field.message.joined(separator: " ") == text)
        let small = (look.theme[.textSmall] * look.theme[.lineHeightFactor]).rounded(.up)
        #expect(Double(field.frame.height) >= Double(field.box.maxY) + Double(field.message.count) * small)
        // A problem that was there from the start is not called out. It is text after the field, to be read.
        #expect(surface.said == "")
        let read = try #require(field.items.last)
        guard case .text = read.role else {
            Issue.record("spoken as \(read.role)")
            return
        }
        #expect(read.name == text && field.items.count == 2)
    }

    // Spec section 7: the focus ring stands outside the control's edge. A message shows under the field that has the
    // keyboard: the ring ends above its first line, in every theme and round every kind of field.
    @Test(arguments: ["dark", "light", "dark-contrast", "light-contrast"])
    func theFocusRingEndsAboveTheMessageUnderAField(theme: String) throws {
        look.choose(.pinned(theme))
        let kinds: [any Part] = [
            TextField("Name", text: Value("a/b")) { _ in "No slash." },
            TextArea("Note", text: Value("a/b")) { _ in "No slash." },
            NumberField("Opacity", number: Value(500), range: 0...100),
            ColorField("Fill", color: Value(.token(.accent))),
        ]
        for kind in kinds {
            let (surface, nodes) = show { kind }
            let field = try #require(nodes.first as? EntryNode)
            surface.focus(field)
            if kind is ColorField {
                surface.editor?.selectAll(nil)
                try type("mud", into: surface)
                surface.keyPressed(.return)
            }
            surface.layoutSubtreeIfNeeded()
            try #require(!field.message.isEmpty && surface.focused === field, "\(theme): \(kind)")
            let lines = Double(field.message.count) * look.theme.lineHeight(.textSmall)
            let ring = field.ring(in: look.theme)
            #expect(ring.maxY <= field.frame.maxY - lines, "\(theme): \(kind)")
        }
    }

    // Spec section 6: "A text field has its own undo while you type in it." The steps are the system's, kept
    // in the window's undo list, and they end with the typing.
    @Test func typingCanBeUndoneWhileTheFieldHasTheFocusAndNotAfter() throws {
        let name = Value("first")
        let (surface, _) = show {
            TextField("Name", text: name)
            Button("Other") {}
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        let undo = try #require(editor.undoManager)
        try type("second", into: surface)
        #expect(name.value == "second" && undo.canUndo)
        undo.undo()
        #expect(editor.string == "first" && name.value == "first")
        editor.selectAll(nil)
        try type("third", into: surface)
        #expect(undo.canUndo)
        surface.keyPressed(.tab)
        #expect(name.value == "third" && !undo.canUndo)
    }

    // SPEC 9, "Switching while running redraws every window once": the system's text views wear the new
    // theme in the same turn, a field's and a text area's, each while it is typed in. And a switch between
    // themes that differ only in colour measures nothing again; one that changes a size does.
    @Test func aThemeSwitchRecoloursTheTextViewsAndLaysOutOnlyWhenASizeChanged() throws {
        let (surface, _) = show {
            TextField("Title", text: Value("the spring path"))
            TextArea("Notes", text: Value("one\ntwo"))
        }
        func ink(_ view: NSTextView) -> [Int] {
            let color = view.textColor?.usingColorSpace(.sRGB)
            return [color?.redComponent, color?.greenComponent, color?.blueComponent].map {
                Int((($0 ?? -1) * 255).rounded())
            }
        }
        surface.keyPressed(.tab)
        surface.keyPressed(.tab)
        let area = try #require(surface.editor)
        #expect(!area.isFieldEditor)
        look.choose(.pinned("light"))
        #expect(ink(area) == Array(look.theme[.ink].bytes.prefix(3)))
        look.choose(.pinned("dark"))
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        #expect(editor.isFieldEditor)
        surface.layoutSubtreeIfNeeded()
        let laid = surface.counts.layouts
        look.choose(.pinned("light"))
        let light = Array(look.theme[.ink].bytes.prefix(3))
        #expect(ink(editor) == light)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == laid)
        // Also when the theme keeps its name: one without a contrast twin is corrected and called the same.
        surface.themeChanged(to: look.theme.corrected())
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == laid)
        // The same theme told again means that something else of the look changed, such as "reduce motion".
        surface.themeChanged(to: look.theme.corrected())
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == laid + 1)
        look.setTextStep(look.theme.textSteps.count - 1)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == laid + 2)
    }

    // SPEC 7: "The commands of workspaces are off in a window that has none", so their key writes nothing there, also before
    // the first workspace of the app is shown, whether a shortcut set gave it or the app.
    @Test(arguments: [false, true], [false, true]) func aKeyOfAWorkspaceCommandWritesNothingWithoutWorkspaces(
        area: Bool, bySet: Bool
    ) throws {
        let (surface, _) = show {
            if area { TextArea("Notes", text: Value("abcd")) } else { TextField("Name", text: Value("abcd")) }
        }
        let key = Key("n", [.control, .option])
        let set = ShortcutSet("Moved", keys: bySet ? [Desk.next: [key]] : [:])
        surface.commands = CommandBook(shortcuts: Shortcuts(builtIn: [set], active: "Moved")) {
            bySet ? [] : [.standard(Desk.next, keys: [key])]
        }
        let window = NSWindow(contentRect: surface.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        defer { window.close() }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        editor.setSelectedRange(NSRange(location: 1, length: 2))
        func press(_ code: UInt16, _ letter: String, writes sign: String) throws {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.control, .option], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: sign, charactersIgnoringModifiers: letter,
                isARepeat: false, keyCode: code)
            editor.keyDown(with: try #require(event))
        }
        try press(45, "n", writes: "˜")
        #expect(editor.string == "abcd" && editor.selectedRange() == NSRange(location: 1, length: 2))
        // A key that no command has is the system's, which writes its sign.
        try press(38, "j", writes: "∆")
        #expect(editor.string == "a∆d")
    }

    // docs/commands.md, "Which command gets a key press": the key of a workspace with ⌥ held opens it from a text too, and the
    // text is taken as by a click elsewhere. Every other key with ⌥ writes its sign.
    @Test(arguments: [false, true]) func theKeyOfAWorkspaceOpensItFromAText(area: Bool) throws {
        let (text, current) = (Value("abcd"), Value("edit"))
        var ran = 0
        let (surface, _) = show {
            Workspaces(current: current) {
                Workspace("edit", key: Key("1", [.option, .shift])) {
                    Panel("notes") { if area { TextArea("Notes", text: text) } else { TextField("Name", text: text) } }
                }
                Workspace("export", key: Key("5", [.option, .shift])) { Panel("formats") { Text("formats") } }
                Workspace("sound", key: Key("6")) { Panel("mix") { Text("mix") } }
            }
        }
        surface.commands = CommandBook {
            (surface.desk?.desk.commands ?? []) + [Command("c", name: "c", key: Key("j", .option)) { ran += 1 }]
        }
        let window = NSWindow(contentRect: surface.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        defer { window.close() }
        surface.layoutSubtreeIfNeeded()
        for _ in 0..<9 where surface.editor == nil { surface.keyPressed(.tab) }
        let editor = try #require(surface.editor)
        editor.setSelectedRange(NSRange(location: 1, length: 2))
        /// The press as the system gives it: offered to the window first, and then a key press.
        func press(_ code: UInt16, _ letter: String, writes sign: String, _ held: NSEvent.ModifierFlags) throws {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: held, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: sign,
                    charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code))
            if !window.performKeyEquivalent(with: event) { editor.keyDown(with: event) }
        }
        try press(38, "j", writes: "∆", .option)
        #expect(editor.string == "a∆d" && ran == 0)
        // Without ⌥ a key is the text's, whatever has it.
        try press(22, "6", writes: "6", [])
        #expect(editor.string == "a∆6d" && current.value == "edit")
        try press(23, "%", writes: "ﬁ", [.option, .shift])
        #expect(current.value == "export" && text.value == "a∆6d")
    }

    // The line that is typed in reads as the painter draws it: "-5" does not turn into "5-" in a window that reads from
    // the right. A text with a letter takes the direction of its first one.
    @Test func aLineWithoutALetterIsTypedFromLeftToRight() throws {
        let (surface, _) = show { TextField("Name", text: Value("-5")) }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        #expect(editor.baseWritingDirection == .leftToRight)
        for (typed, direction) in [("7", NSWritingDirection.leftToRight), ("ש", .natural), ("8", .natural)] {
            try type(typed, into: surface)
            #expect(editor.baseWritingDirection == direction, "after \(typed)")
        }
        editor.selectAll(nil)
        try type("9", into: surface)
        #expect(editor.baseWritingDirection == .leftToRight)
        // The way it reads is no step of the typing: the steps before it are still there, both ways.
        let steps = try #require(editor.undoManager)
        steps.undo()
        #expect(editor.baseWritingDirection == (editor.string.contains("ש") ? .natural : .leftToRight))
        #expect(steps.canRedo)
        steps.redo()
        #expect(editor.string == "9" && editor.baseWritingDirection == .leftToRight)
    }

    /// Holds the cursor of a one-line field to the part of the text that the field shows.
    private func shows(_ surface: Surface, _ when: String) throws {
        let editor = try #require(surface.editor)
        surface.layoutSubtreeIfNeeded()
        let layout = try #require(editor.textLayoutManager)
        let start = layout.documentRange.location
        let spot = try #require(
            layout.textContentManager?.location(start, offsetBy: editor.selectedRange().location))
        var cursor: Double?
        layout.enumerateTextSegments(in: NSTextRange(location: spot), type: .standard) { _, box, _, _ in
            cursor = box.minX
            return false
        }
        let (at, seen) = (
            max(try #require(cursor), 0), try #require(editor.enclosingScrollView).documentVisibleRect
        )
        #expect(at >= seen.minX - 0.5 && at <= seen.maxX, "\(when): \(at) in \(seen)")
    }

    // A letter that turns a line wider than its field, and the undo that turns it back, leave the cursor in view.
    @Test(arguments: [0, 10, 40]) func aLineThatTurnsWhileItIsTypedKeepsItsCursorInView(at place: Int) throws {
        let digits = String(repeating: "1234567890", count: 4)
        let (surface, _) = show { TextField("Name", text: Value(digits)).width(.fixed(120)) }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        editor.setSelectedRange(NSRange(location: place, length: 0))
        editor.scrollRangeToVisible(editor.selectedRange())
        try shows(surface, "before")
        try type("ש", into: surface)
        try shows(surface, "typed")
        editor.undoManager?.undo()
        try shows(surface, "undone")
        editor.undoManager?.redo()
        try shows(surface, "done again")
    }

    // CONTROLS, "Text field": "focus (ring and cursor)": also after an undo and a redo that bring back a text wider than the
    // field, whatever was typed between.
    @Test(arguments: [false, true]) func anUndoThatBringsBackALongTextShowsTheCursor(mirrored: Bool) throws {
        let digits = String(repeating: "1234567890", count: 4)
        let (surface, _) = show { TextField("Name", text: Value(digits)).width(.fixed(120)) }
        surface.mirrored = mirrored
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        editor.selectAll(nil)
        editor.deleteBackward(nil)
        for letter in ["1", "ש", "4"] { try type(letter, into: surface) }
        let steps = try #require(editor.undoManager)
        while steps.canUndo { steps.undo() }
        #expect(editor.string == digits)
        try shows(surface, "undone")
        while steps.canRedo { steps.redo() }
        try shows(surface, "done again")
    }

    @Test func anUndoInALongTextAreaShowsTheCursor() throws {
        let lines = (0..<200).map { "line \($0)" }.joined(separator: "\n")
        let (surface, _) = show { TextArea("Notes", text: Value(lines)).height(.fixed(120)) }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        editor.setSelectedRange(NSRange(location: (lines as NSString).length, length: 0))
        try type("x", into: surface)
        editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
        let scroll = try #require(editor.enclosingScrollView)
        #expect(scroll.documentVisibleRect.minY < 1)
        editor.undoManager?.undo()
        #expect(editor.string == lines)
        surface.layoutSubtreeIfNeeded()
        // The cursor is at the end of the text, in its last line.
        let left = editor.frame.height - scroll.documentVisibleRect.maxY
        #expect(left < 20 && editor.frame.height > 1000, "\(left) points under what shows")
    }

    // The key of a workspace command that the app took out belongs to no command, so it is the text's again.
    @Test func theKeyOfARemovedWorkspaceCommandIsNoCommands() {
        let (surface, _) = show { TextField("Name", text: Value("")) }
        let key = Key("n", [.control, .option])
        let set = ShortcutSet("Moved", keys: [Desk.next: [key]])
        func book(_ commands: [Command]) -> CommandBook {
            CommandBook(shortcuts: Shortcuts(builtIn: [set], active: "Moved")) { commands }
        }
        #expect(book([]).has(key, on: surface))
        #expect(!book([.remove(Desk.next)]).has(key, on: surface))
    }

    // SPEC 4: "A tool window takes the keyboard only while a part in it needs keys." A press on a part that
    // is typed in, or that records a key, needs it; a press on a button does not.
    @Test func aToolWindowNeedsTheKeyboardOnlyForAPartThatTakesKeys() throws {
        let (surface, nodes) = show {
            TextField("Name", text: Value(""))
            KeyField("Shortcut", key: Value(nil))
            Button("Go") {}
        }
        func middle(_ index: Int) -> CGPoint { CGPoint(x: nodes[index].frame.midX, y: nodes[index].frame.midY) }
        #expect(surface.needsKeys(at: middle(0)) && surface.needsKeys(at: middle(1)))
        #expect(!surface.needsKeys(at: middle(2)) && !surface.needsKeys(at: CGPoint(x: 1, y: 1)))
        // Reached by the tab key, the part that has the focus says it.
        #expect(!surface.needsPanelToBecomeKey)
        surface.keyPressed(.tab)
        #expect(surface.needsPanelToBecomeKey)
    }

    // SPEC 4: "A tool window takes the keyboard only while a part in it needs keys." The arrows walk the rows of a
    // list and ⌘C copies a text that can be selected. A slider and a select are worked by the press itself; the menu
    // that opens has every key (CONTROLS, "Menu"), whichever part opened it.
    @Test func aToolWindowNeedsTheKeyboardForAListATextThatIsCopiedAndAnOpenMenu() throws {
        let (surface, _) = show {
            List(ListValue(["window", "label"]), selected: Value<Int?>(nil), named: "Kinds") { Text($0) }
            Text("written here", selectable: true)
            Slider("Size", number: Value(0.5))
            Select("Edge", options: ["warn", "cut"], selected: Value(0))
        }
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let nodes = try #require(surface.root.map(all))
        func needs(_ node: Node?) throws -> Bool {
            let box = try #require(node).frame
            return surface.needsKeys(at: CGPoint(x: box.minX + 8, y: box.minY + 8))
        }
        #expect(try needs(nodes.first { $0 is RowsNode }))
        #expect(try needs(nodes.last { $0 is TextNode && $0.takesFocus }))
        #expect(try !needs(nodes.first { $0 is SliderNode }))
        let select = try #require(nodes.first { $0 is SelectNode })
        #expect(try !needs(select))
        surface.focus(select)
        #expect(!surface.needsPanelToBecomeKey)
        surface.keyPressed(.space)
        #expect(surface.overlay != nil && surface.needsPanelToBecomeKey)
        surface.keyPressed(.escape)
        #expect(surface.overlay == nil && !surface.needsPanelToBecomeKey)
    }

    // SPEC 7: "The part with focus (a text field takes letters and its own editing keys)" comes before the window and
    // the app. A command may have one of those keys, and the menu bar then has it too: the press is taken at the offer
    // that comes before the bar's, and does in the text what it does without the command. While a word is composed every
    // key is the input method's. A key the field has no use for runs the command, once.
    @Test(arguments: [false, true], [false, true]) func aFieldThatIsTypedInKeepsItsKeysFromACommand(
        area: Bool, mirrored: Bool
    ) throws {
        var ran: [Key] = []
        let (left, home, six, five) = (Key.left, Key("a", .control), Key.function(6), Key.function(5))
        let (start, more, line) = (Key.left.holding(.command), Key("k", .command), Key("j", .control))
        let (surface, _) = show {
            if area { TextArea("Notes", text: Value("abcd")) } else { TextField("Name", text: Value("abcd")) }
        }
        surface.mirrored = mirrored
        surface.commands = CommandBook {
            [left, home, six, five, start, more, line].enumerated().map { place, key in
                Command("c.\(place)", name: "c \(place)", key: key) { ran.append(key) }
            }
        }
        let window = NSWindow(contentRect: surface.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        defer { window.close() }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        try #require(window.firstResponder === editor)
        /// Offers the press as the system does before the menu bar is asked.
        func offer(_ code: Int, _ sign: String, _ held: NSEvent.ModifierFlags) throws -> Bool {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: held, timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: sign, charactersIgnoringModifiers: sign, isARepeat: false,
                keyCode: UInt16(code))
            return window.performKeyEquivalent(with: try #require(event))
        }
        func sign(_ code: Int) throws -> String { String(Character(try #require(UnicodeScalar(code)))) }
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(try offer(123, sign(NSLeftArrowFunctionKey), [.function, .numericPad]))
        #expect(editor.selectedRange() == NSRange(location: 1, length: 0))
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(try offer(0, "a", .control))
        #expect(editor.selectedRange() == NSRange(location: 0, length: 0))
        // With ⌘ held too where the text view has the key: to the start of the line, and back to it.
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(try offer(123, sign(NSLeftArrowFunctionKey), [.function, .numericPad, .command]))
        #expect(editor.selectedRange() == NSRange(location: 0, length: 0))
        editor.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(try offer(123, sign(NSLeftArrowFunctionKey), [.function, .numericPad, .command, .shift]))
        #expect(editor.selectedRange() == NSRange(location: 0, length: 2))
        #expect(ran.isEmpty)
        #expect(try offer(40, "k", .command))
        // The text view does nothing with ⌃J, so the command has it.
        #expect(try offer(38, "j", .control))
        #expect(ran == [more, line])
        ran = []
        #expect(try offer(96, sign(NSF5FunctionKey), .function))
        #expect(ran == [five] && editor.string == "abcd")
        ran = []
        editor.setMarkedText(
            "ka", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        try #require(editor.hasMarkedText())
        #expect(try offer(97, sign(NSF6FunctionKey), .function))
        #expect(ran.isEmpty)
        editor.unmarkText()
        #expect(try offer(97, sign(NSF6FunctionKey), .function))
        #expect(ran == [six])
    }

    /// A window that notes who has the keyboard: no window of an app that is not the front one ever has it.
    private final class Keyed: NSPanel {
        static weak var key: NSWindow?
        var shows = true
        override var isVisible: Bool { shows }
        override var isKeyWindow: Bool { Self.key === self }
        override func makeKey() { Self.key = self }
    }

    // CONTROLS, "Menu": "escape closes". A menu opened by a press in a window without the keyboard, as in a tool
    // window or by a right click, takes it, and SPEC 4: "only while a part in it needs keys".
    @Test func anOpenMenuHasTheKeyboardAndItGoesBackAsTheMenuCloses() throws {
        let nodes = (0..<2).map { _ in show { Select("Edge", options: ["warn", "cut"], selected: Value(0)) } }
        let windows = nodes.map { shown in
            let window = Keyed(contentRect: shown.surface.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = shown.surface
            return window
        }
        defer { for window in windows { window.close() } }
        let (main, tool, surface, select) = (windows[0], windows[1], nodes[1].surface, nodes[1].nodes[0])
        func press() {
            let place = CGPoint(x: select.frame.midX, y: select.frame.maxY - 8)
            surface.pointerDown(at: place)
            surface.pointerUp(at: place)
        }
        main.makeKey()
        press()
        #expect(surface.overlay != nil && tool.isKeyWindow)
        surface.keyPressed(.escape)
        #expect(surface.overlay == nil && main.isKeyWindow)
        // A window the user went to meanwhile keeps it.
        let other = Keyed(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        defer { other.close() }
        press()
        other.makeKey()
        surface.closeOverlay()
        #expect(other.isKeyWindow)
        // A window that is minimised or closed by then does not get it back: nobody would see where the keys go.
        main.makeKey()
        press()
        main.shows = false
        surface.closeOverlay()
        #expect(tool.isKeyWindow)
        other.makeKey()
        // A menu that no press or key asked for takes the keyboard from nobody.
        surface.open(MenuStack([], at: .zero), for: select) { size, _ in CGRect(origin: .zero, size: size) }
        #expect(other.isKeyWindow)
    }

    // CONTROLS, "Main button": "return presses it while the focus is inside the panel or workspace that shows
    // it, unless a text area has focus." "Text field": "Return commits, then presses the window's main button
    // if there is one."
    @Test func returnPressesTheMainButtonFromAFieldAndFromNowhereButNotFromATextArea() throws {
        let (name, notes) = (Value(""), Value(""))
        var pressed = 0
        let (surface, _) = show {
            TextField("Name", text: name, commit: .whenDone)
            TextArea("Notes", text: notes)
            Button("Export", style: .main) { pressed += 1 }
        }
        #expect(surface.keyPressed(.return) && pressed == 1)
        surface.keyPressed(.tab)
        try type("a", into: surface)
        #expect(surface.keyPressed(.return) && pressed == 2 && name.value == "a")
        surface.keyPressed(.tab)
        // In a text area return writes a line.
        #expect(surface.keyPressed(.return) && pressed == 2 && notes.value == "\n")
    }

    // The same line holds for a main button that has a key of its own: return presses it as well as its key.
    @Test func returnPressesAMainButtonThatHasAKeyOfItsOwn() throws {
        var pressed = 0
        let (surface, _) = show {
            TextField("Name", text: Value(""))
            Button("Export", style: .main, key: .command("e")) { pressed += 1 }
        }
        #expect(surface.keyPressed(.return) && pressed == 1)
        #expect(surface.keyPressed(.command("e")) && pressed == 2)
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.return) && pressed == 3)
    }

    // SPEC 7: "1. The part with focus (a text field takes letters and its own editing keys)." A button whose
    // own key is one of those does not take it from the field that is typed in.
    @Test(arguments: [
        Key.command("a"), .command("z"), .command("z").holding(.shift), .command("v"), Key("a", .control),
    ])
    func aFieldsEditingKeysAreItsOwnWhileItIsTypedIn(key: Key) throws {
        var pressed = 0
        let (surface, _) = show {
            TextField("Name", text: Value("abc"))
            Button("All", key: key) { pressed += 1 }
        }
        #expect(surface.keyPressed(key) && pressed == 1)
        surface.keyPressed(.tab)
        #expect(surface.editor != nil)
        #expect(!surface.keyPressed(key) && pressed == 1)
    }

    // SPEC 6: "A text field has its own undo while you type in it." Each text view has a list of its own: a
    // field that is left takes no step of a text area with it, and no other part's undo reaches into a view.
    @Test func everyTextViewHasAnUndoListOfItsOwn() throws {
        let (surface, nodes) = show {
            TextArea("Notes", text: Value(""))
            TextField("Name", text: Value(""))
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        let area = try #require(surface.editor)
        try type("a note", into: surface)
        #expect(area.undoManager?.canUndo == true)
        surface.keyPressed(.tab)
        let field = try #require(surface.editor)
        #expect(field !== area && field.undoManager !== area.undoManager)
        try type("a name", into: surface)
        surface.keyPressed(.tab)
        #expect(surface.editor == nil)
        // The area kept its steps while another part had the keyboard.
        surface.keyPressed(Key.tab.holding(.shift))
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(surface.editor === area && area.string == "a note")
        #expect(area.undoManager?.canUndo == true)
        area.undo(nil)
        #expect(area.string == "")
        #expect(nodes.count == 3)
    }

    // A press on no control lets the focus go, as leaving by tab does: what was typed is taken, the ring and
    // the text view go. Tab then moves on from where the focus was, not from the top.
    @Test func aPressBesideEveryControlLetsTheFocusGoAndTabMovesOnFromThere() throws {
        let name = Value("old")
        let (surface, nodes) = show {
            Button("First") {}
            TextField("Name", text: name, commit: .whenDone)
            Button("Last") {}
        }
        surface.keyPressed(.tab)
        surface.keyPressed(.tab)
        try type("new", into: surface)
        #expect(surface.focused === nodes[1] && name.value == "old")
        let beside = CGPoint(x: 150, y: 190)
        surface.pointerDown(at: beside)
        surface.pointerUp(at: beside)
        #expect(surface.focused == nil && surface.editor == nil && name.value == "new")
        surface.keyPressed(.tab)
        #expect(surface.focused === nodes[2])
        surface.pointerDown(at: beside)
        surface.pointerUp(at: beside)
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(surface.focused === nodes[1])
    }

    // A value set from elsewhere is checked as it stands, also when a field's first change empties it.
    @Test func aFieldThatIsEmptiedBeforeItEverHadTheKeyboardShowsItsProblem() throws {
        let name = Value("abc")
        let (_, nodes) = show { TextField("Name", text: name) { $0.isEmpty ? "Give it a name." : nil } }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.problem == nil)
        name.value = ""
        #expect(field.problem == "Give it a name.")
    }

    // "Typing that is taken back … is no change", and any other typing is one: a value set from elsewhere while the
    // field has the keyboard is what the typing after it is measured by, not the text of the focus.
    @Test func afterAChangeFromElsewhereTheTextOfTheFocusCanBeTypedAgain() throws {
        let name = Value("one")
        let (surface, _) = show {
            TextField("Name", text: name, commit: .whenDone)
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        name.value = "two"
        let editor = try #require(surface.editor)
        #expect(editor.string == "two")
        editor.selectAll(nil)
        try type("one", into: surface)
        surface.keyPressed(.return)
        #expect(name.value == "one" && editor.string == "one")
        // Leaving it with nothing typed since the last change sets nothing.
        name.value = "three"
        surface.keyPressed(.tab)
        #expect(name.value == "three")
    }

    // "It appears when the user stops typing": a return ends the typing also where the app wrote the typed text in
    // its own way meanwhile.
    @Test func returnShowsTheProblemOfATextTheAppWroteAnew() throws {
        let name = Value("")
        let watch = name.watch { name.value = name.value.uppercased() }
        let (surface, nodes) = show { TextField("Name", text: name) { $0.contains("/") ? "No slash." : nil } }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("a/b", into: surface)
        #expect(name.value == "A/B" && surface.editor?.string == "A/B" && field.problem == nil)
        surface.keyPressed(.return)
        #expect(field.problem == "No slash.")
        _ = watch
    }

    // CONTROLS, "Escape": a change from elsewhere, as by a command, while the field has the keyboard is what escape
    // goes back to from then on, also past the field's own return; and an undo of the command is one again.
    @Test(arguments: [TextField.Commit.everyKey, .whenDone])
    func escapeGoesBackToTheLastChangeFromElsewhere(commit: TextField.Commit) throws {
        let name = Value("first")
        let (surface, _) = show { TextField("Name", text: name, commit: commit) }
        let history = History(.builtIn)
        surface.history = history
        surface.keyPressed(.tab)
        history.run("add") { name.value = "" }
        // Nothing is typed since: escape is the window's.
        #expect(!surface.keyPressed(.escape) && name.value == "")
        try type("q", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "" && surface.editor?.string == "" && !surface.keyPressed(.escape))
        try type("taken", into: surface)
        surface.keyPressed(.return)
        #expect(name.value == "taken" && surface.keyPressed(.escape) && name.value == "")
        #expect(surface.keyPressed(.command("z")))
        #expect(name.value == "first" && surface.editor?.string == "first")
        try type("x", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "first" && surface.editor?.string == "first" && !surface.keyPressed(.escape))
    }

    // What the app makes of the typed text is no change from elsewhere: escape puts back the text of the focus.
    @Test func escapeGoesBackPastWhatTheAppMadeOfTheTypedText() throws {
        let name = Value("ONE")
        let watch = name.watch { name.value = name.value.uppercased() }
        let (surface, _) = show { TextField("Name", text: name) }
        surface.keyPressed(.tab)
        try type("two", into: surface)
        #expect(name.value == "TWO" && surface.editor?.string == "TWO")
        surface.keyPressed(.return)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "ONE" && surface.editor?.string == "ONE")
        _ = watch
    }

    // The same for things that differ: after a change from elsewhere escape brings back neither what a return
    // before it changed, nor an empty text for things that differ no more; and things that differ again are "mixed".
    @Test func escapeInAFieldOfThingsThatDifferGoesBackToTheLastChangeFromElsewhere() throws {
        let (name, mixed) = (Value("one"), Value(true))
        let (surface, _) = show { TextField("Name", text: name, mixed: mixed) }
        surface.keyPressed(.tab)
        try type("all", into: surface)
        surface.keyPressed(.return)
        name.value = "command"
        mixed.value = false
        #expect(surface.editor?.string == "command")
        try type("x", into: surface)
        surface.keyPressed(.return)
        #expect(surface.keyPressed(.escape))
        #expect(name.value == "command" && surface.editor?.string == "command" && !mixed.value)
        // Undo of that command: they differ again, and the field starts empty again.
        name.value = "one"
        mixed.value = true
        #expect(surface.editor?.string == "" && !surface.keyPressed(.escape))
        // They agree on the text the value holds already.
        mixed.value = false
        #expect(surface.editor?.string == "one" && !surface.keyPressed(.escape))
    }

    // A value set from elsewhere is checked as it stands, also while the field has the keyboard: the message of
    // the text that was typed goes with that text.
    @Test func aChangeFromElsewhereTakesAwayTheProblemOfTheTypedText() throws {
        let name = Value("ab")
        let (surface, nodes) = show {
            TextField("Name", text: name, commit: .whenDone) { $0.contains("/") ? "No slash." : nil }
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("a/b", into: surface)
        surface.keyPressed(.return)
        #expect(field.problem == "No slash.")
        name.value = "ok"
        #expect(surface.editor?.string == "ok" && field.problem == nil)
        name.value = "c/d"
        #expect(field.problem == "No slash.")
    }

    // SPEC 10: "Text that does not fit is cut with "…" at the end … The full text is in the tooltip and is what the
    // screen reader speaks." A field may be narrower than its label.
    @Test func aLabelWiderThanItsFieldIsCutAndWholeInItsTooltip() throws {
        let label = "the name of the new task"
        let (surface, nodes) = show { TextField(label, text: Value("")).width(.fixed(80)) }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.items.first?.name == label && field.told(at: .zero)?.line == label)
        // Nothing of the label is drawn past the field: the pixels beside it are the window's ground.
        let picture = try held(by: surface, ground: look.theme[.bg].cgColor)
        let scale = Painter.pictureScale
        let ground = picture.pixel(0, 0)
        let beside = Int((field.frame.maxX + 1) * scale)..<Int((field.frame.maxX + 60) * scale)
        let line = Int(field.frame.minY * scale)..<Int((field.frame.minY + field.box.minY - 4) * scale)
        #expect(line.allSatisfy { y in beside.allSatisfy { picture.pixel($0, y) == ground } })
        // One that fits has no tooltip, and a hint of the field's own comes before the label.
        let (_, wide) = show { TextField(label, text: Value("")) }
        #expect(wide.first?.told(at: .zero) == nil)
        let (_, hinted) = show { TextField(label, text: Value("")).hint("what to do").width(.fixed(80)) }
        #expect(hinted.first?.told(at: .zero)?.line == "what to do")
    }

    // SPEC 10: "Text that does not fit is cut with "…" … The full text is in the tooltip." In a field that is the
    // text at rest and the placeholder; a field's own text that fits has no tooltip.
    @Test func aCutTextOfAFieldIsWholeInItsTooltip() throws {
        let long = "the spring path along the river"
        let (_, nodes) = show {
            TextField("Title", text: Value(long)).width(.fixed(80))
            TextField("Title", text: Value(""), placeholder: long).width(.fixed(80))
            TextField("Title", text: Value(long), when: Value(false)).width(.fixed(80))
            SearchField(long, text: Value("")).width(.fixed(80))
            TextArea("Notes", text: Value(""), placeholder: long).width(.fixed(80))
        }
        let fields = nodes.compactMap { $0 as? EntryNode }
        try #require(fields.count == 5)
        for field in fields {
            let middle = CGPoint(x: field.box.midX, y: field.box.midY)
            #expect(field.told(at: middle) == Told(name: "", key: nil, line: long, isVerbatim: true))
        }
        // The label over the box is another text, and it fits.
        #expect(fields[0].told(at: .zero) == nil)
        // Both cut: the pointer is told of the one it is on, the keyboard of the label.
        let label = "the name of the new task"
        let (_, both) = show { TextField(label, text: Value(long)).width(.fixed(80)) }
        let field = try #require(both.first as? EntryNode)
        let points = [CGPoint(x: field.box.midX, y: field.box.midY), .zero, nil]
        #expect(points.map { field.told(at: $0)?.line } == [long, label, label])
        let (_, short) = show {
            TextField("Title", text: Value("spring"))
            SearchField("Search", text: Value(""))
            TextArea("Notes", text: Value(long + long), placeholder: long)
            TextField("Title", text: Value(long)).hint("what to do").width(.fixed(80))
        }
        let told = short.compactMap { $0 as? EntryNode }.map { $0.told(at: CGPoint(x: $0.box.midX, y: $0.box.midY)) }
        #expect(told.map { $0?.line } == [nil, nil, nil, "what to do"])
    }

    // SPEC 19: while a field is typed in, the system's text view shows the text. It scrolls and is not cut, so no
    // tooltip lies by the typing; the placeholder is cut there too until the first letter.
    @Test func aTextThatIsTypedInHasNoTooltip() throws {
        let long = "the spring path along the river"
        let (surface, nodes) = show {
            TextField("Title", text: Value(""), placeholder: long).width(.fixed(80))
            TextArea("Notes", text: Value(""), placeholder: long).width(.fixed(80))
        }
        let fields = nodes.compactMap { $0 as? EntryNode }
        try #require(fields.count == 2)
        for field in fields {
            let middle = CGPoint(x: field.box.midX, y: field.box.midY)
            surface.focus(field)
            #expect(field.told(at: middle)?.line == long)
            try type("a walk that is longer than its field", into: surface)
            #expect(field.told(at: middle) == nil && field.told(at: nil) == nil)
        }
        surface.focus(nil)
        let middle = CGPoint(x: fields[0].box.midX, y: fields[0].box.midY)
        #expect(fields[0].told(at: middle)?.line == "a walk that is longer than its field")
    }

    // A field that is typed in and scrolled out of sight takes no press: what stands there now has it, with its drag.
    @Test func aPressWhereAFieldWasScrolledAwayIsThatOfWhatStandsThere() throws {
        let size = Value(100.0)
        let (surface, _) = show {
            NumberField("Size", number: size)
            Scroll {
                TextField("Name", text: Value("a"))
                for _ in 0..<20 { Text("more") }
            }
        }
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: surface.bounds.size), styleMask: [.borderless],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let nodes = all(try #require(surface.root))
        let number = try #require(nodes.compactMap { $0 as? NumberFieldNode }.first)
        let name = try #require(nodes.compactMap { $0 as? TextFieldNode }.first)
        let area = try #require(nodes.compactMap { $0 as? ScrollNode }.first)
        surface.focus(name)
        // The box of the name lies at the height of the box of the number now, behind it.
        area.move(to: (name.frame.minY + name.box.midY) - (number.frame.minY + number.box.midY))
        surface.layoutSubtreeIfNeeded()
        #expect(abs((name.frame.minY + name.box.midY) - (number.frame.minY + number.box.midY)) < 1)
        let at = CGPoint(x: number.frame.midX, y: number.frame.minY + number.box.midY)
        func event(_ type: NSEvent.EventType, _ x: Double) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: surface.convert(CGPoint(x: x, y: at.y), to: nil), modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 1))
        }
        surface.mouseDown(with: try event(.leftMouseDown, at.x))
        surface.mouseDragged(with: try event(.leftMouseDragged, at.x + 40))
        surface.mouseUp(with: try event(.leftMouseUp, at.x + 40))
        #expect(size.value > 100)
    }

    // CONTROLS, "Button": "A press with the pointer leaves the keyboard where it was; what was typed there is taken
    // first." So after a press on "loop", space is not the button's.
    @Test func aPressOnAButtonLeavesTheKeyboardWhereItWas() throws {
        let (text, size, on, seen) = (Value("old"), Value(3.0), Value(false), Value(""))
        let (surface, nodes) = show {
            TextField("Name", text: text, commit: .whenDone)
            NumberField("Size", number: size)
            Row {
                Button("Save") { seen.value = "\(text.value) \(size.value)" }
                ToggleButton("Loop", on: on)
                Button("Run", running: Value(false), stop: {}) {}
            }
        }
        func click(_ node: Node) {
            let point = CGPoint(x: node.frame.midX, y: node.frame.midY)
            surface.pointerDown(at: point)
            surface.pointerUp(at: point)
            surface.layoutSubtreeIfNeeded()
        }
        func node<T: Node>(_ type: T.Type) throws -> T { try #require(nodes.compactMap { $0 as? T }.first) }
        let (save, loop) = (try node(ButtonNode.self), try node(ToggleButtonNode.self))
        // With no part, it stays with none.
        click(loop)
        #expect(on.value && surface.focused == nil)
        let field = try node(TextFieldNode.self)
        surface.focus(field)
        try #require(surface.editor).selectAll(nil)
        try type("new", into: surface)
        click(save)
        #expect(seen.value == "new 3.0" && surface.focused === field && surface.editor != nil)
        // Typing goes on where it was.
        try type("er", into: surface)
        #expect(surface.editor?.text == "newer")
        let number = try node(NumberFieldNode.self)
        surface.focus(number)
        try #require(surface.editor).selectAll(nil)
        try type("2*4", into: surface)
        click(loop)
        #expect(!on.value && size.value == 8 && text.value == "newer" && surface.focused === number)
        // Tab reaches them as before, and one that can be stopped with escape takes the keyboard.
        surface.focus(save)
        #expect(surface.keyPressed(.space) && seen.value == "newer 8.0")
        click(try #require(nodes.compactMap { $0 as? ButtonNode }.last))
        #expect(surface.focused === nodes.last)
    }

    // CONTROLS, "Button": "in the same panel". The keys of a panel are those of the panel that was pressed last.
    @Test func aPressOnAButtonInAnotherPanelTakesTheKeyboardThere() throws {
        let (text, ran) = (Value("old"), Value(0))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 600))
        surface.commands = CommandBook { [Command("copy", name: "Copy", panel: "two") { ran.value += 1 }] }
        surface.adopt(
            Column {
                Button("outside") {}
                Panel("one") {
                    TextField("Name", text: text, commit: .whenDone)
                    Button("here") {}
                }
                Panel("two") {
                    Button(command: "copy")
                    Panel("inside") { ToggleButton("Loop", on: Value(false)) }
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        func leaves(_ node: Node) -> [Node] { node.children.isEmpty ? [node] : node.children.flatMap(leaves) }
        let nodes = leaves(try #require(surface.root))
        func press(_ node: Node) {
            let point = CGPoint(x: node.frame.midX, y: node.frame.midY)
            surface.pointerDown(at: point)
            surface.pointerUp(at: point)
        }
        let field = try #require(nodes.compactMap { $0 as? TextFieldNode }.first)
        let buttons = nodes.compactMap { $0 as? ButtonNode }
        let (outside, here, there) = (buttons[0], buttons[1], buttons[2])
        let loop = try #require(nodes.compactMap { $0 as? ToggleButtonNode }.first)
        // With the keyboard in no panel a press in one takes it.
        press(here)
        #expect(surface.focused === here && surface.hasFocus(in: "one"))
        surface.focus(field)
        try #require(surface.editor).selectAll(nil)
        try type("new", into: surface)
        press(here)
        #expect(surface.focused === field && text.value == "new")
        // One beside all panels has no keys to bring along.
        press(outside)
        #expect(surface.focused === field)
        try type("er", into: surface)
        press(there)
        // The command is one of the panel's: it runs from the first press on.
        #expect(ran.value == 1)
        #expect(surface.focused === there && surface.hasFocus(in: "two") && text.value == "newer")
        // So does a screen reader's press.
        surface.focus(field)
        let spoken = try #require(there.items.first?.press)
        spoken()
        #expect(ran.value == 2 && surface.focused === there)
        // A panel inside it has keys of its own; from there the one around it needs no press.
        press(loop)
        #expect(surface.focused === loop && surface.hasFocus(in: "inside"))
        press(there)
        #expect(surface.focused === loop)
    }
}
