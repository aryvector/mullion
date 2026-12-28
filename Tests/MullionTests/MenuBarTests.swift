import AppKit
import Testing

@testable import Mullion

// SPEC 4: "The menu bar is built from the commands (section 7). ... Its menus, in order: the app menu (about,
// settings, hide, quit), then the app's groups in the order the app gives them ("file", "edit", "view" and its
// own), then "window" (minimise, zoom, the open windows), then "help"." SPEC 7: `when`: "Off greys out every
// control that uses it." `on`: "Its controls show a tick." "A command added later ... appears in the menu bar
// ... at once."

@MainActor @Suite struct MenuBar {
    private func titles(_ menu: NSMenu?) -> [String] {
        (menu?.items ?? []).map { $0.isSeparatorItem ? "-" : $0.title }
    }

    private func menu(_ title: String, in menus: Menus) -> NSMenu? {
        menus.bar.items.compactMap(\.submenu).first { $0.title == title }
    }

    @Test func theMenusAreTheAppsGroupsBetweenTheAppMenuAndTheWindowMenu() throws {
        let book = CommandBook {
            [
                Command("task.add", name: "add task", key: .command("n")) {},
                Command("zoom.in", name: "zoom in", key: Key("=", .command), group: "view") {},
                Command("open", name: "Open…", key: .command("o"), group: "file") {},
                Command("task.remove", name: "remove", key: .delete) {},
                Command("help.keys", name: "Keys", group: "help") {},
            ]
        }
        let menus = Menus(book: book, appName: "Tasks")
        #expect(
            menus.bar.items.map { $0.submenu?.title ?? "" } == ["", "File", "Edit", "View", "task", "Window", "Help"])
        #expect(
            titles(menus.bar.items.first?.submenu) == [
                "About Tasks", "-", "Settings…", "-", "Hide Tasks", "Hide Others", "Show All", "-", "Quit Tasks",
            ])
        #expect(titles(menu("File", in: menus)) == ["Open…"])
        #expect(
            titles(menu("Edit", in: menus)) == [
                "Undo", "Redo", "-", "Cut", "Copy", "Paste", "Select All", "-", "Move Up", "Move Down", "-",
                "Open the Menu for This",
            ])
        #expect(
            titles(menu("View", in: menus)) == [
                "Command Search", "Switch Theme", "-", "Next Panel", "Previous Panel", "Fold or Unfold the Panel", "-",
                "zoom in",
            ])
        #expect(titles(menu("task", in: menus)) == ["add task", "remove"])
        #expect(
            titles(menu("Window", in: menus)) == [
                "Minimise", "Zoom", "Enter or Exit Full Screen", "-", "Close Window", "-", "Bring All to Front",
            ])
        #expect(titles(menu("Help", in: menus)) == ["Keys"])
    }

    // The help of each of many panels has its one place, the menu of its panel.
    @Test func aCommandThatIsNotListedRunsAndIsInNoListOfTheCommands() throws {
        var ran = 0
        let book = CommandBook {
            [
                Command("help.keys", name: "Keys", group: "help") {},
                Command("help.panel", name: "Help for this panel", group: "help", listed: false) { ran += 1 },
                Command("page.one", name: "One", listed: false) {},
            ]
        }
        let menus = Menus(book: book, appName: "Tasks")
        #expect(titles(menu("Help", in: menus)) == ["Keys"] && menu("page", in: menus) == nil)
        #expect(!book.lines(finding: "help for", keeping: nil, only: nil) { $0 }.contains { $0.id == "help.panel" })
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 700, height: 500))
        surface.commands = book
        #expect(book.run("help.panel", on: surface) && ran == 1)
        surface.adopt(Panel("Clips", help: "help.panel") { Text("none") }.build())
        #expect(book.run(Standard.search, on: surface))
        let shown = try #require(surface.overlay as? CommandSearchNode).found.map(\.name)
        #expect(shown.contains("Keys") && !shown.contains("One"))
    }

    @Test func anItemHasTheKeyOfItsCommand() throws {
        let book = CommandBook {
            [
                Command("task.add", name: "add task", key: .command("n")) {},
                Command("task.remove", name: "remove", key: .delete) {},
                Command("task.up", name: "move up", key: Key.up.holding(.option), keys: [Key("u", [.command, .shift])])
                {},
                Command("task.plain", name: "plain") {},
                Command.standard("edit.undo", keys: [.command("z"), Key("[", [.command, .option])]),
            ]
        }
        let menus = Menus(book: book, appName: "Tasks")
        let items = try #require(menu("task", in: menus)).items
        #expect(
            items.map(\.keyEquivalent) == [
                "n", String(UnicodeScalar(NSBackspaceCharacter).map(Character.init) ?? " "),
                String(UnicodeScalar(NSUpArrowFunctionKey).map(Character.init) ?? " "), "",
            ])
        #expect(items.prefix(3).map(\.keyEquivalentModifierMask) == [[.command], [], [.option]])
        // The system turns ← → [ ] and the like round in a right-to-left app: the bar would show, and run, another
        // key than the shortcuts editor does.
        #expect(items.allSatisfy { !$0.allowsAutomaticKeyEquivalentMirroring })
        let second = try #require(menu("Edit", in: menus)).items.filter(\.isHidden)
        #expect(!second.isEmpty && second.allSatisfy { !$0.allowsAutomaticKeyEquivalentMirroring })
        let search = try #require(menu("View", in: menus)?.items.first)
        #expect(search.keyEquivalent == "p" && search.keyEquivalentModifierMask == [.command, .shift])
        // What the system does for the part with the keyboard keeps the system's own action, so that the
        // system asks that part whether it can.
        let copy = try #require(menu("Edit", in: menus)?.items.first { $0.title == "Copy" })
        #expect(copy.action == #selector(NSText.copy(_:)) && copy.target == nil && copy.keyEquivalent == "c")
    }

    @Test func anItemRunsItsCommandIsOffWithItAndShowsItsTick() throws {
        var ran = 0
        let selected = Value<Int?>(nil)
        let snap = Value(false)
        let book = CommandBook {
            [
                Command("task.remove", name: "remove", when: selected.map { $0 != nil }) { ran += 1 },
                Command("task.snap", name: "Snap", on: snap) { snap.value.toggle() },
            ]
        }
        let menus = Menus(book: book, appName: "Tasks")
        let items = try #require(menu("task", in: menus)).items
        let (remove, toggle) = (try #require(items.first), try #require(items.last))
        #expect(remove.target === menus && !menus.validateMenuItem(remove))
        menus.run(remove)
        #expect(ran == 0)
        selected.value = 1
        #expect(menus.validateMenuItem(remove))
        menus.run(remove)
        #expect(ran == 1)
        #expect(menus.validateMenuItem(toggle) && toggle.state == .off)
        menus.run(toggle)
        #expect(menus.validateMenuItem(toggle) && toggle.state == .on)
    }

    // SPEC 7, `when`: "Off greys out every control that uses it." The library's own commands for panels and
    // for rows that move have no value of the app's to go by: they are off where the window has nothing for
    // them, in the menu bar and in command search.
    @Test func theLibrarysCommandsAreOffWhereTheWindowHasNothingForThem() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        func off(in surface: Surface) throws -> Set<String> {
            let book = try #require(surface.commands)
            let menus = Menus(book: book, appName: "Tasks", surface: { surface })
            let items = menus.bar.items.compactMap(\.submenu).flatMap(\.items)
            let asked = [Words.nextPanel, Words.previousPanel, Words.foldPanel, Words.moveUp, Words.moveDown]
            let found = items.filter { asked.contains($0.title) }
            #expect(found.count == asked.count)
            return Set(found.filter { !menus.validateMenuItem($0) }.map(\.title))
        }
        // No panel and no rows: all five are off.
        let plain = Surface(look: look, size: CGSize(width: 400, height: 300))
        plain.commands = CommandBook { [] }
        plain.adopt(Column { Button("Add") {} }.build())
        plain.layoutSubtreeIfNeeded()
        #expect(
            try off(in: plain) == [
                Words.nextPanel, Words.previousPanel, Words.foldPanel, Words.moveUp, Words.moveDown,
            ])
        plain.openSearch()
        plain.layoutSubtreeIfNeeded()
        let search = try #require(plain.overlay as? CommandSearchNode)
        #expect(search.found.first { $0.name == Words.nextPanel }?.isOff == true)
        #expect(search.found.first { $0.name == Words.moveUp }?.isOff == true)
        // Panels: next and previous can run; fold only with the keyboard in a panel.
        let panels = Surface(look: look, size: CGSize(width: 400, height: 300))
        panels.commands = CommandBook { [] }
        panels.adopt(
            Split {
                Panel("kinds") { Text("window") }
                Panel("themes") { Text("dark") }
            }.build())
        panels.layoutSubtreeIfNeeded()
        #expect(try off(in: panels) == [Words.foldPanel, Words.moveUp, Words.moveDown])
        #expect(panels.focusPanel(forward: true))
        #expect(try off(in: panels) == [Words.moveUp, Words.moveDown])
        // A list whose rows move, with the keyboard on it.
        let takes = ListValue(["one", "two", "three"])
        let rows = Surface(look: look, size: CGSize(width: 400, height: 300))
        rows.commands = CommandBook { [] }
        rows.adopt(
            List(takes, selected: Value<Int?>(1), named: "Takes", reorder: true) { Text($0, verbatim: true) }
                .build())
        rows.layoutSubtreeIfNeeded()
        #expect(try off(in: rows).isSuperset(of: [Words.moveUp, Words.moveDown]))
        rows.keyPressed(.tab)
        #expect(try off(in: rows) == [Words.nextPanel, Words.previousPanel, Words.foldPanel])
    }

    @Test func theBarFollowsTheCommands() throws {
        let arrangements = ListValue(["wide"])
        let book = CommandBook {
            Command.each(arrangements) { name in Command("arrange.\(name)", name: name) {} }
        }
        let menus = Menus(book: book, appName: "Tasks")
        let bar = menus.bar
        #expect(titles(menu("arrange", in: menus)) == ["wide"])
        arrangements.append("tall")
        #expect(menus.bar === bar && titles(menu("arrange", in: menus)) == ["wide", "tall"])
        arrangements.set([])
        #expect(menu("arrange", in: menus) == nil)
    }
}
