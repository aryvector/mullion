import CoreGraphics

/// The panels of the workspace that shows, built from its arrangement (spec section 8). It is built again
/// when a panel is moved, stacked, hidden or shown, and when another workspace shows; a fold and a line that
/// is dragged change only what is there.
@MainActor final class DeskNode: Node {
    let desk: Desk
    private var content: Node?
    private let mark = DropMarkNode()
    /// Where the panel that is dragged would go if it were let go now.
    private(set) var aim: Drop?

    /// Where a dragged panel is dropped: on another as a tab, beside another, at an edge of the workspace,
    /// or outside the window, where it floats.
    enum Drop: Equatable {
        case tab(String)
        case beside(String, Arrangement.Edge)
        case edge(Arrangement.Edge)
        case float
    }

    init(_ desk: Desk) {
        self.desk = desk
        super.init()
    }

    override func joined() {
        guard let surface else { return }
        desk.node = self
        // The window's desk is the one that stands in the window: a `Tabs` inside one of its panels joins
        // later and is no desk of the window's.
        if surface.desk?.surface !== surface { surface.desk = self }
        desk.attach(surface.deskStore)
        if desk.follow == nil { desk.follow = surface.followWindow }
        // A desk of one workspace brings the two commands that every desk brings: they are made once for the
        // window, not once more by each `Tabs` in it (nine words looked up and thrown away, measured).
        if let book = surface.commands, desk.spaces.count > 1 || book.find(Desk.layout) == nil {
            book.add(desk.commands)
        }
        build()
        desk.settleFloats()
    }

