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

    // "Each is named: undo delete 17:05": a line of the bar reads what its command would do now. It is asked as the menu
    // opens, which is when the system asks whether the line can run, and stands beside the command's own name.
    @Test func aLineOfTheMenuBarSaysWhatItsCommandWouldDoNow() throws {
        var (next, asked) = ("", 0)
        let isOn = Value(true)
        let book = CommandBook {
            [
                Command("edit.undo", name: "Take back", key: .command("z"), when: isOn) {}
                    .menuName {
                        asked += 1
                        return next
                    }
            ]
        }
        let menus = Menus(book: book, appName: "Tasks", written: { "app's \($0)" })
        let line = try #require(menu("Edit", in: menus)?.items.first { $0.representedObject as? String == "edit.undo" })
        #expect(line.title == "app's Take back" && asked == 0)
        next = "Undo delete 17:05"
        #expect(menus.validateMenuItem(line) && line.title == "Undo delete 17:05" && asked == 1)
        #expect(book.find("edit.undo")?.name == "Take back")
        // Also of one that is off now, and with nothing to say it is the command's name again.
        (next, isOn.value) = ("Undo move", false)
        #expect(!menus.validateMenuItem(line) && line.title == "Undo move")
        next = ""
        #expect(!menus.validateMenuItem(line) && line.title == "app's Take back")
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

    /// An app with more groups than the bar has room for.
    private func many(_ more: @escaping @MainActor () -> [Command] = { [] }) -> CommandBook {
        CommandBook {
            [
                Command("open", name: "Open…", key: .command("o"), group: "file") {},
                Command("save", name: "Save", group: "file") {},
                Command("out", name: "Export…", key: .command("e"), group: "export") {},
                Command("out.small", name: "Export small", group: "export") {},
                Command("clip.split", name: "Split", key: .command("k")) {},
                Command("clip.trim", name: "Trim") {},
                Command("speed.up", name: "Faster", key: .command("j")) {},
                Command("speed.down", name: "Slower") {},
                Command("mark.add", name: "Add a mark") {},
                Command("help.keys", name: "Keys", group: "help") {},
                Command("problem.next", name: "Next problem") {},
            ] + more()
        }
    }

    private func bar(_ menus: Menus) -> [String] { menus.bar.items.map { $0.submenu?.title ?? "" } }

    @Test func anAppArrangesItsGroupsInMenusOfItsOwn() throws {
        let menus = Menus(
            book: many(), appName: "Tasks",
            arranged: {
                [
                    BarMenu(
                        "Clip", lines: [["clip.split", "gone"], ["gone"], ["mark.add"]],
                        groups: ["speed", "clip"]),
                    BarMenu("file", lines: [["save"], ["out"]], groups: ["export"]),
                    BarMenu("edit", lines: [["edit.selectAll"]]),
                ]
            })
        // In the app's order, and what has no place there after them.
        #expect(bar(menus) == ["", "Clip", "File", "Edit", "View", "problem", "Window", "Help"])
        // Blocks, then a submenu for each group. An id that no command has leaves no line and no empty block.
        #expect(titles(menu("Clip", in: menus)) == ["Split", "-", "Add a mark", "-", "speed", "clip"])
        let clip = try #require(menu("Clip", in: menus)).items
        #expect(titles(clip[4].submenu) == ["Faster", "Slower"] && titles(clip[5].submenu) == ["Trim"])
        // A menu has the rest of the group it is named after as lines.
        #expect(titles(menu("File", in: menus)) == ["Save", "-", "Export…", "-", "Open…", "-", "export"])
        #expect(titles(menu("File", in: menus)?.items.last?.submenu) == ["Export small"])
        #expect(
            titles(menu("Edit", in: menus)) == [
                "Select All", "-", "Undo", "Redo", "-", "Cut", "Copy", "Paste", "-", "Move Up", "Move Down", "-",
                "Open the Menu for This",
            ])
        #expect(titles(menu("problem", in: menus)) == ["Next problem"] && titles(menu("Help", in: menus)) == ["Keys"])
    }

    // docs/commands.md: "A command that is away has no line in the menu bar, command search and the shortcuts editor, and its
    // key does nothing. A menu that names it passes it over, a tool strip leaves it out, and any other control is off."
    @Test func commandsThatAreHiddenAreGoneEverywhereAndComeBack() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let isSimple = Value(false)
        let points = ListValue(["one"])
        var ran: [String] = []
        let book = CommandBook {
            [
                Command("clip.split", name: "Split", key: Key("k"), icon: .add) { ran.append("split") },
                Command(
                    "curve.add", name: "Add a point", key: Key("p"), offHint: "Not now.", when: Reading(true),
                    icon: .add
                ) { ran.append("add") },
                Command("clip.point", name: "Point at it", key: Key("p")) { ran.append("point") },
            ]
                + Command.each(points) { name in
                    Command("curve.go.\(name)", name: "Go to \(name)", key: Key(name.first ?? "?")) { ran.append(name) }
                }
                + [Command.hide(while: isSimple) { $0.hasPrefix("curve.") || $0 == "view.theme" }]
        }
        let menus = Menus(
            book: book, appName: "Tasks",
            arranged: {
                [BarMenu("Clip", lines: [["clip.split", "curve.add"]]), BarMenu("Curve", lines: [["curve.*"]])]
            })
        let surface = Surface(look: look, size: CGSize(width: 800, height: 500))
        surface.commands = book
        surface.history = History(.builtIn)
        surface.adopt(
            Column {
                Button(command: "curve.add")
                ToggleButton(command: "curve.add")
                Switch(command: "curve.add")
                ToolStrip(
                    ["clip.split", "curve.add"], selected: Value("clip.split"), showsNames: Value(true),
                    hasNamesItem: false)
            }.build())
        surface.layoutSubtreeIfNeeded()
        func nodes(_ node: Node) -> [Node] { [node] + node.children.flatMap(nodes) }
        let root = try #require(surface.root)
        let controls = nodes(root).compactMap { $0 as? ControlNode }.filter { !($0 is ToolStripNode) }.prefix(3)
        let strip = try #require(nodes(root).compactMap { $0 as? ToolStripNode }.first)
        #expect(controls.count == 3 && controls.allSatisfy { !$0.isOff } && strip.items.count == 2)

        func found() throws -> Set<String> {
            surface.openSearch()
            surface.layoutSubtreeIfNeeded()
            defer { surface.closeOverlay() }
            let search = try #require(surface.overlay as? CommandSearchNode)
            return Set(
                search.found.map(\.name).filter { $0.contains("point") || $0.hasPrefix("Go to") || $0 == "Split" })
        }
        let whole = titles(menu("Clip", in: menus))
        #expect(whole.prefix(2) == ["Split", "Add a point"] && bar(menus).contains("Curve"))
        #expect(try found() == ["Split", "Add a point", "Go to one"])

        for _ in 0..<2 {
            isSimple.value = true
            surface.layoutSubtreeIfNeeded()
            #expect(titles(menu("Clip", in: menus)).first == "Split" && !bar(menus).contains("Curve"))
            #expect(!titles(menu("Clip", in: menus)).contains("Add a point"))
            #expect(book.find("curve.add") == nil && book.find("view.theme") == nil && book.find("clip.split") != nil)
            #expect(try found() == ["Split"])
            #expect(controls.allSatisfy { $0.isOff && $0.told(at: nil)?.line != "Not now." } && strip.items.count == 1)
            // A key that a hidden command held is the next one's that has it, and one that no other has is no one's.
            ran = []
            #expect(surface.keyPressed(Key("p")) && !surface.keyPressed(Key("o")) && ran == ["point"])
            #expect(!book.run("curve.add", on: surface) && ran == ["point"])
            // A row that comes while its kind is hidden stays hidden.
            points.append("two")
            #expect(book.find("curve.go.two") == nil && !surface.keyPressed(Key("t")))

            isSimple.value = false
            surface.layoutSubtreeIfNeeded()
            #expect(controls.allSatisfy { !$0.isOff } && strip.items.count == 2)
            #expect(titles(menu("Clip", in: menus)) == whole && bar(menus).contains("Curve"))
            #expect(try found() == ["Split", "Add a point", "Go to one", "Go to two"])
            ran = []
            #expect(surface.keyPressed(Key("p")) && surface.keyPressed(Key("t")) && ran == ["add", "two"])
            points.set(["one"])
        }
    }

    @Test func theWindowAndTheHelpMenuKeepTheirPlaceAndWhatIsInThem() throws {
        let menus = Menus(
            book: many(), appName: "Tasks",
            arranged: {
                [
                    BarMenu("help", lines: [["mark.add"]]), BarMenu("window", groups: ["problem"]),
                    BarMenu("Clip", groups: ["clip", "speed", "file", "edit", "view", "export"]),
                ]
            })
        #expect(bar(menus) == ["", "Clip", "Window", "Help"])
        #expect(menus.windowMenu === menu("Window", in: menus) && menus.helpMenu === menu("Help", in: menus))
        #expect(
            titles(menus.windowMenu) == [
                "Minimise", "Zoom", "Enter or Exit Full Screen", "-", "Close Window", "-", "problem", "-",
                "Bring All to Front",
            ])
        #expect(titles(menus.helpMenu) == ["Add a mark", "-", "Keys"])
        let appMenu = titles(menus.bar.items.first?.submenu)
        #expect(appMenu.contains("Settings…"))
    }

    // Whatever the app names twice, or in the wrong place, each command that is listed is in the bar once.
    @Test func everyCommandIsInTheBarOnceHoweverItIsNamed() throws {
        let book = many { [Command("quiet", name: "Not listed", group: "file", listed: false) {}] }
        func ids(_ menu: NSMenu) -> [String] {
            menu.items.flatMap { item -> [String] in
                if let inside = item.submenu { return ids(inside) }
                return item.isHidden ? [] : [item.representedObject as? String].compactMap { $0 }
            }
        }
        let listed = book.listed.map(\.id).sorted()
        let ways: [[BarMenu]] = [
            [],
            [
                BarMenu(
                    "one", lines: [["open", "open"], ["quiet", "app.quit"]],
                    submenus: [
                        BarMenu("three", lines: [["save", "open", "view.*"]]), BarMenu("speed", lines: [["*.*"]]),
                    ],
                    groups: ["file", "file", "none", "app"]),
                BarMenu("two", lines: [["open", "clip.trim", "window.close"]], groups: ["file", "clip"]),
                BarMenu("window", groups: ["help"]), BarMenu("window", groups: ["speed"]), BarMenu("app"),
            ],
        ]
        for way in ways {
            let menus = Menus(book: book, appName: "Tasks", arranged: { way })
            #expect(ids(menus.bar).sorted() == listed)
        }
    }

    // A group can be parted by hand, and commands that come and go are named by how they begin.
    @Test func aSubmenuTakesCommandsByTheirIds() throws {
        let saved = ListValue<String>(["one"])
        let book = many { Command.each(saved) { name in Command("clip.saved.\(name)", name: name) {} } }
        let menus = Menus(
            book: book, appName: "Tasks",
            arranged: {
                [
                    BarMenu(
                        "Clip", lines: [["clip.split"]],
                        submenus: [
                            BarMenu("Saved", lines: [["clip.saved.*"], ["speed.*"]]),
                            BarMenu("None", lines: [["none.*"]]),
                        ], groups: ["clip"]),
                    BarMenu("Fast", lines: [["speed.up"]], groups: ["speed"]),
                ]
            })
        let clip = { titles(menu("Clip", in: menus)) }
        let inSaved = { titles(menu("Clip", in: menus)?.items.first { $0.title == "Saved" }?.submenu) }
        #expect(clip() == ["Split", "-", "Saved", "clip"] && inSaved() == ["one", "-", "Slower"])
        #expect(titles(menu("Clip", in: menus)?.items.last?.submenu) == ["Trim"])
        // Named in full wins over how it begins, and a group with nothing left has no submenu.
        #expect(titles(menu("Fast", in: menus)) == ["Faster"])
        saved.set(["one", "two"])
        #expect(inSaved() == ["one", "two", "-", "Slower"])
        saved.set([])
        #expect(inSaved() == ["Slower"])
    }

    // A key works while its menu is closed, as deep as its line lies.
    @Test func aLineInASubmenuHasItsKeyItsTickAndRuns() throws {
        // The system sends the line's action through the app, which no test may have made before this one.
        _ = NSApplication.shared
        var ran = 0
        let on = Value(false)
        let can = Value(false)
        let book = CommandBook {
            [Command("speed.up", name: "Faster", key: .command("j"), when: can, on: on) { ran += 1 }]
        }
        let menus = Menus(book: book, appName: "Tasks", arranged: { [BarMenu("Clip", groups: ["speed"])] })
        let line = try #require(menu("Clip", in: menus)?.items.first?.submenu?.items.first)
        #expect(line.keyEquivalent == "j" && line.keyEquivalentModifierMask == .command)
        #expect(!menus.validateMenuItem(line))
        (can.value, on.value) = (true, true)
        #expect(menus.validateMenuItem(line) && line.state == .on)
        let press = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38))
        #expect(menus.bar.performKeyEquivalent(with: press) && ran == 1)
    }

    @Test func aGroupThatComesLaterIsInItsSubmenuAtOnce() throws {
        let timelines = ListValue<String>([])
        let book = many { Command.each(timelines) { name in Command("timeline.\(name)", name: name) {} } }
        let menus = Menus(
            book: book, appName: "Tasks",
            arranged: { [BarMenu("Timeline", lines: [["mark.add"]], groups: ["timeline"])] })
        #expect(titles(menu("Timeline", in: menus)) == ["Add a mark"])
        timelines.set(["one", "two"])
        #expect(titles(menu("Timeline", in: menus)) == ["Add a mark", "-", "timeline"])
        #expect(titles(menu("Timeline", in: menus)?.items.last?.submenu) == ["one", "two"])
        timelines.set([])
        #expect(titles(menu("Timeline", in: menus)) == ["Add a mark"])
    }

    // A bar that followed many changes reads as one that is made now, and the lines that are the same are the same items.
    @Test func aBarThatFollowedReadsAsANewOne() throws {
        let (one, two) = (ListValue(["a"]), ListValue<String>([]))
        let label = ListValue(["first"])
        let book = CommandBook {
            [Command("clip.split", name: "Split", key: .command("k")) {}]
                + Command.each(one) { name in Command("clip.\(name)", name: name, key: name == "b" ? Key("b") : nil) {}
                }
                + [Command("speed.up", name: "Faster") {}]
                + Command.each(two) { name in Command("mark.\(name)", name: name) {} }
                + Command.each(label) { name in Command("speed.name", name: name) {} }
        }
        let arranged: @MainActor () -> [BarMenu] = {
            [
                BarMenu(
                    "Clip", lines: [["clip.split"], ["mark.*"]], submenus: [BarMenu("Speed", groups: ["speed"])],
                    groups: ["clip"])
            ]
        }
        func read(_ menu: NSMenu) -> [String] {
            menu.items.flatMap { item in
                [
                    "\(item.title)|\(item.keyEquivalent)|\(item.keyEquivalentModifierMask.rawValue)|\(item.isHidden)"
                        + "|\(item.representedObject as? String ?? "")|\(item.isSeparatorItem)|\(item.submenu?.title ?? "")"
                ]
                    + (item.submenu.map(read) ?? []).map { "  " + $0 }
            }
        }
        let menus = Menus(book: book, appName: "Tasks", arranged: arranged)
        var told = 0
        menus.filled = { told += 1 }
        let split = try #require(menu("Clip", in: menus)?.items.first)
        let steps: [@MainActor () -> Void] = [
            { one.set(["b"]) }, { two.set(["x", "y"]) }, { label.set(["second"]) }, { one.set(["b", "c", "d"]) },
            { two.set(["y"]) }, { one.set(["d", "b"]) }, { one.set([]) }, { label.set([]) }, { two.set([]) },
            { label.set(["third"]) }, { one.set(["a"]) },
            { book.add([Command("z.z", name: "z") {}]) },
        ]
        for (place, step) in steps.enumerated() {
            step()
            let new = Menus(book: book, appName: "Tasks", arranged: arranged)
            #expect(read(menus.bar) == read(new.bar), "after step \(place)")
            #expect(menu("Clip", in: menus)?.items.first === split, "after step \(place)")
        }
        // The window menu and the help menu stay the ones the system was told of.
        #expect(told == 0)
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
