import CoreGraphics

/// A set of tools of which one is active: select, split, slip (CONTROLS, "Tool strip").
///
/// ```swift
/// ToolStrip(["tool.select", "tool.split", "tool.slip"], selected: tool, showsNames: toolNames)
/// ```
///
/// Each tool is a command: the strip shows its picture, its name and its key, and fills the active one. A
/// click, space or return on a tool, or the tool's own key from anywhere in the window, runs its command, and
/// a tool's command that ran, from a menu or command search too, writes its id into `selected`. A tool whose
/// command cannot run now is off, and an id the app has no command for is left out.
///
/// One more item, the last one, hides the names and, in the same spot, shows them again. A strip that runs
/// across keeps the length it has with the names shown, so that the item stays where it is: the tools get
/// narrower and stand from the start. Hidden names are still spoken. A tool without a picture keeps its name.
///
/// Tools in two groups are two strips with the same `selected` and `showsNames`, of which one has that item:
///
/// ```swift
/// ToolStrip(["tool.select", "tool.split"], selected: tool, showsNames: toolNames)
/// Panel("More tools", folded: folded) {
///     ToolStrip(["tool.roll", "tool.slip"], selected: tool, showsNames: toolNames, hasNamesItem: false)
/// }
/// ```
///
/// The arrow keys move between the tools; tab enters and leaves the strip as one stop. A screen reader says
/// "tools", then each tool with its place, whether it is selected, and its key.
///
/// Cost: one node for the whole strip; a change draws the strip again and nothing else. It watches the app's
/// commands.
public struct ToolStrip: BuiltIn {
    let tools: [String]
    let selected: Value<String>
    let showsNames: Value<Bool>
    let hasNamesItem: Bool
    let axis: Axis

    /// A strip of the tools with these command ids.
    /// - Parameters:
    ///   - selected: the id of the active tool. The strip reads and writes it.
    ///   - showsNames: true while the names and keys show. The strip's own item flips it; keep it with the app's
    ///     settings to have the choice last.
    ///   - hasNamesItem: false leaves out the item that hides the names, where another strip has it.
    public init(
        _ tools: [String], selected: Value<String>, showsNames: Value<Bool>, hasNamesItem: Bool = true,
        _ axis: Axis = .down
    ) {
        self.tools = tools
        self.selected = selected
        self.showsNames = showsNames
        self.hasNamesItem = hasNamesItem
        self.axis = axis
    }

    func node() -> Node { ToolStripNode(self) }
}

@MainActor final class ToolStripNode: ControlNode {
    /// One tool as its command is now.
    @MainActor private struct Tool {
        var id: String
        var written: String
        var shown = ""
        var icon: Icon.Name?
        var keys: [Key]
        var hint = ""
        var hintNow: (@MainActor () -> String)?
        var offHint: () -> String = { "" }
        var enabled: Reading<Bool>?
        var isOff: Bool { enabled?.value == false }
        /// What its tooltip and the hint line say: why it cannot be used, while it is off and its command says.
        var told: String {
            let why = isOff ? offHint() : ""
            if !why.isEmpty { return why }
            let now = hintNow?() ?? ""
            return now.isEmpty ? hint : now
        }
    }

    /// What stands at one place of the strip.
    private enum Slot: Equatable {
        case tool(Int)
        case names
    }

    private let strip: ToolStrip
    private var bound: Watch?
    private var ran: Watch?
    private var following: [Watch] = []
    private var tools: [Tool] = []
    /// The places in reading order, and the click area of each, counted from the node's corner.
    private var slots: [Slot] = []
    private var boxes: [CGRect] = []
    private var namesShown = ""
    /// The place the keyboard is on, and the one the pointer is over.
    private var at = 0
    private var pointed: Int?

    init(_ strip: ToolStrip) {
        self.strip = strip
        super.init(when: nil)
        follow(strip.selected)
        follow(strip.showsNames)
    }

    override func joined() {
        guard let book = surface?.commands else { return }
        bound = book.watch(strip.tools) { [weak self] in self?.bind() }
        // The tool is the one whose command ran last, wherever it was run from.
        ran = book.watchRuns { [weak self] id in
            guard let self, strip.tools.contains(id) else { return }
            strip.selected.value = id
        }
        bind()
    }

