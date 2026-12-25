import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Text area": "A text field with several lines. It scrolls inside its box, and can grow with its
// content up to a largest height. Return makes a new line; command-return commits."

@MainActor @Suite struct Areas {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(@Parts _ parts: () -> [any Part]) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 400))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func leaves(_ node: Node) -> [Node] { node.children.isEmpty ? [node] : node.children.flatMap(leaves) }
        return (surface, leaves(root))
    }

    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    @Test func anAreaIsLentATextViewInItsBoxWhileItHasTheKeyboardAndTypingWritesTheValue() throws {
        let notes = Value("first line")
        let (surface, nodes) = show {
            TextArea("Notes", text: notes)
            Button("Other") {}
        }
        let area = try #require(nodes.first as? TextAreaNode)
        // Without the focus no view of the system's is there: the area shows the value itself.
        #expect(surface.subviews.isEmpty && surface.editor == nil && area.shown.text == "first line")
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let host = try #require(view.host)
        #expect(!view.isFieldEditor && host.superview === surface && view.string == "first line")
        #expect(area.box.offsetBy(dx: area.frame.minX, dy: area.frame.minY).contains(host.frame))
        #expect(view.frame.width > 100 && view.frame.height > 0)
        view.setSelectedRange(NSRange(location: 10, length: 0))
        try type(", and more", into: surface)
        #expect(notes.value == "first line, and more")
        surface.keyPressed(.tab)
        // The view goes with the keyboard, and the area shows what it held.
        #expect(surface.editor == nil && host.superview == nil && view.string.isEmpty)
        #expect(area.shown.text == "first line, and more")
        notes.value = "set elsewhere"
        #expect(area.shown.text == "set elsewhere")
    }

    // "One text view is lent to the field that has the focus" (SPEC 19, As built): and one to the area that
    // has it. The view comes back to an area with the text, the selection, the scroll and the undo steps the
    // area had when it was left.
    @Test func anAreaThatGetsTheKeyboardBackHasItsTextSelectionScrollAndUndoAsItLeftThem() throws {
        let long = (1...40).map { "line \($0)" }.joined(separator: "\n")
        let (first, second) = (Value(long), Value("other"))
        let (surface, nodes) = show {
            TextArea("Notes", text: first, lines: 2...4, commit: .whenDone)
            TextArea("More", text: second)
        }
        let areas = nodes.compactMap { $0 as? TextAreaNode }
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let end = (view.string as NSString).length
        view.setSelectedRange(NSRange(location: end, length: 0))
        try type(" typed", into: surface)
        view.setSelectedRange(NSRange(location: end - 4, length: 3))
        view.scrollRangeToVisible(view.selectedRange())
        let scrolled = try #require(view.enclosingScrollView).documentVisibleRect.minY
        #expect(scrolled > 0)
        surface.keyPressed(.tab)
        // The second area is lent the same view, with its own text and none of the first one's steps.
        #expect(surface.editor === view && view.string == "other" && view.undoManager?.canUndo == false)
        #expect(areas[0].shown.top > 0 && areas[0].shown.selected == NSRange(location: end - 4, length: 3))
        // What was typed and not taken yet stays in the area.
        #expect(first.value == long + " typed" && areas[0].shown.text == long + " typed")
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(surface.editor === view && view.string == long + " typed")
        #expect(view.selectedRange() == NSRange(location: end - 4, length: 3))
        #expect(try #require(view.enclosingScrollView).documentVisibleRect.minY == scrolled)
        #expect(view.undoManager?.canUndo == true)
        view.undo(nil)
        #expect(view.string == long)
    }

    // At rest the painter draws the area: its lines, the scroll it was left at, and what is selected on
    // `color.tint`.
    @Test func anAreaAtRestShowsItsSelectionAndItsScroll() throws {
        let long = (1...40).map { "line \($0)" }.joined(separator: "\n")
        let (surface, nodes) = show {
            TextArea("Notes", text: Value(long), lines: 2...4)
            Button("Other") {}
        }
        let area = try #require(nodes.first as? TextAreaNode)
        func shot() throws -> Picture {
            let image = try #require(surface.picture())
            return try #require(Picture(image))
        }
        let start = try shot()
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let line = (long as NSString).range(of: "line 30")
        view.setSelectedRange(line)
        view.scrollRangeToVisible(line)
        surface.keyPressed(.tab)
        #expect(surface.editor == nil && area.shown.top > 0 && area.shown.selected == line)
        let selected = try shot()
        #expect(start.bytes != selected.bytes)
        // The same rows with the selection gone: only the selection's pixels differ.
        surface.keyPressed(Key.tab.holding(.shift))
        view.setSelectedRange(NSRange(location: line.location, length: 0))
        surface.keyPressed(.tab)
        let plain = try shot()
        let theme = look.theme
        let box = area.box.insetBy(dx: theme[.space3], dy: theme[.space2])
            .offsetBy(dx: area.frame.minX, dy: area.frame.minY)
        var (inside, outside) = (0, 0)
        for y in 0..<plain.height {
            for x in 0..<plain.width where plain.pixel(x, y) != selected.pixel(x, y) {
                if box.contains(CGPoint(x: Double(x) / 2, y: Double(y) / 2)) { inside += 1 } else { outside += 1 }
            }
        }
        #expect(inside > 40 && outside == 0)
    }

    // "It scrolls inside its box": at rest too, by the wheel or the trackpad, from its first row to its last.
    @Test func anAreaAtRestScrollsFromItsFirstRowToItsLast() throws {
        let (surface, nodes) = show {
            TextArea("Notes", text: Value((1...10).map { "line \($0)" }.joined(separator: "\n")), lines: 2...4)
        }
        let area = try #require(nodes.first as? TextAreaNode)
        let pitch = surface.areaLines().pitch
        #expect(!area.scroll(by: CGSize(width: 0, height: 10), phase: .changed, momentum: false))
        #expect(area.scroll(by: CGSize(width: 0, height: -pitch * 2.5), phase: .changed, momentum: false))
        #expect(area.shown.top == ("line 1\nline 2\n" as NSString).length)
        #expect(abs(area.shown.shift - pitch / 2) < 0.001)
        // Ten rows in a box of four: six rows are hidden at most.
        #expect(area.scroll(by: CGSize(width: 0, height: -pitch * 100), phase: .changed, momentum: false))
        #expect(area.shown.top == ((1...6).map { "line \($0)\n" }.joined() as NSString).length)
        #expect(area.shown.shift == 0)
        #expect(!area.scroll(by: CGSize(width: 0, height: -pitch), phase: .changed, momentum: false))
        #expect(area.scroll(by: CGSize(width: 0, height: pitch * 100), phase: .changed, momentum: false))
        #expect(area.shown.top == 0 && area.shown.shift == 0)
        // The view lent next starts where the rows were left.
        _ = area.scroll(by: CGSize(width: 0, height: -pitch * 3), phase: .changed, momentum: false)
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        #expect(abs(try #require(view.enclosingScrollView).documentVisibleRect.minY - 3 * pitch) < 1)
    }

    // Every file reader treats its input as hostile. A theme file may give the text any size above nought. A row of a
    // text area is never under one point tall, so a scroll asks for the rows its box has points for at most, and
    // for no number an `Int` cannot hold.
    @Test(arguments: ["1e-300", "0.001"]) func aThemeWithAlmostNoTextSizeBreaksNoArea(size: String) throws {
        let file = #"{ "format": 1, "name": "flat", "parent": "dark", "base": { "text.body": \#(size) } }"#
        let flat = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        flat.choose(.pinned("flat"))
        let surface = Surface(look: flat, size: CGSize(width: 300, height: 200))
        let text = (1...1_000).map { "line \($0)" }.joined(separator: "\n")
        let area = try #require(TextArea("Notes", text: Value(text)).build() as? TextAreaNode)
        surface.adopt(area)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.areaLines().pitch >= 1)
        #expect(area.scroll(by: CGSize(width: 0, height: -20), phase: .changed, momentum: false))
        _ = surface.picture()
    }

    // CONTROLS, "Text area", Cost: "only the visible lines are laid out", also of a text that is one long line. A
    // scroll there and back, and a draw, hand the system's line breaker a few pieces of it, not the text once for
    // each row. The first scroll back from a row the area did not scroll to itself reads the way to it once.
    @Test(arguments: [false, true]) func ofOneLongLineOnlyThePiecesThatShowAreLaidOut(spaces: Bool) throws {
        let long = String(repeating: spaces ? "seven words stand here in a row " : "abcdefgh", count: 12_500)
        let (surface, nodes) = show { TextArea("Notes", text: Value(long), lines: 2...4) }
        let area = try #require(nodes.first as? TextAreaNode)
        let pitch = surface.areaLines().pitch
        func work(_ act: () throws -> Void) rethrows -> Int {
            let before = look.fonts.broken
            try act()
            return look.fonts.broken - before
        }
        func scroll(_ rows: Double) -> Bool {
            area.scroll(by: CGSize(width: 0, height: -rows * pitch), phase: .changed, momentum: false)
        }
        let drawn = work { _ = surface.picture() }
        var tops = [area.shown.top]
        let down = work {
            for _ in 0..<50 {
                #expect(scroll(1))
                tops.append(area.shown.top)
            }
        }
        #expect(Set(tops).count == 51)
        let up = work {
            // Back over the same rows: they break where they broke on the way down.
            for top in tops.dropLast().reversed() {
                #expect(scroll(-1))
                #expect(area.shown.top == top)
            }
        }
        print("characters laid out of \(long.utf16.count): a draw \(drawn), 50 rows down \(down), 50 rows up \(up)")
        #expect(drawn <= long.utf16.count / 10 && down <= 3 * long.utf16.count && up <= 3 * long.utf16.count)
    }

    // CONTROLS, "Text area": the area "keeps its text, its selection, how far it is scrolled … while another part has
    // the keyboard". A scroll goes as far as the hand asked, before, while and after the area has the keyboard, also
    // over rows that never showed and that take more than one row a line: scrolls of a sum of nothing end where they
    // began.
    @Test(arguments: ["", " of the long text, which goes on a little"], [0, 140, 30])
    func aScrollGoesAsFarAsItWasAskedWithAndWithoutTheKeyboard(words: String, start: Int) throws {
        let text = (0..<300).map { "line \($0)\(words)" }.joined(separator: "\n")
        let (surface, nodes) = show {
            TextArea("Notes", text: Value(text), lines: 2...8)
            Button("Other") {}
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        let area = try #require(nodes.first as? TextAreaNode)
        let (theme, pitch) = (look.theme, surface.areaLines().pitch)
        // Every row of the text, counted from the first one, by its first character.
        let rows = AreaRows(
            fonts: look.fonts, family: theme[.fontMono], size: theme[.textBody],
            width: area.box.insetBy(dx: theme[.space3], dy: 0).width, pitch: pitch, lift: 0)
        var (starts, next): ([Int], Int?) = ([], 0)
        while let place = next {
            let found = rows.rows(of: text as NSString, from: place)
            (starts, next) = (starts + found.rows.map(\.location), found.next)
        }
        #expect(words.isEmpty == (starts.count == 300))
        func down() throws -> Double {
            guard let view = surface.editor else {
                return Double(try #require(starts.firstIndex(of: area.shown.top))) * pitch + area.shown.shift
            }
            let (character, top, y) = try #require(AreaText.topRow(of: view))
            return Double(try #require(starts.firstIndex(of: character))) * pitch + y - top
        }
        func scroll(_ distance: Double) throws {
            guard let view = surface.editor else {
                _ = area.scroll(by: CGSize(width: 0, height: distance), phase: .changed, momentum: false)
                return
            }
            let made = try #require(
                CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(distance), wheel2: 0,
                    wheel3: 0))
            // An event of no window is placed by the screen, counted from its top.
            let place = surface.convert(CGPoint(x: area.frame.midX, y: area.frame.midY), to: nil)
            made.location = CGPoint(x: place.x, y: (NSScreen.screens.first?.frame.height ?? 0) - place.y)
            view.scrollWheel(with: try #require(NSEvent(cgEvent: made)))
            // The rows that came into view are laid out as they are drawn, on a later turn of the loop.
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        func thereAndBack(_ place: String) throws {
            let from = try down()
            var asked = from
            for distance in [-140.0, -140, -500, -800, 800, 500, 280] {
                try scroll(distance)
                asked -= distance
                let now = try down()
                #expect(abs(now - asked) < 1.5, "\(place), after \(distance): \(now), not \(asked)")
            }
            #expect(abs(try down() - from) < 1.5, "\(place), at the end")
        }
        try scroll(-Double(start) * pitch)
        try thereAndBack("before the keyboard")
        let before = try down()
        surface.keyPressed(.tab)
        RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        #expect(abs(try down() - before) < 1.5, "lent the text view")
        try thereAndBack("with the keyboard")
        // Rows above that never showed since the area has the keyboard.
        let far = min(Double(start) * pitch, 700)
        try scroll(far)
        try scroll(-far)
        #expect(abs(try down() - before) < 1.5, "up and back down")
        surface.keyPressed(.tab)
        #expect(surface.editor == nil)
        #expect(abs(try down() - before) < 1.5, "after the keyboard")
        try thereAndBack("after the keyboard")
        surface.keyPressed(Key.tab.holding(.shift))
        try thereAndBack("with the keyboard again")
    }

    // CONTROLS, "Text area": "it scrolls inside its box at rest too, by the wheel or the trackpad". The wheel of a
    // plain mouse counts in lines (the system's header: "multiply the returned value by line or row height").
    @Test func theWheelOfAPlainMouseScrollsByLinesWithAndWithoutTheKeyboard() throws {
        let text = (0..<100).map { "line \($0)" }.joined(separator: "\n")
        let (surface, nodes) = show { TextArea("Notes", text: Value(text), lines: 2...8) }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        let area = try #require(nodes.first as? TextAreaNode)
        let made = try #require(
            CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -3, wheel2: 0, wheel3: 0))
        let place = surface.convert(CGPoint(x: area.frame.midX, y: area.frame.midY), to: nil)
        made.location = CGPoint(x: place.x, y: (NSScreen.screens.first?.frame.height ?? 0) - place.y)
        let event = try #require(NSEvent(cgEvent: made))
        #expect(!event.hasPreciseScrollingDeltas)
        let far = -event.scrollingDeltaY * look.theme.lineHeight()
        #expect(far > look.theme.lineHeight())
        surface.scrollWheel(with: event)
        let pitch = surface.areaLines().pitch
        let row = (text as NSString).substring(to: area.shown.top).count { $0 == "\n" }
        #expect(abs(Double(row) * pitch + area.shown.shift - far) < 0.01)
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let before = try #require(view.enclosingScrollView).documentVisibleRect.minY
        view.scrollWheel(with: event)
        #expect(abs(try #require(view.enclosingScrollView).documentVisibleRect.minY - before - far) < 1)
    }

    // CONTROLS, "Text area", spoken at rest as the system's own text view speaks while it is typed in.
    @Test func aScreenReaderIsToldTheNameTheRoleAndTheTextOfAnAreaAtRest() throws {
        let (surface, _) = show { TextArea("Notes", text: Value("one\ntwo")) }
        let element = try #require(surface.accessibilityChildren()?.first as? NSAccessibilityElement)
        #expect(element.accessibilityRole() == .textArea)
        #expect(element.accessibilityLabel() == "Notes" && element.accessibilityValue() as? String == "one\ntwo")
    }

    // SPEC section 15, typing: the text is handed on as a string of Swift's own, copied in one piece, so that
    // the next key press compares two texts at the speed of memory. Nothing in it is changed on the way.
    @Test func whatIsTypedArrivesUnchangedAsAStringOfSwiftsOwn() throws {
        let notes = Value("")
        let (surface, _) = show {
            TextArea("Notes", text: notes)
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        let typed = "né 🙂 e\u{301} \u{0} 日本\nend"
        try type(typed, into: surface)
        #expect(notes.value.utf8.elementsEqual(typed.utf8))
        #expect(notes.value.utf8.withContiguousStorageIfAvailable { _ in true } == true)
    }

    // "Return makes a new line; command-return commits." While a text area has the focus, return does not press the
    // main button.
    @Test func returnMakesANewLineAndCommandReturnCommits() throws {
        let notes = Value("")
        var presses = 0
        let (surface, _) = show {
            TextArea("Notes", text: notes, commit: .whenDone)
            Button("Save", style: .main, key: .return) { presses += 1 }
        }
        surface.keyPressed(.tab)
        try type("one", into: surface)
        #expect(surface.keyPressed(.return))
        try type("two", into: surface)
        #expect(surface.editor?.string == "one\ntwo" && presses == 0 && notes.value == "")
        #expect(surface.keyPressed(Key.return.holding(.command)))
        #expect(notes.value == "one\ntwo" && presses == 0)
    }

    @Test func escapePutsBackTheTextTheAreaHadWhenItGotTheFocus() throws {
        let notes = Value("kept")
        let (surface, _) = show { TextArea("Notes", text: notes) }
        surface.keyPressed(.tab)
        try type(" and changed", into: surface)
        #expect(notes.value != "kept")
        #expect(surface.keyPressed(.escape))
        #expect(notes.value == "kept" && surface.editor?.string == "kept")
    }

    // "Escape puts back the text the field had when it got focus", after ⌘return took the text as well.
    @Test func escapeAfterTheAreaTookItsTextPutsBackTheTextOfTheFocus() throws {
        let notes = Value("kept")
        let (surface, _) = show { TextArea("Notes", text: notes) }
        surface.keyPressed(.tab)
        try type(" and changed", into: surface)
        #expect(surface.keyPressed(Key.return.holding(.command)))
        #expect(notes.value != "kept")
        #expect(surface.keyPressed(.escape))
        #expect(notes.value == "kept" && surface.editor?.string == "kept")
        #expect(!surface.keyPressed(.escape))
    }

    // CONTROLS, "Escape": a change from elsewhere while the area has the keyboard is what escape goes back to from
    // then on, also past the area's own ⌘return.
    @Test(arguments: [TextField.Commit.everyKey, .whenDone])
    func escapeInAnAreaGoesBackToTheLastChangeFromElsewhere(commit: TextField.Commit) throws {
        let notes = Value("first")
        let (surface, _) = show { TextArea("Notes", text: notes, commit: commit) }
        surface.keyPressed(.tab)
        notes.value = "one\ntwo"
        #expect(!surface.keyPressed(.escape))
        try type("q", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(notes.value == "one\ntwo" && surface.editor?.string == "one\ntwo")
        try type("q", into: surface)
        #expect(surface.keyPressed(Key.return.holding(.command)))
        #expect(notes.value != "one\ntwo" && surface.keyPressed(.escape))
        #expect(notes.value == "one\ntwo" && !surface.keyPressed(.escape))
    }

    // "It … can grow with its content up to a largest height."
    @Test func anAreaGrowsWithItsContentUpToItsMostLines() throws {
        let notes = Value("")
        let (surface, nodes) = show { TextArea("Notes", text: notes, lines: 2...5) }
        let area = try #require(nodes.first as? EntryNode)
        let two = area.box.height
        surface.keyPressed(.tab)
        try type("1\n2\n3\n4", into: surface)
        surface.layoutSubtreeIfNeeded()
        let four = area.box.height
        #expect(four > two)
        try type("\n5\n6\n7\n8\n9\n10", into: surface)
        surface.layoutSubtreeIfNeeded()
        let most = area.box.height
        #expect(most > four)
        try type("\n11\n12", into: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(Double(area.box.height) == Double(most))
        // Each line it grew by is as tall as a line of the text view.
        #expect(abs(Double(most - four) - Double(four - two) / 2) < 1)
        // Emptied, it is as low as at first.
        notes.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(Double(area.box.height) == Double(two))
    }

    // SPEC 6: whatever shows a value is drawn again when it changes: also when its first change, before the area
    // ever had the keyboard, is to an empty text. What is typed then starts from that text.
    @Test func anAreaThatIsEmptiedBeforeItEverHadTheKeyboardShowsNothingOfItsOldText() throws {
        let notes = Value("one\ntwo\nthree\nfour")
        let (surface, nodes) = show { TextArea("Notes", text: notes, lines: 2...5) }
        let area = try #require(nodes.first as? TextAreaNode)
        let tall = area.box.height
        notes.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(area.shown.text.isEmpty && area.items.first?.value == "" && area.box.height < tall)
        surface.keyPressed(.tab)
        try type("new", into: surface)
        #expect(notes.value == "new" && surface.editor?.string == "new")
    }

    // A press on an area at rest gives it the focus and the text view, in its box.
    @Test func aPressOnAnAreaGivesItTheFocusAndTheTextView() throws {
        let (surface, nodes) = show {
            TextField("Name", text: Value("a"))
            TextArea("Notes", text: Value("b"))
        }
        let area = try #require(nodes.last as? EntryNode)
        surface.keyPressed(.tab)
        #expect(surface.focused === nodes.first)
        let point = CGPoint(x: area.frame.midX, y: area.frame.minY + area.box.midY)
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
        let view = try #require(surface.editor)
        #expect(surface.focused === area && !view.isFieldEditor && view.host?.frame.contains(point) == true)
        // The field's own text view went with its focus.
        #expect(surface.subviews.count == 1)
    }

    @Test func anAreaThatLeavesTheTreeTakesItsTextViewAlongAndAnAreaThatIsOffIsNotTypedInto() throws {
        let (shown, on) = (Value(true), Value(false))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 300))
        let area = TextArea("Notes", text: Value("x"), when: on).build()
        let column = Column { Rule() }.build()
        surface.adopt(column)
        column.adopt([area])
        surface.layoutSubtreeIfNeeded()
        #expect(surface.subviews.isEmpty)
        surface.keyPressed(.tab)
        #expect(surface.focused == nil)
        on.value = true
        surface.layoutSubtreeIfNeeded()
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        #expect(surface.subviews.count == 1 && view.isEditable)
        column.adopt([])
        surface.layoutSubtreeIfNeeded()
        #expect(surface.subviews.isEmpty && surface.editor == nil && shown.value)
    }

    // A picture of the window holds the lines of an area that show, and the placeholder of an empty one.
    @Test func aPictureShowsTheLinesOfAnArea() throws {
        let notes = Value("")
        let (surface, nodes) = show { TextArea("Notes", text: notes, placeholder: "Say what changed") }
        let area = try #require(nodes.first as? EntryNode)
        let theme = look.theme
        let view = area.box.insetBy(dx: theme[.space3], dy: theme[.space2])
            .offsetBy(dx: area.frame.minX, dy: area.frame.minY)
        func inked(row: Int) throws -> Int {
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let pitch = Double(view.height) / 3
            let ground = picture.pixel(Int(view.maxX * 2) - 2, Int(view.maxY * 2) - 2)
            var count = 0
            for y in Int((view.minY + Double(row) * pitch) * 2)..<Int((view.minY + Double(row + 1) * pitch) * 2) {
                for x in Int(view.minX * 2)..<Int(view.maxX * 2) where picture.pixel(x, y) != ground { count += 1 }
            }
            return count
        }
        #expect(area.resting.text == "say what changed")
        #expect(try inked(row: 0) > 40 && inked(row: 1) == 0)
        notes.value = "MMMM\n\nMMMM"
        #expect(try inked(row: 0) > 40 && inked(row: 1) == 0 && inked(row: 2) > 40)
    }

    // An area that holds more lines than its box shows them from the first, until someone types in it.
    @Test func anAreaWithMoreLinesThanItsBoxShowsTheFirst() throws {
        let notes = Value((1...12).map { "line \($0)" }.joined(separator: "\n"))
        let (surface, nodes) = show {
            TextArea("Notes", text: notes, lines: 2...4)
            Button("Other") {}
        }
        let area = try #require(nodes.first as? TextAreaNode)
        #expect(area.shown.top == 0 && area.shown.shift == 0)
        // Left scrolled, then set by the app: it shows the new text from the first line.
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        view.scrollRangeToVisible(NSRange(location: (view.string as NSString).length, length: 0))
        surface.keyPressed(.tab)
        #expect(area.shown.top > 0)
        notes.value = (1...30).map { "row \($0)" }.joined(separator: "\n")
        surface.layoutSubtreeIfNeeded()
        #expect(area.shown.top == 0 && area.shown.shift == 0)
    }

    // A press in a window behind the front one puts the cursor into the area, as it presses a button there.
    @Test func aPressInAWindowBehindCounts() throws {
        let (surface, _) = show { TextArea("Notes", text: Value("")) }
        #expect(surface.acceptsFirstMouse(for: nil))
        surface.keyPressed(.tab)
        #expect(try #require(surface.editor).acceptsFirstMouse(for: nil))
    }

    // CONTROLS, states: off. A text area that is off is told as off, and its box is the box that shows, not
    // the whole of a long text that scrolls inside it.
    @Test func anAreaThatIsOffIsToldAsOffAndItsBoxIsWhatShows() throws {
        let long = (1...200).map { "line \($0)" }.joined(separator: "\n")
        let surface = Surface(look: look, size: CGSize(width: 300, height: 300))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.contentView = surface
        surface.adopt(
            Column {
                TextArea("Notes", text: Value(long), lines: 2...4)
                TextArea("Off", text: Value(long), lines: 2...4, when: Value(false))
            }.build())
        surface.layoutSubtreeIfNeeded()
        let areas = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(areas.map { $0.accessibilityRole() } == [.textArea, .textArea])
        #expect(areas.map { $0.isAccessibilityEnabled() } == [true, false])
        let nodes = try #require(surface.root?.children)
        for (element, node) in zip(areas, nodes) {
            #expect(element.accessibilityFrame() == window.convertToScreen(surface.convert(node.frame, to: nil)))
        }
        // Typed in, the system's view speaks for the area, and is told the box that shows of the long text.
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let host = try #require(view.host)
        #expect(surface.accessibilityChildren()?.first as? FieldEditor === view)
        #expect(view.accessibilityFrame() == window.convertToScreen(host.convert(host.bounds, to: nil)))
        #expect(view.frame.height > host.frame.height)
    }

    // "Cost: … only the visible lines are laid out." The system's text view lays out the part of a long text
    // that shows in its box, and the box is as tall as its most lines however long the text is.
    @Test func ofALongTextOnlyTheLinesThatShowAreLaidOut() throws {
        let long = (1...20_000).map { "line \($0)" }.joined(separator: "\n")
        let (surface, nodes) = show { TextArea("Notes", text: Value(long)) }
        let area = try #require(nodes.first as? EntryNode)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        #expect(area.frame.height < 200)
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let layout = try #require(view.layoutManager)
        // Also after the app has been idle: nothing lays the rest out behind the user's back.
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let shown = layout.firstUnlaidCharacterIndex()
        RunLoop.current.run(until: Date().addingTimeInterval(0.7))
        let laid = layout.firstUnlaidCharacterIndex()
        #expect(laid == shown)
        #expect(laid > 0 && laid < long.utf16.count / 4, "\(laid) of \(long.utf16.count) characters are laid out")
    }
}

// SPEC section 5, "Scroll": "Shows part of something bigger." What a scrolled area cuts off of a part is cut
// off of the system's text view that lies over the part: there it neither shows nor takes a press.
@MainActor @Suite struct ScrolledTextViews {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// The box, in the surface, of the surface's own view that a text view lies in.
    private func shown(_ view: NSView, in surface: Surface) -> CGRect {
        var top = view
        while let above = top.superview, above !== surface { top = above }
        return top.frame
    }

    /// The view that a press at this point of the surface goes to.
    private func hit(_ point: CGPoint, in surface: Surface) -> NSView? {
        surface.superview.flatMap { surface.hitTest($0.convert(point, from: surface)) }
    }

    @Test func aTextViewShowsAndTakesAPressOnlyInsideTheScrolledAreaItIsIn() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 260))
        surface.show(
            Column(gap: .space0) {
                Button("Above") {}.height(.fixed(60))
                Scroll {
                    TextArea("Notes", text: Value("one\ntwo\nthree\nfour"))
                    TextField("Name", text: Value("held"))
                    Spacer().height(.fixed(400))
                }
            })
        // A press is looked up from the view a surface lies in.
        let around = NSView(frame: surface.frame)
        around.addSubview(surface)
        surface.layoutSubtreeIfNeeded()
        let scroll = try #require(surface.root?.children.last as? ScrollNode)
        let area = try #require(scroll.children.first?.children.first as? EntryNode)
        surface.focus(area)
        let view = try #require(surface.editor)
        let whole = shown(view, in: surface)
        #expect(scroll.frame.contains(whole) && whole.height > 40)
        let inside = CGPoint(x: whole.midX, y: whole.minY + 4)
        #expect(hit(inside, in: surface)?.isDescendant(of: view.enclosingScrollView ?? view) == true)

        // Scrolled so that the top of the area is above the scrolled area, where the button is.
        #expect(scroll.scroll(by: CGSize(width: 0, height: -40)))
        surface.layoutSubtreeIfNeeded()
        let cut = shown(view, in: surface)
        #expect(scroll.frame.contains(cut) && cut.minY == scroll.frame.minY && cut.maxY == whole.maxY - 40)
        #expect(hit(CGPoint(x: whole.midX, y: scroll.frame.minY - 8), in: surface) === surface)
        #expect(hit(CGPoint(x: whole.midX, y: cut.minY + 4), in: surface) !== surface)
        // The text stands where the part is, 40 points further up: only less of it shows.
        let host = try #require(view.enclosingScrollView)
        #expect(surface.convert(host.bounds, from: host).minY == whole.minY - 40)

        // The view of the field that is typed in is cut the same way.
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        #expect(editor.isFieldEditor)
        surface.layoutSubtreeIfNeeded()
        let line = shown(editor, in: surface)
        #expect(scroll.scroll(by: CGSize(width: 0, height: -(line.minY - scroll.frame.minY + 6))))
        surface.layoutSubtreeIfNeeded()
        let less = shown(editor, in: surface)
        #expect(less.minY == scroll.frame.minY && less.height == line.height - 6)
        #expect(surface.editor === editor, "a field that is scrolled keeps the keyboard")
    }
}
