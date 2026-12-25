import AppKit
import CoreVideo
import IOSurface
import Metal
import Testing

@testable import Mullion
@testable import thousand

// SPEC 12, "Blocks: the same parts in a video frame": a block frame equals its reference picture at 1920 × 1080 in
// each theme, a block draws from a snapshot away from the main thread, and drawing one stays inside the block
// budget of SPEC section 15.

/// A pixel buffer backed by a surface the graphics card can read, of four bytes a pixel.
func blockTarget(_ width: Int, _ height: Int, format: OSType = kCVPixelFormatType_32BGRA) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    let surfaced = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    #expect(CVPixelBufferCreate(nil, width, height, format, surfaced, &made) == kCVReturnSuccess)
    return try #require(made)
}

/// What the buffer holds, as a picture.
func picture(of buffer: CVPixelBuffer) throws -> Picture {
    #expect(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let (width, height) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
    let (base, row) = (try #require(CVPixelBufferGetBaseAddress(buffer)), CVPixelBufferGetBytesPerRow(buffer))
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for y in 0..<height {
        let line = base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)
        for x in 0..<width {
            // The buffer holds blue first; a picture holds red first.
            let (from, to) = (x * 4, (y * width + x) * 4)
            bytes.replaceSubrange(to..<to + 4, with: [line[from + 2], line[from + 1], line[from], line[from + 3]])
        }
    }
    return Picture(width: width, height: height, bytes: bytes)
}

@MainActor @Suite struct Blocks {
    private func drawn(_ block: Block, at time: Double = 0) throws -> Picture {
        let target = try blockTarget(block.pixels.width, block.pixels.height)
        #expect(block.draw(at: time, into: target))
        return try picture(of: target)
    }

    private func card(_ theme: String = "dark", scale: Double = 2, _ line: String = "the gate is north of the bridge")
        -> Block
    {
        Block(theme: theme, scale: scale) {
            Window("inspect", width: 520) {
                Heading("map key")
                Text(line)
            }
        }
    }

    private func bytes(_ color: Token<Color>, in theme: String) throws -> [UInt8] {
        try #require(try TokenSet.bundled().theme(theme))[color].pixel
    }

    // The sample of SPEC 12, as it is written there. "Its own theme and scale."
    @Test func aBlockIsAsBigAsItsPartsAskAtItsScale() throws {
        let block = card()
        #expect(block.size.width == 520)
        #expect(block.size.height > 60)
        #expect(block.pixels.width == 1040)
        #expect(block.pixels.height == Int(block.size.height * 2))
        #expect(card(scale: 1).pixels.width == 520)
    }

    // "Same parts, same painter, same tokens. A block cannot drift from the app's look. There is one drawing
    // code." The block's pixels are the pixels of the same window's shot.
    @Test func aBlockHoldsThePixelsTheSameWindowShows() throws {
        let block = card()
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: false, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        let surface = Surface(look: look, size: block.size)
        surface.mirrored = false
        surface.adopt(
            Chrome.node(
                for: Window("inspect", width: 520) {
                    Heading("map key")
                    Text("the gate is north of the bridge")
                }))
        let image = try #require(surface.picture())
        let shot = try #require(Picture(image))
        let made = try drawn(block)
        #expect(made.pixelsOff(from: shot) == 0)
        #expect(made.pixel(2, made.height - 2) == (try bytes(.bg, in: "dark")))
    }

    // "The same input gives the same pixels." "A snapshot is not a `Value`, has no watchers, and can be drawn on
    // any thread." So a block draws from a snapshot away from the main thread.
    @Test func aBlockDrawsTheSamePixelsAwayFromTheMainThread() async throws {
        let block = card()
        let here = try drawn(block)
        #expect(try drawn(block).bytes == here.bytes)
        let (width, height) = block.pixels
        let there = try await Task.detached {
            #expect(pthread_main_np() == 0)
            let target = try blockTarget(width, height)
            #expect(block.draw(at: 0, into: target))
            return try picture(of: target)
        }.value
        #expect(there.bytes == here.bytes)
    }

