import AppKit
import Testing

@testable import Mullion

// SPEC sections 5, 9, 11, 15 and 23: how a surface draws. In the test's own process, with no window on screen.

@MainActor @Suite struct SurfaceDrawing {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func shot(_ surface: Surface) throws -> Picture {
        let image = try #require(surface.picture())
        return try #require(Picture(image))
    }

    private func bytes(_ color: Color) -> [UInt8] {
        [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    // SPEC 23: a shot is in sRGB at scale 2, and a colour of the theme comes out as exactly its bytes.
    @Test func aShotIsAtScaleTwoAndItsColoursAreExact() throws {
        let surface = Surface(look: look, size: CGSize(width: 40, height: 20))
        surface.show(
            box(40, 20) { painter, size in
                painter.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height), .accent)
            })
        let picture = try shot(surface)
        #expect(picture.width == 80)
        #expect(picture.height == 40)
        #expect(picture.pixel(10, 10) == [0xc6, 0xff, 0x00, 0xff])
        #expect(picture.pixel(70, 10) == [0x0e, 0x0e, 0x0e, 0xff])
    }

    // SPEC 5: a one-point line sits on whole pixels at any place, so it never blurs.
    @Test(arguments: [10.0, 10.3, 10.5, 10.74]) func aThinLineSitsOnWholePixels(y: Double) throws {
        let surface = Surface(look: look, size: CGSize(width: 20, height: 20))
        surface.show(
            box(20, 20) { painter, size in painter.rule(across: CGRect(x: 0, y: y, width: size.width, height: 0)) })
        let picture = try shot(surface)
        let (line, window) = (bytes(look.theme[.line]), bytes(look.theme[.bg]))
        let rows = (0..<picture.height).map { picture.pixel(5, $0) }
        #expect(rows.filter { $0 == line }.count == Int(look.theme[.lineThin] * Painter.pictureScale))
        #expect(rows.allSatisfy { $0 == line || $0 == window }, "a row is neither the line nor the window: blurred")
    }

    // A switch redraws every window within one frame. Here: every layer once, in one frame, and every part once for
    // each layer it lies on.
    @Test func aThemeSwitchDrawsEveryLayerOnceInOneFrame() async throws {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        var drawn = 0
        surface.show(
            Column(gap: .space0) {
                for _ in 0..<5 {
                    box(600, 60) { painter, size in
                        drawn += 1
                        painter.fill(CGRect(origin: .zero, size: size), .card)
                    }
                }
            })
        surface.drawNow()
        await Task.yield()
        #expect(surface.tileCount == 9, "a surface of 600 by 300 points is cut into nine layers")
        let before = surface.counts
        drawn = 0
        look.choose(.pinned("light"))
        #expect(!surface.isDrawn)
        surface.drawNow()
        #expect(surface.isDrawn)
        #expect(surface.counts.draws - before.draws == 9)
        #expect(surface.counts.frames - before.frames == 1)
        // Each row of 60 points lies on three layers across; the third and the fifth row cross a layer's edge.
        #expect(drawn == 5 * 3 + 2 * 3)
        let light = try #require(look.tokens.theme("light"))
        #expect(try shot(surface).pixel(10, 10) == bytes(light[.card]))
    }

