import CoreGraphics
import Foundation
import Mullion

/// Deep plum and pink, with a wide-set face.
let plum = """
    { "format": 1, "name": "plum", "parent": "dark", "scheme": "dark",
      "base": { "font.mono": "Futura", "text.heading.prefix": "◆", "text.body": 13, "text.title": 15,
                "size.control": 28, "size.bar": 36 },
      "color.bg": "#1f1230", "color.card": "#2a1a40", "color.raised": "#332050", "color.track": "#3b2759",
      "color.ink": "#f6ecff", "color.muted": "#c0a8dc", "color.off": "#7d6a96", "color.line": "#432e63",
      "color.edge": "#9a7fbd", "color.accent": "#ff8fd0", "color.solid": "#ff8fd0", "color.on-solid": "#1f1230",
      "color.tint": "rgba(255, 143, 208, 0.12)", "color.focus": "#ff8fd0" }
    """

/// The colours side by side. Under each stands its contrast with the background it would be read on.
struct Swatches: CustomPart {
    let colours: [Value<ColorField.Pick>]

    func size(in room: CGSize, _ theme: Theme) -> CGSize {
        CGSize(width: 560, height: 190 + theme[.sizeRow])
    }

    private func boxes(in size: CGSize, _ theme: Theme) -> [CGRect] {
        let wide = size.width / Double(colours.count)
        return colours.indices.map {
            CGRect(x: Double($0) * wide, y: 0, width: wide, height: size.height - theme[.sizeRow])
        }
    }

    private func contrast(_ colour: Value<ColorField.Pick>, _ theme: Theme) -> String {
        String(format: "%.1f to 1", colour.value.color(in: theme).over(theme[.bg]).contrast(with: theme[.bg]))
    }

    func draw(_ painter: Painter, in size: CGSize) {
        for (colour, box) in zip(colours, boxes(in: size, painter.theme)) {
            painter.fill(box, color: colour.value.color(in: painter.theme))
            painter.text(contrast(colour, painter.theme), at: CGPoint(x: box.minX, y: box.maxY + 6), .muted)
        }
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            name: "Contrast with the background",
            items: zip(colours, boxes(in: size, theme)).enumerated().map { place, pair in
                ReaderItem(.text, name: "Colour \(place + 1)", value: contrast(pair.0, theme), box: pair.1)
            })
    }

    var follows: [Follow] { colours.map { Follow($0) } }

    /// There is something to read here and nothing to press.
    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { false }
}

@main
struct Palette: App {
    // Kept out of undo: a typed colour is no step, and an older "turn round" that is undone would put it away.
    let colours = [
        Value(ColorField.Pick.fixed(Color(red: 1, green: 0.42, blue: 0.42)), undo: false),
        Value(ColorField.Pick.fixed(Color(red: 1, green: 0.72, blue: 0.3)), undo: false),
        Value(ColorField.Pick.fixed(Color(red: 0.98, green: 0.94, blue: 0.55)), undo: false),
        Value(ColorField.Pick.fixed(Color(red: 0.42, green: 0.85, blue: 0.65)), undo: false),
        Value(ColorField.Pick.fixed(Color(red: 0.36, green: 0.65, blue: 0.98)), undo: false),
    ]

    let note = Value("The numbers are each colour's contrast with the window. Text needs 4.5 to 1.")

    var commands: [Command] {
        [
            Command("palette.reverse", name: "Turn round", key: .command("r"), hint: "Puts the last colour first.") {
                for (colour, new) in zip(colours, colours.map(\.value).reversed()) { colour.value = new }
            }
        ]
    }

    var tokens: TokenSet { get throws { try TokenSet.bundled().adding(theme: Data(plum.utf8)) } }
    var theme: ThemeChoice { .pinned("plum") }

    var window: Window {
        Window("Palette", width: 680, smallestWidth: 560) {
            Row {
                Heading("Five colours")
                Spacer()
                Button(command: "palette.reverse")
            }
            Swatches(colours: colours).width(.fill)
            Row(align: .start) {
                for (place, colour) in colours.enumerated() { ColorField("Colour \(place + 1)", color: colour) }
            }
        } status: {
            Hint(note)
        }
    }
}
