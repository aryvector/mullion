import CoreGraphics

/// What the title bar of a panel and the bar of a stack of tabs share inside a workspace: a press that is
/// dragged takes the panel along, and a right click opens the panel's menu.
@MainActor class PanelBarNode: ControlNode {
    weak var owner: PanelNode?
    weak var desk: Desk?
    /// The room at its end that the panel's actions lie on.
    var taken = 0.0
    private(set) var downAt: CGPoint?
    /// Where the press that acts now was let go. Nil while a key acts.
    private(set) var upAt: CGPoint?
    private var dragged: String?

    /// The panel a press at this point takes hold of.
    func panel(at point: CGPoint) -> String? { owner?.panel.id }

    // Inside its own edge: around it the ring would be cut by the window's edge and the lines beside it.
    override var ringBox: CGRect { inside(super.ringBox) }

    /// A box drawn in by the ring's reach.
    final func inside(_ box: CGRect) -> CGRect {
        let reach = 2 * (surface?.look.theme[.lineFocus] ?? 0)
        return box.insetBy(dx: reach, dy: reach)
    }

    /// The workspace's own parts, where this bar is in its window: a panel that floats is not dragged.
    private var place: DeskNode? { desk?.node.flatMap { $0.surface === surface ? $0 : nil } }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        downAt = point
        super.pointerDown(at: point, clicks: clicks)
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        super.pointerDragged(to: point, inside: inside)
        guard let place, let downAt, let theme = surface?.look.theme else { return }
        // A press that slips a little is still a press.
        if dragged == nil, abs(point.x - downAt.x) + abs(point.y - downAt.y) > theme[.space4] {
            dragged = panel(at: downAt)
        }
        if let dragged { place.drag(dragged, to: onSurface(point)) }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        let (id, place) = (dragged, place)
        (dragged, upAt) = (nil, point)
        // A press that became a drag does not also press.
        super.pointerUp(at: point, inside: inside && id == nil)
        (downAt, upAt) = (nil, nil)
        if let id { place?.drop(id, at: onSurface(point)) }
    }

    // Escape gives the drag up: the panel stays where it was.
    override func cancelPress() -> Bool {
        guard dragged != nil else { return false }
        (dragged, downAt) = (nil, nil)
        place?.endDrag()
        return true
    }

    // "While dragging, it says what letting go will do."
    override var toldWhileHeld: Told? {
        guard let dragged, let place, let look = surface?.look else { return nil }
        func name(_ id: String) -> String { look.written(desk?.space?.panels[id]?.title ?? id) }
        let line =
            switch place.aim {
            case .tab(let other): Words.dropTab(name(other))
            case .beside(let other, .left): Words.dropLeft(name(other))
            case .beside(let other, .right): Words.dropRight(name(other))
            case .beside(let other, .top): Words.dropAbove(name(other))
            case .beside(let other, .bottom): Words.dropBelow(name(other))
            case .edge(.left): Words.dropLeftOfAll
            case .edge(.right): Words.dropRightOfAll
            case .edge(.top): Words.dropAboveAll
            case .edge(.bottom): Words.dropBelowAll
            case .float: Words.dropFloat
            case nil: Words.dropNowhere
            }
        return Told(name: name(dragged), key: nil, line: line)
    }

    override func menu(at point: CGPoint, byKey: Bool) -> Bool {
        guard let desk, let surface, let id = panel(at: point) else { return false }
        let entries = desk.menu(for: id, look: surface.look, commands: surface.commands)
        surface.open(
            MenuStack(entries, at: CGRect(origin: onSurface(point), size: .zero)), for: self
        ) { _, room in room }
        return true
    }
}

/// The bar of panels stacked as tabs (CONTROLS, "Tabs"): their names in a row at its start, the front one in
/// bold with a line of `color.accent` under it; then the count or the note of the front one.
@MainActor final class TabBarNode: PanelBarNode {
    private let ids: [String]
    private let front: String
    private var names: [(written: String, shown: String)] = []
    /// The box of each tab, counted from the bar's corner.
    private(set) var boxes: [CGRect] = []
    private var after = FittedText()

