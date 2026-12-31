import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Shortcuts editor": "A table of every command: group, name, keys (up to two). A search field that
// finds a command by name or by key, such as `⌘K`. A key field per key. A select for the shortcut set. A clash
// is shown on both rows with the other command's name. "Reset this key" per row, "reset all" for the set. Sets
// are text files of id and key; they can be exported and imported."

@MainActor @Suite struct ShortcutsEditors {
    let look: Look
    /// The system keeps ⌘space here, whatever this Mac's own settings say.
    static let system = SystemKeys { [Key.space.holding(.command)] }

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    @MainActor struct Shown {
        let surface: Surface
        let editor: ShortcutsEditorNode
        let book: CommandBook
        var shortcuts: Shortcuts { book.shortcuts }
    }

    private static func commands() -> [Command] {
        [
            Command("clip.split", name: "Split clip", key: .command("k")) {},
            Command("clip.slip", name: "Slip clip", key: Key("y"), keys: [.command("y")]) {},
            Command("clip.trim", name: "Trim clip", key: Key("t")) {},
            Command("clip.join", name: "Join clips") {},
            Command("file.export", name: "Export", key: .command("e")) {},
        ] + Standard.commands.map(\.id).map(Command.remove)
    }

    private func show(
        _ builtIn: [ShortcutSet] = [], active: String? = nil, of commands: [Command] = Self.commands()
    ) throws -> Shown {
        let shortcuts = Shortcuts(builtIn: builtIn, active: active, system: Self.system)
        let book = CommandBook(shortcuts: shortcuts) { commands }
        let surface = Surface(look: look, size: CGSize(width: 900, height: 500))
        surface.commands = book
        let root = Column { ShortcutsEditor() }.padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        return Shown(surface: surface, editor: try #require(all(ShortcutsEditorNode.self, in: root).first), book: book)
    }

    private func all<T: Node>(_ kind: T.Type, in node: Node) -> [T] {
        ((node as? T).map { [$0] } ?? []) + node.children.flatMap { all(kind, in: $0) }
    }

    /// What the rows hold: name and keys.
    private func rows(_ shown: Shown) -> [String] {
        shown.surface.layoutSubtreeIfNeeded()
        return shown.editor.lines.rows.map { ([$0.name] + $0.keys.map(\.signs)).joined(separator: " ") }
    }

    private func click(_ node: Node, in surface: Surface) {
        let point = CGPoint(x: node.frame.midX, y: node.frame.midY)
        surface.pointerDown(at: point, clicks: 1)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
    }

    private func button(_ name: String, _ shown: Shown) throws -> ButtonNode {
        shown.surface.layoutSubtreeIfNeeded()
        return try #require(all(ButtonNode.self, in: shown.editor).first { $0.items.first?.name == name })
    }

    /// Selects the row of a command with a click on its name.
    private func select(_ name: String, _ shown: Shown) throws {
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        let place = try #require(shown.editor.lines.rows.firstIndex { $0.name == name })
        let box = try #require(table.columns.box(of: 1))
        let point = CGPoint(
            x: table.frame.minX + box.start + box.width / 2,
            y: table.rows.frame.minY + (Double(place) + 0.5) * look.theme[.sizeRow] - table.rows.offset)
        shown.surface.pointerDown(at: point, clicks: 1)
        shown.surface.pointerUp(at: point)
        shown.surface.layoutSubtreeIfNeeded()
    }

    private func fields(_ shown: Shown) -> [KeyFieldNode] {
        shown.surface.layoutSubtreeIfNeeded()
        return all(KeyFieldNode.self, in: shown.editor)
    }

    /// Records a key in the first or the second key field of the selected command.
    private func record(_ key: Key, field place: Int = 0, _ shown: Shown) throws {
        let field = try #require(fields(shown).dropFirst(place).first)
        shown.surface.focus(field)
        shown.surface.keyPressed(.return)
        shown.surface.keyPressed(key)
        shown.surface.layoutSubtreeIfNeeded()
    }

    private func type(_ text: String, into shown: Shown) throws {
        let search = try #require(all(SearchFieldNode.self, in: shown.editor).first)
        shown.surface.focus(search)
        let editor = try #require(shown.surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        shown.surface.layoutSubtreeIfNeeded()
    }

    @Test func itIsATableOfEveryCommandWithItsGroupItsNameAndUpToTwoKeys() throws {
        let shown = try show()
        #expect(rows(shown) == ["Split clip ⌘K", "Slip clip Y ⌘Y", "Trim clip T", "Join clips", "Export ⌘E"])
        #expect(shown.editor.lines.rows.map(\.group) == ["clip", "clip", "clip", "clip", "File"])
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        #expect(table.head.items.map(\.name) == ["Group", "Command", "Key", "Second key", "Clashes with"])
        // CONTROLS, "Key chip": "Spoken: the key in words: "command S"."
        #expect(
            table.rows.items.map(\.name) == [
                "clip, Split clip, command K", "clip, Slip clip, Y, command Y", "clip, Trim clip, T",
                "clip, Join clips", "File, Export, command E",
            ])
        // The table is as tall as its five rows and its heading.
        #expect(table.frame.height > 5 * look.theme[.sizeRow])
    }

    // CONTROLS, "Table": "click a heading to sort". Sorted by group, the groups stand as a reader orders
    // words: a capital does not put "File" before "clip".
    @Test func sortedByGroupTheGroupsStandAsAReaderOrdersWords() throws {
        let shown = try show()
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        table.head.items[0].press?()
        shown.surface.layoutSubtreeIfNeeded()
        #expect(table.head.items[0].value == "sorted ascending")
        // CONTROLS, "Key chip": "Spoken: the key in words".
        #expect(table.rows.items.map(\.name).last == "File, Export, command E")
    }

