import AppKit
import Testing

@testable import Mullion

// SPEC section 5, "Layout" and "One pass". The numbers come from the bundled tokens:
// `space.4` is 8, `space.6` is 12, `line.thin` is 1 and `size.target` is 24 points.

@MainActor @Suite struct Layout {
    let theme: Theme

    init() throws { theme = try #require(try TokenSet.bundled().theme("dark")) }

    /// Builds the part and lays it out once in a box of that size.
    @discardableResult private func lay(
        _ part: any Part, _ width: Double, _ height: Double, mirrored: Bool = false
    ) -> (root: Node, pass: LayoutPass) {
        let root = part.build()
        let box = CGRect(x: 0, y: 0, width: width, height: height)
        let pass = LayoutPass(theme: theme, scale: 2, mirrored: mirrored, view: box)
        _ = root.measure(pass)
        root.place(in: box, pass)
        return (root, pass)
    }

    private func frames(_ node: Node) -> [CGRect] { node.children.map(\.frame) }

    /// The boxes of a split's areas: its lines are parts of their own between them.
    private func areas(_ node: Node) -> [CGRect] { (node as? SplitNode)?.holders.map(\.frame) ?? [] }

    private func count(_ node: Node) -> Int { 1 + node.children.reduce(0) { $0 + count($1) } }

    /// A tree of rows of boxes with about `parts` nodes, some hugging and some filling.
    private func tree(parts: Int) -> any Part {
        Column {
            for _ in 0..<(parts / 6) {
                Row {
                    box(20, 10)
                    box(20, 10).width(.fill)
                    Spacer()
                    Rule()
                    box(20, 10)
                }
            }
        }
    }

    // SPEC 5, "One pass": "A layout measures each part once and places it once."
    @Test func oneLayoutMeasuresEachPartOnceAndPlacesItOnce() {
        let (root, pass) = lay(tree(parts: 600), 400, 4000)
        let parts = count(root)
        #expect(parts == 601)
        #expect(pass.measured == parts && pass.placed == parts)
        // A second layout, as after a resize, asks each part once again and no more.
        let again = LayoutPass(
            theme: theme, scale: 2, mirrored: false, view: CGRect(x: 0, y: 0, width: 300, height: 4000))
        _ = root.measure(again)
        root.place(in: again.view, again)
        #expect(again.measured == parts && again.placed == parts)
    }

    // SPEC 5, "One pass": layout time grows in a straight line with the number of parts. Ten times the parts may
    // take ten times as long; a layout that asked each part about its neighbours would take a hundred times.
    @Test func layoutTimeGrowsInAStraightLineWithTheNumberOfParts() {
        func time(_ parts: Int) -> Double {
            let root = tree(parts: parts).build()
            let box = CGRect(x: 0, y: 0, width: 400, height: 100_000)
            let runs = (0..<9).map { _ in
                let pass = LayoutPass(theme: theme, scale: 2, mirrored: false, view: box)
                let start = Measure.threadNanoseconds()
                _ = root.measure(pass)
                root.place(in: box, pass)
                return Double(Measure.threadNanoseconds() - start)
            }
            return runs.sorted()[runs.count / 2]
        }
        let (small, large) = (time(3_000), time(30_000))
        #expect(large < small * 30, "3,000 parts took \(small / 1e6) ms and 30,000 parts \(large / 1e6) ms")
    }

    // `hug`: "as big as its content". `fill`: "takes the room that is left". `fixed`: "a number of points".
    /// Counts how often it is asked for the wish of its kind.
    private final class Asked: Node {
        var times = 0
        override func ownWish() -> Mullion.Pair<Wish.Kind> {
            times += 1
            return Mullion.Pair(width: .fill, height: .hug)
        }
    }

    // SPEC 5, "One pass": "A layout measures each part once". A container learns whether a part of it fills from
    // what that part answered when it was measured, and does not ask down the tree again.
    @Test func aPartIsAskedForItsWishOnceHoweverDeepItLies() {
        let leaf = Asked()
        var node: Node = leaf
        for _ in 0..<5 {
            let line = LineNode(.down, gap: .space0, align: .start)
            line.adopt([node])
            node = line
        }
        let stack = StackNode()
        stack.adopt([node])
        let scroll = ScrollNode(.down)
        scroll.adopt([stack])
        let box = CGRect(x: 0, y: 0, width: 100, height: 100)
        let pass = LayoutPass(theme: theme, scale: 2, mirrored: false, view: box)
        _ = scroll.measure(pass)
        scroll.place(in: box, pass)
        #expect(leaf.times == 1)
        // The wish still travels up: every container around a part that fills across fills across.
        #expect(leaf.frame.width == 100)
    }

    // Section 5: "Gaps and padding take a step of the `space` scale … never a free number." Another token is
    // a mistake in the app's code, which a debug build stops at.
    @Test func onlyAStepOfTheSpaceScaleIsAGapOrPadding() {
        #expect(Token<Double>.space0.isSpace && Token<Double>.space6.isSpace)
        #expect(!Token<Double>.sizeBar.isSpace && !Token<Double>("app.gap").isSpace)
    }

    @Test func aPartHugsFillsOrIsFixed() {
        let row = lay(
            Row {
                box(40, 10)
                box(0, 10).width(.fill)
                box(5, 10).width(.fixed(30))
            }, 200, 50
        ).root
        #expect(
            frames(row) == [
                CGRect(x: 0, y: 20, width: 40, height: 10), CGRect(x: 48, y: 20, width: 114, height: 10),
                CGRect(x: 170, y: 20, width: 30, height: 10),
            ])
    }

