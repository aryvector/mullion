import AppKit
import Testing

@testable import Mullion

// SPEC section 15: "Each control has a budget, tested on every change." The ready-made tools of commands
// (CONTROLS, "Ready-made tools") and the book they read, each over 2,000 commands: more than an app has.
// Run alone: MULLION_BUDGETS=1 swift test --filter Budget

/// 2,000 commands in 20 groups; the first 208 have a key of their own.
@MainActor private func manyCommands() -> [Command] {
    let held: [Key.Held] = [
        .command, [.command, .shift], [.command, .option], [.command, .control], [.command, .option, .shift],
        [.command, .control, .shift], [.command, .control, .option], [.command, .control, .option, .shift],
    ]
    let letters = Array("abcdefghijklmnopqrstuvwxyz")
    return (0..<2000).map { number in
        let key =
            number < letters.count * held.count
            ? Key(letters[number % letters.count], held[number / letters.count]) : nil
        return Command("group\(number % 20).command\(number)", name: "Command number \(number)", key: key) {}
    }
}

@MainActor private func bookOfMany(_ sets: [ShortcutSet] = []) -> CommandBook {
    let commands = manyCommands()
    return CommandBook(shortcuts: Shortcuts(builtIn: sets, system: SystemKeys { [] })) { commands }
}

@MainActor private func surface(_ book: CommandBook, @Parts _ parts: () -> [any Part]) throws -> Surface {
    let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
    let surface = Surface(look: look, size: CGSize(width: 900, height: 700))
    surface.commands = book
    surface.history = History(.builtIn)
    surface.adopt(Column(parts).padding(.space6).build())
    surface.drawNow()
    return surface
}

@MainActor private func all<T: Node>(_ kind: T.Type, in node: Node) -> [T] {
    ((node as? T).map { [$0] } ?? []) + node.children.flatMap { all(kind, in: $0) }
}

@MainActor private func spent(_ work: () throws -> Void) rethrows -> Double {
    let started = Measure.threadNanoseconds()
    try work()
    return Double(Measure.threadNanoseconds() - started) / 1e6
}

/// The main thread, per frame, while playing or handling input: 4 ms median, 8.3 ms worst. Here a frame is one key
/// press. Code that is not optimised does not hold that over 2,000 commands; a debug build is held to two frames of
/// the 120 Hz screen, as a guard against getting slower.
private let press = Budget.Line(name: "", limit: 4, unit: "ms", worst: 8.3, guarded: 16.7)
/// An instant action: 0.05 s from the event to the result committed on screen, for every run, the first opening too.
private let instant = 50.0

private let conditions =
    "\(Budget.build), main-thread processor time to the last layer drawn; 2,000 commands in 20 groups, 208 of them "
    + "with a key; a surface of 900 by 700 points in no window"

