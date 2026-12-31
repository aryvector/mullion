import Foundation

/// An action with a name, written once and used everywhere: a button, the menu bar, command search and the
/// shortcuts editor take its name, its keys and whether it can run from it (spec section 7).
///
/// ```swift
/// Command("task.remove", name: "remove", key: .delete, hint: "takes the selected task off the list",
///         when: selected.map { $0 != nil }) {
///     if let row = selected.value { tasks.remove(at: row) }
/// }
/// ```
///
/// What the block changes in values is one step of undo, named after the command.
///
/// Cost: the command itself is a few words of memory. A press of a key finds its command in a table by key.
@MainActor public struct Command {
    enum Work {
        /// The app's block.
        case block(@MainActor () -> Void)
        /// What the system does for the part that has the keyboard, such as "copy": it is sent down the
        /// system's own chain, and the menu bar asks that chain whether it can run.
        case system(Selector)
        /// Something a window of Mullion does itself, such as opening command search. False when the window
        /// had nothing to do it on: the key press was then no one's.
        case window(@MainActor (Surface) -> Bool)
        /// No command: the entry takes the library's command of this id away.
        case removed
        /// No command: the entry gives the library's command of this id another name, other keys or both.
        case changed(name: String?, keys: [Key]?)
        /// Stands for the commands of a list's rows, made again when the list changes.
        case each(make: @MainActor () -> [Command], watch: @MainActor (@escaping @MainActor () -> Void) -> Watch)
        /// No command: while the reading is true, the commands whose ids it names are gone. With a `Way` command search
        /// still lists them.
        case hiding(Reading<Bool>, @MainActor (String) -> Bool, Way?)
    }

    /// Where hidden commands are, as command search says it, and what gives them back.
    struct Way {
        var name: String
        var go: @MainActor () -> Void
    }

    let id: String
    private(set) var name: String
    private(set) var keys: [Key]
    /// True for a command the library made: in a menu it stands before the app's, and its name is a word of
    /// the library's unless the app gave it another.
    let isLibrarys: Bool
    private var isRenamed = false
    /// False for one that no list of the commands shows.
    private(set) var isListed = true
    let hint: String
    /// What it would do now, asked as one of its controls is pointed at: `hint(_:)`.
    private(set) var hintNow: (@MainActor () -> String)?
    /// What its line in a menu reads now, asked as the menu opens: `menuName(_:)`.
    private(set) var menuNameNow: (@MainActor () -> String)?
    /// True for one that works with what is typed in a field: `takingTyped()`.
    private(set) var takesTyped = false
    /// What its key does while it is down, in place of the action: `whileHeld(_:)`.
    private(set) var held: (@MainActor (Bool) -> Void)?
    let offHint: String
    let enabled: Reading<Bool>?
    let on: Reading<Bool>?
    let group: String
    let icon: Icon.Name?
    /// The id of the panel it belongs to. Nil for a command of the window's.
    let panel: String?
    let work: Work
    /// For a command of the library's that has no value to go by: whether this window has something for it
    /// now. A menu asks when it opens, command search when it is asked for.
    let can: (@MainActor (Surface) -> Bool)?
    /// For a command of the library's that is off for a reason of one kind of window: the reason in this
    /// window, in place of `offHint`. Empty where the command is off for another reason.
    let offHintIn: (@MainActor (Surface) -> String)?

    /// - Parameters:
    ///   - id: A fixed name such as `task.remove`. Settings and shortcut files refer to it.
    ///   - name: What the user reads.
    ///   - key: Its shortcut.
    ///   - keys: A second shortcut, or both where `key` is left out. A command has two at most.
    ///   - hint: One line on what it does.
    ///   - offHint: One line on why it cannot run, which command search shows in place of the hint while
    ///     the command is off.
    ///   - enabled: False while it cannot run: every control made from it is then off.
    ///   - on: For a command that toggles, whether it is on: its controls show a tick.
    ///   - group: Its menu in the menu bar and its group in command search: "file", "edit", "view" or the
    ///     app's own. Left out, it is the part of the id before its first dot.
    ///   - icon: Its picture in a tool strip.
    ///   - panel: The id of the panel it belongs to. It then runs only while the focus is inside that panel, and
    ///     its keys are asked before the window's: two panels may each have a command on one key, beside the
    ///     window's (spec section 7). Its line in the menu bar shows no key, so that the key reaches the panel.
    ///   - listed: False keeps it out of the menu bar, command search and the shortcuts editor, for a command that has
    ///     its one place elsewhere, such as the help of each of many panels (`Panel(help:)`).
    ///   - action: What it does.
    public init(
        _ id: String, name: String, key: Key? = nil, keys: [Key] = [], hint: String = "", offHint: String = "",
        when enabled: Reading<Bool>? = nil, on: Reading<Bool>? = nil, group: String = "", icon: Icon.Name? = nil,
        panel: String? = nil, listed: Bool = true, action: @escaping @MainActor () -> Void
    ) {
        self.init(
            id, name: name, keys: (key.map { [$0] } ?? []) + keys, hint: hint, offHint: offHint, when: enabled,
            on: on, group: group, icon: icon, panel: panel, work: .block(action), isLibrarys: false)
        isListed = listed
    }

