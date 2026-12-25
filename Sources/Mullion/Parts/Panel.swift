import CoreGraphics

/// A titled area the user can fold (spec section 8; CONTROLS, "Panel").
///
/// ```swift
/// Panel("tasks", count: tasks.count) {
///     List(tasks, selected: selected, named: "tasks") { Text($0) }
/// } actions: {
///     Button(command: "task.remove")
/// }
/// ```
///
/// Its title bar is `size.head` tall. From its start: the fold arrow, the title in bold, the count or the
/// note, free room, the panel's own actions. The arrow is in the same spot whether the panel is folded or
/// open, and space on the title does what the arrow does. The parts between the first braces are a column
/// under the title bar.
///
/// `id` is the name a saved arrangement knows the panel by; without one it is the title. `folded` is a value
/// of the app's that folds the panel and follows it. `smallest` is the size in points an open panel is never
/// under. `help` is the id of a command that the panel's menu lists.
///
/// Inside `Workspaces` the user moves the panel, stacks it on another as a tab, floats it and hides it.
///
/// Cost: one node for the title bar and the parts of the panel. Folded or hidden, only the title bar: its
/// parts are let go of with what they watched, and built again when it opens.
public struct Panel: BuiltIn {
    let title: String
    let id: String
    let count: Reading<Int>?
    let note: Reading<String>?
    let folded: Value<Bool>?
    let smallest: Double?
    let help: String?
    let content: [any Part]
    let actions: [any Part]

    /// A panel of the parts between the first braces, with the parts between the second at the end of its
    /// title bar.
    public init(
        _ title: String, id: String? = nil, count: Reading<Int>? = nil, note: Reading<String>? = nil,
        folded: Value<Bool>? = nil, smallest: Double? = nil, help: String? = nil,
        @Parts _ content: () -> [any Part], @Parts actions: () -> [any Part] = { [] }
    ) {
        self.title = title
        self.id = id ?? title
        self.count = count
        self.note = note
        self.folded = folded
        self.smallest = smallest
        self.help = help
        self.content = content()
        self.actions = actions()
    }

    func node() -> Node { PanelNode(self) }
}

@MainActor final class PanelNode: Node {
    let panel: Panel
    let head: PanelHeadNode
    /// What stands at its top: its title bar, or the tabs of the stack it is in front of.
    let bar: PanelBarNode
    private let actions: Node?
    /// The panel's parts while it is open. Folded, there are none.
    private(set) var body: Node?
    private var following: Watch?
    private weak var desk: Desk?
    /// The panels it is stacked with, itself among them. Empty for a panel that stands alone.
    let tabs: [String]

    /// `tabs` are the panels it is stacked with, itself among them: it shows in front of them, and a stack
    /// does not fold.
    init(_ panel: Panel, folded: Bool = false, desk: Desk? = nil, tabs: [String] = []) {
        self.panel = panel
        self.desk = desk
        self.tabs = tabs
        head = PanelHeadNode(panel)
        bar = desk.flatMap { tabs.count > 1 ? TabBarNode(tabs, front: panel.id, desk: $0) : nil } ?? head
        if panel.actions.isEmpty {
            actions = nil
        } else {
            let row = LineNode(.across, gap: .space2, align: .center)
            row.adopt(panel.actions.build())
            actions = row
        }
        super.init()
        (head.owner, bar.owner, bar.desk) = (self, self, desk)
        if isStacked || !(panel.folded?.value ?? folded) { body = made() }
        hold(parts)
        following = panel.folded?.watch { [weak self] in
            guard let self, let folded = self.panel.folded?.value else { return }
            set(folded: folded)
        }
    }

    var isStacked: Bool { bar !== head }
    var isFolded: Bool { body == nil }

    // In reading order: the title, its actions, the parts under them.
    private var parts: [Node] { [bar] + [actions, body].compactMap { $0 } }

