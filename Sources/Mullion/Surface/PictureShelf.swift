import CoreGraphics
import Foundation
import ImageIO

/// The decoded pictures of one app, kept up to a limit (spec section 15: "Pictures are decoded at the size they
/// are shown, off the main thread, into a cache with a size limit").
///
/// A picture is kept under its file's path and the size it was decoded at. When the shelf is full the picture
/// used longest ago goes, and all go when the system is short of memory. A file that changes on disk while the
/// app runs is not read again.
// shortcut: a changed file keeps its old picture until the cache lets go of it; an app whose files change
// watches them itself, until an app needs that here.
@MainActor final class PictureShelf {
    /// The most bytes of decoded pictures that are kept.
    nonisolated static let mostBytes = 32 * 1024 * 1024
    /// The longest side a picture is decoded at, in pixels, however large it is shown.
    nonisolated static let mostSide = 4096.0
    /// A picture is decoded at a size from this ladder, so that a box that is resized does not decode a new
    /// picture for every pixel it grows.
    nonisolated static let sideStep = 64.0
    /// More pixels than any camera or screen makes. A file that claims more is refused unread.
    nonisolated static let mostPixels = 256_000_000.0

    private struct Key: Hashable {
        var path: String
        var side: Int
    }

    private struct Kept {
        var image: CGImage
        var bytes: Int
        var used: UInt64
    }

    /// What a file turned out to be: its own size in pixels, and the picture at the size asked for. Nil for
    /// a file that is no picture, is not there, or is refused.
    struct Decoded: @unchecked Sendable {
        var natural: CGSize
        var side: Int
        // A decoded picture is never changed, so it may cross from the thread that decoded it.
        var image: CGImage
    }

    private var kept: [Key: Kept] = [:]
    private var clock: UInt64 = 0
    private(set) var bytes = 0
    /// The size in pixels of each file read so far, so that a picture seen once is found without its file.
    private(set) var natural: [String: CGSize] = [:]
    /// The files that turned out to be no picture, so that none is tried for every layout.
    private var refused = Set<String>()
    /// No more paths are remembered in either table: at the limit a table starts again, and a file that is
    /// shown again is read again.
    static let mostPaths = 4096
    private var loading = 0
    /// What is being read now, and who waits for it.
    private struct Asked: Hashable {
        let path: String
        let width: Double
        let height: Double
        let fit: Picture.Fit
    }
    private var inFlight: [Asked: [@MainActor (Decoded?) -> Void]] = [:]
    private var waiting: [CheckedContinuation<Void, Never>] = []
    #if DEBUG
        /// How many files were decoded, and how many of those on the main thread, for the tests.
        private(set) var decodes = 0
        private(set) var decodedOnMain = 0
    #endif

    #if DEBUG
        nonisolated private static func isOnMain() -> Bool { Thread.isMainThread }
    #endif

    nonisolated static func isSound(pixels: CGSize) -> Bool {
        pixels.width >= 1 && pixels.height >= 1 && pixels.width * pixels.height <= mostPixels
    }

    /// The length of the longer side to decode at, for a picture of `natural` pixels shown in a box of `box`
    /// pixels: no larger than shown, never larger than the file, on the ladder.
    nonisolated static func side(natural: CGSize, box: CGSize, fit: Picture.Fit) -> Int {
        let longer = max(natural.width, natural.height)
        var scale = 1.0
        switch fit {
        case .fit: scale = min(box.width / natural.width, box.height / natural.height)
        case .fill, .stretch: scale = max(box.width / natural.width, box.height / natural.height)
        case .trueSize: break
        }
        let wanted = (longer * min(scale, 1) / sideStep).rounded(.up) * sideStep
        return Int(min(max(wanted, sideStep), longer, mostSide))
    }

    func image(for path: String, side: Int) -> CGImage? {
        guard var found = kept[Key(path: path, side: side)] else { return nil }
        clock += 1
        found.used = clock
        kept[Key(path: path, side: side)] = found
        return found.image
    }

    func hasRefused(_ path: String) -> Bool { refused.contains(path) }

    func keep(_ image: CGImage, for path: String, side: Int) {
        let size = image.bytesPerRow * image.height
        guard size <= Self.mostBytes else { return }
        let key = Key(path: path, side: side)
        if let old = kept[key] { bytes -= old.bytes }
        clock += 1
        kept[key] = Kept(image: image, bytes: size, used: clock)
        bytes += size
        while bytes > Self.mostBytes, let oldest = kept.min(by: { $0.value.used < $1.value.used }) {
            bytes -= oldest.value.bytes
            kept[oldest.key] = nil
        }
    }

    /// Lets go of every decoded picture and of what is remembered of each file. One that is still shown is
    /// held by its part.
    func giveBack() {
        kept = [:]
        bytes = 0
        natural = [:]
        refused = []
    }

    func note(natural size: CGSize, of path: String) {
        if natural.count >= Self.mostPaths { natural = [:] }
        natural[path] = size
    }

    func refuse(_ path: String) {
        if refused.count >= Self.mostPaths { refused = [] }
        refused.insert(path)
    }

    /// How many files something is remembered of.
    var pathCount: Int { natural.count + refused.count }

    /// Reads and decodes the file away from the main thread, keeps the result, and then calls `done` on the
    /// main thread: with the picture, or with nil for a file that is none.
    func load(_ url: URL, box: CGSize, fit: Picture.Fit, done: @escaping @MainActor (Decoded?) -> Void) {
        // A file that is being read for this box already is not read again: this one hears of it too.
        let asked = Asked(path: url.path, width: box.width, height: box.height, fit: fit)
        if inFlight[asked] != nil {
            inFlight[asked]?.append(done)
            return
        }
        inFlight[asked] = [done]
        loading += 1
        Task.detached(priority: .utility) {
            #if DEBUG
                let onMain = Self.isOnMain()
            #endif
            let decoded = Self.decode(url, box: box, fit: fit)
            await MainActor.run {
                #if DEBUG
                    self.decodes += 1
                    if onMain { self.decodedOnMain += 1 }
                #endif
                if let decoded {
                    self.note(natural: decoded.natural, of: url.path)
                    self.keep(decoded.image, for: url.path, side: decoded.side)
                } else {
                    self.refuse(url.path)
                }
                for done in self.inFlight.removeValue(forKey: asked) ?? [] { done(decoded) }
                self.loading -= 1
                if self.loading == 0 {
                    let waiting = self.waiting
                    self.waiting = []
                    for one in waiting { one.resume() }
                }
            }
        }
    }

    /// Returns when no file is being read: at once when none is.
    func idle() async {
        guard loading > 0 else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// True while a file is being read.
    var isLoading: Bool { loading > 0 }

    /// A file is not trusted: only still pictures of the common kinds are read, a size that no picture has is
    /// refused before a pixel is decoded, and the decoder is given the size to decode at.
    nonisolated static func decode(_ url: URL, box: CGSize, fit: Picture.Fit) -> Decoded? {
        let kinds = [
            "public.png", "public.jpeg", "public.heic", "public.tiff", "com.compuserve.gif", "org.webmproject.webp",
        ]
        let open: [CFString: Any] = [kCGImageSourceAllowableTypes: kinds, kCGImageSourceShouldCache: false]
        guard PlainFile.isPlain(url), let source = CGImageSourceCreateWithURL(url as CFURL, open as CFDictionary),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double
        else { return nil }
        let natural = CGSize(width: width, height: height)
        guard isSound(pixels: natural) else { return nil }
        let side = side(natural: natural, box: box, fit: fit)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return Decoded(natural: natural, side: side, image: image)
    }
}
