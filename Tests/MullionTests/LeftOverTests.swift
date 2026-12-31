import AppKit
import Testing

@testable import Mullion

/// SPEC 15: "Only watchers redraw", and all that changed is drawn: of parts that went nothing stays on the screen. What the
/// window's own layers hold is compared with the same window drawn anew.
@MainActor @Suite struct LeftOvers {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func same(_ surface: Surface, _ label: String) throws {
        let boxes = try #require(surface.stale())
        #expect(boxes.isEmpty, "\(label): \(boxes)")
    }

    private func show(_ part: any Part, _ width: Double = 300, _ height: Double = 300) throws -> Surface {
        let surface = Surface(look: look, size: CGSize(width: width, height: height))
        surface.commands = CommandBook { [] }
        surface.show(part)
        try same(surface, "at first")
        return surface
    }

    /// Bars in two colours in turn, each 30 points tall.
    private func bars(_ count: Int, _ wide: Double = 200, gap: Token<Double> = .space3) -> any Part {
        let all: () -> [any Part] = {
            (0..<count).map { place in
                box(wide, 30) { painter, size in
                    painter.fill(CGRect(origin: .zero, size: size), place % 2 == 0 ? .accent : .card)
                }
            }
        }
        return Column(gap: gap, all)
    }

    // A page that covers less than the page before leaves nothing of it, on the grid and on the strips of a scrolled
    // area. Going from a long page to a short one changes from one to the other.
    @Test(arguments: [
        "alone", "in a scrolled area", "between parts", "in a panel", "in a row", "in a column that is centred",
    ])
    func aPageThatGoesLeavesNothingBehind(place: String) throws {
        let page = Value("long")
        let pages = Switcher(page) { name in
            switch name {
            case "long": bars(12)
            case "text":
                Heading("The look")
                Text("A line of words that stands where bars stood.", lines: .wrap)
                Button("Press") {}
                Switch("On", on: Value(true))
            case "short": Text("short")
            case "wide": bars(3, 280)
            case "deep": Column(gap: .space3) { Column { Column { bars(9, 120) } } }
            default: Column {}
            }
        }
        let shown: any Part =
            switch place {
            case "in a scrolled area": Scroll { pages }
            case "between parts":
                Column {
                    Text("before")
                    pages
                    Text("after")
                }
            case "in a panel": Panel("Look") { Scroll { pages } }
            case "in a row":
                Row {
                    pages
                    Text("beside")
                }
            case "in a column that is centred": Column(align: .center) { pages }
            default: Column { pages }
            }
        let surface = try show(shown)
        let names = ["long", "text", "short", "wide", "deep", "none"]
        for from in names {
            for to in names where to != from {
                page.value = from
                surface.drawNow()
                if let scroll = find(ScrollNode.self, in: surface.root), from == "long" { scroll.move(to: 70) }
                try same(surface, from)
                page.value = to
                try same(surface, "\(from) to \(to)")
            }
        }
    }

    // The same for the rows of a collection whose box stays as it is.
    @Test(arguments: [false, true]) func rowsThatGoLeaveNothingBehind(scrolled: Bool) throws {
        let names = ListValue((0..<30).map { "Name \($0)" })
        let list = List(names, selected: Value<Int?>(1), named: "Names") { Text($0) }.height(.fixed(200))
        let surface = try show(scrolled ? Scroll { list } : Column { list })
        let rows = try #require(find(RowsNode.self, in: surface.root))
        for count in [3, 1, 0, 5, 0, 30, 2, 12] {
            names.set((0..<count).map { "Other \($0)" })
            try same(surface, "\(count) rows")
            rows.move(to: 40)
            try same(surface, "\(count) rows, scrolled")
        }
        names.remove(at: 11)
        names.remove(at: 0)
        try same(surface, "two are taken out")
    }

