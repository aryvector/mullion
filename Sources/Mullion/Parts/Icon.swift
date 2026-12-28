import CoreGraphics
import Foundation

/// A small picture beside a name (CONTROLS, "Icon").
///
/// ```swift
/// Row {
///     Icon(.folder)
///     Text("Projects")
/// }
/// ```
///
/// Never the only way to tell what a control does: an icon sits with its name. One set, one weight: each icon
/// is one stroke of `line.icon` on a 14-point grid, `size.icon` large, in the colour of its rank. Beside its
/// name an icon is not spoken; standing alone it needs a name of its own.
///
/// Cost: one node; a few lines are stroked when it is drawn, and nothing is kept.
public struct Icon: BuiltIn {
    /// The icons of Mullion's own set. Icons may be added.
    ///
    /// ```swift
    /// Icon(.search, name: "Search")
    /// ```
    ///
    /// Cost: one byte.
    public enum Name: Sendable, CaseIterable {
        /// The arrow at the start of a panel's title, open: it points down.
        case foldArrow
        /// The same arrow of a folded panel: it points to the trailing side.
        case foldArrowClosed
        /// The tick of a tick box and of a ticked menu line.
        case tick
        /// The dash of a tick box that is partly on.
        case dash
        /// Close.
        case close
        /// Minimise a window.
        case minimise
        /// Zoom a window.
        case zoom
        /// Search.
        case search
        /// Clear a field.
        case clear
        /// More: what does not fit is behind it.
        case more
        /// Add.
        case add
        /// Remove.
        case remove
        /// The layout of panels.
        case layout
        /// The mark of a note.
        case noteMark
        /// The mark of a warning.
        case warningMark
        /// The mark of a problem.
        case problemMark
        /// Play.
        case play
        /// One step back, as to the frame before.
        case stepBack
        /// One step forward, as to the next frame.
        case stepForward
        /// Stop.
        case stop
        /// Record.
        case record
        /// Lock.
        case lock
        /// Hide.
        case hide
        /// Mute.
        case mute
        /// A folder.
        case folder
        /// A file.
        case file
        /// Loop: play again from the start.
        case loop
        /// The pointer: a tool that selects.
        case select
        /// Split in two.
        case split
        /// Move the edge between two pieces.
        case roll
        /// Move what a piece shows, inside it.
        case slip
        /// Move a piece between its neighbours.
        case slide
        /// Move an edge, and all that follows it.
        case ripple
        /// Stretch or press together what lies between two ends, as a speed does.
        case rateStretch
        /// Look closer. `zoom` is the one of a window.
        case zoomIn
        /// Cut off the start: the edge comes to a place.
        case trimStart
        /// Cut off the end.
        case trimEnd
    }

    let name: Name
    let rank: Rank
    let spoken: String?

    /// An icon of the set.
    /// - Parameter name: what a screen reader says for an icon that stands alone. It is looked up in the app's
    ///   strings table. Left out, the icon is decoration beside its name and is not spoken.
    public init(_ icon: Name, rank: Rank = .ink, name: String? = nil) {
        self.name = icon
        self.rank = rank
        spoken = name
    }

    func node() -> Node { IconNode(self) }
}

@MainActor final class IconNode: Node {
    private let icon: Icon

    init(_ icon: Icon) { self.icon = icon }

    override var paints: Bool { true }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .token(.sizeIcon), height: .token(.sizeIcon)) }

    override func draw(_ painter: Painter) {
        painter.stroke(
            icon.name.strokes, grid: IconShapes.grid, in: CGRect(origin: .zero, size: frame.size), icon.rank.color)
    }

    override var items: [Item] {
        guard let spoken = icon.spoken, let look = surface?.look else { return [] }
        let name = look.words.localizedString(forKey: spoken, value: spoken, table: nil)
        return [Item(.image, name: name, box: CGRect(origin: .zero, size: frame.size))]
    }
}
