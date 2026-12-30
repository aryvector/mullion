import AppKit
import Testing

@testable import Mullion

// SPEC 11, "Drawing your own part": the five questions, the rules for custom parts, trackpad gestures as
// input, and a hosted view of the system's. In the test's own process, with no window on screen.

/// What a strip of the tests was asked and told.
@MainActor final class StripLog {
    var areas: [CGRect] = []
    var inputs: [String] = []
    var pressed = 0
    /// The keys held at each press, drag and scroll.
    var held: [Key.Held] = []
    var readers = 0
}

/// A strip of two clips with a playhead: the custom part the tests ask their questions of.
struct Strip: CustomPart {
    let log: StripLog
    let level: Value<Double>
    let time: Value<Double>
    var takes = true

    func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }

    func draw(_ painter: Painter, in size: CGSize) {
        log.areas.append(painter.area)
        painter.fill(CGRect(origin: .zero, size: size), .card)
    }

    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        switch input {
        // One that took these could not be left by the keyboard.
        case .key(.tab), .key(Key.tab.holding(.shift)): return false
        case .key(let key): log.inputs.append("key \(key == .left ? "left" : "other")")
        case .press(let point, let clicks, let held):
            log.inputs.append("press \(Int(point.x)) \(Int(point.y)) \(clicks)")
            log.held.append(held)
        case .drag(let point, let held):
            log.inputs.append("drag \(Int(point.x))")
            log.held.append(held)
        case .release(let point): log.inputs.append("release \(Int(point.x))")
        case .cancel: log.inputs.append("cancel")
        case .scroll(let distance, let phase, let momentum, let held):
            log.inputs.append("scroll \(Int(distance.height)) \(phase) \(momentum)")
            log.held.append(held)
        case .magnify(let amount, let point, let phase):
            log.inputs.append("magnify \(amount) \(Int(point.x)) \(phase)")
        case .smartMagnify(let point): log.inputs.append("smart \(Int(point.x))")
        case .swipe(let way): log.inputs.append("swipe \(way)")
        case .menu(let point):
            log.inputs.append("menu \(Int(point.x)) \(Int(point.y))")
            level.value = Double(point.x)
        }
        return takes
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        log.readers += 1
        return ReaderItem(
            name: "strip", value: "2 clips",
            items: [
                ReaderItem(
                    .button, name: "intro", value: "4 seconds", hint: "The first clip.",
                    box: CGRect(x: 0, y: 0, width: 50, height: size.height)
                ) { [log] in log.pressed += 1 },
                ReaderItem(.button, name: "middle", box: CGRect(x: 50, y: 0, width: 150, height: size.height)),
            ])
    }

    var follows: [Follow] { [Follow(level) { size, _ in CGRect(x: 0, y: 0, width: 10, height: size.height) }] }

    var movers: [Mover] {
        [
            Mover(
                time, box: { time, size, _ in CGRect(x: time, y: 0, width: 2, height: size.height) },
                draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
        ]
    }

    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
}

