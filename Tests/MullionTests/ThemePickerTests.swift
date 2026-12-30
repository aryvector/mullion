import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Theme picker": "A choice of "follow the system", with a select for the day theme and one for the
// night theme, and every theme found, each with a small sample of its colours. A choice of four text sizes
// (`text.steps`). A "more contrast" switch. A theme that fails the contrast floors is marked with a note that
// says which pairs fail."

@MainActor @Suite struct ThemePickers {
    static let faint = Data(
        "{ \"format\": 1, \"name\": \"faint\", \"parent\": \"dark\", \"scheme\": \"dark\", \"color.muted\": \"#333333\" }"
            .utf8)

    private func look(_ choice: ThemeChoice = .pinned("dark")) throws -> Look {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(choice)
        return look
    }

    private func show(_ look: Look) throws -> (surface: Surface, picker: ThemePickerNode) {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 500))
        let root = Column { ThemePicker() }.padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        return (surface, try #require(all(ThemePickerNode.self, in: root).first))
    }

    private func all<T: Node>(_ kind: T.Type, in node: Node) -> [T] {
        ((node as? T).map { [$0] } ?? []) + node.children.flatMap { all(kind, in: $0) }
    }

    /// A click on a row of the list: 0 is "follow the system", then the themes.
    private func click(row place: Int, _ surface: Surface, _ picker: ThemePickerNode) throws {
        surface.layoutSubtreeIfNeeded()
        let rows = try #require(all(RowsNode.self, in: picker).first)
        let point = CGPoint(
            x: rows.frame.midX, y: rows.frame.minY + (Double(place) + 0.5) * surface.look.theme[.sizeRow])
        surface.pointerDown(at: point, clicks: 1)
        surface.pointerUp(at: point)
        surface.layoutSubtreeIfNeeded()
    }

    private func selected(_ surface: Surface, _ picker: ThemePickerNode) throws -> [String] {
        surface.layoutSubtreeIfNeeded()
        let rows = try #require(all(RowsNode.self, in: picker).first)
        return rows.items.compactMap { item in
            guard case .row(_, _, selected: true, _, _) = item.role else { return nil }
            return item.name
        }
    }

    @Test func everyControlSaysWhatItDoesAndTheMenuOfAThemeMakesItTheThemeOfTheDayOrTheNight() throws {
        let look = try look()
        let (surface, picker) = try show(look)
        let whole = try show(try self.look(.followSystem())).picker
        let controls: [Node] =
            all(SelectNode.self, in: whole) + all(ChoiceNode.self, in: whole) + all(SwitchNode.self, in: whole)
        #expect(controls.count == 4 && controls.allSatisfy { !$0.hintLine.isEmpty })

        func open(_ place: Int) throws -> MenuNode? {
            let rows = try #require(all(RowsNode.self, in: picker).first)
            surface.menuAsked(
                at: CGPoint(x: rows.frame.midX, y: rows.frame.minY + (Double(place) + 0.5) * look.theme[.sizeRow]))
            surface.layoutSubtreeIfNeeded()
            return (surface.overlay as? MenuStack)?.menus.first
        }
        // "light" by night: the app follows the system from here on.
        let menu = try #require(try open(2))
        #expect(menu.items.map(\.name) == ["Use as day theme", "Use as night theme"])
        menu.items[1].press?()
        #expect(look.choice == .followSystem(day: "light", night: "light"))
        surface.closeOverlay()
        try #expect(open(0) == nil, "the two selects are for the first row")
    }

    @Test func itListsFollowTheSystemAndEveryThemeFoundAndTheChoiceInUseIsSelected() throws {
        let look = try look()
        // Every theme, without the contrast twins: the switch is the control for those.
        let names = look.tokens.themeNames.filter { !$0.hasSuffix("-contrast") }
        let (surface, picker) = try show(look)
        #expect(look.tokens.themeNames.count == 4 && picker.lines.rows.map(\.name) == [nil, "dark", "light"])
        let rows = try #require(all(RowsNode.self, in: picker).first)
        #expect(rows.items.map(\.name) == ["Follow the system"] + names)
        #expect(try selected(surface, picker) == ["dark"])
        // Every row shows, with a sample of the theme's colours before its name.
        #expect(Double(rows.frame.height) == 3 * look.theme[.sizeRow])
        #expect(all(DrawnNode.self, in: rows).count == 3)
        let following = try show(try self.look(.followSystem()))
        #expect(try selected(following.surface, following.picker) == ["Follow the system"])
    }

    // A row is never lower than a target for the pointer, and the list has the room for every row then too.
    @Test func everyThemeShowsWhereTargetsAreTallerThanRows() throws {
        let file = Data(#"{ "format": 1, "name": "big", "parent": "dark", "base": { "size.target": 40 } }"#.utf8)
        let look = try #require(
            Look(tokens: try TokenSet.bundled().adding(theme: file), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("big"))
        let (_, picker) = try show(look)
        let rows = try #require(all(RowsNode.self, in: picker).first)
        #expect(Double(rows.frame.height) == 4 * 40)
    }

    @Test func aClickOnAThemeWearsItAtOnceAndFollowTheSystemTakesADayAndANightTheme() throws {
        let look = try look()
        let names = look.tokens.themeNames
        let (surface, picker) = try show(look)
        try click(row: 1 + (try #require(names.firstIndex(of: "light"))), surface, picker)
        #expect(look.choice == .pinned("light") && look.theme.name == "light")
        #expect(try selected(surface, picker) == ["light"])
        // The two selects are off while a theme is pinned and say why, and nothing under them moves when they are on.
        func under() -> [CGRect] {
            all(ChoiceNode.self, in: picker).map(\.frame) + all(SwitchNode.self, in: picker).map(\.frame)
        }
        let before = under()
        let off = all(SelectNode.self, in: picker)
        #expect(before.count == 2 && off.count == 2 && off.allSatisfy { $0.isOff && !$0.takesFocus })
        #expect(off.map { $0.told(at: nil)?.line } == [Words.dayNightOff, Words.dayNightOff])
        try click(row: 0, surface, picker)
        #expect(look.choice == .followSystem(day: "light", night: "dark") && look.theme.name == "dark")
        let selects = all(SelectNode.self, in: picker)
        #expect(under() == before)
        #expect(selects.count == 2 && selects.allSatisfy(\.takesFocus))
        #expect(selects.allSatisfy { $0.frame.height > 0 && $0.frame.maxY < before[0].minY })
        #expect(selects.map(\.resting) == ["light", "dark"])
        #expect(selects.compactMap(\.items.first?.name) == ["Day theme", "Night theme"])
        // Another night theme is worn at once: the system is dark here.
        let night = try #require(names.firstIndex(of: "dark"))
        let next = names[night + 1 < names.count ? night + 1 : night - 1]
        surface.focus(selects[1])
        surface.keyPressed(.space)
        surface.keyPressed(night + 1 < names.count ? .down : .up)
        surface.keyPressed(.return)
        #expect(look.choice == .followSystem(day: "light", night: next) && look.theme.name == next)
    }

    // A control says what it does without a hover. Four percentages alone say nothing: their name stands over them,
    // as a select's does, and a screen reader hears it once, as the name of the group.
    @Test func theTextSizesHaveTheirNameOverThem() throws {
        let (_, picker) = try show(try look())
        let choice = try #require(all(ChoiceNode.self, in: picker).first)
        let label = try #require(all(TextNode.self, in: picker).first { $0.rows == ["text size"] })
        #expect(label.frame.maxY <= choice.frame.minY && label.frame.minX == choice.frame.minX)
        #expect(label.items.isEmpty)
    }

    @Test func theTextSizeIsAChoiceOfTheFourStepsOfTheTheme() throws {
        let look = try look()
        let (surface, picker) = try show(look)
        let choice = try #require(all(ChoiceNode.self, in: picker).first)
        #expect(look.theme.textSteps == [0.9, 1, 1.15, 1.3])
        #expect(choice.items.map(\.name) == ["90%", "100%", "115%", "130%"])
        // With no size chosen the text has the theme's own size: the step of 1.
        guard case .option(on: true, of: "Text size") = choice.items[1].role else {
            Issue.record("the step of 1 is not selected")
            return
        }
        let body = look.theme[.textBody]
        surface.focus(choice)
        surface.keyPressed(.right)
        #expect(look.textStep == 2 && look.theme[.textBody] == body * 1.15)
        surface.keyPressed(.left)
        surface.keyPressed(.left)
        #expect(look.textStep == 0 && look.theme[.textBody] == body * 0.9)
        // A target is at least 24 by 24 points. Smaller text makes no row or control smaller.
        #expect(look.theme[.sizeTarget] == 24 && look.theme[.sizeRow] == 24)
    }

    @Test func moreContrastIsASwitchAndTheAppWearsTheContrastTwin() throws {
        let look = try look()
        let (surface, picker) = try show(look)
        let toggle = try #require(all(SwitchNode.self, in: picker).first)
        #expect(toggle.items.first?.name == "More contrast")
        surface.focus(toggle)
        surface.keyPressed(.space)
        #expect(look.ownContrast && look.theme.name == "dark-contrast")
        // The choice is the user's still: "dark" stays selected.
        #expect(try selected(surface, picker) == ["dark"])
        surface.keyPressed(.space)
        #expect(!look.ownContrast && look.theme.name == "dark")
    }

    // One control for one thing. A theme's contrast twin is not a row of its own: the switch is the control for
    // contrast, and it reads "on" while a twin is worn by its own name.
    @Test func theSwitchIsTheOneControlForContrastAndAgreesWithTheList() throws {
        let look = try look(.pinned("dark-contrast"))
        let (surface, picker) = try show(look)
        let toggle = try #require(all(SwitchNode.self, in: picker).first)
        #expect(picker.lines.rows.map(\.name) == [nil, "dark", "light"])
        #expect(try selected(surface, picker) == ["dark"])
        guard case .toggle(on: true) = try #require(toggle.items.first).role else {
            Issue.record("the switch reads off while a contrast theme is worn")
            return
        }
        surface.focus(toggle)
        surface.keyPressed(.space)
        #expect(look.theme.name == "dark" && look.choice == .pinned("dark") && !look.ownContrast)
        surface.keyPressed(.space)
        #expect(look.theme.name == "dark-contrast" && look.choice == .pinned("dark") && look.ownContrast)
        #expect(try selected(surface, picker) == ["dark"])
        // The day and the night theme are chosen among the themes, not their twins.
        try click(row: 0, surface, picker)
        #expect(all(SelectNode.self, in: picker).map(\.resting) == ["light", "dark"])
    }

    @Test func aThemeUnderTheContrastFloorsIsMarkedAndTheNoteNamesThePairs() throws {
        let look = try look()
        try look.add(theme: Self.faint)
        let (surface, picker) = try show(look)
        let rows = try #require(all(RowsNode.self, in: picker).first)
        #expect(rows.items.last?.name == "faint, too little contrast in 3 colour pairs")
        #expect(picker.note.value.isEmpty)
        try click(row: picker.lines.rows.count - 1, surface, picker)
        #expect(look.theme.name == "faint")
        #expect(
            picker.note.value
                == "The theme faint has too little contrast for color.muted on color.bg, color.muted on color.card, "
                + "color.muted on color.raised. Choose another theme, or switch on more contrast.")
        try click(row: 1, surface, picker)
        #expect(picker.note.value.isEmpty)
    }

    // The app's themes are others than before: a new one is in the list, one that changed is worn anew and its sample is
    // drawn anew, and one that is gone gives way to the theme the app starts with.
    @Test func theAppsTokensAreTakenAgainWhileItRuns() throws {
        func file(_ muted: String) -> Data {
            Data(
                "{ \"format\": 1, \"name\": \"mine\", \"parent\": \"dark\", \"scheme\": \"dark\", \"color.accent\": \"\(muted)\" }"
                    .utf8)
        }
        let look = try look()
        look.first = .pinned("light")
        let (surface, picker) = try show(look)
        var kept = 0
        look.chosen = { kept += 1 }
        look.take(try TokenSet.bundled().adding(theme: file("#ff8800")))
        #expect(picker.lines.rows.map(\.name) == [nil, "dark", "light", "mine"] && look.theme.name == "dark")
        look.choose(.pinned("mine"))
        let (accent, sample) = (look.theme[.accent], picker.lines.rows.last?.colors)
        look.take(try TokenSet.bundled().adding(theme: file("#00ff88")))
        #expect(look.theme.name == "mine" && look.theme[.accent] != accent)
        #expect(picker.lines.rows.last?.colors != sample && kept == 1, "the choice is the same")
        #expect(try selected(surface, picker) == ["mine"])
        look.take(try TokenSet.bundled())
        #expect(look.theme.name == "light" && look.choice == .pinned("light") && kept == 2)
        #expect(picker.lines.rows.map(\.name) == [nil, "dark", "light"])
        #expect(try selected(surface, picker) == ["light"])
    }

    @Test func aThemeThatIsChosenOrAddedElsewhereShowsHere() throws {
        let look = try look()
        let (surface, picker) = try show(look)
        look.wearNext()
        #expect(try selected(surface, picker) == [look.theme.name] && look.theme.name != "dark")
        try look.add(theme: Self.faint)
        look.choose(.pinned("faint"))
        #expect(picker.lines.rows.count == 4)
        #expect(try selected(surface, picker) == ["faint, too little contrast in 3 colour pairs"])
        look.choose(.followSystem())
        #expect(all(SelectNode.self, in: picker).count == 2)
    }

    // SPEC 4: the user's choice is one for the app. "Follow the system" and "dark" wear the same colours on a dark
    // system, and "more contrast" changes none while the system asks for it: every picker shows the choice still.
    @Test func twoPickersShowOneChoiceAlsoWhereTheColoursStayTheSame() throws {
        let look = try look(.followSystem())
        let (one, two) = (try show(look), try show(look))
        try click(row: 1 + (look.tokens.themeNames.firstIndex(of: "dark") ?? 0), one.surface, one.picker)
        #expect(look.choice == .pinned("dark"))
        #expect(try selected(two.surface, two.picker) == ["dark"])
        try click(row: 0, two.surface, two.picker)
        #expect(look.choice == .followSystem())
        #expect(try selected(one.surface, one.picker) == ["Follow the system"])
        look.systemChanged(isDark: true, wantsContrast: true)
        let switches = try [one, two].map { try #require(all(SwitchNode.self, in: $0.picker).first) }
        let point = CGPoint(x: switches[0].frame.midX, y: switches[0].frame.midY)
        one.surface.pointerDown(at: point, clicks: 1)
        one.surface.pointerUp(at: point)
        #expect(look.ownContrast)
        let on = switches.filter { if case .toggle(on: true) = $0.items.first?.role { true } else { false } }
        #expect(on.count == 2)
    }

    // SPEC 7: "It is written once and Mullion uses it everywhere." A window that the program opens
    // has the app's commands from its first layout: a part made from one finds it.
    @Test func thePartsOfAWindowTheProgramOpensFindTheAppsCommandsAtOnce() throws {
        let book = CommandBook { [Command("clip.split", name: "Split clip", key: .command("k")) {}] }
        let program = Program(
            look: try look(), settings: Settings(folder: nil), undo: .builtIn, driven: true, commands: book)
        program.open(
            Window("notes", width: 600, height: 400) {
                Button(command: "clip.split")
                ShortcutsEditor()
            })
        let root = try #require(program.hosts.first?.surface.root)
        #expect(all(ButtonNode.self, in: root).first?.items.first?.name == "Split clip")
        #expect(all(ShortcutsEditorNode.self, in: root).first?.lines.rows.contains { $0.id == "clip.split" } == true)
        for host in program.hosts { host.window.close() }
    }

    // SPEC 7, "Standard commands": settings, ⌘,. SPEC 4: "the app menu (about, settings, hide, quit)".
    @Test func theSettingsCommandOpensOneWindowWithTheThemePickerAndTheShortcutsEditor() throws {
        let program = Program(look: try look(), settings: Settings(folder: nil), undo: .builtIn, driven: true)
        program.open(Window("notes", width: 300, height: 200) {})
        let first = try #require(program.hosts.first)
        #expect(program.commands.keys(of: Standard.settings) == [.command(",")])
        #expect(program.commands.run(Standard.settings, on: first.surface))
        #expect(program.hosts.count == 2)
        let settings = try #require(program.hosts.last)
        let root = try #require(settings.surface.root)
        #expect(settings.window.title == "Settings")
        #expect(all(ThemePickerNode.self, in: root).count == 1 && all(ShortcutsEditorNode.self, in: root).count == 1)
        #expect(all(ShortcutsEditorNode.self, in: root).first?.lines.rows.isEmpty == false)
        // Asked for again, from either window, it is the same window.
        #expect(program.commands.run(Standard.settings, on: settings.surface))
        #expect(program.hosts.count == 2 && program.hosts.last === settings)
        settings.window.close()
        #expect(program.hosts.count == 1)
        #expect(program.commands.run(Standard.settings, on: first.surface) && program.hosts.count == 2)
        for host in program.hosts { host.window.close() }
    }
}
