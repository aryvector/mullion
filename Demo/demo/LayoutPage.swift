import Foundation
import Mullion

// The boxes are drawn by this page, each with its name in it, so that how a part is sized shows with nothing else
// in the way.

/// The demo's second page: the parts that lay others out (spec section 5), each shown with outlined boxes that
/// say how they are sized.
///
/// The key N changes one small box in the status line, to show that a change draws that box and nothing else.
@MainActor struct LayoutPage {
    private let changes = Value(0)

    var keys: [String: () -> Void] { ["n": { [changes] in changes.value += 1 }] }

    /// An outlined box with its name in it, as big as the name needs unless a wish says otherwise.
    static func sample(_ name: String) -> Drawn {
        Drawn(
            size: { theme in
                // About the width of the name in the mono face, where each letter is 0.6 of the text size wide.
                // In whole points, as text is measured, so that a name in a box of its own size is not cut.
                let letters = (Double(name.count) * theme[.textBody] * monoAdvance).rounded(.up)
                return CGSize(width: letters + 2 * theme[.space4], height: theme[.sizeControl])
            },
            draw: { painter, size in
                let box = CGRect(origin: .zero, size: size)
                painter.fill(box, .card)
                painter.outline(box)
                // The name stands in the first row of a box that is taller, and is cut where the box is narrower.
                let (side, top) = (painter.theme[.space4], (painter.theme[.sizeControl] - painter.lineHeight()) / 2)
                painter.text(painter.fitted(name, to: size.width - 2 * side), at: CGPoint(x: side, y: top))
            }
        )
        .items { _, size in [Item(.text, name: name, box: CGRect(origin: .zero, size: size))] }
    }

    /// The advance of a letter of the mono face, as a part of its size. A fact of the face, not a look value.
    private static let monoAdvance = 0.6

    private static func heading(_ name: String) -> any Part {
        Drawn(
            size: { CGSize(width: 0, height: $0[.sizeHead]) },
            draw: { painter, size in
                let top = (size.height - painter.lineHeight(.textTitle)) / 2
                let prefix = painter.theme[.headingPrefix] + " "
                // The mark alone: the space after it would stand at the window's edge where the window reads from
                // the right.
                painter.text(
                    painter.theme[.headingPrefix], at: CGPoint(x: 0, y: top), size: .textTitle, .accent, bold: true)
                let start = painter.width(of: prefix, size: .textTitle, bold: true)
                painter.text(name, at: CGPoint(x: start, y: top), size: .textTitle, bold: true)
            }
        )
        .items { _, size in [Item(.heading(level: 1), name: name, box: CGRect(origin: .zero, size: size))] }
        .width(.fill)
    }

    var part: any Part {
        Column {
            Self.heading("layout")
            Row {
                Self.sample("hug")
                Self.sample("fill").width(.fill)
                Self.sample("fixed, 96").width(.fixed(DemoData.fixedWidth))
                Self.sample("fill, at most 120").width(.fill).largest(width: DemoData.fillLimit)
            }
            Row {
                Self.sample("start")
                Spacer()
                Self.sample("pushed to the end")
            }
            Rule()
            Grid(columns: 2) {
                Self.sample("name")
                Self.sample("the last column fills").width(.fill)
                Self.sample("a longer name")
                Self.sample("cells line up").width(.fill)
            }
            Split {
                Stack {
                    Self.sample("under").width(.fill).height(.fill)
                    // A row further down, so that the name of the part under it always shows.
                    Column {
                        Spacer().height(.fixed(.sizeControl))
                        Self.sample("stacked on top")
                    }
                }
                Scroll {
                    Column {
                        for row in 1...DemoData.scrolledRows { Self.sample("row \(row)").width(.fill) }
                    }
                }
            }
            .height(.fill)
        }
    }

    /// The status line: what it is, and at its end how often N was pressed.
    @Parts var status: [any Part] {
        Self.sample("status line")
        Spacer()
        Drawn(
            size: { theme in CGSize(width: theme[.space9] * 4, height: theme[.sizeControl]) },
            draw: { [changes] painter, size in
                // It ends where the status line ends, and reads as it is spoken.
                let shown = "changes: \(changes.value)"
                let top = (size.height - painter.lineHeight()) / 2
                painter.text(shown, at: CGPoint(x: size.width - painter.width(of: shown), y: top), .muted)
            }
        )
        .items { [changes] _, size in
            [Item(.text, name: "changes", value: "\(changes.value)", box: CGRect(origin: .zero, size: size))]
        }
        .follows(changes)
    }
}
