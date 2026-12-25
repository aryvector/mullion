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
}