    // The interface says what the pointer will do next. CONTROLS, "True of every control": "It has a tooltip if it
    // has a hint: name, key, one line." Each button, the select of the set and the two key fields have a line for the
    // status bar and the tooltip.
    @Test func everyControlOfTheEditorSaysWhatItDoes() throws {
        let shown = try show()
        let controls: [Node] =
            all(ButtonNode.self, in: shown.editor) + all(SelectNode.self, in: shown.editor)
            + all(KeyFieldNode.self, in: shown.editor) + all(SwitchNode.self, in: shown.editor)
            + all(EntryNode.self, in: shown.editor)
        #expect(controls.count == 10)
        #expect(controls.allSatisfy { !$0.hintLine.isEmpty })
    }

    // The other button on a command: its row is selected, and the menu goes to its key or puts its first keys back.
    @Test func theMenuOfACommandGoesToItsKeyAndPutsItsFirstKeysBack() throws {
        let shown = try show()
        func open(_ place: Int) throws -> MenuNode {
            let rows = try #require(all(TableNode.self, in: shown.editor).first).rows
            shown.surface.menuAsked(
                at: CGPoint(x: rows.frame.midX, y: rows.frame.minY + (Double(place) + 0.5) * look.theme[.sizeRow]))
            shown.surface.layoutSubtreeIfNeeded()
            return try #require((shown.surface.overlay as? MenuStack)?.menus.first)
        }
        let menu = try open(0)
        #expect(menu.items.map(\.name) == ["Change shortcut", "Reset this key"])
        #expect(menu.items.map(\.isOff) == [false, true], "no key of it was changed")
        menu.items[0].press?()
        #expect(shown.surface.focused is KeyFieldNode)
    }

    // SPEC 7: "A command added later … appears in the menu bar, command search and the shortcuts editor at
    // once." Here the editor and command search, each while it shows.
    @Test func aCommandAddedLaterIsListedAtOnceInTheEditorAndInCommandSearch() throws {
        let more = ListValue<String>([])
        let shortcuts = Shortcuts(builtIn: [], active: nil, system: Self.system)
        let book = CommandBook(shortcuts: shortcuts) {
            Self.commands() + Command.each(more) { name in Command("more.\(name)", name: name) {} }
        }
        let surface = Surface(look: look, size: CGSize(width: 900, height: 500))
        surface.commands = book
        let root = Column { ShortcutsEditor() }.padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let editor = try #require(all(ShortcutsEditorNode.self, in: root).first)
        #expect(!editor.lines.rows.contains { $0.name == "Zoom out" })
        more.append("Zoom out")
        surface.layoutSubtreeIfNeeded()
        #expect(editor.lines.rows.contains { $0.name == "Zoom out" })
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        let search = try #require(surface.overlay as? CommandSearchNode)
        #expect(search.found.contains { $0.name == "Zoom out" } && !search.found.contains { $0.name == "Zoom in" })
        more.append("Zoom in")
        surface.layoutSubtreeIfNeeded()
        #expect(search.found.contains { $0.name == "Zoom in" })
    }

    // SPEC 5: "Then the window refuses to shrink further": it is held to what its parts need, and a search without a
    // match, which the empty table repeats, needs no more than a short one.
    @Test func aLongSearchWithoutAMatchNeedsNoWiderWindow() throws {
        let shown = try show()
        let before = shown.surface.request().least
        try type(String(repeating: "zq", count: 750), into: shown)
        #expect(rows(shown).isEmpty && shown.surface.request().least.width == before.width)
    }