    @Test func aFixedSizeCanBeATokenAndFollowsTheTheme() throws {
        let part = Column { box(10, 10).height(.fixed(.sizeRow)) }
        #expect(frames(lay(part, 100, 100).root)[0].size == CGSize(width: 10, height: theme[.sizeRow]))
    }

    // "shared with other fill parts", "A part can carry a smallest and a largest size."
    @Test func partsThatFillShareTheRoomEvenlyInsideTheirLimits() {
        func widths(_ room: Double, _ first: any Part) -> [Double] {
            frames(
                lay(
                    Row(gap: .space0) {
                        first
                        box(0, 10).width(.fill)
                        box(0, 10).width(.fill)
                    }, room, 20
                ).root
            )
            .map { Double($0.width) }
        }
        #expect(widths(300, box(0, 10).width(.fill)) == [100, 100, 100])
        #expect(widths(150, box(0, 10).width(.fill).smallest(width: 80)) == [80, 35, 35])
        #expect(widths(300, box(0, 10).width(.fill).largest(width: 60)) == [60, 120, 120])
    }

    // "When there is not enough room, fill parts shrink first, down to their smallest size. Then the window
    // refuses to shrink further": the least a tree asks for is what its parts that hug need, and the smallest
    // size of those that fill.
    @Test func partsThatFillShrinkFirstAndThoseThatHugNever() {
        let part = Row {
            box(60, 10)
            box(100, 10).width(.fill).smallest(width: 20)
        }
        let (root, _) = lay(part, 70, 20)
        #expect(root.request.least == CGSize(width: 60 + 8 + 20, height: 10))
        #expect(root.request.wanted == CGSize(width: 60 + 8 + 100, height: 10))
        // In less room than that, the part that hugs keeps its size and the one that fills stops at its smallest.
        #expect(frames(root).map(\.width) == [60, 20])
    }

