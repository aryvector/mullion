import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Number field": "three ways in one control": type a number or a sum, step it with the arrows,
// drag sideways on it.

@MainActor @Suite struct Numbers {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func pixel(_ surface: Surface, _ x: Double, _ y: Double) throws -> [UInt8] {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return picture.pixel(Int(x * 2), Int(y * 2))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func show(@Parts _ parts: () -> [any Part]) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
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

    // CONTROLS, "Number field": a double click on its name puts the number back, where the app says to what. So does the
    // name of a text field, over the field and beside it.
    @Test(arguments: [true, false], [true, false]) func aDoubleClickOnTheNamePutsBack(isNumber: Bool, above: Bool)
        throws
    {
        let (number, text, isOn) = (Value(5.0), Value("5"), Value(true))
        var asked = 0
        let (surface, nodes) = show {
            if isNumber {
                NumberField("Scale", number: number, when: isOn).resets { (number.value, asked) = (100, asked + 1) }
                    .labelled(above: above)
            } else {
                TextField("Scale", text: text, commit: .whenDone, when: isOn)
                    .resets { (text.value, asked) = ("100", asked + 1) }.labelled(above: above)
            }
        }
        let field = try #require(nodes.compactMap { $0 as? EntryNode }.first)
        let name = above ? field : try #require(nodes.first)
        let point = CGPoint(x: name.frame.minX + 4, y: above ? name.frame.minY + 4 : name.frame.midY)
        func click(_ times: Int, at point: CGPoint) {
            for clicks in 1...times {
                surface.pointerDown(at: point, clicks: clicks)
                surface.pointerUp(at: point)
            }
            surface.layoutSubtreeIfNeeded()
        }
        click(1, at: point)
        #expect(asked == 0)
        // What was typed and not taken gives way to it.
        surface.focus(field)
        try #require(surface.editor).selectAll(nil)
        try type("7", into: surface)
        click(2, at: point)
        #expect(asked == 1 && (isNumber ? number.value == 100 : text.value == "100"))
        #expect(surface.editor.map { $0.text == "100" } ?? true)
        surface.focus(nil)
        #expect(isNumber ? number.value == 100 : text.value == "100")
        // The field itself is no name, and one that is off stays as it is.
        click(2, at: CGPoint(x: field.frame.maxX - 6, y: field.frame.maxY - 6))
        surface.focus(nil)
        isOn.value = false
        click(2, at: point)
        #expect(asked == 1)
    }

    // "Simple sums work: `30+12`, `1920/2`."
    @Test func aSumIsWorkedOut() {
        #expect(Sum.value(of: "30+12") == 42)
        #expect(Sum.value(of: "1920/2") == 960)
        #expect(Sum.value(of: " 2 + 3 * 4 ") == 14)
        #expect(Sum.value(of: "(2+3)*4") == 20)
        #expect(Sum.value(of: "-5+2") == -3)
        #expect(Sum.value(of: "2*-3") == -6)
        #expect(Sum.value(of: "1.5*2") == 3)
        #expect(Sum.value(of: "1,5*2", decimal: ",") == 3)
        #expect(Sum.value(of: "10-4-3") == 3)
        #expect(Sum.value(of: "7") == 7)
    }

    @Test func whatIsNoSumIsNoNumber() {
        for text in ["", "abc", "1+", "(1+2", "1/0", "1 2", "1..2", "2**3", "1e400*1e400", ")", "--"] {
            #expect(Sum.value(of: text) == nil, "\(text) was read as a number")
        }
        // Nesting has an end: a text of brackets is refused, not followed all the way down.
        #expect(Sum.value(of: String(repeating: "(", count: 10_000) + "1") == nil)
    }

    // CONTROLS, "Main button": return in a field "first takes the text, then presses it". A text that is no number is not
    // taken, so the button is not pressed: it would go to work with the old number. A number that is held at the end of the
    // range is shown first, and the next return presses the button.
    @Test(arguments: [("-50", [0, 1]), ("abc", [0, 0]), ("12", [1, 2])])
    func returnPressesTheMainButtonOnlyWithTheNumberTheUserSaw(typed: String, pressed: [Int]) throws {
        let presses = Value(0)
        let (surface, _) = show {
            NumberField("Amount", number: Value(20.0), range: 1...100)
            Button("Add", style: .main, key: .return) { presses.value += 1 }
        }
        surface.keyPressed(.tab)
        try type(typed, into: surface)
        for count in pressed {
            surface.keyPressed(.return)
            #expect(presses.value == count)
        }
    }

    // "Type a number and press return."
    @Test func aTypedNumberOrSumIsTakenOnReturn() throws {
        let height = Value(30.0)
        let (surface, nodes) = show {
            NumberField("Height", number: height, unit: "pt")
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.resting.text == "30")
        surface.keyPressed(.tab)
        try type("30+12", into: surface)
        #expect(height.value == 30)
        surface.keyPressed(.return)
        #expect(height.value == 42 && surface.editor?.string == "42")
        // The unit may be typed along.
        try type("15 pt", into: surface)
        surface.keyPressed(.tab)
        #expect(height.value == 15 && field.problem == nil)
    }

