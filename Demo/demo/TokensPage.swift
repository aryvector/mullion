import Foundation
import Mullion

// shortcut: the heading, the sizes and the colours are drawn by the page itself; they are samples of the
// tokens, not parts of the kit.

/// The demo's first page: the theme that is worn, the way to switch it, and every colour and text size it holds.
///
/// The theme is chosen with a `Choice` and "more contrast" with a `Switch`, by pointer, by tab, arrows and
/// space, or by the page's keys: 1 to 4 wear a theme, 0 follows the system again, C flips "more contrast".
@MainActor final class TokensPage: ThemeWatcher {
    private static let sizes: [Token<Double>] = [.textSmall, .textBody, .textTitle, .textProse, .textLarge]

    private let look: Look
    /// What the choice offers, in its order: the first four themes, then "follow the system".
    private let choices: [ThemeChoice]
    private let names: [String]
    private let selected: Value<Int>
    private let contrast: Value<Bool>
    /// Held so that the page wears what the two controls say for as long as it lives.
    private var watching: [Watch] = []
    /// True while the controls are set from the look: then the look is not set from the controls.
    private var fills = false

    init(look: Look) {
        self.look = look
        let themes = Array(look.tokens.themeNames.prefix(DemoData.themeKeys))
        choices = themes.map { .pinned($0) } + [.followSystem(day: "light", night: "dark")]
        names = themes + ["follow the system"]
        selected = Value(choices.firstIndex(of: look.choice) ?? choices.count - 1)
        contrast = Value(look.showsMoreContrast)
        watching = [selected.watch { [weak self] in self?.wear() }, contrast.watch { [weak self] in self?.wear() }]
        look.watch(self)
    }

    /// Wears what the choice and the switch say now.
    private func wear() {
        guard !fills else { return }
        if choices.indices.contains(selected.value), look.choice != choices[selected.value] {
            look.choose(choices[selected.value])
        }
        if look.showsMoreContrast != contrast.value {
            look.switchMoreContrast(contrast.value)
        } else {
            // A contrast twin shows "more contrast" as on by itself; taken as the setting too, undo finds it again.
            look.setMoreContrast(contrast.value)
        }
    }

    /// Shows what is worn, also when the theme picker or "switch theme" wore it.
    private func fill() {
        fills = true
        defer { fills = false }
        selected.value = choices.firstIndex(of: look.choice) ?? choices.count - 1
        contrast.value = look.showsMoreContrast
    }

    func themeChanged(to theme: Theme) { fill() }

    func choiceChanged() { fill() }

    func memoryIsShort() {}

    /// The page's plain keys, by their character. They hold the page, so it lives as long as its window.
    var keys: [String: () -> Void] {
        var keys: [String: () -> Void] = [
            "0": { [self] in selected.value = choices.count - 1 }, "c": { [self] in contrast.value.toggle() },
        ]
        for index in 0..<choices.count - 1 { keys["\(index + 1)"] = { [self] in selected.value = index } }
        return keys
    }

    var part: any Part {
        Column {
            Drawn(size: { CGSize(width: 0, height: $0[.sizeHead]) }, draw: Self.drawHeading)
                .items { theme, size in
                    let half = CGSize(width: size.width / 2, height: size.height)
                    return [
                        Item(.heading(level: 1), name: "tokens", box: CGRect(origin: .zero, size: half)),
                        Item(
                            .text, name: "theme", value: theme.name,
                            box: CGRect(origin: CGPoint(x: half.width, y: 0), size: half)),
                    ]
                }
                .width(.fill)
            Row(align: .start) {
                Column {
                    Choice("theme", options: names, selected: selected, shape: .list)
                    Rule()
                    Switch("more contrast", on: contrast)
                    rows(Self.sizes.count, draw: Self.drawSamples)
                        .items { theme, size in
                            Self.sizes.enumerated().map { index, token in
                                Item(
                                    .text, name: token.name, value: Self.plain(theme[token]),
                                    box: Self.rowBox(index, of: Self.sizes.count, in: size))
                            }
                        }
                        .width(.fill)
                }
                .width(.fill)
                rows(TokenNames.colors.count, draw: Self.drawSwatches)
                    .items { theme, size in
                        TokenNames.colors.enumerated().map { index, name in
                            Item(
                                .text, name: name, value: theme.color(named: name).map(Self.hex) ?? "",
                                box: Self.rowBox(index, of: TokenNames.colors.count, in: size))
                        }
                    }
                    .width(.fill)
            }
            Text(DemoData.themeKeysHint, rank: .muted, size: .textSmall, verbatim: true)
        }
    }