    // The defaults: `space.4` between the parts of a column and of a row; a row centres on the text line,
    // a column starts at the leading edge.
    @Test func aColumnAndARowHaveTheirDefaultGapAndAlignment() {
        let column = lay(
            Column {
                box(10, 10)
                box(30, 10)
            }, 100, 100
        ).root
        #expect(
            frames(column) == [CGRect(x: 0, y: 0, width: 10, height: 10), CGRect(x: 0, y: 18, width: 30, height: 10)])
        let row = lay(
            Row {
                box(10, 10)
                box(10, 30)
            }, 100, 30
        ).root
        #expect(
            frames(row) == [CGRect(x: 0, y: 10, width: 10, height: 10), CGRect(x: 18, y: 0, width: 10, height: 30)])
        let ended = lay(
            Column(gap: .space2, align: .end) {
                box(10, 10)
                box(30, 10)
            }, 100, 100
        ).root
        #expect(
            frames(ended) == [CGRect(x: 90, y: 0, width: 10, height: 10), CGRect(x: 70, y: 14, width: 30, height: 10)])
    }

    // "Gaps and padding take a step of the space scale."
    @Test func paddingIsAStepOfTheSpaceScaleAroundThePart() {
        let padded = lay(box(40, 20).padding(.space6), 200, 100).root
        #expect(padded.request.wanted == CGSize(width: 64, height: 44))
        #expect(frames(padded) == [CGRect(x: 12, y: 12, width: 40, height: 20)])
    }

    // A container asks for the room that is left where one of its parts does; a rule between the parts of a
    // row takes the row's height and asks for none.
    @Test func aRowFillsWhereAPartOfItDoesAndARuleNeverMakesItTaller() {
        let column = lay(
            Column {
                Row {
                    box(10, 10)
                    Spacer()
                    box(10, 10)
                }
                Row {
                    box(10, 10)
                    Rule()
                    box(10, 10)
                }
            }, 200, 200
        ).root
        #expect(
            frames(column) == [
                CGRect(x: 0, y: 0, width: 200, height: 10), CGRect(x: 0, y: 18, width: 10 + 8 + 1 + 8 + 10, height: 10),
            ])
    }

    // "Spacer: takes the free room. Row { a; Spacer(); b } pushes b to the far end."
    @Test func aSpacerPushesWhatFollowsToTheFarEnd() {
        let row = lay(
            Row(gap: .space0) {
                box(10, 10)
                Spacer()
                box(10, 10)
            }, 100, 10
        ).root
        #expect(frames(row).map(\.minX) == [0, 10, 90])
        let column = lay(
            Column(gap: .space0) {
                box(10, 10)
                Spacer()
                box(10, 10)
            }, 10, 100
        ).root
        #expect(frames(column).map(\.minY) == [0, 10, 90])
    }

    // "Rule: a one-line divider": across a column, upright in a row, `line.thin` thick.
    @Test func aRuleLiesAcrossTheLineItIsIn() {
        let column = lay(
            Column(gap: .space0) {
                box(40, 10)
                Rule()
                box(40, 10)
            }, 100, 100
        ).root
        #expect(column.request.wanted == CGSize(width: 40, height: 21))
        #expect(frames(column)[1] == CGRect(x: 0, y: 10, width: 100, height: 1))
        let row = lay(
            Row(gap: .space0) {
                box(10, 10)
                Rule()
                box(10, 10)
            }, 100, 40
        ).root
        #expect(frames(row)[1] == CGRect(x: 10, y: 0, width: 1, height: 40))
    }

    // "Grid: rows and columns that line up." Defaults: `space.6` between columns, `space.4` between rows; a
    // column is as wide as its widest cell; the last column fills.
    @Test func aGridLinesItsCellsUp() {
        let grid = lay(
            Grid(columns: 2) {
                box(30, 10)
                box(50, 10).width(.fill)
                box(60, 20)
                box(10, 10)
            }, 300, 100
        ).root
        #expect(
            frames(grid) == [
                CGRect(x: 0, y: 0, width: 30, height: 10), CGRect(x: 72, y: 0, width: 228, height: 10),
                CGRect(x: 0, y: 18, width: 60, height: 20), CGRect(x: 72, y: 23, width: 10, height: 10),
            ])
        #expect(grid.request.least == CGSize(width: 60 + 12 + 10, height: 38))
        #expect(grid.request.wanted == CGSize(width: 60 + 12 + 50, height: 38))
    }

    @Test func aGridWithARowThatIsNotFullAndAnEmptyGridAreLaidOut() {
        let grid = lay(
            Grid(columns: 3) {
                box(10, 10)
                box(10, 10)
                box(10, 10)
                box(10, 10)
            }, 100, 100
        ).root
        #expect(
            frames(grid).map(\.origin) == [
                CGPoint(x: 0, y: 0), CGPoint(x: 22, y: 0), CGPoint(x: 44, y: 0), CGPoint(x: 0, y: 18),
            ])
        #expect(lay(Grid(columns: 0) {}, 100, 100).root.request == Request())
    }

    // "Stack: parts on top of each other."
    @Test func aStackLaysItsPartsOnTopOfEachOther() {
        let stack = lay(
            Stack {
                box(100, 50)
                box(20, 20)
                box(0, 0).width(.fill).height(.fill)
            }, 100, 50
        ).root
        #expect(stack.request.wanted == CGSize(width: 100, height: 50))
        #expect(
            frames(stack) == [
                CGRect(x: 0, y: 0, width: 100, height: 50), CGRect(x: 0, y: 0, width: 20, height: 20),
                CGRect(x: 0, y: 0, width: 100, height: 50),
            ])
    }

    // "Scroll: shows part of something bigger." The content keeps its length, a scroll moves it, and it stops
    // at both ends. The area can shrink to `size.target`, so nothing is cut without a way to reach it.
    @Test func aScrollShowsPartOfSomethingBiggerAndMovesIt() throws {
        let (root, pass) = lay(Scroll { box(50, 300) }, 100, 100)
        let scroll = try #require(root as? ScrollNode)
        #expect(scroll.request.least.height == 24 && scroll.request.wanted.height == 300)
        // The area's first child is its content; its bar comes after it.
        #expect(frames(scroll)[0] == CGRect(x: 0, y: 0, width: 100, height: 300))
        #expect(scroll.scroll(by: CGSize(width: 0, height: -120)), "a scroll that moves the content is taken")
        root.place(in: pass.view, pass)
        #expect(frames(scroll)[0].minY == -120)
        #expect(scroll.scroll(by: CGSize(width: 0, height: -500)))
        root.place(in: pass.view, pass)
        #expect(frames(scroll)[0].minY == -200, "the content stops at its end")
        #expect(!scroll.scroll(by: CGSize(width: 0, height: -10)), "at its end a scroll is passed on")
        #expect(!scroll.scroll(by: CGSize(width: 30, height: 0)), "a scroll across is not its own")
    }

    @Test func aScrollAcrossMovesAlongItsOwnAxisAndContentThatFitsDoesNotMove() throws {
        let (root, pass) = lay(Scroll(.across) { box(300, 50) }, 100, 100)
        let scroll = try #require(root as? ScrollNode)
        #expect(scroll.scroll(by: CGSize(width: -40, height: 0)))
        root.place(in: pass.view, pass)
        #expect(frames(scroll)[0].minX == -40)
        let fits = try #require(lay(Scroll { box(50, 30) }, 100, 100).root as? ScrollNode)
        #expect(!fits.scroll(by: CGSize(width: 0, height: -10)))
    }

    // "Split: two or more areas with a line between them." Here: even shares, no area under its smallest size.
    @Test func aSplitSharesItsRoomWithALineBetween() {
        let even = lay(
            Split(.across) {
                box(0, 0)
                box(0, 0)
            }, 201, 50
        ).root
        #expect(
            areas(even) == [CGRect(x: 0, y: 0, width: 100, height: 50), CGRect(x: 101, y: 0, width: 100, height: 50)])
        let held = lay(
            Split(.down) {
                box(0, 0).smallest(height: 150)
                box(0, 0)
            }, 50, 201
        ).root
        #expect(areas(held).map(\.height) == [150, 50])
        #expect(held.request.least.height == 151)
    }

    // "Lines sit on whole pixels": every edge of every box lies on the pixel grid, also where a share is no
    // whole number of points.
    @Test func everyBoxLiesOnWholePixels() {
        let row = lay(
            Row(gap: .space0) {
                box(0, 9.3).width(.fill)
                box(0, 10).width(.fill)
                box(0, 10).width(.fill)
            }, 100, 21
        ).root
        #expect(frames(row).map(\.minX) == [0, 33.5, 66.5])
        #expect(frames(row).map(\.maxX) == [33.5, 66.5, 100])
        for frame in frames(row) {
            for edge in [frame.minX, frame.maxX, frame.minY, frame.maxY] { #expect(edge * 2 == (edge * 2).rounded()) }
        }
    }

    // "Leading and trailing, not left and right": a right-to-left language mirrors the layout.
    @Test func aRightToLeftLanguageMirrorsTheLayout() {
        let row = lay(
            Row(gap: .space0) {
                box(10, 10)
                box(20, 10)
            }, 100, 10, mirrored: true
        ).root
        #expect(frames(row).map(\.minX) == [90, 70])
        let column = lay(Column { box(10, 10) }, 100, 10, mirrored: true).root
        #expect(frames(column)[0].minX == 90)
        let grid = lay(
            Grid(columns: 2) {
                box(10, 10)
                box(10, 10)
            }, 100, 10, mirrored: true
        ).root
        #expect(frames(grid).map(\.minX) == [90, 68])
        let split = lay(
            Split {
                box(0, 0)
                box(0, 0)
            }, 201, 10, mirrored: true
        ).root
        #expect(areas(split).map(\.minX) == [101, 0])
    }

    private struct Pair: Part {
        var body: any Part {
            Row(gap: .space0) {
                box(10, 10)
                box(10, 10)
            }
        }
    }

    private struct Wrapped: Part {
        var body: any Part { Pair() }
    }

    // SPEC 3: "Parts form a tree." A part of an app is what its body names.
    @Test func aPartOfAnAppIsBuiltFromItsBody() {
        let root = lay(
            Column {
                Wrapped()
                if true { box(5, 5) }
                for _ in 0..<2 { box(5, 5) }
            }, 100, 100
        ).root
        #expect(root.children.count == 4)
        #expect(root.children[0] is LineNode && root.children[0].children.count == 2)
    }
}

