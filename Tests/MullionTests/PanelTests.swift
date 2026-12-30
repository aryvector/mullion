import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Panel"; SPEC 8, "Panels and workspaces".

@MainActor @Suite struct Panels {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(@Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = CommandBook { [] }
        surface.adopt(Column(parts).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    private func click(_ surface: Surface, at point: CGPoint) {
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
    }

    private func arrow(_ panel: PanelNode) -> CGRect {
        panel.head.arrowBox.offsetBy(dx: panel.head.frame.minX, dy: panel.head.frame.minY)
    }

    // "The panel title bar, from its start to its end: the fold arrow, the title, a count or note, free
    // room, the panel's own actions." "Title bar: `size.head` tall."
    @Test func aPanelHasItsArrowItsTitleItsCountAndItsActionsInATitleBar() throws {
        var added = 0
        let surface = show {
            Panel("kinds", count: Value(3)) {
                Text("window")
            } actions: {
                Button("Add") { added += 1 }
            }
        }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        let head = panel.head
        #expect(Double(head.frame.height) == look.theme[.sizeHead])
        #expect(head.frame.minY == panel.frame.minY && Double(head.frame.width) == 400)
        // The arrow comes first, and is a target of 24 points at least.
        #expect(arrow(panel).minX == 0 && arrow(panel).width >= 24 && arrow(panel).height >= 24)
        #expect(head.afterTitle(look) == "3")
        let button = try #require(find(ButtonNode.self, in: panel))
        #expect(head.frame.contains(button.frame) && button.frame.maxX > 350)
        click(surface, at: CGPoint(x: button.frame.midX, y: button.frame.midY))
        #expect(added == 1 && !panel.isFolded)
        let text = try #require(find(TextNode.self, in: panel.body))
        #expect(text.frame.minY >= head.frame.maxY)
    }

    // "Actions in a `Row(wraps: true)` go on in lines under the first where the bar is too narrow; the title, the tabs and what
    // leads stay in the first."
    @Test(arguments: [false, true], [false, true]) func actionsGoOnInALineUnderTheFirst(stacked: Bool, mirrored: Bool)
        throws
    {
        @Parts func actions() -> [any Part] {
            Row(gap: .space2, wraps: true) {
                Button("Add a marker", style: .bare) {}
                Button("Remove it", style: .bare) {}
                Button("Fit to the window", style: .bare) {}
            }
        }
        func show(_ wide: Double) throws -> (surface: Surface, panel: PanelNode, buttons: [ButtonNode]) {
            let surface = Surface(look: look, size: CGSize(width: wide, height: 300))
            surface.mirrored = mirrored
            surface.commands = CommandBook { [] }
            if stacked {
                let window = Window("app") {
                    Tabs {
                        Panel("timeline") {
                            Text("clips")
                        } actions: {
                            for part in actions() { part }
                        }
                        Panel("map") { Text("world") }
                    }
                }
                surface.adopt(Chrome.node(for: window))
            } else {
                surface.adopt(
                    Column {
                        Panel("timeline", count: Value(3)) {
                            Text("clips")
                        } actions: {
                            for part in actions() { part }
                        }
                    }
                    .build())
            }
            surface.layoutSubtreeIfNeeded()
            let panel = try #require(find(PanelNode.self, in: surface.root))
            func all(_ node: Node) -> [ButtonNode] {
                ((node as? ButtonNode).map { [$0] } ?? []) + node.children.flatMap(all)
            }
            return (surface, panel, all(panel))
        }
        let head = look.theme[.sizeHead]
        let (_, one, _) = try show(900)
        #expect(Double(one.bar.frame.height) == head)
        let (surface, panel, buttons) = try show(stacked ? 380 : 330)
        #expect(Double(panel.bar.frame.height) > head && Double(panel.bar.line) == head && buttons.count == 3)
        #expect(Set(buttons.map(\.frame.minY)).count > 1, "they stand in several lines")
        #expect(buttons.allSatisfy { panel.bar.frame.insetBy(dx: -0.5, dy: -0.5).contains($0.frame) })
        for (place, button) in buttons.enumerated() {
            #expect(buttons[..<place].allSatisfy { !$0.frame.intersects(button.frame) })
            #expect(button.frame.width >= button.request.wanted.width - 1, "none is cut")
        }
        // The arrow and the names are where they are in a bar of one line, and the parts of the panel start under the bar.
        #expect(panel.bar.arrowBox == one.bar.arrowBox)
        let first = try #require(buttons.first)
        #expect(abs(first.frame.midY - panel.bar.frame.minY - head / 2) <= 1)
        let text = try #require(find(TextNode.self, in: panel.body))
        #expect(text.frame.minY >= panel.bar.frame.maxY)
        if let bar = panel.bar as? TabBarNode {
            #expect(bar.boxes.filter { !$0.isNull }.allSatisfy { Double($0.height) == head })
        }
        // As wide as the widest of them beside the title, and no wider.
        #expect(panel.request.least.width < one.request.wanted.width - 100)
        // Folded, the bar stays as it is.
        panel.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(Double(panel.bar.frame.height) > head)
    }

    // CONTROLS, "Panel": "`leading` (parts after the title and its count or note)".
    @Test(arguments: [false, true]) func leadingPartsFollowTheNote(mirrored: Bool) throws {
        let note = Value("04:54")
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.mirrored = mirrored
        surface.commands = CommandBook { [] }
        var pressed = 0
        surface.adopt(
            Column {
                Panel("timeline", note: note) {
                    Text("tracks")
                } leading: {
                    Button("simple") { pressed += 1 }
                    Button("full") {}
                } actions: {
                    Button("fit") {}
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        func buttons(_ node: Node) -> [ButtonNode] {
            ((node as? ButtonNode).map { [$0] } ?? []) + node.children.flatMap(buttons)
        }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        let all = buttons(panel)
        #expect(all.map { $0.items.first?.name } == ["simple", "full", "fit"], "read after the title, in this order")
        func start(_ node: Node) -> Double { mirrored ? 600 - node.frame.maxX : node.frame.minX }
        let first = start(all[0])
        #expect(first == panel.bar.ledAt && all.allSatisfy { panel.head.frame.contains($0.frame) })
        #expect(first < 200 && start(all[2]) > 500, "the free room is between them and the actions")
        click(surface, at: CGPoint(x: all[0].frame.midX, y: all[0].frame.midY))
        #expect(pressed == 1 && !panel.isFolded)
        // A longer note moves them on. One that has no room is cut, and they keep theirs.
        note.value = "01:04:54"
        surface.layoutSubtreeIfNeeded()
        let moved = start(all[0])
        #expect(moved > first)
        note.value = String(repeating: "long ", count: 60)
        surface.layoutSubtreeIfNeeded()
        #expect(all[0].frame.width == all[0].request.wanted.width && start(all[1]) + all[1].frame.width < start(all[2]))
        _ = surface.picture()
        #expect(panel.head.cutNote.map { $0.maxX <= start(all[0]) } == true)
        // Its smallest width has room for all of them and the title.
        note.value = ""
        let least = surface.request().least.width
        surface.setFrameSize(CGSize(width: least, height: 300))
        surface.layoutSubtreeIfNeeded()
        #expect(buttons(panel).allSatisfy { $0.frame.width == $0.request.wanted.width })
        #expect(all[1].frame.intersects(all[2].frame) == false)
    }

    // "s…" says less than an empty place: a note with room for a few letters is in the title's tooltip alone.
    @Test(arguments: [false, true]) func aNoteWithRoomForAFewLettersIsNotDrawn(stacked: Bool) throws {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 300))
        surface.commands = CommandBook { [] }
        let note = "for the days before"
        let source = Panel("source", note: Value(note)) { Text("a") }
        let stack = Tabs {
            source
            Panel("script") { Text("b") }
        }
        surface.adopt((stacked ? stack as any Part : source).build())
        surface.layoutSubtreeIfNeeded()
        let bar = try #require(find(PanelNode.self, in: surface.root)).bar
        let title = CGPoint(x: bar.arrowBox.maxX + 10, y: 10)
        var (cut, left) = (false, false)
        for width in stride(from: 700.0, through: 100, by: -5) {
            surface.setFrameSize(CGSize(width: width, height: 300))
            surface.layoutSubtreeIfNeeded()
            _ = surface.picture()
            let told = try #require(bar.told(at: title) ?? Told(name: "source", key: nil, line: ""))
            if bar.leavesNoteOut {
                #expect(told.name == "source, " + note && bar.cutNote == nil)
            } else {
                #expect(told.name == "source" && !left, "it does not come back in a narrower bar")
            }
            (cut, left) = (cut || bar.cutNote != nil, left || bar.leavesNoteOut)
        }
        #expect(cut && left)
        #expect(bar.worth("for d…", of: note).isEmpty && bar.worth("for the…", of: note) == "for the…")
        #expect(bar.worth("two", of: "two") == "two")
    }

    // Editor's finding 179: "10 steps · 9…" says less than "10 steps". The last parts of a note go one by one.
    @Test(arguments: [false, true]) func aNoteLosesItsLastPartsBeforeItsLetters(stacked: Bool) throws {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 300))
        surface.commands = CommandBook { [] }
        let source = Panel("history", note: Value("10 steps · 9 kb · saved")) { Text("a") }
        let stack = Tabs {
            source
            Panel("notes") { Text("b") }
        }
        surface.adopt((stacked ? stack as any Part : source).build())
        surface.layoutSubtreeIfNeeded()
        let bar = try #require(find(PanelNode.self, in: surface.root)).bar
        var shown: [String] = []
        for room in 0...30 {
            // Each letter is one wide.
            let now = bar.fittedNote("10 steps · 9 kb · saved") {
                $0.count <= room ? $0 : String($0.prefix(max(room - 1, 0))) + "…"
            }
            if shown.last != now { shown.append(now) }
        }
        #expect(shown == ["", "10 ste…", "10 steps", "10 steps · 9 kb", "10 steps · 9 kb · saved"])
        // What was left out is in the tooltip of the note, as what is cut.
        for width in stride(from: 700.0, through: 100, by: -5) where bar.cutNote == nil && !bar.leavesNoteOut {
            surface.setFrameSize(CGSize(width: width, height: 300))
            surface.layoutSubtreeIfNeeded()
            _ = surface.picture()
        }
        let cut = try #require(bar.cutNote)
        #expect(bar.told(at: CGPoint(x: cut.midX, y: 10))?.line == "10 steps · 9 kb · saved")
    }

    // Editor's finding 180: a slider that fills gives its room to the names, down to its least width, and never lies over
    // them as an open search field does.
    @Test(arguments: [false, true]) func anActionThatFillsGivesWayToTheNames(stacked: Bool) throws {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 300))
        surface.commands = CommandBook { [] }
        let timeline = Panel("timeline") {
            Text("a")
        } actions: {
            Button("one") {}
            Slider("Zoom", number: Value(0.5)).width(.fill).largest(width: 172)
        }
        let stack = Tabs {
            timeline
            Panel("mixer") { Text("b") }
        }
        surface.adopt((stacked ? stack as any Part : timeline).build())
        surface.layoutSubtreeIfNeeded()
        let panel = try #require(find(PanelNode.self, in: surface.root))
        let slider = try #require(find(SliderNode.self, in: surface.root))
        let button = try #require(find(ButtonNode.self, in: surface.root))
        let (wanted, least) = (slider.request.wanted.width, slider.request.least.width)
        #expect(slider.frame.width == wanted && least < wanted)
        /// How wide the name in front is drawn.
        func name() -> Double {
            (panel.bar as? TabBarNode)?.boxes.first.map { Double($0.width) }
                ?? Double(panel.frame.width) - panel.bar.taken - panel.bar.arrowBox.maxX
        }
        let whole = stacked ? name() : Double(panel.bar.request.least.width) - panel.bar.arrowBox.maxX
        var widths: Set<Double> = []
        for width in stride(from: 700.0, through: Double(panel.request.least.width), by: -5) {
            surface.setFrameSize(CGSize(width: width, height: 300))
            surface.layoutSubtreeIfNeeded()
            widths.insert(slider.frame.width)
            #expect(slider.frame.width >= least && button.frame.width == button.request.wanted.width)
            #expect(name() >= whole || slider.frame.width == least, "\(width)")
            #expect(panel.bar.covered == 0 && panel.frame.contains(slider.frame))
        }
        #expect(widths.min() == least && widths.count > 5)
    }

    // Editor's finding 181: at its least width a stack still shows the start of the name in front, or all of a short one.
    @Test(arguments: ["timeline", "map"], [false, true]) func theTabInFrontKeepsLettersAtTheLeastWidth(
        name: String, acts: Bool
    ) throws {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 300))
        surface.commands = CommandBook { [] }
        surface.adopt(
            Tabs {
                Panel(name) {
                    Text("a")
                } actions: {
                    if acts {
                        Button("one") {}
                        Slider("Zoom", number: Value(0.5)).width(.fill).largest(width: 172)
                    }
                }
                Panel("mixer") { Text("b") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let panel = try #require(find(PanelNode.self, in: surface.root))
        surface.setFrameSize(CGSize(width: panel.request.least.width, height: 300))
        surface.layoutSubtreeIfNeeded()
        let bar = try #require(panel.bar as? TabBarNode)
        let shown = name.count > 4 ? name.prefix(3) + "…" : name
        let wide = look.fonts.width(
            of: String(shown), family: look.theme[.fontMono], size: look.theme[.textBody], bold: true)
        #expect(bar.boxes[0].width >= wide + 2 * look.theme[.space2], "\(bar.boxes[0].width) for \(wide)")
        #expect((bar.more?.maxX ?? bar.boxes[0].maxX) <= bar.frame.width - bar.taken)
    }

    // In a stack they stand after the names, and the note starts after them, not at the bar's far end (finding 131).
    @Test func leadingPartsOfAStackFollowItsTabs() throws {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 300))
        surface.commands = CommandBook { [] }
        surface.adopt(
            Tabs {
                Panel("stage", note: Value("two")) {
                    Text("a")
                } leading: {
                    Button("lead") {}
                }
                Panel("script") { Text("b") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let bar = try #require(find(TabBarNode.self, in: surface.root))
        let button = try #require(find(ButtonNode.self, in: surface.root))
        #expect(button.frame.minX >= (bar.boxes.last?.maxX ?? .infinity) && bar.frame.contains(button.frame))
        #expect(button.frame.maxX < 350)
        let picture = try #require(surface.picture().flatMap { Picture($0) })
        let ground = look.theme[.bg]
        let empty = [ground.red, ground.green, ground.blue, ground.alpha].map { UInt8(($0 * 255).rounded()) }
        func isInked(_ from: Double, _ to: Double) -> Bool {
            (Int(from * 2)..<Int(to * 2)).contains { x in
                (8..<Int(bar.frame.height * 2) - 8).contains { picture.pixel(x, $0) != empty }
            }
        }
        let start = button.frame.maxX + look.theme[.space3]
        #expect(isInked(start, start + 20) && !isInked(start + 40, bar.frame.maxX - 2))
    }

    // One fold arrow stands at the start of the panel's title, in the same spot whether the panel is folded or open.
    // CONTROLS: "folded (only its title bar)".
    @Test func theArrowFoldsThePanelInPlaceAndStaysInItsSpot() throws {
        let surface = show {
            Panel("kinds", count: Value(3)) { Text("window") }
            Text("under")
        }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        let spot = arrow(panel)
        let open = panel.frame
        click(surface, at: CGPoint(x: spot.midX, y: spot.midY))
        #expect(panel.isFolded && panel.body == nil)
        #expect(arrow(panel) == spot)
        #expect(panel.frame.origin == open.origin && Double(panel.frame.height) == look.theme[.sizeHead])
        #expect(panel.head.afterTitle(look) == "3 · folded")
        // Without the room for it the word is left out, not cut to a letter: the arrow says it.
        #expect(panel.head.afterTitle(look) { _ in false } == "3")
        click(surface, at: CGPoint(x: spot.midX, y: spot.midY))
        #expect(!panel.isFolded && arrow(panel) == spot && panel.frame == open)
        // A press on the rest of the title bar folds nothing: it gives the title the keyboard.
        click(surface, at: CGPoint(x: spot.maxX + 20, y: spot.midY))
        #expect(!panel.isFolded && surface.focused === panel.head)
    }

    // CONTROLS, "Folded panel": outside a workspace it is one line among others, with none drawn under it.
    @Test func aFoldedPanelAmongOtherPartsHasNoLineUnderIt() throws {
        let surface = show { Panel("more settings", note: Value("sound rate")) { Text("window") } }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        func line() throws -> [UInt8] {
            surface.layoutSubtreeIfNeeded()
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            return picture.pixel(700, Int(panel.head.frame.maxY * 2) - 1)
        }
        let open = try line()
        panel.set(folded: true)
        let folded = try line()
        let ground = look.theme[.bg]
        #expect(folded == [ground.red, ground.green, ground.blue, ground.alpha].map { UInt8(($0 * 255).rounded()) })
        #expect(open != folded)
    }

    // "A panel that is folded or hidden does no work. Its parts are not laid out, not drawn, and their
    // values are not watched."
    @Test func aFoldedPanelDoesNoWork() throws {
        let name = Value("window")
        let surface = show { Panel("kinds") { Text(name) } }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        #expect(name.watcherCount == 1)
        panel.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(name.watcherCount == 0)
        #expect(find(TextNode.self, in: surface.root) == nil)
        panel.set(folded: false)
        surface.layoutSubtreeIfNeeded()
        #expect(name.watcherCount == 1)
        #expect(find(TextNode.self, in: panel)?.frame.height ?? 0 > 0)
    }

    // "Keys: with focus on the title, space folds and unfolds."
    @Test func spaceOnTheTitleFoldsAndUnfolds() throws {
        let surface = show { Panel("kinds") { Button("One") {} } }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        surface.keyPressed(.tab)
        #expect(surface.focused === panel.head)
        #expect(surface.keyPressed(.space) && panel.isFolded && surface.focused === panel.head)
        #expect(surface.keyPressed(.space) && !panel.isFolded && surface.focused === panel.head)
        // The keyboard is never left on a part that does not show.
        surface.keyPressed(.tab)
        #expect(surface.focused is ButtonNode)
        panel.set(folded: true)
        #expect(surface.focused === panel.head)
    }

    // "Spoken: 'kinds, 3, group, expanded'. The fold arrow: 'fold kinds, button'."
    @Test func aPanelIsSpokenAsAGroupAndItsArrowAsAButton() throws {
        let surface = show { Panel("kinds", count: Value(3)) { Text("window") } }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        func spoken() -> [String] {
            panel.head.items.map { item in
                switch item.role {
                case .group(let open): "\(item.name), \(item.value), group, \(open ? "expanded" : "collapsed")"
                case .button: "\(item.name), button"
                default: "?"
                }
            }
        }
        #expect(spoken() == ["kinds, 3, group, expanded", "Fold kinds, button"])
        #expect(panel.head.items[1].box == panel.head.arrowBox)
        panel.head.items[1].press?()
        #expect(panel.isFolded)
        #expect(spoken() == ["kinds, 3, group, collapsed", "Unfold kinds, button"])
        #expect(panel.head.items[1].box == panel.head.arrowBox)
    }

    // "Properties: … `folded` value": the app's value folds the panel, and follows the arrow.
    @Test func theFoldedValueFoldsThePanelAndFollowsIt() throws {
        let folded = Value(true, undo: false)
        let surface = show { Panel("kinds", note: Value("three kinds"), folded: folded) { Text("window") } }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        // CONTROLS, "Folded panel": the note says what is in it, and the arrow that it is folded.
        #expect(panel.isFolded && panel.head.afterTitle(look) == "three kinds")
        folded.value = false
        #expect(!panel.isFolded)
        click(surface, at: CGPoint(x: arrow(panel).midX, y: arrow(panel).midY))
        #expect(panel.isFolded && folded.value)
    }

    // SPEC 7: "next panel, previous panel | ⌃⇥, ⌃⇧⇥". SPEC 8: "next panel, previous panel, fold … are
    // commands."
    @Test func nextPanelPreviousPanelAndFoldAreCommands() throws {
        let surface = show {
            Panel("kinds") { Button("One") {} }
            Panel("themes") { Button("Two") {} }
        }
        let panels = surface.panels
        #expect(panels.map(\.panel.title.value) == ["kinds", "themes"])
        let book = try #require(surface.commands)
        #expect(surface.keyPressed(Key.tab.holding(.control)) && surface.focused === panels[0].head)
        #expect(surface.keyPressed(Key.tab.holding(.control)) && surface.focused === panels[1].head)
        #expect(surface.keyPressed(Key.tab.holding(.control)) && surface.focused === panels[0].head)
        #expect(surface.keyPressed(Key.tab.holding([.control, .shift])) && surface.focused === panels[1].head)
        // From a part of a panel the keyboard goes to the title of the next one.
        surface.focus(find(ButtonNode.self, in: panels[0]))
        #expect(book.run(Standard.nextPanel, on: surface) && surface.focused === panels[1].head)
        // "Fold" folds the panel the keyboard is in.
        surface.focus(find(ButtonNode.self, in: panels[0]))
        #expect(book.run(Standard.foldPanel, on: surface) && panels[0].isFolded && !panels[1].isFolded)
        #expect(surface.focused === panels[0].head)
        #expect(book.run(Standard.foldPanel, on: surface) && !panels[0].isFolded)
        surface.focus(nil)
        #expect(!book.run(Standard.foldPanel, on: surface))
    }

    // "`smallest` size": an open panel is never under it; a folded one is its title bar.
    @Test func anOpenPanelIsNeverUnderItsSmallestSize() throws {
        let surface = show { Panel("kinds", smallest: 120) { Text("window") } }
        let panel = try #require(find(PanelNode.self, in: surface.root))
        #expect(Double(panel.request.least.width) >= 120 && Double(panel.frame.height) >= 120)
        panel.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(Double(panel.frame.height) == look.theme[.sizeHead])
    }
}
