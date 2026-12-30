import CoreGraphics

/// Exactly one of a few things that are all worth seeing (CONTROLS, "Choice").
///
/// ```swift
/// Choice("Export preset", options: ["Faster export", "Smaller file"], selected: preset)
/// ```
///
/// A row of names of which one is filled, or a list of names of which one is marked. The arrow keys move the
/// selection; tab enters and leaves the group as one stop. A screen reader says the group's name, then each
/// option with its place and whether it is selected. With more than seven options use a select.
///
/// Cost: one node for the whole group; a change draws the group again and nothing else.
public struct Choice: BuiltIn {
    /// How the options are laid out.
    ///
    /// ```swift
    /// Choice("Preset", options: names, selected: preset, shape: .list)
    /// ```
    ///
    /// Cost: one byte.
    public enum Shape: Sendable {
        /// Side by side, for two to five short names.
        case row
        /// One under the other, when names are long.
        case list
    }

    let name: String
    let options: [String]
    let hints: [String]
    let selected: Value<Int>
    let shape: Shape
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?

    /// A choice that reads and writes the place of the selected option in `options`, counted from 0.
    /// - Parameters:
    ///   - name: what a screen reader calls the group. `labelled()` draws it before the choice.
    ///   - mixed: true while the things it sets differ. No option is then taken, and the first choice sets all.
    ///   - enabled: while it reads false the choice is off.
    ///   - hints: one line for each option on what taking it does, in the order of `options`, for its tooltip
    ///     and the status line. Left out, or empty for an option, it says nothing.
    public init(
        _ name: String, options: [String], selected: Value<Int>, shape: Shape = .row, mixed: Reading<Bool>? = nil,
        when enabled: Reading<Bool>? = nil, hints: [String] = []
    ) {
        self.name = name
        self.hints = hints
        self.options = options
        self.selected = selected
        self.shape = shape
        self.mixed = mixed
        self.enabled = enabled
    }

    func node() -> Node { ChoiceNode(self) }
}

@MainActor final class ChoiceNode: ControlNode {
    private let choice: Choice
    private var written = ""
    private var names: [(written: String, shown: String)] = []
    /// The click area of each option, counted from the node's corner, and the height of what is drawn in it.
    private var boxes: [CGRect] = []
    private var tall = 0.0
    private var pointed: Int?
    /// The word of a choice that can be mixed, as shown, and where it stands: after a row, under a list.
    private var mixedWord = (shown: "", at: CGPoint.zero)

    init(_ choice: Choice) {
        self.choice = choice
        super.init(when: choice.enabled)
        follow(choice.selected)
        if let mixed = choice.mixed { follow(mixed) }
    }

    private var isMixed: Bool { choice.mixed?.value == true }

    /// The place of the option that is taken. Nil while mixed, or when the value names no option.
    private var current: Int? {
        isMixed || !choice.options.indices.contains(choice.selected.value) ? nil : choice.selected.value
    }

    private func select(_ index: Int) {
        guard !isOff, choice.options.indices.contains(index) else { return }
        choice.selected.set(index, forAll: isMixed)
    }

    // Left is "before" as the part reads it: in a right-to-left window the surface hands it the right arrow.
    override func key(_ key: Key) -> Bool {
        guard !isOff, [.left, .right, .up, .down].contains(key) else { return false }
        let step = key == .right || key == .down ? 1 : -1
        // From mixed there is no option to move from: the first arrow takes the first.
        select(current.map { min(max($0 + step, 0), choice.options.count - 1) } ?? 0)
        return true
    }

    override func pointerOver(_ over: Bool) {
        super.pointerOver(over)
        if !over { point(at: nil) }
    }

    override func pointerAt(_ point: CGPoint) { self.point(at: boxes.firstIndex { $0.contains(point) }) }

