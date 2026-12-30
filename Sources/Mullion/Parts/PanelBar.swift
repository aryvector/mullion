import CoreGraphics

/// What the title bar of a panel and the bar of a stack of tabs share inside a workspace: a press that is
/// dragged takes the panel along, and a right click opens the panel's menu. Both start with the arrow that folds.
@MainActor class PanelBarNode: ControlNode {
    weak var owner: PanelNode?
    weak var desk: Desk?
    /// The room at its end that the panel's actions lie on.
    var taken = 0.0
    /// The room at its end that the actions lie on while an open search field among them covers what the bar says.
    final var covered = 0.0 { didSet { if covered != oldValue { changed() } } }
    /// The room the panel's leading parts take, and where they start: after what the bar says itself.
    var led = 0.0
    final var ledAt = 0.0
    private(set) var downAt: CGPoint?
    /// Where the press that acts now was let go. Nil while a key acts.
    private(set) var upAt: CGPoint?
    private var dragged: String?
    /// Where the arrow is pressed, counted from the bar's corner: the same box, folded or open.
    private(set) var arrowBox = CGRect.zero

    final var isFolded: Bool { owner?.isFolded ?? false }
    final var hasArrow: Bool { owner?.folds ?? true }
    /// The count or the note is another one.
    func noteChanged() { changed() }

    /// How tall its first line is, which has all that it says itself: the bar is taller where the panel's actions wrap.
    final var line: Double { min(frame.height, request.wanted.height) }

    final override func arrange(_ pass: LayoutPass) {
        let side = max(line, pass.theme[.sizeTarget])
        arrowBox = hasArrow ? CGRect(x: 0, y: (line - side) / 2, width: side, height: side) : .zero
        arrangeRest(pass)
    }

    /// Where the count or the note was drawn cut, counted from the bar's corner. Nil while the whole of it shows.
    final var cutNote: CGRect?
    /// True while the count or the note has too little room to be drawn: the title's tooltip has it.
    final var leavesNoteOut = false

    /// Data, not look: of how many letters a cut text still says something.
    static let (noteLetters, nameLetters) = (6, 3)

    /// The text as it was cut, or nothing where hardly a letter of it is left: "s…" says less than an empty place.
    final func worth(_ cut: String, of whole: String, _ letters: Int = noteLetters) -> String {
        cut == whole || cut.count > letters ? cut : ""
    }

    /// The count or the note as `cut` fits it. Of a note in parts, "10 steps · 9 kb", the last ones are left out one by one:
    /// letters go only where the first part alone has too little room.
    final func fittedNote(_ note: String, _ cut: (String) -> String) -> String {
        var parts = note.components(separatedBy: Self.partMark)
        while true {
            let whole = parts.joined(separator: Self.partMark)
            let shown = cut(whole)
            if shown == whole || parts.count == 1 { return worth(shown, of: whole) }
            parts.removeLast()
        }
    }
    private static let partMark = " · "

    /// The name in the tooltip of the title: with the count or the note, where that has no room.
    final func toldTitle(_ title: String) -> String {
        guard leavesNoteOut, let note = owner?.head.told, !note.isEmpty else { return title }
        return Words.listed(title, note)
    }

    /// Clears the bar under the open search field, which lies over the names for as long as it is used.
    final func drawCovered(_ painter: Painter) {
        guard covered > 0 else { return }
        painter.fill(CGRect(x: frame.width - covered, y: 0, width: covered, height: line), .bg)
    }

    /// "Text that does not fit is cut … The full text is in the tooltip" (spec section 10).
    final func noteTold(at point: CGPoint?) -> Told? {
        guard let point, cutNote?.contains(point) == true, let line = owner?.head.told else { return nil }
        return Told(name: "", key: nil, line: line, isVerbatim: true)
    }

    /// Places what stands after the arrow.
    func arrangeRest(_ pass: LayoutPass) {}

    /// True for a press on the arrow, and for a key: space on the bar does what the arrow does.
    final var actsOnArrow: Bool {
        upAt.map { arrowBox.contains($0) && downAt.map(arrowBox.contains) == true } ?? true
    }

    // After a press of the pointer every key goes on to the panel's commands: who clicks a tab goes on working in it.
    final override func key(_ key: Key) -> Bool { surface?.focusCameByPress != true && barKey(key) }

    /// A key while the keyboard came to the bar by a key.
    func barKey(_ key: Key) -> Bool { super.key(key) }

    /// The room of the arrow at the bar's start: nothing lies over it.
    final var arrowRoom: Double { hasArrow ? request.wanted.height : 0 }