    private func made() -> Node {
        let column = LineNode(.down, gap: .space4, align: .start, pad: .space6)
        column.wish.width = .fill
        column.adopt(panel.content.build())
        return column
    }

    func set(folded: Bool) {
        guard folded != isFolded, !isStacked else { return }
        if folded {
            // The keyboard is never left on a part that does not show: it goes to the title.
            if let body, surface?.focused?.isInside(body) == true { surface?.focus(bar) }
            body = nil
        } else {
            body = made()
        }
        adopt(parts)
        head.changed()
        surface?.itemsChanged()
        panel.folded?.value = folded
        desk?.fold(panel.id, folded)
    }

    override var clips: Bool { true }

    // In a stack the bar of tabs stands where the title bar was: the panel in front is still told as a group,
    // by its title and its count or note (CONTROLS, "Panel"). A stack does not fold, so it is no open group.
    override var items: [Item] {
        guard isStacked else { return [] }
        let title = surface?.look.written(panel.title) ?? panel.title
        return [Item(.area, name: title, value: head.told, box: CGRect(origin: .zero, size: frame.size))]
    }

    // As tall as its parts ask for, and as tall as its room where one of them fills it.
    override func ownWish() -> Pair<Wish.Kind> {
        Pair(width: .fill, height: body?.held.height == .fill ? .fill : .hug)
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let offered = pass.room
        let tall = pass.theme[.sizeHead]
        let ends = actions?.measure(pass).wanted.width ?? 0
        let top = bar.measure(pass)
        var request = Request(
            least: CGSize(width: top.least.width + ends, height: tall),
            wanted: CGSize(width: top.wanted.width + ends, height: tall))
        guard let body else { return request }
        pass.room = offered
        let asked = body.measure(pass)
        request.least.width = max(request.least.width, asked.least.width, panel.smallest ?? 0)
        request.least.height = max(tall + asked.least.height, panel.smallest ?? 0)
        request.wanted.width = max(request.wanted.width, asked.wanted.width, request.least.width)
        request.wanted.height = max(tall + asked.wanted.height, request.least.height)
        return request
    }

    override func arrange(_ pass: LayoutPass) {
        let tall = min(pass.theme[.sizeHead], frame.height)
        let top = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: tall)
        var taken = 0.0
        if let actions {
            let inset = pass.theme[.space2]
            let size = actions.request.wanted
            taken = min(size.width + 2 * inset, top.width)
            let box = CGRect(
                x: top.width - taken + inset, y: max(tall - size.height, 0) / 2, width: max(taken - 2 * inset, 0),
                height: min(size.height, tall))
            actions.place(in: box.laid(in: top, mirrored: pass.mirrored), pass)
        }
        bar.taken = taken
        bar.place(in: top, pass)
        body?.place(
            in: CGRect(x: frame.minX, y: top.maxY, width: frame.width, height: max(frame.height - tall, 0)), pass)
    }
}

/// The title bar of a panel: the fold arrow, the title, the count or the note. It takes the keyboard, and
/// space folds the panel and opens it.
@MainActor final class PanelHeadNode: PanelBarNode {
    let panel: Panel
    private var title = (written: "", shown: "")
    private var after = FittedText()
    /// Where the arrow is pressed, counted from the bar's corner: the same box, folded or open.
    private(set) var arrowBox = CGRect.zero

    init(_ panel: Panel) {
        self.panel = panel
        super.init(when: nil)
        if let count = panel.count { follow(count) }
        if let note = panel.note { follow(note) }
    }

    var isFolded: Bool { owner?.isFolded ?? false }

    /// The count or the note, as it is written.
    var told: String {
        if let count = panel.count { return String(count.value) }
        // In a stack this head is in no window: the bar of tabs shows what it says.
        let look = (owner?.surface ?? surface)?.look
        return panel.note.map { look?.written($0.value) ?? $0.value } ?? ""
    }

    override func valueChanged() {
        (owner?.bar ?? self).changed()
    }

