import CoreGraphics

/// Whether a theme is a dark or a light one. The system's own parts, such as the menu bar, follow it.
///
/// ```swift
/// let menuIsDark = theme.scheme == .dark
/// ```
///
/// Cost: one byte.
public enum Scheme: String, Sendable {
    /// Light text on dark surfaces.
    case dark
    /// Dark text on light surfaces.
    case light
}

/// How labels are shown (spec section 10).
///
/// ```swift
/// let shown = theme.textCase == .lower ? label.lowercased() : label
/// ```
///
/// Cost: one byte.
public enum TextCase: String, Sendable {
    /// Labels are shown in lower case, whatever the app wrote.
    case lower
    /// Labels are shown as the app wrote them.
    case asWritten = "as-written"
}

/// Who draws the window's frame and buttons (spec section 4).
///
/// ```swift
/// let ownButtons = theme.windowFrame == .drawn
/// ```
///
/// Cost: one byte.
public enum WindowFrame: String, Sendable {
    /// The system's own window: round outer corners and its three round buttons.
    case system
    /// Square corners and three line buttons, drawn by Mullion.
    case drawn
}

/// The easing curve of every motion: the two inner points of a cubic Bézier from (0, 0) to (1, 1).
struct Ease: Sendable, Equatable {
    /// The first inner point, across: from 0 to 1.
    var x1: Double
    /// The first inner point, up.
    var y1: Double
    /// The second inner point, across: from 0 to 1.
    var x2: Double
    /// The second inner point, up.
    var y2: Double

    /// The curve from its two control points, as `cubic-bezier(x1, y1, x2, y2)` names them.
    init(x1: Double, y1: Double, x2: Double, y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    init?(token text: String) {
        guard let parts = Color.numbers(in: text, after: "cubic-bezier", count: 4),
            (0...1).contains(parts[0]), (0...1).contains(parts[2]),
            // The two heights may leave 0 to 1, for a curve that overshoots, but not the limit of every number.
            abs(parts[1]) <= TokenNames.largestNumber, abs(parts[3]) <= TokenNames.largestNumber
        else { return nil }
        self.init(x1: parts[0], y1: parts[1], x2: parts[2], y2: parts[3])
    }
}

/// One set of values for every token: what a part asks when it draws.
///
/// ```swift
/// painter.fill(box, theme[.card])
/// let rowHeight = theme[.sizeRow]
/// ```
///
/// Cost: one lookup by name for each read of an app's own token, none for the kit's; no allocation. A theme is a
/// value and can be read on any thread.
public struct Theme: Sendable {
    /// The theme's name, such as `dark`.
    public let name: String
    /// Whether it is a dark or a light theme.
    public let scheme: Scheme
    /// How labels are shown: the token `text.case`.
    public let textCase: TextCase
    /// Who draws the window's frame: the token `window.frame`.
    public let windowFrame: WindowFrame
    /// The four factors of the text size setting, smallest first.
    package let textSteps: [Double]
    /// The easing curve of every motion: the token `motion.ease`.
    let ease: Ease

    /// The tables behind one reference, and the numbers and colours each in a table of its own. Measured on
    /// a theme switch of 1,000 controls, which reads about 12,000 values: a read copies the theme and its
    /// value where the build is not optimised.
    private final class Tables: Sendable {
        let values: [String: TokenValue]
        let measures: [String: TokenValue]
        let numbers: [String: Double]
        let colors: [String: Color]
        /// Each colour as the system's drawing takes it, in its plain RGB, made once: measured, setting a
        /// colour that is kept costs under half of naming it by its numbers.
        let inks: [String: CGColor]
        /// How tall a line of each size of text is: asked for every line that is drawn.
        let lineHeights: [String: Double]
        /// The same values for the names the library knows, each at its token's place.
        let placed: (numbers: [Double?], colors: [Color?], inks: [CGColor?], lineHeights: [Double?], texts: [String?])

