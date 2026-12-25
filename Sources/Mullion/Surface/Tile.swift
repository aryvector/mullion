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

    override func draw(in context: CGContext) { paint?(context) }

    // A tile shows its new state at once. Motion is asked for by name, never added by the system.
    override func action(forKey event: String) -> (any CAAction)? { nil }
}
