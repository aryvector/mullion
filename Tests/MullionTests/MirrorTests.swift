import AppKit
import Testing

@testable import Mullion

/// Spec section 5: "In a right-to-left window a control is turned round inside its own box". Section 10:
/// "wrapped lines start at the right in a right-to-left language".
@MainActor @Suite struct Mirroring {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// Shows the parts in a padded column on a surface that reads from the right, when `mirrored`.
    private func show(mirrored: Bool = true, @Parts _ parts: () -> [any Part]) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.mirrored = mirrored
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func leaves(_ node: Node) -> [Node] { node.children.isEmpty ? [node] : node.children.flatMap(leaves) }
        return (surface, leaves(root))
    }

    private func picture(_ surface: Surface) throws -> Picture {
        let image = try #require(surface.picture())
        return try #require(Picture(image))
    }

    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    // The arrow that points on in the reading order is the left one.
    @Test func leftIsMoreOnASliderThatReadsFromTheRight() {
        let opacity = Value(0.5)
        let (surface, _) = show { Slider("Opacity", number: opacity, range: 0...1, step: 0.05) }
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.left))
        #expect(near(opacity.value, 0.55))
        surface.keyPressed(Key.right.holding(.shift))
        #expect(near(opacity.value, 0.05))
        // Home and end are ends of the range, not sides of the window.
        surface.keyPressed(.end)
        #expect(opacity.value == 1)
    }

    // Its track runs from the right: a press near the right end is a low number.
    @Test func aSliderThatReadsFromTheRightFollowsThePointerFromTheRight() throws {
        let zoom = Value(0.2)
        let (surface, nodes) = show { Slider("Zoom", number: zoom, range: 0...1, step: 0.01) }
        let slider = try #require(nodes.first as? SliderNode)
        let track = slider.onSurface(slider.track)
        func point(_ part: Double) -> CGPoint { CGPoint(x: track.maxX - track.width * part, y: track.midY) }
        surface.pointerDown(at: point(0.75))
        #expect(near(zoom.value, 0.75))
        surface.pointerDragged(to: point(0.1))
        #expect(near(zoom.value, 0.1))
        surface.pointerUp(at: point(0.1))
        // And it is drawn there: the filled part of the track lies at its right end.
        let shot = try picture(surface)
        func pixel(_ part: Double) -> [UInt8] { shot.pixel(Int(point(part).x * 2), Int(track.midY * 2)) }
        #expect(pixel(0.03) != pixel(0.6))
        let plain = show(mirrored: false) { Slider("Zoom", number: Value(0.1), range: 0...1, step: 0.01) }
        let other = try #require(plain.nodes.first as? SliderNode)
        let there = other.onSurface(other.track)
        let flat = try picture(plain.surface)
        #expect(pixel(0.03) == flat.pixel(Int((there.minX + there.width * 0.03) * 2), Int(there.midY * 2)))
        #expect(pixel(0.6) == flat.pixel(Int((there.minX + there.width * 0.6) * 2), Int(there.midY * 2)))
    }

    // A tick box has its box at the leading edge, which is the right one: the ring, the pointer's area and
    // what a screen reader is told stand there.
    @Test func aTickBoxThatReadsFromTheRightHasItsBoxAtTheRight() throws {
        let on = Value(false)
        let (surface, nodes) = show { TickBox("Snap", on: on).width(.fill) }
        let box = try #require(nodes.first as? TickBoxNode)
        let ring = box.onSurface(box.ringBox)
        #expect(ring.maxX == box.frame.maxX)
        #expect(ring.width < box.frame.width / 2)
        // The outline is drawn where the ring is.
        let shot = try picture(surface)
        let edge = shot.pixel(Int(ring.maxX * 2) - 1, Int(ring.midY * 2))
        #expect(edge == look.theme[.edge].pixel)
        #expect(shot.pixel(Int(box.frame.minX * 2) + 1, Int(ring.midY * 2)) != look.theme[.edge].pixel)
        surface.pointerDown(at: CGPoint(x: ring.midX, y: ring.midY))
        surface.pointerUp(at: CGPoint(x: ring.midX, y: ring.midY))
        #expect(on.value)
    }

    // "wrapped lines start at the right": the short last line stands at the right edge of the text.
    @Test func wrappedLinesStartAtTheRight() throws {
        let words = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen"
        func inked(mirrored: Bool) throws -> (left: Bool, right: Bool) {
            let (surface, nodes) = show(mirrored: mirrored) { Text(words + " end", lines: .wrap).width(.fill) }
            let text = try #require(nodes.first as? TextNode)
            let shot = try picture(surface)
            // The last line of the text: is anything drawn in its first and in its last tenth? The corner
            // of the window shows what nothing drawn looks like.
            let ground = shot.pixel(1, 1)
            let row = Int((text.frame.maxY - look.theme.lineHeight() / 2) * 2)
            func drawn(_ from: Double, _ to: Double) -> Bool {
                for x in Int(from * 2)..<Int(to * 2) {
                    for y in row - 6...row + 6 where shot.pixel(x, y) != ground { return true }
                }
                return false
            }
            let tenth = text.frame.width / 10
            return (drawn(text.frame.minX, text.frame.minX + tenth), drawn(text.frame.maxX - tenth, text.frame.maxX))
        }
        let (plain, turned) = (try inked(mirrored: false), try inked(mirrored: true))
        #expect(plain.left && !plain.right)
        #expect(turned.right && !turned.left)
    }

    // A progress bar fills from the leading edge.
    @Test func aProgressBarThatReadsFromTheRightFillsFromTheRight() throws {
        let (surface, nodes) = show { Progress(done: Value<Double?>(0.25)).width(.fill) }
        let progress = try #require(nodes.first as? ProgressNode)
        let bar = progress.onSurface(progress.bar)
        let shot = try picture(surface)
        #expect(shot.pixel(Int((bar.maxX - bar.width * 0.1) * 2), Int(bar.midY * 2)) == look.theme[.accent].pixel)
        #expect(shot.pixel(Int((bar.minX + bar.width * 0.1) * 2), Int(bar.midY * 2)) == look.theme[.track].pixel)
    }

    // MARK: Parts drawn and worked from right to left

    /// The x of every column of the picture, in points, where a pixel of `color` lies in `box`, each channel
    /// within `within` of it: a stroke's edge is not the colour itself.
    private func columns(of color: Token<Color>, in box: CGRect, _ shot: Picture, within: Int = 0) -> [Double] {
        let want = look.theme[color].pixel
        var found: [Double] = []
        func near(_ pixel: [UInt8]) -> Bool { zip(pixel, want).allSatisfy { abs(Int($0) - Int($1)) <= within } }
        for x in Int(box.minX * 2)..<Int(box.maxX * 2) {
            for y in Int(box.minY * 2)..<Int(box.maxY * 2) where near(shot.pixel(x, y)) {
                found.append(Double(x) / 2)
                break
            }
        }
        return found
    }

    // An inline message reads from the right: its mark and its word at the right, its next step at the left,
    // and nothing drawn over another.
    @Test func aMessageThatReadsFromTheRightHasItsMarkAtTheRightAndItsStepAtTheLeft() throws {
        let (surface, _) = show { Message(.problem, "the disk is full", dismissible: true).width(.fill) }
        let message = try #require(find(MessageNode.self, in: surface.root))
        let button = try #require(find(ButtonNode.self, in: message))
        #expect(button.frame.maxX < message.frame.midX)
        // Inside the outline, the word "problem" and its mark are in `color.bad`: at the right end.
        let inside = message.frame.insetBy(dx: 3, dy: 3)
        let bad = columns(of: .bad, in: inside, try picture(surface))
        #expect((bad.max() ?? 0) > message.frame.maxX - 40)
        #expect((bad.min() ?? 0) > button.frame.maxX)
    }

    // A tree's fold arrow stands at the right, each level is indented from the right, a press where the arrow
    // is drawn folds, and the left arrow unfolds.
    @Test func aTreeThatReadsFromTheRightHasItsArrowsAtTheRight() throws {
        let open = Value(Set<String>())
        let (surface, _) = show {
            Tree(
                ListValue(["parts", "loose"]), holds: { $0 == "parts" },
                children: { $0 == "parts" ? ListValue(["wheel"]) : ListValue([]) }, open: open,
                selected: Value<String?>(nil), named: "Parts", row: { Text($0, verbatim: true) }
            ).width(.fill)
        }
        let rows = try #require(find(RowsNode.self, in: surface.root))
        let pitch = look.theme[.sizeRow]
        let first = CGRect(x: rows.frame.minX, y: rows.frame.minY, width: rows.frame.width, height: pitch)
        let arrow = columns(of: .muted, in: first, try picture(surface))
        #expect(!arrow.isEmpty && arrow.allSatisfy { $0 > rows.frame.maxX - 40 })
        // A press on the arrow, where it is drawn.
        let middle = CGPoint(x: ((arrow.min() ?? 0) + (arrow.max() ?? 0)) / 2, y: first.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(open.value == ["parts"])
        surface.layoutSubtreeIfNeeded()
        let texts = rows.children.compactMap { find(TextNode.self, in: $0) }.sorted { $0.frame.minY < $1.frame.minY }
        #expect(texts.count == 3)
        if texts.count == 3 { #expect(texts[1].frame.maxX < texts[0].frame.maxX) }
        // The keys: the first row has the keyboard; right folds it, left unfolds it.
        surface.keyPressed(.tab)
        surface.keyPressed(.down)
        surface.keyPressed(.right)
        #expect(open.value.isEmpty)
        surface.keyPressed(.left)
        #expect(open.value == ["parts"])
    }

    // SPEC 5: "Leading and trailing, not left and right"; CONTROLS, "Panel": the folded arrow "points along the
    // reading direction". A folded row of a tree points the same way: to the left, read from the right.
    @Test func aFoldedRowOfATreeThatReadsFromTheRightPointsLeft() throws {
        for mirrored in [false, true] {
            let (surface, _) = show(mirrored: mirrored) {
                Tree(
                    ListValue(["parts"]), holds: { _ in true }, children: { _ in ListValue(["wheel"]) },
                    open: Value(Set<String>()), selected: Value<String?>(nil), named: "Parts",
                    row: { Text($0, verbatim: true) }
                ).width(.fill)
            }
            let rows = try #require(find(RowsNode.self, in: surface.root))
            let row = CGRect(
                x: rows.frame.minX, y: rows.frame.minY, width: rows.frame.width, height: look.theme[.sizeRow])
            let shot = try picture(surface)
            let want = look.theme[.muted].pixel
            // The arrow's pixels, in pixels of the picture.
            var points: [(x: Int, y: Int)] = []
            for x in Int(row.minX * 2)..<Int(row.maxX * 2) {
                for y in Int(row.minY * 2)..<Int(row.maxY * 2) where shot.pixel(x, y) == want { points.append((x, y)) }
            }
            let (low, high) = (points.map(\.y).min() ?? 0, points.map(\.y).max() ?? 0)
            let middle = Double(low + high) / 2
            // The tip is the end of the arrow that stands at its middle height.
            let tip = points.filter { abs(Double($0.y) - middle) <= 1 }.map(\.x)
            let ends = points.filter { $0.y == low || $0.y == high }.map(\.x)
            let pointsLeft = (tip.min() ?? 0) < (ends.min() ?? 0)
            #expect(!points.isEmpty && pointsLeft == mirrored, "mirrored \(mirrored)")
        }
    }

    // A menu hangs to the left of where it was opened, its names stand at the right, a submenu opens to the
    // left, and the left arrow opens it.
    @Test func aMenuThatReadsFromTheRightOpensToTheLeft() throws {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 400))
        surface.mirrored = true
        surface.commands = CommandBook {
            [Command("a.one", name: "One") {}, Command("a.two", name: "Two") {}, Command("a.three", name: "Three") {}]
        }
        let menu = Menu(["a.one", .submenu("More", ["a.two", "a.three"])])
        surface.adopt(Column { Text("a clip").menu(menu).width(.fill) }.padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        let point = CGPoint(x: 300, y: 20)
        surface.menuAsked(at: point)
        surface.layoutSubtreeIfNeeded()
        func menus() -> [MenuNode] {
            surface.layoutSubtreeIfNeeded()
            return (surface.overlay as? MenuStack)?.menus ?? []
        }
        let first = try #require(menus().first)
        #expect(first.frame.maxX <= point.x + 1)
        // "One" ends where the room of the tick begins, at the right end of its row.
        let row = first.row(0).offsetBy(dx: first.frame.minX, dy: first.frame.minY)
        let ink = columns(of: .ink, in: row.insetBy(dx: 2, dy: 2), try picture(surface))
        #expect((ink.max() ?? 0) > row.maxX - 30)
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        surface.keyPressed(.left)
        #expect(menus().count == 2)
        if let sub = menus().last, menus().count == 2 { #expect(sub.frame.maxX <= first.frame.minX + 1) }
        surface.keyPressed(.right)
        #expect(menus().count == 1)
    }

    // A heading's mark stands at the right end, with a space between it and the words.
    @Test func aHeadingThatReadsFromTheRightHasItsMarkAtTheRightApartFromItsWords() throws {
        let (surface, _) = show { Heading("say hello") }
        let heading = try #require(find(TextNode.self, in: surface.root))
        let shot = try picture(surface)
        let (mark, words) = (columns(of: .accent, in: heading.frame, shot), columns(of: .ink, in: heading.frame, shot))
        #expect((mark.max() ?? 0) > heading.frame.maxX - 5)
        #expect((words.max() ?? .infinity) < (mark.min() ?? 0) - 2)
    }

    // The arrow of the column a table is sorted by stands before its title, on the left.
    @Test func aTableThatReadsFromTheRightHasItsSortArrowLeftOfTheTitle() throws {
        let (surface, _) = show {
            Table(
                ListValue(["b", "a"]),
                columns: [TableColumn<String>("name", sorts: { $0 < $1 }) { Text($0, verbatim: true) }],
                selected: Value<Int?>(nil), sortedBy: Value<TableSort?>(TableSort("name")), named: "Letters")
        }
        let head = try #require(find(TableHeadNode.self, in: surface.root))
        let ink = columns(of: .ink, in: head.frame.insetBy(dx: 0, dy: 2), try picture(surface))
        // Title and arrow are both in ink: the leftmost ink is the arrow, a gap before the title.
        let gaps = zip(ink, ink.dropFirst()).map { $1 - $0 }
        let widest = try #require(gaps.indices.max { gaps[$0] < gaps[$1] })
        #expect(ink[widest] - (ink.first ?? 0) < look.theme[.sizeIcon] + 1)
        #expect((ink.last ?? 0) > head.frame.maxX - look.theme[RowNode.inset] - 4)
    }

    // SPEC 5: a table's columns and its sideways scroll mirror. Columns wider than the table start at its right
    // edge, with the bar's thumb there; a scroll toward the end shows the columns at the left.
    @Test func aWideTableThatReadsFromTheRightStartsAtItsRightEdge() throws {
        let (surface, _) = show {
            Table(
                ListValue(["a", "b"]),
                columns: (0..<4).map { place in
                    TableColumn<String>("column \(place)", width: .fixed(200)) { Text($0, verbatim: true) }
                },
                selected: Value<Int?>(nil), named: "Letters")
        }
        let table = try #require(find(TableNode.self, in: surface.root))
        let first = try #require(table.columns.box(of: 0))
        #expect(abs(first.start + first.width - table.frame.width) < 0.5, "\(first)")
        #expect(table.scroll(by: CGSize(width: 1e4, height: 0)))
        surface.layoutSubtreeIfNeeded()
        let last = try #require(table.columns.box(of: 3))
        #expect(abs(last.start) < 0.5, "\(last)")
    }

    // A picture that failed shows its mark at the right, its name before it.
    @Test func aPictureThatFailedReadsFromTheRight() async throws {
        let missing = URL(fileURLWithPath: "/nothing/here.png")
        let (surface, _) = show {
            Mullion.Picture(file: missing, name: "missing file").width(.fixed(200)).height(.fixed(80))
        }
        let node = try #require(find(PictureNode.self, in: surface.root))
        await look.pictures.idle()
        #expect(node.state == .failed)
        let bad = columns(of: .bad, in: node.frame, try picture(surface), within: 24)
        #expect(!bad.isEmpty && bad.allSatisfy { $0 > node.frame.maxX - 40 })
    }

    // MARK: The rest of SPEC 5's sentence: "So it is for every control, a text, the progress bar, the meter
    // and the hint line", its tooltip's place and what a screen reader is told of its place; "Not turned: the
    // text fields ... an icon that points a way".

    /// The pixels of `box`, row by row, in a picture at scale 2.
    private func pixels(in box: CGRect, _ shot: Picture) -> [[UInt8]] {
        (Int(box.minY * 2)..<Int(box.maxY * 2)).flatMap { y in
            (Int(box.minX * 2)..<Int(box.maxX * 2)).map { x in shot.pixel(x, y) }
        }
    }

    /// True where something other than the ground is drawn in the first and in the last fifth of `box`.
    private func inkedEnds(of box: CGRect, _ shot: Picture) -> (start: Bool, end: Bool) {
        let ground = shot.pixel(1, 1)
        func drawn(_ from: Double, _ to: Double) -> Bool {
            for x in Int(from * 2)..<Int(to * 2) {
                for y in Int(box.minY * 2)..<Int(box.maxY * 2) where shot.pixel(x, y) != ground { return true }
            }
            return false
        }
        let fifth = box.width / 5
        return (drawn(box.minX, box.minX + fifth), drawn(box.maxX - fifth, box.maxX))
    }

    // A meter lights its segments from the leading edge: the first lit segment is at the right.
    @Test func aMeterThatReadsFromTheRightLightsFromTheRight() throws {
        let (surface, _) = show { Meter("Level", level: Value(0.25)) }
        let meter = try #require(find(MeterNode.self, in: surface.root))
        let (first, last) = try (#require(meter.segments.first), #require(meter.segments.last))
        let shot = try picture(surface)
        func at(_ segment: CGRect) -> [UInt8] {
            shot.pixel(Int((meter.frame.maxX - segment.midX) * 2), Int((meter.frame.minY + segment.midY) * 2))
        }
        #expect(at(first) == look.theme[.accent].pixel)
        #expect(at(last) != look.theme[.accent].pixel)
    }

    // The hint line writes its words from the right.
    @Test func theHintLineThatReadsFromTheRightWritesFromTheRight() throws {
        let said = Value("saved")
        for mirrored in [false, true] {
            let (surface, _) = show(mirrored: mirrored) { Hint(said).width(.fill) }
            let hint = try #require(find(HintNode.self, in: surface.root))
            let ends = inkedEnds(of: hint.frame, try picture(surface))
            #expect(ends.start != mirrored && ends.end == mirrored, "mirrored: \(mirrored)")
        }
    }

    // A tooltip stands at the leading edge of its part, which is its right edge.
    @Test func aTooltipStandsAtTheRightEdgeOfItsPart() throws {
        for mirrored in [false, true] {
            let (surface, _) = show(mirrored: mirrored) { Button("Save the project") {}.hint("Saves it.") }
            let button = try #require(find(ButtonNode.self, in: surface.root))
            surface.showTip(Told(name: "Save the project", key: nil, line: "Saves it."), for: button)
            surface.layoutSubtreeIfNeeded()
            let tip = try #require(surface.tip)
            if mirrored {
                #expect(abs(tip.frame.maxX - button.frame.maxX) < 1, "\(tip.frame) against \(button.frame)")
            } else {
                #expect(abs(tip.frame.minX - button.frame.minX) < 1, "\(tip.frame) against \(button.frame)")
            }
        }
    }

    // What a screen reader is told of each option's place: the first option, first in reading order, is at
    // the right.
    @Test func aScreenReaderIsToldTheMirroredPlaceOfEachOption() throws {
        let (surface, _) = show { Choice("Size", options: ["small", "middle", "large"], selected: Value(0)) }
        let told = (surface.accessibilityChildren() ?? []).compactMap { $0 as? ItemElement }
        let options = told.flatMap { ($0.accessibilityChildren() ?? []).compactMap { $0 as? ItemElement } }
        let boxes = (options.isEmpty ? told : options).filter {
            ["small", "middle", "large"].contains($0.accessibilityLabel() ?? "")
        }
        #expect(boxes.map { $0.accessibilityLabel() ?? "" } == ["small", "middle", "large"])
        let xs = boxes.map(\.box.midX)
        #expect(xs == xs.sorted(by: >), "\(xs)")
    }

    // Not turned: a text field and a search field keep their label, icon and buttons where a window that reads
    // from the left has them; an icon that points a way keeps its way.
    @Test func textFieldsAndAnIconThatPointsAWayAreNotTurned() throws {
        func drawn(mirrored: Bool) throws -> [[[UInt8]]] {
            let (surface, _) = show(mirrored: mirrored) {
                TextField("Name", text: Value("a name")).width(.fill)
                SearchField("Find", text: Value("clip")).width(.fill)
                Icon(.play, name: "Play")
            }
            let shot = try picture(surface)
            let boxes: [CGRect] = [
                try #require(find(TextFieldNode.self, in: surface.root)).frame,
                try #require(find(SearchFieldNode.self, in: surface.root)).frame,
                try #require(find(IconNode.self, in: surface.root)).frame,
            ]
            return boxes.map { pixels(in: $0, shot) }
        }
        // The same pixels, within the levels of a picture test: the icon stands at another place, where its
        // edges fall otherwise on the pixels. Turned, its point would be on the other side.
        func off(_ one: [[UInt8]], _ other: [[UInt8]]) -> Int {
            zip(one, other).count { pair in zip(pair.0, pair.1).contains { abs(Int($0) - Int($1)) > Picture.levels } }
        }
        let (plain, turned) = (try drawn(mirrored: false), try drawn(mirrored: true))
        #expect(off(plain[0], turned[0]) == 0, "the text field")
        #expect(off(plain[1], turned[1]) == 0, "the search field")
        #expect(off(plain[2], turned[2]) == 0, "the icon")
    }

    // So for every control (spec section 5): the rows of command search read from the right, the name at
    // the right and the group and the key at the left, and a name's marked letters stay in their place in it.
    @Test func commandSearchReadsFromTheRight() throws {
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.mirrored = true
        surface.commands = CommandBook {
            [
                Command("clip.split", name: "Split clip", key: Key("k")) {},
                Command("clip.slip", name: "Slip clip", key: Key("j")) {},
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
        surface.adopt(Column { Text("a window") }.build())
        surface.layoutSubtreeIfNeeded()
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        let editor = try #require(surface.editor)
        editor.insertText("clip", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.layoutSubtreeIfNeeded()
        let rows = try #require(find(SearchRowsNode.self, in: surface.overlay))
        // The second row is not lit: its name in ink, the letters that matched in the accent colour.
        let item = rows.items[1]
        #expect(item.name == "Slip clip")
        let box = rows.onSurface(item.box)
        let shot = try picture(surface)
        let (ink, muted, accent) = (
            columns(of: .ink, in: box, shot), columns(of: .muted, in: box, shot), columns(of: .accent, in: box, shot)
        )
        #expect(!ink.isEmpty && !muted.isEmpty && !accent.isEmpty)
        #expect((muted.max() ?? 0) < (ink.min() ?? 0), "the group and the key at the left of the name")
        // "Slip clip" with "clip" marked: the marked letters end the name, at its right.
        #expect((accent.min() ?? 0) > (ink.min() ?? 0) && (accent.max() ?? 0) > (ink.max() ?? 0))
    }

    // The tooltip reads from the right: the name at the right, the key at the left.
    @Test func aTooltipReadsFromTheRight() throws {
        let (surface, nodes) = show { Button("first") {} }
        let button = try #require(nodes.first { $0 is ButtonNode } ?? nodes.first?.parent)
        surface.showTip(Told(name: "first", key: Key("k"), line: ""), for: button)
        surface.layoutSubtreeIfNeeded()
        let tip = try #require(surface.tip)
        let shot = try picture(surface)
        let inside = tip.frame.insetBy(dx: 2, dy: 2)
        let (ink, muted) = (columns(of: .ink, in: inside, shot), columns(of: .muted, in: inside, shot))
        #expect(!ink.isEmpty && !muted.isEmpty)
        #expect((muted.max() ?? 0) < (ink.min() ?? 0), "the key at the left of the name")
    }

    // CONTROLS, "Panel": folded, "the arrow points along the reading direction": from the right, it points
    // left.
    @Test(arguments: [false, true]) func aFoldedPanelsArrowPointsAlongTheReadingDirection(mirrored: Bool) throws {
        let (surface, _) = show(mirrored: mirrored) {
            Panel("kinds", count: Value(3), folded: Value(true)) { Text("window") }
        }
        let head = try #require(find(PanelHeadNode.self, in: surface.root))
        let box = head.onSurface(head.arrowBox)
        let shot = try picture(surface)
        let want = look.theme[.muted].pixel
        // How tall the arrow's line is in each column of pixels, from left to right.
        var tall: [(x: Int, count: Int)] = []
        for x in Int(box.minX * 2)..<Int(box.maxX * 2) {
            let count = (Int(box.minY * 2)..<Int(box.maxY * 2)).filter { y in
                zip(shot.pixel(x, y), want).allSatisfy { abs(Int($0) - Int($1)) <= 40 }
            }.count
            if count > 0 { tall.append((x, count)) }
        }
        // The point is the thinner end: at the right when it points right, at the left when it points left.
        let (first, last) = (try #require(tall.first).count, try #require(tall.last).count)
        #expect(mirrored ? first < last : first > last)
    }
}
