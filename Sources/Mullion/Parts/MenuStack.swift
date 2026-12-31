import CoreGraphics

/// One line of a menu that is open, and what choosing it does: it runs, or it opens the lines under it.
struct MenuEntry {
    var row: MenuRow
    var items: [MenuEntry] = []
    var run: (@MainActor () -> Void)?
    /// For a line that opens a field for a name in place of a menu.
    var naming: (@MainActor () -> NamingNode)?

    static let divider = MenuEntry(row: .divider)

    /// A line that opens a menu of its own.
    static func submenu(_ name: String, _ items: [MenuEntry]) -> MenuEntry {
        MenuEntry(row: MenuRow(name: name, isOff: items.isEmpty, opens: true), items: items)
    }
}

/// A menu of commands that is open, with the submenus that are open beside it (CONTROLS, "Menu"). It lies over
/// the whole window, so that a press beside its menus closes it and every key is its own while it is open.
@MainActor final class MenuStack: Node {
    private let menu: Menu?
    private var top: [MenuEntry]
    private let anchor: CGRect
    private(set) var menus: [MenuNode] = []
    private var kept: [[MenuEntry]] = []
    /// The row of each menu that opened the next.
    private var opened: [Int] = []
    /// The field for a name that a line opened, beside that line as a menu of its own.
    private(set) var naming: NamingNode?
    /// True for a menu that a value of the app's opened (`Part.opensMenu`): nobody pressed its button, so what is typed
    /// may be meant for the part that has the keyboard.
    var wasAsked = false

    init(_ menu: Menu, at anchor: CGRect) {
        self.menu = menu
        top = []
        self.anchor = anchor
        super.init()
    }

    /// A menu of lines that are no commands: the menu of a panel, the layout menu. Under them, after a divider, stand the
    /// commands of `menu` that the app has.
    init(_ entries: [MenuEntry], then menu: Menu? = nil, at anchor: CGRect) {
        self.menu = menu
        top = entries
        self.anchor = anchor
        super.init()
    }

    override var takesPointer: Bool { true }
    override var keepsKeys: Bool { true }
    override var covering: [CGRect] { menus.map(\.frame) + (naming.map { [$0.frame] } ?? []) }

    override func joined() {
        guard menus.isEmpty else { return }
        let commands = menu.map { entries($0.items, but: Set($0.items.flatMap(\.ids))) } ?? []
        if !top.isEmpty, !commands.isEmpty { top.append(.divider) }
        top += commands
        open(top, named: Words.menu, lit: nil)
    }

    /// The line of a command: the name or what it would do now, the key, the tick and whether it can be chosen come from it.
    private func entry(_ command: Command, _ surface: Surface, _ book: CommandBook) -> MenuEntry {
        let id = command.id
        let isOff = command.enabled?.value == false || !book.allows(command, on: surface)
        let row = MenuRow(
            name: command.menuLine { surface.look.written($0) }, isTicked: command.on?.value == true,
            key: book.keys(of: id).first,
            isOff: isOff
        ) { [weak surface] in
            guard let surface else { return "" }
            let why = isOff ? command.offHintIn?(surface) ?? command.offHint : ""
            let now = why.isEmpty ? command.hintNow?() ?? "" : why
            return surface.look.written(now.isEmpty ? command.hint : now)
        }
        return MenuEntry(row: row) { [weak surface] in surface?.commands?.run(id, on: surface) }
    }

    /// The lines of a menu of commands. `named` are the ids the whole menu names in full.
    private func entries(_ items: [Menu.Item], but named: Set<String>) -> [MenuEntry] {
        guard let surface, let book = surface.commands else { return [] }
        let lines: [MenuEntry] = items.flatMap { item -> [MenuEntry] in
            switch item {
            case .command(let id):
                // "It lists only what applies": a command the app does not have is no line.
                guard id.hasSuffix(".*") else { return book.find(id).map { [entry($0, surface, book)] } ?? [] }
                return book.all.filter { $0.id.hasPrefix(id.dropLast()) && !named.contains($0.id) }
                    .map { entry($0, surface, book) }
            case .divider: return [.divider]
            case .submenu(let name, let items):
                // The same for a menu inside it: where the app has none of its commands, it is no line.
                let inside = entries(items, but: named)
                return inside.isEmpty ? [] : [.submenu(surface.look.written(name), inside)]
            }
        }
        // A line stands between two groups: where one of them has no command now there is none.
        return lines.indices.filter { place in
            !lines[place].row.isDivider
                || lines[..<place].contains { !$0.row.isDivider } && lines.indices.contains(place + 1)
                    && !lines[place + 1].row.isDivider
        }.map { lines[$0] }
    }

