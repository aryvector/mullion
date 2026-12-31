import AppKit

/// Every command of a running app: the app's own and the library's, with the keys each has now (spec
/// section 7). One book serves all the windows of an app.
@MainActor final class CommandBook {
    private let source: @MainActor () -> [Command]
    /// The commands a part of a window brought: one for each workspace (spec section 8), and those of a list
    /// that changes while the app runs, with the name of the list.
    private var brought: [(list: String?, command: Command)] = []
    /// The rows the app adds to command search, asked for when it opens.
    let searchRows: @MainActor () -> [SearchRow]
    /// What the app gave, asked for once: its commands, and an entry for each list of them.
    private var entries: [Command] = []
    /// The commands of the rows of each of those lists now, by the place of its entry.
    private var made: [Int: [Command]] = [:]
    private(set) var all: [Command] = []
    /// The commands that are hidden now and that command search lists all the same, each with the way to it.
    private(set) var elsewhere: [(command: Command, way: Command.Way)] = []
    private var places: [String: Int] = [:]
    /// True while an id was given twice, of which the first stands.
    private var hasTwins = false
    /// The command of each key, in each place: nil for the window's, a panel's id for that panel's.
    private var byKey: [String?: [Key: String]] = [:]
    /// The keys that the set in use or the app gives to commands of workspaces while no workspace was shown yet, which
    /// brings those commands.
    private var keysToCome: Set<Key> = []
    /// The shortcut sets, and what the one in use gives each command.
    let shortcuts: Shortcuts
    private(set) var resolved = Shortcuts.Resolved()
    private var following: [Watch] = []
    private var watchers = Watchers<Change>()
    private var ranWatchers = Watchers<String>()

    /// - Parameters:
    ///   - source: The app's `commands`. When a list changes, only the commands of its rows are made again.
    init(
        rows: @escaping @MainActor () -> [SearchRow] = { [] },
        shortcuts: Shortcuts = Shortcuts(), _ source: @escaping @MainActor () -> [Command]
    ) {
        self.source = source
        self.shortcuts = shortcuts
        searchRows = rows
        shortcuts.changed = { [weak self] in
            self?.giveKeys()
            self?.watchers.tell(Change())
        }
        load()
    }

    /// What of the commands changed.
    struct Change {
        /// Those that say or do something else, that came or went, or that have other keys. Nil where any may.
        var ids: Set<String>?
        /// True where each stands where it stood, with the keys it had: only what it says and does is new.
        var isInPlace = false
    }

    private func load() {
        (following, made, entries) = ([], [:], source())
        for (place, entry) in entries.enumerated() {
            switch entry.work {
            case .each(let make, let watch):
                made[place] = make()
                following.append(watch { [weak self] in self?.remake(place, make()) })
            case .hiding(let hidden, _, _):
                following.append(
                    hidden.watch { [weak self] in
                        self?.gather()
                        self?.giveKeys()
                        self?.watchers.tell(Change())
                    })
            case .block, .system, .window, .removed, .changed: continue
            }
        }
        gather()
        giveKeys()
    }

    /// The rows of the list at this place changed: these are its commands now. A list may follow what is selected, so
    /// this is part of the frame of a press.
    private func remake(_ place: Int, _ new: [Command]) {
        let old = made[place] ?? []
        made[place] = new
        var ids = Set((old + new).map(\.id))
        if !hasTwins, old.count == new.count, zip(old, new).allSatisfy({ $0.stands(as: $1) }) {
            for command in new { if let at = places[command.id] { all[at] = command } }
            return watchers.tell(Change(ids: ids, isInPlace: true))
        }
        func hasKeys(_ command: Command) -> Bool {
            !command.keys.isEmpty || !keys(of: command.id).isEmpty || shortcuts.current?.keys[command.id] != nil
        }
        gather()
        // A command that takes a key, or gives one back, may change the keys of any other.
        if (old + new).contains(where: hasKeys) {
            let before = resolved.keys
            giveKeys()
            ids.formUnion(resolved.keys.lazy.filter { before[$0.key] != $0.value }.map(\.key))
            ids.formUnion(before.keys.lazy.filter { self.resolved.keys[$0] == nil })
        }
        watchers.tell(Change(ids: ids))
    }