    // "A block never reads a live `Value`": once it is made, nothing of it watches, and a change of the value
    // changes no pixel of it.
    @Test func aBlockIsASnapshotOfTheValuesItWasMadeFrom() throws {
        let line = Value("north")
        let block = Block(theme: "dark", scale: 2) { Text(line) }
        #expect(line.watcherCount == 0)
        let before = try drawn(block)
        line.value = "south of the long bridge"
        #expect(try drawn(block).bytes == before.bytes)
    }

    // "No clock. The time is passed in. It only selects keyframed values in the snapshot; it never starts
    // motion."
    @Test func theTimeSelectsOneOfTheBlocksKeysAndNothingMovesBetweenThem() throws {
        let (first, second) = (card("dark", scale: 1, "north"), card("dark", scale: 1, "south"))
        let both = Block(from: [(at: 2, block: second), (at: 0, block: first)])
        let (north, south) = (try drawn(first), try drawn(second))
        #expect(north.bytes != south.bytes)
        #expect(try drawn(both, at: 0).bytes == north.bytes)
        #expect(try drawn(both, at: 1.25).bytes == north.bytes)
        #expect(try drawn(both, at: 1.999).bytes == north.bytes)
        #expect(try drawn(both, at: 2).bytes == south.bytes)
        #expect(try drawn(both, at: 300).bytes == south.bytes)
        // Before the first key there is the first key.
        #expect(try drawn(both, at: -1).bytes == north.bytes)
    }

    // "Transparent background on request. A block is laid over footage."
    @Test func aClearBlockLeavesTheFootageWhereNoPartDraws() throws {
        let block = Block(theme: "dark", scale: 1, clear: true) {
            Text("label").padding(.space4)
        }
        // The footage the caller drew into the target first: one colour, blue first.
        let target = try blockTarget(block.pixels.width, block.pixels.height)
        #expect(CVPixelBufferLockBaseAddress(target, []) == kCVReturnSuccess)
        let base = try #require(CVPixelBufferGetBaseAddress(target))
        let row = CVPixelBufferGetBytesPerRow(target)
        let footage: [UInt8] = [30, 20, 10, 255]
        for place in 0..<row * block.pixels.height {
            base.storeBytes(of: footage[place % 4], toByteOffset: place, as: UInt8.self)
        }
        CVPixelBufferUnlockBaseAddress(target, [])
        #expect(block.draw(at: 0, into: target))
        let made = try picture(of: target)
        #expect(made.pixel(1, 1) == [10, 20, 30, 255])
        #expect(made.bytes.contains { $0 > 30 })
        let filled = Block(theme: "dark", scale: 1) { Text("label").padding(.space4) }
        #expect(try drawn(filled).pixel(1, 1) == (try bytes(.bg, in: "dark")))
    }

    // "Its own theme and scale. A light card in a dark app."
    @Test func aBlockWearsTheThemeItNames() throws {
        let made = try drawn(card("light", scale: 1))
        #expect(made.pixel(2, made.height - 2) == (try bytes(.bg, in: "light")))
        let contrast = Block(theme: "light", scale: 1, moreContrast: true) { Text("label") }
        #expect(try drawn(contrast).bytes != (try drawn(Block(theme: "light", scale: 1) { Text("label") }).bytes))
    }

