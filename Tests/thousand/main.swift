import AppKit

#if DEBUG
    @testable import Mullion

    // Shows one page of 1,000 controls on a surface in no window, in a process of its own, and says what it holds:
    // the budget tests start it once for each reading, so that no reading is given pages an earlier one freed.
    //   thousand <kind>                    "mixed", or one of the kinds of Pages.swift; the surface is as large as
    //                                      the page wants to be
    //   thousand none <width> <height>     a surface of that size in points that one box draws full
    //   thousand window                    the window of 400 controls in four panels of Pages.swift, on a surface
    //                                      of its size
    //   thousand rows <kind> <count>       a collection of ManyRows.swift that shows the first <count> of 100,000
    //                                      numbers; the process holds all of them whatever the count
    //   thousand block <window or bare>    the first block of the process, made after a window drew its first frame or
    //                                      before anything was drawn: writes only the milliseconds of processor
    //                                      time it took on the main thread
    // It writes one line: footprint and heap in bytes (heap: what the page added to the bytes held from the
    // allocator), the tiles that hold pixels, and the surface's size.

    let arguments = CommandLine.arguments.dropFirst()
    if arguments == ["block", "bare"] {
        print("block=\(Thousand.block())")
        exit(0)
    }
    guard let kind = arguments.first, let tokens = try? TokenSet.bundled(),
        let look = Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false)
    else {
        FileHandle.standardError.write(Data("thousand <kind>, or: thousand none <width> <height>\n".utf8))
        exit(2)
    }
    let asked = arguments.dropFirst().compactMap { Double($0) }
    let surface = Surface(look: look, size: CGSize(width: 16, height: 16))
    // Every page has the same book, so that a page is measured against "none" with the same things held.
    surface.commands = CommandBook { Thousand.commands }
    let numbers = kind == "rows" ? ManyRows.numbers() : []
    let collection = arguments.dropFirst().first ?? ""
    let before = Measure.heapInUse()
    switch kind {
    case "rows" where asked.count == 1 && arguments.count == 3 && ManyRows.kinds.contains(collection):
        let count = min(max(Int(asked[0]), 0), numbers.count)
        let rows = ListValue(count == numbers.count ? numbers : Array(numbers.prefix(count)))
        surface.adopt(ManyRows.page(collection, rows).build())
    case "none" where asked.count == 2: surface.adopt(Thousand.full(CGSize(width: asked[0], height: asked[1])).build())
    case "window", "block":
        surface.adopt(Chrome.node(for: Thousand.window(said: Value("ready"), warns: Value(""), asks: Value(false))))
    case "mixed": surface.adopt(Thousand.page(following: Value(0)).build())
    case _ where Thousand.kinds.contains(kind): surface.adopt(Thousand.page(of: kind).build())
    default:
        FileHandle.standardError.write(Data("no such page: \(kind)\n".utf8))
        exit(2)
    }
    // A collection fills the room it is given and asks for none, and so does a window.
    let wanted =
        kind == "rows"
        ? ManyRows.size : kind == "window" || kind == "block" ? Thousand.windowSize : surface.request().wanted
    surface.setFrameSize(CGSize(width: wanted.width.rounded(.up), height: wanted.height.rounded(.up)))
    surface.drawNow()
    if kind == "block" {
        print("block=\(Thousand.block())")
        exit(0)
    }
    print(
        "footprint=\(Measure.footprint()) heap=\(Measure.heapInUse() - before) tiles=\(surface.tileCount)",
        "width=\(Int(surface.bounds.width)) height=\(Int(surface.bounds.height)) draws=\(surface.counts.draws)")
    withExtendedLifetime(numbers) {}
#else
    // A release build opens the library to no test: this program measures a debug build only.
    FileHandle.standardError.write(Data("thousand measures a debug build only\n".utf8))
    exit(2)
#endif