    override var clips: Bool { true }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .fill) }

    override func ask(_ pass: LayoutPass) -> Request { content?.measure(pass) ?? Request() }

    override func arrange(_ pass: LayoutPass) {
        let outer = pass.drawnWhole
        // Panels built anew are drawn whole: marked once here, and not by each part in them.
        if isBuiltAnew, !outer {
            surface?.redraw(frame, of: self)
            pass.drawnWhole = true
        }
        content?.place(in: frame, pass)
        (pass.drawnWhole, isBuiltAnew) = (outer, false)
        desk.cramp(outOfRoom)
        if let box = aim.flatMap(box) { mark.place(in: box, pass) }
    }

    /// True from the building of the panels until they are placed.
    private var isBuiltAnew = false

    /// The panels this desk arranges. Those of a desk inside one of them are that desk's.
    private var ownPanels: [PanelNode] {
        func walk(_ node: Node) -> [PanelNode] { (node as? PanelNode).map { [$0] } ?? node.children.flatMap(walk) }
        return content.map(walk) ?? []
    }

    /// The panels whose area has no room now.
    private var outOfRoom: Set<String> {
        func walk(_ node: Node) -> [String] {
            node is PanelNode ? [] : ((node as? SplitNode)?.outOfRoom ?? []) + node.children.flatMap(walk)
        }
        return Set(desk.space?.page == nil ? content.map(walk) ?? [] : [])
    }

    /// The panel that shows `id`: itself, or the one in front of the stack it is a tab of.
    private func showing(_ id: String) -> PanelNode? {
        ownPanels.first { $0.panel.id == id } ?? ownPanels.first { $0.tabs.contains(id) }
    }

    // MARK: Building

    /// Builds the panels from the arrangement. The keyboard goes to the bar of the panel `id`, or stays
    /// with the panel it was in.
    func build(focus id: String? = nil) {
        guard let surface else { return }
        let wanted =
            id ?? surface.panelWithFocus.flatMap { panel in ownPanels.contains { $0 === panel } ? panel.panel.id : nil }
        let passesOn = passesKeysOn(asked: id)
        // Nothing of what was there stays: neither does the keyboard on it.
        releaseFocus()
        aim = nil
        // The panels that were let go first: none of them answers a value that the new ones set.
        content = nil
        adopt([])
        let made =
            desk.space?.page.map(page)
            ?? desk.space.flatMap { space in space.now.root.flatMap { node(for: $0, at: [], in: space) } }
            ?? EmptyState(Words.noPanels, Words.noPanelsToDo) {
                // The button that does it: the workspace as it started. The layout menu has the same line.
                Button(Words.resetWorkspace) { [weak desk] in desk?.resetOrUndo() }
            }
            .build()
        content = made
        isBuiltAnew = true
        adopt([made])
        if let wanted, let panel = showing(wanted) { surface.focus(panel.bar, byPress: passesOn) }
        surface.itemsChanged()
    }

    /// Builds the stack of the panel `brought` alone, for the panel that is in front of it now. The keyboard goes to the bar
    /// of the panel `id`, or to the new bar where it was in the stack. False where the stack is in no area that shows.
    func bring(_ brought: String, focus id: String?) -> Bool {
        guard let surface, let space = desk.space, let spot = space.now.root?.stack(of: brought),
            let old = ownPanels.first(where: { $0.tabs.contains(brought) }), let area = old.parent as? SplitAreaNode
        else { return false }
        let hadKeyboard = surface.focused?.isInside(old) == true
        let passesOn = passesKeysOn(asked: id)
        area.replace { node(for: spot, at: [], in: space) ?? Node() }
        if id != nil || hadKeyboard, let panel = showing(id ?? brought) {
            surface.focus(panel.bar, byPress: passesOn)
        }
        surface.itemsChanged()
        return true
    }

    /// True where the keyboard comes to a title that nobody asked for: its keys go on to the commands, as after a press.
    /// A title that had its keys keeps them.
    private func passesKeysOn(asked id: String?) -> Bool {
        id == nil && !(surface?.focused is PanelBarNode && surface?.focusCameByPress == false)
    }

    /// The parts of a page stand as those of a window without workspaces do: a column, with the padding around it.
    private func page(_ parts: [any Part]) -> Node {
        let line = LineNode(.down, gap: .space4, align: .start, pad: .space6)
        line.wish = Pair(width: .fill, height: .fill)
        line.adopt(parts.build())
        return line
    }

    private func node(for spot: Arrangement.Spot, at path: [Int], in space: Desk.Space) -> Node? {
        let now = space.now
        guard now.shows(spot) else { return nil }
        if spot.isStack {
            let shown = spot.tabs.filter { now.shows($0) && space.panels[$0] != nil }
            let front = spot.inFront.flatMap { shown.contains($0) ? $0 : nil } ?? shown.first
            guard let front, let panel = space.panels[front] else { return nil }
            // In a workspace the arrangement says whether a panel is folded: a value of the app's follows
            // it. A stack folds with the panel in front.
            let folded = now.folded.contains(front)
            desk.tell(panel, folded: folded)
            return PanelNode(panel, folded: folded, desk: desk, tabs: shown)
        }
        let shown = spot.areas.indices.filter { now.shows(spot.areas[$0]) }
        let areas: [any Part] = shown.map { index in
            let area = spot.areas[index]
            let title = area.ids.first(where: now.shows).flatMap { space.panels[$0]?.title }
            return Area({ title?.value ?? "" }, area) { [weak self] in
                // Built again when an area that folded for want of room unfolds: from the arrangement as
                // it is then.
                let space = self?.desk.space ?? space
                let spot = space.now.root?.spot(at: (path + [index])[...]) ?? area
                return self?.node(for: spot, at: path + [index], in: space) ?? Node()
            }
        }
        let split = SplitNode(spot.isAcross ? .across : .down, areas)
        (split.panelIds, split.asked) = (shown.map { spot.areas[$0].ids }, { [weak desk] in desk?.asked })
        split.moved = { [weak desk] in desk?.shared($0, hugging: $1, at: path) }
        for (place, index) in shown.enumerated() where spot.areas[index].hugs {
            split.grown[place] = desk.grown[space.name]?[spot.areas[index].inOrder]
        }
        split.grew = { [weak desk] in desk?.grew(to: $1, at: path + [shown[$0]], width: $2) }
        // "Double-click the line for the default size": the app's own shares where this split is the app's,
        // with the same panels in each area, and one share each where the user made it by moving a panel.
        let own = space.start.root?.spot(at: path[...])
        let isOwn = own?.isAcross == spot.isAcross && own?.areas.map { Set($0.ids) } == spot.areas.map { Set($0.ids) }
        let starts = shown.map { isOwn ? own?.areas[$0] : nil }
        split.defaults = (starts.map { $0?.share ?? 1 }, Set(starts.indices.filter { starts[$0]?.hugs == true }))
        return split
    }

    override var keptWidth: Double { content?.keptWidth ?? 0 }

    // MARK: A panel that is dragged by its title

    func drag(_ id: String, to point: CGPoint) { set(aim: target(for: id, at: point)) }

    func drop(_ id: String, at point: CGPoint) {
        let aim = target(for: id, at: point)
        endDrag()
        switch aim {
        case .tab(let other): desk.change(focus: id) { $0.stack(id, on: other) }
        case .beside(let other, let edge): desk.change(focus: id) { $0.put(id, at: edge, of: other) }
        case .edge(let edge): desk.change(focus: id) { $0.put(id, at: edge) }
        case .float: desk.setFloating(id, true)
        case nil: break
        }
    }

    func endDrag() { set(aim: nil) }

    private func set(aim new: Drop?) {
        guard new != aim else { return }
        let started = (aim == nil) != (new == nil)
        aim = new
        // The mark is the picture of where the dragged panel goes: it lies over the panels while the
        // pointer holds one.
        adopt([content, new == nil || new == .float ? nil : mark].compactMap { $0 })
        surface?.redraw(frame)
        // The mark lies over the layers of scrolled areas and of what moves over a custom part.
        if started { surface?.coverChanged() }
    }

    /// A panel dropped on an edge goes beside, on the middle becomes a tab, outside becomes a window.
    func target(for id: String, at point: CGPoint) -> Drop? {
        guard let surface else { return nil }
        if !surface.bounds.contains(point) { return .float }
        guard frame.contains(point), let over = ownPanels.first(where: { $0.frame.contains(point) }) else { return nil }
        let own = over.panel.id == id || over.tabs.contains(id)
        // "Drop one title onto another": any point of a title bar is the place of a tab, also at an edge
        // of the workspace. A tab let go on the bar of its own stack stays in it.
        if over.bar.frame.contains(point) { return own ? nil : .tab(over.panel.id) }
        let alone = ownPanels.count == 1 && over.tabs.count <= 1
        // The outermost strip of the workspace is its own edge.
        let reach = surface.look.theme[.sizeTarget] / 2
        let outer: [(Arrangement.Edge, Double)] = [
            (.left, point.x - frame.minX), (.right, frame.maxX - point.x), (.top, point.y - frame.minY),
            (.bottom, frame.maxY - point.y),
        ]
        if !alone, let edge = outer.filter({ $0.1 < reach }).min(by: { $0.1 < $1.1 }) { return .edge(edge.0) }
        // A panel is not dropped on itself: over its own stack it goes beside the tabs it leaves.
        guard let other = own ? over.tabs.first(where: { $0 != id }) : over.panel.id else { return nil }
        let box = over.frame
        let near: [(Arrangement.Edge, Double)] = [
            (.left, (point.x - box.minX) / box.width), (.right, (box.maxX - point.x) / box.width),
            (.top, (point.y - box.minY) / box.height), (.bottom, (box.maxY - point.y) / box.height),
        ]
        if let edge = near.filter({ $0.1 < Self.edgePart }).min(by: { $0.1 < $1.1 }) { return .beside(other, edge.0) }
        return own ? nil : .tab(other)
    }

    /// Data, not look: the part of a panel at each of its edges that takes a drop as "beside".
    static let edgePart = 0.25

    private func box(of aim: Drop) -> CGRect? {
        func part(of box: CGRect, at edge: Arrangement.Edge, _ share: Double) -> CGRect {
            let (wide, tall) = (box.width * share, box.height * share)
            switch edge {
            case .left: return CGRect(x: box.minX, y: box.minY, width: wide, height: box.height)
            case .right: return CGRect(x: box.maxX - wide, y: box.minY, width: wide, height: box.height)
            case .top: return CGRect(x: box.minX, y: box.minY, width: box.width, height: tall)
            case .bottom: return CGRect(x: box.minX, y: box.maxY - tall, width: box.width, height: tall)
            }
        }
        switch aim {
        case .tab(let other): return showing(other)?.frame
        case .beside(let other, let edge): return showing(other).map { part(of: $0.frame, at: edge, 0.5) }
        case .edge(let edge): return part(of: frame, at: edge, Self.edgePart)
        case .float: return nil
        }
    }

    // MARK: The menus, by command

    func openLayoutMenu() -> Bool {
        guard let button = desk.button, button.surface != nil, !button.isOff else { return false }
        button.open()
        return true
    }

    /// "Move" for the panel the keyboard is in: the places it can go, under its bar.
    func openMoveMenu() -> Bool {
        guard let surface, let panel = surface.panelWithFocus, ownPanels.contains(where: { $0 === panel }) else {
            return false
        }
        let bar = panel.bar
        let entries = desk.moveEntries(for: bar.panel(at: .zero) ?? panel.panel.id, look: surface.look)
        surface.focus(bar)
        surface.open(MenuStack(entries, at: bar.frame), for: bar) { _, room in room }
        return true
    }
}

/// Where a dragged panel would go: a wash of `color.tint` with an outline in `color.accent`.
@MainActor final class DropMarkNode: Node {
    override var paints: Bool { true }

    override func draw(_ painter: Painter) {
        let whole = CGRect(origin: .zero, size: frame.size)
        painter.fill(whole, .tint)
        painter.outline(whole, .accent, width: .lineFocus)
    }
}