    /// Takes each tool's name, picture, keys and "can run" from its command, as they are now.
    private func bind() {
        guard let surface, let book = surface.commands else { return }
        let look = surface.look
        tools = strip.tools.compactMap { id in
            guard let found = book.find(id) else { return nil }
            var tool = Tool(
                id: id, written: look.written(found.name), icon: found.icon, keys: book.keys(of: id),
                hint: look.written(found.hint), enabled: surface.enabled(found))
            tool.offHint = { [weak surface] in look.written(surface.flatMap { found.offHintIn?($0) } ?? found.offHint) }
            if let now = found.hintNow { tool.hintNow = { look.written(now()) } }
            return tool
        }
        following = tools.compactMap { tool in tool.enabled?.watch { [weak self] in self?.changed() } }
        let places = tools.indices.map(Slot.tool)
        slots = strip.hasNamesItem ? places + [.names] : places
        at = max(0, min(at, slots.count - 1))
        valueChanged()
    }

    // Names shown or hidden change what the strip needs; the active tool only what it draws.
    override func valueChanged() {
        resized()
        changed()
    }

    private func select(_ slot: Slot) {
        switch slot {
        case .names: strip.showsNames.value.toggle()
        case .tool(let place):
            let tool = tools[place]
            guard !tool.isOff else { return }
            surface?.commands?.run(tool.id, on: surface)
        }
    }

    private func press(at place: Int) {
        guard slots.indices.contains(place) else { return }
        at = place
        select(slots[place])
        changed()
    }

    // Left is "before" as the part reads it: in a right-to-left window the surface hands it the right arrow.
    override func key(_ key: Key) -> Bool {
        switch key {
        case .left, .up: step(-1)
        case .right, .down: step(1)
        case .space, .return: if slots.indices.contains(at) { select(slots[at]) }
        default: return false
        }
        changed()
        return true
    }

    /// To the next place that way that is no tool turned off; at the end it stays.
    private func step(_ by: Int) {
        var new = at + by
        while slots.indices.contains(new) {
            if case .tool(let place) = slots[new], tools[place].isOff { new += by } else { break }
        }
        guard slots.indices.contains(new) else { return }
        at = new
        // "At once on keyboard focus when the user moves by keyboard": an arrow key moves inside the strip.
        if let told = told(at: nil) { surface?.showTip(told, for: self) }
    }

    override func focusChanged() {
        // The keyboard enters at the active tool, as it enters a choice at the option that is taken.
        if hasFocus, let active = tools.firstIndex(where: { $0.id == strip.selected.value }) {
            at = slots.firstIndex(of: .tool(active)) ?? at
        }
        changed()
    }

    private func tool(for key: Key) -> Int? { tools.firstIndex { !$0.isOff && $0.keys.contains(key) } }

    override func isOwnKey(_ key: Key) -> Bool { tool(for: key) != nil }

    override func ownKeyPressed(_ key: Key) {
        guard let place = tool(for: key), let slot = slots.firstIndex(of: .tool(place)) else { return }
        press(at: slot)
    }

    override func pointerOver(_ over: Bool) {
        super.pointerOver(over)
        if !over { point(at: nil) }
    }

    override func pointerAt(_ point: CGPoint) { self.point(at: boxes.firstIndex { $0.contains(point) }) }

    private func point(at place: Int?) {
        guard place != pointed else { return }
        pointed = place
        changed()
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        super.pointerUp(at: point, inside: inside)
        if inside, let place = boxes.firstIndex(where: { $0.contains(point) }) { press(at: place) }
    }

    /// True for a tool that shows its name: all of them while names show, and one that has no picture always.
    private func isNamed(_ tool: Tool) -> Bool { strip.showsNames.value || tool.icon == nil }

    /// The words "hide names" start where the names of the tools under each other do: after their pictures.
    private func namesIndent(_ theme: Theme) -> Double {
        strip.axis == .down && tools.contains { $0.icon != nil } ? theme[.sizeIcon] + theme[.space3] : 0
    }

