import Foundation

/// The shortcut sets of a running app, and the one in use (spec section 7): the sets the app ships, the
/// user's own, and what the set in use gives each command.
@MainActor final class Shortcuts {
    /// A key is one command's in each place: the window, where `panel` is nil, and each panel (spec section 7).
    struct Spot: Hashable {
        let key: Key
        var panel: String?
    }

    /// The keys each command has with the set in use, and what the set could not have.
    struct Resolved {
        var keys: [String: [Key]] = [:]
        /// The ids of the commands that share a key in one place, in the order of the commands: the first one
        /// runs.
        var clashes: [Spot: [String]] = [:]
        /// A key a set gave to a command, that macOS keeps for itself: it is left out.
        var refused: [(id: String, key: Key)] = []
        /// A key the set gave to one command, that is the own key of another the set does not name: that
        /// other one is without it, and it is said ("a clash is never silent").
        var taken: [(key: Key, by: String, from: String)] = []
        /// True where the list of the keys macOS keeps could not be read: only the fixed list was refused.
        var systemUnread = false
    }

    /// What changes while the app runs, in one value: a change of it in the shortcuts editor is a step of
    /// the window's undo, as any command's change of a value is.
    struct State: Equatable {
        /// The name of the set in use. Nil for the commands' own keys.
        var active: String?
        var own: [ShortcutSet]
    }

    /// No more sets of the user's own are taken from files: the settings file keeps this many.
    nonisolated static let mostOwn = 64

    let builtIn: [ShortcutSet]
    let state: Value<State>
    private var watching: Watch?
    var own: [ShortcutSet] { state.value.own }
    /// The name of the set in use. Nil for the commands' own keys.
    var active: String? { state.value.active }
    let system: SystemKeys
    /// The keys macOS keeps, as they were read for the set in use: a reload of the commands for another
    /// reason does not ask the system again.
    private var keptNow: Set<Key>?
    /// True where the system's list could not be read when it was last asked for.
    private var unread = false
    /// Told when the set in use or one of its keys changed: the book reads the keys again.
    var changed: (() -> Void)?
    /// Told what is to be kept between runs.
    var keep: ((_ active: String?, _ own: [ShortcutSet]) -> Void)?

    init(builtIn: [ShortcutSet] = [], own: [ShortcutSet] = [], active: String? = nil, system: SystemKeys = SystemKeys())
    {
        self.builtIn = builtIn
        self.system = system
        let known = own.contains { $0.name == active } || builtIn.contains { $0.name == active }
        state = Value(State(active: known ? active : nil, own: own))
        watching = state.watch { [weak self] in self?.tell() }
    }

    /// Every set by name, the commands' own keys first (nil), then the app's, then the user's.
    var names: [String?] { [nil] + builtIn.map(\.name) + own.map(\.name) }

    private func find(_ name: String?) -> ShortcutSet? {
        guard let name else { return nil }
        return own.first { $0.name == name } ?? builtIn.first { $0.name == name }
    }

    /// The set in use. Nil for the commands' own keys.
    var current: ShortcutSet? { find(active) }
    private var isOwn: Bool { own.contains { $0.name == active } }

    /// What the set in use gives these commands. A key the set gives a command is that command's: another
    /// command that has it as its own key, and is not named in the set, has none.
    func resolve(_ commands: [Command]) -> Resolved {
        var resolved = Resolved()
        let set = current
        var given: [Spot: String] = [:]
        if let set {
            let read = keptNow == nil ? system.switchedOn() : nil
            let kept = keptNow ?? SystemKeys.fixed.union(read ?? [])
            if keptNow == nil { unread = read == nil }
            keptNow = kept
            resolved.systemUnread = unread
            for command in commands {
                guard let wanted = set.keys[command.id] else { continue }
                var keys: [Key] = []
                for key in wanted where keys.count < Command.mostKeys && !keys.contains(key) {
                    if kept.contains(key) { resolved.refused.append((command.id, key)) } else { keys.append(key) }
                }
                resolved.keys[command.id] = keys
                for key in keys where given[Spot(key: key, panel: command.panel)] == nil {
                    given[Spot(key: key, panel: command.panel)] = command.id
                }
            }
        }
        var holders: [Spot: [String]] = [:]
        for command in commands {
            func spot(_ key: Key) -> Spot { Spot(key: key, panel: command.panel) }
            if resolved.keys[command.id] == nil {
                for key in command.keys {
                    if let by = given[spot(key)] { resolved.taken.append((key, by, command.id)) }
                }
            }
            let keys = resolved.keys[command.id] ?? command.keys.filter { given[spot($0)] == nil }
            resolved.keys[command.id] = keys
            for key in keys { holders[spot(key), default: []].append(command.id) }
        }
        resolved.clashes = holders.filter { $0.value.count > 1 }
        return resolved
    }

