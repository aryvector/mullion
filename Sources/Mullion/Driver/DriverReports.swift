#if DEBUG
    import AppKit
    import ImageIO
    import UniformTypeIdentifiers

    // What the driver reports back: a picture, the accessibility tree, and the counts for tests.
    extension Driver {
        /// What the window's layers hold, in the driver's own bitmap: sRGB, at scale 2, whatever the screen is.
        func shot(_ path: String) {
            guard path.hasSuffix(".png") else {
                return answer("error a shot is a PNG file: give a path that ends in .png")
            }
            guard let surface else { return answer("error there is no window") }
            guard let image = surface.screenshot() else { return answer("error the picture could not be made") }
            let url = URL(fileURLWithPath: path) as CFURL
            guard let file = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else {
                return answer("error the picture could not be written to \(Self.shown(path, upTo: .max))")
            }
            CGImageDestinationAddImage(file, image, nil)
            answer(
                CGImageDestinationFinalize(file)
                    ? "ok \(image.width)x\(image.height)"
                    : "error the picture could not be written to \(Self.shown(path, upTo: .max))")
        }

        /// Where the screen shows something else than the window drawn anew, a line for each box, and what was left out.
        func stale() {
            guard let surface else { return answer("error there is no window") }
            guard let boxes = surface.stale() else { return answer("error the picture could not be made") }
            answer((Self.lines(stale: boxes, without: surface.leftOut) + ["ok"]).joined(separator: "\n"))
        }

        static func lines(stale: [(name: String, box: CGRect)], without: [(name: String, box: CGRect)]) -> [String] {
            // `written` reads boxes of the screen, whose y goes up.
            func written(_ box: CGRect) -> String {
                Self.written(CGRect(x: box.minX, y: -box.maxY, width: box.width, height: box.height), in: .zero)
            }
            return stale.map { "stale \(written($0.box)) \"\(escaped($0.name))\"" }
                + without.map { "without \(escaped($0.name)) \(written($0.box))" }
        }

        /// The accessibility tree as the system's own objects give it: one element a line, indented by depth,
        /// with its role, name, value, state and its box in the window's content.
        func tree() {
            guard let window, let content = window.contentView else { return answer("error there is no window") }
            let frame = window.convertToScreen(content.convert(content.bounds, to: nil))
            var lines: [String] = []
            func walk(_ element: Any, depth: Int) {
                guard let element = element as? any NSAccessibilityProtocol, depth < Self.deepestTree else { return }
                var role = element.accessibilityRole()?.rawValue ?? "-"
                // The system's own window buttons have no name; what they are is in the subrole.
                if let kind = element.accessibilitySubrole()?.rawValue, kind != "AXUnknown" { role += "/" + kind }
                let name = element.accessibilityLabel() ?? element.accessibilityTitle() ?? ""
                var line = String(repeating: "  ", count: depth) + "\(role) \"\(Self.escaped(name))\""
                // The value as it is said, where it is said in words: "60%" of a slider, "working" of a bar.
                let said = element.accessibilityValueDescription()
                if let value = said ?? element.accessibilityValue().map({ "\($0)" }) {
                    line += " value=\"\(Self.escaped(value))\""
                }
                // The words of the role, where they are the element's own: "stepper" for the text of a number
                // field that is typed in. A screen reader says them, in place of the role's own.
                if let described = element.accessibilityRoleDescription(), let kind = element.accessibilityRole(),
                    described != kind.description(with: element.accessibilitySubrole())
                {
                    line += " described=\"\(Self.escaped(described))\""
                }
                if element.isAccessibilityFocused() { line += " focused" }
                if element.isAccessibilitySelected() { line += " selected" }
                // Open or folded, for what says so: a panel, and a button that opens a menu.
                if (element as? ItemElement)?.folds == true {
                    line += element.isAccessibilityExpanded() ? " expanded" : " collapsed"
                }
                if (element as AnyObject) === (window.accessibilityDefaultButton() as AnyObject?) { line += " default" }
                if !element.isAccessibilityEnabled(), !Self.neverOff.contains(role) { line += " off" }
                let box = element.accessibilityFrame()
                if !box.isEmpty { line += " at " + Self.written(box, in: frame) }
                lines.append(line)
                for child in element.accessibilityChildren() ?? [] { walk(child, depth: depth + 1) }
            }
            walk(window, depth: 0)
            answer((lines + ["ok"]).joined(separator: "\n"))
        }

        static let deepestTree = 32

        /// A box of the screen as the tree writes it, counted from the top left of the window's content: each
        /// edge to the nearest point, so that boxes which meet are written side by side.
        nonisolated static func written(_ box: CGRect, in content: CGRect) -> String {
            let (left, right) = (Int((box.minX - content.minX).rounded()), Int((box.maxX - content.minX).rounded()))
            let (top, bottom) = (Int((content.maxY - box.maxY).rounded()), Int((content.maxY - box.minY).rounded()))
            return "\(left),\(top) \(right - left)x\(bottom - top)"
        }

        /// A word of a refused line as an answer shows it: its start (all of it for a path the line named,
        /// which whoever drives the app wrote and whose end tells it apart), with each control or format character
        /// and each space that is not the plain one written as its number, so that the answer says what was in the
        /// way. Not every character that draws nothing is of these kinds (a blank letter or sign is not).
        nonisolated static func shown(_ word: some StringProtocol, upTo longest: Int = longestShown) -> String {
            word.unicodeScalars.prefix(longest).map {
                isPlain($0) && ($0 == " " || $0.properties.generalCategory != .spaceSeparator)
                    ? String($0) : "\\u{\(String($0.value, radix: 16, uppercase: true))}"
            }.joined()
        }
        nonisolated static let longestShown = 32

        /// A name or value as one line of the tree holds it: a backslash before a quote and a backslash, `\n`
        /// and `\r` for line ends, and every other character that controls or ends a line as its number, so a
        /// name can never end its line or look like the answer's `ok`.
        nonisolated static func escaped(_ text: String) -> String {
            let breaks: [Unicode.GeneralCategory] = [.control, .lineSeparator, .paragraphSeparator]
            return text.unicodeScalars.map { scalar in
                switch scalar {
                case "\\": "\\\\"
                case "\"": "\\\""
                case "\n": "\\n"
                case "\r": "\\r"
                case _ where breaks.contains(scalar.properties.generalCategory):
                    "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
                default: String(scalar)
                }
            }.joined()
        }
        /// The system reports its own windows and groups as not enabled; "off" would say nothing true of them.
        static let neverOff: Set<String> = ["AXWindow/AXStandardWindow", "AXWindow", "AXGroup"]

        /// Where the real pointer is, in points of the window's content: the driver must never have moved it.
        private func realPointer(in window: NSWindow) -> String {
            guard let content = window.contentView else { return "-" }
            let place = content.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            return
                "\(Int(place.x.rounded())),\(Int((content.isFlipped ? place.y : content.bounds.height - place.y).rounded()))"
        }

        func stats() {
            guard let surface, let window else { return answer("error there is no window") }
            let counts = surface.counts
            let fields: [(String, String)] = [
                ("frames", "\(counts.frames)"), ("draws", "\(counts.draws)"), ("painted", "\(counts.painted)"),
                ("tiles", "\(surface.tileCount)"), ("layer-bits", "\(counts.layerBits)"),
                ("drawn", "\(surface.isDrawn)"), ("down", "\(counts.down)"), ("dragged", "\(counts.dragged)"),
                ("up", "\(counts.up)"), ("right", "\(counts.rightDown)"), ("scroll", "\(counts.scroll)"),
                ("keys", "\(counts.keys)"), ("window-drags", "\(counts.windowDrags)"),
                ("width", "\(Int(surface.bounds.width))"), ("height", "\(Int(surface.bounds.height))"),
                ("place", "\(Int(window.frame.minX)),\(Int(window.frame.minY))"),
                ("layouts", "\(counts.layouts)"), ("measured", "\(counts.measured)"),
                ("placed", "\(counts.placed)"), ("switch-ms", String(format: "%.3f", counts.switchMilliseconds)),
                ("first-frame-ms", String(format: "%.1f", counts.firstFrameMilliseconds)),
                ("footprint", "\(Measure.footprint())"),
                ("heap", "\(Measure.heapInUse())"),
                ("cpu-ms", String(format: "%.3f", Double(Measure.processNanoseconds()) / 1e6)),
                ("active", "\(NSApp.isActive)"),
                ("key-window", "\(window.isKeyWindow)"),
                ("below-desktop", "\(window.level.rawValue < Int(CGWindowLevelForKey(.desktopWindow)))"),
                ("shown", "\(window.isVisible)"), ("minimised", "\(window.isMiniaturized)"),
                ("pointer", realPointer(in: window)), ("dock", "\(NSApp.activationPolicy() == .regular)"),
                ("pid", "\(ProcessInfo.processInfo.processIdentifier)"),
                ("layers", surface.layersOver.isEmpty ? "none" : surface.layersOver.joined(separator: ",")),
                // The last pair: a theme's name may hold a space or a `=`, and nothing after it can be mistaken.
                ("theme", surface.look.theme.name),
            ]
            answer("ok " + fields.map { "\($0.0)=\($0.1)" }.joined(separator: " "))
        }
    }
#endif
