import AppKit
import Testing

@testable import Mullion

/// `radius`: "Mullion's controls, menus, tooltips and dialogs are drawn with it. 0 in the bundled themes."
@MainActor @Suite struct RoundCorners {
    /// The dark look with corners this round.
    private func look(_ radius: Double) throws -> Look {
        let file = """
            { "format": 1, "name": "round", "parent": "dark", "scheme": "dark", "base": { "radius": \(radius) } }
            """
        let set = try TokenSet.bundled().adding(theme: Data(file.utf8))
        let look = try #require(Look(tokens: set, systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("round"))
        return look
    }

    private func show(_ part: any Part, _ radius: Double) throws -> (surface: Surface, control: ControlNode) {
        let surface = Surface(look: try look(radius), size: CGSize(width: 400, height: 160))
        surface.adopt(Column { part }.padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        return (surface, try #require(find(ControlNode.self, in: surface.root)))
    }

    private func shot(_ surface: Surface) throws -> Picture {
        let image = try #require(surface.picture())
        return try #require(Picture(image))
    }

    private func bytes(_ color: Token<Color>, _ surface: Surface) -> [UInt8] {
        let color = surface.look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    /// The outermost pixel of each corner of a box.
    private func corners(_ picture: Picture, _ box: CGRect) -> [[UInt8]] {
        let (left, right) = (Int(box.minX * 2), Int(box.maxX * 2) - 1)
        let (top, bottom) = (Int(box.minY * 2), Int(box.maxY * 2) - 1)
        return [(left, top), (right, top), (left, bottom), (right, bottom)].map { picture.pixel($0, $1) }
    }

    /// The middle of the top, the bottom, the left and the right side of a box.
    private func sides(_ picture: Picture, _ box: CGRect) -> [[UInt8]] {
        let (left, right) = (Int(box.minX * 2), Int(box.maxX * 2) - 1)
        let (top, bottom) = (Int(box.minY * 2), Int(box.maxY * 2) - 1)
        let (x, y) = (Int(box.midX * 2), Int(box.midY * 2))
        return [(x, top), (x, bottom), (left, y), (right, y)].map { picture.pixel($0, $1) }
    }

    nonisolated static let controls = [
        "button", "main button", "toggle button", "tick box", "switch", "choice", "field", "number", "select", "key",
    ]

    private func control(_ name: String) -> any Part {
        switch name {
        case "button": Button("Go") {}
        case "main button": Button("Go", style: .main) {}
        case "toggle button": ToggleButton("Snap", on: Value(true))
        case "tick box": TickBox("Bold", on: Value(true))
        case "switch": Switch("Wrap", on: Value(true))
        case "choice": Choice("When", options: ["Hold", "Leave"], selected: Value(0))
        case "field": TextField("Name", text: Value("Intro"))
        case "number": NumberField("Gain", number: Value(2))
        case "select": Select("Size", options: ["Small", "Large"], selected: Value(0))
        default: KeyField("Split", key: Value(nil))
        }
    }

    @Test(arguments: controls) func aControlHasTheCornersOfItsTheme(name: String) throws {
        let (square, round) = (try show(control(name), 0), try show(control(name), 6))
        let box = round.control.onSurface(round.control.ringBox)
        #expect(box == square.control.onSurface(square.control.ringBox))
        let (before, after) = (try shot(square.surface), try shot(round.surface))
        let ground = bytes(.bg, round.surface)
        #expect(corners(before, box).allSatisfy { $0 != ground })
        #expect(corners(after, box).allSatisfy { $0 == ground })
        // Between the corners nothing changes: the line is as thick and as sharp.
        #expect(sides(after, box) == sides(before, box))
        // Four squares of the radius, in pixels: more than that is something else that moved.
        #expect(before.pixelsOff(from: after).map { $0 <= 4 * 12 * 12 } == true)
    }

    // The bundled themes draw what they drew: the very same marks.
    @Test func withoutARadiusNothingIsRound() throws {
        let theme = try look(0).theme
        let tape = Tape()
        let painter = Painter(onto: tape, theme: theme, scale: 2, fonts: FontBook())
        let box = CGRect(x: 4, y: 4, width: 60, height: 24)
        painter.fill(box, .solid, rounded: true)
        painter.outline(box, .edge, rounded: true)
        painter.rounded(box) { painter.fill(box, .tint) }
        #expect(tape.marks.count == 6)
        let areFills = tape.marks.allSatisfy { if case .fill = $0 { true } else { false } }
        #expect(areFills)
    }

    // The ends of a control are half circles at the most, and a small box stays a box: a tick box is no circle.
    @Test func aCornerIsHeldToItsBox() throws {
        let context = try #require(
            CGContext(
                data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let painter = Painter(context, theme: try look(5000).theme, scale: 2, fonts: FontBook())
        let control = painter.theme[.sizeControl]
        #expect(painter.corner(of: CGRect(x: 0, y: 0, width: 90, height: control)) == control / 2)
        #expect(painter.corner(of: CGRect(x: 0, y: 0, width: 12, height: 12)) == 3)
        // Boxes with no room, and less than none, are drawn without stopping the app.
        for side in [-4.0, 0, 0.1, 0.5, 1, 1.5, 3] {
            let box = CGRect(x: 1, y: 1, width: side, height: 20)
            for width in [Token<Double>.lineThin, .lineFocus] {
                painter.outline(box, .edge, width: width, rounded: true)
            }
            painter.outline(box, .edge, width: .lineFocus, corner: 400)
            painter.fill(box, .edge, rounded: true)
            painter.rounded(box) { painter.fill(box, .edge) }
        }
    }

    @Test func theRingGoesRoundTheCorners() throws {
        let made = try show(Button("Go") {}, 6)
        made.surface.focus(made.control)
        let picture = try shot(made.surface)
        let ring = made.control.ring(in: made.surface.look.theme)
        #expect(corners(picture, ring).allSatisfy { $0 == bytes(.bg, made.surface) })
        #expect(sides(picture, ring).allSatisfy { $0 == bytes(.focus, made.surface) })
    }

    // What lies over the window lets the window show at its corners, and the lit row ends where the menu does.
    @Test func aMenuIsRoundAndSoIsItsLitRow() throws {
        let made = try show(Select("Size", options: ["Small", "Large"], selected: Value(0)), 6)
        made.control.act()
        made.surface.layoutSubtreeIfNeeded()
        let overlay = try #require(made.surface.overlay)
        let menu = try #require(overlay.covering.first)
        let picture = try shot(made.surface)
        #expect(corners(picture, menu).allSatisfy { $0 == bytes(.bg, made.surface) })
        #expect(sides(picture, menu).allSatisfy { $0 == bytes(.muted, made.surface) })
    }
}