    // A box that cuts what is in it shows less of it, or more, as its edge moves: what is in it may stay where it is.
    @Test func aBoxThatCutsShowsNoMoreThanItsRoom() throws {
        let wide = Value(true)
        let surface = try show(
            Column {
                Switcher(wide) { wide in if !wide { Text("above") } }
                Scroll { bars(4, gap: .space0) }
                Switcher(wide) { wide in if !wide { bars(6, gap: .space0) } }
            }, 300, 200)
        for step in 0..<4 {
            wide.value.toggle()
            try same(surface, "step \(step)")
        }
        for size in [(300.0, 120.0), (90, 120), (300, 200), (150, 300)] {
            surface.setFrameSize(CGSize(width: size.0, height: size.1))
            try same(surface, "\(size)")
        }
    }

    // The ring of a part in a scrolled area is on the area's own layers alone. The window's layer under them may be drawn while
    // it shows, as for a part beside the area that changed: a ring on that one would stay when the area scrolls.
    @Test func theRingOfAPartInAScrolledAreaGoesWithTheScroll() throws {
        let surface = try show(
            Row(gap: .space0) {
                bars(4)
                Scroll {
                    Column { Button("Go") {} }.padding(.space8)
                    bars(30, 80, gap: .space0)
                }
            }, 400, 300)
        surface.focus(find(ButtonNode.self, in: surface.root))
        try same(surface, "with the focus")
        surface.redraw(surface.bounds)
        try same(surface, "all drawn again")
        let scroll = try #require(find(ScrollNode.self, in: surface.root))
        #expect(scroll.isLifted)
        for place in [10.0, 25, 0] {
            scroll.move(to: place)
            try same(surface, "scrolled to \(place)")
        }
    }

    // The ring of a part beside a scrolled area reaches over the edge of the area, and stays there while the area scrolls.
    @Test func theRingOfAPartBesideAScrolledAreaIsWhole() throws {
        let surface = try show(
            // Not at the window's edge, where its ring would stand inside.
            Row(gap: .space0) {
                Button("Go") {}
                Scroll { bars(30, gap: .space0) }
            }.padding(.space4), 300, 200)
        surface.focus(find(ButtonNode.self, in: surface.root))
        let scroll = try #require(find(ScrollNode.self, in: surface.root))
        #expect(try #require(surface.ringDrawn).intersects(scroll.frame))
        try same(surface, "with the focus")
        for place in [40.0, 55, 0] {
            scroll.move(to: place)
            try same(surface, "scrolled to \(place)")
        }
        surface.focus(nil)
        try same(surface, "without the focus")
    }

    // A progress bar draws a few times a second at most: what it has not drawn yet is left out by its name.
    @Test func aProgressBarBetweenTwoBeatsIsLeftOut() throws {
        let done = Value<Double?>(0.2)
        let surface = try show(Column { Progress(done: done, note: Value("Copying")) })
        done.value = 0.5
        done.value = 0.9
        try same(surface, "between two beats")
        #expect(surface.leftOut.map { $0.name } == ["the progress bar Copying"])
    }

    // The system draws a slanted line a little differently in a layer than in the whole window: over a wide part this was
    // told as something left behind.
    @Test func aLongSlantedLineOverManyLayersIsTheSame() throws {
        _ = try show(
            Column {
                Text("above")
                box(1200, 90) { painter, size in
                    for start in stride(from: 0.0, to: 600, by: 171.3) {
                        painter.line(from: CGPoint(x: start, y: 0), to: CGPoint(x: 2 * start + 20.7, y: size.height))
                    }
                    painter.line(from: .zero, to: CGPoint(x: size.width, y: size.height), .accent, width: .lineFocus)
                }
            }, 1280, 400)
    }

    // The same where only a strip of the lines was drawn again, as next to a part that changed: the system cuts them there.
    @Test func aStripOfASlantedLineDrawnAgainIsTheSame() throws {
        let surface = try show(
            box(1200, 90) { painter, size in
                for start in stride(from: 0.0, to: 600, by: 71.3) {
                    painter.line(from: CGPoint(x: start, y: 0), to: CGPoint(x: 2 * start + 20.7, y: size.height))
                }
            }, 1280, 400)
        let part = try #require(surface.root)
        for strip in [CGRect(x: 0, y: 40, width: 700, height: 3), CGRect(x: 300, y: 20, width: 41, height: 50)] {
            surface.redraw(strip.offsetBy(dx: part.frame.minX, dy: part.frame.minY), of: part)
            try same(surface, "\(strip)")
        }
    }

