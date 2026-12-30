import CoreGraphics
import Foundation

/// A photo, a thumbnail or a frame (CONTROLS, "Picture").
///
/// ```swift
/// Picture(file: cover, fit: .fill, name: "Album cover")
///     .width(.fixed(160))
///     .height(.fixed(90))
/// ```
///
/// A file is read and decoded away from the main thread, at the size it is shown. Until then the picture is a
/// plain box of its final size, so nothing jumps. A file that cannot be read shows a mark and the name. A
/// picture with a name is spoken as an image; one without is decoration.
///
/// Cost: the decoded pixels at the shown size, shared through a cache of at most 32 MB.
public struct Picture: BuiltIn {
    /// How a picture sits in its box.
    ///
    /// ```swift
    /// Picture(file: photo, fit: .fit)
    /// ```
    ///
    /// Cost: one byte.
    public enum Fit: Sendable {
        /// As large as fits inside the box, whole.
        case fit
        /// Large enough to cover the box; what reaches beyond is cut off.
        case fill
        /// Pulled to the box, whatever its own shape: for a table of values, not for a photo.
        case stretch
        /// One point for each pixel of the picture, whatever the box. The part is then as large as the picture.
        case trueSize
    }

    enum Source {
        case file(URL)
        case pixels(CGImage)
    }

    let source: Source
    let fit: Fit
    let name: String?

    /// A picture read from a file. The file is not trusted: what is no picture shows as failed.
    /// - Parameter name: what a screen reader says. It is looked up in the app's strings table.
    public init(file: URL, fit: Fit = .fit, name: String? = nil) {
        source = .file(file)
        self.fit = fit
        self.name = name
    }

    /// A picture of pixels the app already holds. It is shown at once.
    public init(_ pixels: CGImage, fit: Fit = .fit, name: String? = nil) {
        source = .pixels(pixels)
        self.fit = fit
        self.name = name
    }

    func node() -> Node { PictureNode(self) }
}

@MainActor final class PictureNode: Node {
    enum State: Equatable {
        case loading
        case shown(CGImage)
        case failed
    }

    private let picture: Picture
    private(set) var state = State.loading
    /// The file and size a decode was last asked for, so that one layout asks once.
    private var asked: Int?
    private var fitted = FittedText()

    init(_ picture: Picture) {
        self.picture = picture
        if case .pixels(let image) = picture.source { state = .shown(image) }
    }

    override var paints: Bool { true }
    override var mirrorsInside: Bool { true }

    /// A picture takes the room it is given; at its true size it is as large as its pixels.
    override func ownWish() -> Pair<Wish.Kind> {
        picture.fit == .trueSize ? Pair(width: .hug, height: .hug) : Pair(width: .fill, height: .fill)
    }

    /// The picture's own size in pixels, once it is known.
    private var natural: CGSize? {
        switch picture.source {
        case .pixels(let image): CGSize(width: image.width, height: image.height)
        case .file(let url): surface?.look.pictures.natural[url.path]
        }
    }

    override func ask(_ pass: LayoutPass) -> Request {
        guard picture.fit == .trueSize, let natural else { return Request() }
        return Request(least: natural, wanted: natural)
    }

    override func arrange(_ pass: LayoutPass) {
        guard case .file(let url) = picture.source, let shelf = surface?.look.pictures else { return }
        // At its true size a picture has no box before its file was read. Any other is read once it has one.
        guard picture.fit == .trueSize || !frame.isEmpty else { return }
        if shelf.hasRefused(url.path) {
            state = .failed
            return
        }
        let box = CGSize(width: frame.width * pass.scale, height: frame.height * pass.scale)
        if let natural = shelf.natural[url.path] {
            let side = PictureShelf.side(natural: natural, box: box, fit: picture.fit)
            if let image = shelf.image(for: url.path, side: side) {
                state = .shown(image)
                return
            }
            guard asked != side else { return }
            asked = side
        } else {
            guard asked == nil else { return }
            asked = 0
        }
        let first = asked == 0
        shelf.load(url, box: box, fit: picture.fit) { [weak self] decoded in
            guard let self else { return }
            self.state = decoded.map { .shown($0.image) } ?? .failed
            self.changed()
            // At its true size the part is as large as the picture, which is known only now.
            if self.picture.fit == .trueSize, first { self.resized() }
        }
    }

    override func draw(_ painter: Painter) {
        let box = CGRect(origin: .zero, size: frame.size)
        switch state {
        case .loading: painter.fill(box, .track)
        case .shown(let image):
            // A large file is decoded smaller than it is: its true size is the file's.
            let own = natural ?? CGSize(width: image.width, height: image.height)
            painter.picture(image, size: own, in: box, fit: picture.fit)
        case .failed:
            painter.fill(box, .track)
            let theme = painter.theme
            let (pad, side) = (theme[.space3], theme[.sizeIcon])
            let mark = CGRect(x: pad, y: pad, width: side, height: side)
            painter.stroke(Icon.Name.problemMark.strokes, grid: IconShapes.grid, in: mark, .bad)
            guard let name = spoken else { return }
            let room = box.width - mark.maxX - 2 * pad
            let shown = fitted(surface?.look.shown(name) ?? name, to: room, size: .textSmall, painter)
            let line = painter.lineHeight(.textSmall)
            painter.text(
                shown, at: CGPoint(x: mark.maxX + pad, y: mark.midY - line / 2), size: .textSmall, .muted)
        }
    }

    /// The name as a screen reader says it, after the app's strings table.
    private var spoken: String? {
        guard let name = picture.name, let look = surface?.look else { return nil }
        return look.written(name)
    }

    override var items: [Item] {
        guard let spoken else { return [] }
        let value = state == .failed ? Words.pictureFailed : ""
        return [Item(.image, name: spoken, value: value, box: CGRect(origin: .zero, size: frame.size))]
    }
}
