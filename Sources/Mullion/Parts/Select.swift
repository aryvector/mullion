import CoreGraphics

/// One of many, where only the one that is selected needs to be seen (CONTROLS, "Select").
///
/// ```swift
/// let textCase = Value(1)
/// Select("Case", options: ["As written", "Lowercase", "Uppercase"], selected: textCase)
/// ```
///
/// Closed, it shows its label, the selected option and an arrow. A click, space, return or the down arrow
/// opens a menu of the options, with the selected one ticked and lying over the select where the window has
/// room. In the menu the arrows move, typing jumps to a name, return selects, and escape closes and keeps the
/// old one. A screen reader says the label, "pop-up button" and the option.
///
/// It is as wide as its longest option. With `.width(.fill)` it takes the room there is: in less than that the option it
/// shows is cut, and whole in its tooltip. The menu is as wide as the longest option all the same.
///
/// Cost: one node; the menu exists only while it is open.
public struct Select: BuiltIn {
    let label: String
    /// False where `labelled()` draws the label beside the select.
    var showsLabel = true
    let options: [String]
    let selected: Value<Int>
    let tried: Value<Int?>?
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?

    /// A select that reads and writes the place of the selected option in `options`, counted from 0.
    /// - Parameters:
    ///   - label: looked up in the app's strings table, shown over the select and spoken as its name.
    ///   - tried: the option the pointer or the arrow keys moved to in the open menu, so that the app can show what it
    ///     would do. Nil before the first move and once the menu is closed. Make it with `undo: false`.
    ///   - mixed: true while the things it sets differ. It then reads "mixed", and the first select sets all.
    ///   - enabled: while it reads false the select is off.
    public init(
        _ label: String, options: [String], selected: Value<Int>, tried: Value<Int?>? = nil,
        mixed: Reading<Bool>? = nil, when enabled: Reading<Bool>? = nil
    ) {
        self.label = label
        self.options = options
        self.selected = selected
        self.tried = tried
        self.mixed = mixed
        self.enabled = enabled
    }

    func node() -> Node { SelectNode(self) }
}

@MainActor final class SelectNode: ControlNode {
    private let select: Select
    private var label = (written: "", shown: "")
    private var names: [(written: String, shown: String)] = []
    /// The box of the closed select, counted from the node's corner.
    private(set) var box = CGRect.zero
    private var top = 0.0
    private var inset = 0.0
    private var arrow = 0.0
    private var row = 0.0
    private var fitted = FittedText()
    private(set) var isCut = false
    private weak var menu: MenuNode?

    init(_ select: Select) {
        self.select = select
        super.init(when: select.enabled)
        follow(select.selected)
        if let mixed = select.mixed { follow(mixed) }
    }

    private var isMixed: Bool { select.mixed?.value == true }
    private var current: Int? {
        isMixed || !select.options.indices.contains(select.selected.value) ? nil : select.selected.value
    }
    private var isOpen: Bool { menu != nil && surface?.overlay === menu }

    /// What the closed select shows.
    var resting: String {
        if let current, current < names.count { return names[current].shown }
        return isMixed ? (surface?.look.shown(Words.mixed) ?? Words.mixed) : ""
    }

    override func act() { isOpen ? close() : open() }

    override var hasMenu: Bool { true }

    override func openMenu() {
        guard !isOff, !isOpen else { return }
        // Its menu closes with its focus.
        surface?.focus(self)
        open()
    }

    override func key(_ key: Key) -> Bool {
        guard !isOff else { return false }
        if isOpen, let menu { return menu.key(key) }
        if key == .down {
            open()
            return true
        }
        return super.key(key)
    }

    // The menu belongs to the select that has the focus.
    override func focusChanged() { if !hasFocus { close() } }

    override func valueChanged() {
        if isOff { close() }
        super.valueChanged()
    }

