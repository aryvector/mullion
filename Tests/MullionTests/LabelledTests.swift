import AppKit
import Testing

@testable import Mullion

/// Spec section 13: the name of a slider, a meter, a choice or a key field is drawn "as a text that is not
/// spoken: the control says the name itself, once."
@MainActor @Suite struct DrawnNames {
    private func names(@Parts _ parts: () -> [any Part]) throws -> (spoken: [String], drawn: [String]) {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        let root = Column(parts).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let nodes = all(root)
        return (nodes.flatMap(\.items).map(\.name), nodes.compactMap { ($0 as? TextNode)?.written })
    }

    @Test func aNameAControlDrawsIsSaidOnce() throws {
        let (spoken, drawn) = try names {
            Slider("Opacity", number: Value(0.5)).labelled()
            Meter("Level", level: Value(0.3)).labelled()
            Choice("Preset", options: ["small", "large"], selected: Value(0)).labelled(above: true)
            KeyField("Shortcut for split clip", key: Value<Key?>(nil)).labelled()
        }
        for name in ["Opacity", "Level", "Shortcut for split clip"] {
            #expect(spoken.filter { $0 == name }.count == 1, "\(name)")
            #expect(drawn.contains(name), "\(name)")
        }
        // A choice says its name as the group of its options, with each of them: the drawn name is no item.
        #expect(!spoken.contains("Preset") && drawn.contains("Preset"))
    }

