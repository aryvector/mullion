import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Menu": "Use it for the list of what can be done here: on right-click, from a select, from a
// "more" button. Properties: items made from command ids (name, key, tick and on/off state come from the
// command), dividers, submenus. … Keys: arrows move, right opens a submenu, left closes it, typing jumps, return
// runs, escape closes. The command "open the menu for this" ... opens the right-click menu of the thing with
// focus. Pointer: a menu never opens under a moving pointer by itself, and closes on a click outside. Spoken:
// "menu, 5 items", then "lowercase, ticked, 2 of 5"."

@MainActor @Suite struct ContextMenus {
    let look: Look
    let lower = Value(true)
    let selected = Value<Int?>(nil)
    let tasks = ListValue(["write", "measure", "build"])

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private final class Ran {
        var ids: [String] = []
    }

    private func show(_ ran: Ran, @Parts _ parts: () -> [any Part]) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 400))
        surface.commands = CommandBook { [lower, selected] in
            [
                Command("text.rename", name: "Rename", key: .return) { ran.ids.append("rename") },
                Command("text.lower", name: "Lowercase", on: lower) { lower.value.toggle() },
                Command("text.remove", name: "Remove", key: .delete, when: selected.map { $0 != nil }) {
                    ran.ids.append("remove")
                },
                Command("move.top", name: "To the top") { ran.ids.append("top") },
                Command("move.end", name: "To the end") { ran.ids.append("end") },
            ]
        }
        surface.adopt(Column(parts).padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        return surface
    }

    private static let menu = Menu([
        "text.rename", "text.lower", .divider, .submenu("Move", ["move.top", "move.end"]), "text.remove",
        "no.such.command",
    ])

    /// The open menus, laid out.
    private func menus(_ surface: Surface) -> [MenuNode] {
        surface.layoutSubtreeIfNeeded()
        return (surface.overlay as? MenuStack)?.menus ?? []
    }

    private func find<T: Node>(_ kind: T.Type, in node: Node?) -> T? {
        guard let node else { return nil }
        return node as? T ?? node.children.lazy.compactMap { find(kind, in: $0) }.first
    }

    private func middle(of node: Node) -> CGPoint { CGPoint(x: node.frame.midX, y: node.frame.midY) }

    @Test func aRightClickOpensThePartsMenuWithTheCommandsNamesKeysAndTicks() throws {
        let surface = show(Ran()) { Text("a clip").menu(Self.menu) }
        let text = try #require(surface.root?.children.first)
        #expect(surface.overlay == nil)
        surface.menuAsked(at: middle(of: text))
        let menu = try #require(menus(surface).first)
        let items = menu.items
        // A command the app does not have is left out; a divider is no item.
        #expect(items.map(\.name) == ["Rename", "Lowercase", "Move", "Remove"])
        #expect(items.map(\.value) == ["1 of 4, return", "ticked, 2 of 4", "3 of 4", "4 of 4, delete"])
        #expect(items.map(\.isOff) == [false, false, false, true])
        guard case .menuItem(_, of: let name, _) = try #require(items.first).role else {
            Issue.record("no menu item")
            return
        }
        #expect(name == "Menu")
        // The menu opens at the pointer, inside the window.
        #expect(surface.bounds.contains(menu.frame) && menu.frame.minX >= text.frame.midX - 1)
    }

    @Test func arrowsMoveReturnRunsAndEscapeCloses() throws {
        let ran = Ran()
        let surface = show(ran) { Text("a clip").menu(Self.menu) }
        let text = try #require(surface.root?.children.first)
        surface.menuAsked(at: middle(of: text))
        #expect(surface.keyPressed(.down) && menus(surface).first?.highlighted == 0)
        #expect(surface.keyPressed(.return))
        #expect(ran.ids == ["rename"] && surface.overlay == nil)

        surface.menuAsked(at: middle(of: text))
        // Typing jumps to a name. A command that is off is passed over, and does not run.
        #expect(surface.keyPressed(Key("l")) && menus(surface).first?.highlighted == 1)
        #expect(surface.keyPressed(.return) && !lower.value && surface.overlay == nil)

        surface.menuAsked(at: middle(of: text))
        #expect(surface.keyPressed(.escape) && surface.overlay == nil)
        // While the menu is open no key reaches the commands behind it.
        surface.menuAsked(at: middle(of: text))
        #expect(surface.keyPressed(.delete) && ran.ids == ["rename"] && surface.overlay != nil)
    }

    // CONTROLS, "Menu": "It lists only what applies to the thing it was opened on." A submenu none of whose
    // commands the app has is no line, as a command the app does not have is none.
    /// How a menu goes: with a pick, by the pointer or by a key, by escape, or by a click beside it.
    enum Going: CaseIterable { case picked, keyed, escaped, beside }

    // The status line is what it was once the menu is gone. A line that the command wrote as it ran stands there, whatever
    // the menu said last, until the user goes on.
    @Test(arguments: Going.allCases) func theStatusLineIsItsOwnAgainWhenTheMenuIsGone(_ going: Going) throws {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 400))
        let own = Value("3 parts")
        surface.commands = CommandBook {
            [Command("part.name", name: "Rename part", hint: "Gives the part another name.") { own.value = "renamed" }]
        }
        surface.adopt(
            Column {
                Button("part") {}.hint("Opens the part.").menu(Menu(["part.name"]))
                Hint(own)
            }
            .padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        let hint = try #require(find(HintNode.self, in: surface.root))
        let button = try #require(find(ButtonNode.self, in: surface.root))
        let part = middle(of: button)
        // The button has the keyboard: it speaks as soon as nothing else does.
        surface.focus(button)
        func line() -> String {
            surface.layoutSubtreeIfNeeded()
            return hint.shown.name + ": " + hint.shown.line
        }
        surface.pointerMoved(to: part)
        #expect(line() == "part: Opens the part.")
        surface.menuAsked(at: part)
        let open = try #require(menus(surface).first)
        let row = CGPoint(x: open.frame.midX, y: open.frame.minY + open.row(0).midY)
        surface.pointerMoved(to: row)
        #expect(line() == "Rename part: Gives the part another name.")
        switch going {
        case .picked:
            surface.pointerDown(at: row)
            surface.pointerUp(at: row)
        case .keyed: surface.keyPressed(.return)
        case .escaped: surface.keyPressed(.escape)
        case .beside:
            let beside = CGPoint(x: 490, y: 390)
            surface.pointerDown(at: beside)
            surface.pointerUp(at: beside)
        }
        let ran = going == .picked || going == .keyed
        #expect(surface.overlay == nil && line() == (ran ? ": renamed" : "part: Opens the part."))
        #expect(line() == (ran ? ": renamed" : "part: Opens the part."), "it stays")
    }

    // Finding 199: "the app refuses and says why". The status line reads the row under the pointer, a grey one too, and the
    // lit row while the keys are used. No tooltip lies over a menu.
    @Test func theStatusLineSaysWhatARowDoesOrWhyItIsOff() throws {
        let surface = Surface(look: look, size: CGSize(width: 500, height: 400))
        let clips = Value(1)
        surface.commands = CommandBook {
            [
                Command("part.name", name: "Rename part", hint: "Gives the part another name.") {},
                Command(
                    "part.delete", name: "Delete part", hint: "Takes the part out.", offHint: "It is used in a clip.",
                    when: Value(false).map { $0 }
                ) {},
                Command("part.count", name: "Count") {}.hint { "It is in \(clips.value) clips." },
                Command("part.plain", name: "Plain") {},
            ]
        }
        let menu = Menu(["part.name", "part.delete", .divider, .submenu("More", ["part.count", "part.plain"])])
        surface.adopt(
            Column {
                Text("a part").hint("One part of the video.").menu(menu)
                Hint()
            }
            .padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        let hint = try #require(find(HintNode.self, in: surface.root))
        let part = middle(of: try #require(find(TextNode.self, in: surface.root)))
        func line() -> String {
            surface.layoutSubtreeIfNeeded()
            return hint.shown.name + ": " + hint.shown.line
        }
        surface.pointerMoved(to: part)
        #expect(line() == "a part: One part of the video.")
        surface.menuAsked(at: part)
        let open = try #require(menus(surface).first)
        func over(_ row: Int) -> CGPoint {
            CGPoint(x: open.frame.midX, y: open.frame.minY + open.row(row).midY)
        }
        surface.pointerMoved(to: over(1))
        #expect(line() == "Delete part: It is used in a clip." && open.highlighted == nil)
        surface.beats.fireAll()
        #expect(surface.tip == nil)
        #expect(open.items.map(\.hint) == ["Gives the part another name.", "It is used in a clip.", ""])
        surface.pointerMoved(to: over(0))
        #expect(line() == "Rename part: Gives the part another name.")

        // The keys go on from there, over the grey row, whatever the pointer rests on; what a block says is asked now.
        clips.value = 3
        surface.keyPressed(.down)
        surface.keyPressed(.right)
        #expect(menus(surface).count == 2 && line() == "Count: It is in 3 clips.")
        surface.keyPressed(.left)
        surface.keyPressed(.up)
        #expect(line() == "Rename part: Gives the part another name.")

        surface.keyPressed(.escape)
        surface.pointerMoved(to: part)
        #expect(surface.overlay == nil && line() == "a part: One part of the video.")
    }

    @Test func aSubmenuWithNothingInItIsNoLine() throws {
        let surface = show(Ran()) {
            Text("a clip").menu(
                Menu(["text.rename", .submenu("Send", ["no.such", .divider, .submenu("On", ["none.either"])])]))
        }
        surface.menuAsked(at: middle(of: try #require(surface.root?.children.first)))
        #expect(menus(surface).first?.items.map(\.name) == ["Rename"])
        #expect(surface.keyPressed(.end) && surface.keyPressed(.right) && menus(surface).count == 1)
        // A menu with no line at all takes the right arrow too.
        let empty = MenuNode([], named: "none", least: 0, highlighted: 0, choose: { _ in }, close: {})
        #expect(!empty.key(.right) && empty.highlighted == 0)
    }

    @Test func rightOpensASubmenuAndLeftClosesIt() throws {
        let ran = Ran()
        let surface = show(ran) { Text("a clip").menu(Self.menu) }
        let text = try #require(surface.root?.children.first)
        surface.menuAsked(at: middle(of: text))
        surface.keyPressed(Key("m"))
        #expect(menus(surface).first?.highlighted == 3 && menus(surface).count == 1)
        #expect(surface.keyPressed(.right) && menus(surface).count == 2)
        let (first, second) = (try #require(menus(surface).first), try #require(menus(surface).last))
        #expect(second.items.map(\.name) == ["To the top", "To the end"] && second.highlighted == 0)
        // Beside its row, and not over the menu it came from.
        #expect(!second.frame.intersects(first.frame.insetBy(dx: 1, dy: 1)) && surface.bounds.contains(second.frame))
        #expect(surface.keyPressed(.left) && menus(surface).count == 1 && surface.overlay != nil)
        // Return on the row opens it too; return inside runs and closes everything.
        #expect(surface.keyPressed(.return) && menus(surface).count == 2)
        #expect(surface.keyPressed(.down) && surface.keyPressed(.return))
        #expect(ran.ids == ["end"] && surface.overlay == nil)
    }

    @Test func aClickOnAnItemRunsItAndAClickOutsideCloses() throws {
        let ran = Ran()
        let surface = show(ran) { Text("a clip").menu(Self.menu) }
        let text = try #require(surface.root?.children.first)
        surface.menuAsked(at: middle(of: text))
        let menu = try #require(menus(surface).first)
        let row = menu.row(0).offsetBy(dx: menu.frame.minX, dy: menu.frame.minY)
        let point = CGPoint(x: row.midX, y: row.midY)
        surface.pointerDown(at: point)
        surface.pointerUp(at: point)
        #expect(ran.ids == ["rename"] && surface.overlay == nil)

        surface.menuAsked(at: middle(of: text))
        let outside = CGPoint(x: surface.bounds.maxX - 4, y: surface.bounds.maxY - 4)
        surface.pointerDown(at: outside)
        surface.pointerUp(at: outside)
        #expect(ran.ids == ["rename"] && surface.overlay == nil)
        // A click on a row with a submenu opens it.
        surface.menuAsked(at: middle(of: text))
        let again = try #require(menus(surface).first)
        let move = again.row(3).offsetBy(dx: again.frame.minX, dy: again.frame.minY)
        surface.pointerDown(at: CGPoint(x: move.midX, y: move.midY))
        surface.pointerUp(at: CGPoint(x: move.midX, y: move.midY))
        #expect(menus(surface).count == 2)
    }

    // "The command "open the menu for this" (the system's context-menu key, ⌃↩ unless changed) opens the
    // right-click menu of the thing with focus."
    @Test func theMenuKeyOpensTheMenuOfThePartWithTheFocus() throws {
        let surface = show(Ran()) {
            TickBox("done", on: Value(false)).menu(Self.menu)
            TickBox("other", on: Value(false))
        }
        // SPEC 7: "none of its own: the system's context-menu key, ⌃↩ unless the user changed it". The
        // command owns no key, and the window answers the system's call.
        #expect(surface.commands?.keys(of: Standard.menu) == [])
        #expect(!surface.keyPressed(Key.return.holding(.control)))
        surface.showContextMenuForSelection(nil)
        #expect(surface.overlay == nil)
        surface.keyPressed(.tab)
        surface.showContextMenuForSelection(nil)
        #expect(menus(surface).count == 1)
        surface.keyPressed(.escape)
        #expect(surface.commands?.run(Standard.menu, on: surface) == true && menus(surface).count == 1)
        surface.keyPressed(.escape)
        surface.keyPressed(.tab)
        // A part without a menu, in a page without one: the call does nothing.
        surface.showContextMenuForSelection(nil)
        #expect(surface.overlay == nil)
    }

    // CONTROLS, "Collections": "Right-click opens the menu for the selected rows, or for the row under the
    // pointer." By the keyboard it is the menu for the selected rows: the selection stays as it is.
    @Test func theMenuKeyOnAListIsAboutTheSelectedRows() throws {
        let many = ListValue((1...30).map { "task \($0)" })
        let chosen = Value<Int?>(1)
        let surface = show(Ran()) {
            List(many, selected: chosen, named: "Numbers", row: { Text($0) }).menu(Self.menu).height(.fixed(200))
        }
        let rows = try #require(surface.root?.children.first)
        surface.focus(find(RowsNode.self, in: rows) ?? rows)
        surface.showContextMenuForSelection(nil)
        let menu = try #require(menus(surface).first)
        // On the second row, which is the selected one, and not on the row in the middle of the list.
        #expect(chosen.value == 1 && abs(menu.frame.minY - (rows.frame.minY + 1.5 * look.theme[.sizeRow])) < 2)
    }

    // SPEC 7: "open the menu for this (the right-click menu of the focused thing)". Where there is no menu, asking
    // for one opens nothing and changes nothing: no row is selected that the next delete would remove.
    @Test func askingForAMenuWhereThereIsNoneSelectsNothing() throws {
        let surface = show(Ran()) {
            List(tasks, selected: selected, named: "Tasks", row: { Text($0) }).height(.fixed(200))
            Button("Beside") {}
        }
        let rows = try #require(find(RowsNode.self, in: surface.root))
        let second = CGPoint(x: rows.frame.midX, y: rows.frame.minY + 1.5 * look.theme[.sizeRow])
        surface.menuAsked(at: second)
        #expect(selected.value == nil && surface.focused !== rows && surface.overlay == nil)
        surface.focus(rows)
        #expect(!surface.menuAskedByKey())
        surface.showContextMenuForSelection(nil)
        #expect(selected.value == nil && surface.overlay == nil)
    }

    // CONTROLS, "Collections": "Right-click opens the menu for the selected rows, or for the row under the
    // pointer." By the keyboard there is no pointer: with nothing selected the menu opens and no row is selected.
    @Test func theMenuKeyWithNothingSelectedOpensTheMenuAndSelectsNoRow() throws {
        let surface = show(Ran()) {
            List(tasks, selected: selected, named: "Tasks", row: { Text($0) }).menu(Self.menu)
        }
        let rows = try #require(find(RowsNode.self, in: surface.root))
        surface.focus(rows)
        #expect(surface.menuAskedByKey())
        #expect(selected.value == nil)
        // "It lists only what applies": the command for a selected row is off.
        #expect(try #require(menus(surface).first).items.last?.isOff == true)
        // The keyboard is on a row that a command-click took out of the selection: the menu is about that row.
        surface.closeOverlay()
        rows.pick(2, [])
        rows.select(IndexSet(), lead: 2)
        #expect(selected.value == nil && surface.menuAskedByKey() && selected.value == 2)
    }

    // The same, by the keyboard, with the selected row scrolled out of view: the menu is still about it, and not
    // about the row that now lies where the menu opens.
    @Test func theMenuKeyKeepsASelectedRowThatIsOutOfView() throws {
        let many = ListValue((1...30).map { "task \($0)" })
        let chosen = Value<Int?>(1)
        let surface = show(Ran()) {
            List(many, selected: chosen, named: "Numbers", row: { Text($0) }).menu(Self.menu).height(.fixed(200))
        }
        let rows = try #require(find(RowsNode.self, in: surface.root))
        surface.focus(rows)
        #expect(rows.scroll(by: CGSize(width: 0, height: -300), phase: .changed, momentum: false))
        surface.layoutSubtreeIfNeeded()
        #expect(!rows.items.contains { $0.name == "task 2" })
        #expect(surface.menuAskedByKey() && chosen.value == 1 && !menus(surface).isEmpty)
    }

    // CONTROLS, "Menu": "It lists only what applies to the thing it was opened on": the row under the pointer is
    // selected first.
    @Test func aRightClickOnARowSelectsItAndOpensTheListsMenu() throws {
        let ran = Ran()
        let surface = show(ran) {
            List(tasks, selected: selected, named: "Tasks", row: { Text($0) }).menu(Self.menu).height(.fixed(200))
        }
        let list = try #require(surface.root?.children.first)
        surface.menuAsked(at: CGPoint(x: list.frame.midX, y: list.frame.minY + 1.5 * look.theme[.sizeRow]))
        #expect(selected.value == 1)
        let menu = try #require(menus(surface).first)
        #expect(menu.items.last?.isOff == false)
        surface.keyPressed(.up)
        #expect(surface.keyPressed(.return) && ran.ids == ["remove"])
    }

    // CONTROLS, "Collections": "Right-click opens the menu for the selected rows, or for the row under the
    // pointer." On one of several selected rows they all stay selected; on another row, that row alone is.
    @Test func aRightClickOnOneOfSeveralSelectedRowsKeepsThemSelected() throws {
        let several = Value(IndexSet([0, 1]))
        let surface = show(Ran()) {
            List(tasks, selected: several, named: "Tasks", row: { Text($0) }).menu(Self.menu).height(.fixed(200))
        }
        let list = try #require(surface.root?.children.first)
        let row = look.theme[.sizeRow]
        try #require(tasks.rows.count >= 3)
        surface.menuAsked(at: CGPoint(x: list.frame.midX, y: list.frame.minY + 1.5 * row))
        #expect(several.value == IndexSet([0, 1]) && !menus(surface).isEmpty)
        surface.closeOverlay()
        surface.menuAsked(at: CGPoint(x: list.frame.midX, y: list.frame.minY + 2.5 * row))
        #expect(several.value == IndexSet(integer: 2) && !menus(surface).isEmpty)
    }

    @Test func aButtonOpensItsMenuUnderItself() throws {
        let ran = Ran()
        let surface = show(ran) { Button("More", icon: .more, menu: Self.menu) }
        let button = try #require(find(ButtonNode.self, in: surface.root))
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.space))
        let menu = try #require(menus(surface).first)
        #expect(menu.frame.minY >= button.frame.maxY - 1)
        guard case .menuButton(open: true) = try #require(button.items.first).role else {
            Issue.record("a button with a menu is not a menu button that is open")
            return
        }
        #expect(surface.keyPressed(.down) && surface.keyPressed(.return) && ran.ids == ["rename"])
    }

    // A line whose command says what it would do now (`Command.menuName`) reads as in the menu bar: asked as the menu opens and
    // at no other time, in a menu inside it too, and the command's name where the block says nothing.
    @Test func aLineOfAButtonsMenuSaysWhatItsCommandWouldDoNow() throws {
        var (now, asked) = ("Auto, now half size", 0)
        let surface = show(Ran()) {
            Button("Preview", menu: Menu(["size.auto", .submenu("More", ["size.auto"]), "text.rename"]))
        }
        surface.commands = CommandBook {
            [
                Command("size.auto", name: "Auto") {}
                    .menuName {
                        asked += 1
                        return now
                    },
                Command("text.rename", name: "Rename") {},
            ]
        }
        surface.keyPressed(.tab)
        func names() throws -> [String] {
            #expect(surface.keyPressed(.space))
            let open = try #require(menus(surface).first).items.map(\.name)
            #expect(surface.keyPressed(.down) && surface.keyPressed(.down) && surface.keyPressed(.right))
            let inside = try #require(menus(surface).last).items.map(\.name)
            surface.closeOverlay()
            return open + inside
        }
        #expect(asked == 0)
        #expect(try names() == ["Auto, now half size", "More", "Rename", "Auto, now half size"])
        #expect(asked == 2)
        now = "Auto, now full size"
        #expect(try names() == ["Auto, now full size", "More", "Rename", "Auto, now full size"])
        now = ""
        #expect(try names() == ["Auto", "More", "Rename", "Auto"])
        #expect(surface.commands?.find("size.auto")?.name == "Auto")
    }

    // CONTROLS, "Layout menu": "the menu closes from the same button". A menu with more lines than the window
    // has room for under its button scrolls in that room: it never lies over the button it came from.
    @Test func aMenuTooTallForTheRoomUnderItsButtonLeavesTheButtonFree() throws {
        let many = Menu((0..<40).map { _ in Menu.Item.command("text.rename") })
        let surface = show(Ran()) { Button("Clip", menu: many) }
        let button = try #require(find(ButtonNode.self, in: surface.root))
        let middle = CGPoint(x: button.frame.midX, y: button.frame.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        surface.layoutSubtreeIfNeeded()
        let menu = try #require(find(MenuNode.self, in: surface.overlay))
        // The menu's top line lies on the button's bottom line.
        let top = button.frame.maxY - look.theme[.lineThin]
        #expect(menu.frame.minY >= top && menu.frame.maxY <= surface.bounds.maxY)
        #expect(menu.frame.height >= 4 * look.theme[.sizeRow])
        // Its last line is below what shows, and the end key brings it into the menu.
        let inside = CGRect(origin: .zero, size: menu.frame.size)
        #expect(!inside.intersects(menu.row(39)))
        #expect(surface.keyPressed(.end) && menu.highlighted == 39)
        #expect(inside.contains(menu.row(39)) && !inside.intersects(menu.row(0)))
        // The button is free, so a second press on it closes the menu.
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(surface.overlay == nil)
    }

    // A control says what it does: a menu button with no picture has the arrow of a menu.
    @Test func aMenuButtonWithoutAPictureHasRoomForItsArrow() throws {
        let surface = show(Ran()) {
            Button("Clip", menu: Self.menu)
            Button("Clip") {}
        }
        func all(_ node: Node) -> [ButtonNode] {
            ((node as? ButtonNode).map { [$0] } ?? []) + node.children.flatMap(all)
        }
        let buttons = try #require(surface.root.map(all))
        try #require(buttons.count == 2)
        let arrow = look.theme[.space3] + look.theme[.sizeIcon]
        #expect(abs(buttons[0].frame.width - buttons[1].frame.width - arrow) < 0.01)
        guard case .menuButton(open: false) = try #require(buttons[0].items.first).role else {
            Issue.record("a button with a menu is not a menu button")
            return
        }
    }

    // docs/controls.md: "`preset.*`, every command whose id begins with "preset." as the menu opens, but those the menu names
    // in full." Finding 98: the user's own presets at the end of "+ effect".
    @Test func aMenuHasALineForEachRowOfAListAsItOpens() throws {
        let presets = ListValue(["warm"])
        var ran: [String] = []
        let surface = Surface(look: look, size: CGSize(width: 500, height: 400))
        surface.commands = CommandBook {
            [Command("preset.save", name: "Save") {}, Command("effect.blur", name: "Blur") {}]
                + Command.each(presets) { name in Command("preset.\(name)", name: name) { ran.append(name) } }
        }
        let menu = Menu([
            .divider, "effect.blur", .divider, "gone", .divider, "preset.*", .divider,
            .submenu("Manage", ["preset.save", .divider, "gone.*"]), .divider, "gone.*",
        ])
        surface.adopt(Column { Button("Add", icon: .add, menu: menu) }.padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        func lines() throws -> [String] {
            let button = try #require(find(ButtonNode.self, in: surface.root))
            button.openMenu()
            return try #require(menus(surface).first).rows.map { $0.isDivider ? "-" : $0.name }
        }
        #expect(try lines() == ["Blur", "-", "warm", "-", "Manage"])
        // A preset that came and one that went, with the button as it was.
        surface.closeOverlay()
        presets.set(["cold", "old film"])
        #expect(try lines() == ["Blur", "-", "cold", "old film", "-", "Manage"])
        surface.keyPressed(.down)
        surface.keyPressed(.down)
        surface.keyPressed(.return)
        #expect(ran == ["cold"] && surface.overlay == nil)
        presets.set([])
        #expect(try lines() == ["Blur", "-", "Manage"])
        // The menu inside it has no line for what is not there either.
        surface.keyPressed(.end)
        surface.keyPressed(.right)
        #expect(try #require(menus(surface).last).rows.map(\.name) == ["Save"])
        // A menu without a line does not open, by a press nor by a right click.
        surface.closeOverlay()
        surface.adopt(
            Column {
                Button("More", icon: .more, menu: Menu(["gone", .divider, .submenu("Move", ["gone.*"])]))
                Text("a clip").menu(Menu(["gone"]))
            }.padding(.space6).build())
        surface.layoutSubtreeIfNeeded()
        for part in try #require(surface.root).children {
            surface.pointerDown(at: middle(of: part))
            surface.pointerUp(at: middle(of: part))
            surface.menuAsked(at: middle(of: part))
            #expect(surface.overlay == nil)
        }
    }
}