    // A press on the arrow folds. A press on the rest of the bar gives it the keyboard and no more. Space
    // on the title does what the arrow does.
    override func act() {
        if let upAt, !(arrowBox.contains(upAt) && downAt.map(arrowBox.contains) == true) { return }
        owner?.set(folded: !isFolded)
    }

    // Over the arrow, and with the keyboard on the title, where space folds: what the arrow does. Over
    // the rest of a title that can be dragged: that.
    override func told(at point: CGPoint?) -> Told? {
        if point.map(arrowBox.contains) != false {
            return Told(
                name: isFolded ? Words.unfold(title.written) : Words.fold(title.written),
                key: point == nil ? surface?.commands?.keys(of: Standard.foldPanel).first : nil,
                line: isFolded ? Words.unfoldHint : Words.foldHint)
        }
        return desk == nil ? nil : Told(name: title.written, key: nil, line: Words.panelTitleHint)
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        title.written = look.written(panel.title)
        title.shown = look.shown(title.written)
        let tall = theme[.sizeHead]
        let least = max(tall, theme[.sizeTarget]) + width(title.shown, theme, bold: true) + theme[.space3]
        return Request(
            least: CGSize(width: least, height: tall),
            wanted: CGSize(width: least + theme[.space3] + width(look.shown(told), theme), height: tall))
    }

    override func arrange(_ pass: LayoutPass) {
        let side = max(frame.height, pass.theme[.sizeTarget])
        arrowBox = CGRect(x: 0, y: (frame.height - side) / 2, width: side, height: side)
    }

    /// What stands after the title: the count or the note, and the word "folded" while it is.
    /// The word for folded is left out where there is no room for it: the arrow says it already.
    func afterTitle(_ look: Look, fits: (String) -> Bool = { _ in true }) -> String {
        let words = [told, isFolded ? Words.folded : ""].filter { !$0.isEmpty }
        let whole = look.shown(words.joined(separator: " · "))
        return fits(whole) ? whole : look.shown(told)
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        let mark = theme[.sizeIcon]
        if isPressed, downAt.map(arrowBox.contains) == true { painter.fill(arrowBox, .track) }
        // CONTROLS, "Panel": folded, "the arrow points along the reading direction". An icon keeps its shape
        // in a part that is turned round: this one is turned with it.
        var strokes = (isFolded ? Icon.Name.foldArrowClosed : .foldArrow).strokes
        if painter.flip != nil { strokes = strokes.map { $0.turned(in: IconShapes.grid) } }
        painter.stroke(
            strokes, grid: IconShapes.grid,
            in: CGRect(x: arrowBox.midX - mark / 2, y: arrowBox.midY - mark / 2, width: mark, height: mark),
            isOver ? .ink : .muted)
        let top = whole.midY - painter.lineHeight() / 2
        painter.text(title.shown, at: CGPoint(x: arrowBox.maxX, y: top), bold: true)
        let start = arrowBox.maxX + painter.width(of: title.shown, bold: true) + theme[.space3]
        let room = whole.maxX - taken - theme[.space3] - start
        if let look = surface?.look, room > 0 {
            let said = afterTitle(look) { painter.width(of: $0) <= room }
            painter.text(after(said, to: room, painter), at: CGPoint(x: start, y: top), .muted)
        }
        painter.rule(across: CGRect(x: 0, y: whole.maxY - theme[.lineThin] / 2, width: whole.width, height: 0))
    }

    // "Spoken: 'kinds, 3, group, expanded'. The fold arrow: 'fold kinds, button'."
    override var items: [Item] {
        var group = item(.group(open: !isFolded), name: title.written, value: told)
        group.press = nil
        let arrow = Item(
            .button, name: isFolded ? Words.unfold(title.written) : Words.fold(title.written), box: arrowBox,
            press: { [weak self] in self?.act() })
        return [group, arrow]
    }
}