        init(_ values: [String: TokenValue]) {
            self.values = values
            measures = values.filter { if case .color = $0.value { false } else { true } }
            numbers = values.compactMapValues { if case .number(let number) = $0 { number } else { nil } }
            colors = values.compactMapValues { if case .color(let color) = $0 { color } else { nil } }
            let factor = numbers[Token<Double>.lineHeightFactor.name] ?? 1
            lineHeights = numbers.mapValues { ($0 * factor).rounded(.up) }
            let plain = CGColorSpaceCreateDeviceRGB()
            let inks = colors.compactMapValues {
                CGColor(colorSpace: plain, components: [$0.red, $0.green, $0.blue, $0.alpha])
            }
            self.inks = inks
            let (numbers, colors, lineHeights) = (numbers, colors, lineHeights)
            let known = TokenNames.ordered
            placed = (
                known.map { numbers[$0] }, known.map { colors[$0] }, known.map { inks[$0] },
                known.map { lineHeights[$0] }, known.map { if case .text(let text) = values[$0] { text } else { nil } }
            )
        }
    }

    private let tables: Tables
    var values: [String: TokenValue] { tables.values }
    /// Every value that is no colour: the sizes, spaces, lines, faces and times. Two themes that agree in
    /// these lay a window out the same way, so a switch between them draws again and measures nothing.
    var measures: [String: TokenValue] { tables.measures }

    init(name: String, scheme: Scheme, values: [String: TokenValue]) {
        self.name = name
        self.scheme = scheme
        tables = Tables(values)
        // These four were checked when the file was read, so the fallbacks are never taken for a loaded theme.
        textCase = Self.text("text.case", in: values).flatMap(TextCase.init(rawValue:)) ?? .asWritten
        windowFrame = Self.text("window.frame", in: values).flatMap(WindowFrame.init(rawValue:)) ?? .system
        ease = Self.text("motion.ease", in: values).flatMap(Ease.init(token:)) ?? Ease(x1: 0, y1: 0, x2: 1, y2: 1)
        if case .numbers(let steps) = values["text.steps"] { textSteps = steps } else { textSteps = [1] }
    }

    /// How tall a line of text of that size is: in whole points, so that every part sets a line the same way
    /// and the system's text view stands on the painter's baseline.
    func lineHeight(_ size: Token<Double> = .textBody) -> Double {
        if size.place >= 0, let tall = tables.placed.lineHeights[size.place] { return tall }
        return tables.lineHeights[size.name] ?? (self[size] * self[.lineHeightFactor]).rounded(.up)
    }

    private static func text(_ name: String, in values: [String: TokenValue]) -> String? {
        if case .text(let text) = values[name] { text } else { nil }
    }

    /// A length, size, factor or time. Lengths are points, times are milliseconds.
    ///
    /// `file` and `line` are the caller's: a debug build stops there on a name no file gave.
    public subscript(token: Token<Double>, file: StaticString = #fileID, line: UInt = #line) -> Double {
        if token.place >= 0, let number = tables.placed.numbers[token.place] { return number }
        return number(named: token.name) ?? missing(token.name, 0, file, line)
    }

    /// A colour of this theme.
    public subscript(token: Token<Color>, file: StaticString = #fileID, line: UInt = #line) -> Color {
        if token.place >= 0, let color = tables.placed.colors[token.place] { return color }
        return color(named: token.name) ?? missing(token.name, Color(red: 0, green: 0, blue: 0, alpha: 0), file, line)
    }

    /// A font's name or another text of the look.
    public subscript(token: Token<String>, file: StaticString = #fileID, line: UInt = #line) -> String {
        if token.place >= 0, let text = tables.placed.texts[token.place] { return text }
        return text(named: token.name) ?? missing(token.name, "", file, line)
    }

    /// The number of that name, or nil when the theme has none. For names that come from data, not from code.
    public func number(named name: String) -> Double? { tables.numbers[name] }

    /// The colour of that name, or nil when the theme has none.
    public func color(named name: String) -> Color? { tables.colors[name] }

    /// The colour of that name as the system's drawing takes it, or nil when the theme has none.
    func ink(_ token: Token<Color>) -> CGColor? {
        token.place >= 0 ? tables.placed.inks[token.place] : tables.inks[token.name]
    }

    /// The text of that name, or nil when the theme has none.
    public func text(named name: String) -> String? { Self.text(name, in: values) }

    /// A name no file gave is a mistake in app code (spec section 16): a debug build stops on it, at the line
    /// that asked. A release build tells the app and draws with a value that shows nothing.
    private func missing<Value>(_ name: String, _ safe: Value, _ file: StaticString, _ line: UInt) -> Value {
        Mistake.found(Words.noToken(name, in: self.name), file: file, line: line)
        return safe
    }
}
