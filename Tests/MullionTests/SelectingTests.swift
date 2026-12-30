import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Toggle button", "Link", "Tick box", "Choice" and "Switch", and "Mixed" of every control. The
// numbers come from the bundled tokens: `size.tick` 12, `size.control` 22, `size.target` 24.

@MainActor @Suite struct Selecting {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(@Parts _ parts: () -> [any Part]) -> (surface: Surface, controls: [ControlNode]) {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func controls(_ node: Node) -> [ControlNode] {
            ((node as? ControlNode).map { [$0] } ?? []) + node.children.flatMap(controls)
        }
        return (surface, controls(root))
    }

    private func pixel(_ surface: Surface, _ point: CGPoint) throws -> [UInt8] {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return picture.pixel(Int(point.x * 2), Int(point.y * 2))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func box(_ control: ControlNode) -> CGRect {
        control.ringBox.offsetBy(dx: control.frame.minX, dy: control.frame.minY)
    }

    private func click(_ surface: Surface, _ point: CGPoint) {
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
    }

    private func middle(_ control: ControlNode) -> CGPoint { CGPoint(x: control.frame.midX, y: control.frame.midY) }

    /// True when something is drawn in that area of the surface.
    private func isInked(_ surface: Surface, _ area: CGRect) throws -> Bool {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let ground = bytes(.bg)
        let (columns, rows) = (Int(area.minX * 2)..<Int(area.maxX * 2), Int(area.minY * 2)..<Int(area.maxY * 2))
        return rows.contains { y in columns.contains { x in picture.pixel(x, y) != ground } }
    }

    // "States: off, on (a tick before the name, and the accent colour)." "Space or return flips it."
    // "Spoken: 'snap, toggle button, on'." A toggle stays where it is.
    @Test func aToggleButtonFlipsItsValueAndStaysWhereItIs() throws {
        let snap = Value(false)
        let (surface, controls) = show { ToggleButton("Snap", on: snap) }
        let button = try #require(controls.first)
        let before = button.frame
        #expect(try pixel(surface, CGPoint(x: box(button).minX + 0.25, y: box(button).midY)) == bytes(.edge))
        click(surface, middle(button))
        #expect(snap.value)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(!snap.value)
        surface.keyPressed(.return)
        #expect(snap.value)
        surface.layoutSubtreeIfNeeded()
        #expect(button.frame == before)
        #expect(try pixel(surface, CGPoint(x: box(button).minX + 0.25, y: box(button).midY)) == bytes(.accent))
        let item = try #require(button.items.first)
        guard case .toggleButton(on: true) = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Snap")
        // It follows the value when something else changes it.
        snap.value = false
        guard case .toggleButton(on: false) = try #require(button.items.first).role else {
            Issue.record("the item did not follow the value")
            return
        }
    }

    // "As an icon alone: on, the box is filled with `color.solid`, as the active tool of a strip is. The name is spoken and
    // stands in the tooltip."
    @Test func aToggleButtonOfAnIconAloneIsFilledWhileItIsOn() throws {
        let loops = Value(false)
        let (surface, controls) = show {
            ToggleButton(icon: .loop, name: "Loop", on: loops)
            ToggleButton(icon: .loop, name: "Loop", on: loops, when: Value(false))
            Button(icon: .loop, name: "Loop") {}
        }
        let (button, off) = (controls[0], controls[1])
        #expect(button.frame.size == controls[2].frame.size)
        // Between the outline and the picture.
        func ground(_ control: ControlNode) throws -> [UInt8] {
            try pixel(surface, CGPoint(x: box(control).minX + 2, y: box(control).midY))
        }
        #expect(try ground(button) == bytes(.bg) && ground(off) == bytes(.bg))
        click(surface, middle(button))
        #expect(try loops.value && ground(button) == bytes(.solid) && ground(off) == bytes(.track))
        click(surface, middle(off))
        #expect(loops.value)
        let item = try #require(button.items.first)
        guard case .toggleButton(on: true) = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Loop" && button.told(at: .zero) == Told(name: "Loop", key: nil, line: ""))
        surface.focus(button)
        surface.keyPressed(.space)
        #expect(try !loops.value && ground(button) == bytes(.bg))
    }