    init(
        _ id: String, name: String = "", keys: [Key] = [], hint: String = "", offHint: String = "",
        when enabled: Reading<Bool>? = nil, on: Reading<Bool>? = nil, group: String = "", icon: Icon.Name? = nil,
        panel: String? = nil, work: Work,
        can: (@MainActor (Surface) -> Bool)? = nil, offHintIn: (@MainActor (Surface) -> String)? = nil,
        isLibrarys: Bool = true
    ) {
        self.id = id
        self.name = name
        self.keys = Self.two(keys)
        self.isLibrarys = isLibrarys
        self.hint = hint
        self.offHint = offHint
        self.enabled = enabled
        self.on = on
        self.group = group.isEmpty ? Self.group(of: id) : group
        self.icon = icon
        self.panel = panel
        self.work = work
        self.can = can
        self.offHintIn = offHintIn
    }

    /// Says what the command would do now, with its numbers, in place of its fixed hint:
    ///
    /// ```swift
    /// Command("clip.insert", name: "insert", hint: "puts the clip in at the playhead") { insert() }
    ///     .hint { "puts \(length) in at the playhead and moves \(later) clips" }
    /// ```
    ///
    /// `now` is asked as the pointer or the keyboard comes to a control of the command, for the status line and the
    /// tooltip, and at no other time. Where it gives an empty text, and in command search, the fixed hint stands.
    public func hint(_ now: @escaping @MainActor () -> String) -> Command {
        var new = self
        new.hintNow = now
        return new
    }

    /// The command with what is typed in a field taken before it runs, as return would take it. For one that works with the
    /// values of fields, such as an export or a save. Every other command leaves the typing alone, also half a number, and
    /// it goes on after it. A click on a button takes what is typed whatever the button does, as it leaves the field.
    ///
    /// ```swift
    /// Command("file.export", name: "Export", key: .command("e")) { if !refused.value { export() } }.takingTyped()
    /// ```
    ///
    /// `refused` is that of the number fields: see `NumberField`.
    public func takingTyped() -> Command {
        var new = self
        new.takesTyped = true
        return new
    }

    /// The command with something that lasts while its key is down, such as a picture without its effects:
    ///
    /// ```swift
    /// Command("view.before", name: "Before", key: Key("b", .option)) { isBefore.value.toggle() }
    ///     .whileHeld { isDown in isBefore.value = isDown }
    /// ```
    ///
    /// Its key then runs `changed` in place of the action: with true as it goes down, once however long it is held, and with
    /// false as it comes up. A key held with it that comes up ends it too, and so does the window as it loses the keyboard, so
    /// true is always followed by false. A menu, a button and command search have no key that comes up: they run the action.
    ///
    /// Give the value that it changes `undo: false`, or each press is two steps of undo.
    public func whileHeld(_ changed: @escaping @MainActor (_ isDown: Bool) -> Void) -> Command {
        var new = self
        new.held = changed
        return new
    }

    /// Says in the menu bar, and in a `Menu` of commands, what the command would do now, in place of its name:
    ///
    /// ```swift
    /// Command("edit.undo", name: "Undo", key: .command("z")) { history.undo() }
    ///     .menuName { history.next.map { "Undo \($0.name)" } ?? "" }
    /// ```
    ///
    /// `now` is asked as the menu opens and as the key is pressed, and at no other time. The text is not looked up in the
    /// app's strings table. Where it is empty, and everywhere else, the command's name stands.
    ///
    /// For a text that changes by itself this is the way: a change of the commands makes the whole menu bar again.
    public func menuName(_ now: @escaping @MainActor () -> String) -> Command {
        var new = self
        new.menuNameNow = now
        return new
    }

    /// The name as the user reads it. The library's own names are words already; an app's are looked up in
    /// its strings table.
    func named(by written: (String) -> String) -> String { isLibrarys && !isRenamed ? name : written(name) }

    /// What its line reads in a menu that opens now.
    func menuLine(by written: (String) -> String) -> String {
        let now = menuNameNow?() ?? ""
        return now.isEmpty ? named(by: written) : now
    }

    /// True where `new` only says or does something else: it has the place and the keys of this one.
    func stands(as new: Command) -> Bool {
        guard case .block = work, case .block = new.work else { return false }
        return id == new.id && keys == new.keys && group == new.group && panel == new.panel
            && isListed == new.isListed
    }

    /// "Its default shortcuts: none, one or two": the first two of these, each once.
    private static func two(_ keys: [Key]) -> [Key] {
        var two: [Key] = []
        for key in keys where two.count < mostKeys && !two.contains(key) { two.append(key) }
        return two
    }

    /// This command of the library's with the name and the keys an app gave it. What it does stays.
    func changed(name: String?, keys: [Key]?) -> Command {
        var new = self
        if let name { (new.name, new.isRenamed) = (name, true) }
        if let keys { new.keys = Self.two(keys) }
        return new
    }

