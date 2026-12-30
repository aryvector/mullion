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
/// note, the parts of `leading`, free room, the panel's own actions. The arrow is in the same spot whether the panel
/// is folded or open, and space on the title does what the arrow does. The parts between the first braces are a
/// column under the title bar.
///
/// ```swift
/// Panel("timeline", note: length) {
///     Tracks()
/// } leading: {
///     ToggleButton(command: "view.snap")
/// } actions: {
///     Button(command: "view.fit")
/// }
/// ```
///
/// `id` is the name a saved arrangement knows the panel by; without one it is the title. `folded` is a value
/// of the app's that folds the panel and follows it. In a workspace it is true as well while the panel's area is folded for
/// want of room: set to false, the panel shows, and another area that may fold does. `smallest` is the size in points an open panel is never
/// under. `padding` is the room round its parts: `.space0` where they go from edge to edge, as the rows of a list do.
/// `help` is the id of a command that the panel's menu lists.
///
/// Inside `Workspaces` the user moves the panel, stacks it on another as a tab, floats it and hides it. With `hidden` it
/// starts out of sight there, until the user ticks it in the layout menu or the `front` of its `Tabs` names it; "reset
/// this workspace" hides it again. Anywhere else nothing would bring it back, and `hidden` changes nothing.
/// `shown` is a value of the app's that is false while the panel is hidden, whoever hid it. Set to false, it hides the panel as
/// the user would; set to true, it brings the panel to the front, and the keyboard stays where it is. False from the start, the
/// panel starts hidden. Give each panel a value of its own.
///
/// Cost: one node for the title bar and the parts of the panel. Folded or hidden, only the title bar: its
/// parts are let go of with what they watched, and built again when it opens.
public struct Panel: BuiltIn {
    let title: Reading<String>
    /// True for a title that follows a value: it may grow to any length, so it is cut and pushes nobody away.
    let titleFollows: Bool
    let id: String
    let count: Reading<Int>?
    let note: Reading<String>?
    let folded: Value<Bool>?
    var hidden: Bool
    let shown: Value<Bool>?
    let smallest: Double?
    let padding: Token<Double>
    let help: String?
    let content: [any Part]
    let leading: [any Part]
    let actions: [any Part]

    /// A panel of the parts between the first braces, with the parts of `leading` after the title in its title bar and
    /// those of `actions` at the bar's end.
    public init(
        _ title: String, id: String? = nil, count: Reading<Int>? = nil, note: Reading<String>? = nil,
        folded: Value<Bool>? = nil, hidden: Bool = false, shown: Value<Bool>? = nil,
        smallest: Double? = nil, padding: Token<Double> = .space6, help: String? = nil,
        @Parts _ content: () -> [any Part], @Parts leading: () -> [any Part] = { [] },
        @Parts actions: () -> [any Part] = { [] }
    ) {
        self.title = Reading(title)
        titleFollows = false
        self.id = id ?? title
        self.count = count
        self.note = note
        self.folded = folded
        self.hidden = hidden
        self.shown = shown
        self.smallest = smallest
        self.padding = padding
        self.help = help
        self.content = content()
        self.leading = leading()
        self.actions = actions()
    }

    /// The same with a title that follows a value, as the name of what the panel shows. A saved arrangement knows the panel
    /// by its `id`, which stays. A title that finds no room is cut, and whole in its tooltip.
    public init(
        _ title: Reading<String>, id: String, count: Reading<Int>? = nil, note: Reading<String>? = nil,
        folded: Value<Bool>? = nil, hidden: Bool = false, shown: Value<Bool>? = nil,
        smallest: Double? = nil, padding: Token<Double> = .space6, help: String? = nil,
        @Parts _ content: () -> [any Part], @Parts leading: () -> [any Part] = { [] },
        @Parts actions: () -> [any Part] = { [] }
    ) {
        self.title = title
        titleFollows = true
        self.id = id
        self.count = count
        self.note = note
        self.folded = folded
        self.hidden = hidden
        self.shown = shown
        self.smallest = smallest
        self.padding = padding
        self.help = help
        self.content = content()
        self.leading = leading()
        self.actions = actions()
    }

    func node() -> Node { PanelNode(self) }
}

