import AppKit

/// The edges of a window that a press takes hold of to resize it: one, or two at a corner.
struct FrameEdges: OptionSet, Equatable {
    let rawValue: Int
    // The values of the system's own positions of a frame's edges (NSCursor.h), so that one gives the other.
    static let top = FrameEdges(rawValue: 1 << 0)
    static let left = FrameEdges(rawValue: 1 << 1)
    static let bottom = FrameEdges(rawValue: 1 << 2)
    static let right = FrameEdges(rawValue: 1 << 3)

    /// The system's pointer for resizing a frame from these edges.
    @MainActor var cursor: NSCursor {
        NSCursor.FrameResizePosition(rawValue: UInt(rawValue)).map {
            NSCursor.frameResize(position: $0, directions: .all)
        }
            ?? .arrow
    }
}

// The system resizes a window from its edges where it draws the frame itself. A drawn frame (spec section 4) is a
// window without the system's title bar, and Mullion resizes it: a press within `space.2` of an edge takes hold
// of that edge, and one within `space.6` of a corner along an edge takes hold of the corner.
extension Surface {
    /// The edges a press at this point takes hold of: none but in a window of a drawn frame that is not in full
    /// screen, one worked by the test driver too, and none where a part that follows the pointer is, which keeps
    /// its press.
    func frameEdges(at point: CGPoint) -> FrameEdges {
        guard let window, window.hasDrawnFrame, !window.styleMask.contains(.fullScreen), !window.isCompact,
            !window.fillsScreen,
            control(at: point) == nil
        else { return [] }
        let (edge, corner, size) = (look.theme[.space2], look.theme[.space6], bounds.size)
        func near(_ at: Double, _ length: Double, _ reach: Double) -> (start: Bool, end: Bool) {
            (at < reach, at >= length - reach)
        }
        let (x, y) = (near(point.x, size.width, edge), near(point.y, size.height, edge))
        guard x.start || x.end || y.start || y.end else { return [] }
        // Near one edge, the corner reaches further along it.
        let (far, high) = (near(point.x, size.width, corner), near(point.y, size.height, corner))
        let across = x.start || x.end ? x : far
        let down = y.start || y.end ? y : high
        var edges: FrameEdges = []
        if across.start { edges.insert(.left) } else if across.end { edges.insert(.right) }
        if down.start { edges.insert(.top) } else if down.end { edges.insert(.bottom) }
        return edges
    }

    /// Takes hold of the edges under a press. False where there are none.
    func holdFrame(at point: CGPoint) -> Bool {
        let edges = frameEdges(at: point)
        guard !edges.isEmpty, let window else { return false }
        frameHeld = (edges, window.frame, window.convertPoint(toScreen: convert(point, to: nil)))
        return true
    }

    /// Moves the edges held to follow the pointer. The window keeps whole points, stays between its smallest
    /// size and the screen's room, and the edges not held stay where they were. An edge held stops at the edge
    /// of the screen's visible frame, as the system keeps a window's top under the menu bar; one that lay past
    /// it already stays where it was.
    func resizeFrame(to point: CGPoint) {
        guard let held = frameHeld, let window else { return }
        let now = window.convertPoint(toScreen: convert(point, to: nil))
        let room = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        let (start, least) = (held.frame, window.contentMinSize)
        func length(_ start: Double, _ moved: Double, _ smallest: Double, _ most: Double, _ whole: Double) -> Double {
            min(max((start + moved).rounded(), smallest), max(min(most, whole), smallest))
        }
        var frame = start
        let (dx, dy) = (now.x - held.from.x, now.y - held.from.y)
        // The screen counts up from the bottom: the top edge is the frame's far one.
        if held.edges.contains(.right) {
            frame.size.width = length(start.width, dx, least.width, max(room.maxX, start.maxX) - start.minX, room.width)
        }
        if held.edges.contains(.left) {
            frame.size.width = length(
                start.width, -dx, least.width, start.maxX - min(room.minX, start.minX), room.width)
            frame.origin.x = start.maxX - frame.width
        }
        if held.edges.contains(.top) {
            frame.size.height = length(
                start.height, dy, least.height, max(room.maxY, start.maxY) - start.minY, room.height)
        }
        if held.edges.contains(.bottom) {
            frame.size.height = length(
                start.height, -dy, least.height, start.maxY - min(room.minY, start.minY), room.height)
            frame.origin.y = start.maxY - frame.height
        }
        // The height the new width needs, as the system asks the window's delegate while a person pulls an edge.
        if let asked = window.delegate?.windowWillResize?(window, to: frame.size), asked.height > frame.height {
            if !held.edges.contains(.top) { frame.origin.y -= asked.height - frame.height }
            frame.size.height = asked.height
            // It goes the other way where an edge of the screen stops it, the title bar below the menu bar first.
            let (low, high) = (min(room.minY, start.minY), max(room.maxY, start.maxY))
            frame.origin.y = min(max(frame.minY, low), high - frame.height)
        }
        guard frame != window.frame else { return }
        window.setFrame(frame, display: true)
    }
}
