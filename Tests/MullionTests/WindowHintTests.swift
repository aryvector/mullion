import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Hint": "It shows, in bold, the name of the control under the pointer or with focus, and then what it
// will do. … While dragging, it says what letting go will do." Held here for each window part: the interface says
// what the pointer will do next.

@MainActor @Suite struct WindowHints {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// kinds | stage+motion | parts, a second workspace, and the hint in the status line.
    private func show() -> Surface {
        let window = Window("app") {
            Workspaces {
                Workspace("edit") {
                    Split {
                        Area("side", smallest: 120, folds: true) { Panel("kinds") { Text("window") } }
                        Area("middle", share: 3) {
                            Tabs {
                                Panel("stage") { Text("the stage") }
                                Panel("motion") { Text("curves") }
                            }
                        }
                        Panel("parts") { Text("title bar") }
                    }
                }
                Workspace("design") { Panel("canvas") { Text("drawing") } }
            }
        } status: {
            Hint(Value("ready"))
        }
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.commands = CommandBook { [] }
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    private func panel(_ id: String, _ surface: Surface) throws -> PanelNode {
        try #require(surface.desk?.panels.first { $0.panel.id == id })
    }

    /// A point of a box inside a node, on the surface.
    private func point(_ box: CGRect, in node: Node) -> CGPoint {
        CGPoint(x: node.frame.minX + box.midX, y: node.frame.minY + box.midY)
    }

    private func middle(_ box: CGRect) -> CGPoint { CGPoint(x: box.midX, y: box.midY) }

    @Test func theWindowPartsSayWhatThePointerWillDo() throws {
        let surface = show()
        let hint = try #require(find(HintNode.self, in: surface.root))
        func said(at point: CGPoint) -> Told {
            surface.pointerMoved(to: point)
            return hint.shown
        }
        let kinds = try panel("kinds", surface).head
        #expect(said(at: point(kinds.arrowBox, in: kinds)) == Told(name: "Fold kinds", key: nil, line: Words.foldHint))
        let title = CGPoint(x: kinds.frame.minX + kinds.arrowBox.maxX + 10, y: kinds.frame.midY)
        #expect(said(at: title) == Told(name: "kinds", key: nil, line: Words.panelTitleHint))
        let tabs = try #require(try panel("stage", surface).bar as? TabBarNode)
        #expect(said(at: point(tabs.boxes[1], in: tabs)) == Told(name: "motion", key: nil, line: Words.tabHint))
        let line = try #require(find(SplitNode.self, in: surface.desk)?.lines.first)
        #expect(said(at: middle(line.frame)) == Told(name: "Between kinds and stage", key: nil, line: Words.lineHint))
        let spaces = try #require(find(WorkspaceTabsNode.self, in: surface.root))
        #expect(
            said(at: point(spaces.boxes[1], in: spaces))
                == Told(name: "design", key: nil, line: Words.workspaceHint))
        // By keyboard the title says what space does, with the key of the command that folds.
        surface.pointerMoved(to: CGPoint(x: 400, y: 300))
        surface.focus(kinds)
        #expect(hint.shown.name == "Fold kinds" && hint.shown.line == Words.foldHint)
        // What a key did may have changed what the next press will do: the line says the new thing at once.
        #expect(surface.keyPressed(.space))
        #expect(hint.shown.name == "Unfold kinds" && hint.shown.line == Words.unfoldHint)
        #expect(surface.keyPressed(.space))
        #expect(hint.shown.name == "Fold kinds" && hint.shown.line == Words.foldHint)
    }

    // CONTROLS, "Tooltip": "It never covers the control it belongs to and never takes a click." Nor the
    // menu its control opened: while a menu is open no tooltip shows beside it, and none is to come.
    @Test func noTooltipShowsWhileAMenuIsOpen() throws {
        let surface = show()
        let button = try #require(find(LayoutButtonNode.self, in: surface.root))
        surface.pointerMoved(to: middle(button.frame))
        surface.beats.fireAll()
        #expect(surface.tip != nil)
        // By key, with the pointer still resting on the button.
        button.open()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay != nil && surface.tip == nil)
        surface.pointerMoved(to: CGPoint(x: button.frame.midX + 1, y: button.frame.midY))
        surface.beats.fireAll()
        #expect(surface.tip == nil)
        surface.closeOverlay()
        surface.pointerMoved(to: middle(button.frame))
        surface.beats.fireAll()
        #expect(surface.tip != nil)
    }

    // "While dragging, it says what letting go will do": a panel's title and the line of a split here. A row,
    // a heading and a heading's edge are in
    // `Tables.whileARowAHeadingOrAnEdgeIsDraggedTheHintSaysWhatLettingGoWillDo`.
    @Test func whileAPartIsDraggedTheHintSaysWhatLettingGoWillDo() throws {
        let surface = show()
        let hint = try #require(find(HintNode.self, in: surface.root))
        let parts = try panel("parts", surface).head
        let stage = try panel("stage", surface).frame
        let from = CGPoint(x: parts.frame.minX + parts.arrowBox.maxX + 10, y: parts.frame.midY)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: from.x + 20, y: from.y + 20))
        func line(at point: CGPoint) -> String {
            surface.pointerDragged(to: point)
            return hint.shown.name == "parts" ? hint.shown.line : "not parts: \(hint.shown)"
        }
        #expect(line(at: CGPoint(x: stage.minX + 20, y: stage.midY)) == Words.dropLeft("stage"))
        #expect(line(at: CGPoint(x: stage.maxX - 20, y: stage.midY)) == Words.dropRight("stage"))
        #expect(line(at: CGPoint(x: stage.midX, y: stage.minY + 60)) == Words.dropAbove("stage"))
        #expect(line(at: middle(stage)) == Words.dropTab("stage"))
        #expect(line(at: middle(try panel("kinds", surface).bar.frame)) == Words.dropTab("kinds"))
        let desk = try #require(surface.desk)
        #expect(line(at: CGPoint(x: desk.frame.midX, y: desk.frame.maxY - 4)) == Words.dropBelowAll)
        #expect(line(at: CGPoint(x: -40, y: 200)) == Words.dropFloat)
        #expect(line(at: middle(try panel("parts", surface).frame)) == Words.dropNowhere)
        // Escape calls the drag off: the line promises no drop any more, also while the button stays down.
        #expect(surface.keyPressed(.escape))
        #expect(hint.shown.line != Words.dropNowhere)
        surface.pointerUp(at: middle(stage))
        #expect(hint.shown.name != "parts")
        // The line of a split, held.
        let split = try #require(find(SplitNode.self, in: surface.desk)?.lines.first)
        surface.pointerDown(at: middle(split.frame))
        #expect(hint.shown == Told(name: "Between kinds and stage", key: nil, line: Words.lineHeld))
        surface.pointerUp(at: middle(split.frame))
        #expect(hint.shown.line == Words.lineHint)
    }
}