@MainActor @Suite struct CustomParts {
    let look: Look
    let log = StripLog()
    let level = Value(0.0)
    let time = Value(20.0)

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func shown(takes: Bool = true, in part: (Strip) -> any Part = { $0 }) throws -> (Surface, CustomNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        let strip = part(Strip(log: log, level: level, time: time, takes: takes))
        // The root of a surface fills it: the strip stands in a column, as big as it asks to be.
        surface.show(Column(gap: .space0) { strip })
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(surface.root.flatMap(find)))
    }

    // A menu is for what was clicked, as in a list: the part is told before the menu reads its commands. The menu may be
    // that of a part around it. A menu opened by a key is for what is selected.
    @Test(arguments: [true, false]) func aRightClickIsToldToAPartBeforeItsMenuOpens(isAround: Bool) throws {
        let isOn = level.map { $0 > 50 }
        let (surface, node) = try shown { strip in
            isAround ? Column(gap: .space0) { strip }.menu(Menu(["clip.delete"])) : strip.menu(Menu(["clip.delete"]))
        }
        surface.commands = CommandBook { [Command("clip.delete", name: "Delete", when: isOn) {}] }
        surface.menuAsked(at: CGPoint(x: 70, y: 10))
        #expect(log.inputs == ["menu 70 10"])
        surface.layoutSubtreeIfNeeded()
        #expect((surface.overlay as? MenuStack)?.menus.first?.items.map(\.isOff) == [false])
        surface.closeMenu()
        surface.focus(node)
        #expect(surface.menuAskedByKey() && surface.overlay is MenuStack)
        #expect(log.inputs == ["menu 70 10"])
    }

    @Test func aRightClickWhereNoMenuOpensIsNotTold() throws {
        let (surface, _) = try shown()
        surface.menuAsked(at: CGPoint(x: 70, y: 10))
        #expect(log.inputs.isEmpty && surface.overlay == nil)
    }

    // "How big do you want to be? A size, given the room on offer."
    @Test func aCustomPartIsAsBigAsItAsksToBe() throws {
        let (_, node) = try shown()
        #expect(node.frame == CGRect(x: 0, y: 0, width: 200, height: 40))
    }

    /// A part half as wide as the room it is offered, which notes every room.
    struct Half: CustomPart {
        final class Rooms { var all: [CGSize] = [] }
        let rooms: Rooms
        func size(in room: CGSize, _ theme: Theme) -> CGSize {
            rooms.all.append(room)
            return CGSize(width: room.width.isFinite ? room.width / 2 : 10, height: 20)
        }
        func draw(_ painter: Painter, in size: CGSize) {}
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "half") }
    }

    // "A size, given the room on offer": the width the part can have where it stands, in the window, inside the
    // space round it, and under a width it was given. A side that is not known yet, the height, is without end.
    @Test func aCustomPartIsToldTheWidthItIsOffered() throws {
        let padding = look.theme[.space6]
        let cases: [(name: String, part: (Half) -> any Part, width: Double)] = [
            ("in the window", { $0 }, 300), ("with space round it", { $0.padding(.space6) }, 300 - 2 * padding),
            ("of a fixed width", { half in Column { half }.width(.fixed(120)) }, 120),
        ]
        for (name, part, width) in cases {
            let rooms = Half.Rooms()
            let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
            surface.show(Column(gap: .space0) { part(Half(rooms: rooms)) })
            surface.drawNow()
            #expect(rooms.all.last == CGSize(width: width, height: .infinity), "\(name)")
            #expect((find(CustomNode.self, in: surface.root)?.frame.width).map(Double.init) == width / 2, "\(name)")
        }
    }

    // "Draw only when asked. A part says 'this area changed' and Mullion asks it to draw that area on the next
    // frame. A part never draws on its own schedule." "Draw only what is asked. The painter gives the area that
    // needs drawing."
    @Test func aChangeDrawsTheAreaThePartNamedOnTheNextFrameAndNoOther() throws {
        let (surface, node) = try shown()
        #expect(node.drawCount == 1)
        level.value = 0.5
        // Nothing is drawn where the value is set: the frame draws.
        #expect(node.drawCount == 1)
        surface.drawNow()
        #expect(node.drawCount == 2)
        #expect(log.areas.last == CGRect(x: 0, y: 0, width: 10, height: 40))
        // A frame in which nothing changed draws nothing.
        surface.drawNow()
        #expect(node.drawCount == 2)
    }

    // "The painter gives the area that needs drawing": in a picture of the window, which draws all of it, that
    // is the whole part, not more.
    @Test func aPictureAsksThePartForItsWholeBoxAndNoMore() throws {
        let (surface, _) = try shown()
        _ = try #require(surface.picture())
        #expect(log.areas.last == CGRect(x: 0, y: 0, width: 200, height: 40))
    }

    // "Things that move sit on their own layer. A playhead crossing a timeline moves one layer. The clips
    // under it are not drawn again."
    @Test func whatMovesOverAPartMovesItsLayerAndDrawsNothing() throws {
        let (surface, node) = try shown()
        let holder = try #require(surface.lifted.sublayers?.last)
        let layer = try #require(holder.sublayers?.first)
        layer.displayIfNeeded()
        #expect(layer.frame == CGRect(x: 20, y: 0, width: 2, height: 40))
        let (parts, movers, layers) = (node.drawCount, node.moverDrawCount, surface.counts.draws)
        #expect(movers == 1)
        time.value = 120
        surface.drawNow()
        layer.displayIfNeeded()
        #expect(layer.frame == CGRect(x: 120, y: 0, width: 2, height: 40))
        #expect(node.drawCount == parts)
        #expect(node.moverDrawCount == movers)
        #expect(surface.counts.draws == layers)
        #expect(surface.isDrawn)
    }

    // A picture holds what is on the layers too: the mover is drawn with its part, where it stands.
    @Test func aPictureShowsWhatMovesWhereItStands() throws {
        let (surface, _) = try shown()
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        #expect(picture.pixel(41, 20) == look.theme[.accent].pixel)
        #expect(picture.pixel(20, 20) == look.theme[.card].pixel)
    }

    /// A part that draws a line, a filled path and a box moved and made twice as large.
    struct Marks: CustomPart {
        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 60) }
        func draw(_ painter: Painter, in size: CGSize) {
            painter.line(from: CGPoint(x: 0, y: 5), to: CGPoint(x: 100, y: 5), .accent, width: .lineFocus)
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: 0, y: 10), CGPoint(x: 20, y: 10), CGPoint(x: 0, y: 30)])
            path.closeSubpath()
            painter.path(path, fill: .bad)
            painter.moved(by: CGPoint(x: 50, y: 0), scale: 2) {
                painter.fill(CGRect(x: 0, y: 20, width: 10, height: 5), .warn)
            }
        }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "marks") }
    }

    // SPEC 11: the painter "offers: filled and outlined boxes, lines, paths, text, pictures, clipping", and
    // moving: each call lands where it was asked, in a right-to-left window too, where the part is not turned.
    @Test(arguments: [false, true]) func aLineAPathAndAMovedBoxLandWhereTheyWereAsked(mirrored: Bool) throws {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 60))
        surface.mirrored = mirrored
        surface.show(Column(gap: .space0) { Marks() })
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        #expect(picture.pixel(100, 10) == look.theme[.accent].pixel, "the line")
        #expect(picture.pixel(6, 24) == look.theme[.bad].pixel, "inside the path")
        #expect(picture.pixel(36, 56) != look.theme[.bad].pixel, "outside the path")
        // Moved by 50 and twice as large: from 50 to 70 across, 40 to 50 down.
        #expect(picture.pixel(2 * 60, 2 * 45) == look.theme[.warn].pixel, "the moved box")
        #expect(
            picture.pixel(2 * 75, 2 * 45) != look.theme[.warn].pixel
                && picture.pixel(2 * 5, 2 * 45) != look.theme[.warn].pixel)
    }

    /// A part that draws an outline, a line of text, a picture and a box that is cut to another.
    struct MoreMarks: CustomPart {
        static let word = CGPoint(x: 5, y: 30)
        let image: CGImage
        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 60) }
        func draw(_ painter: Painter, in size: CGSize) {
            painter.outline(CGRect(x: 0, y: 0, width: 40, height: 20), .accent, width: .lineFocus)
            painter.picture(image, in: CGRect(x: 50, y: 0, width: 20, height: 20))
            painter.clipped(to: CGRect(x: 80, y: 10, width: 10, height: 10)) {
                painter.fill(CGRect(x: 75, y: 0, width: 25, height: 30), .bad)
            }
            painter.text("HH", at: Self.word)
        }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "more marks") }
    }

    // The rest of what the painter "offers": "outlined boxes", "text, pictures, clipping".
    @Test(arguments: [false, true]) func anOutlineATextAPictureAndACutBoxLandWhereTheyWereAsked(
        mirrored: Bool
    ) throws {
        // A picture twice as wide as high, red all over.
        let red: [UInt8] = [255, 0, 0, 255]
        let image = try #require(solid(red, width: 40, height: 20))
        let surface = Surface(look: look, size: CGSize(width: 100, height: 60))
        surface.mirrored = mirrored
        surface.show(Column(gap: .space0) { MoreMarks(image: image) })
        let drawn = try #require(surface.picture())
        let picture = try #require(Picture(drawn))
        func at(_ x: Double, _ y: Double) -> [UInt8] { picture.pixel(Int(x * 2), Int(y * 2)) }
        let (ground, accent, bad) = (look.theme[.bg].pixel, look.theme[.accent].pixel, look.theme[.bad].pixel)
        // The outline is `line.focus` (2) wide, inside its box, and leaves the middle.
        for edge in [(20.0, 1.0), (20, 19), (1, 10), (39, 10)] { #expect(at(edge.0, edge.1) == accent, "\(edge)") }
        for inside in [(20.0, 3.0), (20, 10), (3, 10), (41, 10)] { #expect(at(inside.0, inside.1) == ground) }
        // The picture is whole inside its box of 20 by 20: 20 wide, 10 high, in the middle.
        #expect(at(51, 10) == red && at(69, 10) == red && at(60, 6) == red && at(60, 14) == red)
        #expect(at(60, 3) == ground && at(60, 17) == ground)
        // The box that is cut shows inside the cut alone.
        #expect(at(81, 11) == bad && at(89, 19) == bad)
        for outside in [(78.0, 15.0), (92, 15), (85, 8), (85, 22)] { #expect(at(outside.0, outside.1) == ground) }
        // The text starts at its corner and stays in its line and its width.
        let size = CGSize(
            width: look.fonts.width(
                of: "HH", family: look.theme[.fontMono], size: look.theme[.textBody], bold: false),
            height: look.theme.lineHeight())
        let line = CGRect(origin: MoreMarks.word, size: size)
        var marked = CGRect.null
        for y in 25..<60 {
            for x in 0..<100 where at(Double(x), Double(y)) != ground {
                marked = marked.union(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        #expect(!marked.isNull && line.insetBy(dx: -1, dy: -1).contains(marked), "\(marked) in \(line)")
        #expect(marked.width > line.width / 2 && marked.minX < line.midX, "\(marked) in \(line)")
    }

    /// A picture of one colour.
    private func solid(_ color: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let ink = CGColor(colorSpace: space, components: color.map { Double($0) / 255 })
        else { return nil }
        context.setFillColor(ink)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    // Inside a control that is turned round in a right-to-left window, a moved box is turned about the middle
    // of the part, not about the corner it was moved to (spec section 5).
    @Test func aMovedBoxInsideATurnedPartIsTurnedAboutItsMiddle() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: 100, height: 10, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: 10)
        context.scaleBy(x: 1, y: -1)
        var painter = Painter(context, theme: look.theme, scale: 1, fonts: look.fonts)
        painter.flip = 100
        painter.moved(by: CGPoint(x: 10, y: 0), scale: 2) {
            painter.fill(CGRect(x: 0, y: 0, width: 5, height: 5), .warn)
        }
        let image = try #require(context.makeImage())
        let picture = try #require(Picture(image))
        // Not turned it would stand from 10 to 20; turned about the middle of 100 it stands from 80 to 90.
        #expect(picture.pixel(85, 5) == look.theme[.warn].pixel)
        #expect(picture.pixel(15, 5) != look.theme[.warn].pixel)
    }

    // "What does a screen reader see? Its role, name and value, and the same for each item inside it."
    // "No screen reader answer, no part. … A part with items (clips, keyframes) lists them".
    @Test func aScreenReaderIsToldThePartAndEachOfItsItems() throws {
        let (surface, node) = try shown()
        #expect(node.items.map(\.name) == ["strip", "intro", "middle"])
        #expect(node.items.map(\.value) == ["2 clips", "4 seconds", ""])
        #expect(node.items[1].box == CGRect(x: 0, y: 0, width: 50, height: 40))
        let told = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(told.map { $0.accessibilityRole() } == [.group, .button, .button])
        #expect(told.map { $0.accessibilityLabel() } == ["strip", "intro", "middle"])
        #expect(told[1].accessibilityHelp() == "The first clip.")
        #expect(told[1].accessibilityPerformPress())
        #expect(log.pressed == 1)
    }

    /// Forty clips in a row of which five show, with a mark on each tenth.
    struct Clips: CustomPart {
        let first: Value<Int>
        let log: Value<[String]>
        var follows: [Follow] { [Follow(first)] }
        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            var items = [ReaderItem(.text, name: "ruler", box: CGRect(x: 0, y: 0, width: 100, height: 10))]
            for clip in first.value..<first.value + 5 {
                let box = CGRect(x: Double(clip - first.value) * 20, y: 10, width: 20, height: 30)
                items.append(
                    ReaderItem(
                        .layoutItem, name: "clip \(clip)", box: box, selected: clip == 2,
                        actions: [("Split here", { log.value.append("split \(clip)") })], kind: "clips"
                    ) { log.value.append("press \(clip)") })
                if clip % 10 == 0 { items.append(ReaderItem(.button, name: "mark \(clip)", box: box, kind: "marks")) }
            }
            return ReaderItem(.layout, name: "timeline", value: "40 clips", items: items)
        }
        let kinds = ["marks"]
        func next(
            of kind: String, after place: Int?, forward: Bool, named fits: (String) -> Bool, in size: CGSize,
            _ theme: Theme
        ) -> Int? {
            let listed = reader(in: size, theme).items
            let now = place.flatMap { Int(listed[$0].name.split(separator: " ").last ?? "") } ?? (forward ? -1 : 40)
            let word = kind == "marks" ? "mark" : "clip"
            let all = (0..<40).filter { (word == "clip" || $0 % 10 == 0) && fits("\(word) \($0)") }
            guard let new = forward ? all.first(where: { $0 > now }) : all.last(where: { $0 < now }) else { return nil }
            first.value = min(new, 35)
            return reader(in: size, theme).items.firstIndex { $0.name == "\(word) \(new)" }
        }
    }

    // Finding 137: "a timeline fits the layout area and layout item protocols, extra actions are custom actions, and jumping by
    // kind (clips, marks) is a custom rotor."
    @Test func aTimelineIsALayoutAreaWithActionsAndJumpsFromClipToClip() throws {
        let (first, log) = (Value(0), Value([String]()))
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        surface.adopt(
            Column {
                Button("before") {}
                Clips(first: first, log: log)
            }.build())
        surface.layoutSubtreeIfNeeded()
        let children = try #require(surface.accessibilityChildren() as? [ItemElement])
        #expect(children.map { $0.accessibilityRole() } == [.button, .layoutArea])
        // What it lists is in it, with those that are selected.
        let area = try #require(children.last)
        let inside = try #require(area.accessibilityChildren() as? [ItemElement])
        #expect(area.accessibilityLabel() == "timeline" && area.accessibilityValue() as? String == "40 clips")
        #expect(
            inside.map { $0.accessibilityLabel() } == [
                "ruler", "clip 0", "mark 0", "clip 1", "clip 2", "clip 3", "clip 4",
            ])
        #expect(
            inside[1].accessibilityRole() == .layoutItem
                && inside.allSatisfy { $0.accessibilityParent() as? ItemElement === area })
        #expect((area.accessibilitySelectedChildren() as? [ItemElement])?.map { $0.accessibilityLabel() } == ["clip 2"])
        // Its actions are listed by name, and run as a press of the user.
        let action = try #require(inside[3].accessibilityCustomActions()?.first)
        #expect(action.name == "Split here" && action.handler?() == true && log.value == ["split 1"])
        #expect(inside[1].accessibilityPerformPress() && log.value.last == "press 0")
        #expect(inside[0].accessibilityCustomActions()?.isEmpty != false)
        // A jump for each kind, in the whole window.
        let rotors = surface.accessibilityCustomRotors()
        #expect(rotors.map(\.label) == ["marks", "clips"] && rotors.allSatisfy { $0.itemSearchDelegate === surface })
        #expect(surface.accessibilityCustomRotors().first === rotors.first)
        let (marks, clips) = (0, 1)
        func jump(
            _ rotor: Int, from now: ItemElement?, _ way: NSAccessibilityCustomRotor.SearchDirection,
            _ letters: String = ""
        )
            -> ItemElement?
        {
            let asked = NSAccessibilityCustomRotor.SearchParameters()
            asked.currentItem = now.map { NSAccessibilityCustomRotor.ItemResult(targetElement: $0) }
            (asked.searchDirection, asked.filterString) = (way, letters)
            return surface.rotor(rotors[rotor], resultFor: asked)?.targetElement as? ItemElement
        }
        #expect(jump(clips, from: nil, .next)?.accessibilityLabel() == "clip 0")
        // From something else on, from one to the next and back, past what is no clip.
        #expect(jump(clips, from: children[0], .next)?.accessibilityLabel() == "clip 0")
        #expect(jump(clips, from: inside[1], .next)?.accessibilityLabel() == "clip 1")
        #expect(jump(clips, from: inside[3], .previous)?.accessibilityLabel() == "clip 0")
        #expect(jump(marks, from: inside[4], .previous)?.accessibilityLabel() == "mark 0")
        // Past the last that shows, the part brings the next one on.
        let on = jump(clips, from: inside[6], .next)
        #expect(on?.accessibilityLabel() == "clip 5" && first.value == 5)
        #expect(jump(clips, from: on, .previous)?.accessibilityLabel() == "clip 4" && first.value == 4)
        // Of those whose name has the letters.
        #expect(jump(clips, from: nil, .next, "CLIP 33")?.accessibilityLabel() == "clip 33")
        #expect(jump(clips, from: nil, .next, "nothing") == nil && first.value == 33)
        // No mark shows here, and the jump from mark to mark is offered still, by the object the reader holds.
        let clip = try #require(jump(clips, from: nil, .next, "clip 34"))
        #expect(surface.accessibilityCustomRotors() == rotors)
        #expect(jump(marks, from: clip, .previous)?.accessibilityLabel() == "mark 30" && first.value == 30)
        #expect(jump(marks, from: jump(marks, from: nil, .next), .next) == nil, "there is no mark after the thirtieth")
    }

    // SPEC 13: nothing is told without a name. A part that only draws what is said beside it says nothing; one that can be
    // pressed is told in any case, so that the missing name is found.
    @Test func aPartThatSaysNothingIsNotTold() throws {
        struct Swatch: CustomPart {
            var reads: ReaderItem
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 10, height: 10) }
            func draw(_ painter: Painter, in size: CGSize) {}
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { reads }
        }
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        func told(_ reads: ReaderItem) -> [String] {
            let surface = Surface(look: look, size: CGSize(width: 100, height: 100))
            surface.adopt(Swatch(reads: reads).build())
            surface.layoutSubtreeIfNeeded()
            let children = surface.accessibilityChildren() as? [NSAccessibilityElement] ?? []
            return children.map { $0.accessibilityLabel() ?? "" }
        }
        #expect(told(ReaderItem(name: "")).isEmpty && told(ReaderItem(.text, name: "", value: "")).isEmpty)
        let holds = ReaderItem(name: "", items: [ReaderItem(.text, name: ""), ReaderItem(.text, name: "blue")])
        #expect(told(holds) == ["", "blue"])
        #expect(told(ReaderItem(.button, name: "", press: {})) == [""])
        #expect(told(ReaderItem(.text, name: "", value: "3 dB")).count == 1)
    }

    // "What is under this point? Which of its own items was hit, if any." The item under the pointer says its
    // hint; a point on no item with a hint says nothing.
    @Test func theItemUnderAPointSaysItsHint() throws {
        let (_, node) = try shown()
        #expect(node.told(at: CGPoint(x: 10, y: 10)) == Told(name: "intro", key: nil, line: "The first clip."))
        #expect(node.toldBox(at: CGPoint(x: 10, y: 10)) == CGRect(x: 0, y: 0, width: 50, height: 40))
        #expect(node.told(at: CGPoint(x: 100, y: 10)) == nil)
    }

    /// A clip with a handle at its start that no box tells: the part itself says which of the two was hit.
    struct Handled: CustomPart {
        final class Asked { var all: [(point: CGPoint, size: CGSize)] = [] }
        let asked: Asked
        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func item(at point: CGPoint, in size: CGSize, _ theme: Theme) -> Int? {
            asked.all.append((point, size))
            return point.x < 10 ? 0 : point.x > 150 ? 7 : nil
        }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            ReaderItem(
                name: "clips",
                items: [
                    ReaderItem(.button, name: "handle", hint: "Makes the clip longer."),
                    ReaderItem(
                        .button, name: "clip", hint: "Chooses the clip.",
                        box: CGRect(x: 0, y: 0, width: 200, height: 40)),
                ])
        }
    }

    // "What is under this point? Which of its own items was hit, if any." What the part answers goes before the
    // boxes of its items; where it answers nothing the box decides; an item it does not have is none.
    @Test func thePartItselfSaysWhichItemWasHit() throws {
        let asked = Handled.Asked()
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(
            Column(gap: .space0) {
                Spacer().height(.fixed(20))
                Handled(asked: asked)
            })
        surface.drawNow()
        let node = try #require(find(CustomNode.self, in: surface.root))
        #expect(
            node.told(at: CGPoint(x: 5, y: 10)) == Told(name: "handle", key: nil, line: "Makes the clip longer."))
        #expect(node.told(at: CGPoint(x: 50, y: 10)) == Told(name: "clip", key: nil, line: "Chooses the clip."))
        #expect(node.told(at: CGPoint(x: 160, y: 10)) == nil)
        // Under the pointer of the window, the point is counted from the part's own corner.
        asked.all = []
        surface.pointerMoved(to: CGPoint(x: 5, y: 30))
        #expect(!asked.all.isEmpty)
        let whole = CGSize(width: 200, height: 40)
        #expect(asked.all.allSatisfy { $0.point == CGPoint(x: 5, y: 10) && $0.size == whole })
    }

    // The items are asked once for each question about a point: an app's reader may lay out every clip.
    @Test func aPointIsAskedOfTheReaderOnce() throws {
        let (_, node) = try shown()
        let asked = log.readers
        _ = node.told(at: CGPoint(x: 10, y: 10))
        #expect(log.readers == asked + 1)
    }

    // The items are made anew for each asking: a frame in which the part changes under the pointer asks once, however
    // many changes it holds, and with its tooltip open too.
    @Test func aFrameThatChangesThePartUnderThePointerAsksTheReaderOnce() throws {
        let (surface, _) = try shown()
        surface.pointerMoved(to: CGPoint(x: 10, y: 10))
        surface.beats.fireAll()
        surface.drawNow()
        #expect(surface.tip != nil)
        let asked = log.readers
        for now in 1...3 { level.value = Double(now) }
        surface.drawNow()
        #expect(log.readers == asked + 1 && surface.tip != nil)
    }

    /// Three clips, the last holding a keyframe, that the arrow keys step through and change.
    struct Keyframes: CustomPart {
        let chosen: Value<Int>
        let lengths: Value<[Int]>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 300, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }

        func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
            switch input {
            case .key(.right) where chosen.value < 2: chosen.value += 1
            case .key(.left) where chosen.value > 0: chosen.value -= 1
            case .key(.up): lengths.value[chosen.value] += 1
            default: return false
            }
            return true
        }

        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            let clips = ["intro", "middle", "end"].enumerated().map { place, name in
                ReaderItem(
                    .button, name: name, value: "\(lengths.value[place]) seconds",
                    box: CGRect(x: Double(place) * 100, y: 0, width: 100, height: size.height),
                    items: place == 2
                        ? [ReaderItem(.button, name: "key", box: CGRect(x: 240, y: 10, width: 20, height: 20))] : [],
                    focused: place == chosen.value)
            }
            return ReaderItem(name: "clips", items: clips)
        }

        var follows: [Follow] { [Follow(chosen), Follow(lengths)] }
    }

    /// A part with so many items that they are made only for who reads them.
    struct Long: CustomPart {
        let chosen: Value<Int>
        let made: Value<Int>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 300, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
            guard case .key(.right) = input else { return false }
            chosen.value += 1
            return true
        }
        func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
        func keyBox(in size: CGSize, _ theme: Theme) -> CGRect? {
            CGRect(x: Double(chosen.value) * 10, y: 0, width: 10, height: size.height)
        }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            made.value += 1
            return ReaderItem(name: "long")
        }
        var follows: [Follow] { [Follow(chosen)] }
    }

    // The ring is asked for with every frame: of a timeline with thousands of clips it must not cost the whole list.
    @Test func aPartGivesTheBoxOfItsRingWithoutMakingItsItems() throws {
        let (chosen, made) = (Value(0), Value(0))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(Column(gap: .space0) { Long(chosen: chosen, made: made) })
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        let node = try #require(surface.root.flatMap(find))
        surface.keyPressed(.tab)
        surface.drawNow()
        let before = made.value
        for step in 1...5 {
            chosen.value = step
            surface.drawNow()
            #expect(node.ringBox == CGRect(x: Double(step) * 10, y: 0, width: 10, height: 40))
        }
        #expect(made.value == before)
    }

    // "A part with items (clips, keyframes) lists them, so each can be reached and changed from the keyboard";
    // focus is always visible (section 13): the screen reader is told which item has the keyboard, and the ring
    // goes round it. Items inside items are read too.
    @Test func aPartsItemsAreReachedAndChangedFromTheKeyboard() throws {
        let (chosen, lengths) = (Value(0), Value([4, 2, 6]))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(Column(gap: .space0) { Keyframes(chosen: chosen, lengths: lengths) })
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        let node = try #require(surface.root.flatMap(find))
        #expect(node.items.map(\.name) == ["clips", "intro", "middle", "end", "key"])
        // A part that lists items takes the keys without being told to.
        surface.keyPressed(.tab)
        #expect(surface.focused === node)
        #expect(node.items.filter(\.hasFocus).map(\.name) == ["intro"])
        #expect(node.ringBox == CGRect(x: 0, y: 0, width: 100, height: 40))
        #expect(surface.keyPressed(.right))
        surface.drawNow()
        #expect(node.items.filter(\.hasFocus).map(\.name) == ["middle"])
        #expect(node.ringBox == CGRect(x: 100, y: 0, width: 100, height: 40))
        let told = try #require(surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(told.filter { $0.isAccessibilityFocused() }.map { $0.accessibilityLabel() } == ["middle"])
        #expect(surface.keyPressed(.up))
        surface.drawNow()
        #expect(node.items.map(\.value)[2] == "3 seconds")
        #expect(lengths.value == [4, 3, 6])
    }

    /// Rows of a part, one under the other. Tab walks over them, and each kind has a menu of its own.
    struct Lanes: CustomPart {
        let row: Value<Int>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 280, height: 120) }
        func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }
        func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
            switch input {
            case .key(.tab) where row.value < 2: row.value += 1
            case .key(Key.tab.holding(.shift)) where row.value > 0: row.value -= 1
            case .menu(let point): row.value = Int(point.y / 40)
            default: return false
            }
            return true
        }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            ReaderItem(
                name: "lanes",
                items: (0..<3).map {
                    ReaderItem(
                        .button, name: "lane \($0)", hint: "The lane \($0).",
                        box: CGRect(x: 100, y: $0 * 40, width: 60, height: 40), focused: $0 == row.value)
                })
        }
        var follows: [Follow] { [Follow(row)] }
    }

    private func lanes(_ row: Value<Int>, in part: (Lanes) -> any Part = { $0 }) throws -> (Surface, CustomNode) {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        let part = part(Lanes(row: row))
        surface.show(
            Column {
                Button("before") {}
                part
                Button("after") {}
            })
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(surface.root.flatMap(find)))
    }

    // Tab comes to a part with several stops of its own first. Where it has no use for it, it goes to the next part.
    @Test func tabWalksOverTheStopsOfAPartAndThenOn() throws {
        let row = Value(0)
        let (surface, node) = try lanes(row)
        surface.focus(node)
        for wanted in [1, 2] {
            surface.keyPressed(.tab)
            #expect(row.value == wanted && surface.focused === node)
        }
        surface.keyPressed(.tab)
        #expect(row.value == 2 && surface.focused === surface.root?.children.last)
        surface.keyPressed(Key.tab.holding(.shift))
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(row.value == 1 && surface.focused === node)
        surface.keyPressed(Key.tab.holding(.shift))
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(row.value == 0 && surface.focused === surface.root?.children.first)
    }

    // "Right-click lists what applies to the thing under the pointer": the menu is asked for after the part was told
    // where the pointer is. An empty one leaves the click to the part around it.
    @Test func aPartsMenuIsAskedForEachTimeItOpens() throws {
        let row = Value(0)
        let (surface, node) = try lanes(row) { part in
            Column {
                part.menu { Menu(row.value == 2 ? [] : [.command(row.value == 0 ? "clip.split" : "chapter.rename")]) }
            }.menu(Menu(["panel.close"]))
        }
        surface.commands = CommandBook {
            ["clip.split", "chapter.rename", "panel.close"].map { Command($0, name: $0) {} }
        }
        func names() -> [String]? {
            surface.layoutSubtreeIfNeeded()
            defer { surface.closeMenu() }
            return (surface.overlay as? MenuStack)?.menus.first?.items.map(\.name)
        }
        for (place, wanted) in ["clip.split", "chapter.rename", "panel.close"].enumerated() {
            surface.menuAsked(at: CGPoint(x: node.frame.minX + 20, y: node.frame.minY + Double(place) * 40 + 20))
            #expect(names() == [wanted])
        }
        // By the key it is the menu of what is selected.
        row.value = 1
        surface.focus(node)
        #expect(surface.menuAskedByKey() && names() == ["chapter.rename"])
    }

    // The hint card of a thing inside a part stands at that thing, not beside the whole part.
    @Test func theTooltipOfAThingInAPartStandsAtThatThing() throws {
        let (surface, node) = try lanes(Value(0))
        surface.pointerMoved(to: CGPoint(x: node.frame.minX + 130, y: node.frame.minY + 20))
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        let (tip, lane) = (
            try #require(surface.tip).frame,
            CGRect(x: 100, y: 0, width: 60, height: 40).offsetBy(dx: node.frame.minX, dy: node.frame.minY)
        )
        #expect(!tip.intersects(lane) && tip.minX == lane.minX)
        #expect(tip.minY > lane.maxY && tip.minY - lane.maxY < 2 * look.theme[.space2])
    }

    /// The middle of the box and of the line that `Tick` draws.
    private func tickPixels(_ surface: Surface) throws -> [[UInt8]] {
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        let box = try #require(surface.root.flatMap(find)).frame
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return [5.0, 15].map { picture.pixel(Int((box.minX + $0) * 2), Int((box.minY + 10) * 2)) }
    }

    // A path takes the ink of a selected row, as a line, a text and an icon do: an accent path would be lost there.
    @Test func aPathTakesTheInkOfASelectedRow() throws {
        struct Tick: CustomPart {
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 20, height: 20) }
            func draw(_ painter: Painter, in size: CGSize) {
                painter.path(CGPath(rect: CGRect(x: 2, y: 2, width: 6, height: 16), transform: nil), fill: .accent)
                let line = CGMutablePath()
                line.addLines(between: [CGPoint(x: 15, y: 2), CGPoint(x: 15, y: 18)])
                painter.path(line, line: .accent, width: .lineFocus)
            }
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "tick") }
        }
        let selected = Value<Int?>(nil)
        let surface = Surface(look: look, size: CGSize(width: 200, height: 100))
        surface.show(List(ListValue([0]), selected: selected, named: "files") { _ in Tick() })
        func bytes(_ token: Token<Color>) -> [UInt8] {
            let color = look.theme[token]
            return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
        }
        #expect(try tickPixels(surface) == [bytes(.accent), bytes(.accent)])
        selected.value = 0
        surface.keyPressed(.tab)
        let (now, ground) = (try tickPixels(surface), bytes(.solid))
        #expect(now == [bytes(.onSolid), bytes(.onSolid)] && !now.contains(ground))
    }

    // The ring lies round the part's box, outside what the part draws: when what the part follows moves the ring, its old
    // place is drawn again too, also where the change names an area of the part.
    @Test func theRingLeavesNothingBehindWhereAChangeNamesAnArea() throws {
        struct Boxes: CustomPart {
            let chosen: Value<Int?>
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }
            func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }
            func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool { false }
            func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
            func keyBox(in size: CGSize, _ theme: Theme) -> CGRect? {
                chosen.value.map { CGRect(x: Double($0) * 50, y: 0, width: 50, height: size.height) }
            }
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "boxes") }
            var follows: [Follow] { [Follow(chosen) { size, _ in CGRect(origin: .zero, size: size) }] }
        }
        let chosen = Value<Int?>(nil)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 120))
        surface.show(
            Column(gap: .space0) {
                Spacer().height(.fixed(30))
                Boxes(chosen: chosen)
            })
        surface.keyPressed(.tab)
        surface.drawNow()
        #expect(surface.focused is CustomNode)
        for next in [1, 3, nil, 0] {
            chosen.value = next
            #expect(try #require(surface.stale()).isEmpty, "the ring on \(String(describing: next))")
        }
    }

    // The ring is drawn with every layer: the part is asked for its items once after a change, and by no layer.
    @Test func theLayersAreDrawnWithoutAskingThePartForItsItems() throws {
        @MainActor final class Asked { var times = 0 }
        struct Many: CustomPart {
            let asked: Asked
            let chosen = Value(1)
            let tone = Value(0)
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 1200, height: 900) }
            func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }
            func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool { false }
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
                asked.times += 1
                let items = (0..<2000).map { place in
                    ReaderItem(
                        .button, name: "clip", box: CGRect(x: place, y: 0, width: 40, height: 40),
                        focused: place == chosen.value)
                }
                return ReaderItem(name: "many", items: items)
            }
            var follows: [Follow] {
                [Follow(chosen), Follow(tone) { size, _ in CGRect(origin: .zero, size: size) }]
            }
        }
        let part = Many(asked: Asked())
        let surface = Surface(look: look, size: CGSize(width: 1200, height: 900))
        surface.show(Column(gap: .space0) { part })
        surface.keyPressed(.tab)
        surface.drawNow()
        func find(_ node: Node) -> CustomNode? { node as? CustomNode ?? node.children.lazy.compactMap(find).first }
        let node = try #require(surface.root.flatMap(find))
        #expect(surface.focused === node && surface.tileCount > 1)
        // Every layer is drawn again, and nothing changed.
        var (asked, draws) = (part.asked.times, surface.counts.draws)
        surface.redraw(surface.bounds)
        surface.drawNow()
        #expect(surface.counts.draws == draws + surface.tileCount && part.asked.times == asked)
        // The whole part is drawn again as something it follows changed: once for all its layers.
        (asked, draws) = (part.asked.times, surface.counts.draws)
        part.tone.value = 1
        surface.drawNow()
        #expect(surface.counts.draws > draws + 1 && part.asked.times == asked + 1)
        // The ring goes with the item that has the keyboard.
        part.chosen.value = 100
        surface.drawNow()
        #expect(node.ringBox == CGRect(x: 100, y: 0, width: 40, height: 40))
    }

    // "What do you do with this key, click, drag, scroll or trackpad gesture? It handles the input or passes
    // it on." Points are counted from the part's own corner.
    @Test func aKeyAClickAndADragReachThePartAsInput() throws {
        let (surface, node) = try shown { part in
            Column(gap: .space0) {
                Spacer().height(.fixed(10))
                part
            }
        }
        #expect(node.frame.minY == 10)
        surface.pointerDown(at: CGPoint(x: 30, y: 25), clicks: 2)
        surface.pointerDragged(to: CGPoint(x: 60, y: 25))
        #expect(surface.keyPressed(.escape))
        surface.pointerUp(at: CGPoint(x: 60, y: 25))
        #expect(surface.focused === node)
        #expect(surface.keyPressed(.left))
        #expect(log.inputs == ["press 30 15 2", "drag 60", "cancel", "release 60", "key left"])
    }

    // A key may be taken up or let go of while the button is down: each move and each scroll says the keys held at
    // that event, not those of the press before it.
    @Test func aDragAndAScrollSayTheKeysHeldAtThatEvent() throws {
        let (surface, _) = try shown()
        func mouse(_ type: NSEvent.EventType, _ x: Double, _ held: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: surface.convert(CGPoint(x: x, y: 15), to: nil), modifierFlags: held,
                    timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        func scroll(_ held: CGEventFlags) throws -> NSEvent {
            let made = try #require(
                CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 5, wheel2: 0, wheel3: 0))
            let place = surface.convert(CGPoint(x: 30, y: 15), to: nil)
            made.location = CGPoint(x: place.x, y: (NSScreen.screens.first?.frame.height ?? 0) - place.y)
            made.flags = held
            return try #require(NSEvent(cgEvent: made))
        }
        surface.mouseDown(with: try mouse(.leftMouseDown, 30, []))
        surface.mouseDragged(with: try mouse(.leftMouseDragged, 60, .shift))
        surface.mouseDragged(with: try mouse(.leftMouseDragged, 70, [.option, .command]))
        surface.mouseDragged(with: try mouse(.leftMouseDragged, 80, []))
        surface.mouseUp(with: try mouse(.leftMouseUp, 80, []))
        #expect(log.inputs == ["press 30 15 1", "drag 60", "drag 70", "drag 80", "release 80"])
        #expect(log.held == [[], .shift, [.option, .command], []])
        (log.inputs, log.held) = ([], [])
        surface.scrollWheel(with: try scroll(.maskAlternate))
        surface.scrollWheel(with: try scroll([]))
        #expect(log.inputs == ["scroll 5 changed false", "scroll 5 changed false"])
        #expect(log.held == [.option, []])
    }

    // Every question is asked with the theme, as the size and the drawing are: a box made from a token is the
    // same box where the part draws it, where it is pressed, where its item is and where a value changes it.
    @Test func aPartIsAskedEachQuestionWithTheTheme() throws {
        struct Padded: CustomPart {
            let pressed: Value<[Bool]>
            let log = StripLog()
            func pad(_ size: CGSize, _ theme: Theme) -> CGRect {
                CGRect(x: 0, y: 0, width: theme[.space6], height: size.height)
            }
            func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 200, height: 40) }
            func draw(_ painter: Painter, in size: CGSize) { log.areas.append(painter.area) }
            func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
                ReaderItem(name: "padded", items: [ReaderItem(.button, name: "pad", box: pad(size, theme))])
            }
            var follows: [Follow] { [Follow(pressed, area: pad)] }
            func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
                guard case .press(let point, _, _) = input else { return false }
                pressed.value.append(point.x < theme[.space6])
                return true
            }
        }
        let pressed = Value<[Bool]>([])
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        let part = Padded(pressed: pressed)
        surface.show(Column(gap: .space0) { part })
        surface.drawNow()
        surface.pointerDown(at: CGPoint(x: 1, y: 10))
        surface.pointerUp(at: CGPoint(x: 1, y: 10))
        surface.pointerDown(at: CGPoint(x: 150, y: 10))
        surface.pointerUp(at: CGPoint(x: 150, y: 10))
        #expect(pressed.value == [true, false])
        let pad = CGRect(x: 0, y: 0, width: look.theme[.space6], height: 40)
        let node = try #require(surface.focused as? CustomNode)
        #expect(node.items.map(\.box).last == pad)
        // The press took the focus, and its ring draws more of the part: only then does the value change alone.
        surface.drawNow()
        pressed.value = []
        surface.drawNow()
        #expect(part.log.areas.last == pad)
    }

    // "It handles the input or passes it on": a press the part has no use for is the click of the part around
    // it, and a key it has no use for is the window's.
    @Test func inputThePartDoesNotTakeIsPassedOn() throws {
        final class Around: Node {
            var presses = 0
            override func press(at point: CGPoint) -> Bool {
                presses += 1
                return true
            }
            override func ask(_ pass: LayoutPass) -> Request { children[0].measure(pass) }
            override func arrange(_ pass: LayoutPass) { children[0].place(in: frame, pass) }
        }
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        let around = Around()
        around.adopt([Strip(log: log, level: level, time: time, takes: false).build()])
        surface.adopt(around)
        surface.drawNow()
        surface.pointerDown(at: CGPoint(x: 30, y: 15))
        surface.pointerUp(at: CGPoint(x: 30, y: 15))
        #expect(around.presses == 1)
        #expect(!surface.keyPressed(.left))
        #expect(!surface.gesture(.smart, at: CGPoint(x: 30, y: 15)))
    }

    // A press passed on reaches the part around in its own points, turned as the window turns them for a part
    // whose inside is turned round in a right-to-left window (spec section 5).
    @Test func aPressPassedOnIsCountedAsThePartAroundCountsIt() throws {
        final class Turned: Node {
            var pressed: [CGPoint] = []
            override var mirrorsInside: Bool { true }
            override func press(at point: CGPoint) -> Bool {
                pressed.append(point)
                return true
            }
            override func ask(_ pass: LayoutPass) -> Request { children[0].measure(pass) }
            override func arrange(_ pass: LayoutPass) {
                children[0].place(in: CGRect(origin: frame.origin, size: CGSize(width: 200, height: 40)), pass)
            }
        }
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.mirrored = true
        let around = Turned()
        around.adopt([Strip(log: log, level: level, time: time, takes: false).build()])
        surface.adopt(around)
        surface.drawNow()
        surface.pointerDown(at: CGPoint(x: 30, y: 15))
        surface.pointerUp(at: CGPoint(x: 30, y: 15))
        #expect(around.pressed == [surface.local(CGPoint(x: 30, y: 15), in: around)])
        #expect(around.pressed == [CGPoint(x: 270, y: 15)])
    }

    // "Trackpad gestures reach a custom part as input: pinch (magnify), two-finger double-tap (smart
    // magnify), swipe, and scroll with its phase (began, changed, ended) and its momentum."
    @Test func trackpadGesturesReachThePartAsInput() throws {
        let (surface, node) = try shown()
        let point = CGPoint(x: 30, y: 15)
        #expect(surface.gesture(.magnify(0.25, .changed), at: point))
        #expect(surface.gesture(.smart, at: point))
        #expect(surface.gesture(.swipe(.left), at: point))
        #expect(surface.gesture(.swipe(.up), at: point))
        surface.scroll(CGSize(width: 0, height: 8), phase: .began, momentum: false, from: node)
        surface.scroll(CGSize(width: 0, height: 3), phase: .changed, momentum: true, from: node)
        surface.scroll(CGSize(width: 0, height: 0), phase: .ended, momentum: true, from: node)
        #expect(
            log.inputs == [
                "magnify 0.25 30 changed", "smart 30", "swipe left", "swipe up", "scroll 8 began false",
                "scroll 3 changed true",
                "scroll 0 ended true",
            ])
        // A gesture beside the part reaches no part.
        #expect(!surface.gesture(.smart, at: CGPoint(x: 250, y: 80)))
    }

    // The system's phases, as the SDK's header names them: a wheel has none and only goes on; a gesture the
    // system calls off has ended.
    @Test func thePhasesOfTheSystemAreThePhasesOfAnInput() {
        #expect(Input.Phase(.began) == .began)
        #expect(Input.Phase(.mayBegin) == .began)
        #expect(Input.Phase(.changed) == .changed)
        #expect(Input.Phase([]) == .changed)
        #expect(Input.Phase(.ended) == .ended)
        #expect(Input.Phase(.cancelled) == .ended)
    }

    // While a menu or a tooltip lies over the window, which is drawn on the window's layers, the mover is
    // drawn with its part and its own layer is hidden: the menu is never under a playhead.
    @Test func underAMenuWhatMovesIsDrawnWithItsPart() throws {
        let (surface, node) = try shown { $0.menu(Menu(["edit.copy"])) }
        surface.commands = CommandBook { [] }
        let holder = try #require(surface.lifted.sublayers?.last)
        #expect(!holder.isHidden)
        #expect(node.menu(at: CGPoint(x: 5, y: 5), byKey: false))
        #expect(holder.isHidden)
        surface.closeOverlay()
        #expect(!holder.isHidden)
    }

    // "A part never draws on its own schedule": a part that left its window watches nothing any more.
    @Test func aPartThatLeftItsWindowIsLetGoOf() throws {
        #expect(level.watcherCount == 0)
        try autoreleasepool {
            let (surface, _) = try shown()
            #expect(level.watcherCount == 1)
            #expect(time.watcherCount == 1)
            surface.adopt(nil)
        }
        #expect(level.watcherCount == 0)
        #expect(time.watcherCount == 0)
    }

    // SPEC 15, "No leaks": "A part that leaves the tree is freed, with its watchers." A reading worked out inside
    // `follows` and `movers` is held by the part in the window alone: it is there as long as the part, and goes with it.
    @Test func aReadingMadeForAPartGoesWithThePart() throws {
        final class Weak { weak var reading: Reading<Double>? }
        var made: [Weak] = []
        let level = Value(1.0)
        autoreleasepool {
            let part = Worked(level: level) { reading in
                let held = Weak()
                held.reading = reading
                made.append(held)
            }
            let node = CustomNode(part)
            #expect(made.count == 2 && made.allSatisfy { $0.reading?.watcherCount == 1 })
            level.value = 3
            #expect(made.allSatisfy { $0.reading?.value == 6 })
            withExtendedLifetime(node) {}
        }
        #expect(made.allSatisfy { $0.reading == nil } && level.watcherCount == 0)
    }
}

