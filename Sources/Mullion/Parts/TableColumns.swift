import CoreGraphics

/// The columns of a table as they stand now: which of them show, in what order and how wide (CONTROLS,
/// "Table"). The table keeps this while it lives.
// shortcut: the arrangement is not saved with the app's settings; an app that wants it kept needs a value for
// it, which comes when the first app asks.
@MainActor final class TableColumns {
    struct Column {
        let id: String
        let title: String
        let align: Align
        let width: Wish.Kind
        let smallest: Double?
        let sorts: Bool
        let edits: Bool
    }

    /// One column that shows: where it starts, counted from the table's left edge, and how wide it is.
    struct Box: Equatable {
        let column: Int
        let start: Double
        let width: Double
    }

    /// The arrangement, to put back when a drag is called off.
    struct Kept {
        fileprivate let order: [Int]
        fileprivate let hidden: Set<Int>
        fileprivate let dragged: [Int: Double]
    }

    let all: [Column]
    /// Every column in the order the user gave them, shown or not.
    private(set) var order: [Int]
    private(set) var hidden: Set<Int> = []
    /// The widths the user gave by dragging an edge, or by the keyboard.
    private var dragged: [Int: Double] = [:]
    /// The words a column shows, where whoever made the table knows them all. Where the column that shares the room would
    /// cut its own, the others give it what they do not need, the last first, and one without a word goes until there is
    /// room for it. What is left over goes to those that are cut. Nil for one that gives nothing now.
    var words: [Int: @MainActor (Look) -> [String]?] = [:]
    /// How wide the widest of them and the title are, measured by the heading row with each layout.
    var needs: [Int: Double] = [:]
    /// The columns that have no word to show now, and those of them that gave their room to a name.
    var bare: Set<Int> = []
    private var gone: Set<Int> = []
    private(set) var boxes: [Box] = []
    /// How far the columns are moved sideways, from nought to what of them the table has no room for.
    private(set) var shift = 0.0
    /// The width of the table, and of its columns together.
    private(set) var room = 0.0
    private(set) var total = 0.0
    /// The table's left edge on the surface.
    private(set) var left = 0.0
    private(set) var mirrored = false
    /// Told after the arrangement changed: the table places its columns again.
    var changed: (() -> Void)?

    init(_ all: [Column]) {
        self.all = all
        order = Array(all.indices)
    }

    var shown: [Int] { order.filter { !hidden.contains($0) && !gone.contains($0) } }
    var kept: Kept { Kept(order: order, hidden: hidden, dragged: dragged) }

    func least(_ column: Int, _ theme: Theme) -> Double { max(all[column].smallest ?? 0, theme[.sizeTarget]) }