    private func point(at index: Int?) {
        guard index != pointed else { return }
        pointed = index
        changed()
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        super.pointerUp(at: point, inside: inside)
        if inside, let index = boxes.firstIndex(where: { $0.contains(point) }) { select(index) }
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(choice.name)
        names = choice.options.map {
            let written = look.written($0)
            return (written, look.shown(written))
        }
        let target = theme[.sizeTarget]
        var size = CGSize.zero
        boxes = []
        switch choice.shape {
        case .row:
            tall = theme[.sizeControl]
            for name in names {
                // Measured bold, as the selected one is drawn, so no option moves when the selection does.
                let wide = max(2 * theme[.space6] + width(name.shown, theme, bold: true), target)
                boxes.append(CGRect(x: size.width, y: 0, width: wide, height: max(tall, target)))
                size.width += wide
            }
            size.height = max(tall, target)
        case .list:
            tall = theme[.sizeTick]
            for name in names {
                let wide = max(tall + theme[.space4] + width(name.shown, theme), target)
                boxes.append(CGRect(x: 0, y: size.height, width: wide, height: max(tall, target)))
                size = CGSize(width: max(size.width, wide), height: size.height + max(tall, target))
            }
        }
        // The room of the word is kept while the choice can be mixed, so nothing moves when it is.
        if choice.mixed != nil {
            let line = theme.lineHeight()
            mixedWord.shown = look.shown(Words.mixed)
            let wide = width(mixedWord.shown, theme)
            switch choice.shape {
            case .row:
                mixedWord.at = CGPoint(x: size.width + theme[.space4], y: (size.height - line) / 2)
                size.width += theme[.space4] + wide
            case .list:
                mixedWord.at = CGPoint(x: tall + theme[.space4], y: size.height)
                size = CGSize(width: max(size.width, mixedWord.at.x + wide), height: size.height + line)
            }
        }
        return Request(least: size, wanted: size)
    }

    override var ringBox: CGRect {
        guard choice.shape == .row, let first = boxes.first, let last = boxes.last else {
            return CGRect(origin: .zero, size: frame.size)
        }
        return CGRect(x: 0, y: (first.height - tall) / 2, width: last.maxX, height: tall)
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let line = painter.lineHeight()
        for (index, box) in boxes.enumerated() where index < names.count {
            let (taken, name) = (index == current, names[index].shown)
            let over = !isOff && index == pointed
            switch choice.shape {
            case .row:
                let drawn = CGRect(x: box.minX, y: (box.height - tall) / 2, width: box.width, height: tall)
                if taken || over {
                    let ground: Token<Color> = taken ? (isOff ? .track : .solid) : (isPressed ? .track : .tint)
                    painter.rounded(ringBox) { painter.fill(drawn, ground) }
                }
                // A line between two options, and the outline around them all below.
                if index > 0 { painter.upright(at: drawn.minX, top: drawn.minY, tall: tall, edge) }
                let ink: Token<Color> = isOff ? .off : (taken ? .onSolid : (over ? .ink : .muted))
                let start = drawn.midX - painter.width(of: name, bold: taken) / 2
                painter.text(name, at: CGPoint(x: start, y: drawn.midY - line / 2), ink, bold: taken)
            case .list:
                let square = CGRect(x: 0, y: box.midY - tall / 2, width: tall, height: tall)
                painter.outline(square, isOff ? .line : (taken ? .accent : (over ? .ink : .edge)), rounded: true)
                if taken {
                    let inset = theme[.space1] + theme[.lineThin]
                    painter.fill(square.insetBy(dx: inset, dy: inset), isOff ? .off : .solid, rounded: true)
                }
                painter.text(
                    name, at: CGPoint(x: tall + theme[.space4], y: box.midY - line / 2), isOff ? .off : .ink)
            }
        }
        if choice.shape == .row { painter.outline(ringBox, edge, rounded: true) }
        if isMixed { painter.text(mixedWord.shown, at: mixedWord.at, isOff ? .off : .muted) }
    }

    private var edge: Token<Color> { isOff ? .line : .edge }

    override var items: [Item] {
        let group = isMixed ? Words.listed(written, Words.mixed) : written
        return zip(names, boxes).enumerated().map { index, option in
            var item = Item(
                .option(on: index == current, of: group), name: option.0.written,
                // "faster export, 1 of 3, selected".
                value: Words.listed(
                    Words.place(index + 1, of: names.count), index == current ? Words.selected : Words.notSelected),
                box: option.1,
                press: isOff ? nil : { [weak self] in self?.select(index) })
            item.isOff = isOff
            item.hasFocus = hasFocus && index == (current ?? 0)
            item.hint = hint(of: index)
            return item
        }
    }

    private func hint(of index: Int) -> String {
        guard choice.hints.indices.contains(index), let look = surface?.look else { return "" }
        return look.written(choice.hints[index])
    }

    // Each option says what taking it does: the one under the pointer, or the one that is taken.
    override func told(at point: CGPoint?) -> Told? {
        let index = point.map { at in boxes.firstIndex { $0.contains(at) } } ?? (current ?? 0)
        guard let index, names.indices.contains(index), !hint(of: index).isEmpty else { return super.told(at: point) }
        return Told(name: names[index].written, key: nil, line: hint(of: index))
    }
}