/// A part whose followed reading, and whose mover's, is worked out where it is asked for.
struct Worked: CustomPart {
    let level: Reading<Double>
    var made: @MainActor (Reading<Double>) -> Void = { _ in }
    func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 40, height: 20) }
    func draw(_ painter: Painter, in size: CGSize) {}
    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(.group, name: "worked") }
    var follows: [Follow] { [Follow(new())] }
    var movers: [Mover] {
        [Mover(new(), box: { x, _, _ in CGRect(x: x, y: 0, width: 1, height: 20) }, draw: { _, _ in })]
    }
    @MainActor private func new() -> Reading<Double> {
        let reading = level.map { $0 * 2 }
        made(reading)
        return reading
    }
}

// SPEC 11: "A system view can be hosted, for content Mullion cannot draw: a video frame from the graphics
// card. Mullion gives it a box and keeps it in the focus order. The app names it for the screen reader."
@MainActor @Suite struct HostedViews {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private final class Keyed: NSView {
        override var acceptsFirstResponder: Bool { true }
    }

    private func shown(_ view: NSView) -> (Surface, NSWindow) {
        view.wantsLayer = true
        view.layer?.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.commands = CommandBook { [] }
        surface.show(
            Column {
                Hosted("program viewer", view: view).width(.fixed(100)).height(.fixed(60)).menu(Menu(["edit.copy"]))
                Button("next") {}
            })
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: surface.bounds.size), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        // The system puts a view's layer into its window's tree when the window is first displayed.
        window.display()
        surface.drawNow()
        return (surface, window)
    }

    // Finding 185: a view with no ground of its own, as the text of a script, leaves no hole in a picture of the window.
    @Test func aHostedViewWithoutAGroundShowsTheSurfacesInAPicture() throws {
        let view = NSView()
        let (surface, window) = shown(view)
        defer { window.close() }
        view.layer?.backgroundColor = nil
        window.display()
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let ground = look.theme[.bg]
        #expect(
            picture.pixel(100, 60)
                == [ground.red, ground.green, ground.blue, 1].map { UInt8(($0 * 255).rounded()) })
    }

    @Test func aHostedViewGetsItsBoxAndItsNameAndShowsThroughTheWindowsLayers() throws {
        let view = NSView()
        let (surface, window) = shown(view)
        #expect(view.superview === surface)
        #expect(view.frame == CGRect(x: 0, y: 0, width: 100, height: 60))
        #expect(view.accessibilityLabel() == "program viewer")
        let told = try #require(surface.accessibilityChildren())
        #expect(told.contains { ($0 as AnyObject) === view })
        // The view's layer lies under the window's own layers, beside them in the same layer, and those are
        // clear where the view is: the view shows through. Beside it they hold what Mullion drew.
        let (under, over) = (try #require(view.layer), surface.sheet)
        #expect(under.superlayer === over.superlayer)
        #expect(under.zPosition < over.zPosition)
        let picture = try held(by: surface)
        #expect(picture.pixel(100, 60) == [0, 0, 0, 0])
        let button = try #require(surface.root?.children.last).frame
        let across = Int(button.minX * 2)..<Int(button.maxX * 2)
        #expect(across.contains { picture.pixel($0, Int(button.midY * 2))[3] == 255 })
        withExtendedLifetime(window) {}
    }

    // SPEC 23, `shot`: "A hosted graphics-card view hands over its own frame, laid in at the view's box", and
    // what Mullion draws over it, as a menu, still lies over it.
    @Test func aPictureOfTheWindowHoldsTheHostedViewsOwnFrame() throws {
        let view = NSView()
        let (surface, window) = shown(view)
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        #expect(picture.pixel(100, 60) == [255, 0, 0, 255], "the view's red, at its box")
        let node = try #require(surface.root?.children.first)
        #expect(node.menu(at: CGPoint(x: 10, y: 10), byKey: false))
        surface.drawNow()
        let menu = try #require(surface.overlay?.covering.first)
        let covered = try #require(surface.picture())
        let over = try #require(Picture(covered))
        #expect(over.pixel(Int(menu.minX * 2) + 8, Int(menu.minY * 2) + 8) != [255, 0, 0, 255])
        withExtendedLifetime(window) {}
    }

    // What Mullion draws over the box, as a menu, lies over the view; a press there is the surface's own.
    // SPEC 11, "Hosted": "With `lifts` something is dragged out of the view, onto a part that takes it."
    @Test func somethingIsDraggedOutOfAHostedView() throws {
        let log = TrackLog()
        let view = NSView()
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        let root = Row(gap: .space0) {
            Hosted("viewer", view: view) { $0.x < 80 ? "source" : nil }.width(.fixed(100)).height(.fixed(60))
            Track(log: log)
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let track = try #require(root.children.last).frame
        let (from, over) = (CGPoint(x: 20, y: track.midY), CGPoint(x: track.minX + 30, y: track.midY))
        #expect(surface.hitTest(from) === surface, "the press is the part's, not the view's")
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: from.x + 1, y: from.y))
        #expect(surface.carried == nil)
        surface.pointerDragged(to: over)
        #expect(log.asked.last?.what == .part("source"))
        surface.pointerUp(at: over)
        #expect(log.told.count == 1 && log.told.first?.hasPrefix("dropped 30") == true && surface.carried == nil)
        // Escape calls it off, and where nothing is there to take nothing is dragged.
        surface.pointerDown(at: from)
        surface.pointerDragged(to: over)
        #expect(surface.keyPressed(.escape) && surface.carried == nil)
        surface.pointerUp(at: over)
        surface.pointerDown(at: CGPoint(x: 90, y: from.y))
        surface.pointerDragged(to: over)
        #expect(surface.carried == nil)
        surface.pointerUp(at: over)
        #expect(log.told.count == 2 && log.told.last == "left")
    }

    // A press on a view in a row, where nothing is there to take or the press does not move, is one on the row.
    @Test(arguments: [true, false]) func aPressOnAHostedViewInARowSelectsTheRow(lifts: Bool) throws {
        let selected = Value<Int?>(nil)
        let views = [NSView(), NSView()]
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.commands = CommandBook { [] }
        surface.show(
            Column {
                List(ListValue([0, 1]), selected: selected, named: "l") { place in
                    Hosted("view", view: views[place]) { _ in lifts ? "it" : nil }.width(.fixed(50)).height(.fixed(20))
                }
            })
        surface.layoutSubtreeIfNeeded()
        let second = CGPoint(x: 20, y: look.theme[.sizeRow] * 1.5)
        surface.pointerDown(at: second)
        surface.pointerUp(at: second)
        #expect(selected.value == 1)
    }

    @Test func aMenuLiesOverAHostedView() throws {
        let view = NSView()
        let (surface, window) = shown(view)
        let node = try #require(surface.root?.children.first)
        func hit(_ point: CGPoint) -> NSView? { surface.hitTest(surface.convert(point, to: surface.superview)) }
        #expect(hit(CGPoint(x: 20, y: 20)) === view)
        #expect(node.menu(at: CGPoint(x: 10, y: 10), byKey: false))
        surface.drawNow()
        let menu = try #require(surface.overlay?.covering.first)
        let inside = CGPoint(x: menu.minX + 4, y: menu.minY + 4)
        #expect(view.frame.contains(inside))
        // The menu is drawn on the window's layers, which lie over the view.
        let picture = try held(by: surface)
        #expect(picture.pixel(Int(inside.x * 2), Int(inside.y * 2))[3] == 255)
        #expect(hit(inside) === surface)
        withExtendedLifetime(window) {}
    }

    // "Mullion gives it a box and keeps it in the focus order."
    @Test func aHostedViewThatTakesKeysIsAStopOfTab() throws {
        let view = Keyed()
        let (surface, window) = shown(view)
        window.makeFirstResponder(surface)
        #expect(surface.keyPressed(.tab))
        #expect(surface.focused === surface.root?.children.first)
        #expect(window.firstResponder === view)
        #expect(surface.keyPressed(.tab))
        #expect(surface.focused === surface.root?.children.last)
        #expect(window.firstResponder === surface)
    }

    private final class Flipped: NSView {
        override var isFlipped: Bool { true }
    }

    // What a scrolled area cuts off of the box is cut off of the view, for a view that counts up as for one
    // that counts down: what shows of it is the part of the box inside the area.
    @Test(arguments: [false, true]) func aScrolledAreaCutsOffTheSideOfTheViewItHides(flipped: Bool) throws {
        let view = flipped ? Flipped() : NSView()
        view.wantsLayer = true
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.show(
            Scroll {
                Hosted("program viewer", view: view).width(.fixed(100)).height(.fixed(100))
                Spacer().height(.fixed(300))
            })
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: surface.bounds.size), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        window.display()
        surface.drawNow()
        let scroll = try #require(surface.root as? ScrollNode)
        scroll.move(to: 40)
        surface.drawNow()
        #expect(view.frame == CGRect(x: 0, y: -40, width: 100, height: 100))
        let (layer, own) = (try #require(view.layer), try #require(surface.layer))
        let mask = try #require(layer.mask)
        #expect(
            own.convert(mask.frame, from: layer) == surface.convertToLayer(CGRect(x: 0, y: 0, width: 100, height: 60)))
        withExtendedLifetime(window) {}
    }

    // "Keeps it in the focus order", and focus is always visible (section 13): a click that gives the view the
    // keyboard, by the system's rules, moves Mullion's focus to it.
    @Test func aClickIntoAHostedViewMovesTheFocusToIt() throws {
        let view = Keyed()
        let (surface, window) = shown(view)
        let (hosted, next) = (try #require(surface.root?.children.first), try #require(surface.root?.children.last))
        window.makeFirstResponder(surface)
        surface.focus(next)
        // What the system does with a click into a view that takes the keyboard.
        window.makeFirstResponder(view)
        #expect(surface.focused === hosted)
        #expect(surface.keyPressed(.tab))
        #expect(surface.focused === next)
        #expect(window.firstResponder === surface)
    }

    // CONTROLS, "Dialog": what lies behind a dialog takes no input. A view that had the keyboard by a click gives
    // it up when a dialog opens, also where its own inner view had it.
    @Test func aDialogTakesTheKeyboardFromAHostedView() throws {
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 60))
        let view = NSScrollView(frame: text.frame)
        view.documentView = text
        let shown = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.commands = CommandBook { [] }
        surface.show(
            Column {
                Hosted("notes", view: view).width(.fixed(100)).height(.fixed(60))
                Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
            })
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: surface.bounds.size), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = surface
        window.display()
        surface.drawNow()
        window.makeFirstResponder(text)
        #expect(window.firstResponder === text)
        surface.answer { shown.value = true }
        surface.drawNow()
        #expect(window.firstResponder !== text)
        withExtendedLifetime(window) {}
    }

    @Test func aHostedViewLeavesWithItsPart() throws {
        let view = NSView()
        let (surface, window) = shown(view)
        surface.adopt(nil)
        #expect(view.superview == nil)
        withExtendedLifetime(window) {}
    }
}

