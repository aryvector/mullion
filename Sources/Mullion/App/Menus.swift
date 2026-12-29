import AppKit

/// The menu bar, built from the commands (spec sections 4 and 7). It is the system's own bar: the one place
/// where Mullion does not draw. It is filled again when the commands change.
@MainActor final class Menus: NSObject, NSMenuItemValidation {
    let bar = NSMenu()
    private(set) var windowMenu: NSMenu?
    private(set) var helpMenu: NSMenu?
    /// Told after the bar was filled, so that the program can tell the system which menus are which.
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
        following = book.watch { [weak self] in self?.fill() }
        fill()
    }

    private func fill() {
        bar.removeAllItems()
        let group = Command.Group.self
        add("") { menu in
            menu.addItem(
                withTitle: Words.about(appName), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                keyEquivalent: "")
            // "The app menu (about, settings, hide, quit)": its commands but quit, which is the last line.
            let own = book.commands(in: group.app).filter { $0.id != Standard.quit }
            if !own.isEmpty { menu.addItem(.separator()) }
            for command in own { add(command, to: menu) }
            menu.addItem(.separator())
            menu.addItem(withTitle: Words.hide(appName), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            let others = menu.addItem(
                withTitle: Words.hideOthers, action: #selector(NSApplication.hideOtherApplications(_:)),
                keyEquivalent: "h")
            others.keyEquivalentModifierMask = [.command, .option]
            menu.addItem(
                withTitle: Words.showAll, action: #selector(NSApplication.unhideAllApplications(_:)),
                keyEquivalent: "")
            if let quit = book.find(Standard.quit) {
                menu.addItem(.separator())
                // The line names the app as the menu does, also where the command was made under another name.
                add(quit, to: menu, titled: Words.quit(appName))
            }
        }
        let menus = Arranged(book, arranged())
        for menu in menus.between { add(title(of: menu.title)) { fill($0, with: menu) } }
        // The system adds the open windows to the menu it is told is the window menu, and its search to help.
        windowMenu = add(Words.windowMenu) { menu in
            fill(menu, with: menus.window)
            startBlock(in: menu)
            menu.addItem(
                withTitle: Words.allToFront, action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        }
        helpMenu = add(Words.helpMenu) { fill($0, with: menus.help) }
        filled?()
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

    private func fill(_ menu: NSMenu, with arranged: Arranged.Menu) {
        for block in arranged.blocks {
            startBlock(in: menu)
            for command in block { add(command, to: menu) }
        }
        if !arranged.rest.isEmpty { startBlock(in: menu) }
        list(arranged.rest, in: menu)
        if !arranged.submenus.isEmpty { startBlock(in: menu) }
        for submenu in arranged.submenus { add(title(of: submenu.title), to: menu) { fill($0, with: submenu) } }
    }

    /// A line between what is in the menu and what comes, where there is something.
    private func startBlock(in menu: NSMenu) {
        if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
    }

    private func title(of group: String) -> String { Command.Group.title(of: group, written: written) }

    /// The library's commands of a group come first, in their usual order, then a line, then the app's.
    private func list(_ commands: [Command], in menu: NSMenu) {
        let (ours, theirs) = (commands.filter(\.isLibrarys), commands.filter { !$0.isLibrarys })
        for command in ours {
            if Standard.afterALine.contains(command.id) { startBlock(in: menu) }
            add(command, to: menu)
        }
        if !ours.isEmpty, !theirs.isEmpty { menu.addItem(.separator()) }
        for command in theirs { add(command, to: menu) }
    }

    private func add(_ command: Command, to menu: NSMenu, titled title: String? = nil) {
        let item = NSMenuItem()
        item.title = title ?? command.named(by: written)
        item.representedObject = command.id
        if case .system(let selector) = command.work {
            item.action = selector
        } else {
            item.action = #selector(run(_:))
            item.target = self
        }
        // The keys of the shortcut set in use, which need not be the command's own.
        let keys = book.keys(of: command.id)
        // A panel's key is asked of the panel with the focus, which the menu bar would take before it.
        if let key = keys.first, command.panel == nil {
            (item.keyEquivalent, item.keyEquivalentModifierMask) = key.inMenu
        }
        // A shortcut is the key on the keyboard: the system would turn ← and [ round in a right-to-left app.
        item.allowsAutomaticKeyEquivalentMirroring = false
        menu.addItem(item)
        // A second key is a second item that is not shown: the system finds a key in the bar only there.
        if case .system(let selector) = command.work, keys.count > 1 {
            let second = NSMenuItem(title: item.title, action: selector, keyEquivalent: "")
            (second.keyEquivalent, second.keyEquivalentModifierMask) = keys[1].inMenu
            second.allowsAutomaticKeyEquivalentMirroring = false
            second.isHidden = true
            second.allowsKeyEquivalentWhenHidden = true
            menu.addItem(second)
        }
    }

    /// A menu of the bar, or a submenu of `parent`. The bar shows the title of the menu, and a line its own.
    @discardableResult private func add(_ title: String, to parent: NSMenu? = nil, _ fill: (NSMenu) -> Void) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: title)
        fill(menu)
        item.submenu = menu
        if parent != nil { item.title = title }
        (parent ?? bar).addItem(item)
        return menu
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
        if let now = command.menuNameNow?() { item.title = now.isEmpty ? command.named(by: written) : now }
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
