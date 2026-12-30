import AppKit
import Testing
import os

@testable import Mullion

// CONTROLS, "Inline message", "Empty state" and "Dialog"; SPEC 14, "Messages without toasts".

@MainActor @Suite struct Messages {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(@Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.adopt(Column(parts).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    private func bytes(_ token: Token<Color>) -> [UInt8] {
        let color = look.theme[token]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func pixel(_ surface: Surface, _ x: Double, _ y: Double) throws -> [UInt8] {
        surface.layoutSubtreeIfNeeded()
        let image = try #require(surface.picture())
        return try #require(Picture(image)).pixel(Int(x * 2), Int(y * 2))
    }

    private func click(_ surface: Surface, _ node: Node) {
        let middle = CGPoint(x: node.frame.midX, y: node.frame.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        surface.layoutSubtreeIfNeeded()
    }

    // "An outline in `color.line`, `color.warn` or `color.bad`; a mark and the kind as a word in bold; the
    // text; the next step at its end."
    @Test func anInlineMessageShowsItsKindItsTextAndTheNextStep() throws {
        var freed = 0
        let surface = show {
            Message(.note, "The project is saved every minute.")
            Message(.warning, "Two clips have no sound.")
            Message(.problem, "The disk is full.") { Link("Free up space") { freed += 1 } }
        }
        let messages = try #require(surface.root?.children.compactMap { $0 as? MessageNode })
        #expect(messages.map(\.kindShown) == ["note", "check", "problem"])
        for (message, color) in zip(messages, [Token<Color>.line, .warn, .bad]) {
            #expect(try pixel(surface, message.frame.minX, message.frame.minY) == bytes(color))
            #expect(Double(message.frame.width) == 400)
        }
        let link = try #require(find(LinkNode.self, in: messages[2]))
        #expect(link.frame.maxX > 300 && messages[2].frame.contains(link.frame))
        click(surface, link)
        #expect(freed == 1)
        // "Spoken: 'problem: export stopped, the disk is full. Free up space, link.'"
        #expect(messages[2].items.first?.name == "Problem: The disk is full.")
        #expect(messages[0].items.first?.name == "Note: The project is saved every minute.")
        #expect(messages[1].items.first?.name == "Check: Two clips have no sound.")
    }

    // "A mark and the kind as a word in bold; the text; the next step at its end": on one line. Where the next
    // step is taller than a line of text, the line stands in the middle of the outline, as the next step does.
    @Test func theTextOfAMessageStandsLevelWithItsNextStep() throws {
        let surface = show { Message(.warning, "Two clips have no sound.", dismissible: true) }
        let message = try #require(surface.root?.children.first as? MessageNode)
        let dismiss = try #require(find(ButtonNode.self, in: message))
        // The mark is a ring: the rows of the picture it colours have their middle where the button has its.
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let inside = Int(message.frame.minY * 2) + 4..<Int(message.frame.maxY * 2) - 4
        let marked = inside.filter { row in (8..<56).contains { picture.pixel($0, row) == bytes(.warn) } }
        let (first, last) = (try #require(marked.first), try #require(marked.last))
        let middle = Double(first + last + 1) / 4
        #expect(
            abs(middle - dismiss.frame.midY) <= 0.5,
            "the mark's middle is at \(middle), the button's at \(dismiss.frame.midY)")
    }

    // "The next step at its end. Where the text needs more lines beside it, the lower of the two ways is taken."
    @Test(arguments: [false, true]) func theNextStepGoesUnderTheTextWhereBothDoNotFit(dismissible: Bool) throws {
        let said = "1 file is missing from Movies, 3 clips wait for it."
        func shown(_ width: Double) throws -> (message: MessageNode, link: LinkNode, close: ButtonNode?) {
            let surface = Surface(look: look, size: CGSize(width: width, height: 400))
            surface.adopt(
                Column { Message(.warning, said, dismissible: dismissible) { Link("Find the files") {} } }.build())
            surface.layoutSubtreeIfNeeded()
            let message = try #require(find(MessageNode.self, in: surface.root))
            return (
                message, try #require(find(LinkNode.self, in: message)), find(ButtonNode.self, in: message)
            )
        }
        let line = look.theme.lineHeight()
        let wide = try shown(900)
        #expect(wide.link.frame.midX > 700 && abs(wide.link.frame.midY - wide.message.frame.midY) <= 0.5)
        // At 320 a third line beside the link alone is lower than two lines with the link under them.
        if !dismissible {
            let (message, link, _) = try shown(320)
            #expect(Double(message.frame.height) == 3 * line + 2 * look.theme[.space3] && link.frame.minX > 160)
        }
        for width in dismissible ? [220.0, 260, 320] : [220, 260] {
            let (message, link, close) = try shown(width)
            #expect(link.frame.width == link.request.wanted.width, "the link is whole at \(width)")
            #expect(message.frame.contains(link.frame) && link.frame.minX < 80)
            #expect(link.frame.minY >= message.frame.minY + 2 * line, "it is under the words at \(width)")
            if let close {
                #expect(close.frame.maxX > width - 20 && !close.frame.intersects(link.frame))
            }
        }
    }

    // "Where the text needs more lines beside it, the lower of the two ways is taken: at the end, or under the text."
    @Test func theNextStepStaysAtTheEndWhereOneMoreLineIsLowerThanARowOfButtons() throws {
        func shown(_ width: Double) throws -> (message: MessageNode, buttons: [ButtonNode]) {
            let surface = Surface(look: look, size: CGSize(width: width, height: 400))
            surface.adopt(
                Column {
                    Message(.note, "Keep the crop as it is now?") {
                        Button(icon: .add, name: "Keep") {}
                        Button(icon: .close, name: "Leave") {}
                    }
                }.build())
            surface.layoutSubtreeIfNeeded()
            func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
            let message = try #require(find(MessageNode.self, in: surface.root))
            return (message, all(message).compactMap { $0 as? ButtonNode })
        }
        let (line, theme) = (look.theme.lineHeight(), look.theme)
        var ways: Set<String> = []
        for width in stride(from: 150.0, through: 500, by: 10) {
            let (message, buttons) = try shown(width)
            let isUnder = buttons.allSatisfy { $0.frame.minX < width / 2 }
            ways.insert(isUnder ? "under" : "beside")
            // Whichever way it is, a row of the buttons under one line less is no lower.
            let height = Double(message.frame.height)
            let lines = ((height - 2 * theme[.space3] - (isUnder ? theme[.sizeTarget] : 0)) / line).rounded()
            if !isUnder, lines > 1 {
                #expect(height <= (lines - 1) * line + 2 * theme[.space3] + theme[.sizeTarget], "at \(width)")
            }
            #expect(buttons.allSatisfy { message.frame.contains($0.frame) }, "at \(width)")
        }
        #expect(ways == ["under", "beside"])
        // 237 points, as in a viewer: two lines with the buttons at their end.
        let (message, buttons) = try shown(237)
        #expect(Double(message.frame.height) == 2 * line + 2 * theme[.space3])
        #expect(buttons.allSatisfy { $0.frame.minX > 150 })
    }

    // "Given a value, it follows it: while the value is empty the message is not there and takes no room", nor a gap.
    @Test func aMessageThatSaysNothingLeavesNoGap() throws {
        let (trouble, after) = (Value(""), Button("after") {})
        let surface = show {
            for _ in 0..<3 { Message(.warning, trouble, dismissible: true) }
            after
        }
        let button = try #require(surface.root?.children.last)
        let top = button.frame.minY
        #expect(top == surface.root?.frame.minY)
        trouble.value = "The disk is full."
        surface.layoutSubtreeIfNeeded()
        #expect(button.frame.minY > top)
        trouble.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(button.frame.minY == top)
    }

    // "It stays until its cause is gone or the user dismisses it. It never disappears on a timer."
    // "Announced when it appears."
    @Test func aMessageStaysUntilItsCauseIsGoneOrItIsDismissed() throws {
        let text = Value("")
        let surface = show {
            Message(.problem, text, dismissible: true) { Link("Free up space") {} }
            Button("under") {}
        }
        let message = try #require(find(MessageNode.self, in: surface.root))
        // No cause, no message: it takes no room and holds nothing.
        #expect(message.frame.height == 0 && message.children.isEmpty && message.items.isEmpty)
        text.value = "Export stopped, the disk is full."
        surface.layoutSubtreeIfNeeded()
        #expect(message.frame.height > 0 && surface.said == "Problem: Export stopped, the disk is full.")
        #expect(surface.beats.count == 0)
        let dismiss = try #require(find(ButtonNode.self, in: message))
        #expect(dismiss.items.first?.name == "Dismiss")
        click(surface, dismiss)
        #expect(message.frame.height == 0 && message.children.isEmpty)
        // The same cause is not shown again; another one is.
        text.value = "Export stopped, the disk is full."
        surface.layoutSubtreeIfNeeded()
        #expect(message.frame.height == 0)
        text.value = "Export stopped, the folder is gone."
        surface.layoutSubtreeIfNeeded()
        #expect(message.frame.height > 0)
        text.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(message.frame.height == 0)
        // Without `dismissible` it has no such button.
        let fixed = show { Message(.note, "Saved.") }
        #expect(find(ButtonNode.self, in: fixed.root) == nil)
    }

    // "A dashed outline, one bold line that says what is missing, one line that says what to do, and the
    // button that does it."
    // "Both texts wrap in a narrow area" (CONTROLS, "Empty state"). SPEC 5: "Nothing ever overlaps or is cut without a way
    // to reach it": the button is whole at the smallest width, which is the same whatever the two texts say.
    @Test func theTextsOfAnEmptyStateWrapAtItsWidthAndNeverWidenIt() throws {
        let long = String(repeating: "abcdefgh ", count: 12)
        func shown(_ missing: String, _ toDo: String) -> Surface {
            show { EmptyState(missing, toDo) { Button("Add clips") {} } }
        }
        let (short, wide) = (shown("No clips", "Add some."), shown(long, long))
        let least = short.request().least
        #expect(wide.request().least.width == least.width)
        for width in [400, least.width.rounded(.up)] {
            wide.setFrameSize(CGSize(width: width, height: 2000))
            wide.layoutSubtreeIfNeeded()
            let empty = try #require(find(EmptyStateNode.self, in: wide.root))
            let button = try #require(find(ButtonNode.self, in: empty))
            let lines = try #require(empty.children.first)
            #expect(button.frame.width == button.request.wanted.width && empty.frame.contains(button.frame))
            for text in lines.children.dropLast() {
                #expect(!text.frame.isEmpty && empty.frame.contains(text.frame), "\(text.frame) in \(empty.frame)")
                let rows = try #require(text as? TextNode).rows
                #expect(rows.count > 1 && !rows.contains { $0.contains(Words.cutMark) })
                #expect(text.told(at: .zero) == nil && text.frame.maxY <= button.frame.minY)
            }
            // Each line stands in the middle of the area: the ink of the first ones keeps the same room at both sides.
            #expect(abs(lines.frame.midX - empty.frame.midX) <= 1)
        }
        // Where they fit they are whole.
        let empty = try #require(find(EmptyStateNode.self, in: short.root)?.children.first)
        #expect(empty.children.dropLast().allSatisfy { $0.told(at: .zero) == nil })
    }

    @Test func anEmptyStateSaysWhatIsMissingAndWhatToDo() throws {
        var added = 0
        let surface = show {
            EmptyState("No clips yet", "Add video files to start.") { Button("Add clips") { added += 1 } }
        }
        let empty = try #require(find(EmptyStateNode.self, in: surface.root))
        // It fills the area it stands for.
        #expect(empty.frame == CGRect(x: 0, y: 0, width: 400, height: 300))
        #expect(try pixel(surface, 0, 0) == bytes(.edge))
        // Dashed: along the top edge there are gaps.
        let top = try (0..<200).map { try pixel(surface, Double($0), 0) }
        #expect(top.contains(bytes(.edge)) && top.contains { $0 != bytes(.edge) })
        func all(_ node: Node) -> [TextNode] { ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(all) }
        let texts = all(empty).filter { !($0.parent is ButtonNode) }
        #expect(empty.items.isEmpty && texts.map(\.written) == ["No clips yet", "Add video files to start."])
        #expect(texts.map(\.bold) == [true, false])
        let button = try #require(find(ButtonNode.self, in: empty))
        // What it holds stands in the middle.
        #expect(abs(button.frame.midX - 200) < 1)
        click(surface, button)
        #expect(added == 1)
        // "The outline turns to `color.accent` while something is dragged over."
        empty.isTarget = true
        #expect(try pixel(surface, 0, 0) == bytes(.accent))
    }

    // "The window behind ... takes no input until the dialog closes": the dialog stays until it is answered,
    // also when the part that had the keyboard leaves the window meanwhile, as in an area that folds for want
    // of room. The keyboard then has no part to go back to.
    @Test func aDialogStaysWhenThePartThatHadTheKeyboardLeaves() throws {
        let shown = Value(false)
        let surface = show {
            Split {
                Area("side", smallest: 150, folds: true) { Button("behind") {} }
                Area("main") {
                    Text("report")
                    Dialog("Send the report?", body: "It goes to everyone.", safe: "Keep", act: "Send", shown: shown) {}
                }
            }
        }
        let behind = try #require(find(ButtonNode.self, in: surface.root))
        surface.focus(behind)
        surface.answer { shown.value = true }
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is DialogNode)
        surface.setFrameSize(CGSize(width: 140, height: 300))
        surface.layoutSubtreeIfNeeded()
        #expect(behind.surface == nil)
        #expect(surface.overlay is DialogNode && shown.value)
        surface.keyPressed(.escape)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay == nil && !shown.value && surface.focused == nil)
    }

    // "In a panel that is folded, hidden or behind another tab … it opens too: over the window whose key or press asked."
    @Test(arguments: ["folded", "hidden", "behind", "elsewhere"])
    func aDialogOpensWhosePlaceDoesNotShow(where place: String) throws {
        let shown = Value(false)
        var sent = 0
        func dialog() -> Dialog {
            Dialog("Send the report?", body: "It goes to everyone.", safe: "Keep", act: "Send", shown: shown) {
                sent += 1
            }
        }
        let surface = Surface(look: look, size: CGSize(width: 500, height: 300))
        surface.commands = CommandBook { [] }
        let window = Window("app") {
            Workspaces {
                Workspace("edit") {
                    Split {
                        Panel("main") { Button("behind") {} }
                        Tabs {
                            Panel("front") { Text("report") }
                            Panel("back") { if place == "behind" { dialog() } }
                        }
                        Panel("side", folded: Value(true)) { if place == "folded" { dialog() } }
                        Panel("away", hidden: true) { Column { if place == "hidden" { dialog() } } }
                    }
                }
                Workspace("export") { Panel("list") { if place == "elsewhere" { dialog() } } }
            }
        }
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        #expect(find(DialogOpener.self, in: surface.root) == nil)
        let behind = try #require(find(ButtonNode.self, in: surface.desk))
        surface.focus(behind)
        surface.answer { shown.value = true }
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is DialogNode && shown.value)
        surface.keyPressed(.escape)
        #expect(surface.overlay == nil && !shown.value && surface.focused === behind && sent == 0)
        surface.answer { shown.value = true }
        surface.keyPressed(.return)
        #expect(surface.overlay == nil && !shown.value && sent == 1)
        // The app takes it back, and one that was taken back before the press was over never opens.
        surface.answer { shown.value = true }
        #expect(surface.overlay is DialogNode)
        shown.value = false
        #expect(surface.overlay == nil)
        surface.answer {
            shown.value = true
            shown.value = false
        }
        #expect(surface.overlay == nil)
    }

    // An app may write the same dialog in several places: one opens, that of the place that shows where there is one.
    @Test func aDialogWrittenInSeveralPlacesOpensOnce() throws {
        let shown = Value(false)
        var sent = 0
        func dialog() -> Dialog {
            Dialog("Send the report?", body: "It goes to everyone.", safe: "Keep", act: "Send", shown: shown) {
                sent += 1
            }
        }
        let surface = show {
            Panel("one", folded: Value(true)) { dialog() }
            Panel("two", folded: Value(true)) { dialog() }
        }
        surface.answer { shown.value = true }
        #expect(surface.overlay is DialogNode)
        surface.keyPressed(.return)
        #expect(surface.overlay == nil && !shown.value && sent == 1)
        let other = show {
            Panel("one", folded: Value(true)) { dialog() }
            Panel("two") { dialog() }
        }
        other.answer { shown.value = true }
        let opened = try #require(other.overlay as? DialogNode)
        #expect(other.overlayOwner is DialogOpener && surface.overlay == nil)
        other.layoutSubtreeIfNeeded()
        #expect(other.overlay === opened)
        other.keyPressed(.return)
        #expect(other.overlay == nil && !shown.value && sent == 2)
    }

    // "Use it for one thing only: a choice that cannot be undone." "Buttons at the end: the safe one first,
    // the acting one as the main button, named by what it does." "Escape is the safe choice. Return is the main
    // button, except where it destroys something." "Tab stays inside the dialog." "The window behind is
    // dimmed and takes no input until the dialog closes. Focus returns to where it was."
    @Test func aDialogAsksOneQuestionOverItsWindow() throws {
        let shown = Value(false)
        var (sent, pressed) = (0, 0)
        let surface = show {
            Button("behind") { pressed += 1 }
            Text("\u{2588}\u{2588}\u{2588}\u{2588}")
            Dialog(
                "Send the report?", body: "It goes to everyone on the list.", safe: "Keep", act: "Send", shown: shown
            ) {
                sent += 1
            }
        }
        let behind = try #require(find(ButtonNode.self, in: surface.root))
        let block = try #require(find(TextNode.self, in: surface.root))
        #expect(surface.overlay == nil)
        #expect(try pixel(surface, block.frame.minX + 4, block.frame.midY) == bytes(.ink))
        surface.focus(behind)
        surface.answer { shown.value = true }
        surface.layoutSubtreeIfNeeded()
        let dialog = try #require(surface.overlay as? DialogNode)
        #expect(surface.said == "Send the report?, Dialog, It goes to everyone on the list.")
        // "Spoken: 'delete 3 saved elements? dialog', then the body." It is one thing to a screen reader, named
        // by its question, and what is in it is told inside it. The question is not told a second time.
        let told = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(told.map { $0.accessibilitySubrole() } == [.dialog])
        #expect(told.first?.accessibilityLabel() == "Send the report?")
        let inside = (told.first?.accessibilityChildren() as? [NSAccessibilityElement]) ?? []
        #expect(inside.map { $0.accessibilityLabel() } == ["It goes to everyone on the list.", "Keep", "Send"])
        #expect(inside.allSatisfy { $0.accessibilityParent() as? NSAccessibilityElement === told.first })
        #expect((told.first as? ItemElement)?.box == dialog.frame)
        // In the middle of the window, on `color.raised`, and the window behind is dimmed.
        #expect(abs(dialog.frame.midX - 200) < 1 && abs(dialog.frame.midY - 150) < 1)
        #expect(try pixel(surface, dialog.frame.minX + 3, dialog.frame.minY + 3) == bytes(.raised))
        #expect(try pixel(surface, block.frame.minX + 4, block.frame.midY) == bytes(.off))
        // The safe button first, the acting one as the main button.
        let buttons = try #require(
            find(LineNode.self, in: dialog)?.children.last?.children.compactMap { $0 as? ButtonNode })
        #expect(buttons.map { $0.items.first?.name ?? "" } == ["Keep", "Send"])
        // "A title that asks the question. A body in `font.prose` that says what will happen … the acting one
        // as the main button."
        #expect(buttons.map(\.isMain) == [false, true])
        func texts(_ node: Node) -> [TextNode] {
            ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(texts)
        }
        let said = texts(dialog).filter { $0.written == "Send the report?" || $0.written.hasPrefix("It goes") }
        #expect(said.map(\.face) == [.mono, .prose] && said.first?.size == .textTitle && said.first?.bold == true)
        // Escape presses the safe button: the button shows the key, so nobody has to try it to know.
        #expect(buttons[0].shownKey == .escape && buttons[1].shownKey == nil)
        #expect(buttons[0].frame.maxX < buttons[1].frame.minX)
        // The window behind takes no input.
        click(surface, behind)
        #expect(pressed == 0 && surface.overlay === dialog)
        // The keyboard starts on the safe button, and tab stays inside.
        #expect(surface.focused === buttons[0])
        surface.keyPressed(.tab)
        #expect(surface.focused === buttons[1])
        surface.keyPressed(.tab)
        #expect(surface.focused === buttons[0])
        // Escape is the safe choice: nothing is done, and the focus is back where it was.
        surface.keyPressed(.escape)
        #expect(surface.overlay == nil && sent == 0 && !shown.value && surface.focused === behind)
        #expect(try pixel(surface, block.frame.minX + 4, block.frame.midY) == bytes(.ink))
        // Return is the main button.
        surface.answer { shown.value = true }
        surface.keyPressed(.return)
        #expect(surface.overlay == nil && sent == 1 && !shown.value)
        // A press on a button does what its name says.
        surface.answer { shown.value = true }
        surface.layoutSubtreeIfNeeded()
        let again = try #require(surface.overlay as? DialogNode)
        click(surface, try #require(find(ButtonNode.self, in: again)))
        #expect(surface.overlay == nil && sent == 1)
        // A press on the dialog's own text leaves the keyboard on the safe button.
        surface.answer { shown.value = true }
        surface.layoutSubtreeIfNeeded()
        let third = try #require(surface.overlay as? DialogNode)
        let title = try #require(find(TextNode.self, in: third))
        click(surface, title)
        #expect(surface.focused === third.buttons.first)
        // The app can take it away itself.
        shown.value = false
        #expect(surface.overlay == nil && surface.focused === behind)
    }

    // "The window behind is dimmed": every mark of it, a link's underline too, and a control that is off is
    // no brighter behind a dialog than before it.
    @Test func behindADialogALinksUnderlineIsDimmedAndAControlThatIsOffIsNoBrighter() throws {
        let shown = Value(false)
        let surface = show {
            Button("off", when: Value(false)) {}
            Button("on") {}
            Link("Free up space") {}
            Dialog("Send the report?", body: "It goes to everyone.", safe: "Keep", act: "Send", shown: shown) {}
        }
        let buttons = try #require(surface.root?.children.compactMap { $0 as? ButtonNode })
        let link = try #require(find(LinkNode.self, in: surface.root))
        let under = link.frame.minY + link.ringBox.maxY - look.theme[.space1]
        func seen() throws -> [[UInt8]] {
            try buttons.map { try pixel(surface, $0.frame.minX, $0.frame.minY + $0.ringBox.minY) }
                + [try pixel(surface, link.frame.minX + 2, under)]
        }
        #expect(try seen() == [bytes(.line), bytes(.edge), bytes(.ink)])
        surface.answer { shown.value = true }
        #expect(try seen() == [bytes(.line), bytes(.edge), bytes(.off)])
    }

    @Test func aDialogThatDestroysIsNotAnsweredByReturnAlone() throws {
        let shown = Value(false)
        var deleted = 0
        let surface = show {
            Dialog(
                "Delete 3 saved elements?", body: "They cannot be brought back.", safe: "Keep", act: "Delete",
                destroys: true, shown: shown
            ) { deleted += 1 }
        }
        surface.answer { shown.value = true }
        #expect(surface.overlay is DialogNode)
        // Return presses the button the keyboard is on, which is the safe one.
        surface.keyPressed(.return)
        #expect(deleted == 0 && surface.overlay == nil && !shown.value)
        // "The main button must be reached and pressed on purpose."
        surface.answer { shown.value = true }
        surface.keyPressed(.tab)
        surface.keyPressed(.return)
        #expect(deleted == 1 && surface.overlay == nil && !shown.value)
    }

    // The default button is "the button that return presses" (the test driver's doc). Where the choice destroys
    // something, return presses the button the keyboard is on: the acting one is no default button. Where it does
    // not, the acting one is.
    @Test(arguments: [true, false]) func theActingButtonIsTheDefaultOnlyWhereReturnPressesIt(destroys: Bool) throws {
        let shown = Value(false)
        let surface = show {
            Dialog(
                "Delete 3 saved elements?", body: "They cannot be brought back.", safe: "Keep", act: "Delete",
                destroys: destroys, shown: shown
            ) {}
        }
        surface.answer { shown.value = true }
        let dialog = try #require(surface.overlay as? DialogNode)
        #expect(dialog.buttons.map { $0.items.first?.isDefault == true } == [false, !destroys])
    }

    // "The window behind … takes no input until the dialog closes": from the menu bar and by a key neither.
    @Test func noCommandOfTheWindowRunsWhileADialogIsOpen() throws {
        let shown = Value(false)
        var ran = 0
        let commands: @MainActor () -> [Command] = {
            [
                Command("clip.split", name: "split", key: Key("k")) { ran += 1 },
                Command("clip.name", name: "name", key: Key("n")) { shown.value.toggle() },
            ]
        }
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = CommandBook(commands)
        surface.adopt(
            Column { Dialog("Send?", body: "It goes out.", safe: "Keep", act: "Send", shown: shown) {} }.build())
        surface.answer { shown.value = true }
        #expect(surface.overlay is DialogNode)
        #expect(surface.commands?.run("clip.split", on: surface) == false && ran == 0)
        surface.keyPressed(Key("k"))
        #expect(ran == 0 && surface.overlay is DialogNode)
        // Undo, redo and close, which the menu bar sends down the system's own chain, neither.
        for id in [Standard.undo, Standard.redo, Standard.close, Standard.quit] {
            #expect(surface.commands?.run(id, on: surface) == false)
        }
        let undo = NSMenuItem(title: "Undo", action: #selector(Surface.undo(_:)), keyEquivalent: "")
        #expect(!surface.validateUserInterfaceItem(undo))
        surface.keyPressed(.escape)
        #expect(surface.commands?.run("clip.split", on: surface) == true && ran == 1)
    }

    // SPEC 14: "Each appears only after the user's pointer or key." A dialog opens while a press, a key or
    // a command of the user's is handled. A value that turns true at any other moment opens nothing: that is
    // a mistake of the app, said as one, and the value reads false again.
    @Test func aDialogOpensOnlyAfterTheUsersPointerOrKey() throws {
        let shown = Value(false)
        let heard = OSAllocatedUnfairLock(initialState: [String]())
        let commands: @MainActor () -> [Command] = {
            [Command("clip.clear", name: "clear", key: Key("k")) { shown.value = true }]
        }
        func app(_ shown: Value<Bool>) -> Surface {
            let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
            surface.commands = CommandBook(commands)
            surface.adopt(
                Column {
                    Button("ask") { shown.value = true }
                    Dialog("Clear?", body: "Every clip goes.", safe: "Keep", act: "Clear", shown: shown) {}
                }.build())
            surface.layoutSubtreeIfNeeded()
            return surface
        }
        let surface = app(shown)
        let hear: @Sendable (String) -> Void = { text in heard.withLock { $0.append(text) } }
        // No press and no key: nothing opens.
        Mistake.$heard.withValue(hear, operation: { shown.value = true })
        #expect(surface.overlay == nil && !shown.value && heard.withLock { $0 } == [Words.dialogUnasked])
        // A press on a button.
        click(surface, try #require(find(ButtonNode.self, in: surface.root)))
        #expect(surface.overlay is DialogNode && shown.value)
        surface.keyPressed(.escape)
        // The key of a command.
        surface.keyPressed(Key("k"))
        #expect(surface.overlay is DialogNode)
        surface.keyPressed(.escape)
        // A command run from the menu bar or from command search.
        #expect(surface.commands?.run("clip.clear", on: surface) == true && surface.overlay is DialogNode)
        surface.keyPressed(.escape)
        #expect(surface.overlay == nil && !shown.value)
        // A value that reads true when its window opens shows nothing either.
        let early = Value(true)
        let opened = Mistake.$heard.withValue(hear, operation: { app(early) })
        #expect(opened.overlay == nil && !early.value && heard.withLock { $0.count } == 2)
    }

    // A dialog is 14 targets wide and command search 20, or as wide as the window leaves them: a list beside other
    // parts, in a side bar, is no limit to what lies over the window.
    @Test func whatLiesOverAWindowIsNotHeldToTheWidthOfAListInIt() throws {
        let (asks, target) = (Value(false), look.theme[.sizeTarget])
        let surface = Surface(look: look, size: CGSize(width: 900, height: 400))
        surface.commands = CommandBook { [Command("task.add", name: "Add task") {}] }
        surface.adopt(
            Column {
                List(ListValue(["title", "label"]), selected: Value<Int?>(nil), named: "Kinds") { Text($0) }.width(
                    .fixed(200))
                Dialog("Remove it?", body: "It is gone then.", safe: "Keep", act: "Remove", shown: asks) {}
            }.build())
        surface.layoutSubtreeIfNeeded()
        #expect(find(RowsNode.self, in: surface.root)?.frame.width == 200)
        surface.answer { asks.value = true }
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is DialogNode && surface.overlay?.frame.width == 14 * target)
        asks.value = false
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is CommandSearchNode && surface.overlay?.frame.width == 20 * target)
    }
}
