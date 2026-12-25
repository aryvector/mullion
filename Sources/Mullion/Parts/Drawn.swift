import CoreGraphics

// Of `package` access: the theme picker's samples and the demo's pages are drawn with it. An app cannot use it;
// what an app draws itself is a `CustomPart` (spec section 11).

/// A part that draws itself with a painter.
package struct Drawn: BuiltIn {
    let size: @MainActor (Theme) -> CGSize
    let draw: @MainActor (Painter, CGSize) -> Void
    var items: (@MainActor (Theme, CGSize) -> [Item])?
    var press: (@MainActor (CGPoint, CGSize) -> Void)?
    var watches: [@MainActor (DrawnNode) -> Watch] = []

    /// `size` is what it asks for when it hugs, in that theme. `draw` gets a painter and the part's size.
    package init(
        size: @escaping @MainActor (Theme) -> CGSize, draw: @escaping @MainActor (Painter, CGSize) -> Void
    ) {
        self.size = size
        self.draw = draw
    }

    /// What a screen reader is told is in it, boxes counted from its top leading corner.
    package func items(_ items: @escaping @MainActor (Theme, CGSize) -> [Item]) -> Drawn {
        var copy = self
        copy.items = items
        return copy
    }

    /// What a click inside it does, given where it was and how big the part is now.
    package func onPress(_ press: @escaping @MainActor (CGPoint, CGSize) -> Void) -> Drawn {
        var copy = self
        copy.press = press
        return copy
    }

    /// Draws it again when this reading changes. With `resizes`, it is also asked again how big it wants to be.
    package func follows<T>(_ reading: Reading<T>, resizes: Bool = false) -> Drawn {
        var copy = self
        copy.watches.append { node in
            reading.watch { [weak node] in
                node?.changed()
                if resizes { node?.resized() }
            }
        }
        return copy
    }

    func node() -> Node {
        let node = DrawnNode(self)
        node.watching = watches.map { $0(node) }
        return node
    }
}

@MainActor final class DrawnNode: Node {
    private let part: Drawn
    /// Held so that the watching ends when this node is freed.
    var watching: [Watch] = []
    #if DEBUG
        /// How often it drew, for the test that only what reads a value is drawn again.
        private(set) var drawCount = 0
    #endif

    override var paints: Bool { true }
    // Drawn as a control is: turned round inside its box in a right-to-left window, with what it tells a
    // screen reader and where it is pressed (spec section 5, "Right-to-left, as built").
    override var mirrorsInside: Bool { true }

    init(_ part: Drawn) { self.part = part }

    override func ask(_ pass: LayoutPass) -> Request {
        let size = part.size(pass.theme)
        return Request(least: .zero, wanted: size)
    }

    override func draw(_ painter: Painter) {
        #if DEBUG
            drawCount += 1
        #endif
        part.draw(painter, frame.size)
    }

    override var items: [Item] {
        guard let surface, let items = part.items else { return [] }
        return items(surface.look.theme, frame.size)
    }

    override func press(at point: CGPoint) -> Bool {
        guard let press = part.press else { return false }
        press(point, frame.size)
        return true
    }
}