    final func drawArrow(_ painter: Painter) {
        if isPressed, downAt.map(arrowBox.contains) == true { painter.fill(arrowBox, .track) }
        // CONTROLS, "Panel": folded, "the arrow points along the reading direction". An icon keeps its shape
        // in a part that is turned round: this one is turned with it.
        var strokes = (isFolded ? Icon.Name.foldArrowClosed : .foldArrow).strokes
        if painter.flip != nil { strokes = strokes.map { $0.turned(in: IconShapes.grid) } }
        let mark = painter.theme[.sizeIcon]
        painter.stroke(
            strokes, grid: IconShapes.grid,
            in: CGRect(x: arrowBox.midX - mark / 2, y: arrowBox.midY - mark / 2, width: mark, height: mark),
            isOver ? .ink : .muted)
    }

    private var titles: [Watch] = []

    /// The bar is laid out again for another title, which may be longer.
    final func followTitle(_ title: Reading<String>) {
        titles.append(
            title.watch { [weak self] in
                // The head of a panel in a stack is in no window: the bar of tabs follows for itself.
                self?.resized()
                self?.changed()
                self?.surface?.itemsChanged()
            })
    }

    /// What the arrow does to the panel with this title. `byKey` where the bar has the keyboard.
    final func arrowTold(_ title: String, byKey: Bool) -> Told {
        let isPart = sequence(first: owner, next: { $0?.parent }).dropFirst().contains { $0 is PanelNode }
        let (fold, unfold) =
            isPart ? (Words.foldPartHint, Words.unfoldPartHint) : (Words.foldHint, Words.unfoldHint)
        return Told(
            name: isFolded ? Words.unfold(title) : Words.fold(title),
            key: byKey ? surface?.commands?.keys(of: Standard.foldPanel).first : nil,
            line: isFolded ? unfold : fold)
    }

    final func arrowItem(_ title: String) -> Item {
        Item(
            .button, name: isFolded ? Words.unfold(title) : Words.fold(title), box: arrowBox,
            press: { [weak self] in
                guard let owner = self?.owner else { return }
                owner.set(folded: !owner.isFolded)
            })
    }

    /// As wide as its panel: the count or the note is cut to the room there is.
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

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
    private var place: DeskNode? { hasArrow ? desk?.node.flatMap { $0.surface === surface ? $0 : nil } : nil }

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
        func name(_ id: String) -> String { look.written(desk?.space?.panels[id]?.title.value ?? id) }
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
        guard hasArrow, let desk, let surface, let id = panel(at: point) else { return false }
        let entries = desk.menu(for: id, look: surface.look, commands: surface.commands)
        surface.open(
            MenuStack(entries, at: CGRect(origin: onSurface(point), size: .zero)), for: self
        ) { _, room in room }
        return true
    }
}

/// The bar of panels stacked as tabs (CONTROLS, "Tabs"): the arrow that folds the stack, their names in a row, the
/// front one in bold with a line of `color.accent` under it; then the count or the note of the front one, cut to the
/// room that is left. The names that have no room are in a menu after the others. Each name keeps its place whatever is in
/// front, and only the width of the bar says how many show; the front one always does.
/// Inside another panel (`Tabs(style: .row)`) it is a boxed row without the arrow, drawn as a choice is.
@MainActor final class TabBarNode: PanelBarNode {
    private let ids: [String]
    private let front: String
    private var names: [(written: String, shown: String, wide: Double)] = []
    private var cut = FittedText()
    /// The box of each tab, counted from the bar's corner. One that has no room is nowhere: it is in the menu.
    private(set) var boxes: [CGRect] = []
    /// The box of the sign that opens the menu of the others. Nil while all of them have room.
    private(set) var more: CGRect?
    /// The room that the leading parts and the actions take in the bar, of the stacked panel where they take the most.
    var widestEnds = 0.0
    private var arrow = 0.0
    private var after = FittedText()

    init(_ ids: [String], front: String, desk: Desk) {
        self.ids = ids
        self.front = front
        super.init(when: nil)
        self.desk = desk
        for id in ids { if let title = desk.space?.panels[id]?.title { followTitle(title) } }
    }

    private var frontPlace: Int { ids.firstIndex(of: front) ?? 0 }

    override func panel(at point: CGPoint) -> String? {
        boxes.firstIndex { $0.contains(point) }.map { ids[$0] } ?? front
    }

    // A click brings a tab to the front.
    override func act() {
        if actsOnArrow {
            owner?.set(folded: !isFolded)
        } else if let more, let upAt, more.contains(upAt) {
            openMore(more)
        } else if let upAt, let tab = boxes.firstIndex(where: { $0.contains(upAt) }) {
            // The one in front opens the stack that is folded, as any other does.
            if ids[tab] == front { owner?.set(folded: false) } else { bring(tab, desk) }
        }
    }