@MainActor final class PanelNode: Node {
    let panel: Panel
    let head: PanelHeadNode
    /// What stands at its top: its title bar, or the tabs of the stack it is in front of.
    let bar: PanelBarNode
    private let leading: LineNode?
    private let actions: LineNode?
    /// The panel's parts while it is open. Folded, there are none.
    private(set) var body: Node?
    /// Its smallest width when it was last open. A workspace, which builds its panels anew, keeps it for them.
    private var openWidth = 0.0
    private var following: Watch?
    private weak var desk: Desk?
    /// The panels it is stacked with, itself among them. Empty for a panel that stands alone.
    let tabs: [String]

    /// `tabs` are the panels it is stacked with, itself among them: it shows in front of them, and the stack folds
    /// as one, with it.
    init(_ panel: Panel, folded: Bool = false, desk: Desk? = nil, tabs: [String] = []) {
        self.panel = panel
        self.desk = desk
        self.tabs = tabs
        head = PanelHeadNode(panel)
        bar = desk.flatMap { tabs.count > 1 || $0.inRow ? TabBarNode(tabs, front: panel.id, desk: $0) : nil } ?? head
        leading = Self.row(panel.leading)
        actions = Self.row(panel.actions)
        super.init()
        (head.owner, bar.owner, bar.desk) = (self, self, desk)
        if !folds || !(panel.folded?.value ?? folded) { body = made() }
        hold(parts)
        following = panel.folded?.watch { [weak self] in
            guard let self, let folded = self.panel.folded?.value else { return }
            set(folded: folded)
        }
    }

    private static func row(_ parts: [any Part]) -> LineNode? {
        guard !parts.isEmpty else { return nil }
        let row = LineNode(.across, gap: .space4, align: .center)
        row.adopt(parts.build())
        return row
    }

    var isStacked: Bool { bar !== head }
    var isFolded: Bool { body == nil }
    /// False for a tab inside another panel, which folds with that one.
    var folds: Bool { desk?.inRow != true }
    /// The room around its bar: a boxed row of tabs stands inside the panel it is in.
    private func around(_ theme: Theme) -> Double { folds ? 0 : theme[.space6] }
    /// A gap under that row, with a line at its foot: what scrolls under it is not cut at the buttons.
    private func under(_ theme: Theme) -> Double { folds ? 0 : theme[.space4] + theme[.lineThin] }

    override var paints: Bool { !folds }
    override func draw(_ painter: Painter) {
        guard !folds, let body else { return }
        let thin = painter.theme[.lineThin]
        painter.rule(
            across: CGRect(x: 0, y: body.frame.minY - frame.minY - thin, width: frame.width, height: thin))
    }

    // In reading order: the title, what follows it, its actions, the parts under them.
    private var parts: [Node] { [bar] + [leading, actions, body].compactMap { $0 } }

    private func made() -> Node {
        let column = LineNode(.down, gap: .space4, align: .start, pad: panel.padding)
        column.wish.width = .fill
        column.adopt(panel.content.build())
        return column
    }

    func set(folded: Bool) {
        guard folds, folded != isFolded else { return }
        if folded {
            // The keyboard is never left on a part that does not show: it goes to the title.
            if let body, surface?.focused?.isInside(body) == true { surface?.focus(bar) }
            body = nil
        } else {
            body = made()
        }
        adopt(parts)
        bar.changed()
        surface?.itemsChanged()
        panel.folded?.value = folded
        desk?.fold(panel.id, folded)
    }

    override var clips: Bool { true }

    // In a stack the bar of tabs stands where the title bar was: the panel in front is still told as a group,
    // by its title and its count or note (CONTROLS, "Panel"), open or folded.
    override var items: [Item] {
        guard isStacked else { return [] }
        let title = surface?.look.written(panel.title.value) ?? panel.title.value
        return [
            Item(.group(open: !isFolded), name: title, value: head.told, box: CGRect(origin: .zero, size: frame.size))
        ]
    }

    // As tall as its parts ask for, and as tall as its room where one of them fills it.
    override func ownWish() -> Pair<Wish.Kind> {
        Pair(width: .fill, height: body?.held.height == .fill ? .fill : .hug)
    }