    // Over its control a name is muted, as the label over a field is.
    @Test func aNameOverItsControlIsMuted() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        func inks(above: Bool) throws -> [[UInt8]] {
            let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
            let root = Column {
                Choice("IIII", options: ["a", "b"], selected: Value(0)).labelled(above: above)
            }.build()
            surface.adopt(root)
            surface.layoutSubtreeIfNeeded()
            func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
            let name = try #require(all(root).first { $0 is TextNode }).frame
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            return (Int(name.minX * 2)..<Int(name.maxX * 2)).map { picture.pixel($0, Int(name.midY * 2)) }
        }
        func bytes(_ token: Token<Color>) -> [UInt8] {
            let color = look.theme[token]
            return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
        }
        #expect(try inks(above: true).contains(bytes(.muted)) && !inks(above: true).contains(bytes(.ink)))
        #expect(try inks(above: false).contains(bytes(.ink)))
    }

    // The name stands before the control in a row, and over it with `above`.
    @Test func theNameStandsBeforeTheControlOrOverIt() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        func boxes(above: Bool) -> (name: CGRect, control: CGRect)? {
            let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
            let root = Column { Slider("Opacity", number: Value(0.5)).labelled(above: above) }.build()
            surface.adopt(root)
            surface.layoutSubtreeIfNeeded()
            guard let pair = root.children.first?.children, pair.count == 2 else { return nil }
            return (pair[0].frame, pair[1].frame)
        }
        let beside = try #require(boxes(above: false))
        #expect(beside.name.maxX <= beside.control.minX && beside.name.midY == beside.control.midY)
        let over = try #require(boxes(above: true))
        #expect(over.name.maxY <= over.control.minY && over.name.minX == over.control.minX)
    }

    // A field draws its label over its box. Beside it, the label stands in the middle of the box, also while a message
    // shows under it, and is said once; in a panel's title bar all of the field shows.
    @Test func theLabelOfAFieldStandsBesideItsBox() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let speed = Value(50.0)
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        let root = Column {
            NumberField("Speed", number: speed, range: 0...100).labelled()
            Select("Case", options: ["Lower", "Upper"], selected: Value(0)).labelled()
            ColorField("Fill", color: Value(.token(.accent))).labelled()
            TextArea("Notes", text: Value("a line")).labelled()
            Panel("keys") {
                Text("rows")
            } actions: {
                TextField("Stretch to", text: Value("")).labelled().width(.fixed(200))
            }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let nodes = all(root)
        for name in ["Speed", "Case", "Fill", "Notes", "Stretch to"] {
            let label = try #require(nodes.compactMap { $0 as? TextNode }.first { $0.written == name })
            let field = try #require(nodes.first { $0 is ControlNode && $0.items.first?.name == name })
            let box = try #require((field as? EntryNode)?.box ?? (field as? SelectNode)?.box)
            // Beside the first line of an area, which is as tall as a control's box.
            func middle() -> Double {
                field.frame.minY + (field is TextAreaNode ? look.theme[.sizeTarget] / 2 : box.midY)
            }
            #expect(box.minY < look.theme[.sizeTarget] / 2, "no room is kept for a label over \(name)")
            #expect(abs(label.frame.midY - middle()) <= 1 && label.frame.maxX < field.frame.minX, "\(name)")
            #expect(nodes.flatMap(\.items).filter { $0.name == name }.count == 1)
            #expect(field.frame.width > 60)
        }
        let number = try #require(nodes.compactMap { $0 as? NumberFieldNode }.first)
        let label = try #require(nodes.compactMap { $0 as? TextNode }.first { $0.written == "Speed" })
        let (at, tall) = (label.frame, number.frame.height)
        speed.value = 500
        surface.layoutSubtreeIfNeeded()
        #expect(number.frame.height > tall && label.frame == at)
        let panel = try #require(nodes.compactMap { $0 as? PanelNode }.first)
        let field = try #require(nodes.compactMap { $0 as? TextFieldNode }.first)
        #expect(field.frame.minY >= panel.frame.minY && field.frame.maxY <= panel.frame.minY + look.theme[.sizeHead])
    }

    // Two controls in one row under one name: neither draws its own, no room is kept for it, and each is spoken with it.
    @Test func anUnlabelledFieldSaysItsLabelAndDoesNotDrawIt() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 900, height: 200))
        let root = Row {
            TextField("Search in", text: Value("")).unlabelled()
            NumberField("Height", number: Value(3.0)).unlabelled()
            Select("Own layout", options: ["None", "Wide"], selected: Value(0)).unlabelled()
            ColorField("Second color", color: Value(.token(.accent))).unlabelled()
        }.width(.fill).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let nodes = all(root)
        let target: CGFloat = look.theme[.sizeTarget]
        for name in ["Search in", "Height", "Own layout", "Second color"] {
            let field = try #require(nodes.first { $0 is ControlNode && $0.items.first?.name == name })
            #expect(field.frame.height == target, "no room is kept for the label \(name)")
            #expect(!nodes.contains { ($0 as? TextNode)?.written == name })
        }
        // A row that fills does not widen a select, as it does the one that stands beside its own label.
        let select = try #require(nodes.compactMap { $0 as? SelectNode }.first)
        let column = Column { Select("Own layout", options: ["None", "Wide"], selected: Value(0)).unlabelled() }.build()
        let other = Surface(look: look, size: CGSize(width: 900, height: 200))
        other.adopt(column)
        other.layoutSubtreeIfNeeded()
        let alone = try #require(all(column).compactMap { $0 as? SelectNode }.first)
        #expect(select.frame.width == alone.frame.width)
    }

    // A short label under the name of its group, and the whole name for who does not see the group: at rest, while it is
    // typed in, and in the tooltip.
    @Test func aFieldIsSpokenUnderAnotherNameThanItsLabel() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        let root = Column {
            TextField("To blue", text: Value("3")).spoken("Middles, to blue")
            NumberField("To red", number: Value(4.0)).spoken("Middles, to red").hint("warmer").width(.fixed(200))
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let (text, number) = (root.children[0], root.children[1].control)
        #expect(text.items.first?.name == "Middles, to blue" && number.items.first?.name == "Middles, to red")
        #expect(number.told(at: nil)?.name == "Middles, to red")
        surface.focus(text)
        #expect(surface.editor?.accessibilityLabel() == "Middles, to blue")
    }

    // SPEC 5, "Form": "the names stand in one column, as wide as the widest of them, and the fields start one under the
    // other."
    @Test(arguments: [false, true]) func theNamesOfAFormLineUp(mirrored: Bool) throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let named = Value("Save to")
        let shows = Value(false)
        let surface = Surface(look: look, size: CGSize(width: 700, height: 500))
        surface.mirrored = mirrored
        let root = Column {
            Form {
                Slider("Opacity", number: Value(0.5)).labelled()
                Select("A longer name", options: ["Lower", "Upper"], selected: Value(0)).labelled()
                NumberField("In", number: Value(3.0)).labelled()
                Row {
                    TextField("From", text: Value("")).labelled()
                    TextField("To", text: Value("")).labelled()
                }
                Row {
                    Text(named)
                    Text("asked on export")
                }
                Text("17 letters, much longer than any of the names there are")
                TextField("Over", text: Value("")).labelled(above: true)
                Switcher(shows) { shows in if shows { Meter("The longest of all names", level: Value(0.3)).labelled() }
                }
            }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        func label(_ name: String) throws -> TextNode {
            try #require(all(root).compactMap { $0 as? TextNode }.first { $0.written == name })
        }
        /// Where what follows a name starts, from the leading edge of the window.
        func after(_ name: String) throws -> Double {
            let label = try label(name)
            var line = label.parent
            if line?.children.count == 1 { line = line?.parent }
            let next = try #require(line?.children.last)
            return mirrored ? 700 - next.frame.maxX : next.frame.minX
        }
        func starts(_ names: [String]) throws -> Set<Double> { Set(try names.map(after)) }
        let first = ["Opacity", "A longer name", "In", "From"]
        #expect(try starts(first + ["Save to"]).count == 1)
        let wide = try label("A longer name").frame.width
        #expect(try label("Opacity").frame.width == wide && label("To").frame.width < wide / 2)
        #expect(try after("In") < 200, "a text alone is no name")
        // A name that changes, and one that comes and goes, move all the others with them.
        named.value = "Save the finished file to"
        surface.layoutSubtreeIfNeeded()
        let then = try after("In")
        #expect(try starts(first + ["Save the finished file to"]) == [then] && label("In").frame.width > wide)
        named.value = "Save to"
        shows.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(try starts(first + ["Save to", "The longest of all names"]).count == 1)
        shows.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(try label("In").frame.width == wide)
    }

    // CONTROLS, "True of every control": "Off is drawn in `color.off` … and is still read by the screen
    // reader, as 'dimmed'." The name `labelled()` draws follows its part: in `color.off` while the part is
    // off, as a tick box's name is, and in ink again when it is turned on.
    @Test(arguments: ["slider", "choice", "key field"]) func theDrawnNameOfAPartThatIsOffIsInTheOffColour(
        part: String
    ) throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        let on = Value(false)
        let labelled: any Part =
            switch part {
            case "slider": Slider("Opacity", number: Value(0.5), when: on).labelled()
            case "choice": Choice("Opacity", options: ["Half", "Full"], selected: Value(0), when: on).labelled()
            default: KeyField("Opacity", key: Value<Key?>(nil), when: on).labelled()
            }
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        let root = Column { labelled }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let name = try #require(all(root).compactMap { $0 as? TextNode }.first { $0.written == "Opacity" })
        let box = name.frame.offsetBy(dx: name.parent?.frame.minX ?? 0, dy: name.parent?.frame.minY ?? 0)
        func pixels(_ color: Token<Color>) throws -> Int {
            surface.layoutSubtreeIfNeeded()
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let drawn = look.theme[color]
            let wanted = [drawn.red, drawn.green, drawn.blue, drawn.alpha].map { UInt8(($0 * 255).rounded()) }
            var found = 0
            for y in Int(box.minY * 2)..<Int(box.maxY * 2) {
                for x in Int(box.minX * 2)..<Int(box.maxX * 2) where picture.pixel(x, y) == wanted { found += 1 }
            }
            return found
        }
        let (dim, inkWhileOff) = (try pixels(.off), try pixels(.ink))
        #expect(dim >= 24 && inkWhileOff == 0, "\(part): \(dim) pixels off, \(inkWhileOff) in ink")
        let spoken = all(root).flatMap(\.items)
        #expect(!spoken.isEmpty && spoken.allSatisfy(\.isOff))
        on.value = true
        let (ink, dimWhileOn) = (try pixels(.ink), try pixels(.off))
        #expect(ink >= 24 && dimWhileOn == 0, "\(part): \(ink) pixels in ink, \(dimWhileOn) off")
    }

    /// A form in a window of that width, and what stands in it.
    private func form(_ width: Double, @Parts _ parts: () -> [any Part]) throws -> (Surface, [TextNode]) {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: width, height: 400))
        let root = Column { Form(parts) }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        return (surface, all(root).compactMap { $0 as? TextNode })
    }

    // "Names are cut where they would take more than half of the form": all at the same width, whatever stands after them.
    @Test(arguments: [600.0, 340, 260, 220, 160, 120]) func theNamesOfANarrowFormLineUpToo(width: Double) throws {
        let long = "/Users/you/Movies/a folder with a long name/and one more"
        let (_, texts) = try form(width) {
            TextField("Background of the title", text: Value("")).labelled()
            NumberField("Size", number: Value(3.0), unit: "MB").labelled()
            Select("Case", options: ["Lower", "A longer option"], selected: Value(0)).labelled()
            Row {
                Text("Save to")
                Text(long, verbatim: true)
            }
            Row {
                Text("Codec")
                Text(long, verbatim: true)
                Button("Change") {}
            }
        }
        let names = texts.filter {
            ["Background of the title", "Size", "Case", "Save to", "Codec"].contains($0.written)
        }
        let widths = Set(names.map(\.frame.width))
        #expect(names.count == 5 && widths.count == 1, "\(names.map(\.frame.width))")
        #expect(try #require(widths.first) <= max(width / 2, 160))
    }

    @Test func aFormInARowOfAFormLinesUpItsOwnNames() throws {
        let (_, texts) = try form(600) {
            TextField("In", text: Value("")).labelled()
            Row {
                Form { TextField("A very very long inner name", text: Value("")).labelled() }
                Button("b") {}
            }
            Row {
                Heading("Everything about the export of this film")
                Spacer()
                Button("Reset") {}
            }
            Row { Text("a text alone in a row is no name either") }
        }
        #expect(try #require(texts.first { $0.written == "In" }).frame.width < 20)
    }

    @Test func aTextThatIsNoNameAnyMoreIsAsWideAsItself() throws {
        let locked = Value(false)
        let (surface, texts) = try form(600) {
            TextField("A longer name", text: Value("")).labelled()
            Row {
                Switcher(locked) { if $0 { Icon(.lock) } }
                Text("Wide")
                TextField("w", text: Value(""))
            }
        }
        let wide = try #require(texts.first { $0.written == "Wide" })
        let name = try #require(texts.first { $0.written == "A longer name" })
        #expect(wide.frame.width == name.frame.width)
        locked.value = true
        surface.layoutSubtreeIfNeeded()
        #expect(wide.frame.width < name.frame.width / 2)
    }

    // CONTROLS, "Select": "With its label beside it, it fills where the line of the two was given a width."
    @Test func aLabelledSelectFillsWhereItsLineDoes() throws {
        let options = ["Fit, at its own size at the most, in the middle", "Fill"]
        func box(_ width: Double, fills: Bool) throws -> CGRect {
            let look = try #require(
                Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
            let surface = Surface(look: look, size: CGSize(width: width, height: 200))
            let field = Select("Case", options: options, selected: Value(0)).labelled()
            let root = Column { Form { if fills { field.width(.fill) } else { field } } }.build()
            surface.adopt(root)
            surface.layoutSubtreeIfNeeded()
            func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
            return try #require(all(root).first { $0 is SelectNode }).frame
        }
        #expect(try box(900, fills: true).maxX == 900 && box(900, fills: false).maxX < 600)
        #expect(try box(200, fills: true).maxX == 200)
    }

    // SPEC 5, "Form": "or as wide as the app says." The names of two forms stand in one column then.
    @Test func theNamesOfAFormAreAsWideAsTheAppSays() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 600, height: 400))
        let root = Column {
            for name in ["In", "A longer name", "A name that is far longer than that"] {
                Form(names: .sizeHead) { TextField(name, text: Value("")).labelled() }
            }
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func all(_ node: Node) -> [Node] { [node] + node.children.flatMap(all) }
        let names = all(root).compactMap { $0 as? TextNode }
        #expect(names.count == 3 && names.allSatisfy { $0.frame.width == look.theme[.sizeHead] })
        #expect(Set(all(root).filter { $0 is TextFieldNode }.map(\.frame.minX)).count == 1)
    }

    // "The names of a form are muted", and a text that stops being one is in ink again.
    @Test func theNamesOfAFormAreMuted() throws {
        let locked = Value(false)
        let (surface, texts) = try form(600) {
            Row {
                Switcher(locked) { if $0 { Icon(.lock) } }
                Text("Wide")
                TextField("w", text: Value(""))
            }
            Text("Wide")
        }
        func strongest(_ text: TextNode) throws -> Int {
            surface.layoutSubtreeIfNeeded()
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let (box, ground) = (text.frame, Int(picture.pixel(1198, 798)[0]))
            return (Int(box.minY * 2)..<Int(box.maxY * 2)).flatMap { y in
                (Int(box.minX * 2)..<Int(box.maxX * 2)).map { abs(Int(picture.pixel($0, y)[0]) - ground) }
            }.max() ?? 0
        }
        let (name, alone) = (try #require(texts.first), try #require(texts.last))
        #expect(try strongest(name) < strongest(alone))
        locked.value = true
        #expect(try strongest(name) == strongest(alone))
    }
}