    /// Puts the app's commands, those of its lists, the windows' and the library's into one list.
    private func gather() {
        var listed: [Command] = []
        var removed: Set<String> = []
        var changes: [String: (name: String?, keys: [Key]?)] = [:]
        for (place, command) in entries.enumerated() {
            switch command.work {
            case .each: listed += made[place] ?? []
            case .removed: removed.insert(command.id)
            case .changed(let name, let keys): changes[command.id] = (name, keys)
            case .hiding: continue
            case .block, .system, .window: listed.append(command)
            }
        }
        // The app's command of an id stands in the place of the library's: renamed, with other keys.
        let given = Set(listed.map(\.id))
        listed += (brought.map { $0.command } + Standard.commands).filter { !given.contains($0.id) }.map { command in
            changes.removeValue(forKey: command.id).map { command.changed(name: $0.name, keys: $0.keys) } ?? command
        }
        // What is left names no command of the library's, or one that comes with a window later.
        for id in changes.keys.sorted() where !Desk.brings(id) { Mistake.found(Words.commandNotLibrarys(id)) }
        let own = Set((brought.map { $0.command } + Standard.commands).map(\.id))
        for id in removed.subtracting(own).sorted() where !Desk.brings(id) {
            Mistake.found(Words.nothingRemoved(id))
        }
        (all, elsewhere, places, hasTwins) = ([], [], [:], false)
        for command in listed where !removed.contains(command.id) {
            if let hiding = hiding(command.id) {
                if let way = hiding.way, command.isListed { elsewhere.append((command, way)) }
                continue
            }
            // An id written twice is a mistake in the app's list: the first stands.
            guard places[command.id] == nil else {
                Mistake.found(Words.commandTwice(command.id))
                hasTwins = true
                continue
            }
            places[command.id] = all.count
            all.append(command)
        }
        (changedKeys, self.removed) = (changes.mapValues { $0.keys ?? [] }, removed)
    }

    /// True for a command the app takes away for now: `Command.hide(while:_:)`.
    private func isHidden(_ id: String) -> Bool { hiding(id) != nil }

    /// What hides a command now, and the way to it. Hidden twice, once without a way, it has none: it would not come back.
    private func hiding(_ id: String) -> (way: Command.Way?, Void)? {
        var found: (way: Command.Way?, Void)?
        for entry in entries {
            guard case .hiding(let hidden, let ids, let way) = entry.work, hidden.value, ids(id) else { continue }
            guard let way else { return (nil, ()) }
            if found == nil { found = (way, ()) }
        }
        return found
    }

    /// The keys the app gave commands that are not there yet, and the commands it took out, for the next `giveKeys`.
    private var (changedKeys, removed): ([String: [Key]], Set<String>) = ([:], [])

    /// Works out which command has which key. With other shortcuts this is all that changes: the app is not asked for its
    /// commands again.
    private func giveKeys() {
        byKey = [:]
        let promised = changedKeys.merging(shortcuts.current?.keys ?? [:]) { $1 }
        let toCome = promised.filter {
            Desk.brings($0.key) && places[$0.key] == nil && !removed.contains($0.key) && !isHidden($0.key)
        }
        keysToCome = Set(toCome.flatMap(\.value))
        resolved = shortcuts.resolve(all)
        // "The first that has the key" (spec section 7): a later command with the same key does not take it.
        for command in all {
            for key in resolved.keys[command.id] ?? [] where byKey[command.panel]?[key] == nil {
                byKey[command.panel, default: [:]][key] = command.id
            }
        }
    }

    /// A line names no more commands than this that share a key: it is read in the status line.
    private static let mostNamed = 8