    // SPEC 16: a mistake in app code stops a debug build with a message that names it.
    @Test func aBlockInAThemeThatIsNotThereIsAMistakeAndDrawsNothing() throws {
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        let block = Mistake.$heard.withValue(hear) { Block(theme: "sepia", scale: 2) { Text("label") } }
        #expect(
            heard.all == [
                "No block was made: there is no theme named sepia, or the scale is not above 0 or is over 1,000."
            ])
        #expect(block.size == .zero)
        let target = try blockTarget(8, 8)
        #expect(block.draw(at: 0, into: target))
    }

    // SPEC 16: a release build carries on in the safest way. A scale without end is no scale, nor is
    // one that makes more pixels than a whole number counts.
    @Test(arguments: [Double.infinity, .nan, -1, 0, 1001, 1e300])
    func aBlockAtAScaleThatIsNoNumberAboveNoughtIsAMistakeAndDrawsNothing(scale: Double) {
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        let block = Mistake.$heard.withValue(hear) { Block(theme: "dark", scale: scale) { Text("label") } }
        #expect(heard.all == [Words.blockNotMade("dark")])
        #expect(block.size == .zero && block.pixels == (0, 0))
    }

    // "The caller owns the target. The target is a graphics card texture, or a pixel buffer backed by a surface
    // the graphics card can read." A target of another format is refused and left as it is.
    @Test func aTextureHoldsThePixelsThePixelBufferHolds() throws {
        let block = card(scale: 1)
        let (width, height) = block.pixels
        let device = try #require(MTLCreateSystemDefaultDevice())
        let described = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        let texture = try #require(device.makeTexture(descriptor: described))
        #expect(block.draw(at: 0, into: texture))
        var held = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(
            &held, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let target = try blockTarget(width, height)
        #expect(block.draw(at: 0, into: target))
        let buffer = try picture(of: target)
        // Blue first in the texture, red first in the picture.
        #expect(held[0..<4].elementsEqual([buffer.bytes[2], buffer.bytes[1], buffer.bytes[0], buffer.bytes[3]]))
        let middle = (height / 2 * width + width / 2) * 4
        #expect(held[middle + 2] == buffer.bytes[middle])
        described.pixelFormat = .rgba16Float
        let other = try #require(device.makeTexture(descriptor: described))
        #expect(!block.draw(at: 0, into: other))
        #expect(!block.draw(at: 0, into: try blockTarget(8, 8, format: kCVPixelFormatType_32ARGB)))
    }

    // A texture the processor cannot write is a mistake of the app's: it is refused, and nothing is written.
    @Test func aTextureTheProcessorCannotWriteIsRefusedAsAMistake() throws {
        let block = card(scale: 1)
        let (width, height) = block.pixels
        let device = try #require(MTLCreateSystemDefaultDevice())
        func texture(_ change: (MTLTextureDescriptor) -> Void) throws -> any MTLTexture {
            let described = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            change(described)
            return try #require(device.makeTexture(descriptor: described))
        }
        let refused = [
            try texture { $0.storageMode = .private },
            try texture { ($0.storageMode, $0.usage) = (.memoryless, .renderTarget) },
            try texture { ($0.textureType, $0.arrayLength) = (.type2DArray, 2) },
            try texture {
                ($0.textureType, $0.sampleCount, $0.storageMode, $0.usage) = (
                    .type2DMultisample, 4, .private, .renderTarget
                )
            },
        ]
        for target in refused {
            let heard = Heard()
            let hear: @Sendable (String) -> Void = { heard.add($0) }
            #expect(!Mistake.$heard.withValue(hear) { block.draw(at: 0, into: target) })
            #expect(heard.all == [Words.blockTargetRefused])
        }
    }

    // A texture made from one plane of a surface is drawn into that plane, and no further than the plane goes.
    @Test func aTextureOfAPlaneOfASurfaceIsDrawnIntoThatPlaneAlone() throws {
        let block = card(scale: 1)
        let (width, height) = block.pixels
        let size = width * 4 * height
        func plane(at offset: Int) -> [CFString: Any] {
            [
                kIOSurfacePlaneWidth: width, kIOSurfacePlaneHeight: height, kIOSurfacePlaneBytesPerRow: width * 4,
                kIOSurfacePlaneBytesPerElement: 4, kIOSurfacePlaneSize: size, kIOSurfacePlaneOffset: offset,
            ]
        }
        let described: [CFString: Any] = [
            kIOSurfaceWidth: width, kIOSurfaceHeight: height, kIOSurfaceBytesPerElement: 4,
            kIOSurfaceAllocSize: size * 2, kIOSurfacePlaneInfo: [plane(at: 0), plane(at: size)],
        ]
        let surface = try #require(IOSurfaceCreate(described as CFDictionary))
        #expect(IOSurfaceGetPlaneCount(surface) == 2)
        let device = try #require(MTLCreateSystemDefaultDevice())
        let texture = try #require(
            device.makeTexture(
                descriptor: MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false),
                iosurface: surface, plane: 1))
        IOSurfaceLock(surface, [], nil)
        let base = IOSurfaceGetBaseAddressOfPlane(surface, 0)
        base.initializeMemory(as: UInt8.self, repeating: 7, count: size)
        IOSurfaceUnlock(surface, [], nil)
        #expect(block.draw(at: 0, into: texture))
        IOSurfaceLock(surface, .readOnly, nil)
        defer { IOSurfaceUnlock(surface, .readOnly, nil) }
        let zero = base.assumingMemoryBound(to: UInt8.self)
        #expect((0..<size).allSatisfy { zero[$0] == 7 })
        let one = IOSurfaceGetBaseAddressOfPlane(surface, 1).assumingMemoryBound(to: UInt8.self)
        let buffer = try drawn(block)
        #expect((0..<size).allSatisfy { one[$0] == buffer.bytes[$0 - $0 % 4 + [2, 1, 0, 3][$0 % 4]] })
    }

    /// A part of the app's own that fills its box with the accent and has a mover of ink at `at`.
    struct Card: CustomPart {
        let at: Value<Double>
        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .accent) }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(.picture, name: "card") }
        var movers: [Mover] {
            [
                Mover(
                    at, box: { at, size, _ in CGRect(x: at, y: 0, width: 10, height: size.height) },
                    draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .ink) })
            ]
        }
    }

    /// A picture of 8 by 8 pixels of one red, as an app holds it.
    static func red() throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return try #require(context.makeImage())
    }

    // SPEC 12: "Blocks cover … list, table, … picture, and custom parts"; "give a block its pictures as
    // pixels". Each is drawn in a block as in a window: a part of the app's own with its mover over it.
    @Test func aBlockShowsAListATableAPictureAndAPartOfTheAppsOwn() throws {
        let card = try drawn(Block(theme: "dark", scale: 1) { Card(at: Value(50)) })
        #expect(card.width == 100 && card.height == 40)
        #expect(card.pixel(20, 20) == (try bytes(.accent, in: "dark")))
        #expect(card.pixel(55, 20) == (try bytes(.ink, in: "dark")))

        let image = try Self.red()
        let picture = try drawn(
            Block(theme: "dark", scale: 1) { Mullion.Picture(image, fit: .trueSize) as any Part })
        #expect(picture.pixel(4, 4) == [255, 0, 0, 255])

        // A list and a table are as tall as their rows: a block gives them no other length.
        let names = ListValue(["alpha", "beta", "gamma"])
        let list = Block(theme: "dark", scale: 1) {
            List(names, selected: Value<Int?>(nil), named: "Names") { Text($0) }
        }
        let table = Block(theme: "dark", scale: 1) {
            Table(names, columns: [TableColumn("Name") { Text($0) }], selected: Value<Int?>(nil), named: "Names")
        }
        let row = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
            .theme[.sizeRow]
        #expect(list.size.height == 3 * row && table.size.height > list.size.height)
        let bg = try bytes(.bg, in: "dark")
        for (block, rows) in [(list, 3), (table, 4)] {
            let made = try drawn(block)
            let band = made.height / rows
            for place in 0..<rows {
                let drawnOn = (place * band..<(place + 1) * band).contains { y in
                    (0..<made.width).contains { made.pixel($0, y) != bg }
                }
                #expect(drawnOn, "row \(place) of \(rows) shows nothing")
            }
        }
    }

    // SPEC 12: "A list, a tree or a table that is given no height in a block is as tall as its rows", also in a
    // window of a set height: the part after it stands where it stands in a window that is as tall as its
    // content, one gap under the last row.
    @Test func aListOrATableInAWindowOfASetHeightIsAsTallAsItsRows() throws {
        let names = ListValue(["alpha", "beta", "gamma"])
        func lastInk(_ height: Double?, table: Bool) throws -> Int {
            let made = try drawn(
                Block(theme: "dark", scale: 1) {
                    Window("w", width: 200, height: height) {
                        if table {
                            Table(
                                names, columns: [TableColumn("Name") { Text($0) }], selected: Value<Int?>(nil),
                                named: "Names")
                        } else {
                            List(names, selected: Value<Int?>(nil), named: "Names") { Text($0) }
                        }
                        Text("after")
                    }
                })
            let bg = try bytes(.bg, in: "dark")
            return (0..<made.height).last { y in (0..<made.width).contains { made.pixel($0, y) != bg } } ?? -1
        }
        for table in [false, true] {
            let free = try lastInk(nil, table: table)
            #expect(free > 0)
            #expect(try lastInk(400, table: table) == free, "table: \(table)")
        }
    }

    // A block frame equals its reference picture at 1920 × 1080 in each theme. The parts SPEC 12 names: "window,
    // title bar, panel, heading, text, rule, list, table, tick box, progress, meter, key chip, picture, and custom
    // parts".
    @Test(arguments: ["dark", "light", "dark-contrast", "light-contrast"])
    func aBlockFrameMatchesItsReference(theme: String) throws {
        let name = String(theme.prefix { $0 != "-" })
        let (image, names) = (try Self.red(), ListValue(["alpha", "beta", "gamma"]))
        let block = Block(theme: name, scale: 2, moreContrast: theme.hasSuffix("contrast")) {
            Window("inspect", width: 960, height: 540) {
                Panel("map key") {
                    Heading("the bridge")
                    Text("the gate is north of the bridge")
                    Rule()
                    TickBox("show the path", on: Value(true))
                    Progress(done: Value<Double?>(0.42))
                    Meter("level", level: Value(0.6))
                    KeyChip(.command("k"))
                    Mullion.Picture(image, fit: .trueSize)
                    Card(at: Value(50))
                    List(names, selected: Value<Int?>(nil), named: "Names") { Text($0) }
                    Table(
                        names, columns: [TableColumn("Name") { Text($0) }], selected: Value<Int?>(nil), named: "Names")
                }
            }
        }
        #expect(block.pixels == (1920, 1080))
        try Pictures.hold(try drawn(block), against: "block-\(theme).png")
    }
}

