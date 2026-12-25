import AppKit
import Testing

@testable import Mullion

/// CONTROLS, "Scroll", Cost: "scrolling moves what is drawn already; only newly shown strips are drawn."
@MainActor @Suite struct ScrollStrips {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    @MainActor final class Drawings {
        var times: [Int]
        /// The boxes drawn in the other colour of the two.
        var swapped: Set<Int> = []
        init(_ count: Int) { times = Array(repeating: 0, count: count) }
        func clear() { times = times.map { _ in 0 } }
        var drawn: [Int] { times.indices.filter { times[$0] > 0 } }
    }

    /// A scrolled column of boxes, each 40 points tall and in a colour of two in turn, in a window 100 wide
    /// and 300 tall. A strip is 128 points long, so three strips show at first: the boxes 0 to 9.
    private func show(_ count: Int) throws -> (surface: Surface, scroll: ScrollNode, drawings: Drawings) {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 300))
        let drawings = Drawings(count)
        let boxes: [any Part] = (0..<count).map { place in
            box(100, 40) { painter, size in
                drawings.times[place] += 1
                let even = (place % 2 == 0) != drawings.swapped.contains(place)
                painter.fill(CGRect(origin: .zero, size: size), even ? .accent : .card)
            }
        }
        let all: () -> [any Part] = { boxes }
        surface.show(Scroll { Column(gap: .space0, all) })
        surface.drawNow()
        let scroll = try #require(surface.root as? ScrollNode)
        return (surface, scroll, drawings)
    }

    @Test func theContentIsDrawnOnStripsAndTheWindowDrawsNoneOfIt() throws {
        let (surface, scroll, drawings) = try show(50)
        #expect(scroll.stripCount == 3 && surface.tileCount == 0)
        #expect(drawings.drawn == Array(0...9))
        // Box 3 lies on two strips and is drawn on each; the window's grid under them draws no box at all.
        #expect(drawings.times[0] == 1 && drawings.times[3] == 2)
    }

    // Content that fits has nothing to move, and a layer holds a page of memory at least: 1,000 small areas held 25
    // KB each on layers of their own. Such an area is drawn by the window, and it has strips once its content grows
    // past its view.
    @Test func anAreaWhoseContentFitsHasNoLayersUntilItGrowsPastItsView() throws {
        let (surface, scroll, drawings) = try show(7)
        #expect(scroll.stripCount == nil && surface.lifted.sublayers?.isEmpty != false)
        #expect(drawings.drawn == Array(0...6))
        try same(surface, "content that fits")
        let grown = try show(8)
        #expect(grown.scroll.stripCount == 3)
        try same(grown.surface, "content past the view")
    }

    // A view shorter than a strip is drawn again for less than one strip would hold beside it: 1,000 such
    // areas held 31.3 KB each on strips, where the line for a control is 16 KB. The window draws it.
    @Test func anAreaShorterThanAStripIsDrawnByTheWindow() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 300))
        let all = boxes
        surface.show(Column { Scroll { Column(gap: .space0, all) }.height(.fixed(Strips.long - 1)) })
        let scroll = try #require(find(ScrollNode.self, in: surface.root))
        try same(surface, "at first")
        #expect(scroll.stripCount == nil && surface.lifted.sublayers?.isEmpty != false)
        scroll.move(to: 100)
        try same(surface, "scrolled")
    }

    @Test func aScrollInsideWhatIsDrawnDrawsNothing() throws {
        let (surface, scroll, drawings) = try show(50)
        drawings.clear()
        let before = surface.counts.draws
        #expect(scroll.scroll(by: CGSize(width: 0, height: -60)))
        surface.drawNow()
        #expect(drawings.drawn.isEmpty)
        // One layer is drawn: the bar, which shows while the area scrolls.
        #expect(surface.counts.draws == before + 1)
        #expect(scroll.stripCount == 3)
    }

    @Test func aScrollDrawsOnlyTheStripThatComesIntoView() throws {
        let (surface, scroll, drawings) = try show(50)
        drawings.clear()
        // 200 points on: 200 to 500 show, and the strip from 384 to 512 is new. The boxes 9 to 12 lie on it.
        #expect(scroll.scroll(by: CGSize(width: 0, height: -200)))
        surface.drawNow()
        #expect(drawings.drawn == [9, 10, 11, 12])
        #expect(scroll.stripCount == 3, "the strip that left is given up")
    }

    // Every cache has a size limit: the area's size limits the strips.
    @Test func theStripsAreAsManyAsShowWhateverTheLengthOfTheContent() throws {
        let (surface, scroll, _) = try show(2500)
        for step in 1...40 {
            scroll.move(to: Double(step) * 2437)
            surface.drawNow()
            #expect((scroll.stripCount ?? 99) <= 4)
        }
    }

    // What is on the screen after a scroll is what the same window draws in one piece.
    @Test func whatTheStripsShowIsWhatTheWindowDraws() throws {
        let (surface, scroll, _) = try show(50)
        for offset in [0.0, 60, 100, 517, 1700] {
            scroll.move(to: offset)
            surface.drawNow()
            let image = try #require(surface.picture())
            let (layers, whole) = (try held(by: surface, ground: look.theme[.bg].cgColor), try #require(Picture(image)))
            #expect(layers.pixelsOff(from: whole) == 0, "at \(offset)")
        }
    }

    // A tooltip or a menu lies over the content, and the strips would lie over it: while one shows, the
    // window draws the area itself.
    @Test func underATooltipTheWindowDrawsTheArea() throws {
        let (surface, scroll, drawings) = try show(50)
        // The first box: its tooltip stands under it, over the area. One for the whole content would stand
        // beside it, outside this narrow window, and lie over nothing.
        let part = try #require(scroll.children.first?.children.first?.children.first)
        drawings.clear()
        part.hintLine = "a box"
        surface.showTip(try #require(part.told(at: nil)), for: part)
        surface.drawNow()
        #expect(try #require(surface.tip).frame.intersects(scroll.frame))
        #expect(scroll.stripCount == nil)
        #expect(Set(drawings.drawn).isSuperset(of: 0...6))
        surface.endTip()
        drawings.clear()
        surface.drawNow()
        #expect(scroll.stripCount == 3)
        #expect(drawings.drawn.isEmpty, "the strips kept what they had drawn")
    }

    // SPEC 15: "Every cache … gives memory back when the system reports pressure." Strips under a tooltip keep
    // what they drew only to be quick when it goes: they are let go of, and drawn again when they show.
    @Test func stripsThatAreCoveredAreGivenBackWhenMemoryIsShort() throws {
        let (surface, scroll, drawings) = try show(50)
        let part = try #require(scroll.children.first?.children.first?.children.first)
        part.hintLine = "a box"
        surface.showTip(try #require(part.told(at: nil)), for: part)
        surface.drawNow()
        look.giveBack()
        #expect(scroll.strips?.count == 0, "covered strips are kept")
        surface.endTip()
        drawings.clear()
        surface.drawNow()
        #expect(scroll.stripCount == 3)
        #expect(drawings.drawn == Array(0...9))
        try same(surface, "after the pressure")
        // Strips that show are what is on the screen: they stay.
        look.giveBack()
        #expect(scroll.stripCount == 3)
    }

    // A part that draws only what shows of it cannot be kept on a strip: a list in a scrolled area.
    @Test func anAreaWithAListInItIsDrawnWithTheWindow() throws {
        let surface = Surface(look: look, size: CGSize(width: 200, height: 300))
        surface.show(
            Scroll { List(ListValue(["one", "two"]), selected: Value<Int?>(nil), named: "Numbers") { Text($0) } })
        surface.drawNow()
        let scroll = try #require(surface.root as? ScrollNode)
        #expect(scroll.stripCount == nil)
    }

    // MARK: What the layers hold is what the window draws, through everything that can happen to an area

    /// True when the layers hold what the same window draws in one piece; `label` names the step.
    private func same(_ surface: Surface, _ label: String) throws {
        surface.drawNow()
        let image = try #require(surface.picture())
        let (layers, whole) = (try held(by: surface, ground: look.theme[.bg].cgColor), try #require(Picture(image)))
        #expect(layers.pixelsOff(from: whole) == 0, "\(label)")
    }

    /// An area of mixed parts: a button, a custom part with a mover, a text field, boxes, a button at its end.
    private func mixed(
        _ time: Value<Double>, _ shown: Value<Bool>, size: CGSize = CGSize(width: 300, height: 300)
    ) -> Surface {
        let surface = Surface(look: look, size: size)
        surface.commands = CommandBook { [] }
        let boxes: [any Part] = (0..<30).map { place in
            box(100, 40) { painter, size in
                painter.fill(CGRect(origin: .zero, size: size), place % 2 == 0 ? .accent : .card)
            }
        }
        let all: () -> [any Part] = { boxes }
        surface.show(
            Scroll {
                Button("first") {}.hint("The first button.")
                Strip(log: StripLog(), level: Value(0), time: time)
                TextField("Name", text: Value("a name"))
                Column(gap: .space0, all)
                Button("last") {}.menu(Menu(["edit.copy"]))
                Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
            })
        return surface
    }

    @Test func throughScrollsFocusThemesSizesAndCoversTheLayersShowWhatTheWindowDraws() throws {
        let (time, shown) = (Value(20.0), Value(false))
        let surface = mixed(time, shown)
        let scroll = try #require(surface.root as? ScrollNode)
        try same(surface, "at first")
        #expect(scroll.stripCount != nil)
        scroll.move(to: 37)
        try same(surface, "scrolled 37")
        // The ring of the first button, cut by the edge of the view.
        surface.keyPressed(.tab)
        try same(surface, "ring at the edge")
        scroll.move(to: 0)
        try same(surface, "ring in view")
        // The mover moves on its own layer, over the strips.
        time.value = 150
        try same(surface, "mover moved")
        look.choose(.pinned("light"))
        try same(surface, "light theme")
        look.setTextStep(2)
        try same(surface, "text size step")
        look.setTextStep(nil)
        look.choose(.pinned("dark"))
        try same(surface, "back")
        // A tooltip, a menu and a dialog over it, and gone again.
        let first = try #require(scroll.children.first?.children.first)
        surface.showTip(Told(name: "first", key: nil, line: "The first button."), for: first)
        try same(surface, "tooltip")
        scroll.move(to: 90)
        try same(surface, "scrolled under a tooltip")
        surface.endTip()
        try same(surface, "tooltip gone")
        surface.menuAsked(at: CGPoint(x: 20, y: 200))
        try same(surface, "menu")
        surface.closeOverlay()
        try same(surface, "menu gone")
        surface.answer { shown.value = true }
        try same(surface, "dialog")
        surface.answer { shown.value = false }
        try same(surface, "dialog gone")
        // The last button, reached by the keyboard: the area follows the focus.
        for _ in 0..<6 where surface.focused?.items.first?.name != "last" { surface.keyPressed(.tab) }
        #expect(surface.focused?.items.first?.name == "last")
        try same(surface, "focus at the end")
        // A scale of 1 and back to 2.
        surface.setScale(1)
        surface.drawNow()
        surface.setScale(2)
        try same(surface, "scale back")
    }

    // A field typed in inside the area: its text view lies over the strips, where the field is, also after
    // a scroll; left, the field's text is on the strips.
    @Test func aFieldTypedInInsideTheAreaIsOverTheStrips() throws {
        let surface = mixed(Value(20), Value(false))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        let scroll = try #require(surface.root as? ScrollNode)
        surface.drawNow()
        func field(_ node: Node) -> TextFieldNode? {
            node as? TextFieldNode ?? node.children.lazy.compactMap(field).first
        }
        let node = try #require(field(scroll))
        surface.focus(node)
        let editor = try #require(surface.editor)
        editor.insertText("x", replacementRange: editor.selectedRange())
        scroll.move(to: 20)
        surface.drawNow()
        let host = try #require(editor.host)
        window.display()
        #expect(surface.layer?.sublayers?.last === host.layer)
        #expect(host.frame.intersects(node.frame))
        surface.focus(nil)
        try same(surface, "after typing")
        withExtendedLifetime(window) {}
    }

    // Folded and opened again, and resized by a split: an area inside a panel and a split.
    @Test func anAreaInAFoldedPanelAndASplitShowsWhatTheWindowDraws() throws {
        let folded = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        let boxes: [any Part] = (0..<20).map { place in
            box(100, 40) { painter, size in
                painter.fill(CGRect(origin: .zero, size: size), place % 2 == 0 ? .accent : .card)
            }
        }
        let all: () -> [any Part] = { boxes }
        surface.show(
            Split {
                Area("one") { Panel("kinds", folded: folded) { Scroll { Column(gap: .space0, all) } } }
                Area("two") { Text("beside") }
            })
        try same(surface, "at first")
        folded.value = true
        try same(surface, "folded")
        folded.value = false
        try same(surface, "open again")
        func line(_ node: Node) -> SplitLineNode? {
            node as? SplitLineNode ?? node.children.lazy.compactMap(line).first
        }
        let root = try #require(surface.root)
        let split = try #require(line(root))
        surface.focus(split)
        for _ in 0..<5 { surface.keyPressed(.left) }
        try same(surface, "split moved")
    }

    // An area that scrolls across, and one in a window that reads from the right.
    @Test(arguments: [false, true])
    func anAreaAcrossAndOneMirroredShowWhatTheWindowDraws(mirrored: Bool) throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 120))
        surface.mirrored = mirrored
        let boxes: [any Part] = (0..<30).map { place in
            box(40, 100) { painter, size in
                painter.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height), .accent)
                painter.fill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height / 2), .card)
            }
        }
        let all: () -> [any Part] = { boxes }
        surface.show(Scroll(.across) { Row(gap: .space0, all) })
        let scroll = try #require(surface.root as? ScrollNode)
        try same(surface, "at first")
        #expect(scroll.stripCount != nil)
        for offset in [33.0, 250, 900] {
            scroll.move(to: offset)
            try same(surface, "at \(offset)")
        }
    }

    // A strip at the edge reaches past the view (strip 2 is 256 to 384 of a view 0 to 300). What changed
    // there is drawn too, so that the next scroll, which only moves the strips, shows no old pixels.
    @Test func aChangeAtTheEdgeLeavesNoOldPixelsForTheNextScroll() throws {
        let (surface, scroll, drawings) = try show(50)
        look.choose(.pinned("light"))
        surface.drawNow()
        scroll.move(to: 60)
        try same(surface, "scrolled after a theme switch")
        look.choose(.pinned("dark"))
        scroll.move(to: 0)
        surface.drawNow()
        // Box 8 lies at 320 to 360, outside the view, and changes.
        let content = try #require(scroll.children.first?.children.first)
        drawings.swapped = [8]
        content.children[8].changed()
        surface.drawNow()
        scroll.move(to: 60)
        try same(surface, "scrolled after a change past the view")
    }

    /// Twenty boxes of 100 by 40, in two colours in turn: 800 points, more than a view shows.
    private func boxes() -> [any Part] {
        (0..<20).map { place in
            box(100, 40) { painter, size in
                painter.fill(CGRect(origin: .zero, size: size), place % 2 == 0 ? .accent : .card)
            }
        }
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    // SPEC 5, Stack: "Parts on top of each other"; SPEC 13: the focus ring is always visible; SPEC 14: the picture of a
    // thing being dragged lies over the content. The strips lie over the window's grid, and none of these may
    // end up under them.
    @Test func whatLiesInFrontOfAnAreaIsNotHiddenByItsStrips() throws {
        let all = boxes
        let stacked = Surface(look: look, size: CGSize(width: 100, height: 300))
        stacked.show(
            Stack {
                Scroll { Column(gap: .space0, all) }
                box(40, 40) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .raised) }
            })
        try same(stacked, "the front part of a stack")

        let ringed = Surface(look: look, size: CGSize(width: 100, height: 300))
        ringed.commands = CommandBook { [] }
        ringed.show(
            Column(gap: .space0) {
                Button("above") {}
                Scroll { Column(gap: .space0, all) }
            })
        try same(ringed, "at first")
        #expect(find(ScrollNode.self, in: ringed.root)?.stripCount != nil)
        // Given by the app, so that no tooltip shows, under which the window draws the area itself.
        ringed.focus(find(ButtonNode.self, in: ringed.root))
        try same(ringed, "the ring of a part against the area")

        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.commands = CommandBook { [] }
        surface.adopt(
            Chrome.node(
                for: Window("app") {
                    Workspaces {
                        Workspace("edit") {
                            Split {
                                Panel("list") { Scroll { Column(gap: .space0, all) } }
                                Panel("other") { Text("beside") }
                            }
                        }
                    }
                }))
        try same(surface, "at first")
        let desk = try #require(surface.desk)
        let list = try #require(desk.panels.first { $0.panel.id == "list" })
        #expect(find(ScrollNode.self, in: list)?.stripCount != nil)
        desk.drag("other", to: CGPoint(x: list.frame.midX, y: list.frame.midY + 40))
        #expect(desk.aim == .tab("list"))
        try same(surface, "the mark of a panel dragged onto the area")
        desk.endDrag()
        try same(surface, "the drag ended")
    }

    // A tooltip that lies over no part of an area leaves its strips as they are: nothing of the area is drawn.
    @Test func aTooltipAwayFromAnAreaDrawsNothingOfIt() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 300))
        surface.commands = CommandBook { [] }
        let drawings = Drawings(20)
        let all: () -> [any Part] = {
            (0..<20).map { place in
                box(100, 40) { painter, size in
                    drawings.times[place] += 1
                    painter.fill(CGRect(origin: .zero, size: size), place % 2 == 0 ? .accent : .card)
                }
            }
        }
        surface.show(
            Row(gap: .space0) {
                Column { Button("far") {} }.width(.fixed(150))
                Scroll { Column(gap: .space0, all) }
            })
        surface.drawNow()
        let scroll = try #require(find(ScrollNode.self, in: surface.root))
        let button = try #require(find(ButtonNode.self, in: surface.root))
        #expect(scroll.stripCount == 3)
        drawings.clear()
        surface.showTip(Told(name: "far", key: nil, line: "Far from the area."), for: button)
        surface.drawNow()
        #expect(try #require(surface.tip).frame.intersects(scroll.frame) == false)
        #expect(scroll.stripCount == 3 && drawings.drawn.isEmpty)
        try same(surface, "a tooltip away from the area")
        drawings.clear()
        surface.endTip()
        surface.drawNow()
        #expect(drawings.drawn.isEmpty)
        try same(surface, "the tooltip gone")
    }

    // SPEC 15: "One redraw per frame at most, and only of the areas that changed." A part of the area that
    // changes draws its strip, and not the window's layer under the area, which draws none of it.
    @Test func aChangeInsideAnAreaDrawsItsStripAndNotTheWindowUnderIt() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 300))
        let all = boxes
        surface.show(
            Stack {
                box(100, 300) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .raised) }
                Scroll { Column(gap: .space0, all) }
            })
        surface.drawNow()
        let scroll = try #require(find(ScrollNode.self, in: surface.root))
        #expect(scroll.stripCount == 3 && surface.tileCount > 0)
        let before = surface.counts.draws
        try #require(scroll.children.first?.children.first?.children[1]).changed()
        surface.drawNow()
        #expect(surface.counts.draws == before + 1)
        try same(surface, "after the change")
    }

    // SPEC 13: "Nothing is drawn while a window is hidden", also where a layout makes strips
    // or lays the area out anew.
    @Test func aHiddenWindowDrawsNoStripAndShowsWhatChangedWhenItShows() throws {
        let (surface, scroll, drawings) = try show(50)
        surface.runsUnseen = true
        surface.runsUnseen = false
        drawings.clear()
        let before = surface.counts.draws
        scroll.move(to: 300)
        surface.drawNow()
        look.setTextStep(2)
        surface.drawNow()
        #expect(surface.counts.draws == before && drawings.drawn.isEmpty)
        surface.runsUnseen = true
        try same(surface, "shown again")
        look.setTextStep(nil)
    }

    // Hidden, the window draws nothing; shown again, it draws what changed meanwhile.
    @Test func anAreaChangedWhileTheWindowWasHiddenShowsItWhenItShows() throws {
        let (surface, scroll, _) = try show(50)
        surface.runsUnseen = true
        surface.runsUnseen = false
        scroll.move(to: 300)
        look.choose(.pinned("light"))
        surface.drawNow()
        surface.runsUnseen = true
        try same(surface, "shown again")
        look.choose(.pinned("dark"))
    }

    // The first frame is the frame with everything drawn, the strips too (SPEC 15, "start to first frame"):
    // its time is read after the last box was drawn on its strip.
    @Test func theFirstFrameWaitsForTheStrips() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 300))
        var lastDrawn = 0.0
        let boxes: [any Part] = (0..<20).map { _ in
            box(100, 40) { painter, size in
                lastDrawn = Measure.sinceStart()
                painter.fill(CGRect(origin: .zero, size: size), .accent)
            }
        }
        let all: () -> [any Part] = { boxes }
        surface.show(Scroll { Column(gap: .space0, all) })
        surface.drawNow()
        let scroll = try #require(surface.root as? ScrollNode)
        #expect(scroll.stripCount == 3)
        #expect(lastDrawn > 0)
        #expect(surface.counts.firstFrameMilliseconds >= lastDrawn)
    }
}