    // "Up and down arrows change it by one step. With shift: ten steps. With option: a tenth of a step."
    @Test func theArrowsStepTheNumber() throws {
        let size = Value(10.0)
        let (surface, _) = show { NumberField("Size", number: size, range: 0...100, step: 2, digits: 1) }
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.up) && size.value == 12)
        #expect(surface.keyPressed(.down) && surface.keyPressed(.down) && size.value == 8)
        surface.keyPressed(Key.up.holding(.shift))
        #expect(size.value == 28)
        surface.keyPressed(Key.down.holding(.option))
        #expect(abs(size.value - 27.8) < 1e-9)
        // It stops at the ends of its range.
        for _ in 1...5 { surface.keyPressed(Key.up.holding(.shift)) }
        #expect(size.value == 100)
        // What was typed and not yet taken is stepped from.
        try type("50", into: surface)
        surface.keyPressed(.up)
        #expect(size.value == 52)
        #expect(surface.editor?.string == Sum.written(52, digits: 1))
    }

    // "Click a number and type": the click that brings the keyboard selects the whole number, so what is typed replaces it.
    // A text field whose value steps does the same; one for words puts the cursor where the pointer is.
    @Test(arguments: [true, false]) func theClickThatBringsTheKeyboardSelectsTheWholeValue(isNumber: Bool) throws {
        let (length, words) = (Value(5.0), Value("5 s"))
        let (surface, nodes) = show {
            if isNumber {
                NumberField("Length", number: length, unit: "s", align: .end)
            } else {
                TextField("Length", text: words, onStep: { _, _ in nil })
            }
        }
        let window = NSWindow(contentRect: surface.bounds, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        surface.layoutSubtreeIfNeeded()
        let field = try #require(nodes.first as? EntryNode)
        let at = CGPoint(x: field.frame.midX, y: field.frame.minY + field.box.midY)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: surface.convert(at, to: nil), modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        surface.mouseDown(with: try event(.leftMouseDown))
        // The keyboard comes as the button is let go: until then the press may be a drag.
        try #require(surface.editor == nil)
        surface.mouseUp(with: try event(.leftMouseUp))
        try type("3", into: surface)
        #expect(surface.editor?.text == "3")
        withExtendedLifetime(window) {}
    }

    // A value that is written in words steps as a number does: "(CONTROLS, "Text field": `onStep`)".
    @Test func theArrowsStepATextThatHoldsAValue() throws {
        let (text, asked) = (Value("50%"), Value<[String]>([]))
        let (surface, nodes) = show {
            TextField(
                "Width", text: text, commit: .whenDone, check: { $0.isEmpty ? "Type a width." : nil },
                onStep: { typed, steps in
                    asked.value.append("\(typed) \(steps)")
                    return Double(typed.dropLast()).map { "\(Int($0 + steps))%" }
                })
        }
        let field = try #require(nodes.first as? EntryNode)
        // A screen reader steps it at rest.
        field.items.first?.adjust?(1)
        #expect(text.value == "51%" && field.items.first?.value == "51%")
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.up) && text.value == "52%")
        #expect(surface.keyPressed(Key.down.holding(.shift)) && text.value == "42%")
        // What was typed and not yet taken is stepped from, and the whole text is selected after it.
        try type("70%", into: surface)
        #expect(text.value == "42%")
        #expect(surface.keyPressed(.up) && text.value == "71%" && surface.editor?.text == "71%")
        #expect(surface.editor?.selectedRange() == NSRange(location: 0, length: 3))
        // Nil leaves the text, and the key is the field's all the same.
        try type("auto", into: surface)
        #expect(surface.keyPressed(Key.up.holding(.option)) && surface.editor?.text == "auto" && text.value == "71%")
        #expect(asked.value == ["50% 1.0", "51% 1.0", "52% -10.0", "70% 1.0", "auto 0.1"])
        // Escape puts back the text the field had when it got the focus.
        #expect(surface.keyPressed(.escape) && text.value == "51%")
    }

    // CONTROLS, "Text field": a value in words may show shorter while it is not typed in. Nothing else reads the short text.
    @Test func aValueInWordsShowsShorterAtRest() throws {
        let (text, isMixed) = (Value("28.667 px"), Value(false))
        var (stepped, checked): ([String], [String]) = ([], [])
        let (surface, nodes) = show {
            TextField(
                "Width", text: text, placeholder: "none", commit: .whenDone, mixed: isMixed,
                check: {
                    checked.append($0)
                    return nil
                },
                onStep: { typed, _ in
                    stepped.append(typed)
                    return "29.667 px"
                }
            ).resting { $0 == "28.667 px" ? "28.7 px" : $0 == "0 px" ? "" : $0 }
        }
        let field = try #require(nodes.first as? EntryNode)
        let middle = CGPoint(x: field.box.midX, y: field.box.midY)
        #expect(field.resting.text == "28.7 px")
        // The whole text is spoken, and stands in the tooltip.
        #expect(field.items.first?.value == "28.667 px" && field.told(at: middle)?.line == "28.667 px")
        var written = 0
        let watch = text.watch { written += 1 }
        surface.focus(field)
        #expect(surface.editor?.string == "28.667 px")
        surface.focus(nil)
        #expect(text.value == "28.667 px" && written == 0 && field.resting.text == "28.7 px")
        surface.focus(field)
        #expect(surface.keyPressed(.up) && text.value == "29.667 px" && stepped == ["28.667 px"])
        surface.focus(nil)
        #expect(field.resting.text == "29.667 px" && field.told(at: middle) == nil)
        #expect(!checked.contains("28.7 px"))
        // An answer with nothing in it would show an empty field: the value shows.
        text.value = "0 px"
        #expect(field.resting.text == "0 px")
        text.value = ""
        #expect(field.resting.text == "none")
        (text.value, isMixed.value) = ("28.667 px", true)
        #expect(field.resting.text == "mixed" && field.items.first?.value == "mixed")
        withExtendedLifetime(watch) {}
    }

    // `onReturn`: return and enter take the text and then run the block, and go no further. Not while the check finds a
    // problem, not on leaving, on tab or on escape, and not in a field that is off.
    @Test(arguments: [TextField.Commit.everyKey, .whenDone]) func returnRunsTheBlockOfTheField(
        commit: TextField.Commit
    ) throws {
        let (name, pressed, on) = (Value("one"), Value(0), Value(true))
        var saved: [String] = []
        let (surface, nodes) = show {
            TextField("Name", text: name, commit: commit, when: on) { $0.isEmpty ? "Type a name." : nil }
                .onReturn { saved.append(name.value) }
            Button("Close", style: .main, key: .return) { pressed.value += 1 }
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.focus(field)
        try type("two", into: surface)
        #expect(surface.keyPressed(.return) && saved == ["two"])
        try type("three", into: surface)
        #expect(surface.keyPressed(.keypadEnter) && saved == ["two", "three"])
        try type("", into: surface)
        #expect(surface.keyPressed(.return) && saved.count == 2 && field.problem == "Type a name.")
        try type("four", into: surface)
        surface.keyPressed(.escape)
        #expect(saved.count == 2 && pressed.value == 0)
        try type("five", into: surface)
        surface.keyPressed(.tab)
        on.value = false
        surface.keyPressed(.return)
        #expect(saved.count == 2 && name.value == "five")
    }

    // `leavesOnReturn`: return gives the keyboard back to the part that had it before the fields, whichever of them was
    // gone through. A text that is not taken keeps it. The main button is not pressed.
    @Test func returnGivesTheKeyboardBackToThePartThatHadIt() throws {
        let (size, name, pressed) = (Value(10.0), Value("intro"), Value(0))
        let (surface, nodes) = show {
            Button("Timeline") {}
            Column {
                NumberField("Size", number: size, range: 0...100)
                TextField("Name", text: name, commit: .whenDone)
            }.leavesOnReturn()
            Button("Save", style: .main) { pressed.value += 1 }
        }
        let (timeline, field) = (try #require(nodes.first), try #require(nodes.first { $0 is NumberFieldNode }))
        surface.focus(timeline)
        surface.keyPressed(.tab)
        #expect(surface.focused === field)
        try type("large", into: surface)
        surface.keyPressed(.return)
        #expect(surface.focused === field && size.value == 10)
        try type("40", into: surface)
        surface.keyPressed(.return)
        #expect(surface.focused === timeline && surface.editor == nil && size.value == 40)
        // Escape is not the field's any more: the number that was set stays.
        surface.keyPressed(.escape)
        #expect(size.value == 40 && pressed.value == 0)
        // From one field to the next and back: the part before them all.
        surface.keyPressed(.tab)
        surface.keyPressed(.tab)
        try type("outro", into: surface)
        surface.keyPressed(.return)
        #expect(surface.focused === timeline && name.value == "outro")
        // With nothing before it, the keyboard is let go.
        surface.focus(nil)
        surface.focus(field)
        surface.keyPressed(.return)
        #expect(surface.focused == nil && pressed.value == 0)
    }

    // "A number outside the range is held at the nearest one the range has, and the field shows that one." On return, on
    // leaving with tab, for a sum, at both ends, and where the field is at that end already. It is told, and the app is
    // given what was typed. Until it is taken the field refuses it, as the value is the old one.
    @Test(arguments: [("140", 100.0), ("-5", 0), ("300/2", 100), ("140 %", 100), ("100", 100), ("60", 60)])
    func aNumberOutOfItsRangeIsHeldAtTheNearestOne(typed: String, number: Double) throws {
        for start in [50.0, 100] {
            for leave in [Key.return, .keypadEnter, .tab] {
                let (opacity, refused) = (Value(start), Value(false))
                var told: [Double] = []
                let (surface, nodes) = show {
                    NumberField("Opacity", number: opacity, unit: "%", range: 0...100, refused: refused)
                        .onHeld { told.append($0) }
                    Button("Other") {}
                }
                let field = try #require(nodes.first as? EntryNode)
                surface.keyPressed(.tab)
                try type(typed, into: surface)
                let isOutside = ["140", "-5", "300/2", "140 %"].contains(typed)
                #expect(opacity.value == start && refused.value == isOutside, "nothing is taken half typed")
                surface.keyPressed(leave)
                #expect(opacity.value == number && field.problem == nil && !refused.value, "\(leave)")
                #expect(field.resting.text == Sum.written(number, digits: 0) && told.count == (isOutside ? 1 : 0))
                if leave != .tab { #expect(surface.editor?.string == Sum.written(number, digits: 0)) }
                if typed == "140" { #expect(surface.said == "100 %") }
            }
        }
    }

    // What works with the number never gets another one than the user saw: not by a click on its button, by the button's
    // own key or by a command's key. The press that holds the number at the end of the range finds the field refusing it;
    // the next one works. A number inside the range is taken first, and the first press works with it.
    @Test(arguments: ["click", "key", "command"]) func aHeldNumberIsSeenBeforeAnythingWorksWithIt(way: String) throws {
        for (typed, first, second) in [("999", [], [400.0]), ("120", [120.0], [120, 120])] {
            let (width, refused) = (Value(30.0), Value(false))
            var used: [Double] = []
            let use: @MainActor () -> Void = { if !refused.value { used.append(width.value) } }
            let (surface, nodes) = show {
                NumberField("Width", number: width, range: 2...400, refused: refused)
                Button("Export", key: .command("b"), action: use)
            }
            surface.commands = CommandBook {
                [Command("file.export", name: "Export", key: .command("e"), action: use).takingTyped()]
            }
            let button = try #require(nodes.last).frame
            func press() {
                switch way {
                case "click":
                    surface.pointerDown(at: CGPoint(x: button.midX, y: button.midY))
                    surface.pointerUp(at: CGPoint(x: button.midX, y: button.midY))
                case "key": surface.keyPressed(.command("b"))
                default: surface.keyPressed(.command("e"))
                }
            }
            surface.keyPressed(.tab)
            try type(typed, into: surface)
            press()
            #expect(used == first && width.value == (typed == "999" ? 400 : 120), "\(typed)")
            #expect(!refused.value, "the press is over")
            press()
            #expect(used == second, "\(typed)")
        }
    }

    // A command that has nothing to do with the field, such as play, writes no half of a number and throws nothing away:
    // the typing goes on after it. By its key and from the menu bar, which runs it through the book too.
    @Test(arguments: [true, false]) func aCommandLeavesWhatIsTypedAlone(byKey: Bool) throws {
        let (width, name, plays) = (Value(30.0), Value("intro"), Value(0))
        let (surface, nodes) = show {
            NumberField("Width", number: width, range: 16...400)
            TextField("Name", text: name, commit: .whenDone)
        }
        let commands = CommandBook { [Command("play", name: "Play", key: .command("b")) { plays.value += 1 }] }
        surface.commands = commands
        func play() { if byKey { surface.keyPressed(.command("b")) } else { commands.run("play", on: surface) } }
        surface.focus(nodes[0])
        try type("1", into: surface)
        play()
        #expect(plays.value == 1 && width.value == 30 && surface.editor?.string == "1")
        let editor = try #require(surface.editor)
        editor.insertText("20", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.keyPressed(.return)
        #expect(width.value == 120)
        surface.focus(nodes[1])
        try type("out", into: surface)
        play()
        #expect(plays.value == 2 && name.value == "intro" && surface.editor?.string == "out")
        surface.keyPressed(.return)
        #expect(name.value == "out")
    }

    // The same for a name as for a number: a command that works with it has the one that was typed, also from a field
    // that writes its value only when the typing is done.
    @Test(arguments: [TextField.Commit.everyKey, .whenDone]) func aCommandThatTakesWhatIsTypedHasTheName(
        commit: TextField.Commit
    ) throws {
        let name = Value("intro")
        var saved: [String] = []
        let (surface, _) = show { TextField("Name", text: name, commit: commit) }
        surface.commands = CommandBook {
            [Command("save", name: "Save", key: .command("b")) { saved.append(name.value) }.takingTyped()]
        }
        surface.keyPressed(.tab)
        try type("outro", into: surface)
        surface.keyPressed(.command("b"))
        #expect(saved == ["outro"])
    }

    // A text that is no number is refused as before.
    @Test func aTextThatIsNoNumberIsNotTaken() throws {
        let opacity = Value(50.0)
        let (surface, nodes) = show { NumberField("Opacity", number: opacity, unit: "%", range: 0...100) }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("half", into: surface)
        surface.keyPressed(.return)
        #expect(opacity.value == 50 && field.problem == Words.needsNumber && surface.editor?.string == "half")
        surface.keyPressed(.escape)
        #expect(surface.editor?.string == "50" && field.problem == nil)
    }

    // SPEC 16: a theme file is not trusted. One that sets the drag's pace to nought leaves the number as it
    // is; it never becomes something that is no number.
    @Test func aDragInAThemeWithoutAPaceLeavesTheNumber() throws {
        let file = #"{ "format": 1, "name": "flat", "parent": "dark", "base": { "space.2": 0 } }"#
        let flat = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        flat.choose(.pinned("flat"))
        #expect(flat.theme[.space2] == 0)
        let width = Value(100.0)
        let surface = Surface(look: flat, size: CGSize(width: 300, height: 200))
        let field = try #require(NumberField("Width", number: width).build() as? EntryNode)
        surface.adopt(field)
        surface.layoutSubtreeIfNeeded()
        let start = CGPoint(x: field.frame.minX + 40, y: field.frame.minY + field.box.midY)
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x, y: start.y + 30))
        #expect(width.value == 100)
        surface.pointerDragged(to: CGPoint(x: start.x + 20, y: start.y))
        #expect(width.value == 100)
        surface.pointerUp(at: CGPoint(x: start.x + 20, y: start.y))
        #expect(width.value == 100)
    }

    // "Drag sideways on the field. … Shift and option work as above." "Escape while typing or dragging puts
    // back the old number."
    @Test func aDragSidewaysStepsTheNumberAndAClickPutsTheCursorIn() throws {
        let width = Value(100.0)
        let (surface, nodes) = show { NumberField("Width", number: width) }
        let field = try #require(nodes.first as? EntryNode)
        let start = CGPoint(x: field.frame.minX + 40, y: field.frame.minY + field.box.midY)
        let pace = look.theme[.space2]
        surface.pointerDown(at: start)
        #expect(surface.editor == nil)
        let edge = CGPoint(x: field.frame.minX + field.box.minX + 0.25, y: field.frame.minY + field.box.midY)
        let inside = CGPoint(x: edge.x + 3, y: field.frame.minY + field.box.minY + 3)
        #expect(try pixel(surface, inside.x, inside.y) == bytes(.bg))
        surface.pointerDragged(to: CGPoint(x: start.x + 5 * pace, y: start.y + 30))
        #expect(width.value == 105)
        // "States: … dragging": while it is dragged the field is outlined in the ink and filled, as a control
        // that is held.
        #expect(try pixel(surface, edge.x, edge.y) == bytes(.ink))
        #expect(try pixel(surface, inside.x, inside.y) == bytes(.track))
        surface.pointerDragged(to: CGPoint(x: start.x - 3 * pace, y: start.y))
        #expect(width.value == 97)
        surface.pointerUp(at: CGPoint(x: start.x - 3 * pace, y: start.y))
        #expect(try pixel(surface, inside.x, inside.y) == bytes(.bg))
        // A drag is not a click: the field did not take the focus.
        #expect(surface.editor == nil)
        // With shift, ten steps for each.
        surface.held = .shift
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x + 2 * pace, y: start.y))
        #expect(width.value == 117)
        // Escape puts back the number the drag started from, and the rest of the drag does nothing.
        #expect(surface.keyPressed(.escape))
        #expect(width.value == 97)
        surface.pointerDragged(to: CGPoint(x: start.x + 9 * pace, y: start.y))
        surface.pointerUp(at: CGPoint(x: start.x + 9 * pace, y: start.y))
        #expect(width.value == 97 && surface.editor == nil)
        // A press let go where it went down is a click.
        surface.held = []
        surface.pointerDown(at: start)
        surface.pointerUp(at: start)
        #expect(surface.editor?.string == "97")
    }

    // "unit: shown … as it is written", also in a theme that shows its texts in small letters.
    @Test func aUnitKeepsItsLetters() throws {
        let (_, nodes) = show { NumberField("Level", number: Value(-6.0), unit: "dB") }
        #expect(look.shown("Level") == "level")
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.suffix == "dB")
        // Typed along, it may have any letters.
        for typed in ["12 dB", "12 db", "12DB"] { #expect(field.problem(in: typed) == nil, "\(typed)") }
        #expect(field.problem(in: "12 pt") != nil)
    }

    // A drag on the unit of a field that is typed in sets the problem as an arrow key does, and escape in the drag
    // puts back the old number with the problem it has.
    @Test func aDragOnAFieldThatIsTypedInSetsTheProblemOfTheNumberItShows() throws {
        let opacity = Value(140.0)
        let (surface, nodes) = show { NumberField("Opacity", number: opacity, unit: "%", range: 0...100) }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        #expect(field.problem != nil)
        let unit = CGPoint(x: field.frame.minX + field.box.maxX - 8, y: field.frame.minY + field.box.midY)
        surface.pointerDown(at: unit)
        surface.pointerDragged(to: CGPoint(x: unit.x - 5 * look.theme[.space2], y: unit.y))
        #expect(opacity.value == 100 && field.problem == nil)
        #expect(surface.keyPressed(.escape))
        surface.pointerUp(at: unit)
        #expect(opacity.value == 140 && field.problem != nil && surface.editor?.string == "140")
    }

    // "What was typed and not yet taken is where an arrow key and a drag start from", and escape in the drag puts
    // back the old number.
    @Test func aDragOnAFieldThatIsTypedInStepsFromWhatWasTyped() throws {
        let height = Value(30.0)
        let (surface, nodes) = show { NumberField("Height", number: height, unit: "pt", range: 0...400) }
        let field = try #require(nodes.first as? EntryNode)
        let unit = CGPoint(x: field.frame.minX + field.box.maxX - 8, y: field.frame.minY + field.box.midY)
        let pace = look.theme[.space2]
        surface.keyPressed(.tab)
        try type("100", into: surface)
        surface.pointerDown(at: unit)
        surface.pointerDragged(to: CGPoint(x: unit.x - 5 * pace, y: unit.y))
        #expect(height.value == 95 && surface.editor?.string == "95")
        #expect(surface.keyPressed(.escape))
        surface.pointerUp(at: unit)
        #expect(height.value == 30 && surface.editor?.string == "30")
        // A typed number outside the range is held at its end, and the drag starts from there.
        try type("900", into: surface)
        surface.pointerDown(at: unit)
        surface.pointerDragged(to: CGPoint(x: unit.x - 5 * pace, y: unit.y))
        surface.pointerUp(at: unit)
        #expect(height.value == 395 && surface.editor?.string == "395")
        // So does an arrow key.
        try type("900", into: surface)
        surface.keyPressed(.down)
        #expect(height.value == 399 && surface.editor?.string == "399")
        // And so does a drag after the return that held it.
        try type("900", into: surface)
        surface.keyPressed(.return)
        #expect(height.value == 400 && surface.editor?.string == "400")
        surface.pointerDown(at: unit)
        surface.pointerDragged(to: CGPoint(x: unit.x - 5 * pace, y: unit.y))
        surface.pointerUp(at: unit)
        #expect(height.value == 395 && surface.editor?.string == "395")
    }

    // "Escape while typing or dragging puts back the old number." Things that differed had each its own: after
    // escape in a drag each has it again, and they differ. So also where the number is kept out of the history.
    @Test(arguments: [true, false]) func escapeInADragOnThingsThatDifferPutsBackTheNumberOfEach(undo: Bool) throws {
        let (width, mixed, other) = (Value(30.0, undo: undo), Value(true), Value(70.0))
        // The app gives its things the number, and they differ no more.
        let watch = width.watch {
            other.value = width.value
            mixed.value = false
        }
        let (surface, nodes) = show { NumberField("Width", number: width, unit: "pt", mixed: mixed) }
        let field = try #require(nodes.first as? EntryNode)
        let start = CGPoint(x: field.frame.minX + field.box.maxX - 8, y: field.frame.minY + field.box.midY)
        let pace = look.theme[.space2]
        func dragAndCallOff() {
            surface.pointerDown(at: start)
            for steps in [2.0, 5] { surface.pointerDragged(to: CGPoint(x: start.x - steps * pace, y: start.y)) }
            #expect(width.value == 25 && other.value == 25 && !mixed.value)
            #expect(surface.keyPressed(.escape))
            surface.pointerUp(at: start)
            #expect(width.value == 30 && other.value == 70 && mixed.value && field.problem == nil)
        }
        dragAndCallOff()
        #expect(field.resting.text == "mixed")
        // The same while the field has the keyboard: it starts empty again.
        surface.keyPressed(.tab)
        dragAndCallOff()
        #expect(surface.editor?.string == "")
        _ = watch
    }

    // "A text with a problem …, left with tab …, stays in the field with its message": both go together when a drag
    // sets the number, also a drag that is held at the end of the range and leaves the number as it is.
    @Test func aDragHeldAtTheEndOfTheRangeTakesAwayTheRefusedTextWithItsProblem() throws {
        let height = Value(400.0)
        let (surface, nodes) = show {
            NumberField("Height", number: height, range: 0...400)
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("tall", into: surface)
        surface.keyPressed(.tab)
        #expect(field.resting.text == "tall" && field.problem != nil)
        let start = CGPoint(x: field.frame.minX + 40, y: field.frame.minY + field.box.midY)
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x + 3 * look.theme[.space2], y: start.y))
        surface.pointerUp(at: start)
        #expect(height.value == 400 && field.resting.text == "400" && field.problem == nil)
        // A screen reader's step does the same.
        surface.focus(field)
        try type("tall", into: surface)
        surface.keyPressed(.tab)
        #expect(field.resting.text == "tall" && field.problem != nil)
        let adjust = try #require(field.items.first?.adjust)
        adjust(1)
        #expect(height.value == 400 && field.resting.text == "400" && field.problem == nil)
    }

    // CONTROLS, "Ways to set it": "Type a number and press return." So also the number the field had when it got the
    // focus, when the value was changed from elsewhere since; and escape goes back to the number of that change.
    @Test func afterAChangeFromElsewhereTheNumberOfTheFocusCanBeTypedAgain() throws {
        let height = Value(40.0)
        let (surface, _) = show { NumberField("Height", number: height, unit: "pt") }
        surface.keyPressed(.tab)
        height.value = 30
        let editor = try #require(surface.editor)
        #expect(editor.string == "30")
        editor.selectAll(nil)
        try type("40", into: surface)
        surface.keyPressed(.return)
        #expect(height.value == 40 && editor.string == "40")
        height.value = 30
        editor.selectAll(nil)
        try type("55", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(height.value == 30 && editor.string == "30")
    }

    // "Spoken: 'height, 30 points, stepper'."
    @Test func aNumberFieldIsSpokenWithItsUnitAndCanBeStepped() throws {
        let height = Value(30.0)
        let (_, nodes) = show {
            NumberField("Height", number: height, unit: "pt", unitSpoken: "points", step: 5)
            NumberField("Width", number: height, unit: "Px")
        }
        let field = try #require(nodes.first as? EntryNode)
        let item = try #require(field.items.first)
        guard case .stepper = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        // "Spoken: 'height, 30 points, stepper'." Without a spoken unit, the unit as it is written, not as
        // the theme's case shows it (SPEC 10).
        #expect(item.name == "Height" && item.value == "30 points")
        #expect((nodes[1] as? EntryNode)?.items.first?.value == "30 Px")
        let adjust = try #require(item.adjust)
        adjust(-1)
        #expect(height.value == 25)
    }

    // "`digits` after the point." A number is written the way the region of this Mac writes one.
    @Test func aNumberShowsItsDigits() throws {
        let scale = Value(0.5)
        let (_, nodes) = show { NumberField("Scale", number: scale, digits: 2) }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.resting.text == Sum.written(0.5, digits: 2))
        #expect(Sum.written(0.5, digits: 2).count == 4 && Sum.written(1234, digits: 0) == "1234")
        #expect(Sum.written(-0.001, digits: 1) == Sum.written(0, digits: 1))
    }

    // "Mixed": it shows the word, and "the first change sets the value for all of them", also to the number
    // the value holds already.
    @Test func aMixedNumberFieldShowsTheWordAndTellsTheNumberItHoldsAlready() throws {
        let (width, mixed) = (Value(30.0), Value(true))
        var told = 0
        let watch = width.watch { told += 1 }
        let (surface, nodes) = show { NumberField("Width", number: width, unit: "pt", mixed: mixed) }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.resting.text == "mixed" && field.items.first?.value == "mixed")
        surface.keyPressed(.tab)
        #expect(surface.editor?.string == "")
        try type("30", into: surface)
        surface.keyPressed(.return)
        #expect(width.value == 30 && told == 1)
        _ = watch
    }

    // A mixed field that holds what it held when the focus came was not changed: its empty text is no number
    // that is missing, and no message says so, while it has the focus or after.
    @Test func typingTakenBackInAMixedNumberFieldShowsNoProblem() throws {
        let (width, mixed) = (Value(30.0), Value(true))
        let (surface, nodes) = show {
            NumberField("Width", number: width, unit: "pt", mixed: mixed)
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("5", into: surface)
        try #require(surface.editor).insertText("", replacementRange: NSRange(location: 0, length: 1))
        surface.beats.fireAll()
        #expect(field.problem == nil)
        surface.keyPressed(.tab)
        #expect(field.problem == nil && width.value == 30 && field.resting.text == "mixed")
    }

    // "With option: a tenth of a step": the step is taken from the number, not from its rounded text, and a
    // number with more digits than the field was given shows one more, so that the step is seen.
    @Test func aFineStepIsTakenFromTheNumberAndShown() throws {
        let gain = Value(10.0)
        let (surface, _) = show { NumberField("Gain", number: gain) }
        surface.keyPressed(.tab)
        surface.keyPressed(Key.up.holding(.option))
        surface.keyPressed(Key.up.holding(.option))
        #expect(abs(gain.value - 10.2) < 1e-9)
        #expect(surface.editor?.string == Sum.written(10.2, digits: 1))
        surface.keyPressed(.down)
        #expect(abs(gain.value - 9.2) < 1e-9)
        // A sum may start with a plus.
        #expect(Sum.value(of: "+5") == 5 && Sum.value(of: "3 + +2") == 5)
    }

    // "`digits` after the point." A typed sum is shown with the field's digits; one more digit shows only a tenth of
    // a step that they would not show. What is spoken is what is shown.
    @Test func aTypedSumShowsTheFieldsDigitsAndOnlyAFineStepShowsOneMore() throws {
        let (scale, height) = (Value(0.5), Value(30.0))
        let (surface, nodes) = show {
            NumberField("Scale", number: scale, step: 0.1, digits: 2)
            NumberField("Height", number: height, unit: "pt", unitSpoken: "points")
            Button("Other") {}
        }
        let (first, second) = (try #require(nodes.first as? EntryNode), try #require(nodes[1] as? EntryNode))
        surface.focus(first)
        try type("1/3", into: surface)
        surface.keyPressed(.return)
        #expect(surface.editor?.string == Sum.written(0.33, digits: 2))
        surface.focus(second)
        #expect(first.resting.text == Sum.written(0.33, digits: 2))
        #expect(first.items.first?.value == Sum.written(0.33, digits: 2))
        surface.keyPressed(Key.up.holding(.option))
        surface.keyPressed(Key.up.holding(.option))
        #expect(surface.editor?.string == Sum.written(30.2, digits: 1))
        surface.keyPressed(.tab)
        #expect(second.resting.text == Sum.written(30.2, digits: 1))
        #expect(second.items.first?.value == "\(Sum.written(30.2, digits: 1)) points")
    }

    // SPEC 22.5: "Accessibility is part of the control." The message under a number field is told after the
    // field, as text, as under every other field.
    @Test func aNumberFieldsProblemIsToldAsTextAfterTheField() throws {
        // A number that is out of its range as it stands: the field at rest says so.
        let (_, nodes) = show {
            NumberField("Opacity", number: Value(140.0), unit: "%", range: 0...100)
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.problem != nil)
        let items = field.items
        #expect(items.count == 2)
        guard case .stepper = try #require(items.first).role, case .text = try #require(items.last).role else {
            Issue.record("told as \(items.map(\.role))")
            return
        }
        #expect(items.last?.name == field.problem)
    }

    // "problem (a text that is no number)". A message speaks of what the field holds: when the field is
    // left and shows its good number again, the message goes with what was typed.
    @Test func aProblemGoesWhenTheFieldIsLeftAndShowsItsNumberAgain() throws {
        let height = Value(52.0)
        let (surface, nodes) = show {
            NumberField("Height", number: height, unit: "pt", range: 0...400)
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        try type("tall", into: surface)
        surface.keyPressed(.return)
        #expect(field.problem == Words.needsNumber && height.value == 52)
        surface.keyPressed(.tab)
        #expect(field.problem == nil && field.resting.text == "52" && height.value == 52)
    }

    // "`reads` takes another way to write it, such as `2:00` for a time."
    @Test func aNumberWrittenInAnotherWayIsTakenWhereTheAppReadsIt() throws {
        let length = Value(52.0)
        let (surface, nodes) = show {
            NumberField("Length", number: length, unit: "s", range: 0...400) { typed in
                let parts = typed.split(separator: ":").compactMap { Double($0) }
                return parts.count == 2 ? parts[0] * 60 + parts[1] : typed == "endless" ? .infinity : nil
            }
        }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        for (typed, number) in [("2:00", 120.0), ("1:05 s", 65), ("30+12", 42), ("9:00", 400), ("7", 7)] {
            try type(typed, into: surface)
            surface.keyPressed(.return)
            #expect(length.value == number && field.problem == nil, "\(typed)")
        }
        for typed in ["abc", "endless"] {
            try type(typed, into: surface)
            surface.keyPressed(.return)
            #expect(length.value == 7 && field.problem == Words.needsNumber, "\(typed)")
        }
    }

    // CONTROLS, "Text field": a problem "appears when the user stops typing or leaves the field". An error is never
    // swallowed: a text that is left with tab before its problem was shown is kept, with its message, and the number
    // stays the old one; escape in the field again puts that number back. Plain and mixed fields do the same.
    @Test func aProblemNotYetShownAppearsWhenTheFieldIsLeftWithTheTextItSpeaksOf() throws {
        let (height, width) = (Value(52.0), Value(30.0))
        let (surface, nodes) = show {
            NumberField("Height", number: height, unit: "pt", unitSpoken: "points", range: 0...400)
            NumberField("Width", number: width, unit: "pt", mixed: Value(true))
            Button("Other") {}
        }
        let field = try #require(nodes.first as? EntryNode)
        let message = Words.needsNumber
        for typed in ["tall", "abc", "1920/"] {
            surface.focus(field)
            try type(typed, into: surface)
            surface.keyPressed(.tab)
            #expect(surface.editing !== field)
            #expect(field.resting.text == typed && field.problem == message && height.value == 52, "\(typed)")
            #expect(field.items.first?.value == "\(typed) points" && field.items.last?.name == message)
            #expect(surface.said == message)
            // Back in the field, the text is there to be fixed; escape puts back the old number.
            surface.focus(field)
            #expect(surface.editor?.string == typed && field.problem == message)
            surface.keyPressed(.escape)
            #expect(surface.editor?.string == "52" && field.problem == nil && height.value == 52)
            surface.keyPressed(.tab)
            #expect(field.resting.text == "52" && field.problem == nil)
        }
        // The same text left a second time: its problem was shown, so it goes and the number shows again.
        surface.focus(field)
        try type("tall", into: surface)
        surface.keyPressed(.tab)
        surface.focus(field)
        surface.keyPressed(.tab)
        #expect(field.problem == nil && field.resting.text == "52" && height.value == 52)
        // A field of things that differ does the same, in both cases.
        let mixed = try #require(nodes.dropFirst().first as? EntryNode)
        surface.focus(mixed)
        try type("t10", into: surface)
        surface.keyPressed(.tab)
        #expect(mixed.resting.text == "t10" && mixed.problem == Words.needsNumber && width.value == 30)
        surface.focus(mixed)
        surface.keyPressed(.return)
        surface.keyPressed(.tab)
        #expect(mixed.problem == nil && mixed.resting.text == "mixed" && width.value == 30)
    }

    // CONTROLS, "Number field": "Spoken: "height, 30 points, stepper". Changes are read as they happen." While
    // it is typed in, the system's text view speaks for it: with the unit, and as a stepper.
    @Test func whileItIsTypedInItIsSpokenWithItsUnitAsAStepper() throws {
        let height = Value(30.0)
        let (surface, _) = show {
            NumberField("Height", number: height, unit: "pt", unitSpoken: "points", range: 0...400)
        }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        #expect(editor.accessibilityValueDescription() == "30 points")
        #expect(editor.accessibilityRoleDescription() == NSAccessibility.Role.incrementor.description(with: nil))
        // A screen reader asks by the attribute's name, the way the system's older interface reads an element:
        // the same name, value and words of the role come back.
        func asked(_ attribute: NSAccessibility.Attribute) -> String? {
            editor.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: attribute.rawValue)?
                .takeUnretainedValue() as? String
        }
        #expect(asked(.roleDescription) == NSAccessibility.Role.incrementor.description(with: nil))
        #expect(asked(.description) == "Height" && asked(.valueDescription) == "30 points")
        try type("41", into: surface)
        #expect(editor.accessibilityValueDescription() == "41 points")
    }

    // CONTROLS: "Mixed is the word "mixed", drawn where the value would be: … in a number field". While the
    // field of things that differ has the keyboard and nothing is typed, as after escape, the word stays and is
    // spoken.
    @Test func aFieldOfThingsThatDifferShowsMixedWhileItHasTheKeyboardAndNothingIsTyped() throws {
        let (surface, nodes) = show {
            NumberField("Mixed", number: Value(30), unit: "pt", mixed: Value(true))
        }
        let field = try #require(nodes.first as? EntryNode)
        let bare = try pixel(surface, field.frame.minX + 3, field.frame.minY + field.box.midY)
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        #expect(editor.string.isEmpty && editor.accessibilityValueDescription() == Words.mixed)
        // The word is drawn where the text would stand: its letters cover the box's ground there.
        let row = try stride(from: 6.0, to: 30, by: 0.5).map {
            try pixel(surface, field.frame.minX + $0, field.frame.minY + field.box.midY)
        }
        // More than the cursor, which is a line or two of pixels.
        #expect(row.count { $0 != bare } > 10)
        try type("4", into: surface)
        #expect(editor.accessibilityValueDescription() == "4 pt")
    }

    // SPEC 5: "Nothing ever overlaps or is cut without a way to reach it." Five fields in a row too narrow for
    // them: the message under one stands under its box, never over it.
    @Test func aMessageStandsUnderItsFieldInARowTooNarrowForItsFields() throws {
        let surface = Surface(look: look, size: CGSize(width: 340, height: 900))
        let root = Column {
            Row(align: .start) {
                TextField("Empty", text: Value(""), placeholder: "Untitled")
                TextField("Filled", text: Value("the spring path"))
                TextField("Checked", text: Value("a/b")) {
                    $0.contains("/") ? "A name cannot hold a slash. Remove it." : nil
                }
                TextField("Mixed", text: Value("one"), mixed: Value(true))
                TextField("Off", text: Value("cannot"), when: Value(false))
            }
            Row(align: .start) {
                NumberField("Height", number: Value(30), unit: "pt", range: 0...400)
                NumberField("Opacity", number: Value(140), unit: "%", range: 0...100)
                NumberField("Scale", number: Value(0.5), step: 0.1, digits: 2)
                NumberField("Mixed", number: Value(30), unit: "pt", mixed: Value(true))
                NumberField("Off", number: Value(30), unit: "pt", when: Value(false))
            }
        }.padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> [EntryNode] {
            ((node as? EntryNode).map { [$0] } ?? []) + node.children.flatMap(find)
        }
        let fields = find(root).filter { $0.problem != nil }
        #expect(fields.count == 2)
        // The message is drawn up from the field's foot: it takes the room under the box, all of it and no more.
        for field in fields {
            let under = Double(field.message.count) * look.theme.lineHeight(.textSmall)
            let left = Double(field.frame.height) - Double(field.box.maxY) - under
            #expect(
                left >= 0 && left < look.theme.lineHeight(.textSmall), "\(field.frame), \(field.box), \(field.message)")
        }
    }

    // "A field of things that differed … go back to what stood before the typing": the field's own arrow key after a
    // return is no change from elsewhere, and escape still gives each thing its own number.
    @Test func escapeAfterAReturnAndAnArrowKeyGivesThingsThatDifferedTheirNumbers() throws {
        let (width, mixed, other) = (Value(30.0), Value(true), Value(70.0))
        let watch = width.watch {
            other.value = width.value
            mixed.value = false
        }
        let (surface, _) = show { NumberField("Width", number: width, unit: "pt", mixed: mixed) }
        surface.keyPressed(.tab)
        try type("42", into: surface)
        surface.keyPressed(.return)
        surface.keyPressed(.up)
        #expect(width.value == 43 && other.value == 43)
        #expect(surface.keyPressed(.escape))
        #expect(width.value == 30 && other.value == 70 && mixed.value && surface.editor?.string == "")
        _ = watch
    }

    // The same, with the arrow key before the typing: it gave the things one number, which stood before the typing.
    // Escape shows that number again, all of it selected, and neither return nor leaving finds it wrong.
    @Test func escapeAfterAnArrowKeyAndAReturnShowsTheNumberTheThingsAgreeOn() throws {
        let (width, mixed, other) = (Value(30.0), Value(true), Value(70.0))
        let watch = width.watch {
            other.value = width.value
            mixed.value = false
        }
        let (surface, nodes) = show { NumberField("Width", number: width, unit: "pt", mixed: mixed) }
        let field = try #require(nodes.first as? EntryNode)
        surface.keyPressed(.tab)
        surface.keyPressed(.up)
        try type("9", into: surface)
        surface.keyPressed(.return)
        #expect(width.value == 9 && other.value == 9)
        #expect(surface.keyPressed(.escape))
        #expect(width.value == 31 && other.value == 31 && !mixed.value)
        #expect(surface.editor?.string == "31" && surface.editor?.selectedRange().length == 2)
        // Return takes what stands there, and finds nothing wrong with it.
        surface.keyPressed(.return)
        #expect(field.problem == nil && width.value == 31)
        surface.focus(nil)
        #expect(field.problem == nil && field.resting.text == "31" && width.value == 31)
        _ = watch
    }
}