    /// What the set in use could not do, a line each: a key that macOS keeps, and a key that two commands
    /// have ("a clash is never silent", spec section 7). `written` looks a name up in the app's strings table.
    func problems(written: (String) -> String) -> [String] {
        func name(_ id: String) -> String { find(id)?.named(by: written) ?? id }
        let refused = resolved.refused.map { Words.setKeyKept($0.key.signs, for: name($0.id)) }
        let clashes = resolved.clashes.sorted {
            ($0.key.key.written, $0.key.panel ?? "") < ($1.key.key.written, $1.key.panel ?? "")
        }
        let taken = resolved.taken.map { Words.keyTaken($0.key.signs, by: name($0.by), from: name($0.from)) }
        let clashing = clashes.map { spot, ids in
            let (key, runs) = (spot.key.signs, name(ids[0]))
            guard ids.count > 2 else { return Words.keyClash(key, runs: runs, not: name(ids[1])) }
            let named = ids.prefix(Self.mostNamed).map(name).joined(separator: ", ")
            let more = ids.count - Self.mostNamed
            return Words.keyClash(key, runs: runs, of: more > 0 ? Words.settingsMore(named, more) : named)
        }
        return refused + clashing + taken + (resolved.systemUnread ? [Words.systemKeysUnread] : [])
    }

    /// Adds commands that belong to a part of a window. One that is there already, by its id, stays.
    func add(_ commands: [Command]) {
        let new = commands.filter { command in !brought.contains { $0.command.id == command.id } }
        guard !new.isEmpty else { return }
        brought += new.map { (nil, $0) }
        reload()
    }

    /// Puts the commands of each of these lists in the place of those the list had: for a list that changes
    /// while the app runs, as the kept arrangements of a workspace. A list that is as it was costs no reload.
    func bring(_ lists: [(name: String, commands: [Command])]) {
        let changed = lists.filter { list in
            let now = brought.filter { $0.list == list.name }
            return now.map { $0.command.id } != list.commands.map(\.id)
        }
        guard !changed.isEmpty else { return }
        brought.removeAll { old in changed.contains { $0.name == old.list } }
        brought += changed.flatMap { list in list.commands.map { (list.name, $0) } }
        reload()
    }

    private func reload() {
        load()
        watchers.tell(Change())
    }

    /// Tells what of the commands or their keys changed. It ends when the watch is let go.
    func watchChanges(_ tell: @escaping @MainActor (Change) -> Void) -> Watch {
        let key = watchers.add(tell)
        return Watch { [weak self] in self?.watchers.remove(key) }
    }

    /// Tells when any of the commands or their keys changed.
    func watch(_ tell: @escaping @MainActor () -> Void) -> Watch { watchChanges { _ in tell() } }

    /// Tells when one of these may have changed, for a control that is made from them.
    func watch(_ ids: [String], _ tell: @escaping @MainActor () -> Void) -> Watch {
        watchChanges { change in if change.ids.map({ !$0.isDisjoint(with: ids) }) ?? true { tell() } }
    }

    /// Tells the id of each command of the app that ran, from wherever it was run: a tool strip follows the
    /// tool taken in a menu. It ends when the watch is let go.
    func watchRuns(_ tell: @escaping @MainActor (String) -> Void) -> Watch {
        let key = ranWatchers.add(tell)
        return Watch { [weak self] in self?.ranWatchers.remove(key) }
    }

    func find(_ id: String) -> Command? { places[id].map { all[$0] } }

    /// The keys a command has with the shortcut set in use.
    func keys(of id: String) -> [Key] { resolved.keys[id] ?? [] }

    /// The command that has the key in the first of these places that has one: a panel's id, or nil for the
    /// window.
    func command(for key: Key, in places: [String?] = [nil]) -> Command? {
        places.lazy.compactMap { self.byKey[$0]?[key] }.first.flatMap(find)
    }