    /// Uses another set. A name that no set has leaves the set in use as it is.
    func choose(_ name: String?) {
        guard name != active, name == nil || find(name) != nil else { return }
        state.value.active = name
    }

    private func tell() {
        keptNow = nil
        keep?(active, own)
        changed?()
    }

    /// The user's own set to change, in a state that is not in use yet: the one in use, or a new copy of it
    /// (changing a key in a built-in set makes a copy).
    private func ownPlace(in new: inout State) -> Int {
        if let place = new.own.firstIndex(where: { $0.name == new.active }) { return place }
        // A copy of this set that holds no change, as after "reset all", is used again: sets do not pile up.
        let source = current?.keys ?? [:]
        if let place = new.own.firstIndex(where: { $0.from == new.active && $0.keys == source }) {
            new.active = new.own[place].name
            return place
        }
        var copy = ShortcutSet(freeName(Words.yourSet), keys: current?.keys ?? [:])
        copy.from = new.active
        new.own.append(copy)
        new.active = copy.name
        return new.own.count - 1
    }

    private func freeName(_ wanted: String) -> String {
        let taken = Set(names.compactMap { $0 })
        var (name, number) = (wanted, 2)
        while taken.contains(name) {
            // No longer than a name the settings file keeps: the number takes the place of the last letters.
            let end = " \(number)"
            name = String(wanted.unicodeScalars.prefix(TokenNames.longestName - end.count)) + end
            number += 1
        }
        return name
    }

    /// The other commands that a key of this one is taken from and goes back to: those of its place, the window
    /// or one panel. In another place a command may have the same key (spec section 7).
    private func rivals(of id: String, among commands: [Command]) -> [Command] {
        guard let command = commands.first(where: { $0.id == id }) else { return [] }
        return commands.filter { $0.id != id && $0.panel == command.panel }
    }

    /// Gives a command these keys in the user's own set, and takes each of them from every other command of
    /// its place that has it now. `commands` are the app's commands, with the keys they have now in `resolved`.
    func assign(_ keys: [Key], to id: String, among commands: [Command], _ resolved: Resolved) {
        var new = state.value
        let place = ownPlace(in: &new)
        for other in rivals(of: id, among: commands) {
            let has = resolved.keys[other.id] ?? []
            if has.contains(where: keys.contains) {
                new.own[place].keys[other.id] = has.filter { !keys.contains($0) }
            }
        }
        new.own[place].keys[id] = Array(keys.prefix(Command.mostKeys))
        state.value = new
    }

    /// What a set of the user's own names for a command once it is reset: the entry of the set it was copied from,
    /// less a key the user has given another command since, which stays that one's.
    private func entry(of id: String, in set: ShortcutSet, among commands: [Command], _ resolved: Resolved) -> [Key]? {
        let base = find(set.from)
        let named = base?.keys[id]
        guard let had = named ?? commands.first(where: { $0.id == id })?.keys, !had.isEmpty else { return named }
        let given = rivals(of: id, among: commands).flatMap { other in
            (resolved.keys[other.id] ?? []).filter { !(base?.keys[other.id] ?? other.keys).contains($0) }
        }
        let back = had.filter { !given.contains($0) }
        return back.count == had.count ? named : back
    }

