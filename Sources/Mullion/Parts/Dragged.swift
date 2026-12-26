import CoreGraphics
import Foundation

/// What is dragged over a part: rows of a list or a table, something out of a custom part, or files.
///
/// ```swift
/// func dropHint(_ drop: Drop, in size: CGSize, _ theme: Theme) -> String? {
///     guard case .files(let files) = drop.what else { return nil }
///     return "Let go to add \(files.count) files here."
/// }
/// ```
///
/// Cases may be added: a `switch` over it that names them all needs a line more then.
///
/// Cost: the places, the name or the paths it holds.
public enum Dragged: Equatable, Sendable {
    /// Rows of the list or the table with this name, at these places in its `ListValue`, whatever the order it shows.
    case rows(IndexSet, of: String)
    /// Something dragged out of a custom part, by the name its `lifts` gave it.
    case part(String)
    /// Files and folders dragged in from another app, as the Finder. They are known while they are still over the
    /// window, before they are let go.
    case files([URL])
}

/// Something dragged that is over a part, or that was let go on it.
///
/// ```swift
/// func drop(_ drop: Drop, in size: CGSize, _ theme: Theme) {
///     add(drop.what, at: time(at: drop.point), over: drop.held.contains(.command))
/// }
/// ```
///
/// Cost: none of its own; one value handed over for each move of the pointer.
public struct Drop: Equatable, Sendable {
    /// What is dragged.
    public let what: Dragged
    /// Where the pointer is, counted from the part's top left corner.
    public let point: CGPoint
    /// The keys held now. A part is asked again when they change, also while the pointer rests.
    public let held: Key.Held

    /// A drop at a point, as for a test of the app's own part.
    public init(_ what: Dragged, at point: CGPoint, held: Key.Held = []) {
        (self.what, self.point, self.held) = (what, point, held)
    }
}

extension Part {
    /// The same part as an area that takes what is dragged onto it: rows, something out of a custom part, or files
    /// from the Finder. An outline in the accent colour is around the whole of it meanwhile.
    ///
    /// ```swift
    /// mediaList.takesDrops { dragged in
    ///     guard case .files(let files) = dragged else { return nil }
    ///     return "Let go to add \(files.count) files."
    /// } drop: { dragged in
    ///     if case .files(let files) = dragged { add(files) }
    /// }
    /// ```
    ///
    /// The part under the pointer is asked first, then the parts around it, and the first that answers takes it. A
    /// custom part that has a place for each thing answers `CustomPart.dropHint` instead. A drag is never the only way:
    /// give the app a command or a button that does the same.
    ///
    /// - Parameters:
    ///   - hint: what letting go will do, for the status line. Nil for something the area does not take.
    ///   - drop: called when it was let go here.
    ///
    /// Cost: nothing while nothing is dragged; then a search for the part under the pointer at each move of it.
    public func takesDrops(
        hint: @escaping @MainActor (Dragged) -> String?, drop: @escaping @MainActor (Dragged) -> Void
    ) -> any Part {
        Shaped(part: self) { node in
            // What the part took before, as rows by `EmptyState.takesRows`, it still takes.
            let before = node.dropping
            node.dropping = (
                { hint($0) ?? before?.hint($0) },
                { if hint($0) != nil || before == nil { drop($0) } else { before?.take($0) } }
            )
        }
    }
}