    /// A part as tall as that many rows of the theme.
    private func rows(_ count: Int, draw: @escaping @MainActor (Painter, CGSize) -> Void) -> Drawn {
        Drawn(size: { CGSize(width: 0, height: $0[.sizeRow] * Double(count)) }, draw: draw)
    }

    private static func rowBox(_ index: Int, of count: Int, in size: CGSize) -> CGRect {
        let row = size.height / Double(count)
        return CGRect(x: 0, y: row * Double(index), width: size.width, height: row)
    }

    // MARK: Drawing

    private static func drawHeading(_ painter: Painter, _ size: CGSize) {
        let theme = painter.theme
        let top = (size.height - painter.lineHeight(.textTitle)) / 2
        let prefix = theme[.headingPrefix] + " "
        // The mark alone: the space after it would stand at the window's edge where the window reads from the right.
        painter.text(theme[.headingPrefix], at: CGPoint(x: 0, y: top), size: .textTitle, .accent, bold: true)
        let start = painter.width(of: prefix, size: .textTitle, bold: true)
        painter.text("tokens", at: CGPoint(x: start, y: top), size: .textTitle, bold: true)
        let worn = "theme: \(theme.name)"
        let width = painter.width(of: worn, size: .textTitle)
        painter.text(worn, at: CGPoint(x: size.width - width, y: top), size: .textTitle, .muted)
        painter.rule(across: CGRect(x: 0, y: size.height - theme[.lineThin], width: size.width, height: 0))
    }

    private static func drawSamples(_ painter: Painter, _ size: CGSize) {
        let row = size.height / Double(sizes.count)
        for (index, token) in sizes.enumerated() {
            let top = row * Double(index) + (row - painter.lineHeight(token)) / 2
            painter.text("\(token.name)  \(plain(painter.theme[token]))", at: CGPoint(x: 0, y: top), size: token)
        }
    }

    private static func drawSwatches(_ painter: Painter, _ size: CGSize) {
        let theme = painter.theme
        let row = size.height / Double(TokenNames.colors.count)
        for (index, name) in TokenNames.colors.enumerated() {
            guard let color = theme.color(named: name) else { continue }
            let rowTop = row * Double(index)
            let side = theme[.sizeIcon]
            let box = CGRect(x: 0, y: rowTop + (row - side) / 2, width: side * 2, height: side)
            painter.fill(box, color: color.over(theme[.bg]))
            painter.outline(box)
            let top = rowTop + (row - painter.lineHeight()) / 2
            let start = box.maxX + theme[.space4]
            painter.text(name, at: CGPoint(x: start, y: top))
            // In a narrow window the value is cut before it would run into the name.
            let room = size.width - start - painter.width(of: name) - theme[.space4]
            let value = painter.fitted(Self.hex(color), to: room)
            painter.text(value, at: CGPoint(x: size.width - painter.width(of: value), y: top), .muted)
        }
    }

    /// A number as the tokens file writes it: 11, not 11.0. A size the text step scaled is shown to a
    /// hundredth: 12.65, not 12.649999999999999.
    private static func plain(_ number: Double) -> String {
        let shown = (number * DemoData.hundred).rounded() / DemoData.hundred
        return shown == shown.rounded() ? String(Int(shown)) : String(shown)
    }

    /// A colour as a tokens file writes it: `#rrggbb`, or `rgba(r, g, b, a)` for one that is see-through, so
    /// that its alpha is shown as written and not rounded to a byte. Data shown as text, not a value of the look.
    private static func hex(_ color: Color) -> String {
        func byte(_ part: Double) -> Int { Int((min(max(part, 0), 1) * 255).rounded()) }
        let (red, green, blue) = (byte(color.red), byte(color.green), byte(color.blue))
        guard color.alpha < 1 else { return String(format: "#%02x%02x%02x", red, green, blue) }
        return "rgba(\(red), \(green), \(blue), \(plain((color.alpha * 1000).rounded() / 1000)))"
    }
}
