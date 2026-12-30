import AppKit
import Testing

@testable import Mullion

// What stands in a panel fits the room the panel has, and no part of it pushes the panels beside it.

@MainActor @Suite struct NarrowPanels {
    let look: Look
    static let long = "a sentence that is a good deal longer than the panel it stands in, and goes on after that too"

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func all<N: Node>(_ kind: N.Type, in node: Node) -> [N] {
        (node as? N).map { [$0] } ?? node.children.flatMap { all(kind, in: $0) }
    }

    @Test(arguments: ["text", "row", "note", "value", "wrap", "column", "message", "scroll", "padded"])
    func aLongTextWidensNoPanel(_ kind: String) throws {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        let long = Self.long
        surface.adopt(
            Split(.across) {
                Panel("one", note: kind == "note" ? Reading(long) : nil) {
                    switch kind {
                    case "text": Text(long)
                    case "row":
                        Row {
                            Text(long)
                            Button("go") {}
                        }
                    case "value": Text(Reading(long))
                    case "wrap": Text(long, lines: .wrap)
                    case "column":
                        Column {
                            Text(long)
                            Row { Text(long, lines: .wrap) }
                        }
                    case "message": Message(.note, long)
                    case "padded": Column { Text(long) }.padding(.space4)
                    case "scroll": Scroll { Text(long) }
                    default: Text("short")
                    }
                }
                Panel("two") { Text("short") }
                Panel("three") { Text("short") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let panels = all(PanelNode.self, in: try #require(surface.root))
        let widths = panels.map(\.frame.width)
        #expect(widths.allSatisfy { abs($0 - widths[0]) <= 1 }, "\(kind): \(widths)")
        #expect((panels.last?.frame.maxX ?? 0) <= 600, "\(kind)")
    }

    // "Text that does not fit is cut. The full text is in the tooltip": also the note of a panel, in its bar and in tabs.
    @Test(arguments: [false, true]) func aCutNoteIsWholeInItsTooltip(isStack: Bool) throws {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 300))
        surface.commands = CommandBook { [] }
        let note = Reading(Self.long)
        surface.adopt(
            (isStack
                ? Tabs {
                    Panel("one", note: note) { Text("one") }
                    Panel("two") { Text("two") }
                } : Panel("one", note: note) { Text("one") } as any Part).build())
        surface.layoutSubtreeIfNeeded()
        _ = surface.picture()
        let root = try #require(surface.root)
        let bar = try #require(all(PanelNode.self, in: root).first).bar
        let told = Told(name: "", key: nil, line: Self.long, isVerbatim: true)
        #expect(bar.told(at: CGPoint(x: bar.frame.width - 60, y: 10)) == told)
        #expect(bar.told(at: CGPoint(x: 5, y: 10))?.line != Self.long)
    }
}