    /// The room the leading parts take in the bar, with what stands free before and after them.
    private func led(_ wide: Double, _ theme: Theme) -> Double {
        wide > 0 ? theme[.space7] + wide + theme[.space3] : 0
    }

    /// What the actions can do without: a search field that is open there, or a part that fills, makes the panel no wider.
    private var spare: Double { Self.spare(actions) }
    private static func spare(_ actions: LineNode?) -> Double { actions?.children.reduce(0) { $0 + $1.gives } ?? 0 }

    /// The room these measured actions take at the bar's end, with what stands free on both sides of them.
    private static func taken(_ actions: LineNode?, _ theme: Theme) -> Double {
        actions.map { $0.request.wanted.width - spare($0) + 2 * theme[.space2] } ?? 0
    }

    /// What the bar's ends take of the stacked panels that do not show, and the sizes they were measured with.
    private var others: (measures: [String: TokenValue], wide: Double)?

    /// The parts of those panels are built for this alone, once: so a click on a tab leaves the other tabs where they are,
    /// also when its panel has wider actions.
    private func widestOfOthers(_ pass: LayoutPass) -> Double {
        let theme = pass.theme
        if let others, others.measures == theme.measures { return others.wide }
        // Nothing of the app's runs for a part that is never shown, and none of them asks for the keyboard.
        func quiet(_ node: Node) {
            (node.acting, node.askedByValue, node.menuAskedByValue) = ([], nil, nil)
            node.children.forEach(quiet)
        }
        func measured(_ parts: [any Part]) -> LineNode? {
            guard let row = Self.row(parts) else { return nil }
            quiet(row)
            row.surface = surface
            _ = row.measure(pass)
            row.surface = nil
            return row
        }
        let hidden = tabs.compactMap { $0 == panel.id ? nil : desk?.space?.panels[$0] }
        let ends = hidden.map { other in
            led(measured(other.leading).map { Double($0.request.wanted.width) } ?? 0, theme)
                + Self.taken(measured(other.actions), theme)
        }
        let wide = ends.max() ?? 0
        others = (theme.measures, wide)
        return wide
    }

    /// How tall the bar is whose first line is this tall: the actions may go on in more lines.
    private func headTall(_ line: Double) -> Double {
        guard let actions, wrapped != nil else { return line }
        return max(actions.request.wanted.height + 2 * aboveActions(line), line)
    }

    /// The row among the actions that goes on in the next line.
    private var wrapped: WrappedRowNode? { actions?.children.lazy.compactMap { $0 as? WrappedRowNode }.first }

    /// What stands free over the actions: their first line is in the middle of the bar's.
    private func aboveActions(_ line: Double) -> Double {
        guard let actions else { return 0 }
        return max(line - (wrapped?.firstTall ?? actions.request.wanted.height), 0) / 2
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let offered = pass.room
        let around = around(pass.theme)
        bar.led = led(leading.map { Double($0.measure(pass).wanted.width) } ?? 0, pass.theme)
        let top = bar.measure(pass)
        // Actions that wrap go on in a line under the first before the title or a tab gives way to them.
        if wrapped != nil {
            let said = bar is TabBarNode ? top.wanted.width : top.least.width
            pass.room = max(offered - said - bar.led - 2 * around - 2 * pass.theme[.space2], 0)
        }
        _ = actions?.measure(pass)
        let ends = (actions?.request.wanted.width ?? 0) + bar.led + 2 * around
        if let bar = bar as? TabBarNode {
            bar.widestEnds = max(bar.led + Self.taken(actions, pass.theme), widestOfOthers(pass))
        }
        let tall = around + headTall(top.wanted.height) + under(pass.theme)
        let turned = wrapped.map { $0.request.wanted.width - $0.request.least.width } ?? 0
        // The names end where the room round the actions begins. A single title has that room in its own least width.
        let free = actions != nil && bar is TabBarNode ? 2 * pass.theme[.space2] : 0
        var request = Request(
            least: CGSize(width: top.least.width + ends + free - spare - turned, height: tall),
            wanted: CGSize(width: top.wanted.width + ends, height: tall))
        guard let body else { return request }
        pass.room = offered
        let asked = body.measure(pass)
        // A text in it is cut before the panel takes room from what stands beside it.
        request.least.width = max(
            request.least.width, min(asked.least.width, body.narrowest(pass.theme)), panel.smallest ?? 0)
        openWidth = request.least.width
        desk?.openWidths[panel.id] = openWidth
        request.least.height = max(tall + asked.least.height, panel.smallest ?? 0)
        request.wanted.width = max(request.wanted.width, asked.wanted.width, request.least.width)
        request.wanted.height = max(tall + asked.wanted.height, request.least.height)
        return request
    }

