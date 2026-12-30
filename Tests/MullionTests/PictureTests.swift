import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Mullion

// CONTROLS, "Picture": "States: loading (a `color.track` box of the final size, so nothing jumps), shown,
// failed (the name and a mark). Spoken: image, and its name. A picture without a name is skipped as decoration. …
// Cost: decoded off the main thread at the shown size; memory per picture; the cache limit holds."
// SPEC 15: "Pictures are decoded at the size they are shown, off the main thread, into a cache with a size
// limit." "Every cache has a limit and gives memory back when the system reports pressure."

@MainActor @Suite struct PictureParts {
    let look: Look
    let folder: URL

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// A picture of that many pixels: its left half one colour, its right half another.
    private func pixels(_ width: Int, _ height: Int) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
        return try #require(context.makeImage())
    }

    /// The same picture as a PNG file in the test's folder.
    private func file(_ name: String, _ width: Int, _ height: Int, as kind: UTType = .png) throws -> URL {
        let url = folder.appendingPathComponent(name)
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, kind.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try pixels(width, height), nil)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private func show(_ part: any Part, _ width: Double, _ height: Double) -> (surface: Surface, node: PictureNode?) {
        let surface = Surface(look: look, size: CGSize(width: width, height: height))
        let root = Column { part }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        return (surface, root.children.first as? PictureNode)
    }

    private func shot(_ surface: Surface) throws -> Picture {
        let image = try #require(surface.picture())
        return try #require(Picture(image))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    @Test func aPictureFromAFileIsDecodedAtTheSizeItIsShownAndAwayFromTheMainThread() async throws {
        let url = try file("wide.png", 2000, 1000)
        let (surface, found) = show(Mullion.Picture(file: url).width(.fixed(100)).height(.fixed(50)), 200, 100)
        let node = try #require(found)
        // Nothing was read yet: the main thread did not wait for the file.
        #expect(node.state == .loading)
        #expect(try shot(surface).pixel(20, 20) == bytes(.track))
        await look.pictures.idle()
        guard case .shown(let image) = node.state else {
            Issue.record("the picture is \(node.state)")
            return
        }
        // 100 by 50 points at scale 2, to the next step of the decoder, and far from the file's 2000 by 1000.
        #expect(image.width >= 200 && image.width <= 256)
        #expect(look.pictures.decodedOnMain == 0)
        let picture = try shot(surface)
        #expect(picture.pixel(20, 50) == [255, 0, 0, 255])
        #expect(picture.pixel(180, 50) == [0, 0, 255, 255])
        // Shown again, the decoded picture comes from the cache with no second decode.
        let decodes = look.pictures.decodes
        let (_, again) = show(Mullion.Picture(file: url).width(.fixed(100)).height(.fixed(50)), 200, 100)
        #expect(again?.state == node.state)
        #expect(look.pictures.decodes == decodes)
    }

    @Test func aPictureThatCannotBeReadIsShownAsFailedWithItsNameAndAMark() async throws {
        let broken = folder.appendingPathComponent("broken.png")
        try Data("this is no picture".utf8).write(to: broken)
        let missing = folder.appendingPathComponent("not there.png")
        let text = folder.appendingPathComponent("notes.txt")
        try Data("plain text".utf8).write(to: text)
        // A pipe that nobody writes to: reading it would wait for ever (SPEC 16: a bad file "is never trusted").
        let pipe = folder.appendingPathComponent("pipe.png")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        for url in [broken, missing, text, folder, pipe] {
            let (surface, found) = show(
                Mullion.Picture(file: url, name: "Holiday").width(.fixed(160)).height(.fixed(60)), 200, 100)
            let node = try #require(found)
            await look.pictures.idle()
            #expect(node.state == .failed, "\(url.lastPathComponent)")
            let items = node.items
            #expect(items.map(\.name) == ["Holiday"])
            #expect(items.map(\.value) == [Words.pictureFailed])
            let picture = try shot(surface)
            let seen = Set((0..<120).flatMap { y in (0..<320).map { picture.pixel($0, y) } })
            #expect(seen.contains(bytes(.track)) && seen.contains(bytes(.bad)) && seen.contains(bytes(.muted)))
        }
    }

    // A file is not trusted: only the common kinds of still picture are handed to a decoder. A sound picture
    // of another kind is refused, whatever its name says.
    @Test func aPictureOfAKindThatIsNotReadIsRefused() async throws {
        for name in ["old.bmp", "dressed-up.png"] {
            let url = try file(name, 40, 20, as: .bmp)
            let (_, found) = show(Mullion.Picture(file: url).width(.fixed(100)).height(.fixed(50)), 200, 100)
            await look.pictures.idle()
            #expect(try #require(found).state == .failed, "\(name)")
        }
    }

    // A file that claims more pixels than any picture has is refused before a pixel of it is decoded.
    @Test func aPictureFileOfAbsurdSizeIsRefused() async throws {
        #expect(PictureShelf.isSound(pixels: CGSize(width: 12000, height: 9000)))
        #expect(!PictureShelf.isSound(pixels: CGSize(width: 100_000, height: 100_000)))
        #expect(!PictureShelf.isSound(pixels: CGSize(width: 0, height: 10)))
        #expect(!PictureShelf.isSound(pixels: CGSize(width: Double.nan, height: 10)))
    }

    @Test func pixelsTheAppGivesAreShownAtOnce() throws {
        let (surface, found) = show(Mullion.Picture(try pixels(40, 20)).width(.fixed(100)).height(.fixed(50)), 200, 100)
        guard case .shown = try #require(found).state else {
            Issue.record("pixels the app gave are not shown at once")
            return
        }
        #expect(try shot(surface).pixel(20, 50) == [255, 0, 0, 255])
    }

    // "`fit`: fill the box, fit inside it, stretch to it, or true size."
    @Test func aPictureFillsItsBoxFitsInsideItOrHasItsTrueSize() throws {
        let image = try pixels(40, 20)
        // A box of 60 by 60 points, 120 pixels a side, for a picture twice as wide as high.
        let (fitted, _) = show(Mullion.Picture(image, fit: .fit).width(.fixed(60)).height(.fixed(60)), 60, 60)
        let fit = try shot(fitted)
        #expect(fit.pixel(10, 60) == [255, 0, 0, 255])
        #expect(fit.pixel(110, 60) == [0, 0, 255, 255])
        // Above and below the picture the box is empty.
        #expect(fit.pixel(60, 5) == bytes(.bg))
        #expect(fit.pixel(60, 115) == bytes(.bg))

        let (filled, _) = show(Mullion.Picture(image, fit: .fill).width(.fixed(60)).height(.fixed(60)), 60, 60)
        let fill = try shot(filled)
        // The picture covers the box, so its sides are cut off and its middle is in the middle.
        #expect(fill.pixel(60, 5) != bytes(.bg))
        #expect(fill.pixel(40, 60) == [255, 0, 0, 255])
        #expect(fill.pixel(80, 60) == [0, 0, 255, 255])

        let (pulled, _) = show(Mullion.Picture(image, fit: .stretch).width(.fixed(60)).height(.fixed(60)), 60, 60)
        let stretched = try shot(pulled)
        // Every corner of the box is the picture's own corner: nothing is empty, and nothing is cut off.
        for row in [5, 115] {
            #expect(stretched.pixel(10, row) == [255, 0, 0, 255] && stretched.pixel(50, row) == [255, 0, 0, 255])
            #expect(stretched.pixel(70, row) == [0, 0, 255, 255] && stretched.pixel(110, row) == [0, 0, 255, 255])
        }

        let (surface, found) = show(Mullion.Picture(image, fit: .trueSize), 200, 100)
        #expect(try #require(found).frame.size == CGSize(width: 40, height: 20))
        #expect(try shot(surface).pixel(78, 20) == [0, 0, 255, 255])
    }

    // A file's size is known only once it was read: the part then takes it.
    @Test func aFileShownAtItsTrueSizeTakesThatSizeOnceItIsRead() async throws {
        let url = try file("small.png", 40, 20)
        let (surface, found) = show(Mullion.Picture(file: url, fit: .trueSize), 200, 100)
        let node = try #require(found)
        await look.pictures.idle()
        surface.layoutSubtreeIfNeeded()
        #expect(node.frame.size == CGSize(width: 40, height: 20))
        #expect(try shot(surface).pixel(78, 20) == [0, 0, 255, 255])
        #expect(look.pictures.decodes == 1)
    }

    // "Cost: decoded off the main thread at the shown size": a file that several parts show at one size is
    // read once, also when they ask for it at the same moment.
    @Test func aFileThatSeveralPartsShowIsDecodedOnce() async throws {
        let url = try file("shared.png", 40, 20)
        let decodes = look.pictures.decodes
        let (surface, _) = show(
            Row {
                for _ in 1...4 { Mullion.Picture(file: url, fit: .fit).width(.fixed(40)).height(.fixed(20)) }
            }, 200, 100)
        await look.pictures.idle()
        surface.layoutSubtreeIfNeeded()
        #expect(look.pictures.decodes == decodes + 1)
        for x in [40, 136, 232, 328] { #expect(try shot(surface).pixel(x, 20) != bytes(.bg)) }
    }

    // SPEC 15: every cache has a limit. What is remembered of each file, its size or that it is no picture,
    // is kept for a counted number of files, and let go of with the pictures when memory is short.
    @Test func whatIsRememberedOfFilesHasALimit() {
        let shelf = PictureShelf()
        for file in 0..<(PictureShelf.mostPaths + 10) {
            shelf.note(natural: CGSize(width: 4, height: 4), of: "/pictures/\(file).png")
            shelf.refuse("/pictures/\(file).txt")
        }
        #expect(shelf.pathCount <= 2 * PictureShelf.mostPaths && shelf.pathCount >= 20)
        #expect(shelf.hasRefused("/pictures/\(PictureShelf.mostPaths + 9).txt"))
        shelf.giveBack()
        #expect(shelf.pathCount == 0)
    }

    @Test func aPictureWithoutANameIsNotSpoken() throws {
        let image = try pixels(40, 20)
        let (_, unnamed) = show(Mullion.Picture(image), 100, 100)
        #expect(try #require(unnamed).items.isEmpty)
        let (_, named) = show(Mullion.Picture(image, name: "Holiday"), 100, 100)
        let items = try #require(named).items
        #expect(items.map(\.name) == ["Holiday"])
        guard case .image = items.first?.role else {
            Issue.record("a picture is not told as an image")
            return
        }
    }

    @Test func theCacheHoldsItsLimitAndGivesItsMemoryBack() throws {
        let shelf = PictureShelf()
        let large = try pixels(1024, 1024)
        let each = large.bytesPerRow * large.height
        let fits = PictureShelf.mostBytes / each
        for index in 0..<(fits + 3) { shelf.keep(large, for: "picture \(index)", side: 1024) }
        #expect(shelf.bytes <= PictureShelf.mostBytes)
        #expect(shelf.bytes == fits * each)
        // The oldest went first; the newest are there.
        #expect(shelf.image(for: "picture 0", side: 1024) == nil)
        #expect(shelf.image(for: "picture \(fits + 2)", side: 1024) != nil)
        // One picture larger than the whole cache is not kept at all.
        let huge = try pixels(4096, 2200)
        #expect(huge.bytesPerRow * huge.height > PictureShelf.mostBytes)
        shelf.keep(huge, for: "huge", side: 4096)
        #expect(shelf.image(for: "huge", side: 4096) == nil)
        shelf.giveBack()
        #expect(shelf.bytes == 0)
    }

    // SPEC 15: "A file that claims more than 256 million pixels is refused before one is decoded. A picture is
    // decoded no larger than it is shown and never over 4096 pixels a side, and the cache of decoded pictures
    // holds 32 MB at most."
    @Test func theLimitsAreTheNumbersTheSpecGives() {
        #expect(PictureShelf.mostBytes == 32 * 1024 * 1024)
        #expect(PictureShelf.isSound(pixels: CGSize(width: 16000, height: 16000)))
        #expect(!PictureShelf.isSound(pixels: CGSize(width: 16000, height: 16001)))
        let (large, wall) = (CGSize(width: 12000, height: 9000), CGSize(width: 20000, height: 20000))
        for fit in [Mullion.Picture.Fit.fit, .fill, .trueSize] {
            #expect(PictureShelf.side(natural: large, box: wall, fit: fit) == 4096)
        }
        // Never larger than the file itself, however large it is shown.
        #expect(PictureShelf.side(natural: CGSize(width: 100, height: 50), box: wall, fit: .fill) == 100)
    }

    // CONTROLS, Picture: "Cost: … memory per picture": the pixels it is shown at, on the ladder of sizes, not
    // those of its file.
    @Test func aLargeFileShownSmallCostsWhatIsShown() async throws {
        let url = try file("large.png", 2000, 1000)
        let (surface, _) = show(Mullion.Picture(file: url).width(.fixed(100)).height(.fixed(50)), 200, 100)
        await look.pictures.idle()
        surface.layoutSubtreeIfNeeded()
        // 100 points are 200 pixels at this scale: decoded 256 by 128, four bytes each.
        #expect(look.pictures.bytes > 0 && look.pictures.bytes <= 256 * 128 * 4)
    }

    // "A file that changes on disk while the app runs is not read again."
    @Test func aFileThatChangesOnDiskIsNotReadAgain() async throws {
        let url = try file("changing.png", 40, 20)
        func shown() async throws -> Picture {
            let (surface, _) = show(Mullion.Picture(file: url).width(.fixed(40)).height(.fixed(20)), 200, 100)
            await look.pictures.idle()
            surface.layoutSubtreeIfNeeded()
            return try shot(surface)
        }
        let before = try await shown()
        #expect(look.pictures.decodes == 1)
        _ = try file("changing.png", 400, 20)
        let after = try await shown()
        #expect(look.pictures.decodes == 1 && after.bytes == before.bytes)
    }

    // A file reader is fed broken input, and must never crash, hang or over-read: files of each kind that is written
    // here, cut short, with bytes changed, and with a head that claims other sizes.
    @Test func brokenAndCraftedPictureFilesNeverCrashTheReader() throws {
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ below: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(max(below, 1)))
        }
        let box = CGSize(width: 64, height: 64)
        var read = 0
        for kind in [UTType.png, .jpeg, .tiff, .gif] {
            let good = [UInt8](try Data(contentsOf: try file("good", 48, 24, as: kind)))
            for round in 0..<150 {
                var bytes = good
                switch round % 3 {
                case 0: bytes = Array(bytes.prefix(next(bytes.count)))
                case 1: for _ in 0...next(8) { bytes[next(bytes.count)] = UInt8(next(256)) }
                default: for _ in 0...next(4) { bytes[next(min(64, bytes.count))] = 0xFF }
                }
                let url = folder.appendingPathComponent("fuzzed")
                try Data(bytes).write(to: url)
                guard let decoded = PictureShelf.decode(url, box: box, fit: .fit) else { continue }
                read += 1
                #expect(PictureShelf.isSound(pixels: decoded.natural))
                #expect(decoded.image.width <= 4096 && decoded.image.height <= 4096)
            }
        }
        // Some of them are still pictures: the search reaches the decoder, not only its refusals.
        #expect(read > 0)
    }
}
