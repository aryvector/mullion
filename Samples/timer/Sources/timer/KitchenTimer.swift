import CoreGraphics
import Foundation
import Mullion

/// A warm kitchen look: cream, tomato and a round face for the letters.
let kitchen = """
    { "format": 1, "name": "kitchen", "parent": "light", "scheme": "light",
      "base": { "font.mono": "Avenir Next", "text.case": "as-written", "text.body": 13, "text.title": 14,
                "size.control": 28, "size.main": 34, "size.target": 28 },
      "color.bg": "#fff6ea", "color.card": "#fdebd5", "color.raised": "#fffdf9", "color.track": "#f3dcc0",
      "color.ink": "#3a1f14", "color.muted": "#7a5140", "color.line": "#ecd0b0", "color.edge": "#a87a5f",
      "color.accent": "#b3341c", "color.solid": "#b3341c", "color.on-solid": "#fff6ea",
      "color.tint": "rgba(179, 52, 28, 0.08)", "color.focus": "#b3341c" }
    """

/// The size of the time in the middle of the dial, the same in every theme.
let sizes = """
    { "format": 1, "name": "timer", "base": { "app.time": 40 }, "themes": {} }
    """

func written(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

/// An hour as a dial. A press, a drag or the arrow keys set the minutes.
struct Dial: CustomPart {
    let left: Value<Int>
    let running: Value<Bool>

    func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 240, height: 240) }

    func draw(_ painter: Painter, in size: CGSize) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let around = min(size.width, size.height) / 2 - 8
        painter.path(circle(middle, around), fill: .track)
        let slice = CGMutablePath()
        slice.move(to: middle)
        slice.addArc(
            center: middle, radius: around, startAngle: -.pi / 2,
            endAngle: -.pi / 2 + Double(left.value) / 3600 * 2 * .pi, clockwise: false)
        slice.closeSubpath()
        painter.path(slice, fill: .solid)
        painter.path(circle(middle, around * 0.72), fill: .bg)
        for mark in 0..<12 {
            let turn = Double(mark) / 12 * 2 * .pi
            painter.line(
                from: CGPoint(x: middle.x + cos(turn) * around * 0.64, y: middle.y + sin(turn) * around * 0.64),
                to: CGPoint(x: middle.x + cos(turn) * around * 0.68, y: middle.y + sin(turn) * around * 0.68),
                .muted, width: .lineFocus)
        }
        let time = written(left.value)
        let big = Token<Double>("app.time")
        painter.text(
            time,
            at: CGPoint(
                x: middle.x - painter.width(of: time, size: big, bold: true) / 2,
                y: middle.y - painter.lineHeight(big) / 2),
            size: big, bold: true)
    }

    private func circle(_ middle: CGPoint, _ radius: Double) -> CGPath {
        CGPath(
            ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2),
            transform: nil)
    }

    /// The minutes at that place, from twelve o'clock round as the hand of a clock goes.
    private func turn(to point: CGPoint, in size: CGSize) {
        let turn = atan2(point.x - size.width / 2, size.height / 2 - point.y) / (2 * .pi)
        left.value = Int(((turn < 0 ? turn + 1 : turn) * 60).rounded()) * 60
    }

    private func add(_ minutes: Int) { left.value = min(max((left.value / 60 + minutes) * 60, 0), 3600) }

    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        guard !running.value else { return false }
        switch input {
        // A press on the time in the middle, or in a corner, sets nothing.
        case .press(let point, _, _)
        where (0.3...0.5).contains(hypot(point.x - size.width / 2, point.y - size.height / 2) / size.width):
            turn(to: point, in: size)
        case .drag(let point, _): turn(to: point, in: size)
        case .key(.left): add(-1)
        case .key(.right): add(1)
        case .key(.down): add(-5)
        case .key(.up): add(5)
        default: return false
        }
        return true
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            .slider(now: Double(left.value / 60), in: 0...60), name: "Time left", value: written(left.value),
            hint: "Drag round the dial, or use the arrow keys.",
            adjust: { steps in if !running.value { add(steps) } })
    }

    var follows: [Follow] { [Follow(left)] }

    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
}

@main
struct KitchenTimer: App {
    let left = Value(25 * 60, undo: false)
    let running = Value(false, undo: false)
    /// Counts the starts and stops, so that the wait of an earlier run knows it is over.
    let run = Value(0, undo: false)
    let said = Value("Set the dial, then start", undo: false)

    var commands: [Command] {
        [
            Command("timer.stop", name: "Stop", key: .escape, hint: "Stops the countdown.", when: running) {
                stop("Stopped with \(written(left.value)) left")
            }
        ]
    }

    var tokens: TokenSet {
        get throws { try TokenSet.bundled().adding(appTokens: Data(sizes.utf8)).adding(theme: Data(kitchen.utf8)) }
    }
    var theme: ThemeChoice { .pinned("kitchen") }

    var window: Window {
        Window("Timer", width: 340) {
            Column(gap: .space7, align: .center) {
                Dial(left: left, running: running)
                Row {
                    preset("Tea", 4)
                    preset("Eggs", 8)
                    preset("Bread", 40)
                }
                Button("Start", style: .main, key: .return, when: left.map { $0 > 0 }, running: running) {
                    stop("Stopped with \(written(left.value)) left")
                } action: {
                    start()
                }
            }
            .width(.fill)
        } status: {
            Hint(said)
        }
    }

    func preset(_ name: String, _ minutes: Int) -> any Part {
        Button("\(name) \(minutes)", when: running.map { !$0 }) { left.value = minutes * 60 }
            .hint("Sets the dial to \(minutes) minutes.")
    }

    func start() {
        running.value = true
        run.value += 1
        said.value = "Counting down"
        let mine = run.value
        let clock = ContinuousClock()
        let end = clock.now + .seconds(left.value)
        // One wake a second, and none while the timer stands.
        Task {
            while left.value > 0 {
                do { try await clock.sleep(until: end - .seconds(left.value - 1)) } catch { return }
                guard run.value == mine else { return }
                left.value -= 1
            }
            stop("Time is up")
        }
    }

    func stop(_ why: String) {
        running.value = false
        run.value += 1
        said.value = why
    }
}
