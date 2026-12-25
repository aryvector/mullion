import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Colour field": "Look: a square of the colour, then its value as text. Ways to set it: type a
// value (hex or r, g, b); choose a token of the current theme from a menu, so the colour follows the theme; or
// open the system's colour picker. Spoken: "fill, colour, accent" or "fill, colour, red 198, green 255, blue 0"."

@MainActor @Suite struct Colours {
    let look: Look
    let lime = Color(red: 198.0 / 255, green: 1, blue: 0)

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(height: Double = 500, @Parts _ parts: () -> [any Part])
        -> (surface: Surface, fields: [ColorFieldNode])
    {
        let surface = Surface(look: look, size: CGSize(width: 300, height: height))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func fields(_ node: Node) -> [ColorFieldNode] {
            ((node as? ColorFieldNode).map { [$0] } ?? []) + node.children.flatMap(fields)
        }
        return (surface, fields(root))
    }

    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func bytes(_ color: Color) -> [UInt8] {
        [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    /// The colour in the middle of the field's square.
    private func square(_ surface: Surface, _ field: ColorFieldNode) throws -> [UInt8] {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        // The square stands `space.3` (6) inside the box and is `size.icon` (14) a side.
        return picture.pixel(Int((field.frame.minX + 6 + 7) * 2), Int((field.frame.minY + field.box.midY) * 2))
    }

    @Test func itShowsASquareOfTheColourAndItsValueAsText() throws {
        let (surface, fields) = show {
            ColorField("Fill", color: Value(.fixed(lime)))
            ColorField("Edge", color: Value(.token(.accent)))
            ColorField("Wash", color: Value(.fixed(Color(red: 1, green: 0, blue: 0, alpha: 0.5))))
        }
        #expect(fields.map(\.resting.text) == ["#c6ff00", "accent", "#ff000080"])
        #expect(try square(surface, fields[0]) == bytes(lime))
        #expect(try square(surface, fields[1]) == bytes(look.theme[.accent]))
        let items = fields.compactMap(\.items.first)
        #expect(items.map(\.name) == ["Fill", "Edge", "Wash"])
        #expect(
            items.map(\.value) == [
                "red 198, green 255, blue 0", "accent", "red 255, green 0, blue 0, opacity \(Words.percent(0.5))",
            ])
        for item in items {
            guard case .colorWell = item.role else {
                Issue.record("\(item.name) is no colour")
                continue
            }
        }
    }

    // "choose a token of the current theme ... so the colour follows the theme".
    @Test func aTokensColourFollowsTheTheme() throws {
        let (surface, fields) = show { ColorField("Fill", color: Value(.token(.ink))) }
        let field = try #require(fields.first)
        let dark = try square(surface, field)
        #expect(dark == bytes(look.theme[.ink]))
        look.choose(.pinned("light"))
        #expect(try square(surface, field) == bytes(look.theme[.ink]))
        #expect(try square(surface, field) != dark)
    }

    @Test func aColourIsTypedAsHexAsThreeNumbersOrAsATokensName() throws {
        let color = Value(ColorField.Pick.token(.accent))
        let (surface, _) = show { ColorField("Fill", color: color) }
        surface.keyPressed(.tab)
        let typed: [(String, ColorField.Pick)] = [
            ("#C6FF00", .fixed(lime)), ("ff0000", .fixed(Color(red: 1, green: 0, blue: 0))),
            ("0, 0, 255", .fixed(Color(red: 0, green: 0, blue: 1))),
            ("198 255 0", .fixed(lime)), ("#ff000080", .fixed(Color(red: 1, green: 0, blue: 0, alpha: 128.0 / 255))),
            ("warn", .token(.warn)), (" color.bad ", .token(.bad)),
            // The short form of hex, each digit written once.
            ("#00f", .fixed(Color(red: 0, green: 0, blue: 1))), ("f00", .fixed(Color(red: 1, green: 0, blue: 0))),
        ]
        for (text, pick) in typed {
            try type(text, into: surface)
            // Nothing is taken half typed.
            #expect(color.value != pick)
            surface.keyPressed(.return)
            #expect(color.value == pick, "\(text)")
        }
        // What was typed is shown as the field writes a colour.
        try type("#C6FF00", into: surface)
        surface.keyPressed(.return)
        #expect(surface.editor?.string == "#c6ff00")
    }

    @Test func aTextThatIsNoColourIsRefusedAndTheMessageSaysHowToWriteOne() throws {
        let color = Value(ColorField.Pick.fixed(lime))
        let (surface, fields) = show { ColorField("Fill", color: color) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        for wrong in ["lime", "#12345", "1, 2", "#gg0000", "", "#00", "1, 2, 3, 4"] {
            try type(wrong, into: surface)
            surface.keyPressed(.return)
            #expect(color.value == .fixed(lime), "\(wrong)")
            #expect(field.problem == "This needs a colour. Type one as #c6ff00 or as 198, 255, 0.", "\(wrong)")
        }
        // Three numbers of which one is too large: the message names the range.
        for wrong in ["300, 0, 0", "0 0 256"] {
            try type(wrong, into: surface)
            surface.keyPressed(.return)
            #expect(color.value == .fixed(lime), "\(wrong)")
            #expect(field.problem == "This needs a number from 0 to 255.", "\(wrong)")
        }
        #expect(surface.keyPressed(.escape))
        #expect(field.problem == nil && surface.editor?.string == "#c6ff00")
    }

    // CONTROLS, "True of every control": the focus ring is "outside its edge". The menu opens under the field
    // and lies over the lower part of that ring: the ring is not drawn on the menu, and the rest of it stays.
    @Test func theRingStaysRoundWhatTheOpenMenuLeavesOfTheField() throws {
        let (surface, fields) = show { ColorField("Fill", color: Value(.token(.accent))) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        surface.keyPressed(.down)
        surface.layoutSubtreeIfNeeded()
        let menu = try #require(surface.overlay)
        let ring = field.ring(in: look.theme)
        #expect(menu.frame.intersects(ring))
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let focus = look.theme[.focus]
        let ink = [focus.red, focus.green, focus.blue, focus.alpha].map { UInt8(($0 * 255).rounded()) }
        // The top of the ring shows; where the ring's bottom would cross the menu there is menu.
        #expect(picture.pixel(Int(ring.midX * 2), Int(ring.minY * 2) + 1) == ink)
        #expect(picture.pixel(Int(ring.midX * 2), Int(ring.maxY * 2) - 2) != ink)
        surface.keyPressed(.escape)
        surface.drawNow()
        #expect(surface.overlay == nil && surface.ringDrawn != nil)
    }

    @Test func theDownArrowOpensTheThemesColoursAndReturnTakesOne() throws {
        let color = Value(ColorField.Pick.token(.accent))
        let (surface, fields) = show { ColorField("Fill", color: color, tokens: [.ink, .accent, .warn]) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        #expect(surface.overlay == nil)
        #expect(surface.keyPressed(.down))
        surface.layoutSubtreeIfNeeded()
        let menu = try #require(surface.overlay as? MenuNode)
        #expect(menu.items.map(\.name) == ["ink", "accent", "warn", "Colour picker…"])
        #expect(menu.items.map(\.value) == ["1 of 4", "ticked, 2 of 4", "3 of 4", "4 of 4"])
        // Under the field, not over it: the field goes on showing what is typed.
        #expect(Double(menu.frame.minY) >= Double(field.frame.minY + field.box.maxY))
        #expect(menu.highlighted == 1)
        surface.keyPressed(.down)
        surface.keyPressed(.return)
        #expect(color.value == .token(.warn) && surface.overlay == nil)
        #expect(surface.editor?.string == "warn" && surface.focused === field)
        // Escape closes the menu and keeps the colour.
        surface.keyPressed(.down)
        #expect(surface.overlay != nil)
        #expect(surface.keyPressed(.escape))
        #expect(surface.overlay == nil && color.value == .token(.warn))
    }

    // The field goes on showing what is typed, so its menu never lies over it: it opens under the field, or
    // over it where there is more room, and shows a part of itself where neither side has room for all of it.
    @Test func theMenuNeverCoversItsField() throws {
        for (height, filler) in [(200.0, 0.0), (300.0, 200.0)] {
            let (surface, fields) = show(height: height) {
                Spacer().height(.fixed(filler))
                ColorField("Fill", color: Value(.token(.accent)))
            }
            let field = try #require(fields.first)
            let box = field.box.offsetBy(dx: field.frame.minX, dy: field.frame.minY)
            surface.keyPressed(.tab)
            surface.keyPressed(.down)
            surface.layoutSubtreeIfNeeded()
            let menu = try #require(surface.overlay as? MenuNode)
            #expect(!menu.frame.intersects(box), "\(menu.frame) \(box)")
            #expect(surface.bounds.contains(menu.frame))
            #expect(filler == 0 ? menu.frame.minY == box.maxY : menu.frame.maxY == box.minY)
            let whole = CGRect(origin: .zero, size: menu.frame.size)
            // The ticked colour is in what shows, and so is the last row once the keys reach it.
            #expect(whole.contains(menu.row(9)))
            surface.keyPressed(.end)
            #expect(whole.intersects(menu.row(17)) && !whole.intersects(menu.row(0)))
            // The wheel moves what shows, as far as there is more.
            #expect(menu.scroll(by: CGSize(width: 0, height: 10_000)))
            #expect(menu.row(0).minY >= 0 && whole.contains(menu.row(0)))
            surface.keyPressed(.escape)
        }
    }

    @Test func theArrowAtTheEndOpensTheMenuAndIsAButtonOfItsOwn() throws {
        let color = Value(ColorField.Pick.fixed(lime))
        let (surface, fields) = show {
            ColorField("Fill", color: color)
            Button("other") {}
        }
        let field = try #require(fields.first)
        let arrow = CGPoint(x: field.frame.maxX - 12, y: field.frame.minY + field.box.midY)
        surface.pointerDown(at: arrow)
        surface.pointerUp(at: arrow)
        surface.layoutSubtreeIfNeeded()
        let menu = try #require(surface.overlay as? MenuNode)
        // Every colour of the kit, then the picker; none is ticked for a colour that is no token.
        #expect(menu.items.count == 17 && menu.items.allSatisfy { withoutPlace($0.value).isEmpty })
        #expect(menu.items.first?.name == "bg")
        surface.keyPressed(.escape)
        let button = try #require(field.items.last)
        #expect(button.name == "Theme colours for Fill")
        button.press?()
        #expect(surface.overlay != nil)
        // The field leaves, and its menu goes with it.
        surface.keyPressed(.tab)
        #expect(surface.overlay == nil)
    }

    @Test func theLastRowOpensTheSystemsPickerAndItsColourIsTaken() throws {
        let color = Value(ColorField.Pick.token(.accent))
        let (surface, fields) = show { ColorField("Fill", color: color, tokens: [.accent]) }
        surface.keyPressed(.tab)
        surface.keyPressed(.down)
        surface.keyPressed(.end)
        surface.keyPressed(.return)
        #expect(surface.overlay == nil)
        let panel = NSColorPanel.shared
        // The picker starts on the field's colour, and that alone changes nothing.
        let start = try #require(panel.color.usingColorSpace(.sRGB))
        let accent = look.theme[.accent]
        #expect(abs(start.redComponent - accent.red) < 0.002 && abs(start.greenComponent - accent.green) < 0.002)
        NotificationCenter.default.post(name: NSColorPanel.colorDidChangeNotification, object: panel)
        #expect(color.value == .token(.accent))
        panel.color = NSColor(srgbRed: 1, green: 51.0 / 255, blue: 0, alpha: 1)
        NotificationCenter.default.post(name: NSColorPanel.colorDidChangeNotification, object: panel)
        #expect(color.value == .fixed(Color(red: 1, green: 51.0 / 255, blue: 0)))
        #expect(fields.first?.resting.text == "#ff3300" || surface.editor?.string == "#ff3300")
        // A window of the test driver never puts the picker on the screen.
        #expect(!panel.isVisible)
    }

    // The system's picker is one panel for the whole app: it sets the field that opened it last, in whatever
    // window, and no other.
    @Test func thePickerSetsOnlyTheFieldThatOpenedItLast() throws {
        let (first, second) = (Value(ColorField.Pick.token(.accent)), Value(ColorField.Pick.token(.accent)))
        let (main, _) = show { ColorField("Fill", color: first, tokens: [.accent]) }
        let (tool, _) = show { ColorField("Edge", color: second, tokens: [.accent]) }
        tool.colorPicker = main.colorPicker
        for surface in [main, tool] {
            surface.keyPressed(.tab)
            surface.keyPressed(.down)
            surface.keyPressed(.end)
            surface.keyPressed(.return)
        }
        let panel = NSColorPanel.shared
        panel.color = NSColor(srgbRed: 0, green: 51.0 / 255, blue: 1, alpha: 1)
        NotificationCenter.default.post(name: NSColorPanel.colorDidChangeNotification, object: panel)
        #expect(first.value == .token(.accent))
        #expect(second.value == .fixed(Color(red: 0, green: 51.0 / 255, blue: 1)))
    }

    @Test func colorsThatDifferReadMixedAndTheFirstChangeSetsThemAll() throws {
        let color = Value(ColorField.Pick.fixed(lime))
        let mixed = Value(true)
        let (surface, fields) = show { ColorField("Fill", color: color, mixed: mixed) }
        let field = try #require(fields.first)
        #expect(field.resting.text == "mixed" && field.items.first?.value == "mixed")
        // No one colour to show: the square is empty.
        #expect(try square(surface, field) == bytes(look.theme[.bg]))
        surface.keyPressed(.tab)
        try type("#ff0000", into: surface)
        surface.keyPressed(.return)
        #expect(color.value == .fixed(Color(red: 1, green: 0, blue: 0)))
        // Also the colour the value holds already: not every thing had it.
        var told = 0
        let watch = color.watch { told += 1 }
        try type("#ff0000", into: surface)
        surface.keyPressed(.return)
        #expect(told == 1)
        _ = watch
    }

    // "A field of things that differed … go back to what stood before the typing": here the colour that was chosen in
    // the menu for all of them.
    @Test func escapeAfterAChoiceAndAReturnShowsTheColourTheThingsAgreeOn() throws {
        let (color, mixed) = (Value(ColorField.Pick.fixed(lime)), Value(true))
        let watch = color.watch { mixed.value = false }
        let (surface, fields) = show { ColorField("Fill", color: color, tokens: [.accent], mixed: mixed) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        surface.keyPressed(.down)
        surface.keyPressed(.return)
        try #require(color.value == .token(.accent) && !mixed.value)
        try type("#ff0000", into: surface)
        surface.keyPressed(.return)
        #expect(color.value == .fixed(Color(red: 1, green: 0, blue: 0)))
        #expect(surface.keyPressed(.escape))
        #expect(color.value == .token(.accent) && surface.editor?.string == "accent")
        surface.keyPressed(.return)
        #expect(field.problem == nil)
        surface.focus(nil)
        #expect(field.problem == nil && field.resting.text == "accent")
        _ = watch
    }

    @Test func aFieldThatIsOffOpensNothing() throws {
        let (surface, fields) = show { ColorField("Fill", color: Value(.fixed(lime)), when: Value(false)) }
        let field = try #require(fields.first)
        let arrow = CGPoint(x: field.frame.maxX - 12, y: field.frame.minY + field.box.midY)
        surface.pointerDown(at: arrow)
        surface.pointerUp(at: arrow)
        #expect(surface.overlay == nil && surface.focused == nil && field.items.first?.isOff == true)
    }

    // A colour that app code made from what is no number is written as nought, never a crash.
    @Test func aColourPartThatIsNoNumberCountsAsNought() {
        #expect(Color(red: .nan, green: 2, blue: -1, alpha: .infinity).bytes == [0, 255, 0, 255])
    }

    // CONTROLS, "Colour field": "Spoken: "fill, colour, red 198, green 255, blue 0"." While it is typed in, the
    // system's text view speaks for it so.
    @Test func whileItIsTypedInItIsSpokenAsAColour() throws {
        let (surface, _) = show { ColorField("Fill", color: Value(.fixed(lime))) }
        surface.keyPressed(.tab)
        let editor = try #require(surface.editor)
        #expect(editor.accessibilityValueDescription() == "red 198, green 255, blue 0")
        #expect(editor.accessibilityRoleDescription() == NSAccessibility.Role.colorWell.description(with: nil))
        // A screen reader asks by the attribute's name, the way the system's older interface reads an element:
        // the same name, value and words of the role come back.
        func asked(_ attribute: NSAccessibility.Attribute) -> String? {
            editor.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: attribute.rawValue)?
                .takeUnretainedValue() as? String
        }
        #expect(asked(.roleDescription) == NSAccessibility.Role.colorWell.description(with: nil))
        #expect(asked(.description) == "Fill" && asked(.valueDescription) == "red 198, green 255, blue 0")
    }

    // A colour that was set from elsewhere while the field has the keyboard is the one it holds: the colour it had
    // at the focus can be typed again.
    @Test func afterAChangeFromElsewhereTheColourOfTheFocusCanBeTypedAgain() throws {
        let red = ColorField.Pick.fixed(Color(red: 1, green: 0, blue: 0))
        let color = Value(red)
        let (surface, _) = show { ColorField("Fill", color: color) }
        surface.keyPressed(.tab)
        color.value = .fixed(lime)
        try type("#ff0000", into: surface)
        surface.keyPressed(.return)
        #expect(color.value == red)
        // Escape goes back to the last change from elsewhere.
        color.value = .fixed(lime)
        try type("#0000ff", into: surface)
        #expect(surface.keyPressed(.escape))
        #expect(color.value == .fixed(lime) && surface.editor?.string == lime.hex)
    }
}
