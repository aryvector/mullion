import CoreGraphics

@testable import Mullion

/// A part of that size in points that draws what the test says: the leaf the layout tests are built from.
@MainActor func box(
    _ width: Double, _ height: Double, draw: @escaping @MainActor (Painter, CGSize) -> Void = { _, _ in }
) -> Drawn {
    Drawn(size: { _ in CGSize(width: width, height: height) }, draw: draw)
}