    @Test func theSearchFieldFindsACommandByNameOrByKey() throws {
        let shown = try show()
        try type("clip", into: shown)
        #expect(rows(shown) == ["Split clip ⌘K", "Slip clip Y ⌘Y", "Trim clip T", "Join clips"])
        #expect(shown.surface.said == "4 results")
        try type("s", into: shown)
        #expect(rows(shown) == ["Join clips"])
        // Where nothing is found the table says so, and is no blank box.
        try type("zz", into: shown)
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        #expect(
            rows(shown).isEmpty
                && all(TextNode.self, in: table).contains { $0.written == "No commands match “clipszz”" })
        shown.surface.keyPressed(.escape)
        #expect(shown.surface.editor?.string == "" && rows(shown).count == 5)
        // By key, written as it shows: "⌘K". A key name without its signs finds every key of that name.
        try type("⌘k", into: shown)
        #expect(rows(shown) == ["Split clip ⌘K"])
        shown.surface.keyPressed(.escape)
        try type("y", into: shown)
        #expect(rows(shown) == ["Slip clip Y ⌘Y"])
        shown.surface.keyPressed(.escape)
        try type("⌘", into: shown)
        #expect(rows(shown) == ["Split clip ⌘K", "Slip clip Y ⌘Y", "Export ⌘E"])
        // Letters that stand apart in a name find nothing here: "sc" is in no name side by side.
        shown.surface.keyPressed(.escape)
        try type("sc", into: shown)
        #expect(rows(shown).isEmpty)
        // "Empty: an empty state (see Messages)": what is missing in bold, what to do, and the button that
        // does it, in the dashed outline.
        let empty = try #require(all(EmptyStateNode.self, in: shown.editor).first)
        let texts = all(TextNode.self, in: empty).filter { !($0.parent is ButtonNode) }
        #expect(texts.map(\.written) == ["No commands match “sc”", "Try another name or another key."])
        #expect(texts.map(\.bold) == [true, false])
        click(try button("Clear the search", shown), in: shown.surface)
        #expect(rows(shown).count == 5 && all(EmptyStateNode.self, in: shown.editor).isEmpty)
    }

    @Test func theSelectNamesEverySetAndChoosingOneGivesEveryRowItsKeys() throws {
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("s")], "clip.join": [Key("j"), .command("j")]])
        let shown = try show([left])
        let select = try #require(all(SelectNode.self, in: shown.editor).first)
        #expect(select.resting == "default" && select.items.first?.name == "Shortcut set")
        shown.surface.focus(select)
        shown.surface.keyPressed(.space)
        shown.surface.keyPressed(.down)
        shown.surface.keyPressed(.return)
        #expect(shown.shortcuts.active == "Left hand")
        #expect(rows(shown) == ["Split clip S", "Slip clip Y ⌘Y", "Trim clip T", "Join clips J ⌘J", "Export ⌘E"])
        #expect(all(SelectNode.self, in: shown.editor).first?.resting == "left hand")
        // A set that came into use elsewhere shows here too.
        shown.shortcuts.choose(nil)
        #expect(
            rows(shown).first == "Split clip ⌘K" && all(SelectNode.self, in: shown.editor).first?.resting == "default")
    }

    @Test func theSelectedCommandHasAKeyFieldPerKeyAndANewKeyGoesIntoACopyNamedYours() throws {
        let shown = try show()
        // With no command selected the fields are there, and off: nothing moves when one is selected.
        let before = fields(shown).map(\.frame)
        #expect(before.count == 2 && fields(shown).allSatisfy { !$0.takesFocus })
        try select("Trim clip", shown)
        #expect(fields(shown).map(\.frame) == before)
        #expect(fields(shown).map(\.resting) == ["T", "none"])
        #expect(
            fields(shown).compactMap(\.items.first?.name) == [
                "Key for Trim clip", "Second key for Trim clip",
            ])
        try record(Key("r", [.command, .shift]), field: 1, shown)
        #expect(shown.book.keys(of: "clip.trim") == [Key("t"), Key("r", [.command, .shift])])
        #expect(rows(shown)[2] == "Trim clip T ⇧⌘R")
        // Changing a key in a built-in set makes a copy: the select names it, and it is the set in use.
        #expect(shown.shortcuts.active == "Yours" && shown.shortcuts.own.map(\.name) == ["Yours"])
        #expect(all(SelectNode.self, in: shown.editor).first?.resting == "yours")
        // The field that recorded keeps the keyboard, and the row stays selected.
        #expect(shown.surface.focused === fields(shown)[1] && fields(shown).map(\.resting) == ["T", "⇧⌘R"])
        // Delete removes a key: the second key is then the first.
        shown.surface.focus(fields(shown)[0])
        shown.surface.keyPressed(.delete)
        #expect(shown.book.keys(of: "clip.trim") == [Key("r", [.command, .shift])])
        #expect(fields(shown).map(\.resting) == ["⇧⌘R", "none"])
    }

    @Test func aKeyOfAnotherCommandIsTakenOverOnlyWhenAskedAndAKeyOfMacOSIsRefused() throws {
        let shown = try show()
        try select("Join clips", shown)
        try record(.command("k"), shown)
        // Nothing changed yet: the field names the command that has the key.
        #expect(shown.book.keys(of: "clip.join").isEmpty && shown.shortcuts.active == nil)
        #expect(fields(shown)[0].items.dropFirst().first?.name == "⌘K is the key for Split clip.")
        shown.surface.keyPressed(.return)
        #expect(shown.book.keys(of: "clip.join") == [.command("k")] && shown.book.keys(of: "clip.split").isEmpty)
        #expect(rows(shown)[0] == "Split clip" && rows(shown)[3] == "Join clips ⌘K")
        // The key the command has itself is no clash.
        try record(.command("k"), field: 1, shown)
        #expect(fields(shown)[1].items.count == 1)
        try record(Key.space.holding(.command), shown)
        #expect(fields(shown)[0].problem == "macOS keeps ⌘space for itself. Choose another key.")
        #expect(shown.book.keys(of: "clip.join") == [.command("k")])
    }

    // SPEC 10 cuts a text that does not fit: here the name of a command is cut last. The other columns give it what they do
    // not need, that of the clashes first, and no more than the name takes.
    @Test func theNameOfACommandHasTheRoomTheOtherColumnsDoNotNeed() throws {
        let theme = look.theme
        let target = theme[.sizeTarget]
        func wide(_ text: String) -> Double {
            look.fonts.width(of: text, family: theme[.fontMono], size: theme[.textBody], bold: false)
                + 2 * theme[RowNode.inset]
        }
        func widths(named name: String, _ set: ShortcutSet? = nil) throws -> [Double] {
            let commands = Self.commands() + [Command("a", name: name) {}]
            let shown = try show(set.map { [$0] } ?? [], active: set?.name, of: commands)
            let columns = try #require(all(TableNode.self, in: shown.editor).first).columns
            #expect(columns.total == columns.room)
            return (0..<5).map(columns.width)
        }
        // With room for every name the columns are as they were.
        let before = try widths(named: "Short")
        #expect([before[0], before[2], before[3], before[4]] == [5, 4, 5, 7].map { $0 * target })
        // A long group is whole where the names leave room for it.
        let group = "Pictures and their colours"
        let grouped = try show(of: Self.commands() + [Command("a", name: "Short", group: group) {}])
        let first = try #require(all(TableNode.self, in: grouped.editor).first).columns
        #expect(before[0] < wide(group) && abs(first.width(of: 0) - wide(group)) < 0.01)
        // A name a little too long takes its room from the clashes alone: none is there.
        var long = "n"
        while wide(long) <= before[1] { long += "n" }
        let some = try widths(named: long)
        #expect(abs(some[1] - wide(long)) < 0.01, "\(some), and \(before) before")
        #expect(some[4] < before[4] && some[0] == before[0] && some[3] == before[3])
        // One that is cut in any case has all that the others do not need.
        let longest = String(repeating: "n", count: 200)
        let cut = try widths(named: longest)
        // The column of the clashes has nothing to say: it is gone, and the name has its room.
        #expect(cut[4] == 0 && cut[3] == wide("second key") && cut[2] < before[2] && cut[2] >= wide("key"))
        #expect(cut[0] < before[0] && cut[0] >= wide("clip"))
        // While two commands clash, that column keeps its width.
        let both = ShortcutSet("Both", keys: ["clip.trim": [.command("k")], "clip.split": [.command("k")]])
        #expect(try widths(named: longest, both)[4] == before[4])
    }

    // It comes back with the first clash, and where the user asks for it.
    @Test func theColumnOfTheClashesComesBackWhenThereIsOne() throws {
        let both = ShortcutSet("Both", keys: ["clip.trim": [.command("k")], "clip.split": [.command("k")]])
        let commands = Self.commands() + [Command("a", name: String(repeating: "n", count: 200)) {}]
        let shown = try show([both], active: "Both", of: commands)
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        #expect(table.columns.shown == [0, 1, 2, 3, 4])
        #expect(table.rows.items.first?.name == "clip, Split clip, command K, Trim clip")
        try select("Trim clip", shown)
        try record(Key("t"), shown)
        shown.surface.drawNow()
        #expect(table.columns.shown == [0, 1, 2, 3] && table.columns.boxes.count == 4)
        #expect(table.columns.total == table.columns.room)
        #expect(try #require(shown.surface.stale()).isEmpty)
        table.columns.toggle(4)
        shown.surface.drawNow()
        #expect(table.columns.shown == [0, 1, 2, 3, 4] && table.columns.width(of: 4) == 7 * look.theme[.sizeTarget])
    }

    // Over 2,000 commands a key is given in 4 ms (`CommandBudgetTests`): only what it changes is worked out and made anew.
    @Test func aKeyThatIsGivenChangesTheRowsItIsAboutAlone() throws {
        var asked = 0
        let book = CommandBook(shortcuts: Shortcuts(system: Self.system)) {
            asked += 1
            return Self.commands()
        }
        let surface = Surface(look: look, size: CGSize(width: 900, height: 500))
        surface.commands = book
        let root = Column { ShortcutsEditor() }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        let shown = Shown(
            surface: surface, editor: try #require(all(ShortcutsEditorNode.self, in: root).first), book: book)
        let before = asked
        var told: [ListChange] = []
        let watch = shown.editor.lines.watch { told.append($0) }
        try select("Join clips", shown)
        // The key of another command, taken over with return: that one loses it.
        try record(Key("t"), shown)
        surface.keyPressed(.return)
        withExtendedLifetime(watch) {}
        #expect(rows(shown) == ["Split clip ⌘K", "Slip clip Y ⌘Y", "Trim clip", "Join clips T", "Export ⌘E"])
        #expect(told == [.replaced(2), .replaced(3)] && asked == before)
        #expect(book.command(for: Key("t"))?.name == "Join clips")
    }

    // So does one that begins on the open page, with a set that is chosen there. The titles move with the columns.
    @Test func aClashThatBeginsOnTheOpenPageBringsItsColumn() throws {
        let both = ShortcutSet("Both", keys: ["clip.trim": [.command("k")], "clip.split": [.command("k")]])
        let commands = Self.commands() + [Command("a", name: String(repeating: "n", count: 200)) {}]
        let shown = try show([both], of: commands)
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        #expect(table.columns.shown == [0, 1, 2, 3])
        for name in ["Both", nil, "Both"] {
            shown.book.shortcuts.choose(name)
            shown.surface.drawNow()
            #expect(table.columns.boxes.count == (name == nil ? 4 : 5), "\(name ?? "the commands' own keys")")
            #expect(try #require(shown.surface.stale()).isEmpty)
        }
        #expect(table.columns.width(of: 4) > 0)
        #expect(table.rows.items.first?.name == "clip, Split clip, command K, Trim clip")
    }

    @Test func aClashShowsOnBothRowsWithTheOtherCommandsName() throws {
        let both = ShortcutSet("Both", keys: ["clip.trim": [.command("k")], "clip.split": [.command("k")]])
        let shown = try show([both], active: "Both")
        #expect(shown.editor.lines.rows.map(\.clash) == ["Trim clip", "", "Split clip", "", ""])
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        #expect(table.rows.items.first?.name == "clip, Split clip, command K, Trim clip")
        // Giving one of them another key ends it on both rows.
        try select("Trim clip", shown)
        try record(Key("t"), shown)
        #expect(shown.editor.lines.rows.map(\.clash) == ["", "", "", "", ""])
    }

    /// Commands of the window and of two panels.
    private static func inPanels(_ more: [Command] = []) -> [Command] {
        [
            Command("file.save", name: "Save", key: .command("s")) {},
            Command("clip.snap", name: "Snap", panel: "timeline") {},
            Command("clip.cut", name: "Cut clip", key: Key("k"), panel: "timeline") {},
            Command("stage.play", name: "Play", key: Key("k"), panel: "stage") {},
        ] + more + Standard.commands.map(\.id).map(Command.remove)
    }

    // SPEC 7: "two panels and the window may each have a command on one key: a clash is two commands on one key
    // in the same place." A panel's command is given a key of the window's or of another panel's with no
    // question, and both keep it.
    @Test func aPanelsCommandSharesAKeyWithTheWindowAndWithAnotherPanel() throws {
        let shown = try show(of: Self.inPanels())
        try select("Snap", shown)
        try record(.command("s"), shown)
        #expect(shown.book.keys(of: "clip.snap") == [.command("s")])
        #expect(shown.book.keys(of: "file.save") == [.command("s")])
        try select("Save", shown)
        try record(Key("k"), shown)
        #expect(shown.book.keys(of: "file.save") == [Key("k")])
        #expect(shown.book.keys(of: "clip.cut") == [Key("k")] && shown.book.keys(of: "stage.play") == [Key("k")])
        #expect(shown.editor.lines.rows.allSatisfy { $0.clash.isEmpty })
    }

    // SPEC 7: "A clash is never silent." The key of another command of the same panel is asked for, and only
    // that command loses it; "reset this key" gives it back to that command and to no other.
    @Test func aKeyOfAnotherCommandOfThePanelIsTakenOverOnlyWhenAsked() throws {
        let shown = try show(of: Self.inPanels())
        // The user took the key of the other panel's command away: no reset of this panel's brings it back.
        shown.shortcuts.assign([], to: "stage.play", among: shown.book.all, shown.book.resolved)
        try select("Snap", shown)
        try record(Key("k"), shown)
        #expect(shown.book.keys(of: "clip.snap").isEmpty && shown.book.keys(of: "clip.cut") == [Key("k")])
        #expect(fields(shown)[0].items.dropFirst().first?.name == "K is the key for Cut clip.")
        shown.surface.keyPressed(.return)
        #expect(shown.book.keys(of: "clip.snap") == [Key("k")] && shown.book.keys(of: "clip.cut").isEmpty)
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(shown.book.keys(of: "clip.snap").isEmpty && shown.book.keys(of: "clip.cut") == [Key("k")])
        #expect(shown.book.keys(of: "stage.play").isEmpty)
    }

    // CONTROLS: "A clash is shown on both rows with the other command's name", and on no row of another place.
    @Test func aClashInAPanelShowsOnTheRowsOfThatPanelOnly() throws {
        let shown = try show(
            of: Self.inPanels([
                Command("clip.join", name: "Join", key: Key("k"), panel: "timeline") {},
                Command("app.keep", name: "Keep", key: Key("k")) {},
                Command("stage.stop", name: "Stop", key: Key("k"), panel: "stage") {},
            ]))
        let clashes = shown.editor.lines.rows.map { "\($0.name): \($0.clash)" }
        #expect(
            clashes == ["Save: ", "Snap: ", "Cut clip: Join", "Play: Stop", "Join: Cut clip", "Keep: ", "Stop: Play"])
        // Each of the two is said when the commands are read.
        #expect(
            shown.book.problems { $0 }.map { $0.prefix(39) } == [
                "K is the key for both Play and Stop. It", "K is the key for both Cut clip and Join",
            ])
    }

    // Every action can be undone. A key that was changed, a key that was taken over, a reset and the choice of a set
    // are steps of the window's undo.
    @Test func everyChangeOfTheKeysIsPutBackByUndo() throws {
        let shown = try show()
        shown.surface.history = History(.builtIn)
        let start = rows(shown)
        try select("Trim clip", shown)
        try record(Key("r"), shown)
        try select("Split clip", shown)
        try record(Key("s"), shown)
        let changed = rows(shown)
        #expect(changed[0] == "Split clip S" && changed[2] == "Trim clip R")
        click(try button("Reset all", shown), in: shown.surface)
        #expect(rows(shown) == start)
        // What happened is said, and how to have the keys back.
        let said = all(TextNode.self, in: shown.editor).map(\.written)
        #expect(said.contains("The keys of Yours are as they were before you changed them. Undo brings yours back."))
        shown.surface.undo(nil)
        #expect(rows(shown) == changed && shown.book.shortcuts.active == "Yours")
        shown.surface.undo(nil)
        #expect(rows(shown)[0] == "Split clip ⌘K" && rows(shown)[2] == "Trim clip R")
        shown.surface.undo(nil)
        #expect(rows(shown) == start && shown.book.shortcuts.active == nil && shown.book.shortcuts.own.isEmpty)
        shown.surface.redo(nil)
        #expect(rows(shown)[2] == "Trim clip R" && shown.book.shortcuts.active == "Yours")
    }

    // Everything works from the keyboard, without a trip. Return on a row goes to its key field, and each field has
    // its name over it.
    @Test func returnOnARowGoesToItsKeyFieldAndTheFieldsAreNamed() throws {
        let shown = try show()
        try select("Trim clip", shown)
        #expect(shown.surface.keyPressed(.return))
        #expect(shown.surface.focused === fields(shown).first)
        let texts = all(TextNode.self, in: shown.editor).map(\.written)
        #expect(texts.contains("Key") && texts.contains("Second key"))
    }

    // From the search to a key is short by keys, as in command search ("Return runs the first or the selected row").
    // Return in the search goes to the key field of the first row it found; down goes to the table, on its first row,
    // and return there to that row's key field.
    @Test func returnInTheSearchGoesToTheKeyOfTheFirstRowItFoundAndDownToTheTable() throws {
        let shown = try show()
        try type("trim", into: shown)
        #expect(shown.surface.keyPressed(.return))
        #expect(shown.surface.focused === fields(shown).first)
        #expect(fields(shown).first?.items.first?.name == "Key for Trim clip")
        let again = try show()
        try type("clip", into: again)
        #expect(again.surface.keyPressed(.down))
        let table = try #require(all(TableNode.self, in: again.editor).first)
        #expect(again.surface.focused === table.rows)
        #expect(fields(again).first?.items.first?.name == "Key for Split clip")
        again.surface.keyPressed(.down)
        again.surface.keyPressed(.return)
        #expect(again.surface.focused === fields(again).first)
        #expect(fields(again).first?.items.first?.name == "Key for Slip clip")
    }

    // SPEC 13: "Focus: Always visible". A row the search found by its key that is given another key stays in the
    // table, with the keyboard on its key field, until the search changes.
    @Test func aRowFoundByItsKeyKeepsTheKeyboardAfterItIsGivenAnother() throws {
        let shown = try show()
        try type("⌘k", into: shown)
        #expect(rows(shown) == ["Split clip ⌘K"])
        try select("Split clip", shown)
        try record(.command("r"), shown)
        #expect(shown.book.keys(of: "clip.split") == [.command("r")])
        #expect(rows(shown) == ["Split clip ⌘R"])
        #expect(shown.surface.focused === fields(shown).first)
        #expect(fields(shown).first?.items.first?.name == "Key for Split clip")
        // A search that changes finds anew.
        try type("zz", into: shown)
        #expect(rows(shown).isEmpty)
    }

    // The same thing sits in the same place everywhere. The buttons of the row stand in one line with the boxes of
    // the key fields, not with the names over them, and in the same place with no command selected and with one.
    @Test func theButtonsStandInOneLineWithTheKeyFields() throws {
        let shown = try show()
        func places() throws -> [Double] {
            shown.surface.layoutSubtreeIfNeeded()
            return try ["Reset this key", "Reset all", "Export…", "Import…"].map {
                let button = try button($0, shown)
                return button.frame.minY + button.ringBox.minY
            }
        }
        let before = try places()
        try select("Trim clip", shown)
        let field = try #require(fields(shown).first)
        let box = field.frame.minY + field.ringBox.minY
        for (name, place) in zip(["Reset this key", "Reset all", "Export…", "Import…"], try places()) {
            #expect(abs(place - box) < 0.01, "\(name)")
        }
        #expect(try places() == before)
    }

    // The same thing sits in the same place everywhere. The search field stands in one line with the box of the set's
    // select, not with the name over it, with no command selected and with one.
    @Test func theSearchStandsInOneLineWithTheSelectOfTheSet() throws {
        let shown = try show()
        func apart() throws -> Double {
            shown.surface.layoutSubtreeIfNeeded()
            let search = try #require(all(SearchFieldNode.self, in: shown.editor).first)
            let select = try #require(all(SelectNode.self, in: shown.editor).first)
            let copy = try button("Duplicate", shown)
            let tops = [search, select, copy].map { $0.frame.minY + $0.ringBox.minY }
            return (tops.max() ?? 0) - (tops.min() ?? 0)
        }
        #expect(try apart() < 0.01)
        try select("Trim clip", shown)
        #expect(try apart() < 0.01)
    }

    @Test func resetThisKeyAndResetAllPutBackWhatTheSetHadAndAreOffWhereNothingWasChanged() throws {
        let shown = try show()
        shown.surface.history = History(.builtIn)
        try select("Trim clip", shown)
        #expect(try !button("Reset this key", shown).takesFocus && !button("Reset all", shown).takesFocus)
        try record(Key("r"), shown)
        try select("Split clip", shown)
        try record(Key("s"), shown)
        #expect(rows(shown)[0] == "Split clip S" && rows(shown)[2] == "Trim clip R")
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(rows(shown)[0] == "Split clip ⌘K" && rows(shown)[2] == "Trim clip R")
        #expect(fields(shown).map(\.resting) == ["⌘K", "none"])
        click(try button("Reset all", shown), in: shown.surface)
        #expect(rows(shown) == ["Split clip ⌘K", "Slip clip Y ⌘Y", "Trim clip T", "Join clips", "Export ⌘E"])
        // The buttons stand where they stood, and are off again: nothing is left to put back.
        #expect(try !button("Reset this key", shown).takesFocus && !button("Reset all", shown).takesFocus)
        // Undo brings the user's keys back, and with them something to reset.
        #expect(shown.surface.history?.undo() == true)
        #expect(rows(shown)[0] == "Split clip ⌘K" && rows(shown)[2] == "Trim clip R")
        try select("Trim clip", shown)
        #expect(try button("Reset this key", shown).takesFocus && button("Reset all", shown).takesFocus)
        try select("Join clips", shown)
        #expect(try !button("Reset this key", shown).takesFocus && button("Reset all", shown).takesFocus)
    }

    /// The line that says how many commands there are.
    private func counts(_ shown: Shown) -> String? {
        shown.surface.layoutSubtreeIfNeeded()
        return all(TextNode.self, in: shown.editor).map(\.written).first { $0.contains(" with a key") }
    }

    // A line says how many commands there are, how many have a key and how many the user changed, and "show changed"
    // lists only those.
    @Test func theLineOverTheTableCountsTheCommandsAndShowChangedListsWhatTheUserChanged() throws {
        let shown = try show()
        let toggle = try #require(all(SwitchNode.self, in: shown.editor).first)
        #expect(counts(shown) == "5 commands, 4 with a key" && !toggle.takesFocus)
        // The key of Split clip goes to Join clips: both commands are changed.
        shown.shortcuts.assign([.command("k")], to: "clip.join", among: shown.book.all, shown.book.resolved)
        #expect(counts(shown) == "5 commands, 4 with a key, 2 changed" && toggle.takesFocus)
        click(toggle, in: shown.surface)
        #expect(rows(shown) == ["Split clip", "Join clips ⌘K"])
        try type("join", into: shown)
        #expect(rows(shown) == ["Join clips ⌘K"] && counts(shown) == "5 commands, 4 with a key, 2 changed")
        click(try button("Reset all", shown), in: shown.surface)
        #expect(counts(shown) == "5 commands, 4 with a key, 0 changed" && !toggle.takesFocus)
        try type(" ", into: shown)
        // With nothing changed every command is looked through again.
        #expect(rows(shown) == ["Join clips"])
        shown.shortcuts.choose(nil)
        #expect(counts(shown) == "5 commands, 4 with a key")
    }

    @Test func duplicateMakesACopyOfTheSetInUseThatGoesBackToTheSameSet() throws {
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("s")]])
        let shown = try show([left], active: "Left hand")
        shown.surface.history = History(.builtIn)
        click(try button("Duplicate", shown), in: shown.surface)
        #expect(shown.shortcuts.active == "Yours" && shown.shortcuts.own.first?.from == "Left hand")
        #expect(rows(shown)[0] == "Split clip S" && counts(shown) == "5 commands, 4 with a key, 0 changed")
        shown.shortcuts.assign([Key("j")], to: "clip.join", among: shown.book.all, shown.book.resolved)
        click(try button("Duplicate", shown), in: shown.surface)
        #expect(shown.shortcuts.active == "Yours 2" && counts(shown) == "5 commands, 5 with a key, 1 changed")
        // A change of the copy leaves the set it was made from alone, and undo takes the copy away.
        click(try button("Reset all", shown), in: shown.surface)
        #expect(shown.shortcuts.own.map { $0.keys["clip.join"] } == [[Key("j")], nil])
        shown.surface.undo(nil)
        shown.surface.undo(nil)
        #expect(shown.shortcuts.active == "Yours" && shown.shortcuts.own.map(\.name) == ["Yours"])
        // With no room for one more set the button is off.
        while shown.shortcuts.hasRoom { shown.shortcuts.duplicate() }
        #expect(shown.shortcuts.own.count == Shortcuts.mostOwn)
        #expect(try !button("Duplicate", shown).takesFocus)
        shown.shortcuts.duplicate()
        #expect(shown.shortcuts.own.count == Shortcuts.mostOwn)
    }

    // "Reset this key" puts back what the change of this command's key did: a key it took from another
    // command goes back to that one. A key the other command was given since stays.
    @Test func resetThisKeyGivesAKeyItTookBackToTheCommandThatHadIt() throws {
        let shown = try show()
        func give(_ keys: [Key], to id: String) {
            shown.shortcuts.assign(keys, to: id, among: shown.book.all, shown.book.resolved)
        }
        try select("Split clip", shown)
        give([Key("t")], to: "clip.split")
        #expect(shown.book.keys(of: "clip.split") == [Key("t")] && shown.book.keys(of: "clip.trim").isEmpty)
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(shown.book.keys(of: "clip.split") == [.command("k")] && shown.book.keys(of: "clip.trim") == [Key("t")])
        // Slip clip has Y and ⌘Y: Split takes Y and gives it back.
        give([Key("y")], to: "clip.split")
        #expect(shown.book.keys(of: "clip.slip") == [.command("y")])
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(shown.book.keys(of: "clip.slip") == [Key("y"), .command("y")])
        // Where the user gave Slip another key since, that one stays: a command has two keys at the most.
        give([Key("y")], to: "clip.split")
        #expect(shown.book.keys(of: "clip.slip") == [.command("y")])
        give([.command("y"), Key("u")], to: "clip.slip")
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(shown.book.keys(of: "clip.split") == [.command("k")])
        #expect(shown.book.keys(of: "clip.slip") == [.command("y"), Key("u")])
    }

    // A key the user said another command may take over stays with that one: "Reset this key" of the command that had
    // it brings nothing back, so it is off, and neither row speaks of a clash. The other's reset brings the key back.
    @Test func aCommandWhoseKeyWasTakenOverIsToldNoClash() throws {
        let shown = try show()
        shown.shortcuts.assign([Key("t")], to: "clip.split", among: shown.book.all, shown.book.resolved)
        try select("Trim clip", shown)
        #expect(try button("Reset this key", shown).isOff)
        // With a key of its own meanwhile, its reset takes that one away.
        shown.shortcuts.assign([Key("u")], to: "clip.trim", among: shown.book.all, shown.book.resolved)
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(shown.book.keys(of: "clip.trim").isEmpty && shown.book.keys(of: "clip.split") == [Key("t")])
        #expect(shown.editor.lines.rows.allSatisfy { $0.clash.isEmpty } && shown.book.problems { $0 }.isEmpty)
        #expect(try button("Reset this key", shown).isOff)
        try select("Split clip", shown)
        click(try button("Reset this key", shown), in: shown.surface)
        #expect(shown.book.keys(of: "clip.trim") == [Key("t")] && shown.book.keys(of: "clip.split") == [.command("k")])
        #expect(!shown.shortcuts.canReset)
    }

    @Test func aSetIsExportedAsAFileAndAFileIsImportedAndUsed() throws {
        let shown = try show()
        var saved: [(name: String, data: Data)] = []
        shown.editor.files.save = { data, name, _, done in
            saved.append((name, data))
            done(nil)
        }
        try select("Trim clip", shown)
        try record(Key("r"), shown)
        click(try button("Export…", shown), in: shown.surface)
        #expect(saved.map(\.name) == ["Yours"])
        let text = String(decoding: try #require(saved.first?.data), as: UTF8.self)
        #expect(text.contains("\"clip.trim\"") && text.contains("\"R\""))

        // The same file read on another Mac gives the same keys, under a name no set has there.
        let other = try show()
        other.editor.files.open = { _, done in done(.success(Data(text.utf8))) }
        click(try button("Import…", other), in: other.surface)
        #expect(other.shortcuts.active == "Yours" && other.book.keys(of: "clip.trim") == [Key("r")])
        #expect(rows(other)[2] == "Trim clip R" && all(SelectNode.self, in: other.editor).first?.resting == "yours")
        #expect(other.editor.note.value.isEmpty && other.surface.said == "The shortcut set Yours is in use.")
    }

    // The main thread only draws and reacts. SPEC 15: "No file is read, no picture decoded and no font loaded on it
    // after start." What the panels do with the chosen file: the set is written and read back while the main thread
    // stands still, and a file that is not there or too large is refused with its reason.
    @Test func aSetIsWrittenToAFileAndReadBackOffTheMainThread() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "mullion-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "keys.json")
        // Had the file been written or read on the main thread, neither would end while it waits here.
        #expect(endsWhileThisThreadWaits { _ = await SetFiles.write(Data("[]".utf8), to: file) })
        #expect(endsWhileThisThreadWaits { _ = await SetFiles.read(file) })
        #expect(try Data(contentsOf: file) == Data("[]".utf8))
        let wrote = await SetFiles.write(Data("{}".utf8), to: file)
        #expect(wrote == nil)
        let read = await SetFiles.read(file)
        #expect(try read.get() == Data("{}".utf8))
        let refused = await SetFiles.write(Data(), to: folder.appending(path: "no/such/folder.json"))
        #expect(refused != nil)
        let missing = await SetFiles.read(folder.appending(path: "gone.json"))
        guard case .failure(.missing) = missing else {
            Issue.record("a file that is not there was read: \(missing)")
            return
        }
        try Data(count: SetFile.largestFile + 1).write(to: file)
        let large = await SetFiles.read(file)
        guard case .failure(.tooLarge) = large else {
            Issue.record("a file that is too large was read: \(large)")
            return
        }
    }

    @Test func aFileThatIsNoSetChangesNothingAndTheReasonShowsUnderTheButtons() throws {
        let shown = try show()
        shown.editor.files.open = { _, done in done(.success(Data("{\"format\":1,\"name\":7}".utf8))) }
        click(try button("Import…", shown), in: shown.surface)
        let reason = "The file is not a shortcut set. Choose a file that was exported here."
        #expect(shown.shortcuts.active == nil && shown.shortcuts.own.isEmpty)
        #expect(shown.editor.note.value == reason && shown.surface.said == reason)
        // A key of the file that cannot be read is left out, and said.
        let odd = "{\"format\":1,\"name\":\"Odd\",\"keys\":{\"clip.trim\":[\"⌘⌘K\",\"R\"]}}"
        shown.editor.files.open = { _, done in done(.success(Data(odd.utf8))) }
        click(try button("Import…", shown), in: shown.surface)
        #expect(shown.shortcuts.active == "Odd" && shown.book.keys(of: "clip.trim") == [Key("r")])
        #expect(
            shown.editor.note.value
                == "The shortcut set Odd holds a key that cannot be read: ⌘⌘K. That key is left out.")
        // A file that could not be opened, and a save that failed, say so too.
        shown.editor.files.open = { _, done in done(.failure(.unreadable("Permission denied"))) }
        click(try button("Import…", shown), in: shown.surface)
        #expect(shown.editor.note.value == "The file could not be read. Permission denied")
        shown.editor.files.open = { _, done in done(.failure(.tooLarge)) }
        click(try button("Import…", shown), in: shown.surface)
        #expect(
            shown.editor.note.value
                == "The file is too large to be a shortcut set. Choose a file that was exported here.")
        shown.editor.files.save = { _, _, _, done in done("The disk is full.") }
        click(try button("Export…", shown), in: shown.surface)
        #expect(
            shown.editor.note.value
                == "The shortcut set could not be saved. The disk is full. Choose another folder and export it again.")
        #expect(shown.surface.said == shown.editor.note.value)
    }

    // An app with a settings window of its own: it hears that keys were changed, and puts the first ones back.
    @Test func anAppHearsThatKeysWereChangedAndPutsTheFirstOnesBack() throws {
        let shown = try show([ShortcutSet("Left hand", keys: ["clip.trim": [Key("a")]])])
        shown.surface.history = History(.builtIn)
        ShortcutsEditor.follow(shown.shortcuts)
        var heard: [Bool] = []
        let watch = ShortcutsEditor.isChanged.watch { heard.append(ShortcutsEditor.isChanged.value) }
        #expect(!ShortcutsEditor.isChanged.value)
        try select("Trim clip", shown)
        try record(Key("j"), shown)
        #expect(ShortcutsEditor.isChanged.value && heard == [true])

        shown.surface.history?.run("Reset this page") { ShortcutsEditor.reset() }
        #expect(!ShortcutsEditor.isChanged.value && heard == [true, false])
        #expect(shown.book.keys(of: "clip.trim") == [Key("t")] && shown.shortcuts.own.count == 1)
        shown.surface.undo(nil)
        #expect(ShortcutsEditor.isChanged.value && shown.book.keys(of: "clip.trim") == [Key("j")])

        // The user's own set in which nothing is other any more is no change. A set of the app's is one.
        shown.shortcuts.resetAll()
        #expect(!ShortcutsEditor.isChanged.value && shown.shortcuts.active != nil)
        shown.shortcuts.choose("Left hand")
        #expect(ShortcutsEditor.isChanged.value)
        withExtendedLifetime(watch) {}
    }

    // SPEC 10: a label is shown in the theme's case, and a screen reader is given it as written. The names of
    // commands are labels in the menu bar and in command search, and so they are in the table, whose headings are
    // shown in that case too.
    @Test func theTableShowsNamesInTheThemesCase() throws {
        #expect(look.theme.textCase == .lower)
        let shown = try show()
        let drawn = all(TextNode.self, in: shown.editor).flatMap(\.rows)
        #expect(drawn.contains("split clip") && !drawn.contains("Split clip"))
        #expect(drawn.contains("clip") && drawn.contains("⌘K"))
        let table = try #require(all(TableNode.self, in: shown.editor).first)
        #expect(all(RowsNode.self, in: table).first?.items.contains { $0.name.contains("Split clip") } == true)
    }

}

/// True where `work` ends while the thread that asks stands still: work that needed that thread would not
/// end. It waits a minute at the most, since the other threads may be busy with other tests for seconds.
private func endsWhileThisThreadWaits(_ work: @escaping @Sendable () async -> Void) -> Bool {
    let done = DispatchSemaphore(value: 0)
    Task.detached(priority: .userInitiated) {
        await work()
        done.signal()
    }
    return done.wait(timeout: .now() + .seconds(60)) == .success
}
