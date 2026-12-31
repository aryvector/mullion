import CoreGraphics

// The menu of a panel and the layout menu (spec section 8): what the pointer does with a title, by a list.

extension Desk {
    /// "A menu with move, float, hide and help."
    func menu(for id: String, look: Look, commands: CommandBook?) -> [MenuEntry] {
        guard let space else { return [] }
        let floats = space.now.floating.contains(id)
        // A panel that floats is beside no other: "move to" stays, turned off, so that "Dock" stands on the
        // line where "Float" stood.
        var entries: [MenuEntry] = [.submenu(Words.moveTo, floats ? [] : moveEntries(for: id, look: look))]
        // A panel is hidden or floated only where the layout menu is, the one place it comes back from.
        if floats || button != nil {
            entries.append(
                MenuEntry(row: MenuRow(name: floats ? Words.dock : Words.float)) { [weak self] in
                    self?.setFloating(id, !floats)
                })
        }
        if button != nil {
            entries.append(MenuEntry(row: MenuRow(name: Words.hide)) { [weak self] in self?.setHidden(id, true) })
        }
        if let help = space.panels[id]?.help, let commands, let command = commands.find(help) {
            let row = MenuRow(
                name: command.named { look.written($0) }, key: commands.keys(of: help).first,
                isOff: command.enabled?.value == false)
            entries += [.divider, MenuEntry(row: row) { [weak self] in commands.run(help, on: self?.node?.surface) }]
        }
        return entries
    }

    /// Every place a panel can be moved to: at a side of another panel or of all of them, or onto another
    /// as a tab. It is what a drag of the title does, for the keyboard.
    func moveEntries(for id: String, look: Look) -> [MenuEntry] {
        guard let space else { return [] }
        let others = space.now.ids.filter { $0 != id && space.now.shows($0) }
        func name(_ other: String) -> String { look.written(space.panels[other]?.title.value ?? other) }
        func line(_ name: String, _ work: @escaping (inout Arrangement) -> Void) -> MenuEntry {
            MenuEntry(row: MenuRow(name: name)) { [weak self] in self?.change(focus: id, work) }
        }
        let sides: [(String, Arrangement.Edge)] = [
            (Words.leftOf, .left), (Words.rightOf, .right), (Words.above, .top), (Words.below, .bottom),
        ]
        var entries = sides.map { title, edge in
            MenuEntry.submenu(
                title,
                others.map { other in line(name(other)) { $0.put(id, at: edge, of: other) } }
                    + (others.isEmpty ? [] : [line(Words.allPanels) { $0.put(id, at: edge) }]))
        }
        // Its own tabs are not offered: it is a tab with them already.
        let stack = space.now.root?.neighbours(of: id) ?? []
        entries.append(
            .submenu(
                Words.asTabWith,
                others.filter { !stack.contains($0) }.map { other in line(name(other)) { $0.stack(id, on: other) } }))
        return entries
    }

    /// "It lists every panel of the workspace with its state, the saved arrangements, 'save this
    /// arrangement' and 'reset this workspace'. … A shown panel has a tick, a folded one a dash and the word
    /// 'folded', a hidden one no mark." One in a window of its own says so, and its window comes to the front.
    func layoutEntries(look: Look) -> [MenuEntry] {
        guard let space else { return [] }
        let now = space.now
        var entries = space.start.ids.compactMap { id -> MenuEntry? in
            guard let panel = space.panels[id] else { return nil }
            let hidden = now.hidden.contains(id)
            // Folded by its arrow, or with its area by the line beside it.
            let shut = !hidden && now.isShut(id)
            let floats = !hidden && now.floating.contains(id)
            // With its area for want of room, which the arrangement does not hold.
            let out = !hidden && !floats && cramped.contains(id)
            let folded = !hidden && !floats && (shut || out || now.folded.contains(id))
            let row = MenuRow(
                name: look.written(panel.title.value), isTicked: !hidden && !folded, isDashed: folded,
                note: floats ? Words.ownWindow : folded ? Words.folded : "",
                said: hidden ? Words.hidden : floats ? Words.ownWindow : folded ? Words.folded : Words.shown)
            // "Tick a panel to show it." One in an area that is folded away is shown by opening the area.
            return MenuEntry(row: row) { [weak self] in
                if floats {
                    self?.bringForward(id)
                } else if out {
                    self?.change(focus: id) { $0.bringToFront(id) }
                } else if shut {
                    self?.change(focus: id) { _ in }
                } else {
                    self?.setHidden(id, !hidden)
                }
            }
        }
        entries.append(.divider)
        let (list, kept) = (saved, savedNow)
        for (index, saved) in list.enumerated() {
            entries.append(
                MenuEntry(row: MenuRow(name: saved.name, isTicked: index == kept)) { [weak self] in
                    self?.use(saved.name, in: space.name)
                })
        }
        if let kept {
            let row = MenuRow(name: Words.removeArrangement(list[kept].name))
            entries.append(MenuEntry(row: row) { [weak self] in self?.saveOrRemove() })
        } else {
            let row = MenuRow(name: Words.saveArrangement, isOff: list.count >= Kept.mostSaved, opens: true)
            entries.append(MenuEntry(row: row, naming: { self.askName() }))
        }
        let reset = MenuRow(
            name: canUndoReset ? Words.undoReset : Words.resetWorkspace, isOff: !canUndoReset && now == space.start)
        entries.append(MenuEntry(row: reset) { [weak self] in self?.resetOrUndo() })
        return entries
    }
}

/// The layout button of a title bar (CONTROLS, "Layout menu"): "a ready-made button and menu". It stays lit
/// while its menu is open.
@MainActor final class LayoutButtonNode: ControlNode {
    private let desk: Desk
    private var name = (written: "", shown: "")
    private weak var menu: MenuStack?

