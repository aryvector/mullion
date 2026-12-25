import Foundation
import Testing

@testable import Mullion

// SPEC 6, Undo: "While a command runs, Mullion notes each value it changes and the value it had before. Those
// notes are one undo step, named after the command. ⌘Z puts the old values back; ⇧⌘Z applies them again."
// "Switch Theme" is such a command: ⌘Z after it wears the theme worn before it, and ⇧⌘Z the switched one again.
@Suite struct ThemeUndo {
    // On `tokens` the theme keys are steps too: the undo of the switch puts back the theme the keys wore, and
    // the steps under it are still there.
    @Test func undoAfterSwitchThemeOnTheTokensPageWearsTheThemeBeforeIt() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        try app.ok("key c")
        #expect(try app.stats()["theme"] == "dark-contrast")
        try app.switchTheme()
        #expect(try app.stats()["theme"] == "light-contrast")
        try app.ok("key ⌘Z")
        #expect(try app.stats()["theme"] == "dark-contrast")
        try app.ok("key ⇧⌘Z")
        #expect(try app.stats()["theme"] == "light-contrast")
        try app.ok("key ⌘Z")
        try app.ok("key ⌘Z")
        #expect(try app.stats()["theme"] == "dark")
    }

    // On `look` the theme picker's own choices are no steps, so the switch is the only one.
    @Test func undoAfterSwitchThemeOnTheLookPageWearsTheThemeBeforeIt() throws {
        let app = try DrivenApp(["--page", "look", "--still"])
        try app.ok("wait")
        try app.ok("key tab")
        try app.ok("key ↓")
        try app.ok("key ↓")
        #expect(try app.stats()["theme"] == "light")
        try app.switchTheme()
        #expect(try app.stats()["theme"] == "dark")
        try app.ok("key ⌘Z")
        #expect(try app.stats()["theme"] == "light")
        try app.ok("key ⇧⌘Z")
        #expect(try app.stats()["theme"] == "dark")
    }

    // Each ⌘Z puts back the theme worn before its step, and "more contrast" as it read then; ⇧⌘Z the same
    // steps forward again.
    @Test func undoAfterTwoSwitchesAndContrastPutsBackEachThemeInTurn() throws {
        let app = try DrivenApp()
        try app.ok("key 2")
        var seen = [try app.worn()]
        try app.ok("key c")
        seen.append(try app.worn())
        try app.switchTheme()
        seen.append(try app.worn())
        try app.switchTheme()
        seen.append(try app.worn())
        try app.ok("key c")
        seen.append(try app.worn())
        #expect(seen == ["light off", "light-contrast on", "dark-contrast on", "light-contrast on", "light off"])
        var undone: [String] = []
        for _ in 0..<4 {
            try app.ok("key ⌘Z")
            undone.append(try app.worn())
        }
        #expect(undone == Array(seen.dropLast().reversed()))
        var redone: [String] = []
        for _ in 0..<4 {
            try app.ok("key ⇧⌘Z")
            redone.append(try app.worn())
        }
        #expect(redone == Array(seen.dropFirst()))
    }

    @Test func undoAfterTheFourthKeyAndTwoSwitchesPutsBackTheContrastTwins() throws {
        let app = try DrivenApp()
        try app.ok("key 4")
        var seen = [try app.worn()]
        try app.switchTheme()
        seen.append(try app.worn())
        try app.switchTheme()
        seen.append(try app.worn())
        try app.ok("key c")
        seen.append(try app.worn())
        #expect(seen == ["light-contrast on", "dark-contrast on", "light-contrast on", "light off"])
        var undone: [String] = []
        for _ in 0..<3 {
            try app.ok("key ⌘Z")
            undone.append(try app.worn())
        }
        #expect(undone == Array(seen.dropLast().reversed()))
        try app.ok("key ⇧⌘Z")
        #expect(try app.worn() == "dark-contrast on")
    }

    // A contrast twin worn by its key while "more contrast" is on already: the switch reads the same before and
    // after, and undo has to find it on again.
    @Test(arguments: [["1", "c", "3", "c"], ["2", "c", "4", "c"], ["1", "c", "3", "4", "c", "1"]])
    func undoAfterAContrastTwinWornWithContrastOnPutsBackEachStep(_ keys: [String]) throws {
        let app = try DrivenApp()
        var seen: [String] = []
        for key in keys {
            try app.ok("key \(key)")
            seen.append(try app.worn())
        }
        for _ in 0..<2 {
            var undone: [String] = []
            for _ in keys.dropFirst() {
                try app.ok("key ⌘Z")
                undone.append(try app.worn())
            }
            #expect(undone == Array(seen.dropLast().reversed()))
            var redone: [String] = []
            for _ in keys.dropFirst() {
                try app.ok("key ⇧⌘Z")
                redone.append(try app.worn())
            }
            #expect(redone == Array(seen.dropFirst()))
        }
    }

    // "Follow the system" and the theme it wears can have the same colours, whichever of the two the system asks
    // for: the theme picker still shows which was chosen.
    @MainActor @Test(arguments: [(true, "dark"), (false, "light")])
    func undoOfSwitchThemeSelectsTheChoiceBeforeItInTheThemePicker(systemIsDark: Bool, worn: String) throws {
        let tokens = try TokenSet.bundled()
        let look = try #require(Look(tokens: tokens, systemIsDark: systemIsDark, systemWantsContrast: false))
        look.choose(.pinned(worn))
        let surface = Surface(look: look, size: CGSize(width: 700, height: 500))
        surface.adopt(Column { ThemePicker() }.build())
        func chosen() throws -> [String] {
            surface.layoutSubtreeIfNeeded()
            return try #require(find(RowsNode.self, in: surface.root)).items.compactMap { item in
                guard case .row(_, _, selected: true, _, _) = item.role else { return nil }
                return item.name
            }
        }
        #expect(try chosen() == [worn])
        let history = History(.builtIn)
        history.run("Switch Theme") { look.wearNext() }
        #expect(try chosen() == [worn == "dark" ? "light" : "dark"])
        look.choose(.followSystem())
        #expect(try chosen() == ["Follow the system"] && look.theme.name == worn)
        #expect(history.undo())
        #expect(try chosen() == [worn] && look.theme.name == worn)
    }
}