// SPEC section 6 where it shows on a surface, and section 15.

@MainActor @Suite struct PartsOnASurface {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    // "Changes are gathered. Setting ten values in one go causes one redraw, on the next frame."
    @Test func tenChangesInOneGoAreOneLayoutAndOneDraw() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 100))
        let values = (0..<10).map { _ in Value(0) }
        var drawn = 0
        var part = box(50, 10) { _, _ in drawn += 1 }
        for value in values { part = part.follows(value, resizes: true) }
        surface.show(Column { part })
        surface.drawNow()
        let before = surface.counts
        drawn = 0
        for value in values { value.value = 1 }
        #expect(!surface.isDrawn)
        surface.drawNow()
        #expect(surface.counts.layouts - before.layouts == 1 && drawn == 1)
    }

    // "Only watchers redraw. A part redraws when a value it shows has changed, and only that part."
    // "Setting the same value again does nothing. No redraw, no event."
    @Test func onlyThePartThatShowsAValueIsDrawnAgain() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 100))
        let (first, second) = (Value("a"), Value("b"))
        var drawn = [0, 0]
        surface.show(
            Column {
                box(50, 10) { _, _ in drawn[0] += 1 }.follows(first)
                box(50, 10) { _, _ in drawn[1] += 1 }.follows(second)
            })
        surface.drawNow()
        let before = surface.counts
        second.value = "c"
        surface.drawNow()
        #expect(drawn == [1, 2])
        #expect(surface.counts.layouts == before.layouts, "a change of what a part shows is no new layout")
        second.value = "c"
        #expect(surface.isDrawn, "the same value again asks for no draw")
        surface.drawNow()
        #expect(drawn == [1, 2])
    }

    // A part that needs another size is asked again, and what follows it moves.
    @Test func aPartWhoseSizeFollowsAValueIsLaidOutAgain() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 100))
        let height = Value(10.0)
        surface.show(
            Column(gap: .space0) {
                Drawn(size: { _ in CGSize(width: 50, height: height.value) }, draw: { _, _ in })
                    .follows(height, resizes: true)
                box(50, 10)
            })
        surface.drawNow()
        let root = try #require(surface.root)
        #expect(root.children[1].frame.minY == 10)
        height.value = 30
        surface.drawNow()
        #expect(root.children[0].frame.height == 30 && root.children[1].frame.minY == 30)
    }

    // SPEC 15: an area nothing draws on has no layer, so it costs no memory; and no layer is larger than one cell of
    // the grid, whatever a theme's sizes are.
    @Test func anEmptyAreaHasNoLayerAndNoLayerIsLargerThanACell() throws {
        let surface = Surface(look: look, size: CGSize(width: 600, height: 400))
        surface.show(
            Column { box(20, 20) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) } })
        surface.drawNow()
        #expect(surface.tileCount == 1)
        surface.show(Column { Spacer() })
        surface.drawNow()
        #expect(surface.tileCount == 0, "a tree that draws nothing keeps no layer")

        let huge = Data(#"{"format":1,"name":"huge","parent":"dark","base":{"size.row":100000}}"#.utf8)
        let tokens = try TokenSet.bundled().adding(theme: huge)
        let tall = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
        tall.choose(.pinned("huge"))
        let window = Surface(look: tall, size: CGSize(width: 600, height: 400))
        window.show(
            Column {
                box(600, 10) { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) }
                    .height(.fixed(.sizeRow))
            })
        window.drawNow()
        #expect(try #require(window.root).children[0].frame.height == 100_000)
        #expect(window.tileCount == 12, "only the cells of the window have a layer: 3 across, 4 down")
        for layer in window.layers {
            #expect(layer.frame.width <= 256 && layer.frame.height <= 128)
            #expect(window.bounds.contains(layer.frame))
        }
    }

    // SPEC 5: what a scrolled area cuts off is not drawn, and has no layer.
    @Test func whatAScrolledAreaCutsOffIsNotDrawn() throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 300))
        var drawn = [0, 0]
        surface.show(
            Column(gap: .space0) {
                Scroll {
                    box(100, 40) { painter, size in
                        drawn[0] += 1
                        painter.fill(CGRect(origin: .zero, size: size), .accent)
                    }
                    box(100, 400) { painter, size in
                        drawn[1] += 1
                        painter.fill(CGRect(origin: .zero, size: size), .card)
                    }
                }
                .height(.fixed(100))
                Spacer()
            })
        surface.drawNow()
        // One layer, a strip of the area: the window's grid has none under what the strips draw.
        let scroll = try #require(surface.root?.children.first as? ScrollNode)
        #expect(surface.tileCount + (scroll.stripCount ?? 0) == 1 && drawn == [1, 1])
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        #expect(picture.pixel(10, 10) == [0xc6, 0xff, 0x00, 0xff])
        let ground = [look.theme[.bg].red, look.theme[.bg].green, look.theme[.bg].blue, 1].map {
            UInt8(($0 * 255).rounded())
        }
        #expect(picture.pixel(10, 2 * 100 + 10) == ground, "the content shows below its scrolled area")
        // Scrolled past the first part: it is cut off, and it is not drawn.
        #expect(scroll.scroll(by: CGSize(width: 0, height: -60)))
        drawn = [0, 0]
        surface.drawNow()
        #expect(drawn == [0, 1])
    }

    // SPEC 5: "A row that wraps goes on in the next line where its width ends, and is never narrower than its widest part."
    @Test(arguments: [false, true]) func aRowThatWrapsGoesOnInTheNextLine(mirrored: Bool) throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        func show(_ width: Double) throws -> (surface: Surface, row: Node, after: Node) {
            let surface = Surface(look: look, size: CGSize(width: width, height: 300))
            surface.mirrored = mirrored
            let root = Column {
                Row(gap: .space2, wraps: true) {
                    Button("Insert") {}
                    Button("Overwrite") {}
                    Button("Add at the end") {}
                }
                Rule()
            }.build()
            surface.adopt(root)
            surface.layoutSubtreeIfNeeded()
            return (surface, try #require(root.children.first), try #require(root.children.last))
        }
        let gap = look.theme[.space2]
        let wide = try show(900)
        let parts = wide.row.children.map(\.frame)
        let (whole, widest) = (parts.reduce(2 * gap) { $0 + $1.width }, parts.map(\.width).max() ?? 0)
        #expect(Set(parts.map(\.minY)).count == 1 && wide.row.frame.width == whole)
        #expect(abs(wide.row.request.least.width - whole) < 1, "a row that hugs asks for its line")
        // Exactly as wide as the three: one line. A point less: the last one goes on in the next.
        #expect(try show(whole).row.frame.height == parts[0].height)
        let two = try show(whole - 1)
        let boxes = two.row.children.map(\.frame)
        #expect(boxes[0].minY == boxes[1].minY && boxes[2].minY == boxes[0].maxY + gap)
        #expect(mirrored ? boxes[2].maxX == boxes[0].maxX : boxes[2].minX == boxes[0].minX)
        #expect(two.after.frame.minY >= boxes[2].maxY, "what stands under it makes room")
        let three = try show(widest)
        #expect(Set(three.row.children.map(\.frame.minY)).count == 3)
        #expect(three.row.children.allSatisfy { $0.frame.minX >= 0 && $0.frame.maxX <= widest })
        #expect(abs(three.row.narrowest(look.theme) - widest) < 1)
    }
}