    // Finding 117 (b): "mute" and "solo" of each row of a mixer have no room for a tick. "On, it is filled, as one with an icon
    // is, in place of the tick. Its key stands in its tooltip."
    @Test func aSmallToggleButtonIsAsNarrowAsItsWordAndFilledWhileItIsOn() throws {
        let muted = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 260))
        surface.commands = CommandBook {
            [Command("track.solo", name: "Solo", key: Key("s"), on: muted) { muted.value.toggle() }]
        }
        let root = Column {
            ToggleButton("Mute", on: muted).small()
            ToggleButton("Mute", on: muted)
            ToggleButton("Mute", on: muted, when: Value(false)).small()
            ToggleButton(command: "track.solo").small()
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let controls = root.children.compactMap { $0 as? ToggleButtonNode }
        let (button, usual, off, solo) = (controls[0], controls[1], controls[2], controls[3])
        #expect(button.frame.width < usual.frame.width - look.theme[.sizeIcon])
        #expect(button.frame.width >= look.theme[.sizeTarget] && button.frame.height >= look.theme[.sizeTarget])
        func ground(_ control: ControlNode) throws -> [UInt8] {
            try pixel(surface, CGPoint(x: box(control).minX + 2, y: box(control).midY))
        }
        let before = button.frame
        #expect(try ground(button) == bytes(.bg) && ground(off) == bytes(.bg))
        click(surface, middle(button))
        #expect(try muted.value && ground(button) == bytes(.solid) && ground(off) == bytes(.track))
        surface.layoutSubtreeIfNeeded()
        #expect(button.frame == before)
        surface.focus(button)
        surface.keyPressed(.space)
        surface.pointerMoved(to: nil)
        #expect(try !muted.value && ground(button) == bytes(.bg))
        guard case .toggleButton(on: false) = try #require(button.items.first).role else {
            Issue.record("spoken as \(button.items)")
            return
        }
        // The word is all there is to read, and the key of a command is read in the tooltip.
        #expect(button.told(at: .zero) == nil && solo.told(at: .zero) == Told(name: "Solo", key: Key("s"), line: ""))
    }

    // Finding 117 (c): "words that are pressed, follow a value and can be bold or muted without a line under them."
    @Test func aTextIsPressedAndSaysWhatItReads() throws {
        let loud = Value("too loud at 02:41")
        let can = Value(true)
        var ran = 0
        let (surface, controls) = show {
            Text(loud, rank: .problem, bold: true).onPress(when: can) { ran += 1 }.width(.fixed(.space9))
            Text(loud, rank: .problem, bold: true).onPress(when: can) { ran += 1 }.width(.fill)
            Text(loud, rank: .problem, bold: true)
        }
        let (short, long) = (controls[0], controls[1])
        let text = try #require(long.children.first as? TextNode)
        let plain = try #require(long.parent?.children.last as? TextNode)
        // It looks as the text does, with the words in the middle of a target, and nothing round or under it.
        #expect(long.frame.height >= look.theme[.sizeTarget] && text.frame.minX == plain.frame.minX)
        #expect(abs(text.frame.midY - long.frame.midY) <= 1 && text.rows == plain.rows)
        let under = CGPoint(x: text.frame.minX + 40, y: text.frame.maxY - 0.25)
        #expect(try pixel(surface, under) == bytes(.bg))
        surface.pointerMoved(to: middle(long))
        #expect(try pixel(surface, under) == bytes(.ink))
        #expect(try pixel(surface, CGPoint(x: long.frame.maxX - 2, y: under.y)) == bytes(.bg), "only under the words")
        // By pointer, by key and by a press of a screen reader, to which it is a button of these words.
        click(surface, middle(long))
        surface.focus(long)
        #expect(surface.keyPressed(.space) && surface.keyPressed(.return) && ran == 3)
        let item = try #require(long.items.first)
        guard case .button = item.role else { return #expect(Bool(false), "\(item.role)") }
        item.press?()
        #expect(item.name == "too loud at 02:41" && ran == 4 && text.items.isEmpty)
        // Cut, it is whole in its tooltip.
        #expect(short.told(at: .zero)?.line == "too loud at 02:41" && long.told(at: .zero) == nil)
        loud.value = "too loud at 03:12"
        #expect(long.items.first?.name == "too loud at 03:12")
        // Off, it does nothing.
        can.value = false
        click(surface, middle(long))
        #expect(ran == 4 && surface.focused == nil && long.items.first?.isOff == true)
        can.value = true
        // Empty, there is nothing to press or to stop at.
        surface.focus(long)
        loud.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused == nil && !long.takesFocus && long.items.isEmpty)
        click(surface, middle(long))
        #expect(ran == 4)
    }

    @Test func aToggleButtonOfAnIconAloneTakesTheNameAndTheKeyOfItsCommand() throws {
        let loops = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 260))
        surface.commands = CommandBook {
            [
                Command("play.loop", name: "Loop the clip", key: Key("l"), hint: "Plays it again.", on: loops) {
                    loops.value.toggle()
                }
            ]
        }
        let root = Column { ToggleButton(icon: .loop, command: "play.loop") }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let button = try #require(root.children.first as? ToggleButtonNode)
        #expect(button.told(at: .zero) == Told(name: "Loop the clip", key: Key("l"), line: "Plays it again."))
        #expect(button.frame.width == button.frame.height)
        button.act()
        #expect(loops.value)
    }

    @Test func theNameOfAMenuButtonFollowsAValue() throws {
        let preset = Value("small")
        let (surface, controls) = show {
            Button(preset.map { "Preset: \($0)" }, menu: Menu(["preset.small", "preset.large"]))
        }
        let button = try #require(controls.first)
        let wide = button.frame.width
        preset.value = "very large"
        surface.layoutSubtreeIfNeeded()
        let item = try #require(button.items.first)
        guard case .menuButton(open: false) = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Preset: very large" && button.frame.width > wide)
    }

    // "Look: underlined text … Keys: return follows it. Spoken: 'free space, link'."
    @Test func aLinkIsFollowedByReturnAndByAClick() throws {
        var followed = 0
        let (surface, controls) = show { Link("Free space") { followed += 1 } }
        let link = try #require(controls.first)
        click(surface, middle(link))
        #expect(surface.keyPressed(.return))
        #expect(!surface.keyPressed(.space))
        #expect(followed == 2)
        let item = try #require(link.items.first)
        guard case .link = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Free space")
    }

    // "States: off, on (a tick on `color.solid`), some (a dash)." "Keys: space flips it." "The name is part of
    // the click area." "Spoken: 'source region, tick box, ticked'. For some: 'mixed'."
    @Test func aTickBoxFlipsBySpaceAndByAClickOnItsName() throws {
        let on = Value(false)
        let (surface, controls) = show { TickBox("Source region", on: on) }
        let tick = try #require(controls.first)
        let square = box(tick)
        #expect(square.size == CGSize(width: 12, height: 12))
        #expect(try pixel(surface, CGPoint(x: square.minX + 2, y: square.minY + 2)) == bytes(.bg))
        // On the name, well to the right of the box.
        click(surface, CGPoint(x: tick.frame.maxX - 4, y: tick.frame.midY))
        #expect(on.value)
        #expect(try pixel(surface, CGPoint(x: square.minX + 2, y: square.minY + 2)) == bytes(.solid))
        #expect(surface.keyPressed(.space))
        #expect(!on.value)
        // Return is not its key: it goes on to the window.
        #expect(!surface.keyPressed(.return))
        guard case .tick(on: false) = try #require(tick.items.first).role else {
            Issue.record("a tick box that is not ticked is spoken as \(String(describing: tick.items.first?.role))")
            return
        }
    }

    // "Mixed. ... a tick box shows its dash, is spoken as 'mixed', and the first change sets the value for all."
    @Test func aMixedTickBoxShowsADashAndTheFirstChangeSetsIt() throws {
        let on = Value(false)
        let mixed = Value(true)
        let (surface, controls) = show { TickBox("Bold", on: on, mixed: mixed) }
        let tick = try #require(controls.first)
        guard case .tick(on: nil) = try #require(tick.items.first).role else {
            Issue.record("a mixed tick box is spoken as \(String(describing: tick.items.first?.role))")
            return
        }
        let square = box(tick)
        // The dash lies across the middle of a filled box; a tick does not cross its left end.
        #expect(try pixel(surface, CGPoint(x: square.minX + 2, y: square.minY + 2)) == bytes(.solid))
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        // From mixed, the first change turns it on for all.
        #expect(on.value)
    }

    // "A track with a square knob at the start (off) or the end (on), and the word 'off' or 'on' after the
    // name." "Keys: space flips it." "Spoken: 'word wrap, switch, on'."
    @Test func aSwitchFlipsAndSaysItsStateInAWord() throws {
        let on = Value(false)
        let (surface, controls) = show { Switch("Word wrap", on: on) }
        let node = try #require(controls.first)
        let track = box(node)
        let (start, end) = (CGPoint(x: track.minX + 5, y: track.midY), CGPoint(x: track.maxX - 5, y: track.midY))
        #expect(try pixel(surface, start) == bytes(.muted))
        #expect(try pixel(surface, end) == bytes(.bg))
        #expect((node as? SwitchNode)?.word == "off")
        click(surface, middle(node))
        #expect(on.value)
        #expect(try pixel(surface, end) == bytes(.solid))
        #expect(try pixel(surface, start) == bytes(.bg))
        #expect((node as? SwitchNode)?.word == "on")
        #expect(surface.keyPressed(.space))
        #expect(!on.value)
        #expect(!surface.keyPressed(.return))
        on.value = true
        guard case .toggle(on: true) = try #require(node.items.first).role else {
            Issue.record("spoken as \(String(describing: node.items.first?.role))")
            return
        }
        #expect(node.items.first?.name == "Word wrap")
    }

    // "Keys: arrow keys move the selection. Tab enters and leaves the whole group as one stop."
    // "Spoken: 'export preset, group', then 'faster export, 1 of 3, selected'."
    @Test(arguments: [Choice.Shape.row, .list]) func aChoiceMovesByArrowsAndIsOneStop(shape: Choice.Shape) throws {
        let selected = Value(0)
        let (surface, controls) = show {
            Choice(
                "Export preset", options: ["Faster export", "Smaller file", "My own"], selected: selected, shape: shape)
            Button("next") {}
        }
        let choice = try #require(controls.first)
        surface.keyPressed(.tab)
        #expect(surface.focused === choice)
        let forward: Key = shape == .row ? .right : .down
        #expect(surface.keyPressed(forward))
        #expect(selected.value == 1)
        surface.keyPressed(.down)
        surface.keyPressed(.right)
        #expect(selected.value == 2)
        surface.keyPressed(.left)
        surface.keyPressed(.up)
        surface.keyPressed(.up)
        #expect(selected.value == 0)
        surface.keyPressed(.tab)
        #expect(surface.focused === controls[1])
        let items = choice.items
        #expect(items.map(\.name) == ["Faster export", "Smaller file", "My own"])
        var on: [Bool] = []
        for item in items {
            guard case .option(let isOn, let group) = item.role else {
                Issue.record("spoken as \(item.role)")
                return
            }
            #expect(group == "Export preset")
            on.append(isOn)
        }
        #expect(on == [true, false, false])
        // A click on an option selects it; the options do not overlap and each is a target.
        let third = try #require(items.last).box.offsetBy(dx: choice.frame.minX, dy: choice.frame.minY)
        #expect(Double(third.width) >= 24 && Double(third.height) >= 24)
        click(surface, CGPoint(x: third.midX, y: third.midY))
        #expect(selected.value == 2)
        let (last, first) = (try #require(items.last?.press), try #require(items.first?.press))
        last()
        first()
        #expect(selected.value == 0)
    }

    // "In a row, the selected one is filled and bold."
    @Test func theSelectedOptionOfARowIsFilled() throws {
        let selected = Value(1)
        let (surface, controls) = show { Choice("When", options: ["Appear", "Hold", "Leave"], selected: selected) }
        let choice = try #require(controls.first)
        let boxes = choice.items.map { $0.box.offsetBy(dx: choice.frame.minX, dy: choice.frame.minY) }
        func ground(_ index: Int) throws -> [UInt8] {
            try pixel(surface, CGPoint(x: boxes[index].minX + 3, y: boxes[index].midY - 7))
        }
        #expect(try ground(1) == bytes(.solid))
        #expect(try ground(0) == bytes(.bg))
        selected.value = 2
        #expect(try ground(2) == bytes(.solid))
        #expect(try ground(1) == bytes(.bg))
    }

    // "Mixed": no option is taken, the word says so, and the first choice sets it.
    // "The first change sets the value for all of them": the app hears it also when the value holds what was
    // chosen already, because not every thing had it.
    @Test func fromMixedTheFirstChangeIsToldAlsoWhenTheValueHoldsItAlready() throws {
        let (on, grid, shape, mixed) = (Value(true), Value(true), Value(0), Value(true))
        var told = [0, 0, 0]
        let watches = [on.watch { told[0] += 1 }, grid.watch { told[1] += 1 }, shape.watch { told[2] += 1 }]
        let (surface, _) = show {
            TickBox("Bold", on: on, mixed: mixed)
            Switch("Snap", on: grid, mixed: mixed)
            Choice("Shape", options: ["Round", "Square"], selected: shape, mixed: mixed)
        }
        for key in [Key.space, .space, .left] {
            surface.keyPressed(.tab)
            surface.keyPressed(key)
        }
        #expect(on.value && grid.value && shape.value == 0)
        #expect(told == [1, 1, 1])
        // Not mixed, the value it holds already is no change (SPEC 6).
        mixed.value = false
        surface.keyPressed(.left)
        #expect(told == [1, 1, 1])
        #expect(watches.count == 3)
    }

    // "Mixed": "It then shows the word 'mixed' in `color.muted`": after a row, under a list. Its room is kept
    // while the choice can be mixed, so nothing moves when it is.
    @Test func aMixedChoiceShowsTheWord() throws {
        let mixed = Value(true)
        let (surface, controls) = show {
            Choice("Align", options: ["Start", "End"], selected: Value(0), mixed: mixed)
            Choice("Shape", options: ["Round", "Square"], selected: Value(0), shape: .list, mixed: mixed)
        }
        let (row, list) = (try #require(controls.first), try #require(controls.last))
        let options = try #require(row.items.last).box
        let after = CGRect(
            x: row.frame.minX + options.maxX + 2, y: row.frame.minY, width: row.frame.width - options.maxX - 2,
            height: row.frame.height)
        let last = try #require(list.items.last).box
        let under = CGRect(
            x: list.frame.minX, y: list.frame.minY + last.maxY, width: list.frame.width,
            height: list.frame.height - last.maxY)
        #expect(after.width > 0 && under.height > 0)
        #expect(try isInked(surface, after) && isInked(surface, under))
        let frames = [row.frame, list.frame]
        mixed.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(try !isInked(surface, after) && !isInked(surface, under))
        #expect([row.frame, list.frame] == frames)
    }

    // CONTROLS, "Main button": "Elsewhere in the window escape already cancels a drag." A knob that is dragged
    // goes back where it was, and letting go after that changes nothing and tells nothing.
    @Test func escapeCallsOffTheDragOfASwitchsKnob() throws {
        let on = Value(false)
        var told = 0
        let watch = on.watch { told += 1 }
        let (surface, controls) = show { Switch("Word wrap", on: on) }
        let track = box(try #require(controls.first))
        let (start, end) = (CGPoint(x: track.minX + 5, y: track.midY), CGPoint(x: track.maxX - 5, y: track.midY))
        surface.pointerDown(at: start)
        surface.pointerDragged(to: end)
        #expect(surface.keyPressed(.escape))
        #expect(try pixel(surface, end) == bytes(.track))
        surface.pointerUp(at: end)
        #expect(!on.value && told == 0)
        // The next press is a press like any other.
        surface.pointerDown(at: start)
        surface.pointerUp(at: start)
        #expect(on.value && told == 1)
        _ = watch
    }

    // "Pointer: click or drag the knob." The knob follows the pointer, and the side it is let go on is taken.
    @Test func aSwitchsKnobFollowsADragAndTheSideItIsLetGoOnIsTaken() throws {
        let on = Value(false)
        var told = 0
        let watch = on.watch { told += 1 }
        let (surface, controls) = show { Switch("Word wrap", on: on) }
        let track = box(try #require(controls.first))
        let (start, end) = (CGPoint(x: track.minX + 5, y: track.midY), CGPoint(x: track.maxX - 5, y: track.midY))
        surface.pointerDown(at: start)
        surface.pointerDragged(to: end)
        // The knob is under the pointer, in the colour of the side it is on. The value waits for the hand.
        #expect(try pixel(surface, end) == bytes(.solid))
        #expect(try pixel(surface, start) == bytes(.track))
        #expect(!on.value)
        surface.pointerUp(at: end)
        #expect(on.value && told == 1)
        // Dragged away and back before it is let go: nothing changed, and nothing is told.
        surface.pointerDown(at: end)
        surface.pointerDragged(to: start)
        surface.pointerDragged(to: end)
        surface.pointerUp(at: end)
        #expect(on.value && told == 1)
        // The drag goes on outside the switch, and the knob stays at the end of its track.
        let far = CGPoint(x: track.minX - 60, y: track.midY + 40)
        surface.pointerDown(at: end)
        surface.pointerDragged(to: far)
        #expect(try pixel(surface, start) == bytes(.muted))
        surface.pointerUp(at: far)
        #expect(!on.value && told == 2)
        withExtendedLifetime(watch) {}
    }

    @Test func aMixedChoiceHasNoOptionTaken() throws {
        let selected = Value(0)
        let (surface, controls) = show {
            Choice("Align", options: ["Start", "End"], selected: selected, mixed: Value(true))
        }
        let choice = try #require(controls.first)
        for item in choice.items {
            guard case .option(let isOn, let group) = item.role else {
                Issue.record("spoken as \(item.role)")
                return
            }
            #expect(!isOn && group == "Align, mixed")
        }
        surface.keyPressed(.tab)
        surface.keyPressed(.right)
        // From mixed, the first arrow takes the first option: there was none to move from.
        #expect(selected.value == 0)
    }

    // "Its click area is at least `size.target` on each side."
    @Test func everyClickAreaIsAtLeastTheTarget() {
        let (_, controls) = show {
            ToggleButton("a", on: Value(false))
            Link("b") {}
            TickBox("c", on: Value(false))
            Switch("d", on: Value(false))
            Choice("e", options: ["f", "g"], selected: Value(0))
        }
        #expect(controls.count == 5)
        for control in controls {
            #expect(Double(control.frame.width) >= 24 && Double(control.frame.height) >= 24)
        }
    }

    // Turned off, each is drawn in `color.off` and takes no input.
    @Test func turnedOffTheyTakeNoInput() throws {
        let (on, selected, off) = (Value(false), Value(0), Value(false))
        let (surface, controls) = show {
            ToggleButton("a", on: on, when: off)
            TickBox("c", on: on, when: off)
            Switch("d", on: on, when: off)
            Choice("e", options: ["f", "g"], selected: selected, when: off)
        }
        for control in controls {
            click(surface, CGPoint(x: control.frame.maxX - 3, y: control.frame.midY))
            #expect(control.items.allSatisfy { $0.isOff && $0.press == nil })
        }
        #expect(!on.value && selected.value == 0)
        surface.keyPressed(.tab)
        #expect(surface.focused == nil)
    }
}
