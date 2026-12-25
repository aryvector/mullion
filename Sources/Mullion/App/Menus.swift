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
    private let surface: () -> Surface?
    private var following: Watch?

    /// - Parameters:
    ///   - written: A name of the app's, looked up in the app's strings table.
    ///   - surface: The window a command of the bar runs in: the one that has the keyboard. In a driven app none
    ///     has it, and a key the bar takes is for the window it was pressed in.
    init(
        book: CommandBook, appName: String, written: @escaping (String) -> String = { $0 },
        surface: @escaping () -> Surface? = {
            let application = NSApplication.shared
            return (application.keyWindow ?? application.currentEvent?.window)?.contentView as? Surface
        }
    ) {
        self.book = book
        self.appName = appName
        self.written = written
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
        for name in book.groups {
            add(title(of: name)) { menu in list(book.commands(in: name), in: menu) }
        }
        // The system adds the open windows to the menu it is told is the window menu, and its search to help.
        windowMenu = add(Words.windowMenu) { menu in
            let own = book.commands(in: group.window)
            list(own, in: menu)
            if !own.isEmpty { menu.addItem(.separator()) }
            menu.addItem(
                withTitle: Words.allToFront, action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        }
        helpMenu = add(Words.helpMenu) { menu in list(book.commands(in: group.help), in: menu) }
        filled?()
    }

    private func title(of group: String) -> String { Command.Group.title(of: group, written: written) }

    /// The library's commands of a group come first, in their usual order, then a line, then the app's.
    private func list(_ commands: [Command], in menu: NSMenu) {
        let (ours, theirs) = (commands.filter(\.isLibrarys), commands.filter { !$0.isLibrarys })
        for command in ours {
            if Standard.afterALine.contains(command.id), menu.items.last?.isSeparatorItem == false {
                menu.addItem(.separator())
            }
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

    @discardableResult private func add(_ title: String, _ fill: (NSMenu) -> Void) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: title)
        fill(menu)
        item.submenu = menu
        bar.addItem(item)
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
