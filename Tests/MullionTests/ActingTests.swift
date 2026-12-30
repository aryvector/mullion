import AppKit
import Testing

@testable import Mullion

// What an app hangs on a part beside its look: work that runs when a value changes, the keyboard for a part that asks
// for it, and to be told that a field refuses what it shows.

@MainActor @Suite struct ActingParts {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(_ width: Double = 400, @Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: width, height: 300))
        surface.commands = CommandBook { [] }
        surface.adopt(Column(parts).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func find<N: Node>(_ kind: N.Type, in surface: Surface) throws -> N {
        func find(_ node: Node) -> N? { node as? N ?? node.children.lazy.compactMap(find).first }
        return try #require(surface.root.flatMap(find))
    }

    /// Types in place of all the field holds.
    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    @Test func workRunsAfterEachChangeWhileThePartShows() throws {
        let zoom = Value(1.0)
        let folded = Value(false)
        var heard: [Double] = []
        let surface = show {
            Panel("one", folded: folded) { Text("text").onChange(of: zoom) { heard.append($0) } }
        }
        #expect(heard.isEmpty)
        zoom.value = 2
        zoom.value = 2
        zoom.value = 3
        #expect(heard == [2, 3])
        folded.value = true
        zoom.value = 4
        #expect(heard == [2, 3] && zoom.watcherCount == 0)
        surface.adopt(nil)
    }

    // A reading that was worked out from another belongs to nobody but the part.
    @Test func workRunsForAReadingThatNobodyKeeps() {
        let zoom = Value(1.0)
        var heard: [Bool] = []
        let surface = show { Text("text").onChange(of: zoom.map { $0 > 1 }) { heard.append($0) } }
        zoom.value = 2
        #expect(heard == [true])
        surface.adopt(nil)
        #expect(zoom.watcherCount == 0)
    }

    // A command's key sets the value: the keyboard comes at the next layout, whatever else that key changed.
    @Test func aCommandsKeyBringsTheKeyboard() throws {
        let asks = Value(false, undo: false)
        let commands = { @MainActor @Sendable in
            [Command("form.edit", name: "Edit", key: .command("e")) { asks.value = true }]
        }
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = CommandBook(commands)
        surface.adopt(
            Column {
                Button("first") {}
                TextField("Name", text: Value("")).takesKeyboard(when: asks)
            }.build())
        surface.layoutSubtreeIfNeeded()
        surface.focus(try find(ButtonNode.self, in: surface))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.keyPressed(.command("e")))
        surface.layoutSubtreeIfNeeded()
        #expect(try surface.focused === find(TextFieldNode.self, in: surface) && !asks.value)
    }

    @Test func whereTwoPartsAskTheLastHasTheKeyboardAndBothCanAskAgain() throws {
        let (one, two) = (Value(false, undo: false), Value(false, undo: false))
        let surface = show {
            TextField("one", text: Value("")).takesKeyboard(when: one)
            TextField("two", text: Value("")).takesKeyboard(when: two)
        }
        let fields = try #require(surface.root).children
        one.value = true
        two.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(!one.value && !two.value && surface.focused === fields[1])
        one.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(!one.value && surface.focused === fields[0])
    }

    // A button beside the field goes by what the field shows now: nothing once it is folded away or off.
    @Test func aFieldThatIsGoneOrOffRefusesNothing() throws {
        let (folded, on, refused) = (Value(false), Value(true), Value(false))
        let surface = show {
            Panel("form", folded: folded) {
                NumberField("Height", number: Value(30), range: 0...400, when: on, refused: refused)
            }
        }
        surface.focus(try find(NumberFieldNode.self, in: surface))
        try type("tall", into: surface)
        #expect(refused.value)
        folded.value = true
        #expect(!refused.value)
        let (used, wrong) = (Value(true), Value(false))
        let other = show { NumberField("Height", number: Value(500), range: 0...400, when: used, refused: wrong) }
        #expect(wrong.value)
        used.value = false
        #expect(!wrong.value)
        used.value = true
        #expect(wrong.value && other.focused == nil)
    }

    @Test func aValueBringsTheKeyboardIntoAPart() throws {
        let asks = Value(false, undo: false)
        let folded = Value(true)
        let surface = show {
            Button("first") {}
            Panel("form", folded: folded) {
                Column {
                    Text("a text is no stop")
                    TextField("Name", text: Value(""))
                    TextField("Place", text: Value(""))
                }.takesKeyboard(when: asks)
            }
        }
        #expect(surface.focused == nil)
        // The value is true before the part is there: it has the keyboard as it appears.
        asks.value = true
        folded.value = false
        surface.layoutSubtreeIfNeeded()
        let name = try find(TextFieldNode.self, in: surface)
        #expect(surface.focused === name && surface.editing === name && !asks.value)
        surface.focus(nil)
        asks.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused === name && !asks.value)
    }

    @Test func theAppHearsThatAFieldRefusesWhatItShows() throws {
        let (height, refused) = (Value(30.0), Value(false))
        let surface = show { NumberField("Height", number: height, range: 0...400, refused: refused) }
        let field = try find(NumberFieldNode.self, in: surface)
        surface.focus(field)
        try type("tall", into: surface)
        #expect(refused.value && height.value == 30)
        try type("40", into: surface)
        #expect(!refused.value)
        try type("tall", into: surface)
        surface.focus(nil)
        #expect(refused.value && height.value == 30)
        // Set from elsewhere, the field shows a number it takes.
        height.value = 50
        #expect(!refused.value)
        let (color, wrong) = (Value(ColorField.Pick.token(.accent)), Value(false))
        let other = show { ColorField("Fill", color: color, refused: wrong) }
        let fill = try find(ColorFieldNode.self, in: other)
        other.focus(fill)
        try type("no colour", into: other)
        #expect(wrong.value)
        #expect(fill.items.last?.name == "Theme colours for Fill")
    }

    // A field that is off cannot be put right by the user: it shows no message, and says none.
    @Test func aFieldThatIsOffShowsNoProblem() throws {
        let on = Value(false)
        let surface = show { NumberField("Height", number: Value(500), range: 0...400, when: on) }
        let field = try find(NumberFieldNode.self, in: surface)
        #expect(field.message.isEmpty && !field.items.contains { $0.name.contains("400") })
        let tall = field.frame.height
        on.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(!field.message.isEmpty && field.frame.height > tall)
    }

    // Beside an area that needs more than its share, a text is wrapped to the room that is left. Where the area beside
    // it folds for want of room, the text is wrapped to all of it.
    @Test(arguments: [false, true]) func wrappedTextIsLaidOutForTheWidthItGets(folds: Bool) throws {
        let long = String(repeating: "a word and another ", count: 8)
        let surface = show(500) {
            Split {
                Area("wide", share: 1, smallest: folds ? 480 : 340, folds: folds) { Text("wide") }
                Panel("text") { Text(long, lines: .wrap) }
            }
        }
        func texts(_ node: Node) -> [TextNode] { (node as? TextNode).map { [$0] } ?? node.children.flatMap(texts) }
        let root = try #require(surface.root)
        let text = try #require(texts(root).first { $0.rows.count > 1 })
        let theme = look.theme
        let widest =
            text.rows.map {
                look.fonts.width(of: $0, family: theme[.fontMono], size: theme[.textBody], bold: false)
            }.max() ?? 0
        let panel = try find(PanelNode.self, in: surface)
        #expect(panel.frame.maxX <= 500 && widest <= panel.frame.width)
        // No line has room for another word.
        #expect(panel.frame.width - widest < 110)
        #expect(text.frame.height >= Double(text.rows.count) * theme.lineHeight() - 1)
    }

    /// The view that the system gives a press at this point of the surface.
    private func pressed(at point: CGPoint, in surface: Surface) -> NSView? {
        let window = NSView(frame: surface.frame)
        window.addSubview(surface)
        defer { surface.removeFromSuperview() }
        return surface.hitTest(surface.convert(point, to: window))
    }

    // A part over a hosted view has the press; beside it the view has.
    @Test func aPartOverAHostedViewIsPressed() throws {
        var presses = 0
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let surface = show {
            Stack {
                Hosted("view", view: view).width(.fixed(200)).height(.fixed(100))
                Button("over") { presses += 1 }
            }
        }
        let button = try find(ButtonNode.self, in: surface)
        let over = CGPoint(x: button.frame.midX, y: button.frame.midY)
        let hosted = try find(HostedNode.self, in: surface)
        let beside = CGPoint(x: hosted.frame.maxX - 5, y: hosted.frame.maxY - 5)
        #expect(!button.frame.contains(beside))
        #expect(pressed(at: over, in: surface) === surface)
        #expect(pressed(at: beside, in: surface)?.isDescendant(of: view) == true)
    }

    // What stands around a hosted view and takes the pointer itself, as a scrolled area, leaves the press to the view.
    @Test func aHostedViewInAScrolledAreaIsPressed() throws {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 200, height: 600))
        let surface = show {
            Scroll { Hosted("view", view: view).width(.fixed(200)).height(.fixed(600)) }.height(.fixed(200))
        }
        let hosted = try find(HostedNode.self, in: surface)
        let inside = CGPoint(x: hosted.frame.minX + 20, y: hosted.frame.minY + 150)
        #expect(pressed(at: inside, in: surface)?.isDescendant(of: view) == true)
    }

    // MARK: Coming into view

    /// A list of a fixed height that reaches past the foot of its scrolled area, and what follows the chosen row under it.
    private struct Chooser {
        let surface: Surface
        let chosen: Value<Int?>
        let (scroll, rows, below): (ScrollNode, RowsNode, Node)

        /// The box of a row, and whether the area shows all of a box.
        @MainActor func shows(_ box: CGRect) -> Bool { scroll.frame.insetBy(dx: 0, dy: -0.01).contains(box) }
        @MainActor func middle(_ row: Int) -> CGPoint { CGPoint(x: 50, y: rows.box(of: row).midY) }
        @MainActor func press(_ row: Int, clicks: Int = 1) {
            let point = middle(row)
            surface.pointerDown(at: point, clicks: clicks)
            surface.layoutSubtreeIfNeeded()
            surface.pointerUp(at: point)
            surface.layoutSubtreeIfNeeded()
        }
    }

    private func chooser(
        tall: Double = 40, area: Double = 200, opens: (@MainActor (Int) -> Void)? = nil
    ) throws -> Chooser {
        let chosen = Value<Int?>(nil)
        let list = ListValue(Array(0..<20))
        let surface = show {
            Scroll {
                List(list, selected: chosen, named: "Properties", onOpen: opens) { Text("\($0)") }.height(.fixed(220))
                Switcher(chosen.map { $0 != nil }) { isChosen in
                    if isChosen { box(200, tall) { _, _ in } }
                }.comesIntoView(with: chosen)
            }.height(.fixed(area))
            Button("elsewhere") { chosen.value = 7 }
        }
        let scroll = try find(ScrollNode.self, in: surface)
        let below = try #require(scroll.children.first?.children.last)
        return Chooser(
            surface: surface, chosen: chosen, scroll: scroll, rows: try find(RowsNode.self, in: surface), below: below)
    }

    @Test func whatFollowsAChosenRowComesIntoViewOnceThePressIsOver() throws {
        let made = try chooser()
        let point = made.middle(3)
        made.surface.pointerDown(at: point)
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.chosen.value == 3 && made.scroll.offset == 0, "nothing moves under a button that is down")
        made.surface.pointerUp(at: point)
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.scroll.offset > 0 && made.shows(made.below.frame) && made.shows(made.rows.box(of: 3)))
        #expect(made.below.frame.maxY == made.scroll.frame.maxY, "no further than it takes")
        // Another row: it shows already, and nothing moves.
        let offset = made.scroll.offset
        made.press(5)
        #expect(made.chosen.value == 5 && made.scroll.offset == offset)
    }

    @Test func thePressedRowStaysInSightWhereBothDoNotFit() throws {
        let made = try chooser(tall: 150)
        made.press(2)
        let row = made.rows.box(of: 2)
        #expect(abs(row.minY - made.scroll.frame.minY) < 0.01 && made.shows(row))
        #expect(made.below.frame.minY < made.scroll.frame.maxY && made.below.frame.maxY > made.scroll.frame.maxY)
        // Where not even its start fits beside the row, a scroll would show nothing of it.
        let low = try chooser(area: 100)
        low.press(0)
        #expect(low.chosen.value == 0 && low.scroll.offset == 0)
    }

    @Test func theArrowKeysBringItToo() throws {
        let made = try chooser()
        made.press(2)
        made.scroll.move(to: 0)
        made.surface.layoutSubtreeIfNeeded()
        made.surface.keyPressed(.down)
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.chosen.value == 3 && made.shows(made.below.frame) && made.shows(made.rows.box(of: 3)))
        let offset = made.scroll.offset
        made.surface.keyPressed(.down)
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.chosen.value == 4 && made.scroll.offset == offset, "it does not go back and forth")
    }

    // The second click of a double click is on the row of the first.
    @Test func aListThatOpensItsRowsWaitsForTheSecondClick() throws {
        var opened: [Int] = []
        let made = try chooser(opens: { opened.append($0) })
        made.press(3)
        #expect(made.chosen.value == 3 && made.scroll.offset == 0)
        made.press(3, clicks: 2)
        #expect(opened == [3] && made.scroll.offset == 0)
        made.surface.beats.fireAll()
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.shows(made.below.frame) && made.shows(made.rows.box(of: 3)))
        // Who scrolls meanwhile decides what shows.
        let other = try chooser(opens: { _ in })
        other.press(3)
        other.surface.scroll(CGSize(width: 0, height: -5), phase: .changed, momentum: false, from: other.rows.parent)
        let offset = other.scroll.offset
        other.surface.beats.fireAll()
        other.surface.layoutSubtreeIfNeeded()
        #expect(other.scroll.offset == offset)
    }

    @Test func aValueChangedFromElsewhereMovesNothing() throws {
        let made = try chooser()
        made.chosen.value = 4
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.below.frame.height == 40 && made.scroll.offset == 0, "by the app")
        let button = try find(ButtonNode.self, in: made.surface)
        let point = CGPoint(x: button.frame.midX, y: button.frame.midY)
        made.surface.pointerDown(at: point)
        made.surface.pointerUp(at: point)
        made.surface.layoutSubtreeIfNeeded()
        #expect(made.chosen.value == 7 && made.scroll.offset == 0, "by a press beside the area")
    }
}