    /// The groups of the menu bar between the app menu and the window menu: "file", "edit" and "view" where
    /// they have a command, then the app's own in the order it first names them.
    var groups: [String] {
        var named: [String] = []
        for command in listed where !Command.Group.fixed.contains(command.group) && !named.contains(command.group) {
            named.append(command.group)
        }
        return Command.Group.first.filter(named.contains) + named.filter { !Command.Group.first.contains($0) }
    }

    func commands(in group: String) -> [Command] { listed.filter { $0.group == group } }

    /// What the menu bar, command search and the shortcuts editor show.
    var listed: [Command] { all.filter(\.isListed) }

    /// False for a command that would do nothing in this window now, and has no value of the app's that
    /// says so. One of the system's chain, as the menu bar shows it: undo with nothing to take back, copy
    /// with nothing selected; the part that would take the command says so. One of the library's own: "next
    /// panel" in a window without panels.
    func allows(_ command: Command, on surface: Surface) -> Bool {
        if let panel = command.panel, !surface.hasFocus(in: panel) { return false }
        if let can = command.can { return can(surface) }
        guard case .system(let selector) = command.work else { return true }
        var next: NSResponder? = first(on: surface)
        while let responder = next {
            if responder.responds(to: selector) {
                let asked = Asked(action: selector)
                return (responder as? any NSUserInterfaceValidations)?.validateUserInterfaceItem(asked) ?? true
            }
            next = responder.nextResponder
        }
        return NSApplication.shared.responds(to: selector)
    }

    /// The first part of the system's chain, from `first`, that does a command now. A part that has the action
    /// but says it cannot, as a text field's own undo with nothing in it, hands it on, so that the part that
    /// listed it does it.
    private func doer(of selector: Selector, from first: NSResponder) -> NSResponder? {
        var next: NSResponder? = first
        while let responder = next {
            let asked = Asked(action: selector)
            let does = (responder as? any NSUserInterfaceValidations)?.validateUserInterfaceItem(asked)
            if responder.responds(to: selector), does ?? true { return responder }
            next = responder.nextResponder
        }
        return nil
    }

    /// The part of the system's chain a command is offered to first: what has the keyboard in the window the
    /// command was asked in, which need not be the front one. The field of command search has the keyboard
    /// only to be typed in: while it is open the window itself is asked, as it is once the field has closed.
    // shortcut: where a text field had the keyboard before the search, the window answers for "can undo", and
    // the run passes the field's emptied undo by. Ask the part behind the search when an app shows the difference.
    private func first(on surface: Surface) -> NSResponder {
        surface.overlay is CommandSearchNode ? surface : surface.window?.firstResponder ?? surface
    }

    /// What a part of the system's chain is asked about: one action, as a line of a menu would be.
    private final class Asked: NSObject, NSValidatedUserInterfaceItem {
        let action: Selector?
        let tag = 0
        init(action: Selector) { self.action = action }
    }

    /// What a command that lasts while it is held does as it is let go: a step of its own, whatever changed meanwhile.
    static func letGo(_ command: Command, on surface: Surface?) {
        guard let held = command.held else { return }
        let end = { @MainActor in held(false) }
        if let history = surface?.history { history.run(command.name, end) } else { end() }
    }