    init(_ desk: Desk) {
        self.desk = desk
        // A page has no panels: the button stays in its place, turned off.
        super.init(when: desk.current.map { [weak desk] _ in desk?.space?.page == nil })
        (hintLine, offHintLine) = (Words.layoutHint, Words.noPanelsHere)
        desk.button = self
    }

    var isOpen: Bool { menu != nil && surface?.overlay === menu }

    override func act() { isOpen ? close() : open() }

    func close() { if isOpen { surface?.closeOverlay() } }

    func open() {
        guard let surface, !isOpen else { return }
        let stack = MenuStack(desk.layoutEntries(look: surface.look), then: desk.ownLines, at: frame)
        menu = stack
        surface.focus(self)
        surface.open(stack, for: self) { _, room in room }
        changed()
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        name.written = Words.layout
        name.shown = look.shown(name.written)
        let size = CGSize(
            width: theme[.space3] + theme[.sizeIcon] + theme[.space2] + width(name.shown, theme) + theme[.space3],
            height: max(theme[.sizeControl], theme[.sizeTarget]))
        return Request(least: size, wanted: size)
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        let box = whole.insetBy(dx: 0, dy: (whole.height - theme[.sizeControl]) / 2)
        let open = isOpen
        if isPressed {
            painter.fill(box, .track, rounded: true)
        } else if isOver {
            painter.fill(box, .tint, rounded: true)
        }
        painter.outline(box, isOff ? .line : open ? .accent : isOver ? .ink : .edge, rounded: true)
        let ink: Token<Color> = isOff ? .off : open ? .accent : .ink
        let mark = theme[.sizeIcon]
        painter.stroke(
            Icon.Name.layout.strokes, grid: IconShapes.grid,
            in: CGRect(x: theme[.space3], y: whole.midY - mark / 2, width: mark, height: mark), ink)
        painter.text(
            name.shown,
            at: CGPoint(x: theme[.space3] + mark + theme[.space2], y: whole.midY - painter.lineHeight() / 2), ink)
    }

    // "Spoken: 'layout, menu button'."
    override var items: [Item] { [item(.menuButton(open: isOpen), name: name.written)] }
}

/// The workspace tabs of a title bar (CONTROLS, "Workspace tabs"): names in a row with a line before each, from the top of
/// the bar to its foot, the current one filled with `color.solid` and bold.
@MainActor final class WorkspaceTabsNode: ControlNode {
    private let desk: Desk
    private var names: [(written: String, shown: String)] = []
    private(set) var boxes: [CGRect] = []

    init(_ desk: Desk) {
        self.desk = desk
        super.init(when: nil)
        follow(desk.current)
    }

    override func valueChanged() {
        changed()
    }

    /// The tab that shows. Nil while a page does, which has none.
    private var now: Int? { desk.space.flatMap { desk.tabs.firstIndex(of: $0.name) } }

    private func show(_ place: Int) {
        if desk.tabs.indices.contains(place) { desk.show(desk.tabs[place]) }
    }

    override func told(at point: CGPoint?) -> Told? {
        let place = point.map { point in boxes.firstIndex { $0.contains(point) } } ?? now ?? 0
        guard let place, names.indices.contains(place) else { return nil }
        return Told(name: names[place].written, key: nil, line: Words.workspaceHint)
    }

    override var reachesEdge: Bool { true }

    private var upAt: CGPoint?

    override func pointerUp(at point: CGPoint, inside: Bool) {
        upAt = point
        super.pointerUp(at: point, inside: inside)
        upAt = nil
    }

    override func act() {
        if let upAt, let tab = boxes.firstIndex(where: { $0.contains(upAt) }) { show(tab) }
    }

    override func key(_ key: Key) -> Bool {
        switch key {
        case .left: show((now ?? 1) - 1)
        case .right: show((now ?? -1) + 1)
        default: return false
        }
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        names = desk.tabs.map {
            let written = look.written($0)
            return (written, look.shown(written))
        }
        let tall = max(theme[.sizeBar], theme[.sizeTarget])
        var start = 0.0
        boxes = names.map { name in
            let wide = max(2 * theme[.space5] + width(name.shown, theme, bold: true), theme[.sizeTarget])
            defer { start += wide }
            return CGRect(x: start, y: 0, width: wide, height: tall)
        }
        return Request(least: CGSize(width: start, height: tall), wanted: CGSize(width: start, height: tall))
    }

    override var ringBox: CGRect { now.flatMap { boxes.indices.contains($0) ? boxes[$0] : nil } ?? super.ringBox }

    override var filled: CGRect? { now == nil ? nil : ringBox }

    override func draw(_ painter: Painter) {
        let top = frame.height / 2 - painter.lineHeight() / 2
        for (place, box) in boxes.enumerated() where place < names.count {
            let current = place == now
            // The bar has its own line at its foot.
            let shown = CGRect(x: box.minX, y: 0, width: box.width, height: box.height - painter.theme[.lineThin])
            if current { painter.fill(shown, .solid) }
            if !current { painter.upright(at: box.minX, tall: shown.height) }
            let wide = painter.width(of: names[place].shown, bold: current)
            painter.text(
                names[place].shown, at: CGPoint(x: box.midX - wide / 2, y: top), current ? .onSolid : .muted,
                bold: current)
        }
    }

    // "Spoken: 'design, tab, 2 of 3, selected'."
    override var items: [Item] {
        boxes.indices.filter { $0 < names.count }.map { place in
            var item = Item(
                .tab(place: place + 1, count: names.count, selected: place == now), name: names[place].written,
                box: boxes[place], press: { [weak self] in self?.show(place) })
            item.hasFocus = hasFocus && place == now ?? 0
            return item
        }
    }
}