/// The mistakes a test heard, from whatever thread said them.
/// A pixel buffer handed to the one thread that draws into it; the test thread does not touch it meanwhile.
struct Handed<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

final class Heard: @unchecked Sendable {
    private let lock = NSLock()
    private var said: [String] = []
    func add(_ text: String) { lock.withLock { said.append(text) } }
    var all: [String] { lock.withLock { said } }
}

extension Budgets {
    // SPEC 15: "One block of 1920 by 1080 pixels (960 by 540 points at scale 2) drawn once: a window with a
    // title bar, a heading and ten lines of text (section 12): 4 ms of processor time on the thread that draws
    // it."
    @Test(.enabled(if: Budget.on)) @MainActor func oneBlockDrawnOnce() throws {
        let block = Block(theme: "dark", scale: 2) {
            Window("inspect", width: 960, height: 540) {
                Heading("map key")
                for line in 1...10 { Text("line \(line): the gate is north of the bridge") }
            }
        }
        #expect(block.pixels == (1920, 1080))
        let target = Handed(try blockTarget(1920, 1080))
        try Budget.hold(
            "one block of 1920 by 1080 pixels drawn once: processor time on the thread that draws it", limit: 4,
            unit: "ms",
            conditions: "\(Budget.build); a window with a title bar, a heading and ten lines of text, 960 by 540 "
                + "points at scale 2, drawn into a pixel buffer backed by a surface, on a thread that is not the "
                + "main one; \(Budget.fewestRuns * 2) runs"
        ) {
            let runs = Budget.fewestRuns * 2
            let taken = Heard()
            let thread = Thread {
                for _ in 0..<runs {
                    let start = Measure.threadNanoseconds()
                    // Refused, it leaves too few runs for a budget to hold.
                    guard block.draw(at: 0, into: target.value) else { return }
                    taken.add(String(Double(Measure.threadNanoseconds() - start) / 1e6))
                }
            }
            thread.start()
            while !thread.isFinished { Thread.sleep(forTimeInterval: 0.005) }
            return taken.all.compactMap(Double.init)
        }
    }

