import Foundation
import Testing

extension DrivenApp {
    /// Runs "Switch Theme" through command search.
    func switchTheme() throws {
        try ok("key ⇧⌘P")
        try ok("text \"switch theme\"")
        try ok("key return")
    }

    /// The theme worn and what the page's "more contrast" switch reads.
    func worn() throws -> String {
        let contrast = try tree().first { $0.name == "more contrast" }?.value ?? "none"
        return (try stats()["theme"] ?? "none") + " " + contrast
    }
}

// SPEC 9, More contrast: "the app wears the current theme's contrast twin". CONTROLS, theme picker: "the "more
// contrast" switch is the one control for it". So "Switch Theme" ("Wears the next theme.") steps through the
// themes the picker lists, a twin counting as its theme, and leaves "more contrast" as the switch shows it: the
// next theme depends only on the theme worn.
@Suite struct ThemeSwitch {
    @Test func switchThemeFromLightTakesTurnsWithDarkAndLeavesContrastOff() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{ "format": 1, "theme": "light" }"#.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let app = try DrivenApp(["--settings", folder.path, "--page", "tokens", "--still"])
        #expect(try app.worn() == "light off")
        var seen: [String] = []
        for _ in 0..<4 {
            try app.switchTheme()
            seen.append(try app.worn())
        }
        #expect(seen == ["dark off", "light off", "dark off", "light off"])
    }

    @Test func switchThemeOnTheLookPageFromLightWearsDark() throws {
        let app = try DrivenApp(["--page", "look", "--still"])
        try app.ok("wait")
        try app.ok("key tab")
        try app.ok("key ↓")
        try app.ok("key ↓")
        #expect(try app.stats()["theme"] == "light")
        var seen: [String] = []
        for _ in 0..<4 {
            try app.switchTheme()
            seen.append(try app.stats()["theme"] ?? "none")
        }
        #expect(seen == ["dark", "light", "dark", "light"])
    }

    // From the same worn `light-contrast`, reached by key 4 or by ⌘Z, the switch wears the same next theme.
    @Test func theNextThemeDependsOnlyOnTheThemeWorn() throws {
        let app = try DrivenApp()
        try app.ok("key 4")
        #expect(try app.worn() == "light-contrast on")
        try app.switchTheme()
        #expect(try app.worn() == "dark-contrast on")
        try app.ok("key ⌘Z")
        #expect(try app.worn() == "light-contrast on")
        try app.switchTheme()
        #expect(try app.worn() == "dark-contrast on")
        try app.switchTheme()
        #expect(try app.worn() == "light-contrast on")
    }
}
