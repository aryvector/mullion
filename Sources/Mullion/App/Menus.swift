import AppKit

/// The menu bar, built from the commands (spec sections 4 and 7). It is the system's own bar: the one place
/// where Mullion does not draw. When the commands change, only the lines that are others are made again: the commands of a
/// list may follow what is selected, and a whole bar of them costs several frames.
@MainActor final class Menus: NSObject, NSMenuItemValidation {
    var bar: NSMenu { held.menu }
    private let held = Held(NSMenu())
    private(set) var windowMenu: NSMenu?
    private(set) var helpMenu: NSMenu?
    /// Told when the window menu or the help menu is another, so that the program can tell the system which they are.
    var filled: (() -> Void)?

    private let book: CommandBook
    private let appName: String
    private let written: (String) -> String
    private let arranged: @MainActor () -> [BarMenu]
    private let surface: () -> Surface?
    private var following: Watch?

    /// - Parameters:
    ///   - written: A name of the app's, looked up in the app's strings table.
    ///   - arranged: The app's menus, asked each time the bar is filled. None gives each group a menu of its own.
    ///   - surface: The window a command of the bar runs in: the one that has the keyboard. In a driven app none
    ///     has it, and a key the bar takes is for the window it was pressed in.
    init(
        book: CommandBook, appName: String, written: @escaping (String) -> String = { $0 },
        arranged: @escaping @MainActor () -> [BarMenu] = { [] },
        surface: @escaping () -> Surface? = {
            let application = NSApplication.shared
            return (application.keyWindow ?? application.currentEvent?.window)?.contentView as? Surface
        }
    ) {
        self.book = book
        self.appName = appName
        self.written = written
        self.arranged = arranged
        self.surface = surface
        super.init()
        following = book.watchChanges { [weak self] in self?.follow($0) }
        fill()
    }

    /// One line of a menu as it should be, to be held against the one that is there.
    private struct Line: Equatable {
        var title = ""
        var command: String?
        var action: Selector?
        /// True where the bar runs the command itself, and not the system's chain.
        var isOurs = false
        var key = ""
        var modifiers: NSEvent.ModifierFlags = [.command]
        /// True for the second key of a command, which has a line that is not shown.
        var isSecond = false
        /// The lines of a menu that opens from this one.
        var lines: [Line]?

        static let rule = Line(title: "-")
        var isRule: Bool { self == .rule }

        /// True where the item of this line serves for the other, whatever is in its menu.
        func hasItem(of other: Line) -> Bool {
            guard lines != nil, other.lines != nil else { return self == other }
            return title == other.title
        }
    }

    /// A menu with the lines it was given. The system adds lines of its own to some menus, which are not among them.
    private final class Held {
        let menu: NSMenu
        var lines: [(line: Line, item: NSMenuItem, inside: Held?)] = []
        init(_ menu: NSMenu) { self.menu = menu }
    }

    private func follow(_ change: CommandBook.Change) {
        guard change.isInPlace, let ids = change.ids else { return fill() }
        rename(ids, in: held)
    }

    /// Gives the lines of these commands their names of now.
    private func rename(_ ids: Set<String>, in held: Held) {
        for place in held.lines.indices {
            let (line, item, inside) = held.lines[place]
            if let inside { rename(ids, in: inside) }
            guard let id = line.command, ids.contains(id), let command = book.find(id) else { continue }
            let title = command.named(by: written)
            held.lines[place].line.title = title
            item.title = title
        }
    }

    /// Makes the menu read like these lines. What stands the same at its beginning and its end stays.
    private func fit(_ held: Held, to new: [Line]) {
        let old = held.lines
        let most = min(old.count, new.count)
        let head = (0..<most).first { !old[$0].line.hasItem(of: new[$0]) } ?? most
        let tail =
            (0..<most - head).first { !old[old.count - 1 - $0].line.hasItem(of: new[new.count - 1 - $0]) }
            ?? most - head
        for gone in old[head..<old.count - tail] { held.menu.removeItem(gone.item) }
        let first = head == 0 ? 0 : held.menu.index(of: old[head - 1].item) + 1
        let come = new[head..<new.count - tail].enumerated().map { offset, line in
            let (item, inside) = made(line, inBar: held === self.held)
            held.menu.insertItem(item, at: first + offset)
            return (line: line, item: item, inside: inside)
        }
        held.lines = old[..<head] + come + old[(old.count - tail)...]
        for (place, line) in new.enumerated() where held.lines[place].line != line {
            if let inside = held.lines[place].inside { fit(inside, to: line.lines ?? []) }
            held.lines[place].line = line
        }
    }