    override var keptWidth: Double {
        guard isFolded else { return 0 }
        let kept = desk.map { desk in (tabs + [panel.id]).compactMap { desk.openWidths[$0] }.max() ?? 0 }
        return max(openWidth, kept ?? 0)
    }

    override func arrange(_ pass: LayoutPass) {
        let around = around(pass.theme)
        let tall = min(headTall(bar.request.wanted.height), max(frame.height - around, 0))
        let line = min(bar.request.wanted.height, tall)
        let top = CGRect(
            x: frame.minX + around, y: frame.minY + around, width: max(frame.width - 2 * around, 0), height: tall)
        var (taken, covered) = (0.0, 0.0)
        if let actions {
            let inset = pass.theme[.space2]
            let size = actions.request.wanted
            // An open search field and a part that fills take what the title or the tabs leave.
            let said = (bar as? TabBarNode)?.tabsEnd(top.width, pass.theme) ?? bar.request.least.width
            let room = max(top.width - bar.led - said, size.width - spare + 2 * inset)
            taken = min(size.width + 2 * inset, top.width, spare > 0 ? room : .infinity)
            // Where that is not half of what the field asks for, it lies over them until it shuts.
            let open = actions.children.reduce(0) { $0 + (($1 as? SearchFieldNode)?.gives ?? 0) }
            if open > 0, leading == nil, taken < size.width - spare + open / 2 + 2 * inset {
                covered = min(size.width + 2 * inset, max(top.width - bar.arrowRoom, taken))
            }
            let wide = max(taken, covered)
            let box = CGRect(
                x: top.width - wide + inset, y: aboveActions(line), width: max(wide - 2 * inset, 0),
                height: min(size.height, tall))
            actions.place(in: box.laid(in: top, mirrored: pass.mirrored), pass)
        }
        (bar.taken, bar.covered) = (taken, covered)
        bar.place(in: top, pass)
        if let leading {
            let size = leading.request.wanted
            let box = CGRect(
                x: bar.ledAt, y: max(line - size.height, 0) / 2, width: size.width, height: min(size.height, line))
            leading.place(in: box.laid(in: top, mirrored: pass.mirrored), pass)
        }
        let foot = top.maxY + under(pass.theme)
        body?.place(
            in: CGRect(x: frame.minX, y: foot, width: frame.width, height: max(frame.maxY - foot, 0)), pass)
    }
}

/// The title bar of a panel: the fold arrow, the title, the count or the note. What leads its parts stands after
/// them. It takes the keyboard, and space folds the panel and opens it.
@MainActor final class PanelHeadNode: PanelBarNode {
    let panel: Panel
    private var title = (written: "", shown: "")
    private var after = FittedText()
    private var cut = FittedText()
    private var isCut = false
    /// How wide the count or the note was when the leading parts were placed after it.
    private var afterWide = 0.0

    init(_ panel: Panel) {
        self.panel = panel
        super.init(when: nil)
        followTitle(panel.title)
        if let count = panel.count { follow(count) }
        if let note = panel.note { follow(note) }
    }

    /// The count or the note, as it is written.
    var told: String {
        if let count = panel.count { return String(count.value) }
        // In a stack this head is in no window: the bar of tabs shows what it says.
        let look = (owner?.surface ?? surface)?.look
        return panel.note.map { look?.written($0.value) ?? $0.value } ?? ""
    }

    override func valueChanged() {
        (owner?.bar ?? self).noteChanged()
    }

    // Another length moves the parts that stand after it.
    override func noteChanged() {
        if led > 0, let look = surface?.look, width(afterTitle(look), look.theme) != afterWide { resized() }
        changed()
    }