    /// Runs a command, if it can run now. What its block changes in values is one step of the window's undo.
    /// - Parameter key: The key that was pressed for it. Nil for a line of a menu, a button and command search.
    /// - Parameter held: True where a button of it goes down that is held: `letGo(_:on:)` follows.
    @discardableResult func run(
        _ id: String, on surface: Surface?, by key: Key? = nil, held isHeld: Bool = false
    ) -> Bool {
        guard let command = find(id), command.enabled?.value != false else { return false }
        // A panel's command is the panel's while the focus is inside it (spec section 7).
        if let panel = command.panel, surface?.hasFocus(in: panel) != true { return false }
        // A dialog is answered first: the window behind it takes no input, from the menu bar neither.
        if surface?.overlay?.isModal == true { return false }
        // A command is run by a press or a key of the user: what it opens, it may open.
        surface?.answering += 1
        defer { surface?.answering -= 1 }
        switch command.work {
        case .block(var action):
            if let held = command.held, let key, let surface {
                // The key repeats while it is down.
                if surface.heldKey?.id == id { return true }
                surface.heldKey?.end()
                surface.heldKey = HeldKey(key, of: id, in: surface.window) { [weak surface] in
                    surface?.heldKey = nil
                    Self.letGo(command, on: surface)
                }
                action = { held(true) }
            } else if isHeld, let held = command.held {
                action = { held(true) }
            }
            if command.takesTyped { surface?.focused?.takeTyped() }
            // Inside the step: what a watcher changes because the command ran, a strip's tool, is undone with it.
            let work = { @MainActor in
                action()
                self.ranWatchers.tell(id)
            }
            if let history = surface?.history { history.run(command.name, work) } else { work() }
        case .system(let selector):
            // Down the chain of the window the command was asked in, to the part that does it now; then the
            // app's own, for what no window answers.
            let doer = surface.map(first).flatMap { doer(of: selector, from: $0) }
            // A driven window has no clipboard, and a text view of the system's would take the person's.
            if Standard.clips.contains(id), doer is NSText, surface?.pasteboard == nil { return false }
            return doer?.tryToPerform(selector, with: nil) == true
                || NSApplication.shared.sendAction(selector, to: nil, from: nil)
        case .window(let work):
            guard let surface else { return false }
            return work(surface)
        case .removed, .changed, .each, .hiding: return false
        }
        return true
    }

    /// Runs a command of the edit menu on this text alone, if it can run there now: nothing around the text is asked, so
    /// an undo with nothing to take back in it reaches no step of the window's.
    func edit(_ command: Command, in editor: FieldEditor) {
        guard case .system(let selector) = command.work, command.enabled?.value != false,
            editor.validateUserInterfaceItem(Asked(action: selector)),
            !Standard.clips.contains(command.id) || editor.surface?.pasteboard != nil
        else { return }
        editor.tryToPerform(selector, with: nil)
    }

    /// A key press that no part of the window took: the command that has the key runs. False for a command
    /// of the system's chain on a key with ⌘, which the menu bar runs. A key without it the bar may never be
    /// offered. With `ofPanels` only the commands of the panels around the focus are asked.
    func press(_ key: Key, on surface: Surface, ofPanels: Bool = false) -> Bool {
        guard let command = command(for: key, on: surface), !ofPanels || command.panel != nil else { return false }
        if case .system = command.work, key.held.contains(.command) { return false }
        return run(command.id, on: surface, by: key)
    }

    /// The name of the command that has this key and why it cannot run now, for a press that nothing took. Nil where it can
    /// run, and where the app gave no reason.
    func refusal(of key: Key, on surface: Surface) -> Told? {
        command(for: key, on: surface).flatMap { refusal(of: $0, on: surface) }
    }

    func refusal(of command: Command, on surface: Surface) -> Told? {
        guard command.enabled?.value == false || !allows(command, on: surface) else { return nil }
        let look = surface.look
        let line = look.written(command.offHintIn?(surface) ?? command.offHint)
        return line.isEmpty ? nil : Told(name: look.written(command.name), key: nil, line: line)
    }

    /// The command a key press in this window is for: the panel that holds the focus is asked before the window.
    private func command(for key: Key, on surface: Surface) -> Command? {
        command(for: key, in: surface.panelsAroundFocus.map { $0.panel.id } + [nil])
    }

    /// True for a key that is a command's in this window, whether or not that can run now: it writes nothing.
    func has(_ key: Key, on surface: Surface) -> Bool {
        keysToCome.contains(key) || command(for: key, on: surface) != nil
    }

    /// True for a key that opens a workspace in this window, whichever key the user gave it.
    func isWorkspaces(_ key: Key, on surface: Surface) -> Bool {
        command(for: key, on: surface)?.id.hasPrefix(Desk.workspace) == true
    }
}
