import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Split": "The areas, each with a smallest size, a starting share, and whether it may fold when
// squeezed. The line is `line.thin` wide to look at and `size.target` wide to grab. The pointer shape changes
// over it. Keys: the line can take focus; arrow keys move it by a step, and home and end move it to its
// limits. Pointer: drag to resize; double-click for the default sizes. Spoken: 'splitter between kinds and
// stage, 190 points'."

@MainActor @Suite struct Splits {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// A surface of 401 by 101 points that is one split: 400 points for its two areas and one for the line.
    private func show(
        _ axis: Axis = .across, mirrored: Bool = false, @Parts _ areas: () -> [any Part]
    ) throws -> (surface: Surface, split: SplitNode, line: SplitLineNode) {
        let surface = Surface(look: look, size: CGSize(width: 401, height: 101))
        surface.mirrored = mirrored
        surface.adopt(Split(axis, areas).build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        return (surface, split, try #require(split.lines.first))
    }

    /// Takes the line where it is and moves it to this place along the split. `lets` it go or keeps hold.
    private func drag(_ surface: Surface, _ line: SplitLineNode, to along: Double, lets go: Bool = true) {
        let across = line.frame.width < line.frame.height
        let from = CGPoint(x: line.frame.midX, y: line.frame.midY)
        let to = across ? CGPoint(x: along, y: from.y) : CGPoint(x: from.x, y: along)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: to)
        if go { surface.pointerUp(at: to) }
        surface.layoutSubtreeIfNeeded()
    }

    // One fold arrow stands at the start of a panel's title, in the same spot whether the panel is folded or open.
    // CONTROLS, "Panel": "The fold arrow comes first and never moves." In a column the room of a folded panel goes to
    // the panel under it; the last panel has none under it.
    @Test func aPanelThatFoldsInAColumnKeepsItsTitleWhereItWas() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 602))
        surface.adopt(
            Split(.down) {
                Panel("a") { Text("one") }
                Panel("b") { Text("two") }
                Panel("c") { Text("three") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        let panels = split.holders.compactMap { $0.children.first as? PanelNode }
        let open = panels.map(\.frame)
        let bar = look.theme[.sizeHead]
        // The middle one: its title stays, the panel over it is as it was, the one under it has the room.
        panels[1].set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(panels[0].frame == open[0] && panels[1].frame.minY == open[1].minY)
        #expect(Double(split.holders[1].frame.height) == bar)
        #expect(abs(panels[2].frame.minY - (open[1].minY + bar + 1)) < 0.01 && panels[2].frame.maxY == open[2].maxY)
        // The line under it moves the panels round it.
        surface.focus(split.lines[1])
        #expect(surface.keyPressed(.up))
        surface.layoutSubtreeIfNeeded()
        #expect(panels[1].frame.minY < open[1].minY && panels[0].frame.height < open[0].height)
        let moved = panels.map(\.frame)
        // Open again, it has the room it had.
        panels[1].set(folded: false)
        surface.layoutSubtreeIfNeeded()
        #expect(panels[1].frame.minY == moved[1].minY && abs(panels[1].frame.height - open[1].height) < 0.01)
        // The last one: nothing is under it, so it keeps its room and its title stays.
        let before = panels.map(\.frame)
        panels[2].set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(panels.map(\.frame.minY) == before.map(\.minY) && split.holders[2].frame == before[2])
        // The line over it gives that room to the panel over it, down to the title bar.
        surface.focus(split.lines[1])
        #expect(surface.keyPressed(.end))
        surface.layoutSubtreeIfNeeded()
        #expect(Double(split.holders[2].frame.height) == bar && panels[1].frame.height > before[1].height)
    }

    // The same where the last panel is open at its smallest size, more than its share would give it, as the sample
    // `panels` has it: folded, it keeps the room it had, and its arrow stays.
    @Test func aLastPanelAtItsSmallestSizeKeepsItsTitleWhereItWasWhenItFolds() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 451))
        surface.adopt(
            Split(.down) {
                Panel("frame") { Text("one") }
                Panel("levels") { Spacer().height(.fixed(280)) }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        let panels = split.holders.compactMap { $0.children.first as? PanelNode }
        let open = panels.map(\.frame)
        // The panel's smallest size, not its share of a half, gives it its room.
        try #require(panels.count == 2)
        #expect(open[1].height > 451.0 / 2)
        panels[1].set(folded: true)
        surface.layoutSubtreeIfNeeded()
        #expect(panels.map(\.frame.minY) == open.map(\.minY))
        #expect(panels[0].frame == open[0])
        panels[1].set(folded: false)
        surface.layoutSubtreeIfNeeded()
        #expect(panels.map(\.frame) == open)
    }

    // SPEC 8: "drag the line between two panels, or focus it and use the arrow keys". The line under a
    // folded panel moves the panels round it by as much as the pointer moves, and home takes the panel over
    // it to its smallest size.
    @Test func theLineUnderAFoldedPanelMovesWithThePointer() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 602))
        surface.adopt(
            Split(.down) {
                Panel("a") { Text("one") }
                Panel("b") { Text("two") }
                Panel("c") { Text("three") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        let panels = split.holders.compactMap { $0.children.first as? PanelNode }
        panels[1].set(folded: true)
        surface.layoutSubtreeIfNeeded()
        let (over, under) = (panels[0].frame.height, panels[2].frame.height)
        drag(surface, split.lines[1], to: split.lines[1].frame.midY + 10)
        #expect(abs(panels[0].frame.height - (over + 10)) < 0.01 && abs(panels[2].frame.height - (under - 10)) < 0.01)
        surface.focus(split.lines[1])
        #expect(surface.keyPressed(.home))
        surface.layoutSubtreeIfNeeded()
        #expect(abs(panels[0].frame.height - split.holders[0].least) < 0.01 && split.holders[0].least < over)
    }

    private func bytes(_ token: Token<Color>) -> [UInt8] {
        let color = look.theme[token]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    @Test func theLineIsThinToLookAtAndATargetWideToGrab() throws {
        let (surface, split, line) = try show {
            Area("kinds", share: 1) {}
            Area("stage", share: 3) {}
        }
        // "A starting share": a quarter and three quarters of the room.
        #expect(split.lengths == [100, 300])
        #expect(split.holders.map(\.frame.minX) == [0, 101])
        #expect(Double(line.frame.width) == look.theme[.sizeTarget] && line.frame.midX == 100.5)
        #expect(line.frame.height == 101)
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        #expect(picture.pixel(201, 100) == bytes(.line))
        #expect(picture.pixel(197, 100) != bytes(.line) && picture.pixel(205, 100) != bytes(.line))
        // "The pointer shape changes over it."
        #expect(line.pointer == .sideways)
        let (_, _, level) = try show(.down) {
            Area("viewer") {}
            Area("timeline") {}
        }
        #expect(level.pointer == .upAndDown && level.frame.midY == 50.5 && level.frame.width == 401)
    }

    // The areas end on whole pixels, as every part does, and the line fills the room between them. It lay up to half a pixel
    // beside it: soft over three pixels instead of two sharp ones.
    @Test(arguments: [Axis.across, .down], [false, true]) func theLineLiesOnWholePixelsBetweenItsAreas(
        axis: Axis, mirrored: Bool
    ) throws {
        let (surface, split, line) = try show(axis, mirrored: mirrored) {
            Area("one", share: 0.37) { Text("one") }
            Area("two", share: 0.63) { Text("two") }
        }
        for more in stride(from: 0.0, to: 40, by: 1) {
            surface.setFrameSize(CGSize(width: 401 + more, height: 101 + more))
            surface.layoutSubtreeIfNeeded()
            let (rule, areas) = (line.rule, split.holders.map(\.frame))
            for edge in [rule.minX, rule.maxX, rule.minY, rule.maxY] {
                #expect(edge * surface.scale == (edge * surface.scale).rounded(), "\(rule)")
            }
            let (first, last) = mirrored && axis == .across ? (areas[1], areas[0]) : (areas[0], areas[1])
            if axis == .across {
                #expect(rule.minX == first.maxX && rule.maxX == last.minX)
            } else {
                #expect(rule.minY == first.maxY && rule.maxY == last.minY)
            }
        }
    }

    @Test func aDragMovesTheLineAsFarAsTheSmallestSizesAllow() throws {
        let (surface, split, line) = try show {
            Area("kinds", smallest: 100) {}
            Area("stage", smallest: 100) {}
        }
        #expect(split.lengths == [200, 200])
        drag(surface, line, to: 150.5)
        #expect(split.lengths == [150, 250] && surface.focused === line)
        drag(surface, line, to: 30)
        #expect(split.lengths == [100, 300])
        drag(surface, line, to: 390)
        #expect(split.lengths == [300, 100])
        // Escape while the line is held puts it back where it was taken.
        drag(surface, line, to: 250.5, lets: false)
        #expect(split.lengths == [250, 150])
        #expect(surface.keyPressed(.escape))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [300, 100])
        surface.pointerUp(at: CGPoint(x: 250.5, y: 50))
        // A window that grows gives each area its part of the new room.
        surface.setFrameSize(CGSize(width: 801, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [600, 200])
    }

    @Test func anAreaThatMayFoldDoesSoWhenItIsSqueezedAndDoesNoWorkThen() throws {
        let (surface, split, line) = try show {
            Area("kinds", smallest: 100, folds: true) { Button("add") {} }
            Area("stage") { Button("play") {} }
        }
        let kinds = split.holders[0]
        drag(surface, line, to: 60.5)
        #expect(split.lengths == [100, 300] && !kinds.isFolded)
        // Past half its smallest size it folds: its parts are let go of.
        drag(surface, line, to: 40.5)
        #expect(split.lengths == [0, 400] && kinds.isFolded && kinds.children.isEmpty)
        // The line stays where it can be taken, and tab goes to what shows only.
        #expect(line.frame.minX == 0 && line.frame.width > look.theme[.sizeTarget] / 2)
        #expect(surface.focused === line)
        surface.keyPressed(.tab)
        #expect((surface.focused as? ButtonNode) != nil)
        surface.keyPressed(.tab)
        #expect(surface.focused === line)
        // Dragged back, the area is there again at its smallest size.
        drag(surface, line, to: 60.5)
        #expect(split.lengths == [100, 300] && kinds.children.count == 1)
        // In reading order the line comes between its areas.
        surface.focus(kinds.children.first?.children.first)
        #expect((surface.focused as? ButtonNode) != nil)
        surface.keyPressed(.tab)
        #expect(surface.focused === line)
    }

    @Test func aWindowThatGetsTooSmallFoldsTheAreaAndOneWithRoomBringsItBack() throws {
        let (surface, split, _) = try show {
            Area("kinds", smallest: 150, folds: true) { Button("add") {} }
            Area("stage", smallest: 200) {}
        }
        // An area that folds asks the window for no room: the stage's 200 points and the line.
        #expect(split.request.least.width == 201 && split.lengths == [200, 200])
        surface.focus(split.holders[0].children.first?.children.first)
        #expect(surface.focused != nil)
        surface.setFrameSize(CGSize(width: 301, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [0, 300] && split.holders[0].isFolded)
        // The focus is never on a part that does not show.
        #expect(surface.focused == nil)
        surface.setFrameSize(CGSize(width: 401, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [200, 200] && !split.holders[0].isFolded)
    }

    // SPEC 5: an area has a share of the room beside the others. One the window had no room for has the share it
    // had when it comes back, also when a panel beside it was folded meanwhile.
    @Test func anAreaThatWasSqueezedKeepsItsShareWhenAPanelFolds() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 602))
        surface.adopt(
            Split(.down) {
                Area("a", smallest: 100) { Text("one") }
                Panel("b", smallest: 100) { Text("two") }
                Area("c", smallest: 100, folds: true) { Text("three") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        #expect(split.lengths == [200, 200, 200])
        surface.setFrameSize(CGSize(width: 300, height: 252))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [125, 125, 0])
        let panel = try #require(split.holders[1].children.first as? PanelNode)
        panel.set(folded: true)
        surface.layoutSubtreeIfNeeded()
        surface.setFrameSize(CGSize(width: 300, height: 602))
        surface.layoutSubtreeIfNeeded()
        panel.set(folded: false)
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths.map { ($0 * 100).rounded() / 100 } == [200, 200, 200])
    }

    // The same in a window so low that every panel is at its smallest size, not at its share: a fold and an unfold there
    // take no share, and the title of the panel that folds does not move.
    @Test func aFoldInALowWindowKeepsTheSharesOfTheTallOne() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 601))
        surface.adopt(
            Split(.down) {
                Panel("a", smallest: 100) { Text("one") }
                Panel("b", smallest: 100) { Text("two") }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        let panels = split.holders.compactMap { $0.children.first as? PanelNode }
        split.set(line: 0, before: 450)
        func low(_ height: Double) {
            surface.setFrameSize(CGSize(width: 300, height: height))
            surface.layoutSubtreeIfNeeded()
        }
        for (panel, height) in [(0, 211.0), (1, 211), (0, 281), (1, 281)] {
            low(height)
            let titles = panels.map(\.frame.minY)
            panels[panel].set(folded: true)
            surface.layoutSubtreeIfNeeded()
            #expect(panels[panel].frame.minY == titles[panel], "panel \(panel) at \(height)")
            low(height - 60)
            low(height)
            panels[panel].set(folded: false)
            surface.layoutSubtreeIfNeeded()
            #expect(panels.map(\.frame.minY) == titles, "panel \(panel) at \(height)")
            low(601)
            #expect(split.lengths == [450, 150], "panel \(panel) at \(height)")
        }
    }

    // The same for a third area when a line beside it is moved while it is at its smallest size.
    @Test func anAreaAtItsSmallestSizeKeepsItsShareWhenALineIsMoved() throws {
        let (surface, split, line) = try show {
            Area("a", share: 2, smallest: 50) {}
            Area("b", share: 2, smallest: 50) {}
            Area("c", smallest: 100) {}
        }
        surface.setFrameSize(CGSize(width: 302, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [100, 100, 100])
        drag(surface, line, to: 120.5)
        #expect(split.lengths == [120, 80, 100])
        surface.setFrameSize(CGSize(width: 1002, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths.map { ($0 * 100).rounded() / 100 } == [480, 320, 200])
    }

    // The same when the line between two other areas is moved meanwhile: the two share what they had together. The
    // user folded nothing away, so what a workspace keeps of it has no area with a share of nothing.
    @Test func anAreaThatWasSqueezedKeepsItsShareWhenALineIsMoved() throws {
        let (surface, split, line) = try show {
            Area("a", smallest: 50) {}
            Area("b", smallest: 50) {}
            Area("c", smallest: 100, folds: true) {}
        }
        var told: [Double] = []
        split.moved = { lengths, _ in told = lengths }
        surface.setFrameSize(CGSize(width: 182, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [90, 90, 0])
        drag(surface, line, to: 120.5)
        #expect(split.lengths == [120, 60, 0] && told == [120, 60, 90])
        surface.setFrameSize(CGSize(width: 542, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [240, 120, 180])
    }

    @Test func arrowKeysMoveTheLineByAStepAndHomeAndEndToItsLimits() throws {
        let (surface, split, line) = try show {
            Area("kinds", smallest: 100, folds: true) {}
            Area("stage", smallest: 100) {}
        }
        let step = look.theme[.space4]
        func lengths() -> [Double] {
            surface.layoutSubtreeIfNeeded()
            return split.lengths
        }
        surface.focus(line)
        #expect(surface.keyPressed(.right) && lengths() == [200 + step, 200 - step])
        #expect(surface.keyPressed(.left) && surface.keyPressed(.left) && lengths() == [200 - step, 200 + step])
        // Up and down belong to a split whose areas lie above each other.
        #expect(!surface.keyPressed(.down) && lengths() == [200 - step, 200 + step])
        // Home: as far to the start as it goes, which folds an area that may fold. One step back unfolds it.
        #expect(surface.keyPressed(.home) && lengths() == [0, 400] && split.holders[0].isFolded)
        #expect(surface.keyPressed(.right) && lengths() == [100, 300] && !split.holders[0].isFolded)
        // At an area's smallest size one more step folds it.
        #expect(surface.keyPressed(.left) && lengths() == [0, 400])
        // End: the stage does not fold, so the line stops at its smallest size.
        #expect(surface.keyPressed(.end) && lengths() == [300, 100])
        #expect(surface.keyPressed(.right) && lengths() == [300, 100])
        let (below, rows, level) = try show(.down) {
            Area("viewer") {}
            Area("timeline") {}
        }
        below.focus(level)
        #expect(below.keyPressed(.down))
        below.layoutSubtreeIfNeeded()
        #expect(rows.lengths == [50 + step, 50 - step])
        // Read from the right, the first area stands at the right: the arrow still moves the line its way.
        let (right, mirrored, edge) = try show(mirrored: true) {
            Area("kinds") {}
            Area("stage") {}
        }
        #expect(mirrored.holders[0].frame.minX == 201)
        right.focus(edge)
        #expect(right.keyPressed(.right))
        right.layoutSubtreeIfNeeded()
        #expect(mirrored.lengths == [200 - step, 200 + step])
        drag(right, edge, to: 100.5)
        #expect(mirrored.lengths == [300, 100])
    }

    // Editor's finding 172: an area that starts no longer than its content, until the user moves a line of its split.
    @Test func anAreaThatHugsIsNoLongerThanItsPartsWant() throws {
        let tall = Value(40.0)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 601))
        surface.adopt(
            Split(.down) {
                Area("viewer", share: 1) {}
                Area("timeline", share: 1, hugs: true) { Scroll { Switcher(tall) { box(100, $0) } } }
            }.build())
        let split = try #require(surface.root as? SplitNode)
        func lengths(_ wanted: Double? = nil) -> [Double] {
            if let wanted { tall.value = wanted }
            surface.layoutSubtreeIfNeeded()
            return split.lengths
        }
        #expect(lengths() == [560, 40])
        #expect(lengths(90) == [510, 90])
        // It does not shrink again: going to a view with less moves nothing.
        #expect(lengths(20) == [510, 90])
        // No longer than its share.
        #expect(lengths(500) == [300, 300])
        surface.setFrameSize(CGSize(width: 300, height: 1401))
        #expect(lengths() == [900, 500])
        surface.setFrameSize(CGSize(width: 300, height: 601))
        // Once the user moved the line it has the length they gave it, whatever its parts want.
        var told: [Set<Int>] = []
        split.moved = { told.append($1) }
        _ = lengths(40)
        let line = try #require(split.lines.first)
        drag(surface, line, to: 200.5)
        #expect(split.lengths == [200, 400])
        #expect(lengths(60) == [200, 400])
        // A double-click gives the start back, and with it the rule: from what the parts want now.
        let middle = CGPoint(x: line.frame.midX, y: line.frame.midY)
        surface.pointerDown(at: middle, clicks: 2)
        surface.pointerUp(at: middle)
        #expect(lengths() == [540, 60])
        #expect(told.first == [] && told.last == [1])
    }

    // Editor's finding 184: what the parts wanted in a wider window leaves no empty room in a narrower one. A split the
    // user moved keeps the lengths they gave it.
    @Test func anAreaThatHugsIsMeasuredAnewAtAnotherWidth() throws {
        let extra = Value(0.0)
        let surface = Surface(look: look, size: CGSize(width: 400, height: 601))
        surface.adopt(
            Split(.down) {
                Area("viewer", hugs: true) {
                    Column(gap: .space0) {
                        Rule().width(.fill).shape(Value(CGSize(width: 2, height: 1)))
                        Switcher(extra) { box(10, $0) }
                    }.width(.fill)
                }
                Area("scopes") {}
            }.build())
        let split = try #require(surface.root as? SplitNode)
        func lengths(width: Double) -> [Double] {
            surface.setFrameSize(CGSize(width: width, height: 601))
            surface.layoutSubtreeIfNeeded()
            return split.lengths
        }
        #expect(lengths(width: 400) == [200, 400])
        #expect(lengths(width: 300) == [150, 450])
        #expect(lengths(width: 500) == [250, 350])
        // At one width it grows with its parts, and what they do makes it no shorter.
        extra.value = 30
        #expect(lengths(width: 500) == [280, 320])
        extra.value = 0
        #expect(lengths(width: 500) == [280, 320])
        #expect(lengths(width: 300) == [150, 450])
        drag(surface, try #require(split.lines.first), to: 200.5)
        #expect(split.lengths == [200, 400])
        surface.setFrameSize(CGSize(width: 260, height: 601))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [200, 400])
    }

    // Where every area hugs, somebody has to take the room; and an area of the split that nobody touched stays as long as
    // it is when another line is moved.
    @Test func areasThatHugShareTheRoomWhereNoOtherTakesIt() throws {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 602))
        surface.adopt(
            Split(.down) {
                Area("a", hugs: true) { box(100, 40) }
                Area("b", hugs: true) { box(100, 40) }
                Area("c", hugs: true) { box(100, 40) }
            }.build())
        surface.layoutSubtreeIfNeeded()
        #expect((surface.root as? SplitNode)?.lengths == [200, 200, 200])
        let other = Surface(look: look, size: CGSize(width: 300, height: 602))
        other.adopt(
            Split(.down) {
                Area("a") {}
                Area("b") {}
                Area("c", hugs: true) { box(100, 40) }
            }.build())
        other.layoutSubtreeIfNeeded()
        let split = try #require(other.root as? SplitNode)
        #expect(split.lengths == [280, 280, 40])
        drag(other, try #require(split.lines.first), to: 180.5)
        #expect(split.lengths == [180, 380, 40])
    }

    // Finding 176: the least length of an area as a token of the app's, which grows with the text.
    @Test func theLeastLengthOfAnAreaMayBeAToken() throws {
        let (surface, split, _) = try show {
            Area("a", share: 9) {}
            Area("b", smallest: .sizeBar) {}
        }
        surface.setFrameSize(CGSize(width: 101, height: 101))
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [70, 30])
        look.textScale = 1.3
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [61, 39])
        look.textScale = 1
    }

    @Test func aDoubleClickGivesTheDefaultSizesBack() throws {
        let (surface, split, line) = try show {
            Area("kinds", share: 1, smallest: 50, folds: true) {}
            Area("stage", share: 3) {}
        }
        drag(surface, line, to: 10)
        #expect(split.lengths == [0, 400])
        let middle = CGPoint(x: line.frame.midX, y: line.frame.midY)
        surface.pointerDown(at: middle, clicks: 2)
        surface.pointerUp(at: middle)
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths == [100, 300] && !split.holders[0].isFolded)
    }

    @Test func aScreenReaderIsToldWhatTheLineLiesBetweenAndWhereItIs() throws {
        let (surface, split, line) = try show {
            Area("kinds", smallest: 100) {}
            Area("stage", smallest: 100) {}
        }
        drag(surface, line, to: 190.5)
        let item = try #require(line.items.first)
        #expect(item.name == "Between kinds and stage" && item.value == "190 points")
        guard case .splitter(let now, let range) = item.role else {
            Issue.record("the line is no splitter")
            return
        }
        #expect(now == 190 && range == 100...300 && item.press == nil)
        // A screen reader's "increase" is one step of the keyboard.
        item.adjust?(1)
        surface.layoutSubtreeIfNeeded()
        #expect(split.lengths[0] == 190 + look.theme[.space4])
        // Parts that are given no name are told by their place.
        let (_, _, plain) = try show {
            Rule()
            Rule()
        }
        #expect(plain.items.first?.name == "Between area 1 and area 2")
    }

    // The line's grab box lies over the edges of its areas. A scroll bar there is still taken.
    @Test func aScrollBarUnderTheLinesGrabBoxIsStillDragged() throws {
        look.barsAlwaysShow = true
        let (surface, split, line) = try show {
            Area("list") { Scroll { for row in 1...20 { Button("row \(row)") {} } }.width(.fill) }
            Area("stage") {}
        }
        func find(_ node: Node) -> ScrollNode? { node as? ScrollNode ?? node.children.lazy.compactMap(find).first }
        let scroll = try #require(find(split))
        let thumb = scroll.bar.thumb
        let on = CGPoint(x: thumb.midX, y: thumb.midY)
        #expect(line.frame.contains(on))
        surface.pointerDown(at: on)
        surface.pointerDragged(to: CGPoint(x: on.x, y: on.y + 10))
        surface.pointerUp(at: CGPoint(x: on.x, y: on.y + 10))
        surface.layoutSubtreeIfNeeded()
        #expect(scroll.offset > 0 && split.lengths == [200, 200])
        // Beside the thumb the line is taken.
        drag(surface, line, to: 150.5)
        #expect(split.lengths == [150, 250])
    }

    // SPEC 5: "In a row a part that wraps is measured at the width the row then gives it." CONTROLS, Split: "the
    // areas, each with a smallest size, a starting share." An area whose share is under its smallest length
    // has that length, whatever text wraps inside it: a sentence that comes, as when a panel unfolds, widens
    // no column.
    @Test func aTextThatWrapsInAnAreaIsWrappedAtTheWidthTheAreaGets() throws {
        let long = Value("")
        let surface = Surface(look: look, size: CGSize(width: 720, height: 300))
        surface.adopt(
            Split {
                Area("side", smallest: 190) { Text(long, lines: .wrap, verbatim: true) }
                Area("stage", share: 3) { Rule() }
                Rule()
            }
            .build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        #expect(split.holders.first?.frame.width == 190)
        long.value = "Dark, light and the two of more contrast."
        surface.layoutSubtreeIfNeeded()
        #expect(split.holders.first?.frame.width == 190)
    }

    // CONTROLS, "Split": "Beside a panel's title bar it is as wide as it looks: all of the bar is the bar's." A folded
    // panel between two lines is unfolded at any height of its title.
    @Test func aTitleBarBesideALineTakesItsOwnClicks() throws {
        for at in [0.5, 2, 14, 25, 27.5] {
            let surface = Surface(look: look, size: CGSize(width: 300, height: 602))
            surface.adopt(
                Split(.down) {
                    Panel("a") { Text("one") }
                    Panel("b") { Text("two") }
                    Panel("c") { Text("three") }
                }.build())
            surface.layoutSubtreeIfNeeded()
            let split = try #require(surface.root as? SplitNode)
            let panels = split.holders.compactMap { $0.children.first as? PanelNode }
            panels[1].set(folded: true)
            surface.layoutSubtreeIfNeeded()
            let bar = panels[1].bar.frame
            #expect(bar.height == 28)
            let point = CGPoint(x: bar.minX + 12, y: bar.minY + at)
            surface.pointerDown(at: point)
            surface.pointerUp(at: point)
            #expect(!panels[1].isFolded, "\(at) points under its top")
            // Beside the content over it, the line is as wide to grab as before.
            #expect(surface.control(at: CGPoint(x: 100, y: split.lines[0].rule.minY - 11)) === split.lines[0])
            #expect(surface.control(at: CGPoint(x: 100, y: split.lines[0].rule.midY)) === split.lines[0])
        }
    }

    // The same for a line that stands beside two panels.
    @Test func theArrowOfAPanelBesideAnUprightLineIsItsOwn() throws {
        let (surface, split, line) = try show {
            Panel("a") { Text("one") }
            Panel("b") { Text("two") }
        }
        let panel = try #require(split.holders[1].children.first as? PanelNode)
        #expect(surface.control(at: CGPoint(x: panel.frame.minX + 3, y: 14)) === panel.bar)
        #expect(surface.control(at: CGPoint(x: panel.frame.minX + 3, y: 60)) === line)
    }
}
