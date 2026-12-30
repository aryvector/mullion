import CoreGraphics

/// A row that goes on in the next line where its width ends: `Row(wraps: true)`.
@MainActor final class WrappedRowNode: Node {
    private let gap: Token<Double>
    private let align: Align
    /// The parts that show, line by line, as they were measured last.
    private var lines: [[Node]] = []

    init(gap: Token<Double>, align: Align) {
        (self.gap, self.align) = (gap, align)
        super.init()
        if !gap.isSpace { Mistake.found(Words.notASpace(gap.name)) }
    }

    override var wrapsItself: Bool { true }

    override func ownWish() -> Pair<Wish.Kind> {
        Pair(width: children.contains { $0.held.width == .fill } ? .fill : .hug, height: .hug)
    }

    private func needed(_ child: Node) -> Double {
        child.held.width.fills ? child.request.least.width : child.request.wanted.width
    }

    /// How tall its first line is.
    var firstTall: Double { lines.first.map(height) ?? 0 }

    private func height(_ line: [Node]) -> Double { line.reduce(0) { max($0, $1.request.wanted.height) } }

    override func ask(_ pass: LayoutPass) -> Request {
        pass.turnsOnRoom = true
        let (room, between) = (pass.room, pass.theme[gap])
        lines = []
        var (used, widest) = (0.0, 0.0)
        for child in children {
            pass.room = room
            _ = child.measure(pass)
            guard !child.isAbsent else { continue }
            let needs = needed(child)
            if lines.isEmpty || used + between + needs > room {
                lines.append([child])
                used = needs
            } else {
                lines[lines.count - 1].append(child)
                used += between + needs
            }
            widest = max(widest, used)
        }
        let tall = lines.reduce(0) { $0 + height($1) } + between * Double(max(lines.count - 1, 0))
        return Request(
            least: CGSize(width: children.reduce(0) { max($0, needed($1)) }, height: tall),
            wanted: CGSize(width: widest, height: tall))
    }

    override func arrange(_ pass: LayoutPass) {
        let between = pass.theme[gap]
        var top = 0.0
        for line in lines {
            let tall = height(line)
            let lengths = Share.out(
                frame.width - between * Double(line.count - 1),
                among: line.map {
                    $0.held.width.fills
                        ? Share.Taker(least: $0.request.least.width, most: $0.largest.width ?? .infinity)
                        : Share.Taker(fixed: $0.request.wanted.width)
                })
            var along = 0.0
            for (child, length) in zip(line, lengths) {
                // One that is wider than the row is as narrow as it can be.
                let wide = length > frame.width ? max(frame.width, child.narrowest(pass.theme)) : length
                let own = child.length(.down, in: tall)
                let box = CGRect(x: along, y: top + align.before(tall - own), width: wide, height: own)
                child.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
                along += wide + between
            }
            top += tall + between
        }
    }

    override func narrowest(_ theme: Theme) -> Double {
        guard [.hug, .fill].contains(held.width) else { return super.narrowest(theme) }
        return children.reduce(smallest.width ?? 0) { max($0, $1.narrowest(theme)) }
    }
}