    // SPEC 9: a switch "redraws every window once ... no part rebuilt", and within one frame: the window's own parts
    // wear the new theme in the turn of the switch, not a turn later, and every tile and layer is the one it was.
    @Test func aThemeSwitchChangesTheWindowsPartsInTheSameTurnAndRebuildsNothing() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 40))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 40), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        surface.fill(window)
        surface.show(
            Column(gap: .space0) {
                for _ in 0..<2 {
                    box(100, 20) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .card) }
                }
            })
        surface.drawNow()
        let root = try #require(surface.root)
        let (parts, layers) = (root.children, surface.layers)
        #expect(parts.count == 2 && !layers.isEmpty)
        let (dark, light) = (try #require(look.tokens.theme("dark")), try #require(look.tokens.theme("light")))
        #expect(window.appearance?.name == .darkAqua)
        #expect(window.backgroundColor.cgColor == dark[.bg].cgColor)
        #expect(layers.allSatisfy { !$0.needsDisplay() })

        look.choose(.pinned("light"))
        // Nothing was awaited since the switch: this is still its turn.
        #expect(window.appearance?.name == .aqua)
        #expect(window.backgroundColor.cgColor == light[.bg].cgColor)
        // The ground is on the view's own layer, under the grid and under a hosted view.
        #expect(surface.layer?.backgroundColor == light[.bg].cgColor)
        #expect(layers.allSatisfy { $0.needsDisplay() })
        #expect(!surface.isDrawn)
        #expect(surface.root === root && zip(root.children, parts).allSatisfy { $0 === $1 }, "a part was built again")
        surface.drawNow()
        #expect(Set(surface.layers.map(ObjectIdentifier.init)) == Set(layers.map(ObjectIdentifier.init)))
    }

    // SPEC 9: a token's colour is an sRGB colour. Where the surface holds a wider range of colours, as the
    // screen of a MacBook does, it is still shown as that sRGB colour, not as the screen's own colour of the
    // same three numbers, which is stronger.
    @Test func aColourIsSRGBAlsoWhereTheSurfaceHoldsMoreColours() throws {
        let wide = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(
            CGContext(
                data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: wide,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let painter = Painter(context, theme: look.theme, scale: 1, fonts: look.fonts)
        painter.fill(CGRect(x: 0, y: 0, width: 2, height: 2), .accent)
        let accent = look.theme[.accent]
        let converted = try #require(
            accent.cgColor.converted(to: wide, intent: .defaultIntent, options: nil)?.components)
        let expected = converted.prefix(3).map { Int(($0 * 255).rounded()) }
        let pixel = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let drawn = (0..<3).map { Int(pixel[$0]) }
        #expect(zip(drawn, expected).allSatisfy { abs($0 - $1) <= 1 }, "drawn \(drawn), wanted \(expected)")
        #expect(drawn != bytes(accent).prefix(3).map(Int.init), "the screen's own colour of the same numbers")
    }

    // SPEC 15: idle costs nothing, and only what changed is drawn.
    @Test func onlyThePartThatChangedIsDrawnAgain() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 40))
        var drawn = [0, 0]
        surface.show(
            Column(gap: .space0) {
                for index in 0..<2 { box(100, 20) { _, _ in drawn[index] += 1 } }
            })
        surface.drawNow()
        #expect(drawn == [1, 1])
        surface.drawNow()
        #expect(drawn == [1, 1])
        // Both parts lie on one layer: the layer draws only the area that changed.
        #expect(surface.tileCount == 1)
        try #require(surface.root).children[1].changed()
        surface.drawNow()
        #expect(drawn == [1, 2])
    }

    // SPEC 10 and 19: the bundled face is made from the package's resources and is the one text is drawn in, also on a Mac
    // that has another copy of the font installed: a face the system finds by name has a file, ours has none.
    @Test func textIsDrawnInTheBundledFace() throws {
        #expect(FontBook.bundled.count == 4)
        let font = look.fonts.line("m", family: look.theme[.fontMono], size: look.theme[.textBody], bold: false).font
        #expect((CTFontCopyPostScriptName(font) as String) == "JetBrainsMono-Medium")
        let bold = look.fonts.line("m", family: look.theme[.fontMono], size: look.theme[.textBody], bold: true).font
        #expect((CTFontCopyPostScriptName(bold) as String) == "JetBrainsMono-Bold")
        // A theme may write the name in small letters. No file is bold and slanted: the slanted one is taken.
        for (bold, italic) in [(false, false), (true, false), (false, true), (true, true)] {
            let face = look.fonts.face(family: "jetbrains mono", size: 11, bold: bold, italic: italic, evenDigits: true)
            #expect(CTFontCopyAttribute(face, kCTFontURLAttribute) == nil)
            let name = italic ? "Italic" : bold ? "Bold" : "Medium"
            #expect((CTFontCopyPostScriptName(face) as String) == "JetBrainsMono-\(name)")
            // Whichever file the folder gives first: medium is neither bold nor slanted, as regular.
            for faces in [FontBook.bundled, FontBook.bundled.reversed()] {
                for (medium, plain) in [(false, "Regular"), (true, "Medium")] {
                    let one = FontBook.nearest(
                        in: faces, "JetBrains Mono", bold: bold, italic: italic, medium: medium)
                    let found = one.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) } as? String
                    #expect(found == "JetBrainsMono-\(name == "Medium" ? plain : name)")
                }
            }
        }

        let surface = Surface(look: look, size: CGSize(width: 100, height: 20))
        surface.show(box(100, 20) { painter, _ in painter.text("mmmm", at: .zero) })
        let picture = try shot(surface)
        let ink = bytes(look.theme[.ink])
        let inked = (0..<picture.width * picture.height).filter {
            picture.pixel($0 % picture.width, $0 / picture.width) == ink
        }
        #expect(!inked.isEmpty, "no pixel of the text is in the ink colour")
        // Text stands the right way up: its inked pixels are in the line box at the top, not mirrored below.
        #expect(inked.allSatisfy { $0 / picture.width < Int(surface.look.theme[.textBody] * 2 * Painter.pictureScale) })
    }

    // SPEC 10: "a theme with the scheme `dark` sets plain JetBrains Mono in its medium weight, and one with the scheme
    // `light` in its regular one. Every letter is as wide in both." A paragraph, and a family of the app's own, have the
    // weight they have. Nothing moves with a change of theme.
    @Test(arguments: [
        ("dark", "Medium"), ("dark-contrast", "Medium"), ("light", "Regular"), ("light-contrast", "Regular"),
    ])
    func plainTextHasTheWeightOfItsTheme(theme: String, weight: String) throws {
        let other = theme.hasPrefix("dark") ? "light" : "dark"
        #expect(look.choose(.pinned(other)))
        func name(_ font: CTFont) -> String { CTFontCopyPostScriptName(font) as String }
        func plain(_ family: String, bold: Bool = false) -> (line: CTLine, font: CTFont) {
            look.fonts.line("00:12 The gate", family: family, size: 11, bold: bold)
        }
        let before = CTLineGetTypographicBounds(plain("JetBrains Mono").line, nil, nil, nil)
        #expect(look.choose(.pinned(theme)))
        #expect(name(plain("JetBrains Mono").font) == "JetBrainsMono-\(weight)")
        #expect(CTLineGetTypographicBounds(plain("JetBrains Mono").line, nil, nil, nil) == before)
        #expect(name(plain("JetBrains Mono", bold: true).font) == "JetBrainsMono-Bold")
        #expect(name(plain("Georgia").font) == "Georgia" && name(plain("Menlo").font) == "Menlo-Regular")
        #expect(name(look.theme.font()) == "JetBrainsMono-\(weight)")
        #expect(name(look.theme.font(.textProse, face: .prose)) == "Georgia")
    }

    // SPEC 15: text is laid out once and kept; a shelf has a limit and gives up its oldest.
    @Test func laidOutTextIsKeptUpToALimit() throws {
        let book = FontBook()
        let first = book.line("one", family: "JetBrains Mono", size: 11, bold: false).line
        #expect(book.line("one", family: "JetBrains Mono", size: 11, bold: false).line === first)
        #expect(book.line("one", family: "JetBrains Mono", size: 12, bold: false).line !== first)
        for index in 0..<FontBook.mostLines {
            _ = book.line("filler \(index)", family: "JetBrains Mono", size: 11, bold: false)
        }
        #expect(
            book.line("one", family: "JetBrains Mono", size: 11, bold: false).line !== first,
            "the oldest line was not given up")
        let long = String(repeating: "a", count: FontBook.longestKeptText + 1)
        let unkept = book.line(long, family: "JetBrains Mono", size: 11, bold: false).line
        #expect(book.line(long, family: "JetBrains Mono", size: 11, bold: false).line !== unkept)
        #expect(book.keptLines == FontBook.mostLines)
    }

    // SPEC 10: "JetBrains Mono ships inside the library as a font file in `fonts/`, with its OFL licence file
    // beside it."
    @Test func theFacesLicenceShipsBesideThem() throws {
        let folder = try #require(Words.table.url(forResource: "fonts", withExtension: nil))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.contains("OFL.txt") && names.filter { $0.hasSuffix(".ttf") }.count == 4)
        let licence = try String(contentsOf: folder.appendingPathComponent("OFL.txt"), encoding: .utf8)
        #expect(licence.contains("SIL OPEN FONT LICENSE") && licence.contains("JetBrains"))
    }

    // SPEC 15: "Every cache has a limit and gives memory back when the system reports pressure."
    @Test func laidOutTextIsGivenBackWhenMemoryIsShort() throws {
        let kept = look.fonts.line("kept", family: "JetBrains Mono", size: 11, bold: false).line
        #expect(look.fonts.keptLines == 1)
        look.fonts.giveBack()
        #expect(look.fonts.keptLines == 0)
        // What was given back is laid out again when next drawn, in the same face.
        let again = look.fonts.line("kept", family: "JetBrains Mono", size: 11, bold: false)
        #expect(again.line !== kept)
        #expect((CTFontCopyFamilyName(again.font) as String) == "JetBrains Mono")
        // The system's notice of pressure calls one thing, which empties every cache of the look.
        _ = look.fonts.line("kept", family: "JetBrains Mono", size: 11, bold: false)
        look.pictures.note(natural: CGSize(width: 4, height: 4), of: "/a/picture")
        #expect(look.fonts.keptLines == 1 && look.pictures.pathCount == 1)
        look.giveBack()
        #expect(look.fonts.keptLines == 0 && look.pictures.pathCount == 0)
        // The watcher of the system holds the source of that notice.
        let system = SystemLook(telling: look)
        #expect(system.pressure.mask == [.warning, .critical])
        #expect(!system.pressure.isCancelled)
    }

    // SPEC 5, Stack: "Parts on top of each other", the last in front.
    @Test func aPartWrittenLaterIsDrawnOverAnEarlierOne() throws {
        let surface = Surface(look: look, size: CGSize(width: 40, height: 40))
        surface.show(
            Stack {
                box(40, 40) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .card) }
                box(20, 20) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) }
            })
        let picture = try shot(surface)
        #expect(picture.pixel(10, 10) == bytes(look.theme[.accent]))
        #expect(picture.pixel(60, 60) == bytes(look.theme[.card]))
    }

    // SPEC 15, "No leaks": a part that leaves the tree is freed, with its watchers and the layer under it.
    @Test func aPartTakenOutIsFreedWithItsWatchingAndItsLayer() throws {
        let surface = Surface(look: look, size: CGSize(width: 40, height: 40))
        let shown = Value(1)
        weak var gone: Node?
        weak var layer: CALayer?
        do {
            surface.show(
                box(20, 20) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) }
                    .items { _, size in [Item(.text, name: "a", box: CGRect(origin: .zero, size: size))] }
                    .follows(shown))
            surface.drawNow()
            #expect(surface.accessibilityChildren()?.count == 1)
            (gone, layer) = (surface.root, surface.layers.first)
            #expect(layer?.superlayer != nil && shown.watcherCount == 1)
        }
        #expect(gone != nil)
        surface.adopt(nil)
        surface.drawNow()
        // The system lets go of a layer when the change that took it out of the tree is handed over.
        CATransaction.flush()
        #expect(gone == nil, "a part that left the surface is still held")
        #expect(shown.watcherCount == 0, "it still watches the value it showed")
        #expect(layer == nil, "its layer is still held")
        #expect(surface.accessibilityChildren()?.isEmpty == true)
    }

    /// What the window's layers hold now, as a picture: the pixels that are on the screen.
    private func held(by surface: Surface) throws -> Picture {
        let scale = Painter.pictureScale
        let (wide, tall) = (Int(surface.bounds.width * scale), Int(surface.bounds.height * scale))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let layer = try #require(surface.layer)
        // The view's own layer counts from its top, as the tiles do; the bitmap counts from its bottom.
        context.translateBy(x: 0, y: Double(tall))
        context.scaleBy(x: scale, y: -scale)
        layer.render(in: context)
        let image = try #require(context.makeImage())
        return try #require(Picture(image))
    }

    private func inWindow(_ surface: Surface) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: surface.bounds.size), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        return window
    }

    // The window asks what its content needs at the smallest width it may have, and then at its own: the second is what
    // the layout found, so the tree is not measured for it.
    @Test func whatTheLayoutFoundForItsOwnWidthIsNotMeasuredAgain() {
        final class Wrapping: Node {
            var (asked, area) = (0, 40_000.0)
            override func ask(_ pass: LayoutPass) -> Request {
                asked += 1
                pass.turnsOnRoom = true
                let size = CGSize(width: 100, height: area / pass.room)
                return Request(least: size, wanted: size)
            }
        }
        let (surface, root) = (Surface(look: look, size: CGSize(width: 200, height: 300)), Wrapping())
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        #expect(root.asked == 1 && surface.request(room: 200).least.height == 200 && root.asked == 1)
        #expect(surface.request(room: 100).least.height == 400 && root.asked == 2)
        #expect(surface.request(room: 200).least.height == 200 && root.asked == 2)
        // What it kept for the other width is not what is shown.
        surface.layoutSubtreeIfNeeded()
        #expect(root.asked == 3)
        // The content is another: nothing that was found holds.
        root.area = 20_000
        surface.layoutIsStale()
        #expect(surface.request(room: 200).least.height == 100 && root.asked == 4)
        #expect(surface.request(room: 100).least.height == 200 && surface.request(room: 200).least.height == 100)
        #expect(root.asked == 6)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.request(room: 200).least.height == 100 && root.asked == 7)
    }

    // SPEC 15: "One redraw per frame at most, and only of the areas that changed." The ground an area left
    // is such an area. A scrolled area that is pulled back, as its content got shorter, in the same layout
    // that moved it: the place it left shows the ground, not the pixels of before.
    @Test func anAreaThatMovedAndScrolledInOneLayoutLeavesNoOldPixels() throws {
        final class Tall: Node {
            var tall = 400.0
            override var paints: Bool { true }
            override func ask(_ pass: LayoutPass) -> Request {
                Request(least: CGSize(width: 100, height: tall), wanted: CGSize(width: 100, height: tall))
            }
            override func draw(_ painter: Painter) { painter.fill(CGRect(origin: .zero, size: frame.size), .accent) }
        }
        final class Shifting: Node {
            var top = 0.0
            override func ask(_ pass: LayoutPass) -> Request {
                _ = children.first?.measure(pass)
                return Request()
            }
            // As tall as one strip: an area shorter than one is drawn by the window.
            override func arrange(_ pass: LayoutPass) {
                children.first?.place(in: CGRect(x: 0, y: top, width: 100, height: Strips.long), pass)
            }
        }
        let surface = Surface(look: look, size: CGSize(width: 100, height: 300))
        let window = inWindow(surface)
        let (root, scroll, content) = (Shifting(), ScrollNode(.down), Tall())
        scroll.hold([content])
        root.hold([scroll])
        surface.adopt(root)
        surface.drawNow()
        #expect(scroll.move(to: 300))
        surface.drawNow()
        let (first, same) = (try held(by: surface), try shot(surface))
        #expect(first.matches(same))
        // In one layout: the content is shorter, which pulls the offset back, and the area stands lower, on
        // the same layer as before.
        (content.tall, root.top) = (300, 20)
        surface.layoutIsStale()
        surface.drawNow()
        // The two strips that show of the content, from 172 to 300: the window's grid has no layer under what
        // the strips draw.
        #expect(scroll.offset == 172 && scroll.frame.minY == 20 && surface.tileCount == 0 && scroll.stripCount == 2)
        let (layers, replay) = (try held(by: surface), try shot(surface))
        #expect(layers.pixel(20, 20) == bytes(look.theme[.bg]), "the place the area left holds its old pixels")
        #expect(
            layers.matches(replay),
            "\(layers.pixelsOff(from: replay) ?? -1) pixels differ between the layers and the shot")
        withExtendedLifetime(window) {}
    }

    // The window's real layers must show what a shot shows: a shot replays the drawing, it does not read the layers.
    @Test func theLayersShowWhatAShotShows() throws {
        let surface = Surface(look: look, size: CGSize(width: 120, height: 60))
        let window = inWindow(surface)
        var word = "top"
        surface.show(
            Column(gap: .space0) {
                box(120, 20) { painter, size in
                    painter.fill(CGRect(origin: .zero, size: size), .card)
                    painter.text(word, at: CGPoint(x: 4, y: 2))
                }
                Spacer()
                Row(gap: .space0) {
                    Spacer()
                    box(40, 20) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) }
                }
            })
        surface.drawNow()
        #expect(surface.layers.allSatisfy { $0.contentsAreFlipped() }, "a layer's drawing does not count from its top")
        // One part changes: the layer draws that area again, and still shows what a shot shows.
        word = "new"
        try #require(surface.root).children[0].changed()
        surface.drawNow()

        let layers = try held(by: surface)
        let replay = try shot(surface)
        #expect(
            layers.matches(replay),
            "\(layers.pixelsOff(from: replay) ?? -1) pixels differ between the layers and the shot")
        #expect(layers.pixel(200, 100) == [0xc6, 0xff, 0x00, 0xff])
        withExtendedLifetime(window) {}
    }

    // SPEC 13: what a screen reader is given, and where.
    @Test func itemsReachTheScreenReaderWithRoleNameValueAndPlace() throws {
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        surface.name = "page"
        let window = NSWindow(
            contentRect: CGRect(x: 300, y: 300, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        var pressed = 0
        var items = [
            Item(.heading(level: 1), name: "tokens", box: CGRect(x: 0, y: 0, width: 50, height: 20)),
            Item(.text, name: "color.bg", value: "#0e0e0e", box: CGRect(x: 50, y: 0, width: 50, height: 20)),
            Item(.option(on: true, of: "theme"), name: "dark", box: CGRect(x: 0, y: 20, width: 50, height: 20)) {
                pressed += 1
            },
            Item(.option(on: false, of: "theme"), name: "light", box: CGRect(x: 50, y: 20, width: 50, height: 20)),
            Item(.toggle(on: true), name: "more contrast", box: CGRect(x: 0, y: 0, width: 10, height: 10)),
        ]
        // A part of 100 by 40 points, 10 from the leading edge and 20 from the top.
        surface.show(
            Column(gap: .space0) {
                Spacer().height(.fixed(20))
                Row(gap: .space0) {
                    Spacer().width(.fixed(10))
                    box(100, 40) { _, _ in }.items { _, _ in items }
                }
            })
        surface.drawNow()
        #expect(surface.accessibilityRole() == .group)
        #expect(surface.accessibilityLabel() == "page")
        let children = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(
            children.map { $0.accessibilityRole()?.rawValue } == [
                "AXHeading", "AXStaticText", "AXRadioGroup", "AXCheckBox",
            ])
        #expect(children[1].accessibilityLabel() == "color.bg")
        #expect(children[1].accessibilityValue() as? String == "#0e0e0e")
        #expect(!children[1].accessibilityPerformPress())
        // CONTROLS, Choice: spoken as a group, and the taken option as selected.
        #expect(children[2].accessibilityLabel() == "theme")
        let options = try #require(children[2].accessibilityChildren() as? [NSAccessibilityElement])
        #expect(options.map { $0.accessibilityRole() } == [.radioButton, .radioButton])
        #expect(options.map { $0.accessibilityValue() as? Int } == [1, 0])
        #expect(options.map { $0.isAccessibilitySelected() } == [true, false])
        #expect(options[0].accessibilityParent() as? NSAccessibilityElement === children[2])
        #expect(options[0].accessibilityPerformPress())
        #expect(pressed == 1)
        // CONTROLS, Switch: spoken as a switch.
        #expect(children[3].accessibilitySubrole() == .switch)
        #expect(children[3].accessibilityValue() as? Int == 1)
        let content = window.convertToScreen(surface.convert(surface.bounds, to: nil))
        // The group's box holds its options.
        #expect(
            children[2].accessibilityFrame()
                == CGRect(x: content.minX + 10, y: content.maxY - 60, width: 100, height: 20))
        // On screen: 10 from the leading edge of the content, and 40 to 60 below its top.
        #expect(
            options[0].accessibilityFrame()
                == CGRect(x: content.minX + 10, y: content.maxY - 60, width: 50, height: 20))
        // New items replace the old ones.
        items = []
        try #require(surface.root).children[1].children[1].changed()
        #expect(surface.accessibilityChildren()?.isEmpty == true)
    }

    // SPEC 13: a screen reader follows the keyboard and keeps its place. A part is the same element from one
    // reading to the next, also after it changed, and the element of the part with the focus is the one told.
    @Test func aPartStaysTheSameElementAndTheFocusedOneIsTold() throws {
        let zoom = Value(0.2)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.adopt(
            Column {
                Slider("Zoom", number: zoom, range: 0...1, step: 0.1)
                Button("Other") {}
            }.build())
        surface.layoutSubtreeIfNeeded()
        let first = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(first.map { $0.accessibilityLabel() } == ["Zoom", "Other"])
        #expect(surface.spokenFocus === surface)
        surface.keyPressed(.tab)
        surface.keyPressed(.right)
        let second = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(second.count == 2 && second[0] === first[0] && second[1] === first[1])
        #expect(second[0].isAccessibilityFocused() && surface.spokenFocus === second[0])
        #expect(second[0].accessibilityValue() as? Double == zoom.value)
        surface.keyPressed(.tab)
        #expect(surface.spokenFocus === first[1] && !first[0].isAccessibilityFocused())
    }

    // The focus is always visible, and its order follows the reading order. A part that had the keyboard and left the
    // tree: tab goes on from where it stood, not from the top.
    @Test func tabGoesOnFromWhereAPartThatLeftStood() throws {
        let shown = Value(true)
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 300))
        func build() -> Node {
            Column {
                Button("first") {}
                Button("second") {}
                if shown.value { Button("goes") {} } else { Button("came") {} }
                Button("last") {}
            }
            .build()
        }
        surface.adopt(build())
        surface.layoutSubtreeIfNeeded()
        for _ in 0..<3 { surface.keyPressed(.tab) }
        #expect(surface.focused?.items.first?.name == "goes")
        shown.value = false
        surface.focused?.releaseFocus()
        surface.adopt(build())
        surface.layoutSubtreeIfNeeded()
        #expect(surface.focused == nil)
        surface.keyPressed(.tab)
        #expect(surface.focused?.items.first?.name == "came")
    }

    // Everything works from the keyboard, and the order of the focus follows the reading order. The button of an
    // empty state fills the list and goes with the empty state: tab then goes to the list that stands in its place,
    // not back to the top of the window.
    @Test func tabGoesOnFromTheButtonOfAnEmptyStateThatWasFilled() throws {
        let tasks = ListValue<String>([])
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 400))
        surface.adopt(
            Column {
                Button("first") {}
                List(tasks, selected: Value<Int?>(nil), named: "Tasks") {
                    Text($0, verbatim: true)
                } empty: {
                    EmptyState("No tasks yet", "Tasks you add show here.") {
                        Button("Add a task") { tasks.append("task 1") }
                    }
                }
                Button("last") {}
            }
            .build())
        surface.layoutSubtreeIfNeeded()
        surface.keyPressed(.tab)
        surface.keyPressed(.tab)
        #expect(surface.focused?.items.first?.name == "Add a task")
        surface.keyPressed(.space)
        surface.layoutSubtreeIfNeeded()
        surface.keyPressed(.tab)
        #expect(surface.focused is RowsNode)
        surface.keyPressed(.tab)
        #expect(surface.focused?.items.first?.name == "last")
    }

    // SPEC 5: "Nothing ever overlaps or is cut without a way to reach it." A box with less room than its own padding holds
    // its parts where it stands, as one with little room does: not in the window's corner.
    @Test(arguments: [30.0, 20, 0]) func whatABoxHasNoRoomForStandsWhereTheBoxDoes(room: Double) throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        let button = Button("Go") {}
        surface.show(
            Column {
                box(200, 100) { _, _ in }
                Column { Column { button } }.padding(.space6).width(.fixed(room)).height(.fixed(room))
            })
        let picture = try shot(surface)
        let window = bytes(look.theme[.bg])
        let corner = (0..<200).allSatisfy { y in (0..<400).allSatisfy { picture.pixel($0, y) == window } }
        #expect(corner)
        surface.keyPressed(.tab)
        let (pad, space) = (look.theme[.space6], look.theme[.space4])
        #expect(surface.focused?.frame.origin == CGPoint(x: pad, y: 100 + space + pad))
    }
}
