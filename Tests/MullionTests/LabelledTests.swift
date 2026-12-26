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
        for name in ["Speed", "Stretch to"] {
            let label = try #require(nodes.compactMap { $0 as? TextNode }.first { $0.written == name })
            let field = try #require(nodes.compactMap { $0 as? EntryNode }.first { $0.items.first?.name == name })
            func middle() -> Double { field.frame.minY + field.box.midY }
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
}