extension Budgets {
    @Test(.enabled(if: Budget.on)) @MainActor func commandSearchOverTwoThousandCommands() throws {
        let surface = try surface(bookOfMany()) { Button("Other") {} }
        try Budget.hold(
            [
                Budget.Line(
                    name: "command search: opened over 2,000 commands, the first time and after", limit: instant,
                    unit: "ms", worst: instant),
                press.named("command search: one key press that filters 2,000 commands"),
                press.named("command search: one key press of a question that no name of 2,000 commands holds"),
            ],
            conditions: conditions + "; each of ten rounds opens it, types the ten characters of \"command 19\" "
                + "one at a time and closes it; the second line reads every press; the third the same for \"how 19 command\""
        ) {
            var (opened, pressed): ([Double], [[Double]]) = ([], [[], []])
            for _ in 0..<Budget.fewestRuns {
                for (line, typed) in ["command 19", "how 19 command"].enumerated() {
                    let open = spent {
                        surface.openSearch()
                        surface.drawNow()
                    }
                    if line == 0 { opened.append(open) }
                    let editor = try #require(surface.editor)
                    for letter in typed {
                        pressed[line].append(
                            spent {
                                editor.insertText(
                                    String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
                                surface.drawNow()
                            })
                    }
                    let search = try #require(surface.overlay as? CommandSearchNode, "command search is not open")
                    #expect(!search.found.isEmpty)
                    surface.keyPressed(.escape)
                    surface.drawNow()
                }
            }
            return [opened] + pressed
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func theBookAndTheMenuBarOverTwoThousandCommands() throws {
        let other = ShortcutSet("Other", keys: ["group1.command1": [Key("j", [.command, .control])]])
        let book = bookOfMany([other])
        let menus = Menus(book: book, appName: "Many")
        let surface = try surface(book) { Button("Other") {} }
        try Budget.hold(
            [
                Budget.Line(
                    name: "another shortcut set comes into use: 2,000 commands read again, the menu bar filled anew",
                    limit: 25, unit: "ms"),
                Budget.Line(name: "a key press finds its command among 2,000 and runs it", limit: 0.2, unit: "ms"),
            ],
            conditions: conditions + "; the menu bar is built and filled, and not shown"
        ) {
            var (read, pressed): ([Double], [Double]) = ([], [])
            for run in 0..<Budget.fewestRuns {
                read.append(spent { book.shortcuts.choose(run % 2 == 0 ? "Other" : nil) })
                pressed.append(spent { #expect(surface.keyPressed(Key("z", [.command, .control, .option, .shift]))) })
            }
            #expect(menus.bar.items.count > 20, "the menu bar holds no groups")
            return [read, pressed]
        }
    }

    // Lists that follow a selection, as "the last clip" does, change with a press: each change is part of that frame.
    @Test(.enabled(if: Budget.on)) @MainActor func oneChangedRowOfAListAmongTwoThousandCommands() throws {
        let (named, there) = (ListValue(["clip 0"]), ListValue(["clip 0"]))
        let commands = manyCommands()
        let book = CommandBook(shortcuts: Shortcuts(system: SystemKeys { [] })) {
            commands + Command.each(named) { name in Command("group1.last", name: "remove \(name)") {} }
                + Command.each(there) { name in Command("group2.\(name)", name: "go to \(name)") {} }
        }
        let menus = Menus(book: book, appName: "Many")
        let surface = try surface(book) {
            for number in 0..<300 { Button(command: "group\(number % 20).command\(number)") }
            Button(command: "group1.last")
        }
        try Budget.hold(
            [
                press.named("another name for one command of a list, among 2,000"),
                press.named("another command in a list, among 2,000"),
            ],
            conditions: conditions + "; the menu bar is built and not shown; the surface holds 301 buttons of commands"
        ) {
            let runs = 1...Budget.fewestRuns
            let renamed = runs.map { run in
                spent {
                    named.set(["clip \(run)"])
                    surface.drawNow()
                }
            }
            let other = runs.map { run in
                spent {
                    there.set(["clip \(run)"])
                    surface.drawNow()
                }
            }
            let titles = menus.bar.items.compactMap(\.submenu).flatMap(\.items).map(\.title)
            #expect(titles.contains("remove clip 10") && titles.contains("go to clip 10"))
            #expect(!titles.contains("go to clip 9"))
            return [renamed, other]
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func theAppsOwnMenuBarOverTwoThousandCommands() throws {
        let book = bookOfMany([ShortcutSet("Other", keys: ["group1.command1": [Key("j", [.command, .control])]])])
        let groups = book.groups
        let menus = Menus(
            book: book, appName: "Many",
            arranged: {
                (0..<10).map { menu in
                    BarMenu(
                        "Menu \(menu)", lines: [["\(groups[menu]).command1", "\(groups[menu]).command2"]],
                        submenus: [BarMenu("Some", lines: [["\(groups[menu + 10]).*"]])],
                        groups: groups.indices.filter { $0 % 10 == menu }.map { groups[$0] })
                }
            })
        try Budget.hold(
            [Budget.Line(name: "the app's own menu bar over 2,000 commands filled anew", limit: 50, unit: "ms")],
            conditions: conditions + "; 10 menus with submenus; the menu bar is built and filled, and not shown"
        ) {
            let filled = (0..<Budget.fewestRuns).map { run in
                spent { book.shortcuts.choose(run % 2 == 0 ? "Other" : nil) }
            }
            #expect(menus.bar.items.count == 13, "the menus of the app are not in the bar")
            return [filled]
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func theShortcutsEditorOverTwoThousandCommands() throws {
        try Budget.hold(
            [
                Budget.Line(
                    name: "shortcuts editor: built over 2,000 commands and first drawn", limit: instant, unit: "ms",
                    worst: instant),
                press.named("shortcuts editor: a key given to one command of 2,000"),
                press.named("shortcuts editor: one key press in its search over 2,000"),
            ],
            conditions: conditions + "; a new book, look and surface for each of ten rounds; the key is given "
                + "through the editor's own values, and the third line reads each of the five presses of \"numbe\""
        ) {
            var (built, given, searched): ([Double], [Double], [Double]) = ([], [], [])
            for run in 0..<Budget.fewestRuns {
                let book = bookOfMany()
                var shown: Surface?
                built.append(try spent { shown = try surface(book) { ShortcutsEditor() } })
                let surface = try #require(shown)
                let root = try #require(surface.root)
                let rows = try #require(all(RowsNode.self, in: root).first)
                surface.focus(rows)
                surface.keyPressed(.down)
                let field = try #require(all(KeyFieldNode.self, in: root).first)
                surface.focus(field)
                surface.keyPressed(.return)
                given.append(
                    spent {
                        surface.keyPressed(Key(Character(UnicodeScalar(UInt8(48 + run))), [.command, .control]))
                        surface.drawNow()
                    })
                #expect(book.shortcuts.active == "Yours", "the key was not taken")
                let search = try #require(all(SearchFieldNode.self, in: root).first)
                surface.focus(search)
                let editor = try #require(surface.editor)
                for letter in "numbe" {
                    searched.append(
                        spent {
                            editor.insertText(
                                String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
                            surface.drawNow()
                        })
                }
            }
            return [built, given, searched]
        }
    }

    @Test(.enabled(if: Budget.on)) @MainActor func theThemePicker() throws {
        try Budget.hold(
            [
                Budget.Line(name: "theme picker: built and first drawn", limit: 4, unit: "ms"),
                Budget.Line(name: "theme picker: another theme chosen in it and drawn", limit: 1, unit: "ms"),
            ],
            conditions: "\(Budget.build), main-thread processor time to the last layer drawn; the four themes of the "
                + "library; a new look and surface of 900 by 700 points in no window for each run"
        ) {
            var (built, chosen): ([Double], [Double]) = ([], [])
            for _ in 0..<Budget.fewestRuns {
                var shown: Surface?
                built.append(try spent { shown = try surface(bookOfFew()) { ThemePicker() } })
                let surface = try #require(shown)
                let rows = try #require(surface.root.flatMap { all(RowsNode.self, in: $0).first })
                surface.focus(rows)
                surface.keyPressed(.down)
                surface.drawNow()
                let before = surface.look.theme.name
                chosen.append(
                    spent {
                        surface.keyPressed(.down)
                        surface.drawNow()
                    })
                #expect(surface.look.theme.name != before, "no other theme was worn")
            }
            return [built, chosen]
        }
    }
}

@MainActor private func bookOfFew() -> CommandBook { CommandBook { [] } }
