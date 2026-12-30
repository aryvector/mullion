import AppKit

/// A row an app adds to command search, under the commands: a help page, a recent project (CONTROLS,
/// "Command search").
///
/// ```swift
/// struct Editor: App {
///     // … its window and the rest of the app
///     var searchRows: [SearchRow] {
///         pages.map { page in SearchRow(page.title, group: "Help") { show(page) } }
///     }
/// }
/// ```
///
/// Cost: a few words for each row. The rows are asked for when command search opens, not before.
@MainActor public struct SearchRow {
    let name: String
    let group: String
    let action: @MainActor () -> Void

    /// A row with the name it is found by, the group shown beside it, and what choosing it does.
    public init(_ name: String, group: String, action: @escaping @MainActor () -> Void) {
        self.name = name
        self.group = group
        self.action = action
    }
}

/// Command search, open over a window: a field, and under it every command whose name holds what was typed
/// (CONTROLS, "Command search"). While it is open the keyboard is its own.
@MainActor final class CommandSearchNode: Node {
    /// Data, not look: how many rows show at a time, and how wide the field is, in click areas.
    static let most = 10
    static let targetsWide = 20.0

    /// One thing that can be found, with its name in small letters to hold what is typed against.
    private struct Entry {
        var found: Found
        var folded: [Character]
        var enabled: Reading<Bool>?
        var isCommand: Bool
        /// True for a command of the system's that had nothing to do when the search opened.
        var isRefused = false
    }

    private let book: CommandBook
    private let query = Value("", undo: false)
    private let count = Value(0, undo: false)
    private let field: Node
    private(set) var rows: SearchRowsNode
    private var entries: [Entry] = []
    private var typing: Watch?
    private var following: Watch?
    /// The commands of the system's that had nothing to do when the search opened.
    private var refused: Set<String>?

    var found: [Found] { rows.found }
    var lit: Int { rows.lit }

    init(_ book: CommandBook) {
        self.book = book
        var search = SearchField(Words.searchCommands, text: query, results: count)
        search.atOnce = true
        field = search.node()
        rows = SearchRowsNode(room: 1) { _ in }
        super.init()
    }

    override var paints: Bool { true }
    // A press on its edge is a press on it, and not one beside every control: the field keeps the keyboard.
    override var takesPointer: Bool { true }
    override var keepsKeys: Bool { true }

    override func joined() {
        guard surface != nil, children.isEmpty else { return }
        list()
        rows = SearchRowsNode(room: min(max(entries.count, 1), Self.most)) { [weak self] in self?.run($0) }
        adopt([field, rows])
        typing = query.watch { [weak self] in self?.filter() }
        // "A command added later … appears in … command search … at once": also while the search shows.
        following = book.watch { [weak self] in
            self?.list()
            self?.filter()
        }
        filter()
    }

    /// Reads the book's commands and the app's rows as they are now.
    private func list() {
        guard let surface else { return }
        let look = surface.look
        // Asked once, before the search field takes the keyboard: a command runs where the keyboard was.
        let refused = refused ?? Set(book.all.filter { !book.allows($0, on: surface) }.map(\.id))
        self.refused = refused
        entries = book.listed.map { command in
            let name = command.named { look.written($0) }
            let group = Command.Group.title(of: command.group) { look.written($0) }
            var made = entry(
                name, group, look, key: book.keys(of: command.id).first, hint: look.written(command.hint),
                enabled: command.enabled, run: .command(command.id))
            made.isRefused = refused.contains(command.id)
            made.found.offHint = look.written(command.offHintIn?(surface) ?? command.offHint)
            return made
        }
        entries += book.searchRows().map { row in
            entry(look.written(row.name), look.written(row.group), look, run: .action(row.action))
        }
    }

    private func entry(
        _ name: String, _ group: String, _ look: Look, key: Key? = nil, hint: String = "",
        enabled: Reading<Bool>? = nil, run: Found.Run
    ) -> Entry {
        let shown = look.shown(name)
        var folded = Array(shown.lowercased())
        // shortcut: a name whose small letters are not as many as its letters is found by its start only and
        // not marked; made exact when a language needs it.
        if folded.count != shown.count { folded = Array(folded.prefix(shown.count)) }
        let found = Found(
            name: name, shown: shown, group: group, groupShown: look.shown(group), key: key, hint: hint, run: run)
        var isCommand = false
        if case .command = run { isCommand = true }
        return Entry(found: found, folded: folded, enabled: enabled, isCommand: isCommand)
    }

