/// How big a part wants to be along one axis (spec section 5, "How a part is sized").
///
/// ```swift
/// Column { Rule() }
///     .width(.fill)
///     .height(.fixed(.sizeRow))
/// ```
///
/// Cost: a few bytes, held by the part's node.
public struct Wish: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case hug
        case fill
        case points(Double)
        case token(Token<Double>)
        /// Takes the size its container has across, and asks for none: a rule between the parts of a row.
        case stretch
    }

    let kind: Kind

    /// As big as its content.
    public static let hug = Wish(kind: .hug)
    /// Takes the room that is left, shared with the other parts that fill.
    public static let fill = Wish(kind: .fill)
    /// A number of points.
    public static func fixed(_ points: Double) -> Wish { Wish(kind: .points(max(points, 0))) }
    /// The number of points a token holds, such as `.sizeRow`. It follows the theme.
    public static func fixed(_ token: Token<Double>) -> Wish { Wish(kind: .token(token)) }
}

/// The two directions a container lays its parts out in. Both follow the reading order, so a right-to-left
/// language mirrors `across` with no change to app code.
///
/// ```swift
/// Scroll(.down) { Rule() }
/// ```
///
/// Cost: one byte.
public enum Axis: Sendable {
    /// From the leading edge to the trailing edge.
    case across
    /// From the top to the bottom.
    case down
}

/// Where parts sit across their container: across a row, or across a column.
///
/// ```swift
/// Column(align: .center) { Rule() }
/// ```
///
/// Cost: one byte.
public enum Align: Sendable {
    /// At the top of a row, at the leading edge of a column.
    case start
    /// In the middle. In a row this is the text line.
    case center
    /// At the bottom of a row, at the trailing edge of a column.
    case end

    /// How much of the free room stands before what is aligned.
    func before(_ free: Double) -> Double {
        switch self {
        case .start: 0
        case .center: free / 2
        case .end: free
        }
    }
}

/// A part with a wish, a limit or padding laid on it.
struct Shaped: BuiltIn {
    let part: any Part
    let shape: @MainActor (Node) -> Void

    func node() -> Node {
        let node = part.build()
        shape(node)
        return node
    }
}

extension Part {
    /// The same part with this wish for its width.
    public func width(_ wish: Wish) -> any Part { Shaped(part: self) { $0.wish.width = wish.kind } }

    /// The same part with this wish for its height.
    public func height(_ wish: Wish) -> any Part { Shaped(part: self) { $0.wish.height = wish.kind } }

    /// The same part, never made smaller than this, in points. A part that fills shrinks down to it and no further.
    public func smallest(width: Double? = nil, height: Double? = nil) -> any Part {
        Shaped(part: self) {
            if let width { $0.smallest.width = max(width, 0) }
            if let height { $0.smallest.height = max(height, 0) }
        }
    }

    /// The same part, never made larger than this, in points.
    public func largest(width: Double? = nil, height: Double? = nil) -> any Part {
        Shaped(part: self) {
            if let width { $0.largest.width = max(width, 0) }
            if let height { $0.largest.height = max(height, 0) }
        }
    }

    /// The same part, never made smaller than the points these tokens hold, such as `.sizeRow` or a size of the app's own. It
    /// follows the theme, and the text size where the token does.
    ///
    /// ```swift
    /// extension Token where Value == Double { static let time = Token("app.size.time") }
    ///
    /// Text(time).smallest(width: .time)
    /// ```
    ///
    /// Cost: one lookup in the theme for each side, each time the part is measured.
    public func smallest(width: Token<Double>? = nil, height: Token<Double>? = nil) -> any Part {
        Shaped(part: self) {
            if let width { $0.limits.append { $0.smallest.width = $1[width] } }
            if let height { $0.limits.append { $0.smallest.height = $1[height] } }
        }
    }

    /// The same part, never made larger than the points these tokens hold. It follows the theme, and the text size where the
    /// token does.
    public func largest(width: Token<Double>? = nil, height: Token<Double>? = nil) -> any Part {
        Shaped(part: self) {
            if let width { $0.limits.append { $0.largest.width = $1[width] } }
            if let height { $0.limits.append { $0.largest.height = $1[height] } }
        }
    }

    /// The same part with room around it: a step of the space scale, such as `.space6`.
    public func padding(_ space: Token<Double>) -> any Part { Padded(part: self, space: space) }
}

struct Padded: BuiltIn {
    let part: any Part
    let space: Token<Double>

    func node() -> Node {
        let box = LineNode(.down, gap: .space0, align: .start, pad: space)
        box.adopt([part.build()])
        return box
    }
}
