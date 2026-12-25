/// What is wrong with a tokens file or a theme file, in words for the person who wrote the file.
///
/// ```swift
/// do { tokens = try tokens.adding(theme: data) } catch { status.value = "line \(error.line ?? 0): \(error.message)" }
/// ```
///
/// Cost: two small values. A file with a problem is not loaded, and the set it was added to is unchanged.
public struct TokenProblem: Error, Sendable, Equatable {
    /// What is wrong and what to do about it.
    public let message: String
    /// The line of the file, counted from 1. Nil when no line fits, such as a file that is too large.
    public let line: Int?
}

/// A pair of colours in a theme that is under its contrast floor (spec section 9).
///
/// ```swift
/// for miss in tokens.contrastFailures(in: "dusk") { print(miss.foreground, "on", miss.background, miss.ratio) }
/// ```
///
/// Cost: four small values. The theme still loads; this only tells the app which pairs to show in its settings.
public struct ContrastFailure: Sendable, Equatable {
    /// The token of the text or mark, such as `color.muted`.
    public let foreground: String
    /// The token of the surface behind it. For the tint laid over a surface: both names.
    public let background: String
    /// The contrast found, from 1 to 21.
    public let ratio: Double
    /// The least the pair must reach: 4.5 for text, 3 for outlines and the focus ring.
    public let floor: Double
}
