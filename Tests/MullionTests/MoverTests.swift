import AppKit
import Testing

@testable import Mullion

// SPEC 11: "Things that move sit on their own layer. A playhead crossing a timeline moves one layer. The clips
// under it are not drawn again." "Colours, fonts and sizes are asked from the theme by token name."
@MainActor @Suite struct Movers {
    let look: Look
    let log = StripLog()
    let time = Value(20.0)

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func shown(tall: Double = 100, _ part: (Strip) -> any Part = { $0 }) throws -> (Surface, CustomNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: tall))
        surface.show(Column(gap: .space0) { part(Strip(log: log, level: Value(0), time: time, takes: false)) })
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(surface.root.flatMap(find)))
    }

    private func layer(of surface: Surface) throws -> CALayer {
        let holder = try #require(surface.lifted.sublayers?.last)
        return try #require(holder.sublayers?.first)
    }

    // A switch to a theme of other colours and the same sizes lays nothing out: the mover is drawn again all
    // the same, in the new theme's colours.
    @Test func aThemeOfOtherColoursDrawsTheMoverAgain() throws {
        let (surface, node) = try shown()
        let mover = try layer(of: surface)
        mover.displayIfNeeded()
        let drawn = node.moverDrawCount
        let layouts = surface.counts.layouts
        look.choose(.pinned("light"))
        surface.drawNow()
        mover.displayIfNeeded()
        #expect(surface.counts.layouts == layouts, "the two themes measure alike")
        #expect(node.moverDrawCount == drawn + 1)
    }

    // "Colours, fonts and sizes are asked from the theme by token name": a mover's box too. A theme whose line
    // is wider moves the mover's far edge.
    @Test func aMoverAsksItsWidthOfTheThemeAndAnotherThemeMovesItsEdge() throws {
        let file = Data(#"{ "format": 1, "name": "wide", "parent": "dark", "base": { "line.focus": 3 } }"#.utf8)
        let look = try #require(
            Look(tokens: try TokenSet.bundled().adding(theme: file), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        struct Playhead: CustomPart {
            let time: Value<Double>
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }
            func draw(_ painter: Painter, in size: CGSize) {}
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "playhead") }
            var movers: [Mover] {
                [
                    Mover(
                        time, box: { time, size, theme in CGRect(x: time, y: 0, width: theme[.lineFocus], height: 40) },
                        draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
                ]
            }
        }
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(Column(gap: .space0) { Playhead(time: time) })
        surface.drawNow()
        let mover = try layer(of: surface)
        #expect(mover.frame.maxX - mover.frame.minX == 2)
        look.choose(.pinned("wide"))
        surface.drawNow()
        #expect(mover.frame.maxX - mover.frame.minX == 3)
    }

    // "The clips under it are not drawn again", nor the mover itself, while the area it is in scrolls.
    @Test func aScrollDrawsNoMoverAgain() throws {
        let (surface, node) = try shown { strip in
            Scroll {
                Spacer().height(.fixed(30))
                strip
                Spacer().height(.fixed(400))
            }
        }
        let mover = try layer(of: surface)
        mover.displayIfNeeded()
        let drawn = node.moverDrawCount
        let scroll = try #require(
            sequence(first: node as Node, next: \.parent).lazy.compactMap { $0 as? ScrollNode }.first)
        for step in 1...10 {
            scroll.move(to: Double(step * 2))
            surface.drawNow()
            mover.displayIfNeeded()
        }
        #expect(scroll.offset == 20, "the area scrolled")
        #expect(node.moverDrawCount == drawn)
    }

    // A tooltip elsewhere in the window draws the movers with their part: only where they stand, not the
    // whole part.
    @Test func aTooltipDrawsThePartOnlyWhereItsMoversStand() throws {
        let (surface, node) = try shown(tall: 400) { strip in
            Column(gap: .space0) {
                strip
                Spacer().height(.fixed(200))
                Button("elsewhere") {}
            }
        }
        let button = try #require(node.parent?.children.last)
        log.areas = []
        surface.showTip(Told(name: "elsewhere", key: nil, line: ""), for: button)
        surface.drawNow()
        #expect(!log.areas.isEmpty)
        #expect(log.areas.allSatisfy { CGRect(x: 20, y: 0, width: 2, height: 40).contains($0) }, "\(log.areas)")
        log.areas = []
        surface.endTip()
        surface.drawNow()
        #expect(log.areas.allSatisfy { CGRect(x: 20, y: 0, width: 2, height: 40).contains($0) }, "\(log.areas)")
    }

    /// A number that changes where it stands, and beside it a mark that stands still for the same values.
    struct Readout: CustomPart {
        let number: Value<Double>
        let log: Asks
        final class Asks { var (drawn, marks): ([Double], Int) = ([], 0) }

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "\(number.value)") }
        var movers: [Mover] {
            [
                Mover(number.map { $0 }, redraws: true) { _, _, _ in
                    CGRect(x: 0, y: 0, width: 60, height: 20)
                } draw: { _, _ in
                    log.drawn.append(number.value)
                },
                Mover(number.map { $0 }) { _, _, _ in
                    CGRect(x: 100, y: 0, width: 60, height: 20)
                } draw: { _, _ in
                    log.marks += 1
                },
            ]
        }
    }

    // Finding 198: a number that changes four times a second had eight layers of the window's grid drawn each time.
    @Test func aMoverThatAsksIsDrawnWithItsValueAndNothingElseIs() throws {
        let part = Readout(number: Value(1), log: Readout.Asks())
        let surface = Surface(look: look, size: CGSize(width: 300, height: 300))
        surface.show(
            Column(gap: .space0) {
                part
                Button("elsewhere") {}
            })
        func draw() throws {
            surface.drawNow()
            for layer in try #require(surface.lifted.sublayers?.last?.sublayers) { layer.displayIfNeeded() }
        }
        try draw()
        let column = try #require(surface.root)
        let node = try #require(column.children.first as? CustomNode)
        #expect(part.log.drawn == [1] && part.log.marks == 1)
        let (draws, parts) = (surface.counts.draws, node.drawCount)
        part.number.value = 2
        try draw()
        #expect(part.log.drawn == [1, 2] && part.log.marks == 1)
        #expect(surface.counts.draws == draws && node.drawCount == parts)

        // Under a tooltip it is drawn with its part. What changed meanwhile is on its layer when the tooltip is gone.
        let button = try #require(node.parent?.children.last)
        surface.showTip(Told(name: "elsewhere", key: nil, line: ""), for: button)
        try draw()
        part.number.value = 3
        try draw()
        surface.endTip()
        part.log.drawn = []
        try draw()
        #expect(part.log.drawn.contains(3) && node.moverDrawCount == 4, "\(part.log.drawn) \(node.moverDrawCount)")
    }

    /// A part as wide as a timeline zoomed far in, with a selection over most of it.
    struct Wide: CustomPart {
        let at: Value<Double>
        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 50_000, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "timeline") }
        var movers: [Mover] {
            [
                Mover(
                    at, box: { at, size, _ in CGRect(x: at, y: 0, width: 40_000, height: size.height) },
                    draw: { painter, size in
                        painter.fill(CGRect(origin: .zero, size: size), .card)
                        painter.fill(CGRect(x: 0, y: 0, width: 10, height: size.height), .accent)
                    })
            ]
        }
    }

    // Every layer has a size limit. A mover's layer is no larger than what shows of its part, and what it shows is
    // the part of the mover that is in view.
    @Test func aMoverIsDrawnOnALayerNoLargerThanWhatShowsOfItsPart() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        let at = Value(5.0)
        surface.show(Scroll(.across) { Wide(at: at) })
        surface.drawNow()
        let mover = try layer(of: surface)
        mover.displayIfNeeded()
        #expect(mover.bounds.width <= 300 && mover.bounds.height == 40, "\(mover.bounds)")
        #expect(mover.frame == CGRect(x: 5, y: 0, width: 295, height: 40))
        #expect(try firstPixel(of: mover) == bytes(.accent))
        // Scrolled on, the layer shows another stretch of the mover: it is drawn again, the stretch in view.
        let drawn = try #require(find(in: surface.root)).moverDrawCount
        let scroll = try #require(surface.root as? ScrollNode)
        scroll.move(to: 1000)
        surface.drawNow()
        mover.displayIfNeeded()
        #expect(mover.frame == CGRect(x: 0, y: 0, width: 300, height: 40))
        #expect(try #require(find(in: surface.root)).moverDrawCount == drawn + 1)
        #expect(try firstPixel(of: mover) == bytes(.card))
    }

    // A scroll shows more of a mover that is cut at its far end: its corner stays where it was, and the system would stretch
    // what the layer holds over the larger one. One that shows whole is moved, not drawn.
    @Test func aMoverThatComesFurtherIntoViewIsDrawnAgain() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(Scroll(.across) { Wide(at: Value(280.0)) })
        surface.drawNow()
        let (scroll, node) = (try #require(surface.root as? ScrollNode), try #require(find(in: surface.root)))
        let mover = try layer(of: surface)
        mover.displayIfNeeded()
        for (place, wide, more) in [(0.0, 20.0, 0), (30, 50, 1), (10, 30, 1)] {
            let drawn = node.moverDrawCount
            scroll.move(to: place)
            surface.drawNow()
            mover.displayIfNeeded()
            #expect(mover.frame.width == wide && node.moverDrawCount == drawn + more, "\(place): \(mover.frame)")
            #expect(try #require(surface.stale()).isEmpty, "\(place)")
        }
    }

    private func find(in node: Node?) -> CustomNode? {
        guard let node else { return nil }
        return node as? CustomNode ?? node.children.lazy.compactMap { find(in: $0) }.first
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    /// The pixel at the top left corner of what a layer holds, red first.
    private func firstPixel(of layer: CALayer) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 1)
        context.scaleBy(x: 1, y: -1)
        layer.render(in: context)
        return pixel
    }

    /// A part that writes down the direction its painters read, its own and its mover's.
    struct Reads: CustomPart {
        let read: Value<[Bool]>
        let moverRead: Value<[Bool]>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) { read.value.append(painter.isRightToLeft) }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "reads") }

        var movers: [Mover] {
            [
                Mover(
                    Value(0.0), box: { _, _, _ in CGRect(x: 10, y: 0, width: 2, height: 40) },
                    draw: { painter, _ in moverRead.value.append(painter.isRightToLeft) })
            ]
        }
    }

    // SPEC 5: not turned is "a part the app draws itself, which reads the direction and draws as it likes".
    // The part and its movers read it from their painter.
    @Test func aPartOfTheAppsOwnReadsTheDirectionOfItsWindow() throws {
        for mirrored in [false, true] {
            let (read, moverRead) = (Value<[Bool]>([]), Value<[Bool]>([]))
            let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
            surface.mirrored = mirrored
            surface.show(Column(gap: .space0) { Reads(read: read, moverRead: moverRead) })
            surface.drawNow()
            try layer(of: surface).displayIfNeeded()
            #expect(!read.value.isEmpty && !moverRead.value.isEmpty, "the part and its mover drew")
            #expect((read.value + moverRead.value).allSatisfy { $0 == mirrored })
        }
    }

    /// A part that asks for all the room it is offered, and a mover where `at` puts it.
    struct Greedy: CustomPart {
        let at: Value<Double>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { room }
        func draw(_ painter: Painter, in size: CGSize) {}
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "greedy") }

        var movers: [Mover] {
            [
                Mover(
                    at, box: { at, _, _ in CGRect(x: at, y: 0, width: 2, height: 10) },
                    draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
            ]
        }
    }

    // Spec section 16: a mistake of the app's is told to it, and a release build carries on. "A side that is not
    // known yet is without end": a part that answers with its room inside a scrolled area asks for no end.
    @Test func aSizeOrAMoverBoxThatIsNoNumberIsAMistakeAndNothingEnds() throws {
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        let at = Value(Double.nan)
        try Mistake.$heard.withValue(hear) {
            let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
            surface.show(Scroll { Greedy(at: at) })
            surface.drawNow()
            let scroll = try #require(surface.root as? ScrollNode)
            // The end of an area without end was a number no place can be counted in.
            surface.focus(scroll)
            _ = surface.keyPressed(.end)
            surface.drawNow()
            at.value = .infinity
            surface.drawNow()
            #expect(scroll.children.first?.frame.size == CGSize(width: 300, height: 100), "as tall as the area")
        }
        #expect(Set(heard.all) == [Words.partSizeNotANumber, Words.moverBoxNotANumber])
    }

    /// A part as tall as it is told to be.
    struct Tall: CustomPart {
        let height: Double

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: height) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "tall") }
    }

    // Spec section 16, the same: a size that is a number and larger than any window can show is no size either, and
    // a scroll part of the way into it ends nothing. A timeline of four hours, sixty frames a second and a hundred
    // points a frame is a size.
    @Test(arguments: [CGFloat.greatestFiniteMagnitude, 1e30, 2e9]) func aSizeNoWindowCanShowIsAMistake(height: Double)
        throws
    {
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        try Mistake.$heard.withValue(hear) {
            let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
            surface.show(Scroll { Tall(height: height) })
            surface.drawNow()
            let scroll = try #require(surface.root as? ScrollNode)
            _ = scroll.scroll(by: CGSize(width: 0, height: -height / 3))
            surface.layoutSubtreeIfNeeded()
            surface.drawNow()
        }
        #expect(
            Set(heard.all) == [
                "A part of the app's own asked for a size that is no number, has no end or is over 1,000,000,000 "
                    + "points: it is given none."
            ])
        let long = Heard()
        let hearLong: @Sendable (String) -> Void = { long.add($0) }
        try Mistake.$heard.withValue(hearLong) {
            let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
            surface.show(Scroll { Tall(height: 86_400_000) })
            surface.drawNow()
            let scroll = try #require(surface.root as? ScrollNode)
            #expect(scroll.scroll(by: CGSize(width: 0, height: -40_000_000)))
        }
        #expect(long.all.isEmpty)
    }
}
