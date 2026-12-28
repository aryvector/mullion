/// What a token holds once its file was checked.
enum TokenValue: Sendable, Equatable {
    case number(Double)
    case text(String)
    case color(Color)
    case numbers([Double])
}

/// The shape a value must have in the file.
enum TokenKind {
    case length, size, text, name, steps, textCase, windowFrame, ease, color
}

/// Mullion's own names (spec section 9). A file is checked against this list, and nothing else is served.
package enum TokenNames {
    static let base: [(name: String, kind: TokenKind)] =
        [("font.mono", .name), ("font.prose", .name)]
        + (textSizes + ["text.lineheight"]).map { ($0, .size) }
        + [("text.steps", .steps), ("text.case", .textCase), ("text.heading.prefix", .text)]
        + (0...9).map { ("space.\($0)", .length) }
        + ["bar", "head", "status", "row", "control", "main", "tick", "icon", "target"].map { ("size.\($0)", .size) }
        + ["line.thin", "line.focus", "line.icon", "radius"].map { ($0, .length) }
        + [("window.frame", .windowFrame)]
        + ["motion.fast", "motion.base", "motion.slow", "motion.blink"].map { ($0, .length) }
        + [("motion.ease", .ease)]

    /// The sizes of text, which the text size setting scales (spec section 5, "Text can grow").
    static let textSizes = ["text.small", "text.body", "text.title", "text.prose", "text.large"]
    static let sizePrefix = "size."
    /// Names of an app that grow with the text as Mullion's own sizes do.
    static let appSizePrefix = appPrefix + sizePrefix
    static let colorPrefix = "color."

    package static let colors = [
        "color.bg", "color.card", "color.raised", "color.track", "color.ink", "color.muted", "color.off",
        "color.line", "color.edge", "color.accent", "color.solid", "color.on-solid", "color.tint", "color.focus",
        "color.warn", "color.bad",
    ]

    /// Every name the library knows, in the order a theme keeps their values, and each name's place in it.
    static let ordered = base.map(\.name) + colors
    static let places = Dictionary(ordered.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })

    static let baseKinds = Dictionary(base.map { ($0.name, $0.kind) }, uniquingKeysWith: { first, _ in first })
    static let colorSet = Set(colors)

    static let appPrefix = "app."
    static let twinSuffix = "-contrast"
    static let longestName = 64
    /// No length, size or time of a look is larger. It keeps a crafted file from asking for an absurd layout.
    static let largestNumber = 100_000.0

    static func isShort(_ name: String) -> Bool { name.unicodeScalars.count <= longestName }
    static func isMullion(_ name: String) -> Bool { baseKinds[name] != nil || colorSet.contains(name) }
}

/// The contrast floors of spec section 9.
enum Floors {
    static let text = 4.5
    static let outline = 3.0
    /// What muted text is moved to when a theme without a contrast twin is asked for more contrast.
    static let strongText = 7.0
    static let correctionSteps = 32

    /// "On each surface" (spec section 9): the window, bars and fields, and what floats.
    static let surfaces: [Token<Color>] = [.bg, .card, .raised]

    static let pairs: [(foreground: Token<Color>, background: Token<Color>, floor: Double)] =
        [Token<Color>.ink, .muted, .accent].flatMap { text in surfaces.map { (text, $0, Floors.text) } }
        + [(Token<Color>.onSolid, Token<Color>.solid, Floors.text)]
        + [Token<Color>.warn, .bad].flatMap { text in surfaces.map { (text, $0, Floors.text) } }
        + [Token<Color>.edge, .focus].flatMap { mark in surfaces.map { (mark, $0, Floors.outline) } }

    /// A picked row without focus: accent text on the tint, laid over each of these.
    static let tintSurfaces: [Token<Color>] = [.bg, .card]
}