    init(_ ids: [String], front: String, desk: Desk) {
        self.ids = ids
        self.front = front
        super.init(when: nil)
        self.desk = desk
    }

    private var frontPlace: Int { ids.firstIndex(of: front) ?? 0 }

    override func panel(at point: CGPoint) -> String? {
        boxes.firstIndex { $0.contains(point) }.map { ids[$0] } ?? front
    }

    // A click brings a tab to the front.
    override func act() {
        guard let upAt, let tab = boxes.firstIndex(where: { $0.contains(upAt) }) else { return }
        bring(tab, desk)
    }

    private func bring(_ place: Int, _ desk: Desk?) {
        guard ids.indices.contains(place), ids[place] != front else { return }
        let (id, surface) = (ids[place], surface)
        desk?.change(focus: id) { $0.bringToFront(id) }
        // The bar may be made anew for the new front: the one with the keyboard tells it, and the panel in
        // front its title and its count or note.
        guard let bar = surface?.focused as? TabBarNode else { return }
        surface?.announce(.value, of: bar, at: place)
        if let panel = bar.owner { surface?.announce(.value, of: panel) }
    }

    override func told(at point: CGPoint?) -> Told? {
        let place = point.map { point in boxes.firstIndex { $0.contains(point) } } ?? frontPlace
        guard let place, names.indices.contains(place) else { return nil }
        return Told(name: names[place].written, key: nil, line: Words.tabHint)
    }

    // "Keys: left and right change the front tab."
    override func key(_ key: Key) -> Bool {
        switch key {
        case .left: bring(frontPlace - 1, desk)
        case .right: bring(frontPlace + 1, desk)
        default: return false
        }
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look, let panels = desk?.space?.panels else { return Request() }
        let theme = pass.theme
        names = ids.map {
            let written = look.written(panels[$0]?.title ?? $0)
            return (written, look.shown(written))
        }
        let (tall, side) = (theme[.sizeHead], theme[.space5])
        var start = 0.0
        boxes = names.map { name in
            let wide = max(2 * side + width(name.shown, theme, bold: true), theme[.sizeTarget])
            defer { start += wide }
            return CGRect(x: start, y: 0, width: wide, height: tall)
        }
        return Request(least: CGSize(width: start, height: tall), wanted: CGSize(width: start, height: tall))
    }

    override var ringBox: CGRect { boxes.indices.contains(frontPlace) ? inside(boxes[frontPlace]) : super.ringBox }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        let top = whole.midY - painter.lineHeight() / 2
        for (place, box) in boxes.enumerated() where place < names.count {
            let isFront = place == frontPlace
            let wide = painter.width(of: names[place].shown, bold: isFront)
            painter.text(
                names[place].shown, at: CGPoint(x: box.midX - wide / 2, y: top), isFront ? .ink : .muted, bold: isFront)
            if isFront {
                let thick = theme[.lineFocus]
                painter.fill(CGRect(x: box.minX, y: box.maxY - thick, width: box.width, height: thick), .accent)
            }
        }
        // The count or the note of the panel in front stands at the bar's end, before its actions.
        if let look = surface?.look, let told = owner?.head.afterTitle(look), !told.isEmpty {
            let start = (boxes.last?.maxX ?? 0) + theme[.space3]
            let room = whole.maxX - taken - theme[.space3] - start
            if room > 0 {
                let shown = after(told, to: room, painter)
                painter.text(shown, at: CGPoint(x: start + room - painter.width(of: shown), y: top), .muted)
            }
        }
        painter.rule(across: CGRect(x: 0, y: whole.maxY - theme[.lineThin] / 2, width: whole.width, height: 0))
    }

    // "Spoken: 'stage, tab, 1 of 2, selected'."
    override var items: [Item] {
        boxes.indices.filter { $0 < names.count }.map { place in
            var item = Item(
                .tab(place: place + 1, count: ids.count, selected: place == frontPlace), name: names[place].written,
                box: boxes[place], press: { [weak self] in self?.bring(place, self?.desk) })
            item.hasFocus = hasFocus && place == frontPlace
            return item
        }
    }
}