    /// "Reset this key": the command has the keys again that it had before the user changed them, those of
    /// the set this one was copied from.
    ///
    /// A key it took from another command goes back to that one, where that one has room for it.
    func reset(_ id: String, among commands: [Command], _ resolved: Resolved) {
        guard isOwn else { return }
        var new = state.value
        let place = ownPlace(in: &new)
        let base = find(new.own[place].from)
        new.own[place].keys[id] = entry(of: id, in: new.own[place], among: commands, resolved)
        let freed = resolved.keys[id] ?? []
        for other in rivals(of: id, among: commands) {
            guard let has = new.own[place].keys[other.id] else { continue }
            let had = base?.keys[other.id] ?? other.keys
            let back = had.filter { !has.contains($0) && freed.contains($0) }
            guard !back.isEmpty else { continue }
            // What the user gave that command since stays: a key comes back only where there is room for it.
            let keys = Array((has + back).prefix(Command.mostKeys))
            // As the set it was copied from has it: the entry of the user's own goes.
            new.own[place].keys[other.id] = Set(keys) == Set(had) ? base?.keys[other.id] : keys
        }
        state.value = new
    }

    /// "Reset all": the user's set is as the set it was copied from again.
    func resetAll() {
        guard isOwn else { return }
        var new = state.value
        let place = ownPlace(in: &new)
        new.own[place].keys = find(new.own[place].from)?.keys ?? [:]
        state.value = new
    }

    /// True while "reset all" has something to put back: the set in use is the user's own, and no longer as
    /// the set it was copied from.
    var canReset: Bool {
        guard let set = own.first(where: { $0.name == active }) else { return false }
        return set.keys != find(set.from)?.keys ?? [:]
    }

    /// True while the set in use names a command: "reset all" of a set that was copied from the commands' own keys names none.
    var isChanged: Bool { current?.keys.isEmpty == false }

    /// The ids of the commands whose keys the user's own set in use has otherwise than the set it was copied from.
    func changes(among commands: [Command]) -> Set<String> {
        guard let set = own.first(where: { $0.name == active }) else { return [] }
        let base = find(set.from)
        return Set(
            commands.lazy.filter { (set.keys[$0.id] ?? $0.keys) != (base?.keys[$0.id] ?? $0.keys) }.map(\.id))
    }

    /// True while there is room for one more set of the user's own.
    var hasRoom: Bool { own.count < Self.mostOwn }

    /// "Duplicate": a copy of the set in use as one of the user's own, which is then the set in use. A copy of a set
    /// of the user's own goes back to what that one goes back to, so its changes stay changes.
    func duplicate() {
        guard hasRoom else { return }
        let source = own.first { $0.name == active }
        var copy = ShortcutSet(freeName(source?.name ?? Words.yourSet), keys: current?.keys ?? [:])
        copy.from = source == nil ? active : source?.from
        state.value = State(active: copy.name, own: own + [copy])
    }

    /// True while "reset this key" has something to put back for this command.
    func canReset(_ id: String, among commands: [Command], _ resolved: Resolved) -> Bool {
        guard let set = own.first(where: { $0.name == active }) else { return false }
        let named = find(set.from)?.keys[id]
        guard set.keys[id] != named else { return false }
        // Only a command that is without a key it had is worth asking every other one who has that key now.
        guard let now = set.keys[id], let had = named ?? commands.first(where: { $0.id == id })?.keys,
            now.allSatisfy(had.contains)
        else { return true }
        return now != entry(of: id, in: set, among: commands, resolved)
    }

    /// The set in use as a file's text. The commands' own keys are written as a set that names no command.
    func exported() throws -> Data {
        try SetFile(current ?? ShortcutSet(Words.defaultSet, keys: [:])).text()
    }

    /// Takes a set from a file's text as one of the user's own, under a name no other set has, and uses it.
    /// Answers a line for each key of the file that names none.
    @discardableResult func take(file data: Data) throws(SetProblem) -> [String] {
        guard hasRoom else { throw .tooMany }
        var (set, notes) = try SetFile.read(data).read()
        set.name = freeName(set.name)
        // A set from elsewhere goes back to nothing here: the set it was copied from may not be on this Mac.
        if find(set.from) == nil { set.from = nil }
        state.value = State(active: set.name, own: own + [set])
        return notes
    }
}