    // Several strips that are drawn again in one go: the system cuts the lines at each of them, and not at the box around
    // them all. Found in the editor, where the lines of a map were told as something old, 3 of 255 off.
    @Test func stripsOfSlantedLinesDrawnAgainTogetherAreTheSame() throws {
        let surface = try show(
            box(1200, 90) { painter, size in
                for start in stride(from: 0.0, to: 600, by: 31.3) {
                    painter.line(from: CGPoint(x: start, y: 0), to: CGPoint(x: 2 * start + 320.7, y: size.height))
                }
            }, 1280, 400)
        let part = try #require(surface.root)
        for step in 0..<12 {
            let (x, y) = (Double(step * 37), Double(step * 5))
            for strip in [
                CGRect(x: x, y: y, width: 90, height: 3), CGRect(x: x + 130, y: y + 9, width: 41, height: 20),
                CGRect(x: x + 60, y: y + 4, width: 200, height: 2),
            ] {
                surface.redraw(strip.offsetBy(dx: part.frame.minX, dy: part.frame.minY), of: part)
            }
            try same(surface, "step \(step)")
        }
    }

    // Found in the editor: content that fitted lies on the window's own layers. Where its area gets smaller it begins to
    // scroll, on layers of its own, and what it had drawn below its new end stayed there.
    @Test func contentThatBeginsToScrollLeavesNothingWhereItEnded() throws {
        let below = Value("nothing")
        let surface = try show(
            Column(gap: .space0) {
                Scroll(.down) { bars(6) }.height(.fill)
                Switcher(below) { name in
                    if name == "nothing" { Column {} } else { Column { Text("a line") }.height(.fixed(120)) }
                }
            })
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let scroll = try #require(surface.root.map(all)?.lazy.compactMap { $0 as? ScrollNode }.first)
        #expect(!scroll.isLifted)
        for name in ["a line", "nothing", "a line"] {
            below.value = name
            surface.layoutSubtreeIfNeeded()
            #expect(scroll.isLifted == (name == "a line"))
            try same(surface, name)
        }
    }

    // Found in the editor: a low area scrolls on the window's own layers. Where a part under it came or went, the rows that
    // it showed anew, or no more, were drawn again only where that part had stood.
    @Test func aLowScrolledAreaThatGetsAnotherSizeLeavesNothingOld() throws {
        let below = Value("a line")
        let surface = try show(
            Column(gap: .space0) {
                Scroll(.down) { bars(6) }.height(.fill)
                Switcher(below) { name in
                    if name == "nothing" { Column {} } else { Column { Text("a line") }.height(.fixed(48)) }
                }
            }, 300, 120)
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let scroll = try #require(surface.root.map(all)?.lazy.compactMap { $0 as? ScrollNode }.first)
        for name in ["nothing", "a line", "nothing"] {
            let tall = scroll.frame.height
            below.value = name
            surface.layoutSubtreeIfNeeded()
            #expect(!scroll.isLifted && scroll.offset == 0 && scroll.frame.height != tall)
            try same(surface, name)
        }
    }

    // The layer is drawn anew within its own edges then, and what is really left in it is told all the same: a thing beside
    // the line, and the line itself where it moved by a point.
    @Test(arguments: ["a thing beside the line", "the line"]) func whatIsLeftBesideALongSlantedLineIsFound(
        what: String
    ) throws {
        final class Held { var moved = false }
        let held = Held()
        let surface = try show(
            box(1200, 90) { painter, size in
                let down = held.moved && what == "the line" ? 1.0 : 0
                painter.line(from: CGPoint(x: 0, y: down), to: CGPoint(x: size.width, y: size.height - 2 + down))
                let thing = CGRect(x: held.moved && what != "the line" ? 704 : 700, y: 70, width: 6, height: 6)
                painter.fill(thing, .accent)
            }, 1280, 400)
        held.moved = true
        let found = try #require(surface.stale()).map(\.box)
        if what == "the line" {
            #expect(found.reduce(CGRect.null) { $0.union($1) }.width > 1000, "\(found)")
        } else {
            #expect(found.count == 1 && found.first?.size == CGSize(width: 10, height: 6), "\(found)")
        }
    }