    // SPEC 12: "Mullion draws into it and keeps no frame … No memory grows with the length of a video." A
    // thousand frames drawn after a hundred leave the memory the library holds where the hundred left it.
    @Test(.enabled(if: Budget.on)) @MainActor func memoryAfterAThousandFramesOfABlock() throws {
        let block = Block(theme: "dark", scale: 2) {
            Window("inspect", width: 960, height: 540) {
                Heading("map key")
                for line in 1...10 { Text("line \(line): the gate is north of the bridge") }
            }
        }
        let target = Handed(try blockTarget(1920, 1080))
        try Budget.hold(
            "memory the library holds after 1,000 frames of one block drawn, above what it held after 100",
            limit: 16, unit: "KB",
            conditions: "\(Budget.build); the block of the line above, drawn into one pixel buffer on a thread that "
                + "is not the main one; the bytes held from the allocator; \(Budget.fewestRuns) runs"
        ) {
            let grown = Heard()
            let thread = Thread {
                for _ in 0..<Budget.fewestRuns {
                    // Refused, it leaves too few runs for a budget to hold.
                    for _ in 0..<100 { guard block.draw(at: 0, into: target.value) else { return } }
                    let before = Measure.heapInUse()
                    for _ in 0..<1000 { guard block.draw(at: 0, into: target.value) else { return } }
                    grown.add(String(Double(Measure.heapInUse() - before) / 1024))
                }
            }
            thread.start()
            while !thread.isFinished { Thread.sleep(forTimeInterval: 0.005) }
            return grown.all.compactMap(Double.init)
        }
    }