    private func open() {
        guard let surface, !isOff, !names.isEmpty else { return }
        let rows = names.enumerated().map { MenuRow(name: $1.written, isTicked: $0 == current) }
        let node = MenuNode(rows, named: label.written, least: box.width, highlighted: current ?? 0) {
            [weak self] index in
            guard let self else { return }
            select.selected.set(index, forAll: isMixed)
            close()
        } close: { [weak self] in
            self?.close()
        }
        if let tried = select.tried { node.lit = { tried.value = $0 } }
        menu = node
        let (lifted, tall) = (current ?? 0, row)
        surface.open(node, for: self) { [weak self, weak node] size, _ in
            guard let self else { return .zero }
            // The selected option lies over the select, where the window has room, also after the select
            // moved with its window.
            let anchor = onSurface(box)
            let over = node?.row(lifted) ?? .zero
            return CGRect(
                x: anchor.minX, y: anchor.midY - tall / 2 - over.minY, width: max(size.width, anchor.width),
                height: size.height)
        }
        changed()
    }

    private func close() {
        guard isOpen else { return }
        surface?.closeOverlay()
        menu = nil
        changed()
    }

    /// Beside its label it fills where the line of the two was given a width.
    override func ownWish() -> Pair<Wish.Kind> {
        guard let line = parent as? LineNode, line.isLabelled, let given = line.wish.width, given != .hug else {
            return super.ownWish()
        }
        return Pair(width: .fill, height: .hug)
    }

    // "Text that does not fit is cut … The full text is in the tooltip."
    override func told(at point: CGPoint?) -> Told? {
        let told = super.told(at: point)
        return isCut ? Told(name: resting, key: nil, line: told?.line ?? "") : told
    }

    private static func labelTall(_ theme: Theme) -> Double { theme.lineHeight(.textSmall) + theme[.space2] }
    private static func boxTall(_ theme: Theme) -> Double { max(theme[.sizeControl], theme[.sizeTarget]) }
    /// How tall a select with its label is.
    static func tall(_ theme: Theme) -> Double { labelTall(theme) + boxTall(theme) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        label.written = look.written(select.label)
        label.shown = look.shown(label.written)
        names = select.options.map {
            let written = look.written($0)
            return (written, look.shown(written))
        }
        (inset, arrow, row) = (theme[.space3], theme[.sizeIcon], theme[.sizeRow])
        // Under the label there is room for the focus ring, which stands off the box.
        let drawsLabel = select.showsLabel && !label.shown.isEmpty
        top = drawsLabel ? Self.labelTall(theme) : 0
        var words = names.map(\.shown)
        if select.mixed != nil { words.append(look.shown(Words.mixed)) }
        // As wide as its longest option, so it is as wide whatever is selected.
        let widest = words.map { width($0, theme) }.max() ?? 0
        func size(_ word: Double) -> CGSize {
            CGSize(
                width: max(
                    inset + word + theme[.space4] + arrow + inset, theme[.sizeTarget],
                    drawsLabel ? width(label.shown, theme) : 0),
                height: top + Self.boxTall(theme))
        }
        // One that fills is never cut to less than the pointer can rest on, as a text is not.
        return Request(least: size(min(widest, theme[.sizeTarget])), wanted: size(widest))
    }

    override func arrange(_ pass: LayoutPass) {
        let theme = pass.theme
        let (control, area) = (theme[.sizeControl], max(theme[.sizeControl], theme[.sizeTarget]))
        box = CGRect(x: 0, y: pass.onPixels(top + (area - control) / 2), width: frame.width, height: control)
    }

    override var ringBox: CGRect { box }

    override func draw(_ painter: Painter) {
        if top > 0 { painter.text(label.shown, at: .zero, size: .textSmall, isOff ? .off : .muted) }
        if !isOff, isPressed { painter.fill(box, .track, rounded: true) }
        painter.outline(box, isOff ? .line : (isOver || isOpen ? .ink : .edge), rounded: true)
        let line = painter.lineHeight()
        let room = max(box.width - 2 * inset - painter.theme[.space4] - arrow, 0)
        let shown = fitted(resting, to: room, painter)
        isCut = shown != resting
        painter.text(
            shown, at: CGPoint(x: box.minX + inset, y: box.midY - line / 2),
            isOff ? .off : (current == nil ? .muted : .ink))
        painter.stroke(
            Icon.Name.foldArrow.strokes, grid: IconShapes.grid,
            in: CGRect(x: box.maxX - inset - arrow, y: box.midY - arrow / 2, width: arrow, height: arrow),
            isOff ? .off : .muted)
    }

    override var items: [Item] {
        let value = current.map { names.indices.contains($0) ? names[$0].written : "" } ?? (isMixed ? Words.mixed : "")
        return [item(.popUp, name: label.written, value: value)]
    }
}
