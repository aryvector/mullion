/// The name of one design value, with the kind of value it holds.
///
/// ```swift
/// let gap = theme[.space4]                              // Double
/// let voice = theme[Token<Color>("app.clip.voice")]     // an app's own name
/// ```
///
/// Cost: one text. Reading it from a theme is one lookup by name for an app's own name, none for the kit's.
public struct Token<Value>: Sendable, Hashable {
    /// The name as the tokens file writes it, such as `space.4`.
    public let name: String
    /// Where a theme keeps the value of a name the library knows, so that reading it is no lookup by name
    /// (measured: a theme switch of 1,000 controls reads about 12,000 values). -1 for an app's own name.
    let place: Int

    /// A token by its name in the tokens file. An app names its own tokens this way: `Token<Color>("app.clip.voice")`.
    public init(_ name: String) {
        self.name = name
        place = TokenNames.places[name] ?? -1
    }
}

extension Token where Value == Double {
    /// True for a step of the `space` scale, the only numbers a gap or padding takes (spec section 5).
    var isSpace: Bool { name.hasPrefix("space.") }
}

extension Token where Value == Color {
    /// `color.bg`: the window.
    public static var bg: Token { KnownColor.bg }
    /// `color.card`: bars, fields and the status line.
    public static var card: Token { KnownColor.card }
    /// `color.raised`: things that float: menus, tooltips, dialogs.
    public static var raised: Token { KnownColor.raised }
    /// `color.track`: the empty part of a progress bar or meter.
    public static var track: Token { KnownColor.track }
    /// `color.ink`: text.
    public static var ink: Token { KnownColor.ink }
    /// `color.muted`: second-rank text: notes, counts, keys, placeholders.
    public static var muted: Token { KnownColor.muted }
    /// `color.off`: text of a control that is off.
    public static var off: Token { KnownColor.off }
    /// `color.line`: dividers between areas.
    public static var line: Token { KnownColor.line }
    /// `color.edge`: the outline of a control.
    public static var edge: Token { KnownColor.edge }
    /// `color.accent`: the one accent, as text or a thin mark.
    public static var accent: Token { KnownColor.accent }
    /// `color.solid`: a filled accent area: the main button, the selected row.
    public static var solid: Token { KnownColor.solid }
    /// `color.on-solid`: text on a filled accent area.
    public static var onSolid: Token { KnownColor.onSolid }
    /// `color.tint`: a faint accent wash: pointer over a button, a selected row without focus.
    public static var tint: Token { KnownColor.tint }
    /// `color.focus`: the focus ring.
    public static var focus: Token { KnownColor.focus }
    /// `color.warn`: a warning. Always with a word and a mark, never colour alone.
    public static var warn: Token { KnownColor.warn }
    /// `color.bad`: a problem. Always with a word and a mark, never colour alone.
    public static var bad: Token { KnownColor.bad }
}

extension Token where Value == String {
    /// `font.mono`: the face of controls and data.
    public static var fontMono: Token { KnownString.fontMono }
    /// `font.prose`: the face of long text to read.
    public static var fontProse: Token { KnownString.fontProse }
    /// `text.heading.prefix`: the mark drawn in the accent colour before a heading.
    public static var headingPrefix: Token { KnownString.headingPrefix }
}

extension Token where Value == Double {
    /// `text.small`: the size of small text, in points.
    public static var textSmall: Token { KnownDouble.textSmall }
    /// `text.body`: the size of most text, in points.
    public static var textBody: Token { KnownDouble.textBody }
    /// `text.title`: the size of titles, in points.
    public static var textTitle: Token { KnownDouble.textTitle }
    /// `text.prose`: the size of long text to read, in points.
    public static var textProse: Token { KnownDouble.textProse }
    /// `text.large`: the size of large text, in points.
    public static var textLarge: Token { KnownDouble.textLarge }
    /// `text.lineheight`: the height of a line, as a factor of the text size.
    public static var lineHeightFactor: Token { KnownDouble.lineHeightFactor }

    /// `space.0`: step 0 of the spacing scale, in points.
    public static var space0: Token { KnownDouble.space0 }
    /// `space.1`: step 1 of the spacing scale, in points.
    public static var space1: Token { KnownDouble.space1 }
    /// `space.2`: step 2 of the spacing scale, in points.
    public static var space2: Token { KnownDouble.space2 }
    /// `space.3`: step 3 of the spacing scale, in points.
    public static var space3: Token { KnownDouble.space3 }
    /// `space.4`: step 4 of the spacing scale, in points.
    public static var space4: Token { KnownDouble.space4 }
    /// `space.5`: step 5 of the spacing scale, in points.
    public static var space5: Token { KnownDouble.space5 }
    /// `space.6`: step 6 of the spacing scale, in points.
    public static var space6: Token { KnownDouble.space6 }
    /// `space.7`: step 7 of the spacing scale, in points.
    public static var space7: Token { KnownDouble.space7 }
    /// `space.8`: step 8 of the spacing scale, in points.
    public static var space8: Token { KnownDouble.space8 }
    /// `space.9`: step 9 of the spacing scale, in points.
    public static var space9: Token { KnownDouble.space9 }

