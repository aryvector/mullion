import AppKit
import CoreVideo
import IOSurface
import Metal

/// A tree of parts drawn into a picture instead of a window: a title bar, a card or a label in a frame of video
/// that looks exactly like the app (spec section 12).
///
/// ```swift
/// let card = Block(theme: "dark", scale: 2) {
///     Window("inspect", width: 520) {
///         Heading("map key")
///         Text("the gate is north of the bridge")
///     }
/// }
/// // The same input gives the same pixels. False: nothing was drawn, as into a target of another format.
/// guard card.draw(at: 1.25, into: target) else { return }
/// ```
///
/// A block is a snapshot. It is made on the main thread, where the parts are laid out and their drawing is
/// written down once; after that it holds no part, no `Value` and no watcher, and `draw` runs on any thread.
/// It has no clock, no input and no focus, and reads in the app's direction, as its windows do: from the
/// right in a right-to-left language. The caller owns the target: Mullion draws into it and keeps no
/// frame. A drawn target may be kept and used again while the block is the same.
///
/// Cost: the marks of one drawing, a few hundred bytes for each part. `draw` fills the target's pixels once
/// and lays out each line of text once; nothing is kept between two calls.
public struct Block: @unchecked Sendable {
    // Unchecked: every mark is made once and never changed, and holds only things of the system that may be
    // read from any thread (a path, a picture, a colour, a face). A laid-out line is not among them: a block's
    // text is laid out where it is drawn.
    private struct Frame {
        var time: Double
        var marks: [Mark]
        var size: CGSize
        var scale: Double
        var clear: Bool
    }

    private let frames: [Frame]

    /// How big the block is, in points.
    ///
    /// ```swift
    /// let frame = Block(theme: "dark", scale: 2) { Text("Scene 4") }
    /// let wide = frame.size.width
    /// ```
    ///
    /// Cost: nothing; it is kept.
    public var size: CGSize { frames.first?.size ?? .zero }

    /// How big a target for it is, in pixels: its size times its scale.
    ///
    /// ```swift
    /// let (wide, tall) = title.pixels
    /// CVPixelBufferCreate(nil, wide, tall, kCVPixelFormatType_32BGRA, nil, &buffer)
    /// ```
    ///
    /// Cost: two multiplications.
    public var pixels: (width: Int, height: Int) {
        guard let first = frames.first else { return (0, 0) }
        return (Int((first.size.width * first.scale).rounded(.up)), Int((first.size.height * first.scale).rounded(.up)))
    }

    /// A window with its title bar, drawn as a picture.
    /// - Parameters:
    ///   - theme: the name of the theme it is drawn in, which need not be the app's.
    ///   - scale: pixels for one point: 2 for sharp text at 4K.
    ///   - clear: true leaves what is behind the parts as it is in the target, for a block laid over footage.
    ///     False clears the target and fills the block's box with the theme's background.
    ///   - moreContrast: true takes the theme's colours for more contrast.
    ///   - tokens: the token set the theme is taken from. Mullion's own when nil.
    @MainActor public init(
        theme: String, scale: Double = 1, clear: Bool = false, moreContrast: Bool = false, tokens: TokenSet? = nil,
        _ window: () -> Window
    ) {
        let window = window()
        let node = Chrome.node(for: window)
        node.wish = Pair(width: window.width.map { .points($0) }, height: window.height.map { .points($0) })
        let look = Look(moreContrast, tokens)
        frames = Self.frame(node, look, named: theme, scale: scale, clear: clear).map { [$0] } ?? []
    }

    /// Parts drawn as a picture, one under the other. The parameters are those of a window's block.
    @MainActor public init(
        theme: String, scale: Double = 1, clear: Bool = false, moreContrast: Bool = false, tokens: TokenSet? = nil,
        @Parts _ parts: () -> [any Part]
    ) {
        let node = LineNode(.down, gap: .space0, align: .start)
        node.adopt(parts().build())
        let look = Look(moreContrast, tokens)
        frames = Self.frame(node, look, named: theme, scale: scale, clear: clear).map { [$0] } ?? []
    }

