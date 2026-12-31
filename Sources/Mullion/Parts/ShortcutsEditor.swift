import Foundation

/// Every command of the app with its keys, to look through and to change (CONTROLS, "Shortcuts editor").
///
/// ```swift
/// Window("Shortcuts") {
///     ShortcutsEditor()
/// }
/// ```
///
/// A search field finds a command by name or by a key such as "⌘K". A select names the shortcut set in use.
/// The command that is selected in the table has a key field for each of its two keys: a new key goes into
/// the user's own set, which is a copy of the set in use the first time; a key that another command has in
/// the same place, the window or one panel, is taken over only when the user says so, and a key macOS keeps is refused. "Reset this key" and "Reset all"
/// put back what the set had. "Duplicate" makes a copy of the set in use. "Export…" writes the set in use to a file
/// and "Import…" reads one. A line over the table says how many commands there are, how many have a key and how many
/// the user changed, and "Show changed" lists only those. The fields and the buttons stand over the table, so none
/// of them moves when a message shows.
///
/// Cost: one table, which holds only the rows in view, and ten controls. A change of a key reads the keys
/// of every command once.
public struct ShortcutsEditor: BuiltIn {
    /// An editor of the shortcuts of the app it is shown in.
    public init() {}

    /// True while a command may have other keys than its own: a set of the app's is in use, or one of the user's in which a
    /// key was changed. A settings page of the app says so with it.
    ///
    /// Cost: nothing until the set in use or one of its keys changes.
    public static var isChanged: Reading<Bool> { held }

    /// Gives every command its own keys again. The user's sets are kept, and can be chosen again. It is a step of undo, or a
    /// part of the one it is called in.
    public static func reset() { used?.choose(nil) }

    private static let held = Value(false, undo: false)
    private static weak var used: Shortcuts?
    private static var watching: Watch?

    /// The sets of the app that runs.
    static func follow(_ shortcuts: Shortcuts) {
        used = shortcuts
        watching = shortcuts.state.watch { [weak shortcuts] in held.value = shortcuts?.isChanged ?? false }
        held.value = shortcuts.isChanged
    }

    func node() -> Node { ShortcutsEditorNode() }
}

@MainActor final class ShortcutsEditorNode: Node {
    /// The rows of the table.
    let lines = ListValue<ShortcutLine>([], undo: false)
    /// What the last export or import has to say. Empty when nothing.
    let note = Value("", undo: false)
    var files = SetFiles()
    private let typed = Value("", undo: false)
    private let found = Value(0, undo: false)
    private let selected = Value<Int?>(nil, undo: false)
    private let set = Value(0, undo: false)
    private let first = Value<Key?>(nil, undo: false)
    private let second = Value<Key?>(nil, undo: false)
    private let hasRow = Value(false, undo: false)
    private let isOwn = Value(false, undo: false)
    private let canResetRow = Value(false, undo: false)
    private let hasRoom = Value(true, undo: false)
    /// How many commands there are, how many have a key, and how many the user changed.
    private let counts = Value("", undo: false)
    /// The commands whose keys the user changed, and whether only they are listed.
    private var changes: Set<String> = []
    private let hasChanges = Value(false, undo: false)
    private let onlyChanged = Value(false, undo: false)
    /// The id of the command that is selected.
    private var chosen: String?
    /// The command the key fields were made for, and the sets the select was made for.
    private var fieldsFor: String??
    private var names: [String?] = []
    /// True while the values are set from the book: then the book is not set from the values.
    private var fills = false
    private var watching: [Watch] = []
    /// The names and groups as the app's strings table writes them, kept while the editor is there: with
    /// 2,000 commands the rows of one given key asked the table 4,000 times, 2.1 ms of the 4 ms a key press
    /// has (measured, optimised build). No more words than the book has commands and groups; begun anew when
    /// their number changes.
    private var wrote: (count: Int, words: [String: String]) = (0, [:])
    private weak var setPlace: Node?
    private weak var keysPlace: Node?