    private func open(_ entries: [MenuEntry], named name: String, lit: Int?) {
        let level = menus.count
        let node = MenuNode(entries.map(\.row), named: name, least: 0, highlighted: lit) { [weak self] index in
            self?.chose(index, in: level)
        } close: { [weak self] in
            self?.close(from: level)
        }
        keysAreUsed()
        menus.append(node)
        kept.append(entries)
        adopt(menus)
    }

    private func chose(_ index: Int, in level: Int) {
        guard kept.indices.contains(level), kept[level].indices.contains(index), let surface else { return }
        close(from: level + 1)
        let entry = kept[level][index]
        if entry.row.opens {
            opened.append(index)
            guard let new = entry.naming?() else { return open(entry.items, named: entry.row.name, lit: 0) }
            naming = new
            adopt(menus + [new])
            surface.focus(new.controls.first)
        } else if let run = entry.run {
            // Closed first: what runs may open something over the window itself.
            surface.closeOverlay()
            run()
        }
    }

    private func close(from level: Int) {
        guard level > 0 else {
            surface?.closeOverlay()
            return
        }
        guard menus.count > level || naming != nil else { return }
        if let naming, let surface, surface.focused?.isInside(naming) == true { surface.focus(surface.overlayOwner) }
        naming = nil
        menus.removeSubrange(level...)
        kept.removeSubrange(level...)
        opened.removeSubrange((level - 1)...)
        adopt(menus)
        surface?.redraw(frame)
    }

    /// True for a sign that is none of this menu's: the menu closes, and the part with the keyboard gets it.
    func passesOn(_ key: Key) -> Bool { wasAsked && naming == nil && menus.last?.knows(key) == false }

    // "Arrows move, right opens a submenu, left closes it, typing jumps, return runs, escape closes." While
    // a menu is open every key is its own.
    override func key(_ key: Key) -> Bool {
        if let naming { return naming.key(key) }
        // Left is "after" in a window that reads from the right (spec section 5).
        let key = surface?.mirrored == true ? key.turned : key
        keysAreUsed()
        if key == .left {
            if menus.count > 1 { close(from: menus.count - 1) }
        } else {
            _ = menus.last?.key(key)
        }
        return true
    }

    /// What is told is about the lit row from here on, wherever the pointer rests.
    private func keysAreUsed() { for menu in menus { menu.pointed = nil } }

    /// What the status line says while this is open: of the row under the pointer, or of the lit one of the menu opened last.
    var toldOfRow: Told? { (menus.last { $0.pointed != nil } ?? menus.last)?.toldOfRow }

    // A press beside the menus closes them and does nothing else.
    override func pointerDown(at point: CGPoint, clicks: Int) { surface?.closeOverlay() }

    override func arrange(_ pass: LayoutPass) {
        var before: MenuNode?
        for (level, menu) in (menus + (naming.map { [$0] } ?? [])).enumerated() {
            let wanted = menu.measure(pass).wanted
            var size = CGSize(width: min(wanted.width, frame.width), height: min(wanted.height, frame.height))
            var corner: CGPoint
            if let before, opened.indices.contains(level - 1) {
                // Beside its row: after the menu it came from, or before it where the window ends.
                let row = before.row(opened[level - 1]).offsetBy(dx: before.frame.minX, dy: before.frame.minY)
                // In a window that reads from the right, "after" is to the left.
                let (after, back) =
                    pass.mirrored
                    ? (before.frame.minX - size.width, before.frame.maxX)
                    : (before.frame.maxX, before.frame.minX - size.width)
                let fits = pass.mirrored ? after >= frame.minX : after + size.width <= frame.maxX
                corner = CGPoint(x: fits ? after : back, y: row.minY)
            } else {
                corner = anchor.isEmpty ? anchor.origin : CGPoint(x: anchor.minX, y: anchor.maxY)
                // It hangs from the leading edge of its button, or of the pointer.
                if pass.mirrored { corner.x = (anchor.isEmpty ? anchor.minX : anchor.maxX) - size.width }
                // Under its button a menu too tall for the room there scrolls in that room, or stands over the
                // button where that side has more: the button that closes it stays free.
                let (under, over) = (frame.maxY - anchor.maxY, anchor.minY - frame.minY)
                if !anchor.isEmpty, size.height > under {
                    size.height = min(size.height, max(under, over))
                    if over > under { corner.y = anchor.minY - size.height }
                }
            }
            corner.x = min(max(corner.x, frame.minX), frame.maxX - size.width)
            corner.y = min(max(corner.y, frame.minY), frame.maxY - size.height)
            menu.place(in: CGRect(origin: corner, size: size), pass)
            before = menu as? MenuNode
        }
    }
}
