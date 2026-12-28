import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Tool strip": "Use it for a set of tools of which one is active: select, split, slip. Properties: a
// list of command ids; `selected` value; `names` value (shown or hidden); `along`: down or across. … Hide names
// is the last item of the strip. With names hidden, the same spot shows them again. Hidden names stay in each
// tool's tooltip and in what is spoken. Keys: arrow keys move between tools; space or return selects; each
// tool's own key selects it from anywhere. Spoken: "tools, group", then "split, 2 of 3, not selected, C"."

@MainActor @Suite struct ToolStrips {
    let look: Look
    static let ids = ["tool.select", "tool.split", "tool.slip"]

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(_ commands: @escaping @MainActor () -> [Command], @Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.commands = CommandBook(commands)
        surface.adopt(Column(parts).padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func strip(in surface: Surface) throws -> ToolStripNode {
        func all(_ node: Node) -> [ToolStripNode] {
            ((node as? ToolStripNode).map { [$0] } ?? []) + node.children.flatMap(all)
        }
        return try #require(surface.root.map(all)?.first)
    }

    /// Three tools; the third has no picture. `ran` gets the name of each one whose block ran.
    private func three(_ ran: @escaping @MainActor (String) -> Void) -> @MainActor () -> [Command] {
        {
            [
                Command("tool.select", name: "select", key: Key("v"), icon: .add) { ran("select") },
                Command("tool.split", name: "split", key: Key("c"), icon: .remove) { ran("split") },
                Command("tool.slip", name: "slip", key: Key("y")) { ran("slip") },
            ]
        }
    }

    private func click(_ item: Item, of strip: ToolStripNode, in surface: Surface) {
        let point = CGPoint(x: strip.frame.minX + item.box.midX, y: strip.frame.minY + item.box.midY)
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
    }

    private func namesItem(_ strip: ToolStripNode) throws -> Item {
        try #require(
            strip.items.first {
                if case .button = $0.role { true } else { false }
            })
    }

    @Test func eachToolIsSpokenWithItsPlaceWhetherItIsSelectedAndItsKey() throws {
        let surface = show(three { _ in }) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: Value(true))
        }
        let children = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        let group = try #require(children.first { $0.accessibilityRole() == .radioGroup })
        #expect(group.accessibilityLabel() == "Tools")
        // "2 of 3" is the system's own count of the group's members: the three tools, and not "hide names".
        let tools = try #require(group.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(tools.map { $0.accessibilityLabel() } == ["select", "split", "slip"])
        #expect(
            tools.map { $0.accessibilityValueDescription() } == [
                "1 of 3, selected, V", "2 of 3, not selected, C", "3 of 3, not selected, Y",
            ])
        #expect(tools.map { $0.isAccessibilitySelected() } == [true, false, false])
        let names = try #require(children.last)
        #expect(names.accessibilityRole() == .button && names.accessibilityLabel() == "Hide names")
    }

    // As wide as its panel, a strip that runs down has its rows from edge to edge: the fill, the key and the click.
    @Test func theRowsOfAWideStripReachItsEnd() throws {
        let tool = Value("tool.select")
        let names = Value(true)
        let surface = show(three { _ in }) {
            Panel("Tools", padding: .space0) {
                ToolStrip(Self.ids, selected: tool, showsNames: names).width(.fill)
            }
        }
        let strip = try strip(in: surface)
        for shown in [true, false] {
            names.value = shown
            surface.layoutSubtreeIfNeeded()
            #expect(strip.frame.width > 500 && strip.items.allSatisfy { $0.box.width == strip.frame.width })
            #expect(strip.liesOnPanelsEdge, "the panel's outline is there already")
        }
        surface.pointerDown(at: CGPoint(x: strip.frame.maxX - 8, y: strip.frame.minY + strip.items[1].box.midY))
        surface.pointerUp(at: CGPoint(x: strip.frame.maxX - 8, y: strip.frame.minY + strip.items[1].box.midY))
        #expect(tool.value == "tool.split")

        let alone = show(three { _ in }) { ToolStrip(Self.ids, selected: tool, showsNames: names) }
        #expect(try !self.strip(in: alone).liesOnPanelsEdge)
    }

    // The window asks what its content needs at other widths too, and its parts keep what they worked out for the last one.
    @Test func whatIsOnlyMeasuredAtAnotherWidthIsLaidOutAgain() throws {
        let tools = ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: Value(true)).width(.fill)
        let note = Text("A longer note that is meant to be read, in more lines than one.", lines: .wrap)
        // Where no part is another size in another width, nothing is measured and nothing laid out again.
        let plain = show(three { _ in }) { Panel("Tools", padding: .space0) { tools } }
        _ = plain.request(room: 2_000)
        plain.layoutSubtreeIfNeeded()
        #expect(plain.counts.layouts == 1)

        let surface = show(three { _ in }) {
            Panel("Tools", padding: .space0) {
                tools
                note
            }.largest(width: 200)
        }
        let strip = try strip(in: surface)
        let rows: [CGRect] = strip.items.map { $0.box }
        let frame = strip.frame
        for row in rows { #expect(row.width == frame.width) }
        let layouts = surface.counts.layouts
        _ = surface.request(room: 2_000)
        surface.layoutSubtreeIfNeeded()
        let after: [CGRect] = strip.items.map { $0.box }
        #expect(after == rows && strip.frame == frame)
        #expect(surface.counts.layouts == layouts + 1, "once, and it asks for no other")
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == layouts + 1)
    }

    // Tools in two groups are two strips over the same values, and the item that hides the names is there once.
    @Test func aSecondStripLeavesOutTheItemThatHidesTheNames() throws {
        let (tool, names) = (Value("tool.select"), Value(true))
        let surface = show(three { _ in }) {
            ToolStrip(["tool.select", "tool.split"], selected: tool, showsNames: names, hasNamesItem: false)
        }
        let strip = try strip(in: surface)
        #expect(strip.items.map(\.name) == ["select", "split"])
        surface.keyPressed(.tab)
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        #expect(surface.keyPressed(.space) && tool.value == "tool.split" && names.value, "it ends on its last tool")
        let wide = strip.frame.width
        names.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(strip.frame.width < wide)
        // Across, no item has to stay in its spot: it is as long as its pictures.
        let across = try self.strip(
            in: show(three { _ in }) {
                ToolStrip(Array(Self.ids.prefix(2)), selected: tool, showsNames: names, hasNamesItem: false, .across)
            })
        #expect(across.items.last?.box.maxX == across.frame.width)
        // One without a tool takes no room and no key.
        let empty = show(three { _ in }) {
            ToolStrip(["none"], selected: tool, showsNames: names, hasNamesItem: false)
        }
        empty.keyPressed(.tab)
        #expect(try !empty.keyPressed(.space) || self.strip(in: empty).items.isEmpty)
    }

    @Test func aClickSelectsAToolAndRunsItsCommandOnce() throws {
        var ran: [String] = []
        let tool = Value("tool.select")
        let surface = show(three { ran.append($0) }) { ToolStrip(Self.ids, selected: tool, showsNames: Value(true)) }
        let strip = try strip(in: surface)
        click(strip.items[1], of: strip, in: surface)
        #expect(tool.value == "tool.split" && ran == ["split"])
        guard case .option(on: true, _) = strip.items[1].role, case .option(on: false, _) = strip.items[0].role else {
            Issue.record("the tool that was clicked is not the selected one")
            return
        }
    }

    @Test func arrowKeysMoveBetweenToolsAndSpaceOrReturnSelects() throws {
        let tool = Value("tool.split")
        let names = Value(true)
        let surface = show(three { _ in }) {
            ToggleButton("Snap", on: Value(false))
            ToolStrip(Self.ids, selected: tool, showsNames: names)
        }
        let strip = try strip(in: surface)
        // One stop for the whole strip; the keyboard enters at the selected tool.
        surface.keyPressed(.tab)
        surface.keyPressed(.tab)
        #expect(strip.items.map(\.hasFocus) == [false, true, false, false])
        #expect(surface.keyPressed(.down) && tool.value == "tool.split")
        #expect(strip.items.map(\.hasFocus) == [false, false, true, false])
        #expect(surface.keyPressed(.space) && tool.value == "tool.slip")
        #expect(surface.keyPressed(.up) && surface.keyPressed(.left) && surface.keyPressed(.up))
        #expect(surface.keyPressed(.return) && tool.value == "tool.select")
        // "Hide names" is reached by the same keys, and the keys stop at the strip's ends.
        for _ in 0..<5 { surface.keyPressed(.right) }
        #expect(strip.items.map(\.hasFocus) == [false, false, false, true])
        #expect(surface.keyPressed(.return) && !names.value && tool.value == "tool.select")
    }

    // "Hide names is the last item of the strip. With names hidden, the same spot shows them again." In a strip
    // that runs across too: it keeps the length it has with the names shown (CONTROLS, "Tool strip across").
    @Test func inAStripThatRunsAcrossHideNamesIsLastAndKeepsItsSpot() throws {
        let names = Value(true)
        let surface = show(three { _ in }) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: names, .across)
        }
        let strip = try strip(in: surface)
        #expect(strip.items.map(\.name) == ["select", "split", "slip", "Hide names"])
        let (spot, size, tools) = (try namesItem(strip).box, strip.frame.size, strip.items.map { $0.box })
        #expect(spot.maxX == size.width)
        // Last for the keyboard too: the arrows end on it.
        surface.keyPressed(.tab)
        for _ in 0..<5 { surface.keyPressed(.right) }
        #expect(strip.items.map(\.hasFocus) == [false, false, false, true])
        #expect(surface.keyPressed(.return) && !names.value)
        surface.layoutSubtreeIfNeeded()
        #expect(strip.items.map(\.name) == ["select", "split", "slip", "Show names"])
        #expect(try namesItem(strip).box == spot && strip.frame.size == size)
        // The tools stand from the start and are narrower: the room they leave lies before the last item.
        #expect(strip.items[0].box.minX == 0 && strip.items[0].box.width < tools[0].width)
        #expect(strip.items[1].box.minX == strip.items[0].box.maxX)
        #expect(surface.keyPressed(.return) && names.value)
        surface.layoutSubtreeIfNeeded()
        #expect(strip.items.map { $0.box } == tools && strip.frame.size == size)
    }

    @Test func eachToolsOwnKeySelectsItFromAnywhere() throws {
        var ran: [String] = []
        let tool = Value("tool.select")
        let surface = show(three { ran.append($0) }) {
            TickBox("done", on: Value(false))
            TextField("name", text: Value(""))
            ToolStrip(Self.ids, selected: tool, showsNames: Value(true))
        }
        #expect(surface.keyPressed(Key("c")) && tool.value == "tool.split" && ran == ["split"])
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(Key("y")) && tool.value == "tool.slip" && ran == ["split", "slip"])
        // A text field takes letters (SPEC 7): typing "c" in it selects no tool.
        surface.keyPressed(.tab)
        #expect(!surface.keyPressed(Key("c")) && tool.value == "tool.slip")
    }

    // SPEC 6, Undo: "While a command runs, Mullion notes each value it changes and the value it had before. Those
    // notes are one undo step, named after the command. ⌘Z puts the old values back; ⇧⌘Z applies them again."
    // Taking a tool is its command's change of `selected`.
    @Test func undoPutsBackTheToolAToolsCommandTookAndRedoTakesItAgain() throws {
        let tool = Value("tool.select")
        let ran = Value("nothing")
        let surface = show(three { ran.value = $0 }) { ToolStrip(Self.ids, selected: tool, showsNames: Value(true)) }
        let history = History(.builtIn)
        surface.history = history
        #expect(surface.keyPressed(Key("c")) && tool.value == "tool.split" && ran.value == "split")
        #expect(history.count == 1 && history.undoName == "split")
        #expect(history.undo() && tool.value == "tool.select" && ran.value == "nothing")
        #expect(history.redo() && tool.value == "tool.split" && ran.value == "split")
    }

    // Whatever undoes an action sits exactly where the action was started: the item that shows the names again is in
    // the place of the one that hid them.
    @Test(arguments: [Axis.down, .across])
    func hideNamesAndShowNamesAreTheSameSpot(along: Axis) throws {
        let names = Value(true)
        let surface = show(three { _ in }) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: names, along)
        }
        let strip = try strip(in: surface)
        let hide = try namesItem(strip)
        let (spot, size) = (hide.box.origin, strip.frame.size)
        let corner = strip.frame.origin
        #expect(hide.name == "Hide names")
        click(hide, of: strip, in: surface)
        surface.layoutSubtreeIfNeeded()
        #expect(!names.value)
        let show = try namesItem(strip)
        #expect(show.name == "Show names")
        #expect(show.box.origin == spot && strip.frame.origin == corner)
        // A strip that runs down gets narrower; one that runs across keeps its length (CONTROLS, "Tool strip
        // across").
        #expect(along == .across ? strip.frame.size == size : strip.frame.width < size.width)
        // The same point, pressed again, brings the names back.
        let point = CGPoint(x: corner.x + spot.x + 4, y: corner.y + spot.y + 4)
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
        #expect(names.value && strip.frame.size == size)
    }

    @Test func hiddenNamesAreStillSpokenAndAToolWithoutAPictureKeepsItsName() throws {
        let names = Value(false)
        let surface = show(three { _ in }) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: names)
            ToolStrip(["tool.select", "tool.split"], selected: Value("tool.select"), showsNames: names)
        }
        func all(_ node: Node) -> [ToolStripNode] {
            ((node as? ToolStripNode).map { [$0] } ?? []) + node.children.flatMap(all)
        }
        let strips = surface.root.map(all) ?? []
        try #require(strips.count == 2)
        #expect(strips[0].items.map(\.name) == ["select", "split", "slip", "Show names"])
        #expect(strips[0].items[1].value == "2 of 3, not selected, C")
        // Pictures only are one click area wide; a name with no picture to stand for it stays.
        let target: Double = look.theme[.sizeTarget]
        #expect(Double(strips[1].frame.width) == target)
        #expect(strips[0].frame.width > strips[1].frame.width)
    }

    @Test func aToolWhoseCommandCannotRunIsOff() throws {
        var ran: [String] = []
        let can = Value(false)
        let tool = Value("tool.select")
        let commands: @MainActor () -> [Command] = {
            [
                Command("tool.select", name: "select", key: Key("v")) { ran.append("select") },
                Command("tool.split", name: "split", key: Key("c"), when: can) { ran.append("split") },
            ]
        }
        let surface = show(commands) { ToolStrip(Self.ids, selected: tool, showsNames: Value(true)) }
        let strip = try strip(in: surface)
        // An id the app has no command for is left out.
        #expect(strip.items.map(\.name) == ["select", "split", "Hide names"])
        #expect(strip.items.map(\.isOff) == [false, true, false])
        // The arrows pass over a tool that is off, as tab passes over a control that is off.
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.down) && strip.items.map(\.hasFocus) == [false, false, true])
        #expect(surface.keyPressed(.up) && strip.items.map(\.hasFocus) == [true, false, false])
        click(strip.items[1], of: strip, in: surface)
        #expect(!surface.keyPressed(Key("c")) && tool.value == "tool.select" && ran.isEmpty)
        can.value = true
        #expect(strip.items.map(\.isOff) == [false, false, false])
        #expect(surface.keyPressed(Key("c")) && tool.value == "tool.split" && ran == ["split"])
    }

    // SPEC 7: "The command list can change while the app runs."
    @Test func aToolWhoseCommandComesLaterJoinsTheStrip() throws {
        let made = ListValue(["select", "split"])
        let commands: @MainActor () -> [Command] = {
            Command.each(made) { name in Command("tool.\(name)", name: name) {} }
        }
        let surface = show(commands) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: Value(true))
        }
        let strip = try strip(in: surface)
        #expect(strip.items.map(\.name) == ["select", "split", "Hide names"])
        made.append("slip")
        surface.layoutSubtreeIfNeeded()
        #expect(strip.items.map(\.name) == ["select", "split", "slip", "Hide names"])
    }

    // SPEC 7: "A command is an action with a name. It is written once and Mullion uses it everywhere." A tool
    // taken in a menu or by command search is the tool of the strip.
    @Test func aToolRunFromAMenuOrBySearchIsTheToolOfTheStrip() throws {
        let tool = Value("tool.select")
        let surface = show(three { _ in }) { ToolStrip(Self.ids, selected: tool, showsNames: Value(true)) }
        let strip = try strip(in: surface)
        #expect(surface.commands?.run("tool.slip", on: surface) == true && tool.value == "tool.slip")
        guard case .option(on: true, _) = strip.items[2].role, case .option(on: false, _) = strip.items[0].role else {
            Issue.record("the tool that was run is not the selected one")
            return
        }
    }

    // An icon is never the only way to learn what a control does. With the names hidden the item that shows them
    // again is a plus alone.
    @Test func thePlusThatShowsTheNamesAgainSaysSo() throws {
        let names = Value(false)
        let surface = show(three { _ in }) { ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: names) }
        let strip = try strip(in: surface)
        let box = try namesItem(strip).box
        #expect(strip.told(at: CGPoint(x: box.midX, y: box.midY)) == Told(name: "Show names", key: nil, line: ""))
        // Its own words say it while the names show.
        names.value = true
        surface.layoutSubtreeIfNeeded()
        let shown = try namesItem(strip).box
        #expect(strip.told(at: CGPoint(x: shown.midX, y: shown.midY)) == nil)
    }

    // "Hidden names stay in each tool's tooltip." Tooltip: "It shows after the pointer rests, and at once on
    // keyboard focus when the user moves by keyboard. … It never covers the control it belongs to": the tooltip
    // of a tool comes with each arrow key, and it stands at its own tool, not at the strip's start.
    @Test func theTooltipOfAToolComesWithEachArrowKeyAndStandsAtItsTool() throws {
        let surface = show(three { _ in }) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: Value(false), .across)
        }
        let strip = try strip(in: surface)
        func tip() -> [String] {
            surface.layoutSubtreeIfNeeded()
            return [surface.tip?.told.name ?? "", "\((surface.tip?.frame.minX ?? 0) - strip.frame.minX)"]
        }
        surface.keyPressed(.tab)
        #expect(tip() == ["select", "\(strip.items[0].box.minX)"])
        surface.keyPressed(.right)
        #expect(tip() == ["split", "\(strip.items[1].box.minX)"])
        surface.keyPressed(.right)
        surface.keyPressed(.right)
        #expect(tip().first == "Show names")
        // At the end the key moves nothing, and the tooltip a key takes away stays away.
        surface.keyPressed(.right)
        #expect(surface.tip == nil)
        // By pointer too: the tooltip of the tool the pointer rests on stands at that tool.
        let box = strip.items[1].box
        surface.pointerMoved(to: CGPoint(x: strip.frame.minX + box.midX, y: strip.frame.minY + box.midY))
        surface.beats.fireAll()
        #expect(tip() == ["split", "\(box.minX)"])
    }

    // CONTROLS, true of every control: "Its focus ring is `line.focus` in `color.focus`, outside its edge."
    // Tooltip: "It never covers the control it belongs to." A tooltip that comes with the keyboard lies on no
    // part of the ring, and in a strip that runs down it lies on no other tool of the strip.
    @Test(arguments: [Axis.down, .across])
    func aTooltipThatComesWithTheKeyboardLiesOnNeitherTheRingNorTheStrip(along: Axis) throws {
        let surface = show(three { _ in }) {
            ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: Value(false), along)
        }
        let strip = try strip(in: surface)
        surface.keyPressed(.tab)
        surface.keyPressed(along == .down ? .down : .right)
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        #expect(tip.told.name == "split")
        #expect(!tip.frame.intersects(strip.ring(in: look.theme)), "\(tip.frame)")
        #expect(!tip.frame.intersects(strip.frame), "\(tip.frame)")
    }

    // CONTROLS, "Tool strip": "hide names" is its words alone, which start where the names of the tools do. Hidden, a
    // plus stands for them.
    @Test func hideNamesIsWordsThatStartWhereTheNamesDo() throws {
        /// How far into its item the first thing is drawn that the item "hide names" shows.
        func start(_ ids: [String], named: Bool, _ along: Axis = .down) throws -> Double {
            let surface = show(three { _ in }) {
                ToolStrip(ids, selected: Value(""), showsNames: Value(named), along)
            }
            let strip = try strip(in: surface)
            let box = try namesItem(strip).box.offsetBy(dx: strip.frame.minX, dy: strip.frame.minY)
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let scale = Painter.pictureScale
            let rows = Int((box.minY + 4) * scale)..<Int((box.maxY - 4) * scale)
            let columns = Int((box.minX + 3) * scale)..<Int((box.maxX - 3) * scale)
            let ground = picture.pixel(columns.lowerBound, rows.lowerBound)
            let first = columns.first { x in rows.contains { picture.pixel(x, $0) != ground } }
            return Double(try #require(first)) / scale - box.minX
        }
        let theme = look.theme
        let (pad, icon) = (theme[.space6], theme[.sizeIcon] + theme[.space3])
        // A letter begins a little after its place.
        #expect((pad + icon..<pad + icon + 3).contains(try start(Self.ids, named: true)))
        #expect((pad..<pad + 3).contains(try start(["tool.slip"], named: true)))
        #expect((pad..<pad + 3).contains(try start(Self.ids, named: true, .across)))
        #expect(try start(Self.ids, named: false) < pad + icon)
    }

    // CONTROLS, "Rule": "A one-line divider, `line.thin` in `color.line`, across or down." The line between the
    // tools and "hide names", which is no tool, is that divider, whichever way the strip runs.
    @Test func theDividerOfAStripIsOneThinLineAcrossAndDown() throws {
        let edge = [look.theme[.line].red, look.theme[.line].green, look.theme[.line].blue].map {
            UInt8(($0 * 255).rounded())
        }
        let scale = Painter.pictureScale
        for along in [Axis.down, .across] {
            let surface = show(three { _ in }) {
                ToolStrip(Self.ids, selected: Value("tool.select"), showsNames: Value(true), along)
            }
            let strip = try strip(in: surface)
            let box = try namesItem(strip).box
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            // Across the line, through the middle of the item: the pixels in the line's colour.
            let middle = CGPoint(x: strip.frame.minX + box.midX, y: strip.frame.minY + box.midY)
            let start = along == .down ? strip.frame.minY + box.minY : strip.frame.minX + box.minX
            let lit = (Int((start - 4) * scale)..<Int((start + 4) * scale)).filter { step in
                let pixel =
                    along == .down
                    ? picture.pixel(Int(middle.x * scale), step) : picture.pixel(step, Int(middle.y * scale))
                return Array(pixel.prefix(3)) == edge
            }
            #expect(Double(lit.count) == look.theme[.lineThin] * scale, "\(along): \(lit.count) pixels")
        }
    }
}