    // SPEC 12, "As built": a block "is made on the main thread: there the parts are laid out and what they draw is
    // written down once". An export that changes a block every frame makes one each frame there, so making it is held
    // to the line of the main thread: 4 ms median, 8.3 ms the slowest, per frame.
    @Test(.enabled(if: Budget.on)) @MainActor func oneBlockMadeOnTheMainThread() throws {
        let runs = Budget.fewestRuns * 2
        try Budget.hold(
            "one block of 1920 by 1080 pixels made: processor time on the main thread", limit: 4, unit: "ms",
            worst: 8.3,
            conditions: "\(Budget.build); the window of the line above, a title bar, a heading and ten lines of "
                + "text, 960 by 540 points at scale 2, laid out and written down as its marks; \(runs) runs"
        ) {
            // The first block of a process has lines of its own, below: run by itself, this test would read it here.
            _ = Thousand.block(runs)
            return (0..<runs).map(Thousand.block)
        }
    }

    // The first block of an app is made while its window stands and a person may be typing in it: it too is held to the
    // slowest frame of the main thread. In a program that has shown no window it reads the fonts too, and is part of
    // the start, whose line in SPEC 15 is 200 ms. One process for each reading: a second block in it finds all warm.
    @Test(.enabled(if: Budget.on), arguments: ["window", "bare"]) func theFirstBlock(after start: String) throws {
        let stands = start == "window"
        try Budget.hold(
            "the first block of a process, " + (stands ? "after its window's first frame" : "before any window"),
            limit: stands ? 4 : 200, unit: "ms", worst: stands ? 8.3 : 200,
            conditions: "\(Budget.build); processor time on the main thread, a process of its own for each run"
        ) {
            try (0..<Budget.fewestRuns).map { _ in
                let read = try FreshProcess.show(["block", start])
                return try #require(read["block"])
            }
        }
    }
}
