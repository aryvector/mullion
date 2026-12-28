import CoreGraphics

/// The look of the app, for the user to choose (CONTROLS, "Theme picker").
///
/// ```swift
/// Window("Look") {
///     ThemePicker()
/// }
/// ```
///
/// A list of "follow the system" and every theme the app has, each with a sample of its colours: a click
/// wears a theme at once. While the app follows the system, two selects name the day theme and the night
/// theme; else their place is empty, so that nothing under them moves. Under them are the four text sizes of the theme and a "more contrast" switch. The contrast twin of
/// a theme is no row of its own: the switch is the one control for it. A theme that is under
/// the contrast floors is marked in the list, and while it is worn a note names the pairs. Every choice is
/// kept with the app's settings.
///
/// Cost: a list of a row for each theme, and four controls. A choice costs what a change of theme costs.
public struct ThemePicker: BuiltIn {
    /// A picker of the theme, the text size and the contrast of the app it is shown in.
    public init() {}

    func node() -> Node { ThemePickerNode() }
}

/// A row of the theme picker: a theme, or "follow the system" where the name is nil.
struct ThemeLine: Equatable {
    let name: String?
    /// How many pairs of its colours are under their contrast floor.
    let fails: Int
}

@MainActor final class ThemePickerNode: Node, ThemeWatcher {
    let lines = ListValue<ThemeLine>([], undo: false)
    /// The pairs of the theme that is worn that are under their floor, in words. Empty when none is.
    let note = Value("", undo: false)
    private let place = Value<Int?>(nil, undo: false)
    private let day = Value(0, undo: false)
    private let night = Value(0, undo: false)
    private let step = Value(0, undo: false)
    private let contrast = Value(false, undo: false)
    private let follows = Value(false, undo: false)
    /// The themes the parts were made for.
    private var names: [String] = []
    /// True while the values are set from the look: then the look is not set from the values.
    private var fills = false
    private var watching: [Watch] = []
    private weak var list: Node?
    /// The colours of a sample, and how many rows show before the list scrolls.
    private static let sampled: [Token<Color>] = [.bg, .card, .ink, .accent]
    private static let mostRows = 8

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func ask(_ pass: LayoutPass) -> Request {
        // The list is as tall as its rows, in the theme that is worn now.
        list?.wish.height = .points(
            Double(min(lines.rows.count, Self.mostRows)) * max(pass.theme[.sizeRow], pass.theme[.sizeTarget]))
        return children.first?.measure(pass) ?? Request()
    }

    override func arrange(_ pass: LayoutPass) { children.first?.place(in: frame, pass) }

    override func joined() {
        guard let look = surface?.look else { return }
        if children.isEmpty { look.watch(self) }
        fill()
    }

    func themeChanged(to theme: Theme) { fill() }
    func choiceChanged() { fill() }

    private func build(_ look: Look) {
        names = look.tokens.themeNames.filter { look.tokens.twinned($0) == nil }
        if case .pinned = look.choice {
            (day.value, night.value) = (names.firstIndex(of: "light") ?? 0, names.firstIndex(of: "dark") ?? 0)
        }
        let content = Column {
            Shaped(
                part: List(
                    lines, selected: place, named: Words.theme, typeToJump: { $0.name ?? Words.followSystem },
                    row: { line in
                        Self.sample(of: line.name, look)
                        if let name = line.name {
                            Text(name, verbatim: true)
                        } else {
                            Text(written: Words.followSystem)
                        }
                        Spacer()
                        Text(line.fails > 0 ? Words.themeFails(line.fails) : "", rank: .muted, verbatim: true)
                    })
            ) { [weak self] in
                self?.list = $0
                $0.ownMenu = { [weak self] in self?.menu() ?? [] }
            }
            RoomKept(
                part: Row {
                    Select(Words.dayTheme, options: names, selected: day).hint(Words.dayThemeHint)
                    Select(Words.nightTheme, options: names, selected: night).hint(Words.nightThemeHint)
                }, shown: follows)
            Column(gap: .space2) {
                // The choice says this name itself; drawn over it, it is not said twice.
                Shaped(part: Text(Words.textSize, rank: .muted, size: .textSmall)) {
                    ($0 as? TextNode)?.isSpoken = false
                }
                Choice(Words.textSize, options: look.theme.textSteps.map(Words.factor), selected: step)
                    .hint(Words.textSizeHint)
            }
            Switch(Words.moreContrast, on: contrast).hint(Words.moreContrastHint)
            Text(note, rank: .muted, lines: .wrap, verbatim: true)
        }
        adopt([content.build()])
        watching = [
            place.watch { [weak self] in self?.chose() },
            day.watch { [weak self] in self?.chose() },
            night.watch { [weak self] in self?.chose() },
            step.watch { [weak self] in self?.set { $0.setTextStep($1.step.value) } },
            contrast.watch { [weak self] in self?.set { $0.switchMoreContrast($1.contrast.value) } },
        ]
    }