    /// `size.bar`: the height of a title bar, in points.
    public static var sizeBar: Token { KnownDouble.sizeBar }
    /// `size.head`: the height of a panel head, in points.
    public static var sizeHead: Token { KnownDouble.sizeHead }
    /// `size.status`: the height of the status line, in points.
    public static var sizeStatus: Token { KnownDouble.sizeStatus }
    /// `size.row`: the height of a row in a list, in points.
    public static var sizeRow: Token { KnownDouble.sizeRow }
    /// `size.control`: the height of a control, in points.
    public static var sizeControl: Token { KnownDouble.sizeControl }
    /// `size.main`: the height of a main button, in points.
    public static var sizeMain: Token { KnownDouble.sizeMain }
    /// `size.tick`: the side of a tick box, in points.
    public static var sizeTick: Token { KnownDouble.sizeTick }
    /// `size.icon`: the side of an icon, in points.
    public static var sizeIcon: Token { KnownDouble.sizeIcon }
    /// `size.target`: the smallest area that takes a click, in points.
    public static var sizeTarget: Token { KnownDouble.sizeTarget }

    /// `line.thin`: the width of a divider, in points.
    public static var lineThin: Token { KnownDouble.lineThin }
    /// `line.focus`: the width of the focus ring, in points.
    public static var lineFocus: Token { KnownDouble.lineFocus }
    /// `line.icon`: the stroke of an icon, in points.
    public static var lineIcon: Token { KnownDouble.lineIcon }
    /// `radius`: how far the corners of controls, menus, tooltips and dialogs are rounded, in points. 0 in the bundled look.
    public static var radius: Token { KnownDouble.radius }

    /// `motion.fast`: a short motion, in milliseconds.
    public static var motionFast: Token { KnownDouble.motionFast }
    /// `motion.base`: a usual motion, in milliseconds.
    public static var motionBase: Token { KnownDouble.motionBase }
    /// `motion.slow`: a long motion, in milliseconds.
    public static var motionSlow: Token { KnownDouble.motionSlow }
    /// `motion.blink`: half a blink of the text cursor, in milliseconds.
    static var motionBlink: Token { KnownDouble.motionBlink }
}

// The tokens the library names, each made once: making one looks its place up (see `Token.place`).

private enum KnownColor {
    static let bg = Token<Color>("color.bg")
    static let card = Token<Color>("color.card")
    static let raised = Token<Color>("color.raised")
    static let track = Token<Color>("color.track")
    static let ink = Token<Color>("color.ink")
    static let muted = Token<Color>("color.muted")
    static let off = Token<Color>("color.off")
    static let line = Token<Color>("color.line")
    static let edge = Token<Color>("color.edge")
    static let accent = Token<Color>("color.accent")
    static let solid = Token<Color>("color.solid")
    static let onSolid = Token<Color>("color.on-solid")
    static let tint = Token<Color>("color.tint")
    static let focus = Token<Color>("color.focus")
    static let warn = Token<Color>("color.warn")
    static let bad = Token<Color>("color.bad")
}

private enum KnownDouble {
    static let textSmall = Token<Double>("text.small")
    static let textBody = Token<Double>("text.body")
    static let textTitle = Token<Double>("text.title")
    static let textProse = Token<Double>("text.prose")
    static let textLarge = Token<Double>("text.large")
    static let lineHeightFactor = Token<Double>("text.lineheight")
    static let space0 = Token<Double>("space.0")
    static let space1 = Token<Double>("space.1")
    static let space2 = Token<Double>("space.2")
    static let space3 = Token<Double>("space.3")
    static let space4 = Token<Double>("space.4")
    static let space5 = Token<Double>("space.5")
    static let space6 = Token<Double>("space.6")
    static let space7 = Token<Double>("space.7")
    static let space8 = Token<Double>("space.8")
    static let space9 = Token<Double>("space.9")
    static let sizeBar = Token<Double>("size.bar")
    static let sizeHead = Token<Double>("size.head")
    static let sizeStatus = Token<Double>("size.status")
    static let sizeRow = Token<Double>("size.row")
    static let sizeControl = Token<Double>("size.control")
    static let sizeMain = Token<Double>("size.main")
    static let sizeTick = Token<Double>("size.tick")
    static let sizeIcon = Token<Double>("size.icon")
    static let sizeTarget = Token<Double>("size.target")
    static let lineThin = Token<Double>("line.thin")
    static let lineFocus = Token<Double>("line.focus")
    static let lineIcon = Token<Double>("line.icon")
    static let radius = Token<Double>("radius")
    static let motionFast = Token<Double>("motion.fast")
    static let motionBase = Token<Double>("motion.base")
    static let motionSlow = Token<Double>("motion.slow")
    static let motionBlink = Token<Double>("motion.blink")
}

private enum KnownString {
    static let fontMono = Token<String>("font.mono")
    static let fontProse = Token<String>("font.prose")
    static let headingPrefix = Token<String>("text.heading.prefix")
}