    /// One block that shows another from each of these times on: `draw(at:)` picks the last whose time is not
    /// after the time asked for, and the first before all of them. Nothing moves between two of them.
    ///
    /// ```swift
    /// let title = Block(from: [
    ///     (at: 0, block: Block(theme: "dark") { Text("Act one") }),
    ///     (at: 4, block: Block(theme: "dark") { Text("Act two") }),
    /// ])
    /// ```
    ///
    /// Cost: the frames of the blocks it is made of, kept once each; no part is laid out again.
    public init(from keys: [(at: Double, block: Block)]) {
        frames = keys.sorted { $0.at < $1.at }.compactMap { key in
            key.block.frames.first.map {
                Frame(time: key.at, marks: $0.marks, size: $0.size, scale: $0.scale, clear: $0.clear)
            }
        }
    }

    /// Lays the tree out at the size it asks for and writes down what it draws.
    @MainActor private static func frame(
        _ node: Node, _ look: Look?, named theme: String, scale: Double, clear: Bool
    ) -> Frame? {
        // A look that could not be had was said already, with its cause.
        guard let look else { return nil }
        guard look.choose(.pinned(theme)), scale > 0, scale <= Self.mostScale else {
            Mistake.found(Words.blockNotMade(theme))
            return nil
        }
        // A side the tree gives no length for is as long as its content: the tree is measured with the room
        // of the largest block, then laid out once at what it asked for. A surface of no size lays nothing out.
        let surface = Surface(look: look, size: .zero)
        surface.laysOutABlock = true
        surface.setScale(scale)
        surface.adopt(node)
        let wanted = surface.request(room: Self.most).wanted
        let size = CGSize(width: min(wanted.width, Self.most), height: min(wanted.height, Self.most))
        surface.setFrameSize(size)
        surface.layoutSubtreeIfNeeded()
        let tape = Tape()
        let painter = Painter(onto: tape, theme: look.theme, scale: scale, fonts: look.fonts)
        if !clear { painter.fill(CGRect(origin: .zero, size: size), .bg) }
        surface.paintAll(painter)
        surface.adopt(nil)
        return Frame(time: 0, marks: tape.marks, size: size, scale: scale, clear: clear)
    }

    /// Data, not look: the longest side of a block, in points. A target of video is far smaller.
    private static let most = 16384.0
    /// The most pixels for one point: the longest side in pixels is then a number any target is far under.
    private static let mostScale = 1000.0

    private func frame(at time: Double) -> Frame? { frames.last { $0.time <= time } ?? frames.first }

    /// Draws the block as it is at `time` into a bitmap, from the bitmap's top leading corner.
    func draw(at time: Double, into context: CGContext) {
        guard let frame = frame(at: time) else { return }
        context.saveGState()
        Mark.prepare(context)
        // A clear block is laid over what the target holds; another starts from a clear target.
        if !frame.clear { context.clear(CGRect(x: 0, y: 0, width: context.width, height: context.height)) }
        context.translateBy(x: 0, y: Double(context.height))
        context.scaleBy(x: frame.scale, y: -frame.scale)
        for mark in frame.marks { mark.draw(in: context) }
        context.restoreGState()
    }

