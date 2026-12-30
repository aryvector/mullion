import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Hint": "A part for the status line. It shows, in bold, the name of the control under the pointer
// or with focus, and then what it will do. … With nothing under the pointer it shows the app's own line. … It
// changes without motion and never grows the status line."
// CONTROLS, "Tooltip": "Made by Mullion for every control that has a hint: the name in bold, the key, and one
// line. It shows after the pointer rests, and at once on keyboard focus when the user moves by keyboard. It
// goes when the pointer leaves or a key is pressed. It never covers the control it belongs to and never takes
// a click."

@MainActor @Suite struct Hints {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private static let commands: @MainActor () -> [Command] = {
        [
            Command("task.remove", name: "remove", key: .delete, hint: "takes the selected task off the list") {},
            Command("tool.split", name: "split", key: Key("k"), hint: "cuts the clip in two") {},
        ]
    }

    private func show(@Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.commands = CommandBook(Self.commands)
        surface.adopt(Column(parts).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func find<T: Node>(_ kind: T.Type, in surface: Surface) throws -> T {
        func find(_ node: Node) -> T? { node as? T ?? node.children.lazy.compactMap(find).first }
        return try #require(surface.root.flatMap(find))
    }

    private func middle(_ node: Node) -> CGPoint { CGPoint(x: node.frame.midX, y: node.frame.midY) }

    // SPEC 14: the line says "what it will do": with the numbers of the moment, where the command gives them. They are
    // asked for as the control is pointed at, and not before.
    @Test func aCommandSaysWhatItWouldDoNow() throws {
        var (clips, asked) = (3, 0)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.commands = CommandBook {
            [
                Command("clip.insert", name: "insert", hint: "puts the clip in") {}
                    .hint {
                        asked += 1
                        return clips == 0 ? "" : "moves \(clips) clips"
                    }
            ]
        }
        surface.adopt(
            Column {
                Button(command: "clip.insert")
                ToolStrip(["clip.insert"], selected: Value(""), showsNames: Value(true))
                Hint()
            }.build())
        surface.layoutSubtreeIfNeeded()
        let hint = try find(HintNode.self, in: surface)
        let (button, strip) = (try find(ButtonNode.self, in: surface), try find(ToolStripNode.self, in: surface))
        #expect(asked == 0)
        surface.pointerMoved(to: middle(button))
        #expect(hint.shown == Told(name: "insert", key: nil, line: "moves 3 clips"))
        surface.pointerMoved(to: nil)
        clips = 5
        surface.pointerMoved(to: CGPoint(x: strip.frame.minX + 8, y: strip.frame.minY + 8))
        #expect(hint.shown == Told(name: "insert", key: nil, line: "moves 5 clips"))
        surface.pointerMoved(to: nil)
        // With nothing to say now, the fixed line.
        clips = 0
        surface.pointerMoved(to: middle(button))
        #expect(hint.shown.line == "puts the clip in")
    }

    @Test func theHintSaysWhatTheControlUnderThePointerOrWithTheFocusWillDo() throws {
        let own = Value("ready")
        let surface = show {
            Button(command: "task.remove")
            Button("add") {}.hint("puts the new task on the list")
            Button("plain") {}
            Hint(own)
        }
        let hint = try find(HintNode.self, in: surface)
        let buttons = try #require(surface.root?.children.prefix(3))
        // Nothing under the pointer: the app's own line.
        #expect(hint.shown == Told(name: "", key: nil, line: "ready", isVerbatim: true))
        surface.pointerMoved(to: middle(buttons[0]))
        #expect(hint.shown == Told(name: "remove", key: .delete, line: "takes the selected task off the list"))
        surface.pointerMoved(to: middle(buttons[1]))
        #expect(hint.shown == Told(name: "add", key: nil, line: "puts the new task on the list"))
        // A control that says nothing of itself: the app's own line again.
        surface.pointerMoved(to: middle(buttons[2]))
        #expect(hint.shown.line == "ready")
        // With the pointer elsewhere, the control with the focus.
        surface.focus(buttons[0])
        #expect(hint.shown.name == "remove")
        surface.pointerMoved(to: middle(buttons[1]))
        #expect(hint.shown.name == "add")
        surface.pointerMoved(to: nil)
        #expect(hint.shown.name == "remove")
        // "Never grows the status line": one line high, whatever it says, and cut where it does not fit.
        let tall = hint.frame.height
        own.value = String(repeating: "a long line of the app ", count: 10)
        surface.focus(nil)
        surface.layoutSubtreeIfNeeded()
        #expect(hint.frame.height == tall && hint.frame.maxX <= 400)
    }

    // "undid delete 17:05": the app's own line begins as a control's does. Its words stay as they are written.
    @Test func theAppsOwnLineCanBeginWithABoldWord() throws {
        let (did, own) = (Value(""), Value("ready"))
        let surface = show {
            Button("add") {}.hint("puts the new task on the list")
            Hint(own, name: did)
        }
        let hint = try find(HintNode.self, in: surface)
        #expect(hint.shown == Told(name: "", key: nil, line: "ready", isVerbatim: true))
        did.value = "undid"
        own.value = "delete Intro"
        #expect(
            hint.shown == Told(name: "undid", key: nil, line: "delete Intro", isVerbatim: true)
                && hint.line == "delete Intro")
        #expect(hint.items.map(\.name) == ["undid delete Intro"])
        surface.pointerMoved(to: middle(try #require(surface.root?.children.first)))
        #expect(hint.shown.name == "add" && hint.items.map(\.name) == ["add, puts the new task on the list"])
        surface.pointerMoved(to: nil)
        own.value = ""
        #expect(hint.shown.name.isEmpty, "a name alone says nothing")
    }

    // SPEC 14: "Status line messages … are announced to the screen reader without stealing focus."
    @Test func aNewLineOfTheAppIsAnnouncedAndTheFocusStays() throws {
        let own = Value("ready")
        let surface = show {
            Button("add") {}
            Hint(own)
        }
        let button = try #require(surface.root?.children.first)
        surface.focus(button)
        own.value = "3 clips moved"
        #expect(surface.said == "3 clips moved" && surface.focused === button)
        // What a control says of itself is its description, and is not announced a second time.
        surface.said = ""
        surface.pointerMoved(to: middle(button))
        #expect(surface.said.isEmpty)
    }

    // SPEC 14: "Status line messages … are announced": a text of the app's that follows a value in the status
    // line, not only its hint. The same text elsewhere in the window says nothing when it changes.
    @Test func aTextThatChangesInTheStatusLineIsAnnounced() throws {
        let (count, title) = (Value("3 clips"), Value("draft"))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.adopt(
            Chrome.node(
                for: Window("w") {
                    Text(title)
                } status: {
                    Text(count)
                }))
        surface.layoutSubtreeIfNeeded()
        let button = surface.focused
        count.value = "4 clips"
        #expect(surface.said == "4 clips" && surface.focused === button)
        surface.said = ""
        title.value = "final"
        #expect(surface.said.isEmpty)
    }

    // CONTROLS, "Tooltip": "It shows after the pointer rests".
    // A tooltip waits for the pointer to rest. While the window is not on screen nothing tells it where the
    // pointer went: the wait is given up, and no tooltip shows where the pointer no longer is.
    @Test func noTooltipShowsAfterTheWindowWasOffTheScreen() throws {
        let surface = show { Button(command: "task.remove") }
        let button = try #require(surface.root?.children.first)
        surface.runsUnseen = true
        surface.pointerMoved(to: middle(button))
        #expect(surface.beats.count == 1)
        surface.runsUnseen = false
        surface.runsUnseen = true
        surface.beats.fireAll()
        #expect(surface.tip == nil)
        // The next move of the pointer over the part starts the wait again.
        surface.pointerMoved(to: CGPoint(x: button.frame.midX + 1, y: button.frame.midY))
        surface.beats.fireAll()
        #expect(surface.tip != nil)
    }

    // CONTROLS, "Tooltip": "It never covers the control it belongs to." A part as tall as the window has no
    // room under it and none over it: the tooltip stands beside it, inside the window.
    @Test func theTooltipOfAPartAsTallAsTheWindowStandsBesideIt() throws {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.adopt(
            Split {
                Panel("kinds") { Text("window") }
                Panel("themes") { Text("dark") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let line = try find(SplitLineNode.self, in: surface)
        #expect(line.frame.height == 200)
        surface.pointerMoved(to: middle(line))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        #expect(surface.bounds.contains(tip.frame), "\(tip.frame)")
        #expect(!tip.frame.isEmpty && !tip.frame.intersects(line.frame), "\(tip.frame)")
    }

    // CONTROLS, "Tooltip": "It never covers the control it belongs to." A text longer than the window can show gets
    // the rows there is room for, wide enough to read, and "…" after them (SPEC 10). SPEC 15: what is broken into
    // rows is what can show, never all of a text somebody pasted.
    @Test(arguments: [true, false]) func aTooltipLongerThanTheWindowIsCut(inAField: Bool) throws {
        let long = String(repeating: "seven words stand here in a row ", count: 1000)
        let surface = show { if inAField { SearchField("search", text: Value(long)) } else { Text(long) } }
        let owner = try #require(surface.root?.children.first)
        let fonts = surface.look.fonts
        let before = fonts.broken
        surface.pointerMoved(to: middle(owner))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        #expect(surface.bounds.contains(tip.frame) && !tip.frame.intersects(owner.frame), "\(tip.frame)")
        #expect(tip.frame.width > surface.bounds.width / 2, "\(tip.frame)")
        #expect(tip.rows.first?.hasPrefix("seven words") == true && tip.rows.last?.hasSuffix("…") == true)
        #expect(tip.rows.count > 1 && fonts.broken - before < 10_000, "\(fonts.broken - before) characters broken")
    }

    @Test func aTooltipShowsAfterThePointerRestsAndGoesWhenItLeavesOrAKeyIsPressed() throws {
        let surface = show {
            Button(command: "task.remove")
            Button("plain") {}
        }
        let button = try #require(surface.root?.children.first)
        let plain = try #require(surface.root?.children.last)
        surface.pointerMoved(to: middle(button))
        #expect(surface.tip == nil && surface.beats.count == 1)
        // SPEC 15: "Time to draw one changed control: 1 ms." A tooltip is placed alone: the window's parts
        // keep their boxes and none is measured again.
        let laid = surface.counts.layouts
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        #expect(surface.counts.layouts == laid, "a tooltip that appeared laid the window out")
        #expect(tip.told == Told(name: "remove", key: .delete, line: "takes the selected task off the list"))
        // "It never covers the control it belongs to", and it lies inside the window.
        #expect(!tip.frame.isEmpty && !tip.frame.intersects(button.frame) && surface.bounds.contains(tip.frame))
        let image = try #require(surface.picture())
        let color = look.theme[.raised]
        let raised = [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
        #expect(try #require(Picture(image)).pixel(Int(tip.frame.minX * 2) + 4, Int(tip.frame.minY * 2) + 4) == raised)
        // "Never takes a click": a press where it lies goes to what lies under it.
        #expect(surface.node(at: middle(tip)) !== tip)
        // It stays while the pointer moves over its control, and goes when the pointer leaves.
        surface.pointerMoved(to: CGPoint(x: button.frame.midX + 2, y: button.frame.midY))
        #expect(surface.tip != nil)
        surface.pointerMoved(to: middle(plain))
        #expect(surface.tip == nil && surface.beats.count == 0)
        // A key ends it, and so does a press.
        surface.pointerMoved(to: middle(button))
        surface.beats.fireAll()
        #expect(surface.tip != nil)
        surface.keyPressed(.command("j"))
        #expect(surface.tip == nil)
        surface.pointerMoved(to: CGPoint(x: button.frame.midX + 2, y: button.frame.midY))
        surface.pointerDown(at: middle(button))
        surface.beats.fireAll()
        #expect(surface.tip == nil)
        surface.pointerUp(at: middle(button))
    }

    // CONTROLS, "Tooltip": after the first one the next ones show at once while the pointer moves along a row, also over
    // the gap between two controls. A press, or a while on nothing, and the next one waits again.
    @Test func afterTheFirstTooltipTheNextOnesShowAtOnce() throws {
        let surface = show {
            Button(command: "task.remove")
            Button("plain") {}
            Button(command: "tool.split")
        }
        let (one, plain, other) = (
            try #require(surface.root?.children[0]), try #require(surface.root?.children[1]),
            try #require(surface.root?.children[2])
        )
        surface.pointerMoved(to: middle(one))
        surface.pointerMoved(to: middle(other))
        #expect(surface.tip == nil, "none showed yet, so each waits")
        surface.beats.fireAll()
        #expect(surface.tip?.told.name == "split")
        surface.pointerMoved(to: middle(one))
        #expect(surface.tip?.told.name == "remove" && surface.beats.count == 0)
        surface.pointerMoved(to: middle(plain))
        #expect(surface.tip == nil && surface.beats.count == 0)
        surface.pointerMoved(to: middle(other))
        #expect(surface.tip?.told.name == "split")
        surface.pointerMoved(to: nil)
        surface.tipsGoOnUntil = .now - .milliseconds(1)
        surface.pointerMoved(to: middle(one))
        #expect(surface.tip == nil && surface.beats.count == 1)
        surface.beats.fireAll()
        surface.pointerDown(at: middle(one))
        surface.pointerUp(at: middle(one))
        surface.pointerMoved(to: middle(other))
        #expect(surface.tip == nil, "a press ends it")
        // One that the keyboard brought is no first one for the pointer.
        surface.keyPressed(.tab)
        #expect(surface.tip != nil)
        surface.pointerMoved(to: middle(one))
        #expect(surface.tip == nil)
    }

    // SPEC 14: an app can let its user turn tooltips off. The hint and what is spoken stay.
    @Test func anAppCanTurnTooltipsOff() throws {
        let shows = Value(false)
        look.tooltips = shows
        let surface = show {
            Button(command: "task.remove")
            Hint()
        }
        let button = try #require(surface.root?.children.first)
        surface.pointerMoved(to: middle(button))
        surface.beats.fireAll()
        #expect(surface.tip == nil)
        #expect(try find(HintNode.self, in: surface).shown.name == "remove")
        surface.keyPressed(.tab)
        #expect(surface.tip == nil && surface.focused === button)
        shows.value = true
        surface.pointerMoved(to: nil)
        surface.pointerMoved(to: middle(button))
        surface.beats.fireAll()
        #expect(surface.tip?.told.name == "remove")
    }

    // SPEC 14: a layer over the content appears "only after the user's pointer or key".
    @Test func onKeyboardFocusTheTooltipShowsAtOnceAndNeverByItself() throws {
        let surface = show {
            Button("plain") {}
            Button(command: "task.remove")
        }
        let button = try #require(surface.root?.children.last)
        surface.keyPressed(.tab)
        #expect(surface.tip == nil)
        surface.keyPressed(.tab)
        #expect(surface.focused === button && surface.tip?.told.name == "remove")
        surface.keyPressed(.tab)
        #expect(surface.tip == nil)
        // The focus given by the app, or by a click, shows none.
        surface.focus(button)
        #expect(surface.tip == nil && surface.beats.count == 0)
    }

    @Test func aChoiceHasAHintForEachOptionAndACutTextItsFullText() throws {
        let surface = show {
            Choice(
                "export preset", options: ["faster", "smaller"], selected: Value(1),
                hints: ["takes less time and more room", "takes more time and less room"])
            Text("a line that is much too long for the room it is given here").smallest(width: 60).width(.fixed(60))
            Text("short")
        }
        let choice = try find(ChoiceNode.self, in: surface)
        let boxes = choice.items.map { $0.box.offsetBy(dx: choice.frame.minX, dy: choice.frame.minY) }
        surface.pointerMoved(to: CGPoint(x: boxes[0].midX, y: boxes[0].midY))
        surface.beats.fireAll()
        #expect(surface.tip?.told == Told(name: "faster", key: nil, line: "takes less time and more room"))
        // With the focus it is the option that is taken.
        #expect(choice.told(at: nil)?.name == "smaller")
        // A screen reader has the hint as the option's help.
        #expect(choice.items.map(\.hint) == ["takes less time and more room", "takes more time and less room"])
        let texts = Array(try #require(surface.root?.children.suffix(2)))
        surface.pointerMoved(to: middle(texts[0]))
        surface.beats.fireAll()
        #expect(surface.tip?.told.line == "a line that is much too long for the room it is given here")
        surface.pointerMoved(to: middle(texts[1]))
        #expect(surface.tip == nil && surface.beats.count == 0)
    }

    // CONTROLS, "Tool strip": hidden names "stay in each tool's tooltip and in what is spoken".
    @Test func aToolSaysItsNameItsKeyAndWhatItDoes() throws {
        let surface = show { ToolStrip(["tool.split"], selected: Value("tool.split"), showsNames: Value(false)) }
        let strip = try find(ToolStripNode.self, in: surface)
        let tool = try #require(strip.items.first { $0.name == "split" })
        let box = tool.box.offsetBy(dx: strip.frame.minX, dy: strip.frame.minY)
        surface.pointerMoved(to: CGPoint(x: box.midX, y: box.midY))
        surface.beats.fireAll()
        #expect(surface.tip?.told == Told(name: "split", key: Key("k"), line: "cuts the clip in two"))
        #expect(tool.hint == "cuts the clip in two")
    }

    // "Spoken: the hint is part of the control's description, so nothing extra is announced."
    @Test func aScreenReaderHasTheHintAsTheControlsHelp() throws {
        let surface = show {
            Button(command: "task.remove")
            Button("plain") {}
        }
        let children = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(children.map { $0.accessibilityHelp() ?? "" } == ["takes the selected task off the list", ""])
    }

    // A hint written after the name beside the control is the control's: for the keyboard, the pointer and a screen
    // reader, with a width before it or after it.
    @Test func aHintAfterTheLabelIsTheControls() throws {
        let surface = show {
            NumberField("Speed", number: Value(50.0)).labelled().width(.fixed(200)).hint("how fast it plays")
            Slider("Opacity", number: Value(0.5)).labelled(above: true).hint("how much shows through").width(.fill)
        }
        let children = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        let help = children.map { $0.accessibilityHelp() ?? "" }.filter { !$0.isEmpty }
        #expect(help == ["how fast it plays", "how much shows through"])
        let field: Node = try find(NumberFieldNode.self, in: surface)
        let slider: Node = try find(SliderNode.self, in: surface)
        surface.focus(field)
        #expect(surface.toldNow == Told(name: "Speed", key: nil, line: "how fast it plays"))
        #expect(surface.editor?.accessibilityHelp() == "how fast it plays", "also while it is typed in")
        // With the pointer on the drawn name it is the same line, with the control's name.
        surface.focus(nil)
        for (node, told) in [(field, "Speed", "how fast it plays"), (slider, "Opacity", "how much shows through")]
            .map({ ($0.0, Told(name: $0.1, key: nil, line: $0.2)) })
        {
            let around = sequence(first: node, next: \.parent)
            // The name is the first text of the line.
            var name = try #require(around.first { ($0 as? LineNode)?.isLabelled == true })
            while let first = name.children.first { name = first }
            #expect(name is TextNode)
            surface.pointerMoved(to: CGPoint(x: name.frame.minX + 2, y: name.frame.midY))
            #expect(surface.toldNow == told)
        }
    }

    // "It shows … the name of the control under the pointer or with focus, and then what it will do." A key
    // that changes what the control under the pointer will do changes the hint: space unfolds the panel under
    // the pointer, which then says it folds.
    @Test func aKeyThatChangesTheControlUnderThePointerChangesTheHint() throws {
        let surface = show {
            Panel("tasks") { Text("window") }
            Hint()
        }
        let (hint, panel) = (try find(HintNode.self, in: surface), try find(PanelNode.self, in: surface))
        let arrow = panel.head.arrowBox.offsetBy(dx: panel.head.frame.minX, dy: panel.head.frame.minY)
        let place = CGPoint(x: arrow.midX, y: arrow.midY)
        surface.pointerMoved(to: place)
        surface.pointerDown(at: place)
        surface.pointerUp(at: place)
        #expect(panel.isFolded && hint.shown.line == Words.unfoldHint)
        // Space is the title's once the keyboard came to it by a key, and not after a click.
        #expect(!surface.keyPressed(.space) && surface.keyPressed(.tab) && surface.focused === panel.head)
        surface.keyPressed(.space)
        #expect(!panel.isFolded)
        #expect(hint.shown == Told(name: Words.fold("tasks"), key: nil, line: Words.foldHint))
    }

    // A panel inside a panel is a part of it: its arrow hides what is under its title, and no panel.
    @Test func theArrowOfAPanelInsideAPanelSpeaksOfItsOwnPart() throws {
        let surface = show { Panel("desk") { Panel("the bar") { Text("height") } } }
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let panels = try #require(surface.root.map(all)).compactMap { $0 as? PanelNode }
        func line(_ place: Int) -> String? { panels[place].head.arrowTold("a", byKey: false).line }
        #expect(panels.count == 2 && line(0) == Words.foldHint && line(1) == Words.foldPartHint)
        // The inner one first: a folded panel lets go of what is in it.
        panels[1].set(folded: true)
        #expect(line(1) == Words.unfoldPartHint)
        panels[0].set(folded: true)
        #expect(line(0) == Words.unfoldHint)
    }

    // SPEC 10: "Case is a token. With `text.case` set to `lower`, labels are shown in lowercase. The app writes
    // its text in normal sentence case." The line after the name is shown in the theme's case, as the name is,
    // and is spoken as written.
    @Test func theLineIsShownInTheThemesCaseAndSpokenAsWritten() throws {
        let surface = show {
            Button("add") {}.hint("Puts a new kind at the end of the list.")
            Hint()
        }
        let hint = try find(HintNode.self, in: surface)
        surface.pointerMoved(to: middle(try #require(surface.root?.children.first)))
        #expect(hint.line == "puts a new kind at the end of the list.")
        #expect(hint.items.first?.name == "add, Puts a new kind at the end of the list.")
    }

    // Finding 183: the app's own sentence, and the hint of a part without a name, kept their capital in such a theme.
    @Test func aSentenceOfTheAppsIsInTheThemesCaseAndANameOfTheUsersAsItIs() throws {
        let (own, isWords) = (Value("Point at a setting to read what it does."), Value(false))
        let surface = show {
            Column { Text("") }.height(.fixed(.space9)).width(.fill).hint("Drop a file here.")
            Hint(own, verbatim: isWords)
        }
        let hint = try find(HintNode.self, in: surface)
        #expect(hint.line == "point at a setting to read what it does.")
        #expect(hint.items.first?.name == own.value)
        surface.pointerMoved(to: middle(try #require(surface.root?.children.first)))
        #expect(hint.shown.name.isEmpty && hint.line == "drop a file here.")
        isWords.value = true
        own.value = "Saved Intro.fpproj"
        #expect(hint.line == "Saved Intro.fpproj")
    }

    // SPEC 10: "Text that does not fit is cut with "…" at the end … The full text is in the tooltip." A problem
    // of the settings file is longer than the status line: the pointer over the hint shows it whole.
    @Test func aLineOfTheHintThatIsCutIsWholeInItsTooltip() throws {
        let surface = show { Hint() }
        let hint = try find(HintNode.self, in: surface)
        let long = Words.settingsPartly("workspaces.design.now.layout.across[1].tabs[2]", "settings.broken.json")
        surface.notice = long
        surface.layoutSubtreeIfNeeded()
        _ = surface.picture()
        #expect(hint.told(at: CGPoint(x: 4, y: 4)) == Told(name: "", key: nil, line: long, isVerbatim: true))
        // The pointer rests on the line, and the tooltip shows the whole of it: on as many lines as it takes, since
        // it is longer than the window is wide.
        surface.pointerMoved(to: middle(hint))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        #expect(tip.told.line == long && !tip.frame.isEmpty && surface.bounds.contains(tip.frame), "\(tip.frame)")
        #expect(tip.frame.height >= 3 * look.theme.lineHeight(.textBody), "\(tip.frame)")
    }

    /// The button's name and hint are longer than the line.
    private static let long = "puts the new task on the list of the things to do before the end of the week"

    // SPEC 10: a cut line is whole in its tooltip. CONTROLS, "Hint": "With nothing under the pointer it shows the
    // app's own line." The line itself is no part it speaks for: a new message shows at once, also under the pointer.
    @Test func aNewMessageShowsWhileThePointerIsOnALineThatIsCut() throws {
        let own = Value(Self.long)
        let surface = show { Hint(own) }
        let hint = try find(HintNode.self, in: surface)
        _ = surface.picture()
        surface.pointerMoved(to: middle(hint))
        surface.beats.fireAll()
        #expect(surface.tip?.told.line == Self.long)
        own.value = "The export stopped: the disk is full, and nothing that was made since then is kept."
        #expect(hint.shown.line == own.value)
        // The tooltip that shows has the new line with the next frame.
        surface.layoutSubtreeIfNeeded()
        #expect(surface.tip?.told.line == own.value)
        // A line that fits has none.
        own.value = "saved"
        surface.layoutSubtreeIfNeeded()
        #expect(hint.shown.line == "saved" && surface.tip == nil)
    }

    // "A new line of the app is shown at once, whatever the pointer rests on, until the pointer moves or tab goes on."
    @Test func aNewLineShowsOverTheHintUntilThePointerMovesOrTabGoesOn() throws {
        let own = Value("ready")
        let surface = show {
            Button("add") { own.value = "added a task" }.hint("puts the new task on the list")
            Button("clear") {}.hint("empties the list")
            Hint(own)
        }
        let hint = try find(HintNode.self, in: surface)
        let button = try #require(surface.root?.children.first)
        let told = Told(name: "add", key: nil, line: "puts the new task on the list")
        surface.pointerMoved(to: middle(button))
        #expect(hint.shown == told)
        // The click itself: the pointer stays on the button that did it.
        surface.pointerDown(at: middle(button))
        surface.pointerUp(at: middle(button))
        #expect(hint.shown == Told(name: "", key: nil, line: "added a task", isVerbatim: true))
        // The same place told again, and a new layout, are no move.
        surface.pointerMoved(to: middle(button))
        surface.needsLayout = true
        surface.layoutSubtreeIfNeeded()
        #expect(hint.shown.line == "added a task")
        surface.pointerMoved(to: CGPoint(x: middle(button).x + 1, y: middle(button).y))
        #expect(hint.shown == told)

        // What a key did, with the pointer still there: tab goes on, and the part it comes to speaks.
        own.value = "undid add"
        #expect(hint.shown.line == "undid add")
        surface.pointerMoved(to: nil)
        own.value = "did it again"
        surface.focus(button)
        surface.focus(nil)
        surface.keyPressed(.tab)
        #expect(hint.shown.name == "clear")
        // A line that goes away is no news.
        own.value = ""
        #expect(hint.shown.name == "clear")
    }

    // "It shows, in bold, the name of the control under the pointer or with focus, and then what it will do", and it
    // goes on doing so while the pointer moves along the line, with the name.
    @Test func theHintOfTheFocusedPartStaysWhileThePointerMovesAlongIt() throws {
        let surface = show {
            Button("add") {}.hint(Self.long)
            Hint()
        }
        let hint = try find(HintNode.self, in: surface)
        surface.focus(try #require(surface.root?.children.first))
        let told = Told(name: "add", key: nil, line: Self.long)
        #expect(hint.shown == told)
        for step in 0..<4 {
            surface.pointerMoved(to: CGPoint(x: hint.frame.minX + 10 + Double(step), y: hint.frame.midY))
            surface.drawNow()
            _ = surface.picture()
            #expect(hint.shown == told, "move \(step)")
        }
        surface.beats.fireAll()
        #expect(surface.tip?.told == told)
    }

    // "It shows … the name of the control under the pointer": not of one that is gone, whether a key took it out of
    // the window or the app did.
    @Test(arguments: [true, false]) func theHintOfAPartThatLeftTheWindowGoesWithIt(byKey: Bool) throws {
        let (tasks, own) = (ListValue(["write"]), Value("ready"))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.commands = CommandBook { [Command("task.drop", name: "drop", key: .command("j")) { tasks.set([]) }] }
        surface.adopt(
            Column {
                List(tasks, selected: Value<Int?>(nil), named: "Tasks") { name in
                    Button(name) {}.hint("opens the task")
                }
                Hint(own)
            }.build())
        surface.layoutSubtreeIfNeeded()
        let hint = try find(HintNode.self, in: surface)
        surface.pointerMoved(to: middle(try find(ButtonNode.self, in: surface)))
        #expect(hint.shown.name == "write")
        if byKey { #expect(surface.keyPressed(.command("j"))) } else { tasks.set([]) }
        surface.layoutSubtreeIfNeeded()
        #expect(tasks.rows.isEmpty && hint.shown == Told(name: "", key: nil, line: "ready", isVerbatim: true))
    }

    // CONTROLS, "Tooltip": it belongs to a control and goes with it. A list that fills its room changes its rows
    // without a layout of the window: the tooltip of a part in a row the app takes out goes all the same, whether the
    // pointer or the keyboard brought it.
    @Test(arguments: [true, false]) func theTooltipOfAPartThatLeftTheWindowGoesWithIt(byKey: Bool) throws {
        let tasks = ListValue(["write", "build"])
        let surface = show {
            List(tasks, selected: Value<Int?>(nil), named: "Tasks") { name in Button(name) {}.hint("opens the task") }
        }
        let button = try find(ButtonNode.self, in: surface)
        if byKey {
            for _ in 0..<4 where surface.focused !== button { surface.keyPressed(.tab) }
        } else {
            surface.pointerMoved(to: middle(button))
            surface.beats.fireAll()
        }
        surface.layoutSubtreeIfNeeded()
        #expect(surface.tip?.told.name == "write")
        let laid = surface.counts.layouts
        tasks.remove(at: 0)
        #expect(button.surface == nil && surface.tip == nil)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.tip == nil, "\(surface.counts.layouts - laid) layouts after the change")
    }

    // SPEC 2: "`Hint()` shows what the control under the pointer, or the one with focus, will do." While
    // a command is off, the hint and the tooltip of its button say why. It goes off and on again under a pointer that
    // rests, by a change that no key press of this window made: both say what holds now, also where the button has
    // nothing to say while it can be used.
    @Test(arguments: ["takes the selected task off the list", ""])
    func theHintFollowsACommandThatGoesOffAndOnUnderThePointer(line: String) throws {
        let isSelected = Value(true)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.commands = CommandBook {
            [
                Command("task.remove", name: "remove", hint: line, offHint: "select a task first", when: isSelected) {}
            ]
        }
        surface.adopt(
            Column {
                Button(command: "task.remove")
                Hint()
            }.build())
        surface.layoutSubtreeIfNeeded()
        let hint = try find(HintNode.self, in: surface)
        surface.pointerMoved(to: middle(try find(ButtonNode.self, in: surface)))
        #expect(hint.shown.line == line)
        surface.beats.fireAll()
        for _ in 0..<2 {
            isSelected.value = false
            surface.layoutSubtreeIfNeeded()
            #expect(hint.shown == Told(name: "remove", key: nil, line: "select a task first"))
            #expect(surface.tip?.told.line == (line.isEmpty ? nil : "select a task first"))
            isSelected.value = true
            surface.layoutSubtreeIfNeeded()
            #expect(hint.shown.line == line && surface.tip?.told.line == (line.isEmpty ? nil : line))
        }
    }

    // SPEC 10: "The full text is in the tooltip and is what the screen reader speaks." A tooltip that shows has the
    // text its part has now, whether the pointer or the keyboard brought it, and goes once the text fits.
    @Test(arguments: [true, false]) func aTooltipThatShowsHasTheWordsItsTextHasNow(byKey: Bool) throws {
        let words = Value("the quick brown fox jumps 12")
        let surface = show { Text(words, selectable: true).smallest(width: 60).width(.fixed(60)) }
        let text = try find(TextNode.self, in: surface)
        if byKey {
            surface.keyPressed(.tab)
        } else {
            surface.pointerMoved(to: middle(text))
            surface.beats.fireAll()
        }
        #expect(surface.tip?.told.line == "the quick brown fox jumps 12")
        // As wide as the text before it, and then wider.
        for new in ["the quick brown fox jumps 13", "the quick brown fox jumps over the lazy dog"] {
            words.value = new
            surface.layoutSubtreeIfNeeded()
            let tip = try #require(surface.tip)
            #expect(tip.told.line == new && !tip.frame.isEmpty && surface.bounds.contains(tip.frame), "\(tip.frame)")
        }
        words.value = "fox"
        surface.layoutSubtreeIfNeeded()
        #expect(surface.tip == nil)
    }

    // CONTROLS, "Tooltip": "It goes when the pointer leaves or a key is pressed." What the key typed may be what the
    // text under the pointer shows: the tooltip does not come back for it.
    @Test func aTooltipThatAKeyEndedStaysAwayWhileItsTextChanges() throws {
        let words = Value("the quick brown fox jumps 12")
        let surface = show { Text(words).smallest(width: 60).width(.fixed(60)) }
        surface.pointerMoved(to: middle(try find(TextNode.self, in: surface)))
        surface.beats.fireAll()
        #expect(surface.tip != nil)
        surface.keyPressed(.command("j"))
        words.value = "the quick brown fox jumps 13"
        surface.layoutSubtreeIfNeeded()
        surface.beats.fireAll()
        #expect(surface.tip == nil)
    }

    // CONTROLS, "Tooltip": it shows "at once on keyboard focus". A key whose command passes a control on its way to a text
    // leaves no tooltip of the control over the text, nor over the window where it lets the focus go.
    @Test(arguments: [true, false]) func aTooltipOfTheKeyboardGoesWithTheFocus(toAText: Bool) throws {
        var act: @MainActor () -> Void = {}
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.commands = CommandBook { Self.commands() + [Command("read", name: "read", key: Key("j")) { act() }] }
        surface.adopt(
            Column {
                Button(command: "task.remove")
                Text("the text to read", selectable: true)
            }.build())
        surface.layoutSubtreeIfNeeded()
        let (button, text) = (try find(ButtonNode.self, in: surface), try find(TextNode.self, in: surface))
        act = {
            surface.focus(button)
            #expect(surface.tip?.told.name == "remove")
            surface.focus(toAText ? text : nil)
        }
        surface.keyPressed(Key("j"))
        #expect(surface.focused === (toAText ? text : nil))
        #expect(surface.tip == nil)
        // The one the pointer brought stays, whoever gets the focus.
        surface.pointerMoved(to: middle(button))
        surface.beats.fireAll()
        surface.focus(text)
        surface.focus(nil)
        #expect(surface.tip?.told.name == "remove")
    }

    // CONTROLS, "Tooltip": it shows "after the pointer rests". While a part is dragged no other part's tooltip comes,
    // whatever the drag moves to where the press was.
    @Test func noTooltipComesWhileAPartIsDragged() throws {
        let (level, words) = (Value(0.2), Value("a"))
        let surface = show {
            Slider("level", number: level)
            Text(words)
        }
        let slider = try find(SliderNode.self, in: surface)
        surface.pointerMoved(to: middle(slider))
        surface.pointerDown(at: middle(slider))
        slider.hintLine = "sets the level"
        words.value = "a longer one"
        surface.pointerDragged(to: CGPoint(x: slider.frame.midX + 40, y: slider.frame.midY))
        surface.layoutSubtreeIfNeeded()
        surface.beats.fireAll()
        #expect(surface.tip == nil)
        surface.pointerUp(at: middle(slider))
    }
}
