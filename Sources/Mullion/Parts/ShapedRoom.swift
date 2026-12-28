import CoreGraphics

extension Part {
    /// The same part in a shape of its own, such as a viewer in the shape of the video: as wide as its room, and as tall as
    /// the shape makes it. Where there is not that much height it is as tall as there is and narrower, in the middle across.
    ///
    /// ```swift
    /// let frame = Value(CGSize(width: 1920, height: 1080))
    ///
    /// Column {
    ///     Viewer().shape(frame)
    ///     Transport()
    /// }
    /// ```
    ///
    /// Only the ratio of the two sides counts. What stands after the part in a column follows right under it, and room that
    /// is left over is at the column's end. The part gives way before anything beside it is cut: give it a
    /// `smallest(height:)` to keep some of it. Another shape in the value lays the window out again. With a side of zero
    /// or less the part has all its room.
    ///
    /// Cost: one more node, and one more measure of the area around it when that area gets another width.
    public func shape(_ shape: Reading<CGSize>) -> any Part { InShape(part: self, shape: shape) }
}

private struct InShape: BuiltIn {
    let part: any Part
    let shape: Reading<CGSize>

    func node() -> Node {
        let node = InShapeNode(shape)
        node.adopt([part.build()])
        return node
    }
}

@MainActor private final class InShapeNode: Node {
    private let shape: Reading<CGSize>
    private var watching: Watch?
    /// The most the shape allows it to be, as it was set last, and the most the app allows it.
    private var fitted: Double?
    private var most: Double?

    init(_ shape: Reading<CGSize>) {
        self.shape = shape
        super.init()
        watching = shape.watch { [weak self] in self?.resized() }
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .fill) }

    /// How tall the shape is for each point of its width. Nil for one that is no shape.
    private var ratio: Double? {
        let ratio = shape.value.height / shape.value.width
        return shape.value.width > 0 && ratio > 0 && ratio.isFinite ? ratio : nil
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let asked = children.first?.measure(pass) ?? Request()
        pass.turnsOnRoom = true
        // The app may have set the limit since, and a token sets it at each measure.
        if largest.height != fitted { most = largest.height }
        let tall = ratio.flatMap { pass.room.isFinite ? $0 * max(pass.room, 0) : nil }
        fitted = tall.map { min($0, most ?? .infinity) } ?? most
        largest.height = fitted
        return Request(
            least: CGSize(
                width: children.first?.smallest.width ?? 0, height: children.first?.smallest.height ?? 0),
            wanted: CGSize(width: asked.wanted.width, height: tall ?? asked.wanted.height))
    }

    override func arrange(_ pass: LayoutPass) {
        var box = frame
        // A pixel that the height lost as its edges went to whole ones makes nothing narrower.
        if let ratio, frame.height + 1 / pass.scale < frame.width * ratio {
            box.size.width = frame.height / ratio
            box.origin.x += (frame.width - box.width) / 2
        } else if let ratio {
            box.size.height = min(frame.width * ratio, frame.height)
        }
        children.first?.place(in: box, pass)
    }
}
