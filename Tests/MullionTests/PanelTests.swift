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