    /// The tabs that have no room for their names, in a menu.
    private func openMore(_ box: CGRect) {
        guard let surface else { return }
        let entries = ids.indices.filter { boxes[$0].isNull }.map { place in
            MenuEntry(row: MenuRow(name: names[place].written)) { [weak self] in self?.bring(place, self?.desk) }
        }
        surface.open(MenuStack(entries, at: onSurface(box)), for: self) { _, room in room }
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
        if let point, arrowBox.contains(point), names.indices.contains(frontPlace) {
            return arrowTold(names[frontPlace].written, byKey: false)
        }
        if let note = noteTold(at: point) { return note }
        if let point, more?.contains(point) == true {
            return Told(name: Words.morePanels, key: nil, line: Words.morePanelsHint)
        }
        let place = point.map { point in boxes.firstIndex { $0.contains(point) } } ?? frontPlace
        guard let place, names.indices.contains(place) else { return nil }
        let name = place == frontPlace ? toldTitle(names[place].written) : names[place].written
        return Told(name: name, key: nil, line: hasArrow ? Words.tabHint : Words.rowTabHint)
    }

    // "Keys: left and right change the front tab."
    override func barKey(_ key: Key) -> Bool {
        switch key {
        // Without an arrow there is nothing for them to fold.
        case .space where !hasArrow, .return where !hasArrow: return false
        case .left: bring(frontPlace - 1, desk)
        case .right: bring(frontPlace + 1, desk)
        default: return super.barKey(key)
        }
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look, let panels = desk?.space?.panels else { return Request() }
        let theme = pass.theme
        names = ids.map {
            let written = look.written(panels[$0]?.title.value ?? $0)
            let shown = look.shown(written)
            return (
                written, shown,
                max(
                    2 * theme[hasArrow ? .space5 : .space6] + width(shown, theme, bold: true), theme[.sizeTarget])
            )
        }
        let target = theme[.sizeTarget]
        let tall = hasArrow ? theme[.sizeHead] : max(theme[.sizeControl], target)
        arrow = hasArrow ? max(tall, target) : 0
        // The one in front with as much of its name as says something, and the sign of the menu that holds the others.
        let front = names.indices.contains(frontPlace) ? names[frontPlace] : (written: "", shown: "", wide: 0)
        let short = width(front.shown.prefix(Self.nameLetters) + Words.cutMark, theme, bold: true) + 2 * theme[.space2]
        let least = min(front.wide, max(short.rounded(.up), target)) + (names.count > 1 ? target : 0)
        return Request(
            least: CGSize(width: arrow + least, height: tall),
            wanted: CGSize(width: names.reduce(arrow) { $0 + $1.wide }, height: tall))
    }

    /// The count or the note of the panel in front, as it is shown.
    private var note: String { surface.flatMap { owner?.head.afterTitle($0.look) } ?? "" }

    /// The tabs that show in a bar this wide: the first ones that fit beside the widest actions of the stack. A front one
    /// that is not among them takes the place of the last.
    private func fitting(_ width: Double, _ sign: Double) -> Range<Int> {
        let free = width - arrow - widestEnds
        guard names.reduce(0, { $0 + $1.wide }) > free else { return names.indices }
        func fit(_ room: Double) -> Range<Int> {
            var used = 0.0
            let end = names.firstIndex { name in
                used += name.wide
                return used > room
            }
            return 0..<(end ?? names.count)
        }
        let first = fit(free - sign)
        return first.contains(frontPlace) ? first : fit(free - sign - names[frontPlace].wide)
    }

    /// How much of a bar this wide the arrow and the tabs take, with the sign of the menu.
    func tabsEnd(_ width: Double, _ theme: Theme) -> Double {
        guard names.indices.contains(frontPlace) else { return 0 }
        let (shown, sign) = (fitting(width, theme[.sizeTarget]), theme[.sizeTarget])
        let front = shown.contains(frontPlace) ? 0 : names[frontPlace].wide
        return names[shown].reduce(arrow + front + (shown.count == names.count ? 0 : sign)) { $0 + $1.wide }
    }

