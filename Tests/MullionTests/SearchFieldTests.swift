import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Search field": "A text field with a search icon at its start and a clear button at its end once
// it has text. It filters as the user types, after a short pause. Escape clears it; a second escape leaves it."

@MainActor @Suite struct Searching {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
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

    @Test func whatIsTypedIsWrittenAfterAShortPauseAndAtOnceOnReturn() throws {
        let query = Value("")
        let (surface, _) = show { SearchField("Search commands", text: query) }
        surface.keyPressed(.tab)
        try type("sp", into: surface)
        try type("lit", into: surface)
        #expect(query.value == "")
        surface.beats.fireAll()
        #expect(query.value == "split")
        try type(" clip", into: surface)
        surface.keyPressed(.return)
        #expect(query.value == "split clip")
        // The pause that was running has nothing left to write.
        surface.beats.fireAll()
        #expect(query.value == "split clip")
    }

    // "`short`: its icon alone while it is empty and has no keyboard", in a panel's title bar, which it makes no wider.
    @Test func aShortFieldOpensWithTheKeyboardAndShutsWhenItIsLeftEmpty() throws {
        let (query, finds) = (Value(""), Value(false, undo: false))
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        surface.commands = CommandBook { [] }
        surface.adopt(
            Column {
                Panel("media", count: Value(12)) {
                    Button("Other") {}
                } actions: {
                    SearchField("Search media", text: query, short: true).takesKeyboard(when: finds)
                    Button("Import") {}
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let nodes = all(try #require(surface.root))
        let field = try #require(nodes.compactMap { $0 as? SearchFieldNode }.first)
        let panel = try #require(nodes.compactMap { $0 as? PanelNode }.first)
        let side = max(look.theme[.sizeControl], look.theme[.sizeTarget])
        let least = panel.request.least.width
        #expect(field.frame.width == side && field.told(at: .zero)?.name == "Search media")
        #expect(field.items.count == 1 && field.items.first?.name == "Search media")
        // A press opens it, with the keyboard in it.
        let middle = CGPoint(x: field.frame.midX, y: field.frame.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        surface.layoutSubtreeIfNeeded()
        // 150 points in the bundled themes, with the gap of a bar after it.
        #expect(surface.focused === field && Double(field.frame.width) == 6.25 * look.theme[.sizeTarget])
        let next = try #require(nodes.compactMap { $0 as? ButtonNode }.first { panel.head.frame.contains($0.frame) })
        #expect(Double(next.frame.minX - field.frame.maxX) == look.theme[.space4])
        #expect(panel.request.least.width == least && panel.head.frame.contains(field.frame))
        // In a narrow panel it takes the room there is, and the button beside it keeps its own.
        surface.setFrameSize(CGSize(width: least + 80, height: 200))
        surface.layoutSubtreeIfNeeded()
        #expect(field.frame.width > side && Double(field.frame.width) < 6.25 * look.theme[.sizeTarget])
        #expect(nodes.compactMap { $0 as? ButtonNode }.allSatisfy { $0.frame.width == $0.request.wanted.width })
        #expect(panel.bar.covered == 0)
        // With hardly any room it lies over the title for as long as it is open, and moves nothing there.
        surface.setFrameSize(CGSize(width: least, height: 200))
        surface.layoutSubtreeIfNeeded()
        #expect(field.frame.width > 2 * side && panel.bar.covered > panel.bar.taken)
        #expect(field.frame.minX > panel.head.arrowBox.maxX && panel.request.least.width == least)
        surface.setFrameSize(CGSize(width: 500, height: 200))
        surface.layoutSubtreeIfNeeded()
        #expect(panel.bar.covered == 0)
        // Left empty it shuts. The app's find command opens it, and with a text in it it stays open.
        #expect(surface.keyPressed(.escape))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused == nil && field.frame.width == side)
        finds.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused === field && !finds.value && field.frame.width > side)
        try type("gate", into: surface)
        surface.focus(nil)
        surface.layoutSubtreeIfNeeded()
        #expect(query.value == "gate" && field.frame.width > side)
        query.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(Double(field.frame.width) == side)
        query.value = "gate"
        surface.layoutSubtreeIfNeeded()
        #expect(field.frame.width > side)
    }

    @Test func escapeClearsItAndASecondEscapeLeavesIt() throws {
        let query = Value("")
        let (surface, _) = show {
            SearchField("Search", text: query)
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        try type("trim", into: surface)
        surface.beats.fireAll()
        #expect(surface.keyPressed(.escape))
        #expect(query.value == "" && surface.editor?.string == "" && surface.focused != nil)
        #expect(surface.keyPressed(.escape))
        #expect(surface.focused == nil && surface.editor == nil)
    }

    @Test func theClearButtonShowsOnceThereIsTextAndAClickOnItClears() throws {
        let query = Value("")
        let (surface, nodes) = show { SearchField("Search", text: query) }
        let field = try #require(nodes.first as? EntryNode)
        #expect(field.items.count == 1)
        query.value = "fade"
        let button = try #require(field.items.last)
        guard case .button = button.role else {
            Issue.record("spoken as \(button.role)")
            return
        }
        #expect(button.name == "Clear" && button.box.width >= look.theme[.sizeTarget])
        let middle = CGPoint(x: field.frame.minX + button.box.midX, y: field.frame.minY + button.box.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(query.value == "")
        // The click also put the cursor into the field.
        #expect(surface.editor != nil)
    }

    // "Spoken: 'search commands, search field', and the number of results when it changes."
    @Test func aSearchFieldIsSpokenAsOneAndSaysHowManyResultsThereAre() throws {
        let (query, found) = (Value(""), Value(12))
        let (surface, nodes) = show { SearchField("Search commands", text: query, results: found) }
        let field = try #require(nodes.first as? EntryNode)
        let item = try #require(field.items.first)
        guard case .searchField = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Search commands")
        // Its label is not drawn over it: the empty field shows it inside.
        #expect(field.resting.text == "search commands" && field.box.minY < look.theme[.space2])
        found.value = 3
        #expect(surface.said == "3 results")
        found.value = 1
        #expect(surface.said == "1 result")
        surface.keyPressed(.tab)
        #expect(surface.editor?.accessibilitySubrole() == .searchField)
    }

    // A change from elsewhere, as by a command, takes the place of what was typed: the pause that was running writes
    // nothing over it. Escape clears the field as ever: "Escape clears it; a second escape leaves it."
    @Test func aChangeFromElsewhereEndsThePauseAndStays() throws {
        let query = Value("")
        let (surface, _) = show { SearchField("Search", text: query) }
        surface.keyPressed(.tab)
        try type("ab", into: surface)
        query.value = "set"
        #expect(surface.editor?.string == "set")
        surface.beats.fireAll()
        #expect(query.value == "set" && surface.editor?.string == "set")
        #expect(surface.keyPressed(.escape))
        #expect(query.value == "" && surface.focused != nil)
        #expect(surface.keyPressed(.escape) && surface.focused == nil)
    }
}