    /// Gives every column that shows its place in a table this wide. A column of a fixed width keeps it; the
    /// others share the room that is left, and none is narrower than its smallest width.
    /// Columns that need more than the table's width are moved sideways by `shift`.
    func settle(width: Double, left: Double, _ pass: LayoutPass) {
        let theme = pass.theme
        gone = []
        let shown = shown
        var widths: [Double?] = shown.map { column in
            if let width = dragged[column] { return max(width, least(column, theme)) }
            switch all[column].width {
            case .points(let points): return max(points, least(column, theme))
            case .token(let token): return max(theme[token], least(column, theme))
            case .hug, .fill, .stretch: return nil
            }
        }
        let sharing = widths.filter { $0 == nil }.count
        let spare = { width - widths.compactMap { $0 }.reduce(0, +) }
        // What the words of the sharing columns lack, from the others.
        var short = zip(shown, widths).reduce(0) { $0 + ($1.1 == nil ? needs[$1.0] ?? 0 : 0) } - spare()
        for (place, column) in shown.enumerated().reversed() where short > 0 && dragged[column] == nil {
            guard let now = widths[place], let need = needs[column] else { continue }
            let given = min(max(now - max(need, least(column, theme)), 0), short)
            widths[place] = now - given
            short -= given
        }
        for (place, column) in shown.enumerated().reversed()
        where short > 0 && bare.contains(column) && dragged[column] == nil {
            short -= widths[place] ?? 0
            widths[place] = 0
            gone.insert(column)
        }
        var over = max(-short, 0)
        for (place, column) in shown.enumerated() where over > 0 && dragged[column] == nil {
            guard let now = widths[place], now > 0, let need = needs[column], need > now else { continue }
            let given = min(need - now, over)
            widths[place] = now + given
            over -= given
        }
        let each = max(spare(), 0) / Double(max(sharing, 1))
        for (place, column) in shown.enumerated() where widths[place] == nil {
            widths[place] = max(each, least(column, theme))
        }
        (room, total) = (width, widths.compactMap { $0 }.reduce(0, +))
        shift = min(max(shift, 0), max(total - room, 0))
        var start = -shift
        boxes = zip(shown, widths).compactMap { column, width in
            guard let width, !gone.contains(column) else { return nil }
            defer { start += width }
            // In a language that is read from the right the first column stands at the right.
            return Box(column: column, start: pass.mirrored ? room - start - width : start, width: width)
        }
        (self.left, mirrored) = (left, pass.mirrored)
    }

    /// Moves the columns sideways so that this much of them lies before the table's edge. True when they
    /// moved.
    @discardableResult func slide(to new: Double) -> Bool {
        let new = min(max(new, 0), max(total - room, 0))
        guard new != shift else { return false }
        shift = new
        changed?()
        return true
    }

    /// Moves the columns so that this one shows whole, as far as the table has room for it.
    func reveal(_ column: Int) {
        guard let box = box(of: column) else { return }
        // Counted from the edge the first column stands at.
        let start = (mirrored ? room - box.start - box.width : box.start) + shift
        slide(to: min(start, max(shift, start + box.width - room)))
    }

    func box(of column: Int) -> Box? { boxes.first { $0.column == column } }

    /// The column at this distance from the table's left edge.
    func column(at x: Double) -> Int? { boxes.first { x >= $0.start && x < $0.start + $0.width }?.column }

    /// The column whose trailing edge lies within `reach` of this distance from the table's left edge.
    func edge(near x: Double, reach: Double) -> Int? {
        boxes.first { abs((mirrored ? $0.start : $0.start + $0.width) - x) <= reach }?.column
    }

    /// The width a column has now.
    func width(of column: Int) -> Double { box(of: column)?.width ?? 0 }

    func size(_ column: Int, to width: Double, _ theme: Theme) {
        let new = max(width, least(column, theme))
        guard dragged[column] != new else { return }
        dragged[column] = new
        changed?()
    }

    /// Moves a column to where another one stands.
    func move(_ column: Int, to other: Int) {
        guard column != other, let from = order.firstIndex(of: column), let to = order.firstIndex(of: other) else {
            return
        }
        order.remove(at: from)
        order.insert(column, at: to)
        changed?()
    }

    /// Moves a column one place among those that show, towards the end or the start.
    func step(_ column: Int, forward: Bool) {
        let shown = shown
        guard let place = shown.firstIndex(of: column) else { return }
        let next = place + (forward ? 1 : -1)
        if shown.indices.contains(next) { move(column, to: shown[next]) }
    }

    /// Shows a column that is hidden, or hides one that shows. The last column that shows stays.
    func toggle(_ column: Int) {
        if gone.contains(column) {
            // The user wants it all the same: from here on it keeps its room.
            words[column] = nil
            needs[column] = nil
            bare.remove(column)
        } else if hidden.contains(column) {
            hidden.remove(column)
        } else if shown.count > 1 {
            hidden.insert(column)
        } else {
            return
        }
        changed?()
    }

    func put(back kept: Kept) {
        (order, hidden, dragged) = (kept.order, kept.hidden, kept.dragged)
        changed?()
    }
}
