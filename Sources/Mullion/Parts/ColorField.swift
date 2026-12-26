import CoreGraphics

/// A colour that the user sets (CONTROLS, "Colour field").
///
/// ```swift
/// let fill = Value(ColorField.Pick.token(.accent))
/// ColorField("Fill", color: fill)
/// ```
///
/// It shows a square of the colour and its value as text. There are three ways to set it. Type a value:
/// `#c6ff00`, `198, 255, 0`, or the name of a colour of the theme. Open the menu with the arrow at the end or
/// the down arrow key, and choose a colour of the theme: the field then follows the theme. Or choose the
/// menu's last row, which opens the system's colour picker.
///
/// Cost: one node. The system's text view while it has the focus, as for a text field. The colour picker is
/// the system's one panel, made when a field first opens it.
public struct ColorField: BuiltIn {
    /// What a colour field holds: a colour of its own, or a colour of the theme by its name.
    ///
    /// ```swift
    /// let edge = ColorField.Pick.token(.accent)
    /// let drawn = edge.color(in: theme)
    /// ```
    ///
    /// Cost: a colour or a name.
    public enum Pick: Hashable, Sendable {
        /// This colour, in every theme.
        case fixed(Color)
        /// The colour this token has in the theme that is worn.
        case token(Token<Color>)

        /// The colour to draw with in this theme. A token no file gives is a mistake in app code, here as
        /// in `theme[token]`.
        public func color(in theme: Theme) -> Color {
            switch self {
            case .fixed(let color): color
            case .token(let token): theme[token]
            }
        }
    }

    let label: String
    /// False where `labelled()` draws the label beside the field.
    var showsLabel = true
    let color: Value<Pick>
    let tokens: [Token<Color>]
    let mixed: Reading<Bool>?
    let enabled: Reading<Bool>?
    let refused: Value<Bool>?

    /// A field for a colour.
    /// - Parameters:
    ///   - label: shown over the field and spoken as its name.
    ///   - color: the colour it shows and sets.
    ///   - tokens: the colours of the theme its menu offers. Nil offers every colour of the kit; an app
    ///     gives its own, such as `Token<Color>("app.clip.voice")`.
    ///   - mixed: while it reads true the field shows "mixed" for things whose colours differ.
    ///   - enabled: while it reads false the field is off.
    ///   - refused: set by the field: true while it shows something that it does not take, and the value is still the
    ///     one before. A button that uses the value is off then: `when: refused.map { !$0 }`.
    public init(
        _ label: String, color: Value<Pick>, tokens: [Token<Color>]? = nil, mixed: Reading<Bool>? = nil,
        when enabled: Reading<Bool>? = nil, refused: Value<Bool>? = nil
    ) {
        self.label = label
        self.color = color
        self.tokens = tokens ?? TokenNames.colors.map { Token<Color>($0) }
        self.mixed = mixed
        self.enabled = enabled
        self.refused = refused
    }

    func node() -> Node { ColorFieldNode(self) }
}

@MainActor final class ColorFieldNode: EntryNode {
    private let field: ColorField
    override var showsLabel: Bool { field.showsLabel }
    private var menu: MenuNode?

    init(_ field: ColorField) {
        self.field = field
        super.init(label: field.label, placeholder: "", mixed: field.mixed, when: field.enabled)
        refusing = field.refused
        follow(field.color)
    }

    /// A token's name as the field shows it: a colour of the kit without the word every one starts with.
    private static func short(_ token: Token<Color>) -> String {
        token.name.hasPrefix(TokenNames.colorPrefix)
            ? String(token.name.dropFirst(TokenNames.colorPrefix.count)) : token.name
    }

    override func valueText() -> String {
        switch field.color.value {
        case .fixed(let color): color.hex
        case .token(let token): Self.short(token)
        }
    }

    /// The colour that this text stands for: a token's name, hex digits, or three numbers up to 255.
    private func pick(in typed: String) -> ColorField.Pick? {
        let text = typed.trimmingCharacters(in: .whitespaces).lowercased()
        if let token = field.tokens.first(where: { $0.name == text || Self.short($0) == text }) {
            return .token(token)
        }
        var hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
        // The short form: each digit written once.
        if [3, 4].contains(hex.count) { hex = hex.map { "\($0)\($0)" }.joined() }
        if let color = Color(token: text) ?? Color(token: "#" + hex) { return .fixed(color) }
        guard let parts = Self.numbers(in: text), parts.allSatisfy(Self.byte.contains) else { return nil }
        return .fixed(
            Color(red: Double(parts[0]) / 255, green: Double(parts[1]) / 255, blue: Double(parts[2]) / 255))
    }

    /// What a part of a colour may be. Data, not look.
    private static let byte = 0...255

    /// The three whole numbers of a text such as "198, 255, 0". Nil for any other text.
    private static func numbers(in text: String) -> [Int]? {
        let parts = text.split { $0 == "," || $0 == " " }.compactMap { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil
        }
        return parts.count == 3 && text.split { $0 == "," || $0 == " " }.count == 3 ? parts : nil
    }