// Input and messages that go through a whole window: the panel's turn for a key, the empty state that takes a drop,
// the swipe between workspaces, a problem of the settings file said in the window.
@MainActor @Suite struct InputThroughTheWindow {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    // SPEC 7: "Which command gets a key press. The first that has the key, in this order: 1. The part with
    // focus … 2. The panel that holds the focus. 3. The window."
    @Test func aKeyIsThePanelsThatHoldsTheFocusBeforeItIsTheWindows() throws {
        var pressed: [String] = []
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.commands = CommandBook { [] }
        surface.show(
            Row {
                Panel("first") {
                    Button("go first", key: Key("g")) { pressed.append("first") }
                    TickBox("one", on: Value(false))
                }
                Panel("second") {
                    Button("go second", key: Key("g")) { pressed.append("second") }
                    TickBox("two", on: Value(false))
                }
            })
        surface.layoutSubtreeIfNeeded()
        let panels = try #require(surface.root?.panels)
        #expect(panels.count == 2)
        // With the focus in no panel the key is the window's: the first part that has it.
        #expect(surface.keyPressed(Key("g")))
        func tick(in panel: Node) throws -> Node {
            func stop(_ node: Node) -> Node? {
                node.takesFocus && !node.isOwnKey(Key("g")) ? node : node.children.lazy.compactMap(stop).first
            }
            return try #require(panel.children.lazy.compactMap(stop).first)
        }
        surface.focus(try tick(in: panels[1]))
        #expect(surface.keyPressed(Key("g")))
        surface.focus(try tick(in: panels[0]))
        #expect(surface.keyPressed(Key("g")))
        #expect(pressed == ["first", "second", "first"])
    }

