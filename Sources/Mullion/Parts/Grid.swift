import CoreGraphics

/// Rows and columns that line up, for forms: labels in one column, fields in the next (spec section 5).
///
/// ```swift
/// Grid(columns: 2) {
///     Text("Width")
///     NumberField("width", number: width, unit: "pt")
///     Text("Height")
///     NumberField("height", number: height, unit: "pt")
/// }
/// ```
///
/// The parts fill it row by row. A column is as wide as its widest cell, and the last column takes the room
/// that is left. The gaps are `space.6` between columns and `space.4` between rows.
///
/// Cost: one node. A layout measures each cell once and places it once.
public struct Grid: BuiltIn {
    let columns: Int
    let cells: [any Part]

    /// A grid of that many columns, 1 at least, with the parts between the braces as its cells.
    public init(columns: Int, @Parts _ cells: () -> [any Part]) {
        self.columns = max(columns, 1)
        self.cells = cells()
    }

    func node() -> Node {
        let node = GridNode(columns: columns)
        node.adopt(cells.build())
        return node
    }
}

@MainActor final class GridNode: Node {
    let columns: Int
    /// The columns' widths and the rows' heights as the last measure found them.
    private var widths: [(least: Double, wanted: Double)] = []
    private var heights: [Double] = []

    init(columns: Int) { self.columns = columns }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func ask(_ pass: LayoutPass) -> Request {
        widths = Array(repeating: (0, 0), count: min(columns, children.count))
        heights = Array(repeating: 0, count: (children.count + columns - 1) / columns)
        // A cell is as wide as its content: a text in a grid wraps only at a largest width of its own.
        pass.room = .infinity
        for (index, child) in children.enumerated() {
            let asked = child.measure(pass)
            let (row, column) = (index / columns, index % columns)
            widths[column].least = max(widths[column].least, asked.least.width)
            widths[column].wanted = max(widths[column].wanted, asked.wanted.width)
            heights[row] = max(heights[row], asked.wanted.height)
        }
        let between = pass.theme[.space6] * Double(max(widths.count - 1, 0))
        // Every column but the last is as wide as its widest cell; only the last gives way.
        let fixed = widths.dropLast().reduce(0) { $0 + $1.wanted } + between
        let height = heights.reduce(0, +) + pass.theme[.space4] * Double(max(heights.count - 1, 0))
        return Request(
            least: CGSize(width: fixed + (widths.last?.least ?? 0), height: height),
            wanted: CGSize(width: fixed + (widths.last?.wanted ?? 0), height: height))
    }

    override func arrange(_ pass: LayoutPass) {
        let (across, down) = (pass.theme[.space6], pass.theme[.space4])
        var lefts: [Double] = []
        var left = 0.0
        for width in widths {
            lefts.append(left)
            left += width.wanted + across
        }
        var top = 0.0
        for (index, child) in children.enumerated() {
            let (row, column) = (index / columns, index % columns)
            let isLast = column == widths.count - 1
            let room = isLast ? max(frame.width - lefts[column], widths[column].least) : widths[column].wanted
            let size = CGSize(width: child.length(.across, in: room), height: child.length(.down, in: heights[row]))
            // A cell sits at the leading edge of its column, centred on its row's text line.
            let box = CGRect(
                x: lefts[column], y: top + (heights[row] - size.height) / 2, width: size.width, height: size.height)
            child.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
            if column == columns - 1 { top += heights[row] + down }
        }
    }
}