    // A colour is taken when it is done, never half typed.
    override func take(_ typed: String, done: Bool) {
        if done, let pick = pick(in: typed) { field.color.set(pick, forAll: isMixed) }
    }

    override var refuses: Bool { true }

    override func problem(in typed: String) -> String? {
        guard pick(in: typed) == nil else { return nil }
        // Three numbers of which one is too large: the message names the range.
        guard Self.numbers(in: typed.trimmingCharacters(in: .whitespaces)) != nil else { return Words.needsColor }
        return Words.needsNumber(from: "\(Self.byte.lowerBound)", to: "\(Self.byte.upperBound)")
    }

    override var hasSwatch: Bool { true }
    override var swatch: Color? {
        guard !isMixed, let theme = surface?.look.theme else { return nil }
        return field.color.value.color(in: theme)
    }

    override var endButton: (icon: Icon.Name, name: String, press: () -> Void)? {
        let label = surface?.look.written(field.label) ?? field.label
        return (.foldArrow, Words.themeColors(of: label), { [weak self] in self?.open() })
    }

    // MARK: The menu

    private var isOpen: Bool { menu != nil && surface?.overlay === menu }

    override func key(_ key: Key) -> Bool {
        guard !isOff else { return false }
        if isOpen, let menu { return menu.key(key) }
        if key == .down {
            open()
            return true
        }
        return super.key(key)
    }

    override func focusChanged() {
        if !hasFocus { close() }
        super.focusChanged()
    }

    override func valueChanged() {
        if isOff { close() }
        super.valueChanged()
    }

    private func open() {
        guard let surface, !isOff else { return }
        surface.focus(self)
        let theme = surface.look.theme
        let now = isMixed ? nil : field.color.value
        var rows = field.tokens.map {
            MenuRow(name: Self.short($0), isTicked: now == .token($0), swatch: theme.color(named: $0.name))
        }
        if !rows.isEmpty { rows.append(.divider) }
        rows.append(MenuRow(name: Words.colorPicker))
        let tokens = field.tokens
        let node = MenuNode(
            rows, named: Words.themeColors, least: box.width,
            highlighted: tokens.firstIndex { now == .token($0) } ?? 0
        ) { [weak self] index in
            guard let self else { return }
            close()
            if tokens.indices.contains(index) { set(.token(tokens[index])) } else { openPicker() }
        } close: { [weak self] in
            self?.close()
        }
        menu = node
        // Never over the field, which goes on showing what is typed: under it, or above it where there is
        // more room, and no taller than that room. A menu that is cut shows the rest as its rows are reached.
        surface.open(node, for: self) { [weak self] size, bounds in
            guard let self else { return .zero }
            let anchor = box.offsetBy(dx: frame.minX, dy: frame.minY)
            let (below, above) = (bounds.maxY - anchor.maxY, anchor.minY - bounds.minY)
            let width = max(size.width, anchor.width)
            guard size.height > below, above > below else {
                return CGRect(x: anchor.minX, y: anchor.maxY, width: width, height: min(size.height, below))
            }
            let tall = min(size.height, above)
            return CGRect(x: anchor.minX, y: anchor.minY - tall, width: width, height: tall)
        }
    }

    private func close() {
        guard isOpen else { return }
        surface?.closeOverlay()
        menu = nil
    }

    private func set(_ pick: ColorField.Pick) {
        step { field.color.set(pick, forAll: isMixed) }
    }

    private func openPicker() {
        guard let surface else { return }
        let start = swatch ?? surface.look.theme[.ink]
        surface.colorPicker.open(from: start, shows: surface.showsPanels) { [weak self] color in
            // A field that left its window, or was turned off, no longer listens.
            guard let self, self.surface != nil, !isOff else { return }
            set(.fixed(color))
        }
    }

    // MARK: Spoken

    private var spoken: String { Self.said(field.color.value) }

    private static func said(_ pick: ColorField.Pick) -> String {
        switch pick {
        case .token(let token): return short(token)
        case .fixed(let color):
            let parts = color.bytes
            guard color.alpha < 1 else { return Words.color(red: parts[0], green: parts[1], blue: parts[2]) }
            return Words.color(red: parts[0], green: parts[1], blue: parts[2], opacity: Words.percent(color.alpha))
        }
    }

    // While it is typed in, the colour the text stands for, in words. A text that is no colour is said as it is.
    override func said(typed text: String) -> String? { pick(in: text).map(Self.said) }

    override var items: [Item] {
        var items = super.items
        // At rest it is a colour, said in words. While it is typed in, the text view speaks for it.
        if let first = items.first, case .textField = first.role {
            items[0].role = .colorWell
            // A text that was kept is said as it stands.
            if !isMixed, kept == nil { items[0].value = spoken }
        }
        return items
    }
}