    /// The rows for what is typed now: the commands that can run, then those that cannot, then the app's
    /// rows; in each the better match first, and otherwise the order the app gave. A name that only holds the letters
    /// apart comes after all of those. A name with every word that was typed is found too, after those that hold them side by
    /// side. Where no name does that, those with the most of the words are found.
    private func filter() {
        let match = NameMatch(query.value)
        var places = entries.map { match.places(in: $0.folded) }
        func isWhole(_ place: Int) -> Bool { places[place].map { $0.rank < NameMatch.Rank.words } ?? false }
        let words = entries.map { match.words(in: $0.folded) }
        let least = places.indices.contains(where: isWhole) ? match.wordCount : words.map(\.count).max() ?? 0
        for (place, held) in words.enumerated() where least > 0 && held.count == least && !isWhole(place) {
            places[place] = (held.marks, NameMatch.Rank.words)
        }
        var ranked: [(section: Int, rank: Int, place: Int, found: Found)] = []
        for (place, entry) in entries.enumerated() {
            guard let held = places[place] else { continue }
            var found = entry.found
            found.marks = held.marks
            found.isOff = entry.isRefused || entry.enabled?.value == false
            let section = entry.isCommand ? (found.isOff ? 1 : 0) : 2
            ranked.append((held.rank == NameMatch.Rank.spread ? section + 3 : section, held.rank, place, found))
        }
        ranked.sort { ($0.section, $0.rank, $0.place) < ($1.section, $1.rank, $1.place) }
        rows.show(ranked.map(\.found), none: Words.noCommands(query.value))
        count.value = ranked.count
    }

    private func run(_ row: Int) {
        guard found.indices.contains(row), !found[row].isOff, let surface else { return }
        let chosen = found[row]
        // Closed first: the keyboard is back where it was, and the command may open something itself.
        surface.closeOverlay()
        switch chosen.run {
        case .command(let id): surface.commands?.run(id, on: surface)
        case .action(let action):
            if let history = surface.history { history.run(chosen.name, action) } else { action() }
        }
    }

    private func move(by steps: Int) {
        guard rows.move(by: steps), found.indices.contains(lit) else { return }
        // The keyboard stays in the field, so the row it moved to is said.
        surface?.say(found[lit].spoken)
    }

    override func key(_ key: Key) -> Bool {
        switch key {
        case .escape: surface?.closeOverlay()
        case .down: move(by: 1)
        case .up: move(by: -1)
        case .return, .keypadEnter: run(lit)
        default:
            // What writes or works on the text is the field's. No other command runs from its key while the
            // field is open, but the system's own, such as quit: those the menu bar runs. The bar may never be
            // offered a key without ⌘, so such a key is answered here, and what works on a text works on the one typed
            // here. The text's own menu opens by the system's key for it alone (CHANGELOG, "Known").
            if key.writes || key.edits { return false }
            if let book = surface?.commands, let command = book.command(for: key), case .system = command.work {
                if key.held.contains(.command) || command.id == Standard.menu { return false }
                if !Standard.edits.contains(command.id) {
                    book.run(command.id, on: surface)
                } else if let editor = surface?.editor {
                    book.edit(command, in: editor)
                }
            }
        }
        return true
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let theme = pass.theme
        // No wider than the room over the window (`Surface.placeOverlay`): the hint is broken into lines there.
        // The window's width on offer, which a resize asks about before the window has it.
        let room = pass.room - 2 * theme[.space2]
        let (pad, wide) = (theme[.space4], max(min(Self.targetsWide * theme[.sizeTarget], room), 0))
        pass.room = wide - 2 * pad
        let tall = children.reduce(0) { $0 + $1.measure(pass).wanted.height }
        let size = CGSize(width: wide, height: tall + 2 * pad + theme[.space2])
        return Request(least: size, wanted: size)
    }

    /// As measured last: the height of the field and the line under the rows, where no row shows. The
    /// window holds at least this while the search is open (`Surface.holdingSearch`).
    func leastTall(_ theme: Theme) -> Double {
        field.request.wanted.height + theme[.space2] + rows.leastUnder(theme) + 2 * theme[.space4]
    }

    override func arrange(_ pass: LayoutPass) {
        let pad = pass.theme[.space4]
        var top = pad
        for child in children {
            // Held to the room that is left: in a short window the rows give way.
            let tall = max(min(child.length(.down, in: frame.height), frame.height - pad - top), 0)
            let box = CGRect(x: pad, y: top, width: frame.width - 2 * pad, height: tall)
            child.place(in: box.laid(in: frame, mirrored: pass.mirrored), pass)
            top += tall + pass.theme[.space2]
        }
    }

    override func draw(_ painter: Painter) {
        let whole = CGRect(origin: .zero, size: frame.size)
        painter.fill(whole, .raised)
        painter.outline(whole, .muted)
    }
}

extension Surface {
    /// Opens command search over the window, with the keyboard in its field. It closes on escape, on a
    /// press beside it and when a row is chosen, and the keyboard is then back where it was.
    func openSearch() {
        // A small window that floats has no room for the names: there the search opens in a main window.
        if window is NSPanel {
            let main = NSApp.windows.lazy.filter { !($0 is NSPanel) && $0.isVisible }.compactMap {
                $0.contentView as? Surface
            }
            if let surface = main.first {
                // Its dialog is answered first, and gets no keyboard that types a search.
                guard surface.overlay?.isModal != true else { return }
                surface.window?.makeKey()
                return surface.openSearch()
            }
        }
        guard let book = commands, let owner = focused ?? root else { return }
        let search = CommandSearchNode(book)
        open(search, for: owner) { [weak self] size, room in
            let down = self?.look.theme[.space9] ?? 0
            return CGRect(x: room.midX - size.width / 2, y: room.minY + down, width: size.width, height: size.height)
        }
        if let field = search.children.first { focus(field) }
    }
}
