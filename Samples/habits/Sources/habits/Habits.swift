import CoreGraphics
import Foundation
import Mullion

/// Soft greens and wide rows. The app's own name is the colour of a square that is still empty.
let squares = """
    { "format": 1, "name": "habits", "themes": {
        "dark": { "app.empty": "#1f2a22" }, "light": { "app.empty": "#dfe9da" },
        "dark-contrast": { "app.empty": "#262626" }, "light-contrast": { "app.empty": "#e0e0e0" } } }
    """
let meadow = """
    { "format": 1, "name": "meadow", "parent": "light", "scheme": "light",
      "base": { "font.mono": "Gill Sans", "font.prose": "Gill Sans", "text.case": "as-written", "text.heading.prefix": "✿", "text.small": 12,
                "text.body": 15, "text.title": 20, "size.row": 40, "size.bar": 36, "size.status": 28 },
      "color.bg": "#f3f8ef", "color.card": "#e4efdd", "color.raised": "#ffffff", "color.track": "#d3e3ca",
      "color.ink": "#1d3323", "color.muted": "#4a6650", "color.line": "#c5d8ba", "color.edge": "#6f8f73",
      "color.accent": "#2f6f3e", "color.solid": "#2f6f3e", "color.on-solid": "#ffffff",
      "color.tint": "rgba(47, 111, 62, 0.08)", "color.focus": "#1d3323", "app.empty": "#d9e8d0" }
    """

let habits = ["Walk", "Read", "Water the plants", "Stretch", "Early night"]
let days = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

/// A week of squares, a row for each habit. A click, or the arrow keys and space, tick one.
struct Week: CustomPart {
    /// The ticked squares, counted along the rows.
    let done: Value<Set<Int>>
    let at: Value<Int>
    let names = 150.0

    func size(in room: CGSize, _ theme: Theme) -> CGSize {
        CGSize(width: names + Double(days.count) * theme[.sizeRow], height: Double(habits.count + 1) * theme[.sizeRow])
    }

    private func box(_ square: Int, _ theme: Theme) -> CGRect {
        let side = theme[.sizeRow]
        return CGRect(
            x: names + Double(square % days.count) * side, y: Double(square / days.count + 1) * side, width: side,
            height: side)
    }

    private var all: Range<Int> { 0..<habits.count * days.count }

    private func flip(_ square: Int) {
        at.value = square
        done.value.formSymmetricDifference([square])
    }

    func draw(_ painter: Painter, in size: CGSize) {
        let side = painter.theme[.sizeRow]
        let down = (side - painter.lineHeight()) / 2
        for (place, day) in days.enumerated() {
            let start = names + Double(place) * side + (side - painter.width(of: day)) / 2
            painter.text(day, at: CGPoint(x: start, y: down), .muted)
        }
        for (row, habit) in habits.enumerated() {
            painter.text(habit, at: CGPoint(x: 0, y: Double(row + 1) * side + down))
        }
        for square in all {
            let box = box(square, painter.theme).insetBy(dx: 3, dy: 3)
            painter.fill(box, done.value.contains(square) ? .solid : Token<Color>("app.empty"))
            guard done.value.contains(square) else { continue }
            let tick = CGMutablePath()
            tick.move(to: CGPoint(x: box.minX + box.width * 0.28, y: box.midY))
            tick.addLine(to: CGPoint(x: box.minX + box.width * 0.44, y: box.minY + box.height * 0.66))
            tick.addLine(to: CGPoint(x: box.minX + box.width * 0.72, y: box.minY + box.height * 0.34))
            painter.path(tick, line: .onSolid, width: .lineFocus)
        }
    }

    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        switch input {
        case .press(let point, _, _):
            guard let square = all.first(where: { box($0, theme).contains(point) }) else { return false }
            flip(square)
        case .key(.space): flip(at.value)
        case .key(.left) where at.value % days.count > 0: at.value -= 1
        case .key(.right) where at.value % days.count < days.count - 1: at.value += 1
        case .key(.up) where at.value >= days.count: at.value -= days.count
        case .key(.down) where at.value + days.count < all.count: at.value += days.count
        default: return false
        }
        return true
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            name: "Week", value: "\(done.value.count) of \(all.count) done",
            items: all.map { square in
                ReaderItem(
                    .button, name: "\(habits[square / days.count]), \(days[square % days.count])",
                    value: done.value.contains(square) ? "done" : "not done",
                    hint: "Ticks this day, or takes the tick away.",
                    box: box(square, theme), focused: square == at.value, selected: done.value.contains(square)
                ) { flip(square) }
            })
    }

    var follows: [Follow] { [Follow(done), Follow(at)] }
}

@main
struct Habits: App {
    let done = Value<Set<Int>>([0, 1, 2, 4, 7, 9, 10, 14, 17, 22, 23, 24, 28, 30], undo: false)
    let asking = Value(false, undo: false)
    let at = Value(0, undo: false)

    var commands: [Command] {
        [
            Command(
                "week.new", name: "New week…", key: .command("n"), hint: "Asks first, then takes every tick away.",
                offHint: "No day is ticked.", when: done.map { !$0.isEmpty }
            ) { asking.value = true }
        ]
    }

    var tokens: TokenSet {
        get throws { try TokenSet.bundled().adding(appTokens: Data(squares.utf8)).adding(theme: Data(meadow.utf8)) }
    }
    var theme: ThemeChoice { .pinned("meadow") }

    var window: Window {
        Window("Habits") {
            Row {
                Heading("This week")
                Spacer()
                Button(command: "week.new")
            }
            Week(done: done, at: at)
            Dialog(
                "Start a new week?", body: "Every tick of this week is taken away. This cannot be undone.",
                safe: "Keep this week", act: "Start a new week", destroys: true, shown: asking
            ) { done.value = [] }
            Progress(done: done.map { Double($0.count) / Double(habits.count * days.count) })
        } status: {
            Hint(done.map { "\($0.count) of \(habits.count * days.count) done" })
        }
    }
}
