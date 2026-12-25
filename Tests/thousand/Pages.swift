import CoreGraphics

// A release build opens the library to no test, and has no such pages: the budget lines are of a debug build.
#if DEBUG
    @testable import Mullion

    // The pages the budget lines of 1,000 controls are measured on (SPEC section 15), for the tests and for the
    // small program beside this file that shows one of them in a process of its own.

    enum Thousand {
        private static func name(_ number: Int) -> String {
            String(repeating: "0", count: 4 - "\(number)".count) + "\(number)"
        }

        /// 1,000 simple controls in 40 rows of 25: a text, a button, a tick box and a switch by turns, each with a
        /// name of its own. The first text follows `value`.
        @MainActor static func page(following value: Value<Int>) -> Column {
            Column(gap: .space1) {
                for row in 0..<40 {
                    Row(gap: .space3) {
                        for column in 0..<25 {
                            let number = row * 25 + column
                            switch number % 4 {
                            case 0: number == 0 ? Text(value.map { name($0) }) : Text(name(number))
                            case 1: Button(name(number)) {}
                            case 2: TickBox(name(number), on: Value(number % 8 == 2))
                            default: Switch(name(number), on: Value(number % 8 == 3))
                            }
                        }
                    }
                }
            }
        }

        /// Makes a block of 1920 by 1080 pixels, a title bar, a heading and ten lines of text at 960 by 540 points and
        /// scale 2, and answers the milliseconds of the main thread's processor time it took. No two numbers share a text.
        @MainActor static func block(_ number: Int = 0) -> Double {
            let start = Measure.threadNanoseconds()
            let block = Block(theme: "dark", scale: 2) {
                Window("inspect", width: 960, height: 540) {
                    Heading("map key")
                    for line in 1...10 { Text("line \(line): the gate is north of the bridge \(number)") }
                }
            }
            let taken = Double(Measure.threadNanoseconds() - start) / 1e6
            withExtendedLifetime(block) {}
            return taken
        }

        /// 1,000 controls of one kind, in 40 rows of 25.
        @MainActor static func page(of kind: String) -> Column {
            Column(gap: .space1) {
                for row in 0..<40 {
                    Row(gap: .space3) { for column in 0..<25 { control(kind, row * 25 + column) } }
                }
            }
        }

        /// A hundred controls, ten to a row: a text, a button, a tick box and a switch by turns. Each button says
        /// in a hint what it will do.
        @MainActor static func hundred() -> Column {
            let kinds = ["text", "button", "tick box", "switch"]
            return Column(gap: .space1) {
                for row in 0..<10 {
                    Row(gap: .space3) {
                        for column in 0..<10 {
                            let number = row * 10 + column
                            let part = control(kinds[number % 4], number)
                            number % 4 == 1 ? part.hint("presses \(number)") : part
                        }
                    }
                }
            }
        }

        /// The size in points of the surface that shows `window`.
        static let windowSize = CGSize(width: 1700, height: 1100)

        /// A window of 400 controls in four panels, with a second workspace of 100, a message, a dialog and a
        /// status line that shows a hint: the window the lines of the window parts are measured in.
        @MainActor static func window(said: Value<String>, warns: Value<String>, asks: Value<Bool>) -> Window {
            Window("app") {
                Workspaces {
                    Workspace("edit") {
                        Split {
                            Split(.down) {
                                Panel("kinds") { hundred() }
                                Panel("themes") { hundred() }
                            }
                            Area("middle", share: 2) {
                                Panel("stage") {
                                    Message(.problem, warns.map { $0 })
                                    hundred()
                                    Dialog(
                                        "Remove every clip?", body: "This cannot be undone.", safe: "Keep",
                                        act: "Remove", shown: asks
                                    ) {}
                                }
                            }
                            Panel("parts") { hundred() }
                        }
                    }
                    Workspace("design") { Panel("canvas") { hundred() } }
                }
            } status: {
                Hint(said)
            }
        }

        /// One box that draws all of its room: what the pixels under a page cost with no control on them.
        @MainActor static func full(_ size: CGSize) -> Column {
            Column {
                Drawn(
                    size: { _ in size }, draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .bg) }
                )
            }
        }

        /// The kinds of control that are measured a thousand at a time.
        static let kinds = [
            "text", "heading", "key chip", "icon", "button", "toggle button", "link", "tick box", "switch", "choice",
            "select", "text field", "number field", "search field", "key field", "colour field", "slider",
            "progress bar", "meter", "picture", "tool strip", "inline message", "empty state", "panel", "tabs", "split",
            "scroll", "scroll that scrolls", "rule", "hint", "custom part", "text area",
        ]

        /// The commands the page of tool strips is made from: a surface that shows it has them in its book.
        @MainActor static var commands: [Command] {
            [("tool.play", "Play", Icon.Name.play), ("tool.record", "Record", .record), ("tool.zoom", "Zoom", .zoom)]
                .map { Command($0.0, name: $0.1, icon: $0.2) {} }
        }

        /// One control of a kind, by the kind's name.
        @MainActor static func control(_ kind: String, _ number: Int) -> any Part {
            let name = "\(number)"
            switch kind {
            case "text": return Text(name)
            case "heading": return Heading(name, level: 2)
            case "key chip": return KeyChip(.command("k"))
            case "icon": return Icon(.add, name: name)
            case "button": return Button(name) {}
            case "toggle button": return ToggleButton(name, on: Value(number % 2 == 0))
            case "link": return Link(name) {}
            case "tick box": return TickBox(name, on: Value(number % 2 == 0))
            case "switch": return Switch(name, on: Value(number % 2 == 0))
            case "choice": return Choice(name, options: ["a", "b", "c"], selected: Value(number % 3))
            case "select": return Select(name, options: ["a", "b", "c"], selected: Value(number % 3))
            case "text field": return TextField(name, text: Value(name))
            case "number field": return NumberField(name, number: Value(Double(number)))
            case "search field": return SearchField(name, text: Value(name))
            case "key field": return KeyField(name, key: Value<Key?>(.command("k")))
            case "colour field": return ColorField(name, color: Value(.token(.accent)))
            case "slider": return Slider(name, number: Value(0.5))
            case "tool strip":
                return ToolStrip(
                    ["tool.play", "tool.record", "tool.zoom"], selected: Value("tool.play"), showsNames: Value(false),
                    .across)
            case "inline message": return Message(.note, name)
            case "empty state": return EmptyState(name, name)
            case "panel": return Panel(name) { Text(name) }
            case "tabs":
                return Tabs {
                    Panel(name) { Text(name) }
                    Panel(name + " b") { Text(name) }
                }
            case "split":
                return Split {
                    Area("a") { Text(name) }
                    Area("b") { Text(name) }
                }
            case "scroll": return Scroll { Text(name) }
            // Its content is longer than its view, so it is drawn on strips of its own.
            case "scroll that scrolls":
                return Scroll {
                    Text(name)
                    Text(name)
                    Text(name)
                }
                .height(.fixed(.sizeTarget))
            // A rule in a row stands upright, as tall as the row: across a column of its own it is a line.
            case "rule": return Column { Rule() }.width(.fixed(.sizeRow))
            case "hint": return Hint(Reading(name)).width(.fixed(.sizeRow))
            case "custom part": return Bars(name: name)
            // Each keeps a text view of the system's for as long as it lives.
            case "text area": return TextArea(name, text: Value(name))
            case "progress bar": return Progress(done: Value<Double?>(0.4))
            // A picture takes the room it is given and asks for none: here each gets the box of an icon.
            case "picture": return Picture(swatch, name: name).width(.fixed(.sizeIcon)).height(.fixed(.sizeIcon))
            default: return Meter(name, level: Value(0.4))
            }
        }
    }

    /// A part of the app's own: three bars, each an item for a screen reader, and a mark that moves over them.
    private struct Bars: CustomPart {
        let name: String

        func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: theme[.sizeRow], height: theme[.sizeRow]) }

        func draw(_ painter: Painter, in size: CGSize) {
            for bar in 0..<3 { painter.fill(box(bar, in: size), .accent) }
        }

        private func box(_ bar: Int, in size: CGSize) -> CGRect {
            let wide = size.width / 3
            return CGRect(x: Double(bar) * wide, y: size.height / 2, width: wide - 1, height: size.height / 2)
        }

        func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
            ReaderItem(name: name, items: (0..<3).map { ReaderItem(.text, name: "\($0)", box: box($0, in: size)) })
        }

        var movers: [Mover] {
            [
                Mover(
                    Reading(1.0), box: { at, size, _ in CGRect(x: at, y: 0, width: 1, height: size.height) },
                    draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .ink) })
            ]
        }
    }

    /// A picture of 32 by 32 pixels that the app holds: a thousand `Picture`s show the one.
    private let swatch: CGImage = {
        let bitmap = CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        bitmap?.setFillColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1)
        bitmap?.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        guard let image = bitmap?.makeImage() else { preconditionFailure("the system made no bitmap of 32 by 32") }
        return image
    }()
#endif