    override func arrangeRest(_ pass: LayoutPass) {
        guard names.indices.contains(frontPlace) else { return }
        let theme = pass.theme
        let room = max(frame.width - taken - led - arrowBox.maxX, 0)
        let sign = theme[.sizeTarget]
        let shown = Set(fitting(frame.width, sign)).union([frontPlace])
        let all = shown.count == names.count
        var start = arrowBox.maxX
        let new = names.indices.map { place in
            guard shown.contains(place) else { return CGRect.null }
            // Only the front one is ever cut: alone with the sign it may have less room than its name.
            let wide =
                place == frontPlace ? min(names[place].wide, max(room - (all ? 0 : sign), sign)) : names[place].wide
            defer { start += wide }
            return CGRect(x: start, y: 0, width: wide, height: line)
        }
        let sits = all ? nil : CGRect(x: start, y: 0, width: sign, height: line)
        if new != boxes || sits != more { changed() }
        (boxes, more) = (new, sits)
        ledAt = end + theme[.space7]
    }

    override var ringBox: CGRect { boxes.indices.contains(frontPlace) ? inside(boxes[frontPlace]) : super.ringBox }

    override var filled: CGRect? { !hasArrow && boxes.indices.contains(frontPlace) ? boxes[frontPlace] : nil }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        let top = (line - painter.lineHeight()) / 2
        if hasArrow { drawArrow(painter) }
        for (place, box) in boxes.enumerated() where place < names.count && !box.isNull {
            let isFront = place == frontPlace
            let side = names[place].wide > box.width ? theme[.space2] : theme[hasArrow ? .space5 : .space6]
            var name = names[place].shown
            if isFront {
                let whole = name
                name = cut(name, to: box.width - 2 * side, size: theme[.textBody]) { painter.width(of: $0, bold: true) }
                name = worth(name, of: whole, Self.nameLetters)
                if hasArrow {
                    let thick = theme[.lineFocus]
                    painter.fill(CGRect(x: box.minX, y: box.maxY - thick, width: box.width, height: thick), .accent)
                } else {
                    painter.fill(box, .solid)
                }
            }
            let wide = painter.width(of: name, bold: isFront)
            painter.text(
                name, at: CGPoint(x: box.midX - wide / 2, y: top),
                isFront ? (hasArrow ? .ink : .onSolid) : .muted, bold: isFront)
            divide(at: box.maxX, painter)
        }
        if let more {
            let mark = theme[.sizeIcon]
            painter.stroke(
                Icon.Name.more.strokes, grid: IconShapes.grid,
                in: CGRect(x: more.midX - mark / 2, y: more.midY - mark / 2, width: mark, height: mark), .muted)
            divide(at: more.maxX, painter)
        }
        // The count or the note of the panel in front starts after the names, as it does after the title of a panel alone. Between
        // the names it would move those after it with every tab that is brought to the front.
        let told = note
        (cutNote, leavesNoteOut) = (nil, !told.isEmpty)
        if !told.isEmpty {
            let start = end + led + theme[.space3]
            let room = whole.maxX - taken - theme[.space3] - start
            if room > 0 {
                let shown = fittedNote(told) { after($0, to: room, painter) }
                leavesNoteOut = shown.isEmpty
                if shown != told, !leavesNoteOut { cutNote = CGRect(x: start, y: 0, width: room, height: line) }
                painter.text(shown, at: CGPoint(x: start, y: top), .muted)
            }
        }
        drawCovered(painter)
        guard hasArrow else {
            return painter.outline(CGRect(x: 0, y: 0, width: end, height: whole.height), .edge)
        }
        painter.rule(across: CGRect(x: 0, y: whole.maxY - theme[.lineThin] / 2, width: whole.width, height: 0))
    }

    /// Where the last name or the sign of the menu ends.
    private var end: Double {
        if let more { return more.maxX }
        return boxes.reduce(0) { $1.isNull ? $0 : max($0, $1.maxX) }
    }

    /// The line between two tabs: in a row the outline around them all ends it.
    private func divide(at x: Double, _ painter: Painter) {
        guard hasArrow || x < end else { return }
        painter.upright(at: x - painter.theme[.lineThin], tall: line, hasArrow ? .line : .edge)
    }

    // "Spoken: 'stage, tab, 1 of 2, selected'." One in the menu is a tab like the others, where the sign stands.
    override var items: [Item] {
        guard names.indices.contains(frontPlace) else { return [] }
        return boxes.indices.filter { $0 < names.count }.map { place in
            var item = Item(
                .tab(place: place + 1, count: ids.count, selected: place == frontPlace), name: names[place].written,
                box: boxes[place].isNull ? more ?? .zero : boxes[place],
                press: { [weak self] in self?.bring(place, self?.desk) })
            item.hasFocus = hasFocus && place == frontPlace
            return item
        } + (hasArrow ? [arrowItem(names[frontPlace].written)] : [])
    }
}
