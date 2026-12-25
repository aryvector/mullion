import Foundation
import Mullion

/// An old amber screen, with square corners and buttons that Mullion draws.
let amber = """
    { "format": 1, "name": "amber", "parent": "dark", "scheme": "dark",
      "base": { "window.frame": "drawn", "font.mono": "Monaco", "text.heading.prefix": ">", "text.body": 12,
                "size.row": 20 },
      "color.bg": "#120b00", "color.card": "#1c1200", "color.raised": "#241700", "color.track": "#2c1d00",
      "color.ink": "#ffb000", "color.muted": "#c08400", "color.off": "#7a5400", "color.line": "#3d2900",
      "color.edge": "#8f6300", "color.accent": "#ffd060", "color.solid": "#ffb000", "color.on-solid": "#120b00",
      "color.tint": "rgba(255, 176, 0, 0.12)", "color.focus": "#ffd060" }
    """

@main
struct Console: App {
    let lines = ListValue(["ready.", "type help and press return"])
    let last = Value<Int?>(1)
    let typed = Value("")

    var commands: [Command] {
        [
            Command("line.run", name: "run", hint: "runs the typed line") {
                guard !typed.value.isEmpty else { return }
                run(typed.value)
                typed.value = ""
            },
            Command("line.clear", name: "clear", key: .command("k"), hint: "empties the screen") { show(nil) },
        ]
    }

    var tokens: TokenSet { get throws { try TokenSet.bundled().adding(theme: Data(amber.utf8)) } }
    var theme: ThemeChoice { .pinned("amber") }

    var window: Window {
        Window("console", width: 600, height: 380) {
            List(lines, selected: last, named: "screen") { Text($0) }
            Row(align: .end) {
                TextField("line", text: typed)
                Button(command: "line.run", style: .main)
            }
        } bar: {
            Button(command: "line.clear", style: .bare)
        } status: {
            Hint(lines.count.map { "lines: \($0)" })
        }
    }

    func run(_ line: String) {
        let words = line.split(separator: " ").map(String.init)
        switch words.first?.lowercased() {
        case "help":
            show(
                line, "help         this list", "count TEXT   how many words and letters",
                "flip TEXT    the text from its end", "clear        an empty screen")
        case "count": show(line, "\(words.count - 1) words, \(words.dropFirst().joined().count) letters")
        case "flip": show(line, String(words.dropFirst().joined(separator: " ").reversed()))
        case "clear": show(nil)
        default: show(line, "no such command. type help for the list")
        }
    }

    /// Writes the line that was typed and its answer, and stands on the last row. No line starts a new screen.
    func show(_ line: String?, _ answers: String...) {
        lines.set(line.map { lines.rows + ["> " + $0] + answers } ?? ["ready."])
        last.value = lines.rows.count - 1
    }
}