    /// What can be done with the theme that is selected. A press of the other button on a row wears its theme first, as
    /// any press does. "Follow the system" has no menu: the two selects under the list are for it.
    private func menu() -> [MenuEntry] {
        guard let at = place.value, names.indices.contains(at - 1) else { return [] }
        func line(_ name: String, _ choose: @escaping @MainActor (ThemePickerNode) -> Void) -> MenuEntry {
            MenuEntry(row: MenuRow(name: name)) { [weak self] in
                guard let self else { return }
                choose(self)
                place.value = 0
            }
        }
        return [
            line(Words.useByDay) { $0.day.value = at - 1 }, line(Words.useByNight) { $0.night.value = at - 1 },
        ]
    }

    /// Four of a theme's colours side by side. The row of "follow the system" keeps the room, so the names
    /// stand in one line.
    private static func sample(of name: String?, _ look: Look) -> Drawn {
        let colors = name.flatMap { look.tokens.theme($0) }.map { theme in sampled.map { theme[$0] } } ?? []
        let draw: @MainActor (Painter, CGSize) -> Void = { painter, size in
            guard !colors.isEmpty else { return }
            let wide = size.width / Double(colors.count)
            for (place, color) in colors.enumerated() {
                painter.fill(CGRect(x: Double(place) * wide, y: 0, width: wide, height: size.height), color: color)
            }
            painter.outline(CGRect(origin: .zero, size: size))
        }
        return Drawn(
            size: { CGSize(width: Double(sampled.count) * $0[.sizeIcon], height: $0[.sizeIcon]) }, draw: draw)
    }

    /// Shows what the look holds now.
    private func fill() {
        guard !fills, let look = surface?.look else { return }
        fills = true
        defer { fills = false }
        // A theme that came while the app runs: the list and the selects are made again with it.
        let themes = look.tokens.themeNames.filter { look.tokens.twinned($0) == nil }
        if children.isEmpty || names != themes { build(look) }
        func place(of name: String) -> Int? { names.firstIndex(of: look.tokens.twinned(name) ?? name) }
        let rows =
            [ThemeLine(name: nil, fails: 0)]
            + names.map { ThemeLine(name: $0, fails: look.tokens.contrastFailures(in: $0).count) }
        if rows != lines.rows { lines.set(rows) }
        switch look.choice {
        case .followSystem(let light, let dark):
            (day.value, night.value) = (place(of: light) ?? 0, place(of: dark) ?? 0)
            (self.place.value, follows.value) = (0, true)
        case .pinned(let name): (self.place.value, follows.value) = (place(of: name).map { $0 + 1 }, false)
        }
        step.value = look.textStep ?? look.theme.textSteps.firstIndex(of: 1) ?? 0
        contrast.value = look.showsMoreContrast
        let worn = look.theme.name
        let pairs = look.tokens.contrastFailures(in: worn).map { Words.pair($0.foreground, on: $0.background) }
        // shortcut: the pairs stand with a comma between them in every language; a list as the user's
        // language writes one when the library is translated.
        note.value = pairs.isEmpty ? "" : Words.themeUnderFloor(worn, pairs.joined(separator: ", "))
    }

    /// A row of the list or one of the two selects was chosen.
    private func chose() {
        guard !fills, let look = surface?.look else { return }
        if place.value == 0, names.indices.contains(day.value), names.indices.contains(night.value) {
            look.choose(.followSystem(day: names[day.value], night: names[night.value]))
        } else if let at = place.value, names.indices.contains(at - 1) {
            look.choose(.pinned(names[at - 1]))
        }
        // A list lets go of its row on a click with command held: the choice in use is selected again.
        fill()
    }

    private func set(_ work: (Look, ThemePickerNode) -> Void) {
        guard !fills, let look = surface?.look else { return }
        work(look, self)
    }
}

/// Selects that are there only while a value says so, and whose room is kept while they are not.
private struct RoomKept: BuiltIn {
    let part: any Part
    let shown: Value<Bool>

    func node() -> Node { RoomKeptNode(part.build(), shown) }
}

@MainActor private final class RoomKeptNode: Node {
    private let selects: Node
    private let shown: Value<Bool>
    private var watching: Watch?

    init(_ selects: Node, _ shown: Value<Bool>) {
        (self.selects, self.shown) = (selects, shown)
        super.init()
        settle()
        watching = shown.watch { [weak self] in self?.settle() }
    }

    private func settle() { adopt(shown.value ? [selects] : []) }

    override func ask(_ pass: LayoutPass) -> Request {
        guard children.isEmpty else { return selects.measure(pass) }
        // In no window they cannot be measured.
        let room = CGSize(width: 0, height: SelectNode.tall(pass.theme))
        return Request(least: room, wanted: room)
    }

    override func arrange(_ pass: LayoutPass) { children.first?.place(in: frame, pass) }
}
