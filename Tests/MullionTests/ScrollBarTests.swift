import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Scroll": "Scroll bars are thin, in `color.edge`, and show while scrolling or when the pointer is
// over the area, as the system setting says. They can be dragged. The track is `size.target` wide to grab.
// Keys: arrows, page up and down, home and end. Scrolling follows the keyboard focus so it is never off
// screen."

@MainActor @Suite struct ScrollBars {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// A surface of 200 by 100 points that holds a scroll of twenty buttons.
    private func show() throws -> (surface: Surface, scroll: ScrollNode, bar: ScrollBarNode) {
        try show { for row in 1...20 { Button("row \(row)") {} } }
    }

    private func show(
        _ axis: Axis = .down, @Parts _ parts: () -> [any Part]
    ) throws -> (surface: Surface, scroll: ScrollNode, bar: ScrollBarNode) {
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        surface.adopt(Scroll(axis, parts).build())
        surface.layoutSubtreeIfNeeded()
        let scroll = try #require(surface.root as? ScrollNode)
        return (surface, scroll, try #require(scroll.children.last as? ScrollBarNode))
    }

    private func bytes(_ token: Token<Color>) -> [UInt8] {
        let color = look.theme[token]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func pixel(_ surface: Surface, _ x: Double, _ y: Double) throws -> [UInt8] {
        surface.layoutSubtreeIfNeeded()
        let image = try #require(surface.picture())
        return try #require(Picture(image)).pixel(Int(x * 2), Int(y * 2))
    }

    /// The middle of the thin bar as it is drawn, across the area.
    private func across(_ surface: Surface) -> Double {
        surface.bounds.maxX - look.theme[.space1] - look.theme[.lineFocus] / 2
    }

    @Test func atRestThereIsNoBarAndAScrollShowsItUntilAPause() throws {
        let (surface, scroll, bar) = try show()
        #expect(!bar.shows && bar.frame.isEmpty)
        #expect(try pixel(surface, across(surface), 4) != bytes(.edge))
        #expect(scroll.scroll(by: CGSize(width: 0, height: -10)))
        surface.layoutSubtreeIfNeeded()
        #expect(bar.shows)
        // A fifth of the content shows, so the thumb is a fifth of the track, or `size.target` where that is
        // longer, and a little way down: its free way stands for what is out of view.
        let content = Double(try #require(scroll.children.first).request.wanted.height)
        let track = 100 - 2 * look.theme[.space1]
        let length = max(track * 100 / content, look.theme[.sizeTarget])
        #expect(abs(bar.thumb.height - length) < 0.01)
        #expect(abs(bar.thumb.minY - (look.theme[.space1] + (track - length) * 10 / (content - 100))) < 0.01)
        #expect(try pixel(surface, across(surface), bar.thumb.midY) == bytes(.edge))
        // The bar is `size.target` wide to grab, though it is thin to look at.
        #expect(bar.frame.width == look.theme[.sizeTarget] && bar.frame.maxX == 200)
        #expect(surface.beats.count == 1)
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        #expect(!bar.shows && surface.beats.count == 0)
        #expect(try pixel(surface, across(surface), bar.thumb.midY) != bytes(.edge))
    }

    @Test func whereTheSystemAlwaysShowsBarsItShowsAtRestAndWhatFitsHasNone() throws {
        look.barsAlwaysShow = true
        let (surface, _, bar) = try show()
        #expect(bar.shows && surface.beats.count == 0)
        #expect(try pixel(surface, across(surface), bar.thumb.midY) == bytes(.edge))
        let (_, _, none) = try show { Button("one") {} }
        #expect(!none.shows)
    }

    @Test func itShowsWhileThePointerIsOverTheArea() throws {
        let (surface, _, bar) = try show()
        surface.pointerMoved(to: CGPoint(x: 50, y: 50))
        surface.layoutSubtreeIfNeeded()
        #expect(bar.shows)
        surface.pointerMoved(to: nil)
        surface.layoutSubtreeIfNeeded()
        #expect(!bar.shows)
    }

    // SPEC 15: "One redraw per frame at most". A scroll that is asked for while the window is laid out (the
    // keyboard's part brought into view, an offset pulled back) is placed by the same pass of the system's
    // layout, so no frame is drawn with the places of before.
    @Test func aScrollAskedForWhileTheWindowIsLaidOutIsPlacedInTheSamePass() throws {
        final class Asks: Node {
            var times = 1
            override var paints: Bool { true }
            override func draw(_ painter: Painter) { painter.fill(CGRect(origin: .zero, size: frame.size), .accent) }
            override func arrange(_ pass: LayoutPass) {
                guard times > 0 else { return }
                times -= 1
                surface?.placesAreStale()
            }
        }
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        let asks = Asks()
        surface.adopt(asks)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == 2 && surface.counts.frames == 0)
        // Both layouts are in the one frame that is drawn then, and the frame asks for no third.
        surface.drawNow()
        #expect(surface.counts.layouts == 2 && surface.counts.frames == 1)
        // A part that asks at every layout does not keep the frame from being drawn.
        asks.times = 100
        surface.placesAreStale()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.layouts == 2 + Surface.mostLayouts)
        surface.drawNow()
        // It is drawn, and all of this stood in the one frame: the main thread was never free in between.
        #expect(surface.isDrawn && surface.counts.frames == 1)
    }

    // CONTROLS, "Scroll": "Scroll bars … show while scrolling or when the pointer is over the area".
    // The bar is drawn where it shows, also where nothing else of the window is drawn: at the far edge of a
    // wide area whose parts are narrow.
    @Test func theBarIsDrawnWhereNothingElseIs() throws {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 100))
        surface.adopt(Scroll { for row in 1...20 { Button("row \(row)") {} } }.build())
        surface.layoutSubtreeIfNeeded()
        let bar = try #require(surface.root?.children.last as? ScrollBarNode)
        bar.areaHasPointer(true)
        #expect(bar.shows && bar.thumb.midX > 512)
        // The window is cut into tiles, and there is one only where something draws.
        #expect(surface.layers.contains { $0.frame.intersects(bar.thumb) })
    }

    // "Scroll bars ... show while scrolling or when the pointer is over the area ... They can be dragged." A
    // bar of a very long list is still long enough to see and to take: `size.target` at the least.
    @Test func theBarOfAVeryLongListCanBeSeenAndDragged() throws {
        let many = ListValue(Array(1...100_000))
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        surface.adopt(
            List(many, selected: Value<Int?>(nil), named: "Numbers") { Text("row \($0)", verbatim: true) }.build())
        surface.layoutSubtreeIfNeeded()
        let rows = try #require(surface.root as? RowsNode)
        surface.pointerMoved(to: CGPoint(x: 50, y: 50))
        surface.layoutSubtreeIfNeeded()
        let (inset, grab) = (look.theme[.space1], look.theme[.sizeTarget])
        #expect(rows.bar.shows && rows.bar.thumb.height == grab && rows.bar.thumb.minY == inset)
        #expect(try pixel(surface, across(surface), rows.bar.thumb.midY) == bytes(.edge))
        // Dragged to the end of its track it shows the last row, and the thumb ends where the track ends.
        let start = CGPoint(x: rows.bar.frame.midX, y: rows.bar.thumb.midY)
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x, y: start.y + (100 - 2 * inset - grab) / 2))
        surface.layoutSubtreeIfNeeded()
        let whole = Double(many.rows.count) * rows.pitch - 100
        #expect(abs(rows.offset - whole / 2) < rows.pitch)
        surface.pointerDragged(to: CGPoint(x: start.x, y: 500))
        surface.pointerUp(at: CGPoint(x: start.x, y: 500))
        surface.layoutSubtreeIfNeeded()
        #expect(rows.offset == whole && abs(rows.bar.thumb.maxY - (100 - inset)) < 0.01)
    }

    @Test func theThumbIsDraggedAndAPressBesideItGoesToWhatLiesUnderIt() throws {
        var pressed: [Int] = []
        let (surface, scroll, bar) = try show {
            for row in 1...20 { Button("row \(row)") { pressed.append(row) }.width(.fill) }
        }
        surface.pointerMoved(to: CGPoint(x: 50, y: 50))
        surface.layoutSubtreeIfNeeded()
        let content = Double(try #require(scroll.children.first).request.wanted.height)
        let start = CGPoint(x: bar.frame.midX, y: bar.thumb.midY)
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x, y: start.y + 20))
        surface.layoutSubtreeIfNeeded()
        let free = 100 - 2 * look.theme[.space1] - bar.thumb.height
        #expect(abs(scroll.offset - 20 * (content - 100) / free) < 1)
        // Dragged past the end it stops where the last of the content shows.
        surface.pointerDragged(to: CGPoint(x: start.x, y: 500))
        surface.pointerUp(at: CGPoint(x: start.x, y: 500))
        surface.layoutSubtreeIfNeeded()
        #expect(scroll.offset == content - 100)
        #expect(pressed.isEmpty)
        // Beside the thumb the strip is the content's: the button under it is pressed.
        let shown = try #require(scroll.children.first?.children.first { $0.frame.minY >= 0 })
        let beside = CGPoint(x: bar.frame.midX, y: shown.frame.midY)
        #expect(!bar.frame.contains(beside))
        surface.pointerDown(at: beside)
        surface.pointerUp(at: beside)
        #expect(pressed.count == 1)
    }

    @Test func aScrollAcrossHasItsBarAlongTheBottom() throws {
        let (surface, scroll, bar) = try show(.across) {
            Row { for row in 1...20 { Button("row \(row)") {} } }
        }
        #expect(scroll.scroll(by: CGSize(width: -10, height: 0)))
        surface.layoutSubtreeIfNeeded()
        #expect(bar.shows && bar.frame.maxY == 100 && bar.frame.height == look.theme[.sizeTarget])
        #expect(bar.thumb.width < bar.thumb.maxX && bar.thumb.height == look.theme[.lineFocus])
    }

    @Test func theKeysOfAnAreaScrollItFromAPartInsideThatHasNoUseForThem() throws {
        let (surface, scroll, _) = try show()
        let content = Double(try #require(scroll.children.first).request.wanted.height)
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.pageDown))
        #expect(scroll.offset == 100)
        #expect(surface.keyPressed(.pageUp) && scroll.offset == 0)
        #expect(surface.keyPressed(.end) && scroll.offset == content - 100)
        #expect(surface.keyPressed(.home) && scroll.offset == 0)
        #expect(surface.keyPressed(.down) && scroll.offset == look.theme[.sizeRow])
        #expect(surface.keyPressed(.up) && scroll.offset == 0)
        // At its end the area has no use for the key either.
        #expect(!surface.keyPressed(.up))
    }

    @Test func withTheKeyboardAtNoPartTheKeysScrollTheFirstAreaAndACommandComesFirst() throws {
        var ran = 0
        let (surface, scroll, _) = try show { for row in 1...20 { Text("line \(row)") } }
        #expect(surface.focused == nil)
        #expect(surface.keyPressed(.pageDown) && scroll.offset > 0)
        surface.commands = CommandBook { [Command("view.next", name: "Next", key: .pageDown) { ran += 1 }] }
        let before = scroll.offset
        #expect(surface.keyPressed(.pageDown) && ran == 1 && scroll.offset == before)
    }

    // CONTROLS, "Collections": a list scrolls as an area does, and has the same bar.
    @Test func aListThatShowsAPartOfItsRowsHasTheBarToo() throws {
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        let rows = ListValue((1...50).map { "row \($0)" })
        surface.adopt(List(rows, selected: Value<Int?>(nil), named: "Rows") { Text($0, verbatim: true) }.build())
        surface.layoutSubtreeIfNeeded()
        func all<T: Node>(_ kind: T.Type, in node: Node) -> [T] {
            ((node as? T).map { [$0] } ?? []) + node.children.flatMap { all(kind, in: $0) }
        }
        let root = try #require(surface.root)
        let list = try #require(all(RowsNode.self, in: root).first)
        let bar = try #require(all(ScrollBarNode.self, in: root).first)
        #expect(!bar.shows)
        surface.pointerMoved(to: CGPoint(x: 50, y: 50))
        surface.layoutSubtreeIfNeeded()
        #expect(bar.shows)
        let start = CGPoint(x: bar.frame.midX, y: bar.thumb.midY)
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x, y: 500))
        surface.pointerUp(at: CGPoint(x: start.x, y: 500))
        surface.layoutSubtreeIfNeeded()
        #expect(list.offset == Double(50) * list.pitch - list.frame.height)
        #expect(list.items.count < 50)
    }

    // CONTROLS, "Scroll", cost: a scroll moves what the area shows and asks no part for its size again. Every
    // part stands as far up as the area scrolled, and what a part asked for a size change is measured as before.
    @Test func aScrollPlacesThePartsAgainAndMeasuresNone() throws {
        let (surface, scroll, _) = try show()
        let buttons = try #require(scroll.children.first).children
        let before = buttons.map(\.frame)
        #expect(surface.counts.measured > buttons.count)
        #expect(scroll.scroll(by: CGSize(width: 0, height: -30)))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.measured == 0)
        #expect(buttons.map(\.frame) == before.map { $0.offsetBy(dx: 0, dy: -30) })
        // The picture is the one a window that was laid out whole at that place shows.
        let scrolled = try #require(surface.picture()?.dataProvider?.data as Data?)
        surface.layoutIsStale()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.measured > buttons.count)
        #expect(buttons.map(\.frame) == before.map { $0.offsetBy(dx: 0, dy: -30) })
        #expect(try #require(surface.picture()?.dataProvider?.data as Data?) == scrolled)
    }
}
