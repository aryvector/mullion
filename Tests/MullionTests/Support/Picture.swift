import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// A picture as plain bytes: red, green, blue, alpha for each pixel, in sRGB, rows from the top.
struct Picture {
    var width: Int
    var height: Int
    var bytes: [UInt8]

    /// SPEC section 18: a later run must match its reference with no channel off by more than 2 levels, on at
    /// most 0.1% of the pixels.
    static let levels = 2
    static let share = 0.001

    init(width: Int, height: Int, bytes: [UInt8]) {
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    init?(file: URL) {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        self.init(image)
    }

    init?(_ image: CGImage) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let data = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        width = image.width
        height = image.height
        bytes = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// The colour of one pixel, counted from the top leading corner.
    func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(bytes[(y * width + x) * 4..<(y * width + x) * 4 + 4]) }

    /// The picture without its first rows: a window without its title bar.
    func dropping(top rows: Int) -> Picture {
        let rows = min(max(rows, 0), height)
        return Picture(width: width, height: height - rows, bytes: Array(bytes[(rows * width * 4)...]))
    }

    /// How many pixels have a channel that is off by more than `levels`. Nil when the sizes differ.
    func pixelsOff(from other: Picture) -> Int? {
        guard width == other.width, height == other.height else { return nil }
        // A picture that is drawn the same way twice is the same byte for byte, and most are: those are not
        // walked pixel by pixel, which would slow the tests that run beside them under the address checker.
        if bytes == other.bytes { return 0 }
        var off = 0
        for pixel in 0..<width * height {
            let at = pixel * 4
            if (0..<4).contains(where: { abs(Int(bytes[at + $0]) - Int(other.bytes[at + $0])) > Self.levels }) {
                off += 1
            }
        }
        return off
    }

    /// Writes the picture as a PNG file in sRGB.
    func write(to file: URL) throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let destination = try #require(
            CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    func matches(_ other: Picture) -> Bool {
        guard let off = pixelsOff(from: other) else { return false }
        return Double(off) <= Double(width * height) * Self.share
    }
}

/// Where the reference pictures are kept in the repository, and where a run puts a picture that has none yet.
enum Pictures {
    static let references = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Pictures")
    static let candidates = DrivenApp.products.appendingPathComponent("picture-candidates")

    /// Takes a shot of the app's window and holds it against the reference of that name.
    ///
    /// A screen that is new has no reference yet: its picture is kept as a candidate and the test notes that as
    /// a known issue, until a person has checked it part by part and it becomes the reference. A reference
    /// that exists must match.
    /// `cut` takes rows off the top of the shot before it is compared, in pixels.
    static func hold(_ app: DrivenApp, against name: String, droppingTop cut: Int = 0) throws {
        try FileManager.default.createDirectory(at: candidates, withIntermediateDirectories: true)
        let candidate = candidates.appendingPathComponent(name)
        try app.ok("shot \(candidate.path)")
        try hold(try #require(Picture(file: candidate)).dropping(top: cut), at: candidate, against: name)
    }

    /// Holds a picture made in the test's own process against the reference of that name: a block's frame.
    static func hold(_ made: Picture, against name: String) throws {
        try FileManager.default.createDirectory(at: candidates, withIntermediateDirectories: true)
        let candidate = candidates.appendingPathComponent(name)
        try made.write(to: candidate)
        try hold(made, at: candidate, against: name)
    }

    private static func hold(_ made: Picture, at candidate: URL, against name: String) throws {
        guard let reference = Picture(file: references.appendingPathComponent(name)) else {
            withKnownIssue("no reference picture \(name) yet: a candidate until it is checked") {
                Issue.record("the candidate is at \(candidate.path)")
            }
            return
        }
        // Asked for outside, or a failure prints every byte of both pictures: gigabytes, and minutes.
        let same = made.matches(reference)
        #expect(
            same,
            "\(made.pixelsOff(from: reference).map(String.init) ?? "size differs:") pixels off; the candidate is at \(candidate.path)"
        )
    }
}