    /// The width of an item with the names shown or hidden.
    private func wide(_ slot: Slot, _ theme: Theme, named: Bool) -> Double {
        let (pad, side, gap) = (theme[.space6], theme[.sizeIcon], theme[.space3])
        let bare = max(side + 2 * theme[.space2], theme[.sizeTarget])
        switch slot {
        case .names:
            return named ? 2 * pad + namesIndent(theme) + width(namesShown, theme) : bare
        case .tool(let place):
            let tool = tools[place]
            guard named || tool.icon == nil else { return bare }
            // Measured bold, as the active one is drawn, so that no tool moves when another is taken.
            var wide = 2 * pad + width(tool.shown, theme, bold: true)
            if tool.icon != nil { wide += side + gap }
            if let key = tool.keys.first { wide += theme[.space4] + width(key.signs, theme, size: .textSmall) }
            return max(wide, theme[.sizeTarget])
        }
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        for place in tools.indices { tools[place].shown = look.shown(tools[place].written) }
        namesShown = look.shown(Words.hideNames)
        let tall = max(theme[.sizeRow], theme[.sizeTarget])
        let widths = slots.map { wide($0, theme, named: strip.showsNames.value) }
        var size = CGSize.zero
        switch strip.axis {
        case .down:
            size = CGSize(width: widths.max() ?? 0, height: tall * Double(slots.count))
            boxes = slots.indices.map { CGRect(x: 0, y: tall * Double($0), width: size.width, height: tall) }
        case .across:
            // The strip keeps the length it has with the names shown, so that "hide names", its last item,
            // stays in its spot. The tools stand from the start; the room they leave lies before that item.
            let full = strip.hasNamesItem ? slots.map { wide($0, theme, named: true) } : widths
            size = CGSize(width: full.reduce(0, +), height: tall)
            var x = 0.0
            boxes = slots.indices.map { place in
                if slots[place] == .names {
                    return CGRect(x: size.width - full[place], y: 0, width: full[place], height: tall)
                }
                defer { x += widths[place] }
                return CGRect(x: x, y: 0, width: widths[place], height: tall)
            }
        }
        return Request(least: size, wanted: size)
    }

    // A strip that is given more width than its names need has its rows from edge to edge, as a list has.
    override func arrange(_ pass: LayoutPass) {
        guard strip.axis == .down else { return }
        for place in boxes.indices { boxes[place].size.width = frame.width }
    }

    override var ringBox: CGRect {
        boxes.indices.contains(at) ? boxes[at] : CGRect(origin: .zero, size: frame.size)
    }

    override var filled: CGRect? {
        guard slots.indices.contains(at), case .tool(let index) = slots[at] else { return nil }
        return tools[index].id == strip.selected.value && !tools[index].isOff ? ringBox : nil
    }

    private func draw(_ icon: Icon.Name, in box: CGRect, named: Bool, _ ink: Token<Color>, _ painter: Painter) {
        let (theme, side) = (painter.theme, painter.theme[.sizeIcon])
        // In rows that are wider than a picture needs, the pictures stay at the start.
        let bare = min(box.width, max(side + 2 * theme[.space2], theme[.sizeTarget]))
        let x = box.minX + (named ? theme[.space6] : (bare - side) / 2)
        painter.stroke(
            icon.strokes, grid: IconShapes.grid, in: CGRect(x: x, y: box.midY - side / 2, width: side, height: side),
            ink)
    }