    /// The groups there are, the longest name and the keys that are given, for the widths of their columns.
    // shortcut: the longest name is the one of the most letters, not the widest; measure them all, once for each change of
    // the book, when the theme's face for controls is no longer one with letters of one width.
    private var groups: Set<String> = []
    private var longest = ""
    private var firsts: Set<String> = []
    private var seconds: Set<String> = []
    private var hasClash = false

    /// The widths of the columns, in targets.
    private enum Wide {
        static let group = 5.0
        static let key = 4.0
        static let second = 5.0
        static let clash = 7.0
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .fill) }
    override func ask(_ pass: LayoutPass) -> Request { children.first?.measure(pass) ?? Request() }
    override func arrange(_ pass: LayoutPass) { children.first?.place(in: frame, pass) }

    override func joined() {
        guard children.isEmpty, let surface, let book = surface.commands else { return }
        var search = SearchField(Words.searchShortcuts, text: typed, results: found)
        search.atOnce = true
        search.then = { [weak self] in self?.fromSearch($0) ?? false }
        let content = Column {
            // The select has its name over it: the search stands in one line with the select's box.
            Row(align: .end) {
                search.hint(Words.searchShortcutsHint)
                Shaped(part: Row {}) { [weak self] in self?.setPlace = $0 }
                Button(Words.duplicateSet, when: hasRoom) { [weak self] in self?.duplicate() }
                    .hint(Words.duplicateSetHint)
            }
            Row(align: .start) {
                Shaped(part: Row(align: .start) {}) { [weak self] in self?.keysPlace = $0 }
                // The key fields have their names over them. The buttons stand in one line with the fields'
                // boxes: over them is an empty line as tall as a name.
                Column(gap: .space2) {
                    Shaped(part: Text("", rank: .muted, size: .textSmall, verbatim: true)) {
                        ($0 as? TextNode)?.isSpoken = false
                    }
                    Row {
                        Button(Words.resetKey, when: canResetRow) { [weak self] in self?.reset(all: false) }
                            .hint(Words.resetKeyHint)
                        Spacer()
                        Button(Words.resetAll, when: isOwn) { [weak self] in self?.reset(all: true) }
                            .hint(Words.resetAllHint)
                        Button(Words.exportSet) { [weak self] in self?.export() }.hint(Words.exportSetHint)
                        Button(Words.importSet) { [weak self] in self?.take() }.hint(Words.importSetHint)
                    }
                }
                .width(.fill)
            }
            Text(note, rank: .muted, lines: .wrap, verbatim: true)
            Row {
                Text(counts, rank: .muted, verbatim: true)
                Spacer()
                Switch(Words.showChanged, on: onlyChanged, when: hasChanges).hint(Words.showChangedHint)
            }
            Shaped(
                part: Table(
                    lines, columns: columns(surface.look.theme[.sizeTarget]), selected: selected,
                    named: Words.shortcuts, typeToJump: { $0.name },
                    // Return on a row goes to its key: no trip back through the buttons.
                    onOpen: { [weak self] _ in self?.toKeys() },
                    empty: {
                        // "Empty: an empty state": what is missing, what to do, and the button that does it.
                        EmptyState(saying: typed.map(Words.noCommands), Words.searchOther) {
                            Button(Words.clearSearch) { [typed] in typed.value = "" }
                        }
                    })
            ) { [weak self] in
                $0.ownMenu = { self?.menu() ?? [] }
                // The name of a command is cut last: the columns beside it give it what they do not need.
                ($0 as? TableNode)?.columns.words = [
                    0: { look in self?.groups.map(look.shown) },
                    1: { look in self.map { [look.shown($0.longest)] } },
                    2: { _ in self.map { Array($0.firsts) } },
                    3: { _ in self.map { Array($0.seconds) } },
                    4: { _ in self?.hasClash == true ? nil : [] },
                ]
            }
        }
        adopt([content.build()])
        // A panel of the system's, put on a window that shows none, could be neither seen nor answered, and as a
        // sheet it would hold the window and the app's quit: the test driver's windows ask for no file.
        if !surface.showsPanels {
            files.save = { [weak self] _, _, _, _ in self?.tell(Words.noFilePanel) }
            files.open = { [weak self] _, _ in self?.tell(Words.noFilePanel) }
        }
        watching = [
            book.watch { [weak self] in self?.fill() },
            typed.watch { [weak self] in self?.fill(searched: true) },
            onlyChanged.watch { [weak self] in self?.fill(searched: true) },
            selected.watch { [weak self] in self?.rowChosen() },
            set.watch { [weak self] in self?.setChosen() },
            first.watch { [weak self] in self?.keysChanged() },
            second.watch { [weak self] in self?.keysChanged() },
        ]
        fill()
    }

    private func columns(_ target: Double) -> [TableColumn<ShortcutLine>] {
        func key(_ line: ShortcutLine, _ place: Int) -> Key? { line.keys.dropFirst(place).first }
        return [
            TableColumn(
                Words.groupColumn, width: .fixed(Wide.group * target),
                sorts: { $0.group.localizedStandardCompare($1.group) == .orderedAscending },
                cell: { Text(written: $0.group, rank: .muted) }),
            TableColumn(
                Words.commandColumn, sorts: { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
                cell: { Text(written: $0.name) }),
            TableColumn(Words.keyColumn, width: .fixed(Wide.key * target)) { Text(key: key($0, 0)) },
            TableColumn(Words.secondKeyColumn, width: .fixed(Wide.second * target)) {
                Text(key: key($0, 1))
            },
            TableColumn(Words.clashColumn, width: .fixed(Wide.clash * target)) {
                Text(written: $0.clash, rank: .accent)
            },
        ]
    }

    /// Shows what the book holds now: the rows, the set in use, and the keys of the selected command. The
    /// selected command stays listed until the search changes, also when a new key of its own no longer matches
    /// it: its key field keeps the keyboard.
    private func fill(searched: Bool = false) {
        guard !fills, let surface, let book = surface.commands else { return }
        fills = true
        defer { fills = false }
        if wrote.count != book.all.count { wrote = (book.all.count, [:]) }
        // A search changes no key: what is counted is read again only when the book or a set changed.
        if !searched { count(book) }
        let only = onlyChanged.value ? changes : nil
        let rows = book.lines(finding: typed.value, keeping: searched ? nil : chosen, only: only, written: written)
        show(rows)
        // The selected command stays selected wherever its row is now. One that the search hides is let go.
        selected.value = chosen.flatMap { id in rows.firstIndex { $0.id == id } }
        if selected.value == nil { chosen = nil }
        found.value = rows.count
        note.value = ""
        hasRow.value = chosen != nil
        isOwn.value = book.shortcuts.canReset
        canResetRow.value = chosen.map { book.shortcuts.canReset($0, among: book.all, book.resolved) } ?? false
        if names != book.shortcuts.names {
            names = book.shortcuts.names
            let select = Select(Words.shortcutSet, options: names.map { $0 ?? Words.defaultSet }, selected: set)
            setPlace?.adopt([select.hint(Words.shortcutSetHint).build()])
        }
        set.value = names.firstIndex(of: book.shortcuts.active) ?? 0
        if fieldsFor != .some(chosen) {
            fieldsFor = .some(chosen)
            keysPlace?.adopt(fields(for: chosen.flatMap(book.find), book, surface.look).build())
        }
        let keys = chosen.map(book.keys(of:)) ?? []
        (first.value, second.value) = (keys.first, keys.dropFirst().first)
    }

    /// A key that is given changes the row of its command and that of the command which had it: the table makes these
    /// anew, and all of them only where more changed.
    private func show(_ rows: [ShortcutLine]) {
        guard rows.count == lines.rows.count else { return lines.set(rows) }
        let new = zip(rows, lines.rows).enumerated().filter { $0.element.0 != $0.element.1 }.map(\.offset)
        guard new.count <= Self.mostReplaced else { return lines.set(rows) }
        for place in new { lines.replace(at: place, with: rows[place]) }
    }

    private static let mostReplaced = 8

    /// What the app's own table says for a key, asked once for each.
    private func written(_ key: String) -> String {
        if let word = wrote.words[key] { return word }
        let word = surface?.look.written(key) ?? key
        wrote.words[key] = word
        return word
    }

    private func count(_ book: CommandBook) {
        let shortcuts = book.shortcuts
        changes = shortcuts.changes(among: book.all)
        let before = (groups, longest, firsts, seconds, hasClash)
        // In one pass over the commands themselves: `listed` is a copy of them (2,000, on every key given).
        var (areIn, keys, others): (Set<String>, Set<Key>, Set<Key>) = ([], [], [])
        var (most, listed, keyed) = (0, 0, 0)
        longest = ""
        for command in book.all where command.isListed {
            listed += 1
            areIn.insert(command.group)
            let name = command.named(by: written)
            // No name has more letters than bytes, and only the letters take long to count.
            if name.utf8.count > most, name.count > most { (longest, most) = (name, name.count) }
            let own = book.keys(of: command.id)
            guard let first = own.first else { continue }
            keyed += 1
            keys.insert(first)
            if own.count > 1 { others.insert(own[1]) }
        }
        groups = Set(areIn.map { Command.Group.title(of: $0, written: written) })
        (firsts, seconds) = (Set(keys.map(\.signs)), Set(others.map(\.signs)))
        hasClash = !book.resolved.clashes.isEmpty || !book.resolved.taken.isEmpty
        // The columns are as wide as these want, and the one of the clashes comes with the first.
        if before != (groups, longest, firsts, seconds, hasClash) { resized() }
        hasChanges.value = !changes.isEmpty
        // With nothing changed there is nothing to list alone: every command shows again.
        if changes.isEmpty { onlyChanged.value = false }
        counts.value = Words.commandCounts(
            listed, keyed: keyed,
            changed: shortcuts.own.contains { $0.name == shortcuts.active } ? changes.count : nil)
        hasRoom.value = shortcuts.hasRoom
    }

    /// A key field for each of the two keys. Their names say whose keys they are, so they are made again
    /// for another command; with none selected they are there, and off.
    private func fields(for command: Command?, _ book: CommandBook, _ look: Look) -> [any Part] {
        let name = command?.named(by: look.written)
        let clash: @MainActor (Key) -> String? = { [weak book, weak look] key in
            guard let look, let other = book?.command(for: key, in: [command?.panel]), other.id != command?.id
            else { return nil }
            return other.named(by: look.written)
        }
        // Each field has its name over it. The field says a fuller name itself, so this one is not spoken.
        func named(_ label: String, _ field: KeyField) -> any Part {
            Column(gap: .space2) {
                Shaped(part: Text(label, rank: .muted, size: .textSmall)) { ($0 as? TextNode)?.isSpoken = false }
                field.hint(Words.keyFieldHint)
            }
        }
        return [
            named(
                Words.keyColumn,
                KeyField(name.map(Words.keyFor) ?? Words.keyColumn, key: first, when: hasRow, clash: clash)),
            named(
                Words.secondKeyColumn,
                KeyField(
                    name.map(Words.secondKeyFor) ?? Words.secondKeyColumn, key: second, when: hasRow, clash: clash)),
        ]
    }

    /// What can be done with the command that is selected.
    private func menu() -> [MenuEntry] {
        guard chosen != nil else { return [] }
        return [
            MenuEntry(row: MenuRow(name: Words.changeShortcut)) { [weak self] in self?.toKeys() },
            MenuEntry(row: MenuRow(name: Words.resetKey, isOff: !canResetRow.value)) { [weak self] in
                self?.reset(all: false)
            },
        ]
    }

    private func toKeys() {
        if let field = first(KeyFieldNode.self, in: keysPlace) { surface?.focus(field) }
    }

    /// Return in the search goes to the key of the selected row, or of the first it found, and down goes to the
    /// table on that row: the keys command search has for its rows.
    private func fromSearch(_ key: Key) -> Bool {
        guard [.return, .keypadEnter, .down].contains(key), !lines.rows.isEmpty else { return false }
        if selected.value == nil { selected.value = 0 }
        if key == .down {
            if let rows = first(RowsNode.self, in: self) { surface?.focus(rows) }
        } else {
            toKeys()
        }
        return true
    }

    private func first<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { self.first(kind, in: $0) }.first
    }

    private func rowChosen() {
        guard !fills else { return }
        chosen = selected.value.flatMap { lines.rows.indices.contains($0) ? lines.rows[$0].id : nil }
        fill()
    }

    private func setChosen() {
        guard !fills, names.indices.contains(set.value) else { return }
        step(Words.shortcutSet) { surface?.commands?.shortcuts.choose(names[set.value]) }
    }

    /// A key field took a key: the command has the keys of the two fields, and no other command of its
    /// place has them.
    private func keysChanged() {
        guard !fills, let chosen, let book = surface?.commands else { return }
        var keys: [Key] = []
        for key in [first.value, second.value] {
            if let key, !keys.contains(key) { keys.append(key) }
        }
        step(Words.changeShortcut) { book.shortcuts.assign(keys, to: chosen, among: book.all, book.resolved) }
    }

    private func reset(all: Bool) {
        guard let book = surface?.commands else { return }
        let shortcuts = book.shortcuts
        let name = shortcuts.active ?? Words.defaultSet
        step(all ? Words.resetAll : Words.resetKey) {
            if all {
                shortcuts.resetAll()
            } else if let chosen {
                shortcuts.reset(chosen, among: book.all, book.resolved)
            }
        }
        // Many keys change at once: what happened is said, and how to have them back.
        if all { tell(Words.keysReset(name)) }
    }

    private func duplicate() {
        guard let shortcuts = surface?.commands?.shortcuts else { return }
        step(Words.duplicateSet) { shortcuts.duplicate() }
        // The select shows the copy already; a screen reader is told which set is in use.
        surface?.say(Words.setInUse(shortcuts.active ?? Words.defaultSet))
    }

    /// Shows a line under the buttons and says it. An empty one takes the last away.
    private func tell(_ text: String) {
        note.value = text
        if !text.isEmpty { surface?.say(text) }
    }

    private func export() {
        guard let surface, let shortcuts = surface.commands?.shortcuts else { return }
        do {
            let name = shortcuts.active ?? Words.defaultSet
            files.save(try shortcuts.exported(), name, surface) { [weak self] reason in
                self?.tell(reason.map(Words.setNotSaved) ?? "")
            }
        } catch {
            tell(Words.setNotSaved(error.localizedDescription))
        }
    }

    private func take() {
        guard let surface, let shortcuts = surface.commands?.shortcuts else { return }
        files.open(surface) { [weak self] read in
            guard let self else { return }
            switch read {
            case .failure(.missing(let reason)), .failure(.unreadable(let reason)): tell(Words.fileNotRead(reason))
            case .failure(.notPlain): tell(SetProblem.notASet.message)
            case .failure(.tooLarge): tell(SetProblem.tooLarge.message)
            case .success(let data):
                var taken: Result<[String], SetProblem> = .success([])
                step(Words.importSet) {
                    do throws(SetProblem) { taken = .success(try shortcuts.take(file: data)) } catch {
                        taken = .failure(error)
                    }
                }
                switch taken {
                case .success(let notes):
                    // The rows show the new set already; a screen reader is told which set it is.
                    if notes.isEmpty { surface.say(Words.setInUse(shortcuts.active ?? Words.defaultSet)) }
                    tell(notes.joined(separator: " "))
                case .failure(let problem): tell(problem.message)
                }
            }
        }
    }
}