    override func arrangeRest(_ pass: LayoutPass) {
        guard led > 0, let look = surface?.look else { return }
        let theme = pass.theme
        afterWide = width(afterTitle(look), theme)
        let title = min(
            width(title.shown, theme, bold: true), max(frame.width - taken - led - arrowBox.maxX, 0))
        let start = arrowBox.maxX + title
        let room = max(frame.width - taken - led - start - theme[.space3], 0)
        let said = afterTitle(look) { width($0, theme) <= room }
        let shown = fittedNote(said) { after($0, to: room, size: theme[.textBody]) { width($0, theme) } }
        let wide = min(width(shown, theme), room)
        ledAt = start + (wide > 0 ? theme[.space3] + wide : 0) + theme[.space7]
    }

    // A press on the arrow folds. A press on the rest of the bar gives it the keyboard and no more. Space
    // on the title does what the arrow does.
    override func act() {
        if actsOnArrow { owner?.set(folded: !isFolded) }
    }

    // Over the arrow, and with the keyboard on the title, where space folds: what the arrow does. Over
    // the rest of a title that can be dragged: that.
    override func told(at point: CGPoint?) -> Told? {
        if point.map(arrowBox.contains) != false {
            return arrowTold(title.written, byKey: point == nil)
        }
        if let note = noteTold(at: point) { return note }
        guard desk != nil || isCut || leavesNoteOut else { return nil }
        return Told(name: toldTitle(title.written), key: nil, line: desk == nil ? "" : Words.panelTitleHint)
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        title.written = look.written(panel.title.value)
        title.shown = look.shown(title.written)
        let tall = theme[.sizeHead]
        let (rest, wide) = (max(tall, theme[.sizeTarget]) + theme[.space3], width(title.shown, theme, bold: true))
        return Request(
            least: CGSize(width: rest + (panel.titleFollows ? min(wide, theme[.sizeTarget]) : wide), height: tall),
            wanted: CGSize(width: rest + wide + theme[.space3] + width(look.shown(told), theme), height: tall))
    }

    /// What stands after the title: the count or the note, and the word "folded" while it is.
    /// The word for folded is left out beside a note and where there is no room for it: the arrow says it already.
    func afterTitle(_ look: Look, fits: (String) -> Bool = { _ in true }) -> String {
        let hasNote = panel.count == nil && !told.isEmpty
        let words = [told, isFolded && !hasNote ? Words.folded : ""].filter { !$0.isEmpty }
        let whole = look.shown(words.joined(separator: " · "))
        return fits(whole) ? whole : look.shown(told)
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let whole = CGRect(origin: .zero, size: frame.size)
        drawArrow(painter)
        let top = (line - painter.lineHeight()) / 2
        var name = title.shown
        if panel.titleFollows {
            let room = max(whole.maxX - taken - (led > 0 ? led : theme[.space3]) - arrowBox.maxX, 0)
            name = cut(name, to: room, size: theme[.textBody]) { painter.width(of: $0, bold: true) }
        }
        isCut = name != title.shown
        painter.text(name, at: CGPoint(x: arrowBox.maxX, y: top), bold: true)
        let start = arrowBox.maxX + painter.width(of: name, bold: true) + theme[.space3]
        let room = whole.maxX - taken - (led > 0 ? led : theme[.space3]) - start
        (cutNote, leavesNoteOut) = (nil, !told.isEmpty)
        if let look = surface?.look, room > 0 {
            let said = afterTitle(look) { painter.width(of: $0) <= room }
            let shown = fittedNote(said) { after($0, to: room, painter) }
            leavesNoteOut = shown.isEmpty && !told.isEmpty
            if shown != said, !shown.isEmpty { cutNote = CGRect(x: start, y: 0, width: room, height: line) }
            painter.text(shown, at: CGPoint(x: start, y: top), .muted)
        }
        drawCovered(painter)
        // Among other parts, as in a form, a folded panel is one line of them and divides nothing.
        if isFolded, desk == nil { return }
        painter.rule(across: CGRect(x: 0, y: whole.maxY - theme[.lineThin] / 2, width: whole.width, height: 0))
    }

    // "Spoken: 'kinds, 3, group, expanded'. The fold arrow: 'fold kinds, button'."
    override var items: [Item] {
        var group = item(.group(open: !isFolded), name: title.written, value: told)
        group.press = nil
        return [group, arrowItem(title.written)]
    }
}