    // Spec section 7: the panel that holds the focus is asked before the window, and a command says which panel
    // it belongs to. Two panels have a command each on one key, beside the window's on the same key: no clash,
    // since "a clash" is two commands on one key "in the same place".
    @Test func aCommandOfAPanelHasItsKeyWhileTheFocusIsInThatPanel() throws {
        var ran: [String] = []
        let book = CommandBook {
            [
                Command("timeline.split", name: "split", key: Key("d", [.command]), panel: "timeline") {
                    ran.append("timeline")
                },
                Command("bin.copy", name: "duplicate", key: Key("d", [.command]), panel: "bin") { ran.append("bin") },
                Command("app.mark", name: "mark", key: Key("d", [.command])) { ran.append("window") },
            ]
        }
        #expect(book.resolved.clashes.isEmpty)
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.commands = book
        surface.show(
            Row {
                Panel("Timeline", id: "timeline") { TickBox("one", on: Value(false)) }
                Panel("Bin", id: "bin") { TickBox("two", on: Value(false)) }
                TickBox("three", on: Value(false))
            })
        surface.layoutSubtreeIfNeeded()
        let panels = try #require(surface.root?.panels)
        func firstStop(_ node: Node) -> Node? {
            node.takesFocus ? node : node.children.lazy.compactMap(firstStop).first
        }
        let key = Key("d", [.command])
        let (one, two): (Node, Node) = (
            try #require(panels[0].children.lazy.compactMap(firstStop).first),
            try #require(panels[1].children.lazy.compactMap(firstStop).first)
        )
        #expect(surface.keyPressed(key))
        surface.focus(one)
        #expect(surface.keyPressed(key))
        #expect(book.allows(try #require(book.find("timeline.split")), on: surface))
        #expect(!book.allows(try #require(book.find("bin.copy")), on: surface))
        surface.focus(two)
        #expect(surface.keyPressed(key))
        // Run from elsewhere, as from command search, a panel's command runs only while the focus is in it.
        #expect(!book.run("timeline.split", on: surface))
        #expect(ran == ["window", "timeline", "bin"])
    }

