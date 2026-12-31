import AppKit

/// One small area of a surface with a layer of its own.
///
/// A window is cut into such layers so that a change draws a small layer again, never the window: one large
/// layer that is drawn again and again swells to several copies of itself (spec section 15, "What the memory
/// line taught").
final class TileLayer: CALayer {
    var paint: ((CGContext) -> Void)?

    /// A layer that `painting` draws.
    @MainActor convenience init(painting: @escaping @MainActor (TileLayer, CGContext) -> Void) {
        self.init()
        // Measured: a layer that names no format is given one by the system at its first drawing, and that was
        // 8 bytes a pixel on a wide-colour screen. Every colour of a theme is an sRGB colour of 8 bits a channel.
        contentsFormat = .RGBA8Uint
        paint = { [weak self] context in
            // A layer of a window is always drawn on the main thread.
            MainActor.assumeIsolated { if let self { painting(self, context) } }
        }
    }

    /// What was asked for while the layer was being drawn, as by a value that a part writes then: the system forgets it
    /// (seen in a test), so it is asked for again when the drawing is done. Nil while it is not being drawn.
    private var askedMeanwhile: [CGRect]?

    override func display() {
        askedMeanwhile = []
        super.display()
        let asked = askedMeanwhile ?? []
        askedMeanwhile = nil
        for box in asked { super.setNeedsDisplay(box) }
    }

    override func setNeedsDisplay(_ box: CGRect) {
        #if DEBUG
            asked.append(box)
        #endif
        askedMeanwhile?.append(box)
        super.setNeedsDisplay(box)
    }

    override func setNeedsDisplay() {
        #if DEBUG
            asked = [bounds]
        #endif
        askedMeanwhile?.append(bounds)
        super.setNeedsDisplay()
    }

    #if DEBUG
        /// What this layer drew since it was last drawn whole, for the comparison with a window drawn anew: for each time
        /// the pieces that were asked for since the time before. The system cuts a slanted line at each piece.
        private(set) var drawn: [[CGRect]] = []
        private var asked: [CGRect] = []
        /// The colours it was last drawn in. The system chooses them.
        private(set) var space: CGColorSpace?
    #endif

    override func draw(in context: CGContext) {
        #if DEBUG
            let box = context.boundingBoxOfClipPath
            // The clip is the box around the pieces. Where it is another one, the system drew something else than was asked.
            let pieces = asked.map { $0.intersection(bounds) }.filter { !$0.isEmpty }
            let isAsked = pieces.reduce(CGRect.null) { $0.union($1) } == box && !pieces.contains(box)
            asked = []
            space = context.colorSpace
            if !isAsked { drawn.removeAll { $0.allSatisfy(box.contains) } }
            drawn.append(isAsked ? pieces : [box])
            // shortcut: 50 boxes and the first, which is the whole; past that a slanted line may be told, more if one is.
            if drawn.count > 51 { drawn.remove(at: 1) }
        #endif
        paint?(context)
    }

    // A tile shows its new state at once. Motion is asked for by name, never added by the system.
    override func action(forKey event: String) -> (any CAAction)? { nil }
}
