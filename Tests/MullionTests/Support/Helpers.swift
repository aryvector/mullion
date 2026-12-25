import CoreGraphics
import Testing

@testable import Mullion

extension Color {
    /// The colour as a pixel of a picture holds it: red, green, blue and alpha, one byte each.
    var pixel: [UInt8] { [red, green, blue, alpha].map { UInt8(($0 * 255).rounded()) } }
}

/// The first part of a kind at or under a node, in the order of the tree.
@MainActor func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
    guard let node else { return nil }
    return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
}

/// The pixels the window's own layers hold, the grid and what lies over it: what Mullion drew, without the views
/// of the system. Where nothing is drawn the picture holds `ground`, or nothing when none is given.
@MainActor func held(by surface: Surface, ground: CGColor? = nil) throws -> Picture {
    let scale = Painter.pictureScale
    let (wide, tall) = (Int(surface.bounds.width * scale), Int(surface.bounds.height * scale))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
        CGContext(
            data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    if let ground {
        context.setFillColor(ground)
        context.fill(CGRect(x: 0, y: 0, width: wide, height: tall))
    }
    context.translateBy(x: 0, y: Double(tall))
    context.scaleBy(x: scale, y: -scale)
    surface.sheet.render(in: context)
    surface.lifted.render(in: context)
    let image = try #require(context.makeImage())
    return try #require(Picture(image))
}

extension Node {
    /// A scroll in the middle of a gesture, with no momentum: as a test passes one to a part.
    func scroll(by distance: CGSize) -> Bool { scroll(by: distance, phase: .changed, momentum: false) }
}