    /// The first and the last box of a strip on its own end in its corners.
    private func fill(_ box: CGRect, _ color: Token<Color>, _ painter: Painter) {
        guard !liesOnPanelsEdge else { return painter.fill(box, color) }
        painter.rounded(CGRect(origin: .zero, size: frame.size)) { painter.fill(box, color) }
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let line = painter.lineHeight()
        for (place, box) in boxes.enumerated() where place < slots.count {
            let over = place == pointed
            switch slots[place] {
            case .names:
                if over { fill(box, isPressed ? .track : .tint, painter) }
                let named = strip.showsNames.value
                // The words take the names away and a plus brings them back, in the same spot.
                let down = strip.axis == .down
                if named {
                    let x = box.minX + theme[.space6] + namesIndent(theme)
                    painter.text(namesShown, at: CGPoint(x: x, y: box.midY - line / 2), over ? .ink : .muted)
                } else {
                    draw(.add, in: box, named: !down, over ? .ink : .muted, painter)
                }
                // A line between the tools and what is no tool: a rule (CONTROLS, "Rule").
                let edge = CGRect(x: box.minX, y: box.minY, width: down ? box.width : 0, height: down ? 0 : box.height)
                let half = theme[.lineThin] / 2
                painter.outline(edge.insetBy(dx: down ? 0 : -half, dy: down ? -half : 0), .line)
            case .tool(let index):
                let tool = tools[index]
                let (active, named) = (tool.id == strip.selected.value, isNamed(tool))
                if active {
                    fill(box, tool.isOff ? .track : .solid, painter)
                } else if over, !tool.isOff {
                    fill(box, isPressed ? .track : .tint, painter)
                }
                let ink: Token<Color> = tool.isOff ? .off : (active ? .onSolid : .ink)
                var x = box.minX + theme[.space6]
                if let icon = tool.icon {
                    draw(icon, in: box, named: named, ink, painter)
                    x += theme[.sizeIcon] + theme[.space3]
                }
                guard named else { continue }
                painter.text(tool.shown, at: CGPoint(x: x, y: box.midY - line / 2), ink, bold: active)
                guard let key = tool.keys.first else { continue }
                let end = box.maxX - theme[.space6] - painter.width(of: key.signs, size: .textSmall)
                painter.text(
                    key.signs, at: CGPoint(x: end, y: box.midY - painter.lineHeight(.textSmall) / 2),
                    size: .textSmall, tool.isOff ? .off : (active ? .onSolid : .muted))
            }
        }
        if !liesOnPanelsEdge { painter.outline(CGRect(origin: .zero, size: frame.size), .edge, rounded: true) }
    }

    /// True where it runs down a panel without room round its parts (`Panel(padding:)`), from side to side: the panel's
    /// outline is there.
    var liesOnPanelsEdge: Bool {
        guard strip.axis == .down else { return false }
        let panel = sequence(first: self as Node, next: \.parent).lazy.compactMap { $0 as? PanelNode }.first
        return panel.map { frame.minX <= $0.frame.minX && frame.maxX >= $0.frame.maxX } ?? false
    }

    override func toldBox(at point: CGPoint?) -> CGRect {
        let place = point.map { at in boxes.firstIndex { $0.contains(at) } } ?? at
        return place.flatMap { boxes.indices.contains($0) ? boxes[$0] : nil } ?? super.toldBox(at: point)
    }

    // A tool says its name, its key and what it does: with the names hidden, its tooltip is where they show.
    override func told(at point: CGPoint?) -> Told? {
        let place = point.map { at in boxes.firstIndex { $0.contains(at) } } ?? at
        guard let place, slots.indices.contains(place) else { return nil }
        guard case .tool(let index) = slots[place] else {
            // A plus alone does not say what it does; "hide names" is its own words.
            return strip.showsNames.value ? nil : Told(name: Words.showNames, key: nil, line: "")
        }
        let tool = tools[index]
        guard !tool.told.isEmpty || !strip.showsNames.value else { return nil }
        return Told(name: tool.written, key: tool.keys.first, line: tool.told)
    }

    override var items: [Item] {
        zip(slots, boxes).enumerated().map { place, slot in
            var item: Item
            switch slot.0 {
            case .names:
                let name = strip.showsNames.value ? Words.hideNames : Words.showNames
                item = Item(.button, name: name, box: slot.1) { [weak self] in self?.press(at: place) }
            case .tool(let index):
                let tool = tools[index]
                let active = tool.id == strip.selected.value
                // "split, 2 of 3, not selected, C": its place among the tools, its state, its key.
                var said = Words.listed(
                    Words.place(index + 1, of: tools.count), active ? Words.selected : Words.notSelected)
                if let key = tool.keys.first { said = Words.listed(said, key.spoken) }
                item = Item(
                    .option(on: active, of: Words.tools), name: tool.written, value: said, box: slot.1,
                    press: tool.isOff ? nil : { [weak self] in self?.press(at: place) })
                item.isOff = tool.isOff
                item.hint = tool.hint
            }
            item.hasFocus = hasFocus && place == at
            return item
        }
    }
}