    /// "Its default shortcuts: none, one or two" (spec section 7).
    nonisolated static let mostKeys = 2

    /// The group of a command that names none: the part of its id before the first dot, and "file" for an id
    /// without one.
    static func group(of id: String) -> String {
        guard let dot = id.firstIndex(of: "."), dot != id.startIndex else { return Group.file }
        return String(id[..<dot])
    }

    /// The groups Mullion knows by name. They are names in code, as an id is: what the user reads for each is
    /// in the strings table.
    enum Group {
        static let file = "file"
        static let edit = "edit"
        static let view = "view"
        /// The app menu, the window menu and the help menu have their fixed places in the menu bar.
        static let app = "app"
        static let window = "window"
        static let help = "help"
        static let first = [file, edit, view]
        static let fixed = [app, window, help]

        /// What the user reads for a group: the library's word for one it knows, the app's for its own.
        @MainActor static func title(of group: String, written: (String) -> String) -> String {
            switch group {
            case file: Words.fileMenu
            case edit: Words.editMenu
            case view: Words.viewMenu
            case window: Words.windowMenu
            case help: Words.helpMenu
            case app: Program.appName
            default: written(group)
            }
        }
    }

    /// Takes one of the library's own commands away, such as `Command.remove("view.theme")`.
    ///
    /// Cost: none.
    public static func remove(_ id: String) -> Command { Command(id, work: .removed) }

    /// Takes commands away while `hidden` is true, the app's, those of its lists and the library's, and gives them back
    /// after: for a simpler view of the app, whose menus, search and keys offer only what can be seen.
    ///
    /// ```swift
    /// var commands: [Command] {
    ///     [Command("clip.split", name: "split") { split() }, Command("curve.add", name: "add a point") { addPoint() }]
    ///         + [Command.hide(while: isSimple) { id in id.hasPrefix("curve.") }]
    /// }
    /// ```
    ///
    /// A command that is away has no line in the menu bar, command search and the shortcuts editor, its key does nothing,
    /// and a control made from it is off. `ids` is asked with the id of each command, and has to answer the same each time.
    ///
    /// Cost: `ids` is asked once for each command as `hidden` turns or a list of commands gains or loses a row.
    public static func hide(while hidden: Reading<Bool>, _ ids: @escaping @MainActor (String) -> Bool) -> Command {
        Command("", work: .hiding(hidden, ids, nil))
    }

    /// Takes commands away as `hide(while:_:)` does, and lets command search find them: whoever looks for one learns where
    /// it is, and gets there by choosing it.
    ///
    /// ```swift
    /// Command.hide(while: isSimple, listedAs: "in the full app", showing: { isSimple.value = false }) { id in
    ///     id.hasPrefix("curve.")
    /// }
    /// ```
    ///
    /// Each stands under the commands that can run, without its key. Choosing it closes the search, runs `showing` and
    /// then the command. One that is off by then does not run, and the status line's hint says why.
    ///
    /// - Parameters:
    ///   - name: Where they are, shown in the place of their group.
    ///   - showing: Gives them back: it turns `hidden` to false. Where it does not, the command does not run.
    ///
    /// Cost: as `hide(while:_:)`, and a row of command search for each.
    public static func hide(
        while hidden: Reading<Bool>, listedAs name: String, showing: @escaping @MainActor () -> Void,
        _ ids: @escaping @MainActor (String) -> Bool
    ) -> Command {
        Command("", work: .hiding(hidden, ids, Way(name: name, go: showing)))
    }

    /// Gives one of the library's own commands another name, other keys or both (spec section 7: "An app
    /// can rename, rebind or remove any of them"). What the command does stays: undo still undoes.
    ///
    /// ```swift
    /// var commands: [Command] {
    ///     [Command.standard("app.search", name: "find a command", keys: [.command("k")])]
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - id: The id of the library's command, such as `edit.undo`.
    ///   - name: What the user reads. Left out, the library's word stays.
    ///   - keys: Its shortcuts, two at the most. Left out, the library's keys stay; empty, it has none.
    ///
    /// Cost: none.
    public static func standard(_ id: String, name: String? = nil, keys: [Key]? = nil) -> Command {
        Command(id, work: .changed(name: name, keys: keys))
    }

    /// The commands of a list's rows, one for each row: they follow the list, so a row that is put in while
    /// the app runs has its command, its key and its line in the menu bar at once.
    ///
    /// ```swift
    /// var commands: [Command] {
    ///     [Command("task.add", name: "add task") { add() }]
    ///         + Command.each(arrangements) { saved in
    ///             Command("arrange.\(saved)", name: saved) { show(saved) }
    ///         }
    /// }
    /// ```
    ///
    /// Cost: the commands of this list are made again when it changes, no others. The app's `commands` are asked for once.
    public static func each<T>(_ rows: ListValue<T>, _ make: @escaping @MainActor (T) -> Command) -> [Command] {
        let work = Work.each(make: { rows.rows.map(make) }, watch: { tell in rows.watch { _ in tell() } })
        return [Command("", work: work)]
    }
}