    private func made(_ line: Line, inBar: Bool) -> (NSMenuItem, Held?) {
        guard !line.isRule else { return (.separator(), nil) }
        let item = NSMenuItem()
        if let lines = line.lines {
            let inside = Held(NSMenu(title: line.title))
            fit(inside, to: lines)
            item.submenu = inside.menu
            // The bar shows the title of the menu, and a line its own.
            if !inBar { item.title = line.title }
            return (item, inside)
        }
        (item.title, item.representedObject, item.action) = (line.title, line.command, line.action)
        if line.isOurs { item.target = self }
        (item.keyEquivalent, item.keyEquivalentModifierMask) = (line.key, line.modifiers)
        // A shortcut is the key on the keyboard: the system would turn ← and [ round in a right-to-left app.
        if line.command != nil || line.isSecond { item.allowsAutomaticKeyEquivalentMirroring = false }
        if line.isSecond { (item.isHidden, item.allowsKeyEquivalentWhenHidden) = (true, true) }
        return (item, nil)
    }

    private func fill() {
        let menus = Arranged(book, arranged())
        // The system adds the open windows to the menu it is told is the window menu, and its search to help.
        var window = lines(of: menus.window)
        startBlock(in: &window)
        window.append(
            Line(title: Words.allToFront, action: #selector(NSApplication.arrangeInFront(_:))))
        fit(
            held,
            to: [Line(lines: appMenu())]
                + menus.between.map { Line(title: title(of: $0.title), lines: lines(of: $0)) }
                + [
                    Line(title: Words.windowMenu, lines: window),
                    Line(title: Words.helpMenu, lines: lines(of: menus.help)),
                ])
        let (windowNow, helpNow) = (held.lines[held.lines.count - 2].inside?.menu, held.lines.last?.inside?.menu)
        guard windowNow !== windowMenu || helpNow !== helpMenu else { return }
        (windowMenu, helpMenu) = (windowNow, helpNow)
        filled?()
    }

    private func appMenu() -> [Line] {
        let group = Command.Group.self
        var lines = [
            Line(title: Words.about(appName), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        ]
        // "The app menu (about, settings, hide, quit)": its commands but quit, which is the last line.
        let own = book.commands(in: group.app).filter { $0.id != Standard.quit }
        if !own.isEmpty { lines.append(.rule) }
        for command in own { add(command, to: &lines) }
        lines += [
            .rule, Line(title: Words.hide(appName), action: #selector(NSApplication.hide(_:)), key: "h"),
            Line(
                title: Words.hideOthers, action: #selector(NSApplication.hideOtherApplications(_:)), key: "h",
                modifiers: [.command, .option]),
            Line(title: Words.showAll, action: #selector(NSApplication.unhideAllApplications(_:))),
        ]
        if let quit = book.find(Standard.quit) {
            lines.append(.rule)
            // The line names the app as the menu does, also where the command was made under another name.
            add(quit, to: &lines, titled: Words.quit(appName))
        }
        return lines
    }

    /// The menus of the bar after the app menu, with the commands each has now: every one that is listed, once.
    private struct Arranged {
        struct Menu {
            var title: String
            var blocks: [[Command]] = []
            /// What is left of the group the menu is named after.
            var rest: [Command]
            var submenus: [Menu] = []
            var isEmpty: Bool { blocks.isEmpty && rest.isEmpty && submenus.isEmpty }
        }
        let between: [Menu]
        let window: Menu
        let help: Menu

        @MainActor init(_ book: CommandBook, _ given: [BarMenu]) {
            let group = Command.Group.self
            let listed = book.listed
            var groups = Dictionary(grouping: listed, by: \.group)
            // The app menu's own stay in it.
            var placed = Set((groups.removeValue(forKey: group.app) ?? []).map(\.id))
            let all = given.flatMap(\.withSubmenus)
            let asSubmenus = Set(all.flatMap(\.groups))
            let ids = Set(all.flatMap { $0.lines.joined() })
            // "angle.*" stands for every id that begins with "angle."
            let beginnings = ids.filter { $0.hasSuffix(".*") }.map { $0.dropLast() }
            func commands(_ id: String) -> [Command] {
                guard id.hasSuffix(".*") else { return book.find(id).map { [$0] } ?? [] }
                return listed.filter { $0.id.hasPrefix(id.dropLast()) && !ids.contains($0.id) }
            }
            func block(_ ids: [String]) -> [Command] {
                ids.flatMap(commands).filter { $0.isListed && placed.insert($0.id).inserted }
            }
            func rest(of name: String) -> [Command] {
                (groups.removeValue(forKey: name) ?? []).filter { command in
                    !ids.contains(command.id) && !beginnings.contains { command.id.hasPrefix($0) }
                }
            }
            func made(_ menu: BarMenu) -> Menu {
                Menu(
                    title: menu.title, blocks: menu.lines.map(block).filter { !$0.isEmpty },
                    rest: asSubmenus.contains(menu.title) ? [] : rest(of: menu.title),
                    submenus: (menu.submenus.map(made) + menu.groups.map { Menu(title: $0, rest: rest(of: $0)) })
                        .filter { !$0.isEmpty })
            }
            var menus = given.map(made)
            func last(_ name: String) -> Menu {
                menus.firstIndex { $0.title == name }.map { menus.remove(at: $0) } ?? made(BarMenu(name))
            }
            (window, help) = (last(group.window), last(group.help))
            between = (menus + book.groups.map { made(BarMenu($0)) }).filter { !$0.isEmpty }
        }
    }

    private func lines(of arranged: Arranged.Menu) -> [Line] {
        var lines: [Line] = []
        for block in arranged.blocks {
            startBlock(in: &lines)
            for command in block { add(command, to: &lines) }
        }
        if !arranged.rest.isEmpty { startBlock(in: &lines) }
        list(arranged.rest, in: &lines)
        if !arranged.submenus.isEmpty { startBlock(in: &lines) }
        return lines + arranged.submenus.map { Line(title: title(of: $0.title), lines: self.lines(of: $0)) }
    }

    /// A line between what is in the menu and what comes, where there is something.
    private func startBlock(in lines: inout [Line]) {
        if lines.last?.isRule == false { lines.append(.rule) }
    }

    private func title(of group: String) -> String { Command.Group.title(of: group, written: written) }

    /// The library's commands of a group come first, in their usual order, then a line, then the app's.
    private func list(_ commands: [Command], in lines: inout [Line]) {
        let (ours, theirs) = (commands.filter(\.isLibrarys), commands.filter { !$0.isLibrarys })
        for command in ours {
            if Standard.afterALine.contains(command.id) { startBlock(in: &lines) }
            add(command, to: &lines)
        }
        if !ours.isEmpty, !theirs.isEmpty { lines.append(.rule) }
        for command in theirs { add(command, to: &lines) }
    }

    private func add(_ command: Command, to lines: inout [Line], titled title: String? = nil) {
        var line = Line(title: title ?? command.named(by: written), command: command.id)
        if case .system(let selector) = command.work {
            line.action = selector
        } else {
            (line.action, line.isOurs) = (#selector(run(_:)), true)
        }
        // The keys of the shortcut set in use, which need not be the command's own.
        let keys = book.keys(of: command.id)
        // A panel's key is asked of the panel with the focus, which the menu bar would take before it.
        if let key = keys.first, command.panel == nil { (line.key, line.modifiers) = key.inMenu }
        lines.append(line)
        // A second key is a second item that is not shown: the system finds a key in the bar only there.
        if case .system(let selector) = command.work, keys.count > 1 {
            var second = Line(title: line.title, action: selector, isSecond: true)
            (second.key, second.modifiers) = keys[1].inMenu
            lines.append(second)
        }
    }

    @objc func run(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        book.run(id, on: surface())
    }

    /// The system asks before it shows an item, and before it runs one from its key: off with its command,
    /// ticked while its command is on.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let id = item.representedObject as? String, let command = book.find(id) else { return false }
        if let on = command.on { item.state = on.value ? .on : .off }
        if command.menuNameNow != nil { item.title = command.menuLine(by: written) }
        guard command.enabled?.value != false else { return false }
        // The system's own commands are asked of the system's chain by the system itself.
        return command.can == nil && command.panel == nil || surface().map { book.allows(command, on: $0) } ?? false
    }
}

extension Key {
    /// The key as a menu item holds it: the character the system reports for the key, and what is held.
    var inMenu: (String, NSEvent.ModifierFlags) {
        var flags: NSEvent.ModifierFlags = []
        if held.contains(.control) { flags.insert(.control) }
        if held.contains(.option) { flags.insert(.option) }
        if held.contains(.shift) { flags.insert(.shift) }
        if held.contains(.command) { flags.insert(.command) }
        let code: Int? =
            switch base {
            case .character: nil
            case .function(let number): NSF1FunctionKey + number - 1
            case .named(let named): named.code
            }
        if case .character(let character) = base { return (String(character), flags) }
        return (code.flatMap(UnicodeScalar.init).map { String(Character($0)) } ?? "", flags)
    }
}
