/// Anything on screen: a window's content, a row, a button. Parts form a tree (spec section 3).
///
/// ```swift
/// struct Field: Part {
///     let label: String
///     let text: Value<String>
///
///     var body: any Part {
///         TextField(label, text: text)
///     }
/// }
/// ```
///
/// A part of your own names the parts it is made of in `body`. It holds no look and no state of its own: what
/// it shows comes from values. `body` is read once, when the part is first shown.
///
/// Cost: a part is a small description that is let go of once its tree is built.
@MainActor public protocol Part {
    /// The parts this one is made of.
    var body: any Part { get }
}

/// A part that Mullion itself builds.
@MainActor protocol BuiltIn: Part {
    func node() -> Node
}

extension BuiltIn {
    /// A ready-made part is made of nothing else.
    public var body: any Part { self }
}

/// Collects the parts written between the braces of a container, in the order they are written.
///
/// ```swift
/// Column {
///     Rule()
///     if showsMore { Spacer() }
/// }
/// ```
///
/// Cost: one list, made once when the container is built.
@resultBuilder public enum Parts {
    /// One part.
    public static func buildExpression(_ part: any Part) -> [any Part] { [part] }
    /// Parts one after another.
    public static func buildBlock(_ parts: [any Part]...) -> [any Part] { parts.flatMap { $0 } }
    /// The parts of an `if` without `else`.
    public static func buildOptional(_ parts: [any Part]?) -> [any Part] { parts ?? [] }
    /// The parts of the first branch of an `if`.
    public static func buildEither(first parts: [any Part]) -> [any Part] { parts }
    /// The parts of the second branch of an `if`.
    public static func buildEither(second parts: [any Part]) -> [any Part] { parts }
    /// The parts of a `for` loop.
    public static func buildArray(_ parts: [[any Part]]) -> [any Part] { parts.flatMap { $0 } }
}

extension Part {
    /// How deep a part of an app may hand on to another before Mullion takes it for one that names itself.
    private static var deepestBody: Int { 64 }

    /// The node that shows this part. A part of an app is followed through its `body` to a ready-made one.
    func build() -> Node {
        var part: any Part = self
        for _ in 0..<Self.deepestBody {
            if let ready = part as? any BuiltIn { return ready.node() }
            part = part.body
        }
        Mistake.found(Words.partNamesItself(String(describing: type(of: self))))
        return Node()
    }
}

extension [any Part] {
    @MainActor func build() -> [Node] { map { $0.build() } }
}