    /// Draws the block as it is at `time` into a pixel buffer of four bytes a pixel in the order blue, green,
    /// red, alpha (`kCVPixelFormatType_32BGRA`), from its top leading corner. On any thread. False, and
    /// nothing drawn, for a buffer of another format or one the system does not hand out.
    ///
    /// ```swift
    /// guard title.draw(at: frameTime, into: pixelBuffer) else { return }
    /// ```
    ///
    /// Cost: the kept marks played once into the buffer; nothing is laid out and no memory is kept.
    public func draw(at time: Double, into target: CVPixelBuffer) -> Bool {
        guard CVPixelBufferGetPixelFormatType(target) == kCVPixelFormatType_32BGRA,
            CVPixelBufferLockBaseAddress(target, []) == kCVReturnSuccess
        else { return false }
        defer { CVPixelBufferUnlockBaseAddress(target, []) }
        return draw(
            at: time, into: CVPixelBufferGetBaseAddress(target), width: CVPixelBufferGetWidth(target),
            height: CVPixelBufferGetHeight(target), bytesPerRow: CVPixelBufferGetBytesPerRow(target))
    }

    /// Draws the block as it is at `time` into a texture of the format `bgra8Unorm` or `bgra8Unorm_srgb`,
    /// from its top leading corner. On any thread. A texture made from a plane of a surface is drawn into that
    /// plane directly, as far as both reach; any other is filled from memory that is given back before this
    /// returns. False, and nothing drawn, for a texture of another format. A texture the processor cannot
    /// write (private, memoryless or only for the screen, of more than one sample, not two-dimensional) is a
    /// mistake of the app's: false, and nothing drawn.
    ///
    /// ```swift
    /// guard title.draw(at: frameTime, into: overlayTexture) else { return }
    /// ```
    ///
    /// Cost: the kept marks played once; a texture without a surface also takes the memory of one frame for as
    /// long as the call lasts.
    public func draw(at time: Double, into target: any MTLTexture) -> Bool {
        guard target.pixelFormat == .bgra8Unorm || target.pixelFormat == .bgra8Unorm_srgb else { return false }
        if let surface = target.iosurface {
            let plane = target.iosurfacePlane
            guard IOSurfaceGetBytesPerElementOfPlane(surface, plane) == 4,
                IOSurfaceLock(surface, [], nil) == KERN_SUCCESS
            else { return false }
            defer { IOSurfaceUnlock(surface, [], nil) }
            return draw(
                at: time, into: IOSurfaceGetBaseAddressOfPlane(surface, plane),
                width: min(target.width, IOSurfaceGetWidthOfPlane(surface, plane)),
                height: min(target.height, IOSurfaceGetHeightOfPlane(surface, plane)),
                bytesPerRow: IOSurfaceGetBytesPerRowOfPlane(surface, plane))
        }
        // The SDK: a private texture is never reached by the processor, a memoryless one has no memory, and
        // one only for the screen may not be written by `replace`.
        guard target.storageMode != .private, target.storageMode != .memoryless, !target.isFramebufferOnly,
            target.textureType == .type2D, target.sampleCount == 1
        else {
            Mistake.found(Words.blockTargetRefused)
            return false
        }
        let bytesPerRow = target.width * 4
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: bytesPerRow * target.height, alignment: 16)
        defer { bytes.deallocate() }
        guard draw(at: time, into: bytes, width: target.width, height: target.height, bytesPerRow: bytesPerRow)
        else { return false }
        target.replace(
            region: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0, withBytes: bytes,
            bytesPerRow: bytesPerRow)
        return true
    }

    private func draw(at time: Double, into bytes: UnsafeMutableRawPointer?, width: Int, height: Int, bytesPerRow: Int)
        -> Bool
    {
        let order = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let bytes, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                space: space, bitmapInfo: order)
        else { return false }
        draw(at: time, into: context)
        return true
    }
}

extension Look {
    /// The look of a block, whatever the Mac is set to: the theme is chosen when the block is made. Nil, and
    /// the cause said as a mistake, when Mullion's own set cannot be read.
    fileprivate convenience init?(_ moreContrast: Bool, _ tokens: TokenSet?) {
        do {
            self.init(tokens: try tokens ?? TokenSet.bundled(), systemIsDark: false, systemWantsContrast: moreContrast)
        } catch {
            Mistake.found((error as? TokenProblem)?.message ?? error.localizedDescription)
            return nil
        }
    }
}
