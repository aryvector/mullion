import CoreGraphics

/// The line between two areas of a split (CONTROLS, "Split"): thin to look at, `size.target` wide to grab.
@MainActor final class SplitLineNode: ControlNode {
    /// It counts on the surface and turns its own way and keys.
    override var mirrorsInside: Bool { false }

    private weak var split: SplitNode?
    /// The area before it, counted from 0.
    private let place: Int
    /// The thin line as it is drawn, on the surface. Its own box is the wider one that is grabbed.
    var rule = CGRect.zero
    /// Where it was taken, along the split, with how the split was arranged then.
    private var grab: (at: Double, before: Double, kept: SplitNode.Kept, moved: Bool)?

    init(_ split: SplitNode, after place: Int) {
        self.split = split
        self.place = place
        super.init(when: nil)
    }

    private var isAcross: Bool { split?.axis != .down }

    override var liesOver: Bool { true }
    override var pointer: Pointer { isAcross ? .sideways : .upAndDown }
    override var ringBox: CGRect { rule.offsetBy(dx: -frame.minX, dy: -frame.minY) }

    override func draw(_ painter: Painter) { painter.fill(ringBox, .line) }

    /// A point of its own box as a distance along the split, on the surface.
    private func along(_ point: CGPoint) -> Double { isAcross ? frame.minX + point.x : frame.minY + point.y }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        super.pointerDown(at: point, clicks: clicks)
        guard let split else { return }
        // "Double-click for the default sizes."
        if clicks > 1 { return split.reset() }
        grab = (along(point), split.reach(of: place).now, split.kept, false)
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        super.pointerDragged(to: point, inside: inside)
        guard let split, let grab else { return }
        let moved = along(point) - grab.at
        // Read from the right, the area before the line stands at its right.
        split.set(
            line: place, before: grab.before + (isAcross && surface?.mirrored == true ? -moved : moved), held: true)
        self.grab?.moved = true
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        super.pointerUp(at: point, inside: inside)
        // What the drag came to is kept once, here.
        if grab?.moved == true { split?.letGo() }
        grab = nil
    }

    override func cancelPress() -> Bool {
        guard let grab else { return false }
        split?.restore(grab.kept)
        self.grab = nil
        return true
    }

    override func told(at point: CGPoint?) -> Told? {
        Told(name: items.first?.name ?? "", key: nil, line: Words.lineHint)
    }

    override var toldWhileHeld: Told? {
        grab == nil ? nil : Told(name: items.first?.name ?? "", key: nil, line: Words.lineHeld)
    }

    override func key(_ key: Key) -> Bool {
        guard let split else { return false }
        if key == .home || key == .end {
            split.set(line: place, before: key == .home ? 0 : .infinity)
            return true
        }
        let (back, on): (Key, Key) = isAcross ? (.left, .right) : (.up, .down)
        guard key == back || key == on else { return false }
        split.nudge(place, forward: (key == on) != (isAcross && surface?.mirrored == true))
        return true
    }

    // "Splitter between kinds and stage, 190 points."
    override var items: [Item] {
        guard let split else { return [] }
        let (now, range) = split.reach(of: place)
        var item = item(
            .splitter(now: now, in: range),
            name: Words.between(split.name(of: place), split.name(of: place + 1)),
            value: Words.points(Int(now.rounded())))
        item.press = nil
        item.adjust = { [weak self] steps in
            guard let self else { return }
            self.split?.nudge(self.place, forward: steps > 0)
        }
        return [item]
    }
}