    // SPEC 7: a panel's command "runs only while the focus is inside that panel". With the focus in a panel that
    // stands inside another, it is inside both: the nearer one is asked first, then the outer one, then the window.
    @Test func aCommandOfAPanelRunsWhileTheFocusIsInAPanelInsideIt() throws {
        var ran: [String] = []
        let (one, two, three) = (Key("d", [.command]), Key("e", [.command]), Key("g", [.command]))
        let book = CommandBook {
            [
                Command("window.one", name: "one", key: one, keys: [two]) { ran.append("window") },
                Command("window.three", name: "three", key: three) { ran.append("window") },
                Command("outer.one", name: "one", key: one, keys: [two], panel: "outer") { ran.append("outer") },
                Command("inner.one", name: "one", key: one, panel: "inner") { ran.append("inner") },
            ]
        }
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.commands = book
        surface.show(Panel("outer") { Tabs { Panel("inner") { TickBox("tick", on: Value(false)) } } })
        surface.layoutSubtreeIfNeeded()
        surface.focus(try #require(surface.root?.panels.last?.bar))
        #expect(surface.panelWithFocus?.panel.id == "inner")
        for key in [one, two, three] { #expect(surface.keyPressed(key)) }
        #expect(ran == ["inner", "outer", "window"])
        let outer = try #require(book.find("outer.one"))
        #expect(book.allows(outer, on: surface) && book.run("outer.one", on: surface))
    }

    // CONTROLS, "Empty state": "When the area can take a drop, the whole area takes it, and the outline turns
    // to `color.accent` while something is dragged over." CONTROLS, "Hint": "While dragging, it says what
    // letting go will do."
    @Test func anEmptyAreaTakesRowsThatAreDraggedOntoItAndShowsItMeanwhile() throws {
        var taken: [String] = []
        let rows = ListValue(["intro", "middle", "outro"])
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        let root = Column {
            Row {
                List(rows, selected: Value<Int?>(nil), named: "Clips", reorder: true) { Text($0) }
                    .width(.fixed(200))
                EmptyState("No clips on the timeline", "Drag clips here.") { Button("Add the selected clips") {} }
                    .takesRows(hint: "Let go to put the clip on the timeline.") { name, places in
                        taken.append("\(name) \(Array(places))")
                    }
            }
            Hint()
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let area = try #require(find(EmptyStateNode.self, in: root))
        let hint = try #require(find(HintNode.self, in: root))
        let (from, inside) = (CGPoint(x: 40, y: 3 * look.theme[.sizeRow] / 2), CGPoint(x: area.frame.midX, y: 20))
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: 150, y: from.y + 8))
        #expect(!area.isTarget)
        surface.pointerDragged(to: inside)
        #expect(area.isTarget)
        #expect(hint.shown.line == "Let go to put the clip on the timeline.")
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let accent = look.theme[.accent]
        #expect(
            picture.pixel(Int(area.frame.minX * 2) + 1, Int(area.frame.minY * 2) + 1)
                == [accent.red, accent.green, accent.blue, 1].map { UInt8(($0 * 255).rounded()) })
        // Back over the list the area is an area again.
        surface.pointerDragged(to: CGPoint(x: 40, y: from.y + 8))
        #expect(!area.isTarget)
        surface.pointerDragged(to: inside)
        surface.pointerUp(at: inside)
        #expect(!area.isTarget)
        #expect(taken == ["Clips [1]"])
        #expect(rows.rows == ["intro", "middle", "outro"])
        // Escape calls the drag off: nothing is taken.
        surface.pointerDown(at: from)
        surface.pointerDragged(to: inside)
        #expect(surface.keyPressed(.escape))
        #expect(!area.isTarget)
        surface.pointerUp(at: inside)
        #expect(taken.count == 1)
    }