    // The system gives a layer the colour space it finds when it draws it, and that need not be the window's a moment later:
    // a wash is mixed to another colour in another space. Nothing was left behind, and what is, is still found there.
    @Test func aWashThatWasMixedInAnotherColourSpaceIsNotTold() throws {
        final class Held { var isOn = true }
        let held = Held()
        let surface = try show(
            box(100, 20) { painter, size in
                painter.fill(CGRect(origin: .zero, size: size), .card)
                if held.isOn { painter.fill(CGRect(origin: .zero, size: size), .tint) }
            })
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: surface.frame.size), styleMask: [], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = surface
        for space in [NSColorSpace.sRGB, .displayP3, .adobeRGB1998] {
            window.colorSpace = space
            try same(surface, space.localizedName ?? "")
        }
        held.isOn = false
        // The part fills the window.
        #expect(try #require(surface.stale()).map(\.box) == [surface.bounds])
    }

    // A part may write a value while it is drawn, as one that says how wide it was drawn does: what goes with that may have
    // stood on the layer that is being drawn, where nothing new comes. That layer is drawn once more.
    @Test func whatGoesWhileItsLayerIsDrawnLeavesNothingBehind() throws {
        final class Held { var isWide = true }
        let (held, isWide) = (Held(), Value(true, undo: false))
        let surface = try show(
            Column(gap: .space3) {
                box(300, 20) { _, _ in
                    if isWide.value != held.isWide { isWide.value = held.isWide }
                }
                Switcher(isWide) { isWide in
                    box(isWide ? 300 : 60, 30) { painter, size in
                        painter.fill(CGRect(origin: .zero, size: size), isWide ? .accent : .card)
                    }
                }
            }, 400)
        for isWide in [false, true, false] {
            held.isWide = isWide
            // Only the second layer of the grid is asked to draw: the narrow part does not reach it.
            surface.redraw(CGRect(x: 270, y: 0, width: 10, height: 10))
            surface.drawNow()
            let before = surface.counts.draws
            surface.drawNow()
            #expect(surface.counts.draws == before + 2, "both layers")
            try same(surface, isWide ? "wide" : "narrow")
        }
    }

    // A part that draws something else for each layer that asks breaks at the layers' edges: that is found.
    @Test func aPartThatDrawsByTheAreaAskedIsFound() throws {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 200))
        surface.show(
            Column {
                box(500, 60) { painter, _ in painter.fill(painter.area.insetBy(dx: 10, dy: 10), .accent) }
            })
        #expect(try #require(surface.stale()).isEmpty == false)
    }

    // What the comparison is for: a part that draws from something no value holds is found, with its box and its name.
    @Test func aPartThatDoesNotSayThatItChangedIsFound() throws {
        final class Held { var isOn = false }
        let held = Held()
        let surface = try show(
            Column {
                Text("above")
                box(100, 20) { painter, size in
                    painter.fill(CGRect(origin: .zero, size: size), held.isOn ? .accent : .card)
                }.items { _, size in [Item(.text, name: "lamp", box: CGRect(origin: .zero, size: size))] }
            })
        held.isOn = true
        let before = surface.counts.draws
        let found = try #require(surface.stale())
        #expect(
            found.first?.name == "lamp" && found.count == 1 && found.first?.box.size == CGSize(width: 100, height: 20))
        #expect(surface.counts.draws == before)
        let shot = try #require(surface.screenshot().flatMap(Picture.init))
        let anew = try #require(surface.picture().flatMap(Picture.init))
        let (x, y) = (Int(found[0].box.midX * 2), Int(found[0].box.midY * 2))
        #expect(shot.pixel(x, y) != anew.pixel(x, y))
    }
}
