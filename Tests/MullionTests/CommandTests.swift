import AppKit
import Testing
import os

@testable import Mullion

// SPEC 7: "A command is an action with a name. It is written once and Mullion uses it everywhere." Its fields:
// id, `name`, `keys` (none, one or two), `hint`, `when` ("Off greys out every control that uses it"), `on`
// ("Its controls show a tick"), `group`, the block. "Which command gets a key press. The first that has the
// key, in this order: 1. The part with focus (a text field takes letters and its own editing keys). … 3. The
// window. 4. The app." "The command list can change while the app runs."

@MainActor @Suite struct Commands {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(_ commands: @escaping @MainActor () -> [Command], @Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = CommandBook(commands)
        surface.adopt(Column(parts).padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    // An icon says what a well known button does. Its name and its key are in its tooltip, and a screen reader says them.
    @Test func aButtonOfAnIconAloneHasItsNameInItsTooltipAndForAScreenReader() throws {
        let runs = Value(0)
        let commands = { @MainActor @Sendable in
            [Command("play.next", name: "Next Frame", key: .right) { runs.value += 1 }]
        }
        let surface = show(commands) {
            Button(icon: .stepBack, name: "Previous frame", key: .left) { runs.value -= 1 }
            Button(icon: .stepForward, command: "play.next")
        }
        let (back, next) = (nodes(ButtonNode.self, in: surface)[0], nodes(ButtonNode.self, in: surface)[1])
        #expect(back.items.map(\.name) == ["Previous frame"] && next.items.map(\.name) == ["Next Frame"])
        #expect(back.items.first?.value == Key.left.spoken && next.items.first?.value == Key.right.spoken)
        #expect(back.told(at: nil) == Told(name: "Previous frame", key: .left, line: ""))
        #expect(next.told(at: nil) == Told(name: "Next Frame", key: .right, line: ""))
        // As wide as it is tall, and never under the smallest size to hit.
        let tall = max(look.theme[.sizeControl], look.theme[.sizeTarget])
        #expect(back.frame.size == CGSize(width: tall, height: tall) && next.frame.size == back.frame.size)
        #expect(surface.keyPressed(.left) && runs.value == -1)
        next.act()
        #expect(runs.value == 0)
    }

    // Finding 99: "a command is told that its key went down, not that it came up."
    @Test func aCommandLastsWhileItsKeyIsDown() throws {
        var told: [String] = []
        let b = Key("b", .option)
        let commands: @MainActor () -> [Command] = {
            [
                Command("view.before", name: "Before", key: b) { told.append("ran") }.whileHeld {
                    told.append("\($0)")
                },
                Command("view.other", name: "Other", key: Key("o")) { told.append("other") }
                    .whileHeld { told.append("other \($0)") },
            ]
        }
        let surface = show(commands) { Button(command: "view.before") }
        func up(_ letter: String, _ flags: NSEvent.ModifierFlags, _ type: NSEvent.EventType = .keyUp) throws {
            let event = try #require(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                    characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 11))
            surface.heldKey?.hear(event)
        }
        // Down once, however often it repeats, and up as that key comes up and no other.
        #expect(surface.keyPressed(b) && surface.keyPressed(b) && surface.keyPressed(b) && told == ["true"])
        try up("x", .option)
        #expect(told == ["true"] && surface.heldKey != nil)
        try up("b", .option)
        #expect(told == ["true", "false"] && surface.heldKey == nil)
        // The key held with it comes up first.
        told = []
        #expect(surface.keyPressed(b))
        try up("", [.option, .shift], .flagsChanged)
        #expect(told == ["true"])
        try up("", [], .flagsChanged)
        try up("b", [])
        #expect(told == ["true", "false"])
        // Another such key ends the first, so each true has its false.
        told = []
        #expect(surface.keyPressed(b) && surface.keyPressed(Key("o")))
        #expect(told == ["true", "false", "other true"])
        surface.heldKey?.end()
        // What has no key that comes up runs the action.
        told = []
        #expect(surface.commands?.run("view.before", on: surface) == true && told == ["ran"] && surface.heldKey == nil)
        try #require(nodes(ButtonNode.self, in: surface).first).act()
        #expect(told == ["ran", "ran"])
    }

    // CONTROLS, "Button", "Held": it acts from the button going down until it comes up, by pointer and by key, and true is
    // always followed by false.
    @Test(arguments: [false, true]) func aButtonActsForAsLongAsItIsHeld(ofCommand: Bool) throws {
        var told: [String] = []
        let (on, there) = (Value(true), Value(true))
        let commands: @MainActor () -> [Command] = {
            [
                Command("view.before", name: "Before", when: on) { told.append("ran") }
                    .whileHeld { told.append("\($0)") }
            ]
        }
        let surface = show(commands) {
            Switcher(there) { there in
                if there {
                    if ofCommand {
                        Button(command: "view.before").whileHeld()
                    } else {
                        Button("Before", key: Key("p"), when: on) { told.append("ran") }.whileHeld {
                            told.append("\($0)")
                        }
                    }
                }
            }
        }
        surface.layoutSubtreeIfNeeded()
        let button = try #require(nodes(ButtonNode.self, in: surface).first)
        let middle = button.onSurface(CGRect(origin: .zero, size: button.frame.size))
        let (inside, outside) = (CGPoint(x: middle.midX, y: middle.midY), CGPoint(x: middle.maxX + 60, y: middle.midY))
        func heard(_ work: () throws -> Void) rethrows -> [String] {
            told = []
            try work()
            return told
        }
        #expect(heard { surface.pointerDown(at: inside) } == ["true"])
        #expect(heard { surface.pointerUp(at: inside) } == ["false"], "the action does not run as well")
        // Out of it and back, as the button is drawn.
        #expect(heard { surface.pointerDown(at: inside) } == ["true"])
        #expect(heard { surface.pointerDragged(to: outside) } == ["false"])
        #expect(heard { surface.pointerDragged(to: inside) } == ["true"])
        #expect(heard { surface.pointerDragged(to: outside) } == ["false"])
        #expect(heard { surface.pointerUp(at: outside) } == [])
        // Escape calls it off, for the rest of that press.
        #expect(heard { surface.pointerDown(at: inside) } == ["true"])
        #expect(heard { surface.keyPressed(.escape) } == ["false"])
        #expect(
            heard {
                surface.pointerDragged(to: outside)
                surface.pointerDragged(to: inside)
                surface.pointerUp(at: inside)
            } == [])
        // By key, which repeats while it is down.
        surface.focus(button)
        #expect(
            heard {
                surface.keyPressed(.space)
                surface.keyPressed(.space)
            } == ["true"])
        #expect(heard { surface.heldKey?.end() } == ["false"] && surface.heldKey == nil)
        if !ofCommand {
            surface.focus(nil)
            #expect(heard { surface.keyPressed(Key("p")) } == ["true"])
            #expect(heard { surface.heldKey?.end() } == ["false"])
        }
        // A screen reader's press has no end.
        #expect(heard { button.items.first?.press?() } == ["ran"])
        // It goes off, and is gone, while it is held.
        #expect(heard { surface.pointerDown(at: inside) } == ["true"])
        #expect(heard { on.value = false } == ["false"])
        #expect(heard { surface.pointerUp(at: inside) } == [])
        #expect(heard { surface.pointerDown(at: inside) } == [])
        surface.pointerUp(at: inside)
        on.value = true
        #expect(heard { surface.pointerDown(at: inside) } == ["true"])
        #expect(
            heard {
                there.value = false
                surface.layoutSubtreeIfNeeded()
            } == ["false"])
        surface.pointerUp(at: inside)
        #expect(told == ["false"])
    }

    // The button of a command that is held by its key runs the action, unless it says that it is held too.
    @Test func aCommandsButtonIsPressedUnlessItIsHeld() throws {
        var told: [String] = []
        let commands: @MainActor () -> [Command] = {
            [Command("view.before", name: "Before") { told.append("ran") }.whileHeld { told.append("\($0)") }]
        }
        let surface = show(commands) { Button(command: "view.before") }
        surface.layoutSubtreeIfNeeded()
        let button = try #require(nodes(ButtonNode.self, in: surface).first)
        let box = button.onSurface(CGRect(origin: .zero, size: button.frame.size))
        surface.pointerDown(at: CGPoint(x: box.midX, y: box.midY))
        #expect(told == [])
        surface.pointerUp(at: CGPoint(x: box.midX, y: box.midY))
        #expect(told == ["ran"])
    }

    // "Called too when the window loses the keyboard while the key is down."
    @Test func aHeldKeyEndsAsItsWindowLosesTheKeyboard() {
        var ends = 0
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let held = HeldKey(Key("b"), of: "view.before", in: window) { ends += 1 }
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: nil)
        #expect(ends == 0)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        held.end()
        #expect(ends == 1)
    }

    // A command's button with a shorter word still has the command's key, name and hint.
    @Test func aCommandsButtonCanShowAShorterWord() throws {
        let commands = { @MainActor @Sendable in [Command("view.fit", name: "Zoom to Fit", key: .command("0")) {}] }
        let surface = show(commands) {
            Button(command: "view.fit")
            Button(command: "view.fit", label: "fit")
        }
        let (long, short) = (nodes(ButtonNode.self, in: surface)[0], nodes(ButtonNode.self, in: surface)[1])
        #expect(short.items.map(\.name) == long.items.map(\.name) && short.shownKey == .command("0"))
        let saved = long.width("zoom to fit", look.theme) - long.width("fit", look.theme)
        #expect(abs(long.frame.width - short.frame.width - saved) < 1.5)
        #expect(short.told(at: nil) == Told(name: "Zoom to Fit", key: .command("0"), line: ""))
        #expect(long.told(at: nil) == nil)
    }

    // A row with too little room: a button that may give way leaves out its key first, and then shows its shorter word. Its
    // name and its key are spoken all the same, and stand in the tooltip.
    @Test func aButtonGivesWayInANarrowRow() throws {
        let quality = Value("Auto")
        let room = Value(600.0)
        let commands = { @MainActor @Sendable in [Command("view.fit", name: "Zoom to Fit", key: .command("0")) {}] }
        let surface = show(commands) {
            Switcher(room) { room in
                Row {
                    Button("Loop", key: .command("l")) {}
                    Button(command: "view.fit").short("Zoom to Fit")
                    Button(quality.map { "Preview: \($0)" }, menu: Menu(["view.fit"])).short(quality)
                }.width(.fixed(room))
            }
        }
        func buttons() -> [ButtonNode] { nodes(ButtonNode.self, in: surface) }
        func wide() -> [Double] { buttons().map { $0.frame.width } }
        let whole = wide()
        let gaps = 2 * look.theme[.space4]
        #expect(buttons().map(\.drawnForm) == ["loop ⌘L", "zoom to fit ⌘0", "preview: auto"])
        #expect(buttons()[1].told(at: nil) == nil)
        // A little less than they need, and then much less.
        room.value = whole.reduce(gaps - 10, +)
        surface.layoutSubtreeIfNeeded()
        #expect(buttons().map(\.drawnForm) == ["loop ⌘L", "zoom to fit ⌘0", "auto"])
        room.value = whole.reduce(gaps - 80, +)
        surface.layoutSubtreeIfNeeded()
        #expect(buttons().map(\.drawnForm) == ["loop ⌘L", "zoom to fit", "auto"])
        #expect(wide()[0] == whole[0] && wide().reduce(gaps, +) <= room.value + 1)
        #expect(buttons()[1].told(at: nil) == Told(name: "Zoom to Fit", key: .command("0"), line: ""))
        #expect(buttons()[2].told(at: nil) == Told(name: "Preview: Auto", key: nil, line: ""))
        #expect(buttons().map { $0.items.first?.name } == ["Loop", "Zoom to Fit", "Preview: Auto"])
        #expect(buttons()[1].items.first?.value == Key.command("0").spoken)
        quality.value = "Half"
        surface.layoutSubtreeIfNeeded()
        #expect(buttons()[2].drawnForm == "half")
    }

    // The button of a command whose work takes time: it has the command's key at rest, becomes "stop" in the same spot, and
    // stops also what its command could not start now.
    @Test func aCommandsButtonStopsWhatItStarted() throws {
        let running = Value(false)
        var calls: [String] = []
        let commands = { @MainActor @Sendable in
            [
                Command(
                    "file.export", name: "Export", key: .command("e"), hint: "Writes the video.",
                    when: running.map { !$0 }
                ) {
                    running.value = true
                }
            ]
        }
        let surface = show(commands) {
            Button(command: "file.export", style: .main, running: running, stopHint: "Ends the export.") {
                calls.append("stop")
                running.value = false
            }
        }
        let button = nodes(ButtonNode.self, in: surface)[0]
        let frame = button.frame
        #expect(button.drawnForm == "export ⌘E" && button.items.first?.name == "Export")
        #expect(button.told(at: nil) == Told(name: "Export", key: .command("e"), line: "Writes the video."))
        button.act()
        surface.layoutSubtreeIfNeeded()
        #expect(running.value && button.items.first?.name == "Stop" && button.shownKey == nil)
        #expect(!button.isOff && button.frame == frame)
        // What it says is of the stop, and its command's key starts another one.
        #expect(button.told(at: nil) == Told(name: "Stop", key: nil, line: "Ends the export."))
        button.act()
        #expect(calls == ["stop"] && !running.value && !button.isOff)
    }

    // As wide as its panel and without an outline, a button is a line of a list: its key stands at the end, as in a menu.
    @Test func theKeyOfAWideBareButtonStandsAtItsEnd() throws {
        let none = { @MainActor @Sendable in [Command]() }
        func ends(_ style: Button.Style) throws -> Double {
            let surface = show(none) { Button("Cut", style: style, key: .command("x")) {}.width(.fill) }
            let box = nodes(ButtonNode.self, in: surface)[0].frame
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let ground = picture.pixel(Int(box.minX * 2) + 4, Int(box.midY * 2))
            let columns = (Int(box.minX * 2) + 4)..<(Int(box.maxX * 2) - 4)
            let rows = (Int(box.minY * 2) + 8)..<(Int(box.maxY * 2) - 8)
            let last = try #require(columns.last { x in rows.contains { picture.pixel(x, $0) != ground } })
            return box.maxX - Double(last) / 2
        }
        #expect(abs(try ends(.bare) - look.theme[.space6]) < 3)
        #expect(try ends(.plain) > 200)
    }

    // A switch of a command that toggles: the command's name and state, and its key and hint in the tooltip.
    @Test func aSwitchIsMadeFromACommand() throws {
        let (closes, can) = (Value(false), Value(true))
        let commands = { @MainActor @Sendable in
            [
                Command(
                    "gaps", name: "Close Gaps", key: .command("g"), hint: "clips move up", when: can, on: closes
                ) { closes.value.toggle() }
            ]
        }
        let surface = show(commands) {
            Switch(command: "gaps")
            Switch(command: "nobody")
        }
        let (part, none) = (nodes(SwitchNode.self, in: surface)[0], nodes(SwitchNode.self, in: surface)[1])
        func isOn() -> Bool? {
            guard case .toggle(let on) = part.items.first?.role else { return nil }
            return on
        }
        #expect(part.items.map(\.name) == ["Close Gaps"] && isOn() == false)
        #expect(part.told(at: nil) == Told(name: "Close Gaps", key: .command("g"), line: "clips move up"))
        part.act()
        #expect(closes.value && isOn() == true)
        #expect(surface.keyPressed(.command("g")) && isOn() == false)
        can.value = false
        #expect(part.isOff && none.isOff)
    }

    @Test func theNameOfAButtonFollowsAValue() throws {
        let count = Value(1)
        let none = { @MainActor @Sendable in [Command]() }
        let surface = show(none) { Button(count.map { "Remove \($0) clips" }) {} }
        let button = nodes(ButtonNode.self, in: surface)[0]
        let narrow = button.frame.width
        #expect(button.items.map(\.name) == ["Remove 1 clips"])
        count.value = 1000
        surface.layoutSubtreeIfNeeded()
        #expect(button.items.map(\.name) == ["Remove 1000 clips"] && button.frame.width > narrow)
    }

    private func nodes<Kind: Node>(_ kind: Kind.Type, in surface: Surface) -> [Kind] {
        func all(_ node: Node) -> [Kind] { ((node as? Kind).map { [$0] } ?? []) + node.children.flatMap(all) }
        return surface.root.map(all) ?? []
    }

    @Test func aCommandsKeyRunsItFromAnywhereInTheWindow() {
        var ran = 0
        let commands: @MainActor () -> [Command] = {
            [Command("task.add", name: "add task", key: .command("n")) { ran += 1 }]
        }
        let surface = show(commands) {
            Text("tasks")
            TickBox("done", on: Value(false))
        }
        #expect(surface.keyPressed(.command("n")) && ran == 1)
        // Also while a control that is no text entry has the focus: it takes only the keys of its table.
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.command("n")) && ran == 2)
        #expect(!surface.keyPressed(.command("m")) && ran == 2)
    }

    @Test func aCommandMayHaveTwoKeysAndNoMore() {
        var ran = 0
        let command = Command("clip.split", name: "split", key: Key("k"), keys: [.command("k"), .function(3)]) {
            ran += 1
        }
        #expect(command.keys == [Key("k"), .command("k")])
        let commands: @MainActor () -> [Command] = { [command] }
        let surface = show(commands) { Text("clips") }
        #expect(surface.keyPressed(Key("k")) && surface.keyPressed(.command("k")) && ran == 2)
        #expect(!surface.keyPressed(.function(3)))
    }

    @Test func aTextFieldKeepsLettersAndItsEditingKeys() {
        var ran = 0
        let commands: @MainActor () -> [Command] = {
            [
                Command("clip.split", name: "split", key: Key("k")) { ran += 1 },
                Command("task.remove", name: "remove", key: .delete) { ran += 1 },
                Command("task.add", name: "add task", key: .command("n")) { ran += 1 },
            ]
        }
        let surface = show(commands) { TextField("new task", text: Value("")) }
        surface.keyPressed(.tab)
        #expect(!surface.keyPressed(Key("k")) && ran == 0)
        #expect(surface.keyPressed(.command("n")) && ran == 1)
    }

    @Test func whenOffItDoesNotRunAndEveryControlThatUsesItIsOff() throws {
        var ran = 0
        let selected = Value<Int?>(nil)
        let commands: @MainActor () -> [Command] = {
            [Command("task.remove", name: "remove", key: .delete, when: selected.map { $0 != nil }) { ran += 1 }]
        }
        let surface = show(commands) { Button(command: "task.remove") }
        let button = try #require(nodes(ButtonNode.self, in: surface).first)
        #expect(button.isOff && button.items.first?.isOff == true)
        #expect(!surface.keyPressed(.delete) && ran == 0)
        selected.value = 2
        #expect(!button.isOff)
        #expect(surface.keyPressed(.delete) && ran == 1)
    }

    // SPEC 7: "`offHint` | One line on why it cannot run now." The hint line and the tooltip of a control
    // made from a command that is off say it, as command search does.
    @Test func aControlOfACommandThatIsOffSaysWhyInItsHint() throws {
        let selected = Value<Int?>(nil)
        let commands: @MainActor () -> [Command] = {
            [
                Command(
                    "task.remove", name: "remove", hint: "Removes the task.", offHint: "No task is selected.",
                    when: selected.map { $0 != nil }
                ) {},
                Command("view.snap", name: "snap", hint: "Snaps.", offHint: "Nothing to snap to.", when: Reading(false))
                {},
            ]
        }
        let surface = show(commands) {
            Button(command: "task.remove")
            ToggleButton(command: "view.snap")
            ToolStrip(["task.remove"], selected: Value("task.remove"), showsNames: Value(true))
        }
        let button = try #require(nodes(ButtonNode.self, in: surface).first)
        let toggle = try #require(nodes(ToggleButtonNode.self, in: surface).first)
        #expect(button.told(at: nil)?.line == "No task is selected.")
        #expect(toggle.told(at: nil)?.line == "Nothing to snap to.")
        let strip = try #require(nodes(ToolStripNode.self, in: surface).first)
        let tool = try #require(strip.items.first?.box)
        #expect(strip.told(at: CGPoint(x: tool.midX, y: tool.midY))?.line == "No task is selected.")
        // The pointer over it: the hint line and the tooltip read what it tells.
        surface.pointerMoved(to: CGPoint(x: button.frame.midX, y: button.frame.midY))
        #expect(surface.toldNow?.line == "No task is selected.")
        selected.value = 0
        #expect(button.told(at: nil)?.line == "Removes the task.")
    }

    // The same for its key: the hint line says why nothing happened, until the pointer moves or another key is pressed.
    @Test func theKeyOfACommandThatIsOffSaysWhyInTheHint() throws {
        let isOn = Value(false)
        let line = Value("")
        let commands: @MainActor () -> [Command] = {
            [
                Command("clip.insert", name: "Insert", key: Key(","), offHint: "Show a recording first.", when: isOn) {
                },
                Command("clip.lift", name: "Lift", key: Key("l"), when: Reading(false)) {},
                Command("clip.play", name: "Play", key: Key("p")) {},
            ]
        }
        let surface = show(commands) {
            Button("one") {}
            Hint(line)
            TextField("Name", text: Value(""))
        }
        let hint = try #require(nodes(HintNode.self, in: surface).first)
        let button = try #require(nodes(ButtonNode.self, in: surface).first)
        #expect(!surface.keyPressed(Key(",")))
        #expect(hint.shown == Told(name: "Insert", key: nil, line: "Show a recording first."))
        #expect(surface.said == "Insert, Show a recording first.")
        // One that gives no reason says nothing, and a key that runs ends it.
        #expect(!surface.keyPressed(Key("l")) && hint.shown.line.isEmpty)
        surface.keyPressed(Key(","))
        #expect(surface.keyPressed(Key("p")) && hint.shown.line.isEmpty)
        surface.keyPressed(Key(","))
        surface.pointerMoved(to: CGPoint(x: button.frame.midX, y: button.frame.midY))
        #expect(hint.shown.line.isEmpty)
        // The app's own line is newer than it.
        surface.keyPressed(Key(","))
        line.value = "Saved."
        #expect(hint.shown.line == "Saved.")
        line.value = ""
        // In a text the key writes, and once the command is on it runs.
        surface.focus(nodes(TextFieldNode.self, in: surface).first)
        surface.keyPressed(Key(","))
        #expect(hint.shown.name != "Insert")
        surface.focus(nil)
        isOn.value = true
        #expect(surface.keyPressed(Key(",")) && hint.shown.line.isEmpty)
    }

    // CONTROLS, "Button": "a command id, which gives the name, key, hint and on/off state". "Spoken: with a
    // key: "save as preset, button, command S"."
    @Test func aButtonMadeFromACommandHasItsNameAndKeyAndRunsIt() throws {
        var ran = 0
        let commands: @MainActor () -> [Command] = {
            [Command("preset.save", name: "Save as preset", key: .command("s")) { ran += 1 }]
        }
        let surface = show(commands) { Button(command: "preset.save") }
        let button = try #require(nodes(ButtonNode.self, in: surface).first)
        let item = try #require(button.items.first)
        #expect(item.name == "Save as preset" && item.value == "command S")
        #expect(button.shownKey == .command("s"))
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.space) && ran == 1)
        // The key is the command's, not the button's: one press runs it once.
        #expect(surface.keyPressed(.command("s")) && ran == 2)
    }

    // CONTROLS, "Toggle button": "a name and an `on` value, or a command id." SPEC 7, `on`: "For a command that
    // toggles: a value that says if it is on. Its controls show a tick."
    @Test func aToggleButtonMadeFromACommandShowsWhetherItIsOn() throws {
        let snap = Value(false)
        let commands: @MainActor () -> [Command] = {
            [Command("view.snap", name: "Snap", key: Key("s"), on: snap) { snap.value.toggle() }]
        }
        let surface = show(commands) { ToggleButton(command: "view.snap") }
        let button = try #require(nodes(ToggleButtonNode.self, in: surface).first)
        guard case .toggleButton(on: false) = try #require(button.items.first).role else {
            Issue.record("the toggle button is not off")
            return
        }
        #expect(button.items.first?.name == "Snap")
        #expect(surface.keyPressed(Key("s")) && snap.value)
        guard case .toggleButton(on: true) = try #require(button.items.first).role else {
            Issue.record("the toggle button is not on")
            return
        }
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.space) && !snap.value)
    }

    // SPEC 7: "A button made from a command shows the name and the key." CONTROLS, "Tooltip": "the name in
    // bold, the key, and one line."
    @Test func aToggleButtonMadeFromACommandShowsItsKey() throws {
        let snap = Value(false)
        let commands: @MainActor () -> [Command] = {
            [Command("view.snap", name: "Snap", key: Key("s"), hint: "Clips snap.", on: snap) { snap.value.toggle() }]
        }
        let surface = show(commands) {
            ToggleButton(command: "view.snap")
            ToggleButton("Snap", on: snap)
        }
        let buttons = nodes(ToggleButtonNode.self, in: surface)
        #expect(buttons.first?.shownKey == Key("s") && buttons.last?.shownKey == nil)
        #expect(buttons.first?.told(at: nil) == Told(name: "Snap", key: Key("s"), line: "Clips snap."))
        // The key has its room after the name.
        #expect(try #require(buttons.first).frame.width > (try #require(buttons.last).frame.width))
    }

    // CONTROLS, "True of every control": "It has a tooltip if it has a hint: name, key, one line." A key chip
    // made from a command has the command's: a key alone does not say what it runs.
    @Test func aKeyChipMadeFromACommandSaysItsCommand() throws {
        let commands: @MainActor () -> [Command] = {
            [Command("clip.split", name: "Split clip", key: .command("k"), hint: "Cuts the clip in two.") {}]
        }
        let surface = show(commands) { KeyChip(command: "clip.split") }
        let chip = try #require(nodes(CommandChipNode.self, in: surface).first)
        #expect(chip.told(at: .zero) == Told(name: "Split clip", key: .command("k"), line: "Cuts the clip in two."))
    }

    @Test func aKeyChipMadeFromACommandShowsItsFirstKey() throws {
        let commands: @MainActor () -> [Command] = {
            [
                Command("clip.split", name: "split", key: Key("k"), keys: [.command("k")]) {},
                Command("clip.slip", name: "slip") {},
            ]
        }
        let surface = show(commands) {
            KeyChip(command: "clip.split")
            KeyChip(command: "clip.slip")
        }
        let chips = nodes(TextNode.self, in: surface)
        #expect(chips.map(\.spokenAs) == ["K", ""])
    }

    // SPEC 2: "Undo is built in. The values a command changes are remembered, and ⌘Z puts them back."
    @Test func whatACommandChangesIsOneStepOfUndo() {
        let tasks = ListValue(["write", "measure"])
        let draft = Value("build")
        let commands: @MainActor () -> [Command] = {
            [
                Command("task.add", name: "add task", key: .command("n")) {
                    tasks.append(draft.value)
                    draft.value = ""
                }
            ]
        }
        let surface = show(commands) { Text("tasks") }
        let history = History(.builtIn)
        surface.history = history
        #expect(surface.keyPressed(.command("n")))
        #expect(tasks.rows == ["write", "measure", "build"] && draft.value.isEmpty)
        #expect(history.undoName == "add task")
        #expect(history.undo() && tasks.rows == ["write", "measure"] && draft.value == "build")
        #expect(history.redo() && tasks.rows.count == 3 && draft.value.isEmpty)
    }

    // SPEC 7: "Letters reach the window's commands even while a list has focus, unless the app turned on
    // `typeToJump` for that list."
    @Test func aLetterRunsItsCommandWhileAListHasTheKeyboard() throws {
        var ran = 0
        let rows = ListValue(["cut", "copy"])
        let (first, second) = (Value<Int?>(1), Value<Int?>(1))
        let commands: @MainActor () -> [Command] = {
            [Command("clip.cut", name: "Cut clip", key: Key("c")) { ran += 1 }]
        }
        let surface = show(commands) {
            List(rows, selected: first, named: "First") { Text($0, verbatim: true) }
            List(rows, selected: second, named: "Second", typeToJump: { $0 }) { Text($0, verbatim: true) }
        }
        surface.keyPressed(.tab)
        #expect(surface.focused is RowsNode)
        #expect(surface.keyPressed(Key("c")) && ran == 1 && first.value == 1)
        // The list that jumps takes the letter: its row is found and the command does not run.
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(Key("c")) && ran == 1 && second.value == 0)
    }

    @Test func theCommandsOfAListFollowTheList() throws {
        var ran: [String] = []
        let arrangements = ListValue(["wide"])
        let commands: @MainActor () -> [Command] = {
            [Command("task.add", name: "add task") {}]
                + Command.each(arrangements) { name in
                    Command("arrange.\(name)", name: name, key: Key(name.first ?? "?", .control)) { ran.append(name) }
                }
        }
        let surface = show(commands) { Text("tasks") }
        let book = try #require(surface.commands)
        var told = 0
        let watch = book.watch { told += 1 }
        #expect(book.find("arrange.wide")?.name == "wide" && book.find("arrange.tall") == nil)
        #expect(!surface.keyPressed(Key("t", .control)))
        arrangements.append("tall")
        #expect(told == 1 && book.find("arrange.tall")?.name == "tall")
        #expect(surface.keyPressed(Key("t", .control)) && ran == ["tall"])
        arrangements.remove(at: 0)
        #expect(book.find("arrange.wide") == nil && !surface.keyPressed(Key("w", .control)))
        withExtendedLifetime(watch) {}
    }

    // A list may follow what is selected: one changed row asks the app for nothing else, and tells no control of another
    // command.
    @Test func oneChangedRowOfAListChangesNothingElse() throws {
        var (asked, made, ran) = (0, 0, "")
        let last = ListValue(["one"])
        let commands: @MainActor () -> [Command] = {
            asked += 1
            return [Command("clip.add", name: "add", key: Key("a")) {}]
                + Command.each(last) { name in
                    made += 1
                    return Command("clip.last", name: "remove \(name)", key: Key("l")) { ran = name }
                }
        }
        let surface = show(commands) {
            Button(command: "clip.add")
            Button(command: "clip.last")
        }
        let book = try #require(surface.commands)
        var told: [String] = []
        let watches = ["clip.add", "clip.last"].map { id in book.watch([id]) { told.append(id) } }
        let before = (asked, made)
        last.set(["two"])
        #expect((asked, made) == (before.0, before.1 + 1) && told == ["clip.last"])
        #expect(book.find("clip.last")?.name == "remove two" && surface.keyPressed(Key("l")) && ran == "two")
        surface.layoutSubtreeIfNeeded()
        #expect(nodes(ButtonNode.self, in: surface).last?.items.first?.name == "remove two")
        withExtendedLifetime(watches) {}
    }

    @Test func aRowThatTakesAKeyAwayTellsTheCommandThatHadIt() throws {
        let rows = ListValue<String>([])
        let set = ShortcutSet("Mine", keys: ["clip.a": [Key("x")]])
        let book = CommandBook(shortcuts: Shortcuts(builtIn: [set], active: "Mine", system: SystemKeys { [] })) {
            Command.each(rows) { Command("clip.\($0)", name: $0) {} }
                + [Command("clip.old", name: "old", key: Key("x")) {}]
        }
        var told = 0
        let watch = book.watch(["clip.old"]) { told += 1 }
        #expect(book.keys(of: "clip.old") == [Key("x")])
        rows.set(["a"])
        #expect(book.keys(of: "clip.old").isEmpty && book.command(for: Key("x"))?.id == "clip.a" && told == 1)
        rows.set(["b"])
        #expect(book.command(for: Key("x"))?.id == "clip.old" && told == 2)
        rows.set(["c"])
        #expect(told == 2)
        withExtendedLifetime(watch) {}
    }

    // "Standard commands come with the library. An app can rename, rebind or remove any of them."
    @Test func theLibrarysCommandsAreThereAndAnAppCanRenameRebindOrRemoveThem() throws {
        let plain = CommandBook { [] }
        let keys: [String: [Key]] = [
            "edit.undo": [.command("z")], "edit.redo": [Key("z", [.command, .shift])],
            "edit.cut": [.command("x")], "edit.copy": [.command("c")], "edit.paste": [.command("v")],
            "edit.selectAll": [.command("a")], "window.close": [.command("w")], "app.quit": [.command("q")],
            "app.search": [Key("p", [.command, .shift])], "app.settings": [.command(",")],
            "menu.open": [], "view.theme": [],
        ]
        for (id, expected) in keys {
            #expect(plain.find(id) != nil, "\(id) is missing")
            #expect(plain.keys(of: id) == expected, "\(id)")
        }
        var ran = 0
        let own = CommandBook {
            [
                Command("app.search", name: "Find a command", key: Key("k", .command)) { ran += 1 },
                Command.remove("view.theme"),
            ]
        }
        #expect(own.find("app.search")?.name == "Find a command" && own.keys(of: "app.search") == [.command("k")])
        #expect(own.find("view.theme") == nil && own.find("edit.undo") != nil)
        #expect(own.command(for: .command("k"))?.id == "app.search")
        #expect(own.command(for: Key("p", [.command, .shift])) == nil)
        #expect(ran == 0)
        // Renamed and given another key, a command of the library still does what it did: an app's own block
        // could not undo, copy or open command search. The new name is the app's, looked up in its table.
        let renamed = CommandBook {
            [
                Command.standard("app.search", name: "Find a command", keys: [.command("k")]),
                Command.standard("edit.undo", name: "Take back"),
                Command.standard("edit.redo", keys: [.command("y")]),
            ]
        }
        #expect(
            renamed.find("app.search")?.name == "Find a command" && renamed.keys(of: "app.search") == [.command("k")])
        #expect(renamed.find("edit.undo")?.name == "Take back" && renamed.keys(of: "edit.undo") == [.command("z")])
        #expect(renamed.find("edit.undo")?.named { $0 + "!" } == "Take back!")
        #expect(
            renamed.find("edit.redo")?.named { $0 + "!" } == Words.redo
                && renamed.keys(of: "edit.redo") == [.command("y")])
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = renamed
        surface.adopt(Column { Button("Add") {} }.build())
        surface.layoutSubtreeIfNeeded()
        #expect(surface.keyPressed(.command("k")) && surface.overlay is CommandSearchNode)
        // An id the library does not have names nothing: the mistake is said, and no command is made of it.
        let heard = OSAllocatedUnfairLock(initialState: [String]())
        let wrong = Mistake.$heard.withValue(
            { text in heard.withLock { $0.append(text) } },
            operation: { CommandBook { [Command.standard("task.remove", name: "Remove")] } })
        #expect(wrong.find("task.remove") == nil && heard.withLock { $0 } == [Words.commandNotLibrarys("task.remove")])
    }

    // SPEC 7, `group`: "Where it sits in the menu bar and in command search". Left out, it is the id's first
    // part; the menu bar has "file", "edit" and "view" first, then the app's own in the order it gives them.
    @Test func aCommandsGroupIsItsOwnOrTheFirstPartOfItsId() {
        let book = CommandBook {
            [
                Command("task.add", name: "add task") {},
                Command("zoom.in", name: "zoom in", group: "view") {},
                Command("open", name: "open", group: "file") {},
                Command("clip.split", name: "split") {},
                Command("task.remove", name: "remove") {},
            ]
        }
        #expect(book.find("task.add")?.group == "task" && book.find("zoom.in")?.group == "view")
        #expect(book.groups == ["file", "edit", "view", "task", "clip"])
        #expect(book.commands(in: "task").map(\.id) == ["task.add", "task.remove"])
    }
}
