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
