import Foundation

/// Hears when the theme changes. A surface is one; so is anything else that holds drawn state.
@MainActor package protocol ThemeWatcher: AnyObject {
    func themeChanged(to theme: Theme)
    /// The user's choice changed and the colours did not, as from "follow the system" to the theme that is worn:
    /// what shows the choice shows the new one, and nothing else is drawn again.
    func choiceChanged()
    /// The system is short of memory: what the watcher keeps only to be quicker is let go of.
    func memoryIsShort()
}

extension ThemeWatcher {
    package func choiceChanged() {}
    package func memoryIsShort() {}
}

/// Which theme an app wears (spec section 4, `theme`, and section 9, "Themes").
///
/// ```swift
/// struct Notes: App {
///     var theme: ThemeChoice { .pinned("dark") }
///     var window: Window { Window("notes") { Rule() } }
/// }
/// ```
///
/// It is where the app starts from. What the user chooses later is kept in the settings and wins.
///
/// Cost: two names.
public enum ThemeChoice: Equatable, Sendable {
    /// Follow the system's dark or light setting with these two themes.
    case followSystem(day: String = "light", night: String = "dark")
    /// Wear this theme whatever the system says.
    case pinned(String)
}

/// The theme the app wears now, and what decides it: the user's choice, the system's dark or light setting, and
/// "more contrast" (spec section 9, "Themes").
///
/// A switch tells every watcher once. Setting what is already worn tells nobody, so nothing redraws.
@MainActor package final class Look {
    package private(set) var tokens: TokenSet
    /// The faces made so far, shared by everything this look dresses.
    let fonts: FontBook
    /// A text of the app as it is spoken: looked up in the app's table, in the case it was written in.
    /// The answer is kept: a layout asks for the name of every part, and the look-ups were a third of its time.
    func written(_ text: String) -> String {
        if let known = known[text] { return known }
        let written = words.localizedString(forKey: text, value: text, table: nil)
        guard text.utf8.count <= Self.longestKnown else { return written }
        // A running clock is a new text with every frame: what is kept has an end.
        if known.count >= Self.mostKnown { known.removeAll(keepingCapacity: true) }
        known[text] = written
        return written
    }

    /// The texts looked up so far.
    private(set) var known: [String: String] = [:]
    static let mostKnown = 1_000
    /// In bytes. A longer text is one to read, and no name.
    static let longestKnown = 200

    /// A label as it is shown: in the case the theme asks for (spec section 10).
    func shown(_ written: String) -> String {
        guard theme.textCase == .lower else { return written }
        guard written.contains(where: Key.heldSigns.contains) else { return written.lowercased() }
        // A key keeps the letter the system writes it with: "⌘C" in a sentence, never "⌘c".
        var afterSign = false
        return written.reduce(into: "") { shown, letter in
            shown += afterSign ? String(letter) : letter.lowercased()
            afterSign = Key.heldSigns.contains(letter)
        }
    }

    /// The decoded pictures, shared by everything this look dresses.
    let pictures = PictureShelf()

    /// Empties every cache: called when the system is short of memory (spec section 15).
    func giveBack() {
        fonts.giveBack()
        pictures.giveBack()
        known = [:]
        watchers.removeAll { $0.watcher == nil }
        for entry in watchers { entry.watcher?.memoryIsShort() }
    }
    /// Where the app's strings table is (spec section 10).
    package var words = Bundle.main { didSet { known = [:] } }
    package private(set) var choice = ThemeChoice.followSystem()
    package private(set) var theme: Theme { didSet { fonts.isMedium = theme.scheme == .dark } }
    /// The app's own "more contrast" setting. The system's setting counts as well.
    package private(set) var ownContrast = false
    /// True while the system's "reduce motion" is on: nothing moves by itself (spec section 13). A change is told like a
    /// change of theme, so everything is laid out and drawn again.
    package var reducesMotion = false {
        didSet {
            guard reducesMotion != oldValue else { return }
            tellWatchers()
        }
    }
    /// True while the system's setting shows scroll bars always; else they show while an area scrolls or the
    /// pointer is over it (CONTROLS, "Scroll").
    package var barsAlwaysShow = false {
        didSet {
            guard barsAlwaysShow != oldValue else { return }
            tellWatchers()
        }
    }
    /// The step of the text size setting, counted from the smallest (spec section 5, "Text can grow"). Nil
    /// until one is chosen: text then has the size the theme gives it.
    package private(set) var textStep: Int?
    /// Whether tooltips show (`App.tooltips`). Nil is always.
    var tooltips: Reading<Bool>?
    /// The text size the app calls 100% (`App.textScale`): the steps of the setting go from there.
    var textScale = 1.0 { didSet { if textScale != oldValue { wear() } } }
    /// The theme the app starts with, before the user chose one.
    var first = ThemeChoice.followSystem()
    /// True while the user's choices make another look than the app starts with. The step of the size the theme gives its
    /// texts is no change.
    var isChanged: Bool {
        let steps = theme.textSteps
        let factor = textStep.flatMap { steps.indices.contains($0) ? steps[$0] : nil } ?? 1
        return choice != first || ownContrast || factor != 1
    }

    /// Puts back the look the app starts with, as one change.
    func wearFirst() {
        textStep = nil
        take(Worn(choice: first, ownContrast: false))
    }

    /// Called when the user's own choice changed: the theme, "more contrast" or the text size. Not called when
    /// the system's setting did.
    var chosen: (() -> Void)?

    private var systemIsDark: Bool
    private var systemWantsContrast: Bool
    private var watchers: [Weak] = []

    #if DEBUG
        /// How many watchers are listed, for the test that a watcher that is gone is forgotten.
        var watcherCount: Int { watchers.count }
    #endif

    private struct Weak {
        weak var watcher: (any ThemeWatcher)?
    }

    /// A set without the two themes the default choice names starts pinned to its first theme. Fails only
    /// for a set with no theme at all, which no reader makes.
    package init?(tokens: TokenSet, systemIsDark: Bool, systemWantsContrast: Bool) {
        self.tokens = tokens
        self.systemIsDark = systemIsDark
        self.systemWantsContrast = systemWantsContrast
        if let theme = Self.resolve(choice, tokens, dark: systemIsDark, contrast: systemWantsContrast) {
            self.theme = theme
        } else if let first = tokens.themeNames.first,
            let theme = tokens.theme(first, moreContrast: systemWantsContrast)
        {
            choice = .pinned(first)
            self.theme = theme
        } else {
            return nil
        }
        fonts = FontBook(isMedium: theme.scheme == .dark)
    }

    private static func resolve(_ choice: ThemeChoice, _ tokens: TokenSet, dark: Bool, contrast: Bool) -> Theme? {
        switch choice {
        case .followSystem(let day, let night): tokens.theme(dark ? night : day, moreContrast: contrast)
        case .pinned(let name): tokens.theme(name, moreContrast: contrast)
        }
    }

    /// The themes a choice names that the set does not have.
    func missing(in choice: ThemeChoice) -> [String] {
        let names =
            switch choice {
            case .followSystem(let day, let night): [day, night]
            case .pinned(let name): [name]
            }
        return names.filter { tokens.theme($0) == nil }
    }

    /// Takes the choice. Answers false, and changes nothing, when it names a theme the set does not have.
    @discardableResult package func choose(_ new: ThemeChoice) -> Bool {
        guard missing(in: new).isEmpty else { return false }
        choice = new
        wearChosen()
        return true
    }

    /// What "switch theme" changes, noted as one, so that a step of undo puts back both.
    private struct Worn: Equatable {
        let choice: ThemeChoice
        let ownContrast: Bool
    }

    private var worn: Worn { Worn(choice: choice, ownContrast: ownContrast) }

    /// The command "switch theme": the theme after the worn one among the themes the theme picker lists, a twin
    /// counting as its theme, and the first after the last. "More contrast" stays as the switch shows it, so
    /// `dark` and `light` take turns, and `dark-contrast` and `light-contrast` while it is on. What it replaces
    /// is noted, so that a step of undo puts it back.
    func wearNext() {
        let names = tokens.themeNames.filter { tokens.twinned($0) == nil }
        guard let at = names.firstIndex(of: tokens.twinned(theme.name) ?? theme.name) else { return }
        History.recording?.note(self, was: worn) { [weak self, worn] in
            self.flatMap { $0.worn == worn ? nil : $0.worn }
        }
        take(Worn(choice: .pinned(names[(at + 1) % names.count]), ownContrast: showsMoreContrast))
    }

    /// Wears a noted choice and "more contrast" at once, and keeps them with the settings.
    private func take(_ new: Worn) {
        choice = new.choice
        ownContrast = new.ownContrast
        wearChosen()
    }

    package func setMoreContrast(_ on: Bool) {
        ownContrast = on
        wearChosen()
    }

    /// What every "more contrast" switch shows: on while the app's own setting is, and while a twin is worn by
    /// its own name, as a settings file may ask for.
    package var showsMoreContrast: Bool {
        if case .pinned(let name) = choice, tokens.twinned(name) != nil { return true }
        return ownContrast
    }

    /// True while the user has more contrast, asked for here or in the system.
    var wantsContrast: Bool { showsMoreContrast || systemWantsContrast }

    /// What every "more contrast" switch does: a twin worn by its own name gives way to its theme, and the app's
    /// own setting says the rest.
    package func switchMoreContrast(_ on: Bool) {
        if case .pinned(let name) = choice, let base = tokens.twinned(name) { choose(.pinned(base)) }
        setMoreContrast(on)
    }

    /// Takes a step of the text size setting, counted from the smallest. Nil gives text the theme's own size.
    package func setTextStep(_ step: Int?) {
        textStep = step
        wearChosen()
    }

    /// Takes a theme file while the app runs and answers the name of its theme, which can then be chosen. A
    /// broken file is refused with what is wrong and on which line, and the app keeps what it has and wears.
    /// The file is read away from the main thread, which never waits for a disk (spec section 15).
    @discardableResult package func add(themeAt file: URL) async throws(TokenProblem) -> String {
        let read = await Task.detached { Self.read(file) }.value
        if read.onMain { themeFilesReadOnMain += 1 }
        return try add(theme: read.data.get())
    }

    /// The bytes of a file, or why it was not read, and whether the main thread did the reading.
    private nonisolated static func read(_ file: URL) -> (data: Result<Data, TokenProblem>, onMain: Bool) {
        (Result { () throws(TokenProblem) in try TokenSet.contents(of: file) }, Thread.isMainThread)
    }

    /// How many theme files were read on the main thread while the app ran, for the test of "the main thread
    /// never waits".
    private(set) var themeFilesReadOnMain = 0

    /// Takes a theme whose file was read already.
    @discardableResult func add(theme data: Data) throws(TokenProblem) -> String {
        let before = Set(tokens.themeNames)
        tokens = try tokens.adding(theme: data)
        return tokens.themeNames.first { !before.contains($0) } ?? ""
    }

    /// Takes the app's tokens as they are now. The choice stays; one that names a theme that is gone gives way to the one the
    /// app starts with.
    func take(_ new: TokenSet) {
        tokens = new
        if !missing(in: choice).isEmpty {
            choice = missing(in: first).isEmpty ? first : new.themeNames.first.map(ThemeChoice.pinned) ?? choice
            wearChosen()
        } else if !wear() {
            for entry in watchers { entry.watcher?.choiceChanged() }
        }
    }

    func systemChanged(isDark: Bool, wantsContrast: Bool) {
        systemIsDark = isDark
        systemWantsContrast = wantsContrast
        wear()
    }

    package func watch(_ watcher: any ThemeWatcher) {
        watchers.removeAll { $0.watcher == nil }
        watchers.append(Weak(watcher: watcher))
    }

    /// Wears what the user chose, tells it to all that shows the choice, and keeps it with the settings.
    private func wearChosen() {
        if !wear() { for entry in watchers { entry.watcher?.choiceChanged() } }
        chosen?()
    }

    /// Answers whether the theme changed, and with it whether the watchers were told.
    @discardableResult private func wear() -> Bool {
        let contrast = ownContrast || systemWantsContrast
        guard var new = Self.resolve(choice, tokens, dark: systemIsDark, contrast: contrast) else { return false }
        let step = textStep.flatMap { asked in
            new.textSteps.indices.last.map { new.textSteps[min(max(asked, 0), $0)] }
        }
        new = new.scaled(by: textScale, step: step ?? 1)
        guard new.name != theme.name || new.values != theme.values else { return false }
        theme = new
        tellWatchers()
        return true
    }

    private func tellWatchers() {
        watchers.removeAll { $0.watcher == nil }
        for entry in watchers { entry.watcher?.themeChanged(to: theme) }
    }
}

extension Look: Restored {
    var standing: Any { worn }

    /// Undo and redo of "switch theme": the choice and "more contrast" it noted are taken again, and kept with
    /// the settings.
    func hold(_ old: Any) -> Bool {
        guard let old = old as? Worn else {
            Mistake.found(Words.undoOfAnotherKind)
            return false
        }
        // Its theme may be gone since.
        guard old != worn, missing(in: old.choice).isEmpty else { return false }
        choice = old.choice
        ownContrast = old.ownContrast
        return true
    }

    func tellHeld() { wearChosen() }
}
