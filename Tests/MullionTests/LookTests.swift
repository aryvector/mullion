import AppKit
import Testing

@testable import Mullion

// SPEC section 9, "Themes": following the system, a pinned theme, more contrast, and one notice per switch.

@MainActor private final class Listener: ThemeWatcher {
    var heard: [String] = []
    func themeChanged(to theme: Theme) { heard.append(theme.name) }
}

@MainActor @Suite struct LookFollowsAndSwitches {
    let tokens: TokenSet

    init() throws { tokens = try TokenSet.bundled() }

    private func look(dark: Bool, contrast: Bool = false) throws -> Look {
        try #require(Look(tokens: tokens, systemIsDark: dark, systemWantsContrast: contrast))
    }

    @Test func byDefaultItFollowsTheSystemWithLightByDayAndDarkByNight() throws {
        let look = try look(dark: true)
        #expect(look.theme.name == "dark")
        look.systemChanged(isDark: false, wantsContrast: false)
        #expect(look.theme.name == "light")
    }

    @Test func theUserCanChooseOtherDayAndNightThemes() throws {
        let look = try look(dark: false)
        #expect(look.choose(.followSystem(day: "light-contrast", night: "dark")))
        #expect(look.theme.name == "light-contrast")
        look.systemChanged(isDark: true, wantsContrast: false)
        #expect(look.theme.name == "dark")
    }

    @Test func aPinnedThemeStaysWhateverTheSystemSays() throws {
        let look = try look(dark: true)
        #expect(look.choose(.pinned("light")))
        look.systemChanged(isDark: true, wantsContrast: false)
        look.systemChanged(isDark: false, wantsContrast: false)
        #expect(look.theme.name == "light")
    }

    @Test func theSystemsIncreaseContrastWearsTheTwin() throws {
        #expect(try look(dark: true, contrast: true).theme.name == "dark-contrast")
        let look = try look(dark: false)
        look.systemChanged(isDark: false, wantsContrast: true)
        #expect(look.theme.name == "light-contrast")
    }

    @Test func theAppsOwnMoreContrastWearsTheTwin() throws {
        let look = try look(dark: true)
        look.setMoreContrast(true)
        #expect(look.theme.name == "dark-contrast")
        look.setMoreContrast(false)
        #expect(look.theme.name == "dark")
    }

    @Test func aThemeWithoutATwinIsCorrectedWhileItIsWorn() throws {
        let file = Data(
            "{ \"format\": 1, \"name\": \"dusk\", \"parent\": \"dark\", \"color.accent\": \"#ffcc00\" }".utf8)
        let look = try #require(
            Look(tokens: try tokens.adding(theme: file), systemIsDark: true, systemWantsContrast: false))
        #expect(look.choose(.pinned("dusk")))
        let plain = look.theme[.muted]
        look.setMoreContrast(true)
        #expect(look.theme.name == "dusk")
        #expect(look.theme[.muted] != plain)
        #expect(look.theme[.muted].contrast(with: look.theme[.bg]) >= 7)
    }

    @Test func anUnknownThemeIsRefusedAndNothingChanges() throws {
        let look = try look(dark: true)
        #expect(!look.choose(.pinned("nowhere")))
        #expect(!look.choose(.followSystem(day: "light", night: "nowhere")))
        #expect(look.theme.name == "dark")
        #expect(look.choice == .followSystem(day: "light", night: "dark"))
    }

    @Test func everyWatcherHearsASwitchOnce() throws {
        let look = try look(dark: true)
        let (first, second) = (Listener(), Listener())
        look.watch(first)
        look.watch(second)
        look.choose(.pinned("light"))
        #expect(first.heard == ["light"])
        #expect(second.heard == ["light"])
    }

    // SPEC section 6 and 15: setting what is already there does nothing, so nothing redraws.
    @Test func wearingTheSameThemeAgainTellsNobody() throws {
        let look = try look(dark: true)
        let listener = Listener()
        look.watch(listener)
        look.choose(.pinned("dark"))
        look.systemChanged(isDark: true, wantsContrast: false)
        look.setMoreContrast(false)
        #expect(listener.heard.isEmpty)
    }

    // SPEC 15, "No leaks": a part that leaves is freed with its watchers. A look holds no watcher, and forgets
    // one that is gone at the next switch.
    @Test func aWatcherThatIsGoneIsForgotten() throws {
        let look = try look(dark: true)
        let stays = Listener()
        look.watch(stays)
        weak var gone: Listener?
        do {
            let listener = Listener()
            look.watch(listener)
            gone = listener
            #expect(look.watcherCount == 2)
        }
        #expect(gone == nil, "the look holds its watcher")
        look.choose(.pinned("light"))
        #expect(look.watcherCount == 1)
        #expect(stays.heard == ["light"])
    }

    // The system's setting reaches the look by itself: the app's appearance is watched, nothing polls.
    @Test func theSystemsDarkOrLightSettingReachesTheLook() throws {
        let app = NSApplication.shared
        defer { app.appearance = nil }
        app.appearance = NSAppearance(named: .aqua)
        let look = try #require(Look(tokens: tokens, systemIsDark: SystemLook.isDark, systemWantsContrast: false))
        let system = SystemLook(telling: look)
        #expect(look.theme.scheme == .light)
        app.appearance = NSAppearance(named: .darkAqua)
        #expect(look.theme.scheme == .dark)
        app.appearance = NSAppearance(named: .aqua)
        #expect(look.theme.scheme == .light)
        withExtendedLifetime(system) {}
    }
}
