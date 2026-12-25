import AppKit
import Testing

@testable import Mullion

// CONTROLS, "True of every control" and "Button"; SPEC 13 (keyboard, focus, pointer). The numbers come from the
// bundled tokens: `size.control` 22, `size.main` 28, `size.target` 24, `line.focus` 2, `space.6` 12.

@MainActor @Suite struct Controls {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// Shows the parts in a padded column on a surface and lays it out.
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

    private func focusedName(_ surface: Surface) -> String? { surface.focused?.items.first?.name }

    private func pixel(_ surface: Surface, _ x: Double, _ y: Double) throws -> [UInt8] {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return picture.pixel(Int(x * 2), Int(y * 2))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    /// The box a control draws, on the surface.
    private func box(_ control: ControlNode) -> CGRect {
        control.ringBox.offsetBy(dx: control.frame.minX, dy: control.frame.minY)
    }

    private func click(_ surface: Surface, _ control: ControlNode) {
        let middle = CGPoint(x: control.frame.midX, y: control.frame.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
    }

    // "Tab and shift-tab always move on and back", "in reading order". "Off ... is skipped by tab."
    @Test func tabMovesTheFocusInReadingOrderAndSkipsWhatIsOff() {
        let (surface, _) = show {
            Button("one") {}
            Row {
                Button("two") {}
                Button("three") {}
            }
            Text("words")
            Button("four", when: Value(false)) {}
        }
        #expect(surface.focused == nil)
        var seen: [String?] = []
        for _ in 0..<4 {
            surface.keyPressed(.tab)
            seen.append(focusedName(surface))
        }
        #expect(seen == ["one", "two", "three", "one"])
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(focusedName(surface) == "three")
    }

    // "Its focus ring is `line.focus` in `color.focus`, outside its edge."
    @Test func theFocusRingIsDrawnOutsideTheControlsEdge() throws {
        let (surface, controls) = show { Button("go") {} }
        let edge = box(try #require(controls.first))
        #expect(edge.height == 22)
        // The ring is 2 points wide and stands 2 points off the edge: at 3 points out it is under this pixel.
        #expect(try pixel(surface, edge.minX - 3, edge.midY) == bytes(.bg))
        surface.keyPressed(.tab)
        #expect(try pixel(surface, edge.minX - 3, edge.midY) == bytes(.focus))
        #expect(try pixel(surface, edge.maxX + 2.5, edge.midY) == bytes(.focus))
        #expect(try pixel(surface, edge.midX, edge.minY - 3) == bytes(.focus))
        #expect(try pixel(surface, edge.minX - 1, edge.midY) == bytes(.bg))
        #expect(try pixel(surface, edge.minX - 5, edge.midY) == bytes(.bg))
        // The focus is told to the screen reader on the control itself.
        #expect(controls.first?.items.first?.hasFocus == true)
    }

    // The ring is drawn by the layers too, and goes when the focus does.
    @Test func movingTheFocusDrawsOnlyTheLayersUnderTheTwoRings() {
        let (surface, _) = show {
            Button("one") {}
            Button("two") {}
        }
        surface.drawNow()
        let before = surface.counts.draws
        surface.keyPressed(.tab)
        surface.drawNow()
        #expect(surface.counts.draws == before + 1)
        #expect(surface.counts.layouts == 1)
    }

    // "It acts when the button is let go inside it. Moving out before letting go cancels."
    @Test func aButtonActsWhenItIsLetGoInsideIt() throws {
        var pressed = 0
        let (surface, controls) = show { Button("go") { pressed += 1 } }
        let button = try #require(controls.first)
        let (inside, outside) = (CGPoint(x: button.frame.midX, y: button.frame.midY), CGPoint(x: 390, y: 190))
        surface.pointerDown(at: inside)
        #expect(button.isPressed && pressed == 0)
        surface.pointerUp(at: inside)
        #expect(!button.isPressed && pressed == 1)
        surface.pointerDown(at: inside)
        surface.pointerDragged(to: outside)
        #expect(!button.isPressed)
        surface.pointerUp(at: outside)
        #expect(pressed == 1)
        // Out and back in again is still a press.
        surface.pointerDown(at: inside)
        surface.pointerDragged(to: outside)
        surface.pointerDragged(to: inside)
        #expect(button.isPressed)
        surface.pointerUp(at: inside)
        #expect(pressed == 2)
        // A click gives the control the focus, so the keyboard goes on from where the pointer was.
        #expect(surface.focused === button)
    }

    // "Space or return presses it. Its own key presses it from anywhere in the window."
    @Test func spaceReturnAndItsOwnKeyPressAButton() {
        var pressed: [String] = []
        let (surface, _) = show {
            Button("first") { pressed.append("first") }
            Button("save", key: .command("s")) { pressed.append("save") }
        }
        // With no focus, space is nobody's key.
        #expect(!surface.keyPressed(.space))
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.space))
        #expect(surface.keyPressed(.return))
        #expect(pressed == ["first", "first"])
        // Any other key goes on to the window (SPEC 7).
        #expect(!surface.keyPressed(Key("x")))
        #expect(surface.keyPressed(.command("s")))
        #expect(pressed == ["first", "first", "save"])
    }

    // "Off is drawn in `color.off`, takes no input, is skipped by tab, and is still read by the screen reader."
    @Test func aControlThatIsOffTakesNoInputAndIsStillSpoken() throws {
        var pressed = 0
        let on = Value(false)
        let (surface, controls) = show { Button("go", key: .command("g"), when: on) { pressed += 1 } }
        let button = try #require(controls.first)
        click(surface, button)
        surface.keyPressed(.tab)
        #expect(!surface.keyPressed(.command("g")))
        #expect(pressed == 0 && surface.focused == nil)
        let item = try #require(button.items.first)
        #expect(item.name == "go" && item.isOff && item.press == nil)
        let edge = box(button)
        #expect(try pixel(surface, edge.minX + 0.25, edge.midY) == bytes(.line))
        // It follows the value: on again, it works and is drawn as at rest.
        on.value = true
        click(surface, button)
        #expect(pressed == 1 && button.items.first?.isOff == false)
        #expect(try pixel(surface, edge.minX + 0.25, edge.midY) == bytes(.edge))
        // Turned off while it has the focus, it lets the focus go.
        #expect(surface.focused === button)
        on.value = false
        #expect(surface.focused == nil)
    }

    // "States: rest, pointer over, pressed, focus, off."
    @Test func aButtonShowsThePointerOverItAndThePress() throws {
        let (surface, controls) = show {
            Button("plain") {}
            Button("main", style: .main) {}
            Button("bare", style: .bare) {}
        }
        let (plain, main, bare) = (controls[0], controls[1], controls[2])
        let edge = box(plain)
        func outline() throws -> [UInt8] { try pixel(surface, edge.minX + 0.25, edge.midY) }
        func ground() throws -> [UInt8] { try pixel(surface, edge.minX + 3, edge.minY + 3) }
        #expect(try outline() == bytes(.edge))
        #expect(try ground() == bytes(.bg))
        surface.pointerMoved(to: CGPoint(x: plain.frame.midX, y: plain.frame.midY))
        #expect(plain.isOver)
        #expect(try outline() == bytes(.ink))
        #expect(try ground() != bytes(.bg))
        surface.pointerDown(at: CGPoint(x: plain.frame.midX, y: plain.frame.midY))
        #expect(try ground() == bytes(.track))
        surface.pointerUp(at: CGPoint(x: plain.frame.midX, y: plain.frame.midY))
        surface.pointerMoved(to: nil)
        #expect(!plain.isOver)
        #expect(try outline() == bytes(.edge))
        // The main button is filled and `size.main` tall; a bare one has no outline until the pointer is over it.
        let filled = box(main)
        #expect(filled.height == 28)
        #expect(try pixel(surface, filled.minX + 3, filled.minY + 3) == bytes(.solid))
        let open = box(bare)
        #expect(try pixel(surface, open.minX + 0.25, open.midY) == bytes(.bg))
    }

    // "Its click area is at least `size.target` on each side."
    @Test func theClickAreaIsAtLeastTheTarget() {
        let (_, controls) = show {
            Button("i") {}
            Button("i", style: .bare) {}
        }
        for control in controls {
            #expect(Double(control.frame.width) >= 24 && Double(control.frame.height) >= 24)
        }
    }

    // "Spoken: 'duplicate, button'. With a key: 'save as preset, button, command S'." The name is spoken as
    // written, whatever case the theme shows it in (SPEC 10).
    @Test func aButtonIsSpokenAsAButtonWithItsNameAndItsKey() throws {
        let (_, controls) = show {
            Button("Duplicate") {}
            Button("Save as preset", key: .command("s")) {}
        }
        let items = controls.compactMap { $0.items.first }
        #expect(items.map(\.name) == ["Duplicate", "Save as preset"])
        #expect(items.map(\.value) == ["", "command S"])
        for item in items {
            guard case .button = item.role else {
                Issue.record("\(item.name) is no button")
                continue
            }
            #expect(item.press != nil)
        }
    }

    // CONTROLS, "Main button": "While its action runs, the same button becomes "stop", in the same spot and at
    // the same size." "While it reads "stop", escape presses it only when it has focus." "Spoken: "export,
    // default button". While running: "stop, button"."
    @Test func aRunningMainButtonIsStopInTheSameSpot() throws {
        let running = Value(false)
        var calls: [String] = []
        let (surface, controls) = show {
            Button("Export", style: .main, key: .command("e"), running: running) {
                calls.append("stop")
                running.value = false
            } action: {
                calls.append("start")
                running.value = true
            }
            Button("other") {}
        }
        let (button, other) = (try #require(controls.first), try #require(controls.last))
        let (frame, edge) = (button.frame, box(button))
        #expect(button.items.first?.name == "Export" && button.items.first?.isDefault == true)
        #expect(other.items.first?.isDefault == false)
        #expect(try pixel(surface, edge.minX + 3, edge.minY + 3) == bytes(.solid))
        click(surface, button)
        surface.pointerMoved(to: nil)
        surface.layoutSubtreeIfNeeded()
        #expect(calls == ["start"])
        #expect(button.frame == frame && box(button) == edge)
        let item = try #require(button.items.first)
        #expect(item.name == "Stop" && item.value.isEmpty && !item.isDefault)
        // No longer filled: an outline in the ink, around the word.
        #expect(try pixel(surface, edge.minX + 3, edge.minY + 3) == bytes(.bg))
        #expect(try pixel(surface, edge.minX + 0.25, edge.midY) == bytes(.ink))
        // Its own key starts the action. It does not stop it.
        #expect(!surface.keyPressed(.command("e")))
        // Escape stops it only from the button itself, and its sign is drawn only while it does.
        surface.focus(other)
        #expect(!surface.keyPressed(.escape))
        #expect(calls == ["start"])
        #expect((button as? ButtonNode)?.shownKey == nil)
        surface.focus(button)
        #expect((button as? ButtonNode)?.shownKey == .escape)
        #expect(surface.keyPressed(.escape))
        #expect(calls == ["start", "stop"])
        surface.layoutSubtreeIfNeeded()
        #expect(button.items.first?.name == "Export" && button.frame == frame)
        #expect(surface.keyPressed(.command("e")))
        #expect(surface.keyPressed(.space))
        #expect(calls == ["start", "stop", "start", "stop"])
    }

    // "No state is shown by colour alone": a button that is held shows its name one thin line lower, as a key
    // that is pushed in.
    @Test func aButtonThatIsHeldShowsItsNameLower() throws {
        let (surface, controls) = show { Button("Go") {} }
        let button = try #require(controls.first)
        let inner = box(button).insetBy(dx: 3, dy: 3)
        func top() throws -> Int {
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let ground = picture.pixel(Int(inner.minX * 2), Int(inner.minY * 2))
            let columns = Int(inner.minX * 2)..<Int(inner.maxX * 2)
            let rows = Int(inner.minY * 2)..<Int(inner.maxY * 2)
            return try #require(rows.first { y in columns.contains { picture.pixel($0, y) != ground } })
        }
        let rest = try top()
        surface.pointerDown(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        #expect(try top() > rest)
        surface.pointerUp(at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        #expect(try top() == rest)
    }

    // A press is let go where it went down: a button that is cut by the edge of its scrolled area does not move away
    // from under the pointer meanwhile.
    @Test func aButtonThatIsCutByTheEdgeOfItsAreaIsPressedWhereItIs() throws {
        var pressed = 0
        let surface = Surface(look: look, size: CGSize(width: 200, height: 3 * look.theme[.sizeRow]))
        let root = Scroll {
            for name in ["one", "two", "three", "four", "five", "six"] {
                Button(name) { if name == "one" { pressed += 1 } }
            }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let area = try #require(root as? ScrollNode)
        let tall = look.theme[.sizeControl]
        #expect(area.scroll(by: CGSize(width: 0, height: -(tall - 4))))
        surface.layoutSubtreeIfNeeded()
        let point = CGPoint(x: 20, y: 2)
        #expect(surface.pointerDown(at: point))
        surface.layoutSubtreeIfNeeded()
        #expect(area.offset == tall - 4)
        surface.pointerUp(at: point)
        #expect(pressed == 1)
    }

    // A control that is scrolled out of view comes into view when the focus reaches it.
    @Test func theFocusBringsAControlIntoView() throws {
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        let root = Scroll { Column { for row in 1...20 { Button("row \(row)") {} } } }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        for _ in 1...20 { surface.keyPressed(.tab) }
        surface.layoutSubtreeIfNeeded()
        let last = try #require(surface.focused)
        #expect(last.items.first?.name == "row 20")
        #expect(surface.bounds.contains(last.frame))
    }
}