    /// A collection beside an empty area that takes its rows, with what the area was given.
    private func beside(
        _ collection: any Part, _ taken: Value<[String]>
    ) throws -> (Surface, EmptyStateNode, CGPoint, CGPoint) {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        let root = Row {
            collection.width(.fixed(200))
            EmptyState("No clips on the timeline", "Drag clips here.") { Button("Add the selected clips") {} }
                .takesRows(hint: "Let go to put the clip on the timeline.") { name, places in
                    taken.value.append("\(name) \(Array(places))")
                }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let area = try #require(find(EmptyStateNode.self, in: root))
        return (surface, area, CGPoint(x: 40, y: look.theme[.sizeRow] / 2), CGPoint(x: area.frame.midX, y: 20))
    }

    // "The outline turns to `color.accent` while something is dragged over": rows dragged onto the area and
    // back off it at the height of the press leave it, and letting go there gives the area nothing.
    @Test func rowsDraggedBackOffTheAreaAtTheHeightOfThePressLeaveIt() throws {
        let taken = Value<[String]>([])
        let list = List(ListValue(["intro", "middle"]), selected: Value<Int?>(nil), named: "Clips", reorder: true) {
            Text($0)
        }
        let (surface, area, from, inside) = try beside(list, taken)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: inside)
        #expect(area.isTarget)
        surface.pointerDragged(to: CGPoint(x: from.x + 20, y: from.y))
        #expect(!area.isTarget)
        surface.pointerUp(at: CGPoint(x: from.x + 20, y: from.y))
        #expect(taken.value.isEmpty)
    }

    // `EmptyState.takesRows` tells the places of the rows in their collection, and a table's are the list's,
    // whatever the order it shows.
    @Test func rowsOfASortedTableAreGivenAtTheirPlacesInTheList() throws {
        let taken = Value<[String]>([])
        let columns = [TableColumn<String>("Letter", sorts: { $0 < $1 }, cell: { Text($0, verbatim: true) })]
        let table = Table(
            ListValue(["c", "a", "b"]), columns: columns, selected: Value<Int?>(nil),
            sortedBy: Value(TableSort("Letter")), named: "Letters", reorder: true)
        let (surface, area, from, inside) = try beside(table, taken)
        // Under the heading: the first row that shows is "a", the second of the list.
        let first = CGPoint(x: from.x, y: from.y + look.theme[.sizeRow])
        surface.pointerDown(at: first)
        surface.pointerDragged(to: inside)
        #expect(area.isTarget)
        surface.pointerUp(at: inside)
        #expect(taken.value == ["Letters [1]"])
    }

    // CONTROLS, "Empty state": "A drag is never the only way: the area keeps its button." An area that takes
    // rows and has no button is a mistake of the app's (spec section 16); one with its button is none.
    @Test func anEmptyAreaThatTakesRowsWithoutAButtonIsAMistake() throws {
        let heard = Heard()
        let hear: @Sendable (String) -> Void = { heard.add($0) }
        Mistake.$heard.withValue(hear) {
            _ = EmptyState("No clips on the timeline", "Drag clips here.").takesRows(hint: "Let go.") { _, _ in }
                .build()
            _ = EmptyState("No clips on the timeline", "Drag clips here.") { Button("Add the clips") {} }
                .takesRows(hint: "Let go.") { _, _ in }.build()
        }
        #expect(heard.all == [Words.dropWithoutButton])
    }

    // A tree's rows are things inside things, and no places in a list of the app's: the area does not take
    // them, rather than give places the app does not hold.
    @Test func rowsOfATreeAreNotTakenByAnEmptyArea() throws {
        let taken = Value<[String]>([])
        let inside = ["fruit": ListValue(["apple", "pear"])]
        let tree = Tree(
            ListValue(["fruit", "tools"]), holds: { inside[$0] != nil }, children: { inside[$0] ?? ListValue([]) },
            open: Value(["fruit"]), selected: Value<Set<String>>([]), named: "Things", reorder: true,
            row: { Text($0, verbatim: true) })
        let (surface, area, from, over) = try beside(tree, taken)
        surface.pointerDown(at: CGPoint(x: from.x, y: from.y + look.theme[.sizeRow]))
        surface.pointerDragged(to: over)
        #expect(!area.isTarget)
        surface.pointerUp(at: over)
        #expect(taken.value.isEmpty)
    }

    // CONTROLS, "Workspace tabs": "On a trackpad, a sideways swipe on the title bar." SPEC 8: "A sideways swipe on
    // the title bar brings the next workspace".
    @Test func aSwipeOnTheTitleBarBringsTheNextWorkspace() throws {
        let (current, swipes) = (Value("edit"), Value(true))
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.commands = CommandBook { [] }
        surface.adopt(
            Chrome.node(
                for: Window("app") {
                    Workspaces(current: current, swipes: swipes) {
                        Workspace("edit") { Panel("stage") { Text("the stage") } }
                        Workspace("design") { Panel("canvas") { Text("drawing") } }
                        Workspace("sound") { Panel("mixer") { Text("levels") } }
                    }
                }))
        surface.layoutSubtreeIfNeeded()
        let bar = CGPoint(x: 300, y: look.theme[.sizeBar] / 2)
        #expect(surface.gesture(.swipe(.left), at: bar))
        #expect(current.value == "design")
        #expect(surface.gesture(.swipe(.right), at: bar))
        #expect(surface.gesture(.swipe(.right), at: bar))
        #expect(current.value == "sound")
        // An up or a down swipe is not sideways: it moves to no other workspace.
        #expect(!surface.gesture(.swipe(.up), at: bar) && !surface.gesture(.swipe(.down), at: bar))
        #expect(current.value == "sound")
        // On the content a swipe is the content's.
        #expect(!surface.gesture(.swipe(.left), at: CGPoint(x: 300, y: 300)))
        #expect(current.value == "sound")
        // The user can turn it off.
        swipes.value = false
        #expect(!surface.gesture(.swipe(.left), at: bar))
        #expect(current.value == "sound")
    }

    // A problem of the settings file is said in the window, in the status line. CONTROLS, "Hint": "With nothing under
    // the pointer it shows the app's own line."
    @Test func aProblemOfTheSettingsFileIsSaidInTheStatusLine() throws {
        let own = Value("")
        let surface = Surface(look: look, size: CGSize(width: 500, height: 200))
        let root = Column { Hint(own) }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let hint = try #require(find(HintNode.self, in: root))
        #expect(hint.shown.line.isEmpty)
        surface.notice = Words.settingsNotKept(Words.settingsTooMuch)
        #expect(hint.shown.line == Words.settingsNotKept(Words.settingsTooMuch))
        #expect(surface.said == Words.settingsNotKept(Words.settingsTooMuch))
        // The app's own line comes first.
        own.value = "saved"
        #expect(hint.shown.line == "saved")
        // A problem is said once, not each time its line shows again; another one after it is said too.
        surface.said = ""
        own.value = ""
        #expect(hint.shown.line == Words.settingsNotKept(Words.settingsTooMuch) && surface.said.isEmpty)
        surface.notice = Words.settingsBroken("settings.broken.json")
        #expect(hint.shown.line == surface.notice && surface.said == surface.notice)
    }

