import AppKit
import Testing

@testable import Mullion

// CONTROLS, "True of every control", held for each control in turn, and the looks of single states that no
// other suite reads. The numbers come from the bundled tokens: `size.target` 24, `line.focus` 2.

@MainActor @Suite struct States {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(_ part: any Part) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 240))
        let root = Column { part }.padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        return (surface, all(root))
    }

    private func shot(_ surface: Surface) throws -> Picture {
        let image = try #require(surface.picture())
        return try #require(Picture(image))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func pixel(_ picture: Picture, _ x: Double, _ y: Double) -> [UInt8] {
        picture.pixel(Int(x * 2), Int(y * 2))
    }

    /// How many pixels of a box on the surface pass.
    private func count(_ picture: Picture, in box: CGRect, _ passes: ([UInt8]) -> Bool) -> Int {
        let columns = max(Int(box.minX * 2), 0)..<min(Int(box.maxX * 2), picture.width)
        let rows = max(Int(box.minY * 2), 0)..<min(Int(box.maxY * 2), picture.height)
        return rows.reduce(0) { sum, y in sum + columns.count { passes(picture.pixel($0, y)) } }
    }

    /// How many pixels of a box differ from the pixel at its corner: what is drawn in it, whatever its colour.
    private func inked(_ picture: Picture, in box: CGRect) -> Int {
        let ground = pixel(picture, box.minX, box.minY)
        return count(picture, in: box) { $0 != ground }
    }

    private func whole(_ surface: Surface) -> CGRect { CGRect(origin: .zero, size: surface.bounds.size) }

    /// The box a part draws, on the surface.
    private func box(_ node: Node) -> CGRect { node.ringBox.offsetBy(dx: node.frame.minX, dy: node.frame.minY) }

    /// The first part that takes the focus.
    private func stop(_ nodes: [Node]) throws -> Node {
        let stops = nodes.filter { $0.takesFocus }
        return try #require(stops.first)
    }

    /// One of every control that takes the focus, each under its name.
    private func every(when on: Value<Bool>) -> [(name: String, part: any Part)] {
        [
            ("button", Button("Go", when: on) {}),
            ("main button", Button("Go", style: .main, when: on) {}),
            ("bare button", Button("Go", style: .bare, when: on) {}),
            ("toggle button", ToggleButton("Snap", on: Value(true), when: on)),
            ("link", Link("Open", when: on) {}),
            ("tick box", TickBox("Bold", on: Value(true), when: on)),
            ("switch", Switch("Wrap", on: Value(true), when: on)),
            ("choice in a row", Choice("When", options: ["Hold", "Leave"], selected: Value(0), when: on)),
            (
                "choice in a list",
                Choice("When", options: ["Hold", "Leave"], selected: Value(0), shape: .list, when: on)
            ),
            ("select", Select("Case", options: ["Upper", "Lower"], selected: Value(0), when: on)),
            ("text field", TextField("Name", text: Value("Hold"), when: on)),
            ("text area", TextArea("Notes", text: Value("Hold"), when: on)),
            ("number field", NumberField("Size", number: Value(3), when: on)),
            ("search field", SearchField("Find", text: Value("Hold"), when: on)),
            ("key field", KeyField("Key", key: Value<Key?>(.command("k")), when: on)),
            ("colour field", ColorField("Fill", color: Value(.token(.accent)), when: on)),
            ("slider", Slider("Zoom", number: Value(0.5), when: on)),
        ]
    }

    // "Its focus ring is `line.focus` in `color.focus`, outside its edge." The focus is always visible.
    @Test func everyControlShowsItsFocusRingOutsideItsEdge() throws {
        let focus = bytes(.focus)
        for (name, part) in every(when: Value(true)) {
            let (surface, _) = show(part)
            surface.keyPressed(.tab)
            let first = try #require(surface.focused, "\(name) takes no focus")
            var stop = first
            repeat {
                // The ring's four sides, each read inside its own width.
                let ring = stop.ring(in: look.theme)
                let picture = try shot(surface)
                #expect(pixel(picture, ring.minX + 0.5, ring.midY) == focus, "\(name), leading side")
                #expect(pixel(picture, ring.maxX - 1, ring.midY) == focus, "\(name), trailing side")
                #expect(pixel(picture, ring.midX, ring.minY + 0.5) == focus, "\(name), top")
                #expect(pixel(picture, ring.midX, ring.maxY - 1) == focus, "\(name), bottom")
                // Outside its edge: the ring ends before the edge begins.
                #expect(pixel(picture, ring.midX, box(stop).minY - 1) != focus, "\(name), between ring and edge")
                surface.keyPressed(.tab)
                stop = try #require(surface.focused)
            } while stop !== first
        }
    }

    // "Its click area is at least `size.target` on each side." A target is at least 24 by 24 points.
    @Test func everyControlsClickAreaIsAtLeastTheTarget() throws {
        let target = look.theme[.sizeTarget]
        for (name, part) in every(when: Value(true)) {
            let (_, nodes) = show(part)
            let stops = nodes.filter(\.takesFocus)
            #expect(!stops.isEmpty, "\(name)")
            for stop in stops {
                #expect(Double(stop.frame.width) >= target && Double(stop.frame.height) >= target, "\(name)")
                // A button inside a control, such as the arrow of a colour field, is a target of its own.
                for item in stop.items {
                    guard case .button = item.role, item.name != stop.items.first?.name else { continue }
                    #expect(Double(item.box.width) >= target && Double(item.box.height) >= target, "\(item.name)")
                }
            }
        }
    }

    /// The collections, the window parts and the tool strip, in a window of their own: each that takes the focus is
    /// reached by tab.
    private func windowParts() -> [(name: String, window: Window, size: CGSize)] {
        let tall: () -> [any Part] = { [Button("first") {}] + (0..<30).map { Text("line \($0)") } }
        let commands = [("tool.play", "Play", Icon.Name.play), ("tool.record", "Record", .record)]
        return [
            (
                "list",
                Window("w") {
                    List(ListValue(["one", "two"]), selected: Value<Int?>(0), named: "Numbers") { Text($0) }
                }
            ),
            (
                "tree",
                Window("w") {
                    Tree(
                        ListValue(["parts", "loose"]), holds: { $0 == "parts" },
                        children: { $0 == "parts" ? ListValue(["wheel"]) : ListValue([]) }, open: Value(["parts"]),
                        selected: Value<String?>("parts"), named: "Parts", row: { Text($0, verbatim: true) })
                }
            ),
            (
                "table",
                Window("w") {
                    Table(
                        ListValue(["b", "a"]),
                        columns: [TableColumn<String>("name", sorts: { $0 < $1 }) { Text($0, verbatim: true) }],
                        selected: Value<Int?>(0), sortedBy: Value<TableSort?>(nil), named: "Letters")
                }
            ),
            ("panel title", Window("w") { Panel("kinds") { Text("window") } }),
            (
                "split line",
                Window("w") {
                    Split {
                        Area("a") { Text("one") }
                        Area("b") { Text("two") }
                    }
                }
            ),
            (
                "tabs",
                Window("w") {
                    Tabs {
                        Panel("stage") { Text("the stage") }
                        Panel("motion") { Text("curves") }
                    }
                }
            ),
            (
                "workspace tabs and the layout button",
                Window("w") {
                    Workspaces {
                        Workspace("edit") { Panel("canvas") { Text("drawing") } }
                        Workspace("design") { Panel("parts") { Text("parts") } }
                    }
                }
            ),
            (
                "tool strip",
                Window("w") {
                    ToolStrip(commands.map(\.0), selected: Value("tool.play"), showsNames: Value(true), .across)
                }
            ),
            // A scrolled area takes no keyboard of its own (CONTROLS, "A key nothing took"): a part inside it does.
            (
                "scroll",
                Window("w") {
                    Scroll { Column(gap: .space1, tall) }.height(.fixed(120))
                }
            ),
            ("custom part", Window("w") { Strip(log: StripLog(), level: Value(0), time: Value(20)) }),
        ].map { ($0.0, $0.1, CGSize(width: 700, height: 400)) }
    }

    private func show(_ window: Window, size: CGSize) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: size)
        surface.commands = CommandBook {
            [("tool.play", "Play", Icon.Name.play), ("tool.record", "Record", .record)].map {
                Command($0.0, name: $0.1, icon: $0.2) {}
            }
        }
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        return (surface, surface.root.map(all) ?? [])
    }

    // The same two lines for every part of a window that takes the focus, the dialog's buttons too.
    @Test func everyWindowPartShowsItsRingOutsideItsEdgeAndHasATargetsClickArea() throws {
        let (focus, target) = (bytes(.focus), look.theme[.sizeTarget])
        let shown = Value(false)
        var cases = windowParts()
        cases.append(
            (
                "dialog buttons",
                Window("w") {
                    Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
                }, CGSize(width: 700, height: 400)
            ))
        for (name, window, size) in cases {
            let (surface, nodes) = show(window, size: size)
            // The bar shows while the area scrolls: its thumb is what is grabbed.
            for scroll in nodes.compactMap({ $0 as? ScrollNode }) {
                #expect(scroll.scroll(by: CGSize(width: 0, height: -10)))
                surface.layoutSubtreeIfNeeded()
                let bars = nodes.compactMap { $0 as? ScrollBarNode }.filter(\.shows)
                #expect(!bars.isEmpty)
                for bar in bars {
                    #expect(bar.frame.width >= target && bar.thumb.height >= target, "\(name): \(bar.thumb.size)")
                }
            }
            if name == "dialog buttons" {
                surface.answer { shown.value = true }
                surface.layoutSubtreeIfNeeded()
            }
            func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
            let stops = (nodes + (surface.overlay.map(all) ?? [])).filter(\.takesFocus)
            #expect(!stops.isEmpty, "\(name) has nothing that takes the focus")
            surface.keyPressed(.tab)
            let first = try #require(surface.focused, "\(name) takes no focus")
            var stop = first
            var seen = 0
            repeat {
                let picture = try shot(surface)
                // A side that the window or an area cuts off is not drawn: a split line's ends.
                let (outside, view) = (stop.ring(in: look.theme), surface.view(of: stop))
                // Round a whole part at the edge of the window or of a scrolled area it stands inside, but not in a line.
                let inside = stop.onSurface(stop.ringBox)
                let isInside = !(stop is SplitLineNode) && view.contains(inside) && !view.contains(outside)
                // On a fill of the accent it is in the words' colour, a line's width further in.
                let onFill = isInside && stop.filled != nil
                let whole = isInside ? inside.insetBy(dx: onFill ? 2 : 0, dy: onFill ? 2 : 0) : outside
                let ring = whole.intersection(view)
                let label = "\(name), \(type(of: stop))"
                let sides = [
                    ("leading side", whole.minX >= view.minX, ring.minX + 0.5, ring.midY),
                    ("trailing side", whole.maxX <= view.maxX, ring.maxX - 1, ring.midY),
                    ("top", whole.minY >= view.minY, ring.midX, ring.minY + 0.5),
                    ("bottom", whole.maxY <= view.maxY, ring.midX, ring.maxY - 1),
                ]
                #expect(sides.contains { $0.1 }, "\(label) shows no side of its ring")
                if stop.needsRing {
                    for (side, shows, x, y) in sides where shows {
                        #expect(pixel(picture, x, y) == (onFill ? bytes(.onSolid) : focus), "\(label), \(side)")
                    }
                } else {
                    // A collection whose selected row shows is told by that row: it is filled.
                    let rows = try #require(stop as? RowsNode, "\(label) has neither a ring nor a filled row")
                    let row = try #require(rows.rows.first { $0.value.state == .selected }?.value, "\(label)")
                    #expect(pixel(picture, row.frame.maxX - 2, row.frame.minY + 2) == bytes(.solid), "\(label)")
                }
                // The ring of a bar or a line is drawn inside what is clicked: the part's own box is.
                let edge = stop.frame
                #expect(edge.width >= target && edge.height >= target, "\(label): \(edge.size) to click")
                for item in stop.items {
                    switch item.role {
                    case .tab: break
                    case .button where item.name != stop.items.first?.name: break
                    default: continue
                    }
                    #expect(item.box.width >= target && item.box.height >= target, "\(label), \(item.name)")
                }
                surface.keyPressed(.tab)
                stop = try #require(surface.focused)
                seen += 1
            } while stop !== first && seen < 20
        }
    }

    // "Off is drawn in `color.off`, takes no input, is skipped by tab, and is still read by the screen reader."
    @Test func everyControlThatIsOffIsDrawnInTheOffColour() throws {
        let off = bytes(.off)
        // On, a pixel has the off colour only by chance, where a letter's edge blends into the ground.
        var lit: [String: Int] = [:]
        for (name, part) in every(when: Value(true)) {
            let (surface, _) = show(part)
            lit[name] = count(try shot(surface), in: whole(surface)) { $0 == off }
        }
        for (name, part) in every(when: Value(false)) {
            let (surface, nodes) = show(part)
            let dim = count(try shot(surface), in: whole(surface)) { $0 == off }
            let chance = lit[name] ?? 0
            #expect(dim >= 24 && dim >= 3 * chance, "\(name): \(dim) pixels in the off colour, \(chance) while on")
            surface.keyPressed(.tab)
            #expect(surface.focused == nil, "\(name) takes the focus while it is off")
            let spoken = nodes.flatMap(\.items)
            #expect(!spoken.isEmpty && spoken.allSatisfy(\.isOff), "\(name) is not spoken as dimmed")
        }
    }

    // The control that undoes a fold, a hide or a toggle is in the same place.
    @Test func aTickBoxAndASwitchStayWhereTheyAreWhenTheyFlip() throws {
        let (ticked, wrapped) = (Value(false), Value(false))
        let parts: [any Part] = [TickBox("Bold", on: ticked), Switch("Wrap", on: wrapped)]
        for part in parts {
            let (surface, nodes) = show(
                Row {
                    part
                    Button("After") {}
                })
            let stops = nodes.filter(\.takesFocus)
            let before = stops.map { [$0.frame, $0.ringBox] }
            surface.keyPressed(.tab)
            surface.keyPressed(.space)
            surface.layoutSubtreeIfNeeded()
            #expect(stops.map { [$0.frame, $0.ringBox] } == before)
            surface.keyPressed(.space)
            surface.layoutSubtreeIfNeeded()
            #expect(stops.map { [$0.frame, $0.ringBox] } == before)
        }
        #expect(!ticked.value && !wrapped.value)
    }

    // Toggle button: "on (a tick before the name, and the accent colour)". "No state is shown by colour alone."
    @Test func aToggleButtonThatIsOnShowsATickBeforeItsName() throws {
        let on = Value(false)
        let (surface, nodes) = show(ToggleButton("Snap", on: on))
        let button = try stop(nodes)
        let inner = box(button).insetBy(dx: 3, dy: 3)
        // The room before the name: empty while it is off.
        let room = CGRect(
            x: inner.minX, y: inner.minY, width: look.theme[.space6] + look.theme[.sizeIcon] - 3, height: inner.height)
        let name = CGRect(x: room.maxX, y: inner.minY, width: inner.maxX - room.maxX, height: inner.height)
        let rest = try shot(surface)
        #expect(inked(rest, in: room) == 0)
        on.value = true
        let lit = try shot(surface)
        #expect(inked(lit, in: room) >= 8)
        // The name stands where it stood: the same pixels, but for those a new colour blends into the ground.
        #expect(abs(inked(lit, in: name) - inked(rest, in: name)) < inked(rest, in: name) / 10)
    }

    // Tick box: "on (a tick on `color.solid`), some (a dash)". The two marks differ in shape: a dash is one
    // line across, a tick reaches up and down.
    @Test func aTickAndADashAreToldApart() throws {
        let (on, mixed) = (Value(true), Value(false))
        let (surface, nodes) = show(TickBox("Bold", on: on, mixed: mixed))
        let square = box(try stop(nodes)).insetBy(dx: 1, dy: 1)
        /// The rows of the box that hold part of the mark.
        func rows() throws -> Int {
            let picture = try shot(surface)
            let ground = bytes(.solid)
            return (Int(square.minY * 2)..<Int(square.maxY * 2)).count { y in
                (Int(square.minX * 2)..<Int(square.maxX * 2)).contains { picture.pixel($0, y) != ground }
            }
        }
        let tick = try rows()
        mixed.value = true
        let dash = try rows()
        #expect(dash > 0 && dash <= Int(look.theme[.lineIcon] * 2) + 2)
        #expect(tick >= dash * 2)
    }

    // Choice: "States: per option: rest, selected, pointer over". "In a row, the selected one is filled and
    // bold. In a list, the selected one has a filled mark in its box."
    @Test func theSelectedOptionIsBoldInARowAndHasAFilledMarkInAList() throws {
        // Two options of one name: only the weight differs.
        let (surface, nodes) = show(Choice("When", options: ["Hold", "Hold", "Hold"], selected: Value(0)))
        let row = try stop(nodes)
        let options = row.items.map { $0.box.offsetBy(dx: row.frame.minX, dy: row.frame.minY).insetBy(dx: 3, dy: 6) }
        #expect(options.count == 3)
        let picture = try shot(surface)
        #expect(inked(picture, in: options[0]) > inked(picture, in: options[1]) * 11 / 10)
        // The pointer over an option fills it, lighter than the selected one.
        #expect(pixel(picture, options[2].minX, options[2].minY) == bytes(.bg))
        surface.pointerMoved(to: CGPoint(x: options[2].midX, y: options[2].midY))
        #expect(pixel(try shot(surface), options[2].minX, options[2].minY) != bytes(.bg))

        let taken = Value(1)
        let (listed, listNodes) = show(Choice("When", options: ["Hold", "Leave"], selected: taken, shape: .list))
        let list = try stop(listNodes)
        let side = look.theme[.sizeTick]
        func mark(_ index: Int) throws -> [UInt8] {
            let option = list.items[index].box.offsetBy(dx: list.frame.minX, dy: list.frame.minY)
            return pixel(try shot(listed), list.frame.minX + side / 2, option.midY)
        }
        #expect(try mark(1) == bytes(.solid))
        #expect(try mark(0) == bytes(.bg))
        taken.value = 0
        #expect(try mark(0) == bytes(.solid))
        #expect(try mark(1) == bytes(.bg))
    }

    // Main button: "filled with `color.solid`, text in `color.on-solid`, bold". Button: "Properties: … `icon`".
    @Test func aMainButtonsNameIsBoldOnItsFillAndAnIconStandsBeforeAName() throws {
        let (surface, nodes) = show(
            Column {
                Button("Hold") {}
                Button("Hold", style: .main) {}
                Button("Hold", icon: .add) {}
            })
        let buttons = nodes.filter(\.takesFocus)
        let (plain, main, marked) = (buttons[0], buttons[1], buttons[2])
        let picture = try shot(surface)
        let inner = (
            box(plain).insetBy(dx: 3, dy: 3), box(main).insetBy(dx: 3, dy: 3), box(marked).insetBy(dx: 3, dy: 3)
        )
        #expect(count(picture, in: inner.1) { $0 == bytes(.onSolid) } >= 8)
        #expect(count(picture, in: inner.1) { $0 == bytes(.ink) } == 0)
        #expect(inked(picture, in: inner.1) > inked(picture, in: inner.0) * 11 / 10)
        // The icon takes its own room before the name and is no part of what is spoken.
        let room = look.theme[.sizeIcon] + look.theme[.space3]
        #expect(Double(marked.frame.width) == Double(plain.frame.width) + room)
        #expect(inked(picture, in: inner.2) > inked(picture, in: inner.0) + 8)
        #expect(marked.items.map(\.name) == ["Hold"])
    }

    // Link: "Look: underlined text in `color.ink`."
    @Test func aLinkIsUnderlinedInTheInk() throws {
        let (surface, nodes) = show(Link("Open the folder") {})
        let link = try stop(nodes)
        let text = box(link)
        let under = text.maxY - look.theme[.space1] + 0.25
        let picture = try shot(surface)
        for x in [text.minX + 1, text.minX + text.width / 3, text.midX, text.maxX - 1] {
            #expect(pixel(picture, x, under) == bytes(.ink))
        }
        // The line is as long as the name and no longer.
        #expect(pixel(picture, text.maxX + 2, under) == bytes(.bg))
    }

    // Rule: "A one-line divider, `line.thin` in `color.line`, across or down. Not spoken."
    @Test func aRuleIsDrawnInTheLineColourAndIsNotSpoken() throws {
        let (surface, nodes) = show(
            Column {
                Text("Above")
                Rule()
                Text("Below")
            })
        let rule = try #require(nodes.first { $0 is RuleNode })
        #expect(Double(rule.frame.height) == look.theme[.lineThin] && rule.frame.width > 20)
        #expect(pixel(try shot(surface), rule.frame.midX, rule.frame.minY + 0.25) == bytes(.line))
        #expect(rule.items.isEmpty)
    }

    // Text field: "States: … problem (outline in `color.bad` and a message under the field with a mark)".
    @Test func aFieldWithAProblemIsOutlinedInTheBadColourWithAMarkedMessageUnderIt() throws {
        let (surface, nodes) = show(TextField("Name", text: Value("ab")) { $0.contains("/") ? "No slash." : nil })
        let field = try #require(nodes.compactMap { $0 as? EntryNode }.first)
        let edge = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY)
        #expect(pixel(try shot(surface), edge.minX + 0.25, edge.midY) != bytes(.bad))
        surface.keyPressed(.tab)
        try #require(surface.editor).insertText("a/b", replacementRange: NSRange(location: NSNotFound, length: 0))
        // The user stopped typing.
        surface.beats.fireAll()
        surface.layoutSubtreeIfNeeded()
        #expect(field.problem == "No slash.")
        let picture = try shot(surface)
        #expect(pixel(picture, edge.minX + 0.25, edge.midY) == bytes(.bad))
        // Under the field: the mark at the start, then the message.
        let under = CGRect(x: edge.minX, y: edge.maxY + 1, width: edge.width, height: field.frame.maxY - edge.maxY - 1)
        let mark = CGRect(x: under.minX, y: under.minY, width: look.theme[.sizeIcon], height: under.height)
        #expect(count(picture, in: mark) { $0 == bytes(.bad) } >= 8)
        #expect(inked(picture, in: under) > inked(picture, in: mark))
    }

    // Search field: "A text field with a search icon at its start".
    @Test func aSearchFieldHasItsIconAtItsStart() throws {
        let (plain, plainNodes) = show(TextField("Find", text: Value("")))
        let (search, searchNodes) = show(SearchField("Find", text: Value("")))
        func start(_ surface: Surface, _ nodes: [Node]) throws -> Int {
            let field = try #require(nodes.compactMap { $0 as? EntryNode }.first)
            let inner = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY).insetBy(dx: 2, dy: 2)
            let room = CGRect(x: inner.minX, y: inner.minY, width: look.theme[.sizeIcon], height: inner.height)
            return inked(try shot(surface), in: room)
        }
        #expect(try start(plain, plainNodes) == 0)
        #expect(try start(search, searchNodes) >= 8)
        #expect(searchNodes.compactMap { $0 as? EntryNode }.first?.leadIcon == .search)
    }

    // Slider: "States: rest, pointer over, dragging, focus, off." The knob says which.
    @Test func aSlidersKnobShowsThePointerOverItTheDragAndOff() throws {
        let on = Value(true)
        let (surface, nodes) = show(Slider("Zoom", number: Value(0.5), when: on))
        let slider = try #require(nodes.compactMap { $0 as? SliderNode }.first)
        func knob() throws -> [UInt8] { pixel(try shot(surface), box(slider).midX, box(slider).midY) }
        let at = CGPoint(x: box(slider).midX, y: box(slider).midY)
        #expect(try knob() == bytes(.ink))
        surface.pointerMoved(to: at)
        #expect(try knob() == bytes(.accent))
        surface.pointerDown(at: at)
        #expect(try knob() == bytes(.solid))
        surface.pointerUp(at: at)
        surface.pointerMoved(to: nil)
        #expect(try knob() == bytes(.ink))
        on.value = false
        #expect(try knob() == bytes(.off))
    }

    // Number field: "Drag sideways on the field. The pointer shape shows that it will drag. Shift and option
    // work as above": with option, a tenth of a step.
    @Test func aNumberFieldShowsThatItWillDragAndOptionMakesTheDragFine() throws {
        let width = Value(100.0)
        let (surface, nodes) = show(NumberField("Width", number: width, digits: 1))
        let field = try #require(nodes.compactMap { $0 as? EntryNode }.first)
        #expect(field.pointer == .sideways)
        let start = CGPoint(x: field.frame.minX + 40, y: field.frame.minY + field.box.midY)
        let pace = look.theme[.space2]
        surface.held = .option
        surface.pointerDown(at: start)
        surface.pointerDragged(to: CGPoint(x: start.x + 5 * pace, y: start.y))
        surface.pointerUp(at: CGPoint(x: start.x + 5 * pace, y: start.y))
        #expect(abs(width.value - 100.5) < 0.001)
        // With the cursor in it the field is typed in, and the pointer is the text's own.
        surface.held = []
        surface.pointerDown(at: start)
        surface.pointerUp(at: start)
        #expect(surface.editor != nil && field.pointer == .arrow)
    }

    // MARK: Looks a start page is made of

    // CONTROLS, "Focus ring at an edge": "Outside its edge" holds where there is room outside. A scrolled area ends at its
    // first part, so the ring of that one stands inside; one that is itself cut off has its ring outside, cut off with it.
    @Test func theRingOfAPartAtTheEdgeOfAScrolledAreaIsWhole() throws {
        let (surface, nodes) = show(
            Panel("Looks") {
                Scroll {
                    Button("first") {}
                    Column { Button("second") {} }.padding(.space4)
                    for number in 0..<40 { Button("\(number)") {} }
                }.height(.fixed(150))
            })
        let scroll = try #require(nodes.lazy.compactMap { $0 as? ScrollNode }.first)
        let buttons = nodes.compactMap { $0 as? ButtonNode }
        let (first, second) = (buttons[0], buttons[1])
        func ring(_ part: Node) throws -> CGRect {
            surface.focus(part)
            surface.layoutSubtreeIfNeeded()
            return try #require(surface.ringDrawn)
        }
        #expect(first.frame.minY == scroll.frame.minY)
        #expect(try ring(first) == first.onSurface(first.ringBox), "\(first.frame) in \(scroll.frame)")
        #expect(pixel(try shot(surface), first.frame.midX, first.frame.minY + 1) == bytes(.focus))
        #expect(try ring(second) == second.ring(in: look.theme), "it has room outside")
        _ = try ring(first)
        #expect(scroll.scroll(by: CGSize(width: 0, height: -4)))
        surface.layoutSubtreeIfNeeded()
        #expect(first.frame.minY < scroll.frame.minY)
        #expect(surface.ringDrawn == first.ring(in: look.theme).intersection(scroll.frame))
    }

    // The same at the edge of the window, as at the end of a line along its foot.
    @Test func theRingOfAPartAtTheEdgeOfTheWindowIsWhole() throws {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 240))
        surface.show(
            Column {
                Column { Button("inside") {} }.padding(.space4)
                Column {}.height(.fill)
                Row { Button("at the foot") {} }
            }.height(.fill))
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let buttons = try #require(surface.root.map(all)).compactMap { $0 as? ButtonNode }
        let foot = try #require(buttons.last)
        #expect(foot.frame.maxY == surface.bounds.maxY)
        for (button, box) in [(buttons[0], buttons[0].ring(in: look.theme)), (foot, foot.onSurface(foot.ringBox))] {
            surface.focus(button)
            surface.layoutSubtreeIfNeeded()
            #expect(surface.ringDrawn == box)
        }
        #expect(pixel(try shot(surface), foot.frame.midX, foot.onSurface(foot.ringBox).maxY - 1) == bytes(.focus))
    }

    // CONTROLS, "Focus ring at an edge": on a part that is filled with the accent a ring in `color.focus` would be the accent
    // on itself. The words' colour is the one that every theme keeps apart from the fill.
    @Test(arguments: ["dark", "light"]) func theRingOnAPartFilledWithTheAccentIsSeen(theme: String) throws {
        look.choose(.pinned(theme))
        #expect(bytes(.onSolid) != bytes(.solid))
        let tools = [("tool.play", "Play", Icon.Name.play), ("tool.record", "Record", .record)]
        let strip = { (axis: Axis) in
            ToolStrip(tools.map(\.0), selected: Value("tool.play"), showsNames: Value(true), axis)
        }
        let filled: [(name: String, part: any Part, onlyAtAnEdge: Bool)] = [
            ("main button", Button("Go", style: .main) {}, true),
            ("toggle of a picture", ToggleButton(icon: .loop, name: "Loop", on: Value(true)), true),
            ("small toggle", ToggleButton("Mute", on: Value(true)).small(), true),
            ("tools across", strip(.across), true), ("tools down", strip(.down), true),
            (
                "tabs in a panel",
                Panel("inspector") {
                    Tabs(style: .row) {
                        Panel("clip") { Text("the clip") }
                        Panel("chapter") { Text("the chapter") }
                    }
                }, false
            ),
        ]
        for (name, part, onlyAtAnEdge) in filled {
            for hasRoom in [false, true] {
                let surface = Surface(look: look, size: CGSize(width: 400, height: 240))
                surface.commands = CommandBook { tools.map { Command($0.0, name: $0.1, icon: $0.2) {} } }
                surface.show(Column { part }.padding(hasRoom ? .space6 : .space0))
                surface.layoutSubtreeIfNeeded()
                func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
                let nodes = surface.root.map(all) ?? []
                let stop = try #require(nodes.first { $0.takesFocus && $0.filled != nil }, "\(name) is not filled")
                surface.focus(stop)
                surface.layoutSubtreeIfNeeded()
                let (picture, fill) = (try shot(surface), stop.onSurface(try #require(stop.filled)))
                let isOnFill = !hasRoom || !onlyAtAnEdge
                let label = "\(name), \(theme), \(hasRoom ? "with room" : "at the edge")"
                // The line is `line.focus` wide and stands as far in: a rim of the fill stays round it.
                #expect(pixel(picture, fill.minX + 1, fill.midY) == bytes(.solid), "\(label), the rim")
                let ring = [(fill.minX + 3, fill.midY), (fill.maxX - 3, fill.midY), (fill.midX, fill.minY + 3)]
                for (x, y) in ring where isOnFill {
                    #expect(pixel(picture, x, y) == bytes(.onSolid), "\(label), \(x) \(y)")
                }
                if !isOnFill {
                    #expect(pixel(picture, fill.minX - 3, fill.midY) == bytes(.focus), "\(label), outside")
                    let corner = pixel(picture, fill.minX + 3, fill.minY + 3)
                    #expect(corner == bytes(.solid), "\(label), not inside as well")
                }
            }
        }
    }

    // The same on the current workspace, whose tab stands at the top of the window, and on the next one that the arrow brings.
    @Test(arguments: ["dark", "light"]) func theRingOnTheCurrentWorkspaceIsSeen(theme: String) throws {
        look.choose(.pinned(theme))
        let window = Window("w") {
            Workspaces {
                Workspace("edit") { Panel("canvas") { Text("drawing") } }
                Workspace("design") { Panel("parts") { Text("parts") } }
            }
        }
        let (surface, nodes) = show(window, size: CGSize(width: 700, height: 400))
        let tabs = try #require(nodes.lazy.compactMap { $0 as? WorkspaceTabsNode }.first)
        surface.focus(tabs)
        for place in 0...1 {
            surface.layoutSubtreeIfNeeded()
            let (picture, fill) = (try shot(surface), tabs.onSurface(tabs.boxes[place]))
            #expect(tabs.filled == tabs.boxes[place])
            #expect(pixel(picture, fill.minX + 1, fill.midY) == bytes(.solid))
            for (x, y) in [(fill.minX + 3, fill.midY), (fill.maxX - 3, fill.midY), (fill.midX, fill.minY + 3)] {
                #expect(pixel(picture, x, y) == bytes(.onSolid), "tab \(place), \(theme), \(x) \(y)")
            }
            surface.keyPressed(.right)
        }
    }

    // The same rule's exception: inside a square of 12 points a ring would lie on the tick.
    @Test func aTickBoxAtTheEdgeKeepsItsRingOutside() throws {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 240))
        surface.show(Column { TickBox("Bold", on: Value(true)) })
        surface.layoutSubtreeIfNeeded()
        let tick = try #require(surface.root?.children.first)
        let before = try shot(surface)
        surface.focus(tick)
        surface.layoutSubtreeIfNeeded()
        let (picture, square) = (try shot(surface), box(tick))
        #expect(square.minX == 0 && surface.ringDrawn != nil)
        for (x, y) in [
            (square.midX, square.minY - 3), (square.midX, square.maxY + 3), (square.maxX + 3, square.midY),
        ] {
            #expect(pixel(picture, x, y) == bytes(.focus), "\(x) \(y)")
        }
        let marked = [before, picture].map { count($0, in: square) { $0 == bytes(.onSolid) } }
        #expect(marked[0] > 0 && marked[0] == marked[1], "the ring lies on the tick: \(marked)")
    }

    // CONTROLS, "A collection has no outline": no ring while a selected row shows and says where the keyboard is.
    @Test func aCollectionHasNoRingWhileItsFilledRowShows() throws {
        let selected = Value<Int?>(1)
        let (surface, nodes) = show(
            List(ListValue((0..<40).map { "row \($0)" }), selected: selected, named: "Rows") { Text($0) })
        let rows = try #require(nodes.lazy.compactMap { $0 as? RowsNode }.first)
        surface.focus(rows)
        surface.layoutSubtreeIfNeeded()
        let edge = CGPoint(x: rows.frame.minX - 3, y: rows.frame.midY)
        #expect(surface.ringDrawn == nil)
        #expect(pixel(try shot(surface), edge.x, edge.y) == bytes(.bg))
        let filled = pixel(try shot(surface), rows.frame.maxX - 4, rows.frame.minY + 1.5 * rows.pitch)
        #expect(filled == bytes(.solid))
        // Out of view the row says nothing.
        rows.move(to: 10 * rows.pitch)
        #expect(surface.ringDrawn != nil)
        #expect(pixel(try shot(surface), edge.x, edge.y) == bytes(.focus))
        rows.move(to: 0)
        #expect(surface.ringDrawn == nil)
        selected.value = nil
        #expect(surface.ringDrawn != nil)
        selected.value = 2
        #expect(surface.ringDrawn == nil)
        // Who asked for more contrast has both.
        look.switchMoreContrast(true)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.ringDrawn != nil)
    }

    // CONTROLS, "Panel", `padding`: the rows go from side to side, and the ring stands inside where nothing cuts it.
    @Test func aPanelWithoutPaddingHasItsRowsFromSideToSide() throws {
        func parts(_ panel: Panel) throws -> (Surface, PanelNode, RowsNode) {
            let (surface, nodes) = show(panel)
            return (
                surface, try #require(nodes.lazy.compactMap { $0 as? PanelNode }.first),
                try #require(nodes.lazy.compactMap { $0 as? RowsNode }.first)
            )
        }
        let list = List(ListValue(["one", "two"]), selected: Value<Int?>(nil), named: "Rows") { Text($0) }
        let (_, roomy, inset) = try parts(Panel("kinds") { list })
        #expect(Double(inset.frame.minX - roomy.frame.minX) == look.theme[.space6])
        let (surface, panel, rows) = try parts(Panel("kinds", padding: .space0) { list })
        #expect(rows.frame.minX == panel.frame.minX && rows.frame.width == panel.frame.width)
        #expect(rows.frame.minY == panel.head.frame.maxY)
        surface.focus(rows)
        let ring = rows.ring(in: look.theme)
        #expect(panel.frame.contains(ring) && ring.minY >= panel.head.frame.maxY)
        let picture = try shot(surface)
        for (x, y) in [
            (ring.minX + 0.5, ring.midY), (ring.maxX - 1, ring.midY), (ring.midX, ring.minY + 0.5),
            (ring.midX, ring.maxY - 1),
        ] { #expect(pixel(picture, x, y) == bytes(.focus)) }
    }

    @Test func anIconOfAWarningHasItsColourAndASelectedRowOverrulesIt() throws {
        let (surface, nodes) = show(Icon(.warningMark, rank: .warning))
        let icon = try #require(nodes.last)
        #expect(count(try shot(surface), in: icon.frame) { $0 == bytes(.warn) } > 0)
        let selected = Value<Int?>(nil)
        let (listed, _) = show(
            List(ListValue(["gone"]), selected: selected, named: "Rows") {
                Icon(.warningMark, rank: .warning)
                Text($0)
            })
        #expect(count(try shot(listed), in: whole(listed)) { $0 == bytes(.warn) } > 0)
        selected.value = 0
        #expect(count(try shot(listed), in: whole(listed)) { $0 == bytes(.warn) } == 0)
    }

    // CONTROLS, "Text" and "Heading": `bold`, and a heading without its prefix.
    @Test func aTextCanBeBoldAndAHeadingCanStandWithoutItsPrefix() throws {
        func text(_ part: any Part) throws -> (node: TextNode, inked: Int, accent: Int) {
            let (surface, nodes) = show(part)
            let node = try #require(nodes.lazy.compactMap { $0 as? TextNode }.first)
            let picture = try shot(surface)
            return (node, inked(picture, in: node.frame), count(picture, in: node.frame) { $0 == bytes(.accent) })
        }
        let (plain, bold) = (try text(Text("part one")), try text(Text("part one", bold: true)))
        #expect(!plain.node.bold && bold.node.bold && bold.inked > plain.inked)
        #expect(try text(Text(Value("part one"), bold: true)).node.bold)
        let (section, box) = (try text(Heading("New project")), try text(Heading("New project", prefix: false)))
        #expect(section.accent > 0 && box.accent == 0)
        #expect(box.node.items.map(\.name) == ["New project"])
        guard case .heading(level: 1) = box.node.items.first?.role else { return #expect(Bool(false), "no heading") }
        // As a panel's title is: bold, in the size of all text.
        #expect(box.node.frame.width == (try text(Text("New project", bold: true))).node.frame.width)
    }

    // CONTROLS, "Button": escape and return are words on it, any other key the system's signs.
    @Test func escapeAndReturnAreWordsOnAButton() throws {
        #expect(Key.escape.onButton(look) == "esc" && Key.return.onButton(look) == "return")
        #expect(Key.return.holding(.command).onButton(look) == "⌘↩" && Key.command("n").onButton(look) == "⌘N")
        func wide(_ key: Key?) throws -> Double {
            let (_, nodes) = show(Button("Cancel", key: key) {})
            return try #require(nodes.lazy.compactMap { $0 as? ButtonNode }.first).frame.width
        }
        let small = show(Text("esc", size: .textSmall)).nodes.last?.frame.width ?? 0
        #expect(abs(try wide(.escape) - wide(nil) - look.theme[.space4] - small) < 0.01)
    }

    @Test func aLinkHasTheColourOfItsRankAndIsInkUnderThePointer() throws {
        let (surface, nodes) = show(Link("find it", rank: .muted) {})
        let link = try #require(nodes.lazy.compactMap { $0 as? LinkNode }.first)
        func under() throws -> [UInt8] {
            pixel(try shot(surface), link.frame.midX, box(link).maxY - look.theme[.space1])
        }
        #expect(try under() == bytes(.muted))
        link.pointerOver(true)
        #expect(try under() == bytes(.ink))
        link.pointerOver(false)
        #expect(try under() == bytes(.muted))
    }
}