    // SPEC 8 and 14: a problem of the settings file is said in the window, also in one whose status line has no
    // hint, or that has no status line: the kit then draws one for it, and only while there is such a problem.
    @Test(arguments: [false, true]) func aProblemOfTheSettingsFileIsSaidInAWindowWithoutAHint(status: Bool) throws {
        let window = Window("Notes") {
            Text("A note")
        } status: {
            if status { Text("12 notes") }
        }
        let surface = Surface(look: look, size: CGSize(width: 500, height: 300))
        let root = Chrome.node(for: window)
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let rows = root.children.map(\.frame)
        #expect(find(HintNode.self, in: root) == nil, "no line of its own while there is nothing to say")
        surface.notice = Words.settingsNotKept(Words.settingsTooMuch)
        surface.layoutSubtreeIfNeeded()
        let hint = try #require(find(HintNode.self, in: root))
        #expect(hint.shown.line == Words.settingsNotKept(Words.settingsTooMuch))
        #expect(hint.frame.height > 0 && surface.bounds.contains(hint.frame))
        surface.notice = ""
        surface.layoutSubtreeIfNeeded()
        #expect(root.children.map(\.frame) == rows, "the window looks as before")
    }

    // The same through the program: a file it could not read when it started, and a write that fails while it
    // runs, reach the status line of each window open.
    @Test(.timeLimit(.minutes(10))) func aProblemOfTheSettingsFileAtTheStartAndAtAWriteReachesTheWindow() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mullion-notice-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not settings {".utf8).write(to: folder.appending(path: "settings.json"))
        let program = Program(look: look, settings: Settings(folder: folder), undo: .builtIn, driven: true)
        program.open(
            Window("notes", width: 300, height: 200) {
            } status: {
                Hint()
            })
        let surface = try #require(program.hosts.first?.surface)
        surface.layoutSubtreeIfNeeded()
        let hint = try #require(find(HintNode.self, in: surface.root))
        #expect(hint.shown.line == Words.settingsBroken("settings.broken.json"))
        // A set too large for the next start to read is not written, and the window says so.
        let keys = Dictionary(uniqueKeysWithValues: (0..<4000).map { ("clip.command.number.\($0)", [Key("k")]) })
        program.settings.keep(keySet: "Set 0", own: (0..<12).map { ShortcutSet("Set \($0)", keys: keys) })
        program.settings.save()
        program.settings.wait()
        let failed = Words.settingsNotKept(Words.settingsTooMuch)
        while hint.shown.line != failed, !Task.isCancelled { await Task.yield() }
        #expect(hint.shown.line == failed)
        program.hosts.first?.window.close()
    }

    /// A switch that says in its hint what a press will do, and names the area a change draws.
    struct Mute: CustomPart {
        let isMuted: Value<Bool>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) { painter.fill(CGRect(origin: .zero, size: size), .card) }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            let hint = isMuted.value ? "plays the track again" : "mutes the track"
            return ReaderItem(
                name: "track",
                items: [ReaderItem(.button, name: "mute", hint: hint, box: CGRect(origin: .zero, size: size))])
        }
        var follows: [Follow] { [Follow(isMuted) { _, _ in CGRect(x: 0, y: 0, width: 10, height: 10) }] }
    }

    // "The hint and the open tooltip change with" the part under a pointer that rests. The area a part names for a
    // change says what is drawn, not what the part says of itself.
    @Test func aChangeThatDrawsAnAreaChangesTheHintAndTheTooltip() throws {
        let isMuted = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.show(Column { Mute(isMuted: isMuted) })
        surface.drawNow()
        surface.pointerMoved(to: CGPoint(x: 50, y: 20))
        surface.beats.fireAll()
        #expect(surface.toldNow?.line == "mutes the track" && surface.tip?.told.line == "mutes the track")
        isMuted.value = true
        surface.drawNow()
        #expect(surface.toldNow?.line == "plays the track again")
        #expect(surface.tip?.told.line == "plays the track again")
    }

    // The pointer rests, and the content goes on under it: the part is told where the pointer is on it now, and that it is
    // on it no more.
    @Test func aPartThatIsScrolledFromUnderThePointerIsTold() throws {
        let told = Value<[CGPoint?]>([])
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(
            Scroll {
                Pointed(told: told)
                for _ in 0..<20 { Text("more") }
            })
        surface.drawNow()
        func find(_ node: Node) -> ScrollNode? { node as? ScrollNode ?? node.children.lazy.compactMap(find).first }
        let area = try #require(surface.root.flatMap(find))
        surface.pointerMoved(to: CGPoint(x: 10, y: 20))
        told.value = []
        area.move(to: 10)
        surface.drawNow()
        #expect(told.value == [CGPoint(x: 10, y: 30)])
        area.move(to: 60)
        surface.drawNow()
        #expect(told.value == [CGPoint(x: 10, y: 30), nil])
    }

    struct Pointed: CustomPart {
        let told: Value<[CGPoint?]>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func pointerMoved(to point: CGPoint?, in size: CGSize, _ theme: Theme) { told.value.append(point) }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem { ReaderItem(name: "track") }
    }

    /// A part that tries something out while the pointer or the keyboard is on it.
    struct Trying: CustomPart {
        let told: Value<[String]>

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 100, height: 40) }
        func draw(_ painter: Painter, in size: CGSize) {}
        func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
        func pointerMoved(to point: CGPoint?, in size: CGSize, _ theme: Theme) {
            if point == nil { told.value.append("pointer") }
        }
        func keyboardLeft() { told.value.append("keyboard") }
        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            ReaderItem(name: "blend", items: [ReaderItem(name: "add", box: CGRect(origin: .zero, size: size))])
        }
    }

    // What a part tries out ends with the pointer and with the keyboard, also where the part itself goes, as when a key
    // opens another tab.
    @Test func aPartIsToldThatTheKeyboardLeftAndThatItWent() throws {
        let (told, name) = (Value<[String]>([]), Value("text"))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.show(
            Column {
                Trying(told: told)
                TextField("Name", text: name)
            })
        surface.drawNow()
        surface.keyPressed(.tab)
        #expect(surface.focused is CustomNode && told.value.isEmpty)
        surface.keyPressed(.tab)
        #expect(told.value == ["keyboard"], "once, when it left")
        surface.focus(find(CustomNode.self, in: surface.root))
        surface.pointerMoved(to: CGPoint(x: 10, y: 10))
        told.value = []
        surface.show(Column { Text("another tab") })
        surface.drawNow()
        #expect(told.value.sorted() == ["keyboard", "pointer"], "once each, when the part went")
    }

    // SPEC 11: "What it shows only under the pointer goes when the pointer does: the part is told each point the pointer
    // rests on or passes, and once that it left", also where the part itself went from under it.
    @Test func aPartIsToldWhereThePointerIsAndThatItLeft() throws {
        let (told, shows) = (Value<[CGPoint?]>([]), Value(true))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        surface.show(
            Column {
                Switcher(shows) { shows in if shows { Pointed(told: told) } }
                Button("b") {}
            })
        surface.drawNow()
        func moves(_ work: () -> Void) -> [CGPoint?] {
            told.value = []
            work()
            surface.drawNow()
            return told.value
        }
        let (one, two) = (CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 20))
        #expect(moves { surface.pointerMoved(to: one) } == [one])
        #expect(moves { surface.pointerMoved(to: two) } == [two])
        // Out of the window, onto another control, and beside every control: once each.
        #expect(moves { surface.pointerMoved(to: nil) } == [nil])
        #expect(moves { surface.pointerMoved(to: nil) } == [])
        for away in [CGPoint(x: 10, y: 60), CGPoint(x: 290, y: 190)] {
            surface.pointerMoved(to: one)
            #expect(moves { surface.pointerMoved(to: away) } == [nil])
            #expect(moves { surface.pointerMoved(to: away) } == [])
        }
        // A press that is dragged out and let go there.
        surface.pointerMoved(to: one)
        surface.pointerDown(at: one)
        #expect(
            moves {
                surface.pointerDragged(to: CGPoint(x: 290, y: 190))
                surface.pointerUp(at: CGPoint(x: 290, y: 190))
            } == [nil])
        // The part goes while the pointer rests on it.
        surface.pointerMoved(to: one)
        #expect(moves { shows.value = false } == [nil])
        #expect(moves { surface.pointerMoved(to: two) } == [])
    }

    // SPEC 11, "Hosted": "With `wears` the view is dressed in the theme": once at first and at each change, and never again
    // once it left.
    @Test func aHostedViewIsGivenTheThemeAndItsChanges() throws {
        let told = Value<[String]>([])
        let there = Value(true)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        look.choose(.pinned("dark"))
        surface.show(
            Switcher(there) { there in
                if there {
                    Hosted("view", view: NSView(), wears: { told.value.append("\($0.name) \($0[.textBody])") })
                        .width(.fixed(50)).height(.fixed(50))
                }
            })
        surface.layoutSubtreeIfNeeded()
        let body = look.theme[.textBody]
        #expect(told.value == ["dark \(body)"])
        look.choose(.pinned("light"))
        #expect(told.value.last == "light \(body)" && told.value.count == 2)
        look.setTextStep(look.theme.textSteps.indices.last)
        #expect(
            told.value.count == 3 && told.value.last == "light \(look.theme[.textBody])" && look.theme[.textBody] > body
        )
        there.value = false
        look.choose(.pinned("dark"))
        #expect(told.value.count == 3)
        look.setTextStep(nil)
    }

    @Test func theFacesOfTheThemeAreGivenToAView() {
        let theme = look.theme
        let (plain, bold, prose) = (theme.font(), theme.font(bold: true), theme.font(.textProse, face: .prose))
        #expect(plain.familyName == theme[.fontMono] && plain.pointSize == theme[.textBody])
        #expect(prose.familyName == theme[.fontProse] && prose.pointSize == theme[.textProse])
        #expect(
            bold.fontDescriptor.symbolicTraits.contains(.bold) && !plain.fontDescriptor.symbolicTraits.contains(.bold))
        #expect(
            plain == look.fonts.face(family: theme[.fontMono], size: theme[.textBody], bold: false, evenDigits: true)
                as NSFont)
    }

    // A part that is as wide as its words is asked for its size before it draws: the theme gives the width the painter has.
    @Test func theThemeMeasuresATextAsThePainterDrawsIt() {
        let (theme, fonts) = (look.theme, look.fonts)
        #expect(theme.width(of: "") == 0)
        #expect(
            theme.width(of: "12 open")
                == fonts.width(of: "12 open", family: theme[.fontMono], size: theme[.textBody], bold: false))
        #expect(
            theme.width(of: "Wide words", size: .textProse, face: .prose, bold: true)
                == fonts.width(
                    of: "Wide words", family: theme[.fontProse], size: theme[.textProse], bold: true, evenDigits: false)
        )
    }
}
