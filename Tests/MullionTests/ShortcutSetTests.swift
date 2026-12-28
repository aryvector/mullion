import AppKit
import Carbon.HIToolbox
import Testing

@testable import Mullion

// SPEC 7: "Shortcut sets are named lists of id and keys in one readable text file. A clash is never silent.
// Two commands on one key in the same place is reported when the set is loaded, and shown in the editor. Keys
// the system keeps are refused. Mullion reads the keys macOS keeps for itself from the system while the app
// runs (`CopySymbolicHotKeys`) ... and adds a short fixed list for what that list leaves out. A set or the
// shortcuts editor that asks for one is refused, with the reason."
// CONTROLS, "Shortcuts editor": "Sets are text files of id and key; they can be exported and imported."

@MainActor @Suite struct ShortcutSets {
    /// The system keeps ⌃↩ and ⌘space here, whatever this Mac's own settings say.
    static let system = SystemKeys { [Key.return.holding(.control), Key.space.holding(.command)] }

    private func commands(_ ran: @escaping @MainActor (String) -> Void = { _ in }) -> @MainActor () -> [Command] {
        {
            [
                Command("clip.split", name: "Split clip", key: .command("k")) { ran("split") },
                Command("clip.slip", name: "Slip clip", key: Key("y"), keys: [.command("y")]) { ran("slip") },
                Command("clip.trim", name: "Trim clip", key: Key("t")) { ran("trim") },
                Command("clip.join", name: "Join clips") { ran("join") },
            ] + Standard.commands.map(\.id).map(Command.remove)
        }
    }

    private func book(_ shortcuts: Shortcuts, _ ran: @escaping @MainActor (String) -> Void = { _ in }) -> CommandBook {
        CommandBook(shortcuts: shortcuts, commands(ran))
    }

    @Test func aKeyIsWrittenAsItsSignsAndItsNameAndReadBackTheSame() {
        let keys: [(Key, String)] = [
            (.command("k"), "⌘K"), (Key("z", [.command, .shift]), "⇧⌘Z"), (Key.return.holding(.control), "⌃return"),
            (.function(5), "F5"), (.space, "space"), (Key("7", [.option, .control]), "⌃⌥7"), (Key("/"), "/"),
            (Key.left.holding([.shift, .option]), "⌥⇧left"), (Key("f"), "F"), (.pageDown, "pagedown"),
            (Key("ö", .command), "⌘Ö"),
        ]
        for (key, text) in keys {
            #expect(key.written == text)
            #expect(Key(written: text) == key)
        }
        // A file is not trusted: a text that names no key gives none.
        for text in ["", "⌘", "⌘⌘K", "KK", "F13", "F01", "f0", "⌘ ", "⌘\n", "⌘\u{7}", "⌘return2", "⌘⇧⌥⌃⌘K"] {
            #expect(Key(written: text) == nil, "\(text.debugDescription) was read as a key")
        }
        #expect(Key(written: String(repeating: "⌘", count: 5000)) == nil)
    }

    @Test func aSetGivesItsKeysAndEveryOtherCommandKeepsItsOwnUnlessTheSetUsesThem() {
        // "Left hand" gives split the key T, which is trim's own: trim, not named in the set, has none.
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("t"), Key("g")], "clip.slip": []])
        let shortcuts = Shortcuts(builtIn: [left], system: Self.system)
        let book = book(shortcuts)
        #expect(book.keys(of: "clip.split") == [.command("k")] && book.keys(of: "clip.trim") == [Key("t")])
        shortcuts.choose("Left hand")
        #expect(book.keys(of: "clip.split") == [Key("t"), Key("g")])
        #expect(book.keys(of: "clip.slip").isEmpty && book.keys(of: "clip.trim").isEmpty)
        #expect(book.command(for: Key("t"))?.id == "clip.split" && book.command(for: .command("k")) == nil)
        #expect(book.resolved.clashes.isEmpty)
        shortcuts.choose(nil)
        #expect(book.keys(of: "clip.slip") == [Key("y"), .command("y")])
        // A name no set has changes nothing.
        shortcuts.choose("Right hand")
        #expect(shortcuts.active == nil)
    }

    // CONTROLS, "Shortcuts editor": "A select for the shortcut set." The set that is chosen gives every shown
    // key at once, and the key that runs.
    @Test func switchingSetsChangesEveryShownKeyAtOnceAndTheKeyThatRuns() throws {
        var ran: [String] = []
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("s")]])
        let shortcuts = Shortcuts(builtIn: [left], system: Self.system)
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        surface.commands = book(shortcuts) { ran.append($0) }
        surface.adopt(Column { Button(command: "clip.split") }.build())
        surface.layoutSubtreeIfNeeded()
        let button = try #require(surface.root?.children.first as? ButtonNode)
        #expect(button.shownKey == .command("k"))
        var told = 0
        let watch = surface.commands?.watch { told += 1 }
        shortcuts.choose("Left hand")
        #expect(button.shownKey == Key("s") && told == 1)
        #expect(surface.keyPressed(Key("s")) && !surface.keyPressed(.command("k")) && ran == ["split"])
        _ = watch
    }

    @Test func aClashIsNeverSilent() {
        let both = ShortcutSet("Both", keys: ["clip.split": [Key("j")], "clip.join": [Key("j")]])
        let shortcuts = Shortcuts(builtIn: [both], active: "Both", system: Self.system)
        let book = book(shortcuts)
        #expect(book.resolved.clashes == [.init(key: Key("j")): ["clip.split", "clip.join"]])
        // The first one runs, and the line names both and says which.
        #expect(book.command(for: Key("j"))?.id == "clip.split")
        #expect(
            book.problems { $0 } == [
                "J is the key for both Split clip and Join clips. It runs Split clip. "
                    + "Give one of them another key."
            ])
        // Two commands of the app with one key of their own are a clash as well.
        let twice = CommandBook(shortcuts: Shortcuts(system: Self.system)) {
            [Command("a.one", name: "One", key: Key("o")) {}, Command("a.two", name: "Two", key: Key("o")) {}]
                + Standard.commands.map(\.id).map(Command.remove)
        }
        #expect(twice.resolved.clashes == [.init(key: Key("o")): ["a.one", "a.two"]])
    }

    // The same with many: the line names them all, as far as a line goes, and says how many more there are.
    @Test func aClashOfManyCommandsNamesThemAll() {
        func problems(_ count: Int) -> [String] {
            CommandBook(shortcuts: Shortcuts(system: Self.system)) {
                (1...count).map { Command("a.\($0)", name: "Do \($0)", key: Key("j")) {} }
                    + Standard.commands.map(\.id).map(Command.remove)
            }.problems { $0 }
        }
        #expect(
            problems(3) == [
                "J is the key for each of these: Do 1, Do 2, Do 3. It runs Do 1. Give the others another key."
            ])
        #expect(
            problems(11) == [
                "J is the key for each of these: Do 1, Do 2, Do 3, Do 4, Do 5, Do 6, Do 7, Do 8 and 3 more. It runs Do 1. "
                    + "Give the others another key."
            ])
    }

    // "A clash is never silent": a set that gives one command the own key of another, which it does not
    // name, leaves that other without it. That is said when the set is loaded, and shown in the editor.
    @Test func aKeyASetTakesFromACommandItDoesNotNameIsSaid() {
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("t")]])
        let book = book(Shortcuts(builtIn: [left], active: "Left hand", system: Self.system))
        #expect(book.keys(of: "clip.split") == [Key("t")] && book.keys(of: "clip.trim").isEmpty)
        #expect(
            book.problems { $0 } == [
                "T is the key for Split clip in this set, so Trim clip does not have it. "
                    + "Choose another key for one of them."
            ])
        let lines = book.lines(finding: "", written: { $0 })
        #expect(lines.first { $0.id == "clip.split" }?.clash == "Trim clip")
        #expect(lines.first { $0.id == "clip.trim" }?.clash == "Split clip")
        // A set that names the other command, as the editor's "take it over" writes it, has said it itself.
        let asked = ShortcutSet("Asked", keys: ["clip.split": [Key("t")], "clip.trim": []])
        #expect(self.book(Shortcuts(builtIn: [asked], active: "Asked", system: Self.system)).problems { $0 } == [])
    }

    // SPEC 7: "Keys the system keeps are refused. … A set or the shortcuts editor that asks for one is
    // refused, with the reason." A file written by hand holds a key as the editor shows it: ⌘⇥ is command
    // tab, which macOS keeps.
    @Test func aKeyWrittenByItsSignIsTheKeyAndIsRefusedWhereMacOSKeepsIt() throws {
        #expect(Key(written: "⌘⇥") == Key.tab.holding(.command) && Key(written: "⌃↩") == Key.return.holding(.control))
        let text = #"{"format": 1, "name": "Hand", "keys": {"clip.join": ["⌘⇥"]}}"#
        let shortcuts = Shortcuts(system: Self.system)
        let book = book(shortcuts)
        try shortcuts.take(file: Data(text.utf8))
        #expect(book.keys(of: "clip.join").isEmpty)
        #expect(
            book.problems { $0 } == [
                "macOS keeps ⌘⇥ for itself, so Join clips does not have it. Choose another key for it."
            ])
    }

    // An error is never swallowed. A set that could not be kept is not taken: its name is cut to what the settings
    // file holds, and past the most sets an import is refused with the reason.
    @Test func aSetThatCouldNotBeKeptIsNotTaken() throws {
        let long = String(repeating: "n", count: TokenNames.longestName)
        let text = #"{"format": 1, "name": "\#(long)", "keys": {}}"#
        let shortcuts = Shortcuts(system: Self.system)
        for _ in 0..<3 { try shortcuts.take(file: Data(text.utf8)) }
        #expect(Set(shortcuts.own.map(\.name)).count == 3)
        #expect(shortcuts.own.allSatisfy { SetFile($0).isSound })
        let small = #"{"format": 1, "name": "Mine", "keys": {}}"#
        for _ in 3..<Shortcuts.mostOwn { try shortcuts.take(file: Data(small.utf8)) }
        #expect(shortcuts.own.count == Shortcuts.mostOwn)
        #expect(throws: SetProblem.tooMany) { try shortcuts.take(file: Data(small.utf8)) }
        #expect(shortcuts.own.count == Shortcuts.mostOwn)
        #expect(
            SetProblem.tooMany.message == "There is no room for another shortcut set, so this one was not imported.")
    }

    // SPEC 7: "Mullion reads the keys macOS keeps for itself from the system while the app runs
    // (`CopySymbolicHotKeys`), since they follow the user's own settings". They are read when a set comes into use
    // and when a key is recorded; a reload of the commands for another reason does not ask the system again, since
    // the main thread only draws and reacts.
    @Test func theSystemsKeysAreReadWhenTheSetChangesAndNotAtEveryReload() {
        var reads = 0
        let system = SystemKeys {
            reads += 1
            return []
        }
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("t")]])
        let shortcuts = Shortcuts(builtIn: [left], active: "Left hand", system: system)
        let book = book(shortcuts)
        #expect(reads == 1)
        book.add([Command("extra.one", name: "One") {}])
        book.add([Command("extra.two", name: "Two") {}])
        #expect(reads == 1)
        shortcuts.choose(nil)
        shortcuts.choose("Left hand")
        #expect(reads == 2)
    }

    // CONTROLS, "Shortcuts editor": "'reset all' for the set." A built-in set is not changed, so a change in one goes
    // into a copy. The spec has no rule on how many: here it is one copy. A copy that holds no change of the user's,
    // as after "reset all", is the one the next change goes into.
    @Test func aCopyWithoutAChangeIsUsedAgainAndSetsDoNotPileUp() {
        let shortcuts = Shortcuts(system: Self.system)
        let book = book(shortcuts)
        shortcuts.assign([Key("r")], to: "clip.trim", among: book.all, book.resolved)
        shortcuts.resetAll()
        shortcuts.choose(nil)
        shortcuts.assign([Key("s")], to: "clip.split", among: book.all, book.resolved)
        #expect(shortcuts.own.map(\.name) == ["Yours"] && shortcuts.active == "Yours")
        // A copy that holds a change is the user's own work: another change of the default makes a second.
        shortcuts.choose(nil)
        shortcuts.assign([Key("j")], to: "clip.join", among: book.all, book.resolved)
        #expect(shortcuts.own.map(\.name) == ["Yours", "Yours 2"])
    }

    // CONTROLS, "Shortcuts editor": "A search field that finds a command by name or by key, such as ⌘K." A
    // name of two words is found as it stands in the table, as command search finds it.
    @Test func aCommandIsFoundByItsWholeNameOfSeveralWords() {
        let book = book(Shortcuts(system: Self.system))
        func found(_ typed: String) -> [String] { book.lines(finding: typed, written: { $0 }).map(\.id) }
        let wanted = [
            "split clip": "clip.split", "Split Clip": "clip.split", "join clips": "clip.join", "slip c": "clip.slip",
            "lit cl": "clip.split",
        ]
        for (typed, id) in wanted {
            #expect(found(typed) == [id], "\(typed) found \(found(typed))")
        }
        #expect(found("clip").count == 4 && found("split join").isEmpty)
    }

    // CONTROLS, "Shortcuts editor": "A search field that finds a command by name or by key, such as ⌘K." A
    // keyboard types no ⌘: the key is found by its words too.
    @Test func aCommandIsFoundByItsKeyInWords() {
        let book = book(Shortcuts(system: Self.system))
        func found(_ typed: String) -> [String] { book.lines(finding: typed, written: { $0 }).map(\.id) }
        #expect(found("⌘K") == ["clip.split"])
        for typed in ["command k", "cmd k", "cmd+k", "Cmd-K"] {
            #expect(found(typed) == ["clip.split"], "\(typed) found \(found(typed))")
        }
        #expect(found("cmd y") == ["clip.slip"])
        // In the order a person says them, not only in the order the Mac writes the signs; and by some of
        // the words, such as the one key that is held.
        book.shortcuts.assign([Key("p", [.command, .shift])], to: "clip.join", among: book.all, book.resolved)
        book.shortcuts.assign([Key.up.holding([.option, .command])], to: "clip.trim", among: book.all, book.resolved)
        for typed in ["shift cmd p", "cmd shift p", "cmd+shift+p", "command shift P", "p shift"] {
            #expect(found(typed) == ["clip.join"], "\(typed) found \(found(typed))")
        }
        for typed in ["opt cmd up", "option command up", "alt cmd up arrow", "opt", "alt", "arrow"] {
            #expect(found(typed) == ["clip.trim"], "\(typed) found \(found(typed))")
        }
        #expect(found("cmd") == ["clip.split", "clip.slip", "clip.trim", "clip.join"])
        #expect(found("cmd shift q").isEmpty)
    }

    // CONTROLS, "Shortcuts editor": "A search field that finds a command by name or by key, such as `⌘K`." The
    // signs are found in the order a person presses them too, and mixed with words. A separator alone names no
    // key, so it finds none.
    @Test func aKeyIsFoundByItsSignsInAnyOrderAndMixedWithWords() {
        let book = book(Shortcuts(system: Self.system))
        func found(_ typed: String) -> [String] { book.lines(finding: typed, written: { $0 }).map(\.id) }
        book.shortcuts.assign([Key("p", [.command, .shift])], to: "clip.join", among: book.all, book.resolved)
        book.shortcuts.assign([Key.up.holding([.option, .command])], to: "clip.trim", among: book.all, book.resolved)
        for typed in ["⇧⌘P", "⌘⇧P", "⌘ shift p", "shift+⌘+p", "⇧ cmd p", "P⇧⌘"] {
            #expect(found(typed) == ["clip.join"], "\(typed) found \(found(typed))")
        }
        for typed in ["↑⌘⌥", "⌘ opt ↑"] {
            #expect(found(typed) == ["clip.trim"], "\(typed) found \(found(typed))")
        }
        for typed in ["+", "-", " + "] {
            #expect(found(typed).isEmpty, "\(typed) found \(found(typed))")
        }
    }

    // SPEC 7: "Shortcut sets are named lists of id and keys in one readable text file." What is written is
    // read back as the same key: a letter that has no capital of its own is written as it is.
    @Test func aLetterWithoutACapitalOfItsOwnIsWrittenAndReadBack() {
        for letter in ["ß", "ı", "µ"] as [Character] {
            let key = Key(letter, .command)
            #expect(Key(written: key.written) == key, "\(letter) was written as \(key.written)")
        }
    }

    @Test func aKeyTheSystemKeepsIsRefusedWithTheReason() {
        let bad = ShortcutSet(
            "Bad",
            keys: ["clip.split": [Key.space.holding(.command), Key("b")], "clip.join": [Key.tab.holding(.command)]])
        let book = book(Shortcuts(builtIn: [bad], active: "Bad", system: Self.system))
        #expect(book.keys(of: "clip.split") == [Key("b")] && book.keys(of: "clip.join").isEmpty)
        #expect(
            book.problems { $0 } == [
                "macOS keeps ⌘space for itself, so Split clip does not have it. Choose another key for it.",
                "macOS keeps ⌘⇥ for itself, so Join clips does not have it. Choose another key for it.",
            ])
    }

    // An error is never swallowed. Where the system's list cannot be read, the fixed list still holds, and it is said
    // once with the set's other problems.
    @Test func aListOfTheSystemsKeysThatCannotBeReadIsSaid() {
        var system = SystemKeys()
        system.switchedOn = { nil }
        #expect(system.all() == SystemKeys.fixed)
        let bad = ShortcutSet("Bad", keys: ["clip.split": [.command("h")], "clip.join": [Key.space.holding(.command)]])
        let book = book(Shortcuts(builtIn: [bad], active: "Bad", system: system))
        #expect(book.keys(of: "clip.split").isEmpty && book.keys(of: "clip.join") == [Key.space.holding(.command)])
        #expect(
            book.problems { $0 } == [
                "macOS keeps ⌘H for itself, so Split clip does not have it. Choose another key for it.",
                "The list of keys that macOS keeps for itself could not be read. A key of this set that is on it will not work.",
            ])
    }

    @Test func theSystemsOwnListIsReadByPlaceOnTheKeyboardAndOnlyWhatIsSwitchedOnCounts() {
        func entry(_ code: Int, _ held: Int, on: Bool) -> [String: Any] {
            [
                kHISymbolicHotKeyCode as String: code, kHISymbolicHotKeyModifiers as String: held,
                kHISymbolicHotKeyEnabled as String: on,
            ]
        }
        let keys = SystemKeys.keys(in: [
            entry(kVK_Return, controlKey, on: true), entry(kVK_Space, cmdKey, on: false),
            entry(kVK_ANSI_D, cmdKey | optionKey, on: true), entry(kVK_F3, controlKey | shiftKey, on: true),
            entry(999, cmdKey, on: true), ["other": 1], [kHISymbolicHotKeyCode as String: "x"],
        ])
        #expect(
            keys == [
                Key.return.holding(.control), Key("d", [.command, .option]),
                Key.function(3).holding([.control, .shift]),
            ])
        // What the list leaves out is kept by a fixed list.
        #expect(SystemKeys.fixed.contains(Key.tab.holding(.command)))
        #expect(Self.system.all().isSuperset(of: SystemKeys.fixed.union([Key.space.holding(.command)])))
        // The real list of this Mac is read without a fault. What it holds is the user's own setting.
        _ = SystemKeys.read()
    }

    // The system's list marks a key held with the globe key by the same bit that every function key and arrow has of
    // its own. A letter with it is the globe key's, and so is a plain arrow: those reach the app and are free. The
    // entries are those of macOS 27.
    @Test func aKeyMacOSKeepsWithTheGlobeKeyIsFreeWithoutIt() {
        let globe = 1 << 17
        func keys(_ code: Int, _ held: Int) -> Set<Key> {
            SystemKeys.keys(in: [
                [
                    kHISymbolicHotKeyCode as String: code, kHISymbolicHotKeyModifiers as String: held,
                    kHISymbolicHotKeyEnabled as String: true,
                ]
            ])
        }
        // Fill the window, centre it, the dock, the emoji: with the globe key.
        let letters = [
            kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_F, kVK_ANSI_H, kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_Q, kVK_ANSI_S,
            kVK_ANSI_Backslash, kVK_ANSI_Grave, kVK_Space, kVK_Escape, kVK_Return, kVK_Tab, kVK_Delete,
            kVK_ANSI_KeypadEnter, kVK_ANSI_1,
        ]
        for code in letters {
            #expect(keys(code, globe).isEmpty && keys(code, globe | controlKey).isEmpty, "place \(code)")
            #expect(keys(code, controlKey).count == 1, "place \(code)")
        }
        for arrow in [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow] {
            #expect(keys(arrow, globe).isEmpty && keys(arrow, globe | optionKey).isEmpty)
            #expect(keys(arrow, globe | controlKey | optionKey | shiftKey).isEmpty)
        }
        // Mission Control's keys, which no app gets, and one the user chose in its place.
        #expect(keys(kVK_LeftArrow, globe | controlKey) == [Key.left.holding(.control)])
        #expect(keys(kVK_UpArrow, globe | controlKey | shiftKey) == [Key.up.holding([.control, .shift])])
        #expect(keys(kVK_DownArrow, globe | cmdKey | optionKey) == [Key.down.holding([.command, .option])])
        #expect(keys(kVK_F11, globe) == [Key.function(11)])
        #expect(keys(kVK_F5, globe | cmdKey) == [Key.function(5).holding(.command)])
        #expect(keys(kVK_Home, globe | controlKey) == [Key.home.holding(.control)])
        // The zoom's own keys on the number pad.
        #expect(keys(kVK_ANSI_KeypadPlus, cmdKey | optionKey) == [Key("+", [.command, .option])])
        #expect(keys(kVK_ANSI_KeypadMultiply, cmdKey | optionKey) == [Key("*", [.command, .option])])
        #expect(keys(kVK_ANSI_KeypadMinus, cmdKey | optionKey) == [Key("-", [.command, .option])])
        #expect(keys(kVK_ANSI_Keypad1, controlKey) == [Key("1", .control)])
    }

    // A key changed in a set the app ships goes into a copy that is the user's own, named "Yours".
    @Test func changingAKeyOfABuiltInSetMakesACopyThatIsTheUsersOwn() {
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("s")]])
        let shortcuts = Shortcuts(builtIn: [left], active: "Left hand", system: Self.system)
        let book = book(shortcuts)
        var kept: (active: String?, own: [ShortcutSet])?
        shortcuts.keep = { kept = ($0, $1) }
        #expect(!shortcuts.canReset)
        // Join takes T, which is trim's: the key goes over, and trim has none.
        shortcuts.assign([Key("t")], to: "clip.join", among: book.all, book.resolved)
        #expect(shortcuts.active == "Yours" && shortcuts.names == [nil, "Left hand", "Yours"])
        #expect(shortcuts.builtIn == [left] && shortcuts.canReset)
        #expect(book.keys(of: "clip.join") == [Key("t")] && book.keys(of: "clip.trim").isEmpty)
        #expect(book.keys(of: "clip.split") == [Key("s")] && book.resolved.clashes.isEmpty)
        #expect(kept?.active == "Yours" && kept?.own.first?.from == "Left hand")
        // A second change goes into the same copy.
        shortcuts.assign([], to: "clip.split", among: book.all, book.resolved)
        #expect(shortcuts.names == [nil, "Left hand", "Yours"] && book.keys(of: "clip.split").isEmpty)
        // "Reset this key" gives a command the keys of the set the copy was made from; "reset all", all of them.
        shortcuts.reset("clip.split", among: book.all, book.resolved)
        #expect(book.keys(of: "clip.split") == [Key("s")] && book.keys(of: "clip.join") == [Key("t")])
        shortcuts.resetAll()
        #expect(book.keys(of: "clip.join").isEmpty && book.keys(of: "clip.trim") == [Key("t")])
        #expect(shortcuts.own.first?.keys == left.keys)
    }

    // CONTROLS, "Shortcuts editor": "Sets are text files of id and key; they can be exported and imported." A
    // set that is read back gives the same keys.
    @Test func aSetIsWrittenAsReadableTextAndReadBackGivesTheSameKeys() throws {
        let shortcuts = Shortcuts(system: Self.system)
        let book = book(shortcuts)
        shortcuts.assign([Key("s"), Key("k", [.command, .shift])], to: "clip.split", among: book.all, book.resolved)
        shortcuts.assign([], to: "clip.slip", among: book.all, book.resolved)
        let text = try #require(String(data: try shortcuts.exported(), encoding: .utf8))
        #expect(
            text == """
                {
                  "format" : 1,
                  "keys" : {
                    "clip.slip" : [

                    ],
                    "clip.split" : [
                      "S",
                      "⇧⌘K"
                    ]
                  },
                  "name" : "Yours"
                }
                """)
        let other = Shortcuts(system: Self.system)
        let there = self.book(other)
        #expect(try other.take(file: Data(text.utf8)).isEmpty)
        #expect(other.active == "Yours" && other.own.count == 1)
        for id in ["clip.split", "clip.slip", "clip.trim", "clip.join"] {
            #expect(there.keys(of: id) == book.keys(of: id))
        }
        // A second file of the same name is a second set: nothing of the user's is written over.
        #expect(try other.take(file: Data(text.utf8)).isEmpty)
        #expect(other.names == [nil, "Yours", "Yours 2"] && other.active == "Yours 2")
    }

    @Test func aFileThatIsNoSetIsRefusedAndAKeyThatCannotBeReadIsLeftOutAndSaid() throws {
        let shortcuts = Shortcuts(system: Self.system)
        func refused(_ text: String) -> SetProblem? {
            do {
                try shortcuts.take(file: Data(text.utf8))
                return nil
            } catch {
                return error
            }
        }
        #expect(
            refused("") == .notASet && refused("[]") == .notASet && refused("{\"format\":1,\"name\":\"a\"}") == .notASet
        )
        // A file says which format it is written in.
        #expect(refused("{\"name\":\"a\",\"keys\":{}}") == .notASet)
        #expect(refused("{\"format\":1,\"name\":\"\",\"keys\":{}}") == .notASet)
        #expect(refused("{\"format\":1,\"name\":\"a\",\"keys\":{\"x\":[\"K\"],\"x\":[\"J\"]}}") == .notASet)
        #expect(refused("{\"format\":1,\"name\":\"a\",\"keys\":{\"x\":\"K\"}}") == .notASet)
        #expect(refused("{\"format\":2,\"name\":\"a\",\"keys\":{}}") == .newer)
        #expect(refused("{\"format\":0,\"name\":\"a\",\"keys\":{}}") == .notASet)
        let long = String(repeating: "n", count: TokenNames.longestName + 1)
        #expect(refused("{\"format\":1,\"name\":\"\(long)\",\"keys\":{}}") == .notASet)
        let many = (0...SetFile.mostKeysRead).map { _ in "\"K\"" }.joined(separator: ",")
        #expect(refused("{\"format\":1,\"name\":\"a\",\"keys\":{\"x\":[\(many)]}}") == .notASet)
        #expect(refused(String(repeating: " ", count: SetFile.largestFile + 1)) == .tooLarge)
        #expect(shortcuts.own.isEmpty && shortcuts.active == nil)
        let notes = try shortcuts.take(
            file: Data("{\"format\":1,\"name\":\"mine\",\"keys\":{\"clip.split\":[\"⌘K\",\"⌘⌘\",\"S\",\"T\"]}}".utf8))
        // "None, one or two": a third key is not taken, and that is said too. SPEC 16: nothing of a file is
        // left out without a word.
        #expect(
            notes == [
                "The shortcut set mine holds a key that cannot be read: ⌘⌘. That key is left out.",
                "The shortcut set mine gives clip.split more than two keys. The first two are used.",
            ])
        #expect(shortcuts.own.first?.keys == ["clip.split": [.command("k"), Key("s")]])
    }

    // SPEC 4: "A file written by a newer Mullion is left as it is and nothing is written over it." A set
    // kept in the settings by a newer version of the app is used as far as it is read, and said.
    @Test func aKeptSetOfANewerVersionIsSaid() throws {
        let text = "{\"format\":2,\"name\":\"mine\",\"keys\":{\"clip.split\":[\"⌘K\"]}}"
        let file = try JSONDecoder().decode(SetFile.self, from: Data(text.utf8))
        let (set, notes) = file.read()
        #expect(set.keys == ["clip.split": [.command("k")]])
        #expect(
            notes == [
                "The shortcut set mine was written by a newer version of the app. "
                    + "It is used as far as this version reads it."
            ])
    }

    // A file is hostile input. A set that is wrong in every line says so in a few: the first notes, and how many more
    // there were. A file of 4,096 commands with 8 unread keys each would else make one message of two million
    // characters.
    @Test func aSetThatIsWrongInEveryLineSaysSoInAFewLines() throws {
        let keys = (0..<40).map { "\"c\($0)\":[\"⌘\",\"⌥\"]" }.joined(separator: ",")
        let file = try JSONDecoder().decode(
            SetFile.self, from: Data("{\"format\":1,\"name\":\"mine\",\"keys\":{\(keys)}}".utf8))
        let (set, notes) = file.read()
        #expect(set.keys.count == 40 && set.keys.values.allSatisfy(\.isEmpty))
        #expect(notes.count == SetFile.mostNotes + 1)
        #expect(notes.first == "The shortcut set mine holds a key that cannot be read: ⌘. That key is left out.")
        #expect(
            notes.last == "More lines of the shortcut set mine were not used as written. Notes not shown: 72.")
    }

    // The same: an id and a key out of the file stand in the notes without what hides or breaks a line, and cut.
    @Test func whatANoteQuotesOutOfASetIsCleanedAndCut() throws {
        let long = String(repeating: "n", count: 120)
        let text = #"{"format":1,"name":"mine","keys":{"a\u202E\n\#(long)":["a","b","c","\u001B\u202Eab"]}}"#
        let notes = try JSONDecoder().decode(SetFile.self, from: Data(text.utf8)).read().notes
        let id = "a" + String(repeating: "n", count: TokenNames.longestName - 1)
        #expect(notes == [Words.setKeyUnread("ab", set: "mine"), Words.setKeysOver(id, set: "mine")])
    }

    // SPEC 4, `settings`: what the user chose is kept between runs, in the app's one settings file.
    @Test func theUsersSetsAndTheSetInUseAreKeptBetweenRuns() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tokens = try TokenSet.bundled()
        // Each run has a look of its own, as each run of an app has: a look tells one program what was chosen.
        func start(_ sets: [ShortcutSet]) throws -> Program {
            let look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
            let settings = Settings(folder: folder)
            let shortcuts = Program.shortcuts(sets, kept: settings, system: Self.system)
            return Program(look: look, settings: settings, undo: .builtIn, driven: true, commands: book(shortcuts))
        }
        let left = ShortcutSet("Left hand", keys: ["clip.split": [Key("s")]])
        let first = try start([left])
        first.commands.shortcuts.choose("Left hand")
        first.settings.wait()
        let second = try start([left])
        #expect(second.commands.shortcuts.active == "Left hand" && second.commands.keys(of: "clip.split") == [Key("s")])
        let held = second.commands
        held.shortcuts.assign([Key("j", .command)], to: "clip.join", among: held.all, held.resolved)
        second.settings.wait()
        #expect(second.settings.problems.isEmpty)
        let third = try start([left])
        #expect(third.commands.shortcuts.active == "Yours" && third.commands.shortcuts.own.first?.from == "Left hand")
        #expect(third.commands.keys(of: "clip.join") == [.command("j")])
        #expect(third.commands.keys(of: "clip.split") == [Key("s")])
        // The file is text a person can read: the id and the key as a menu shows it.
        let text = String(decoding: try Data(contentsOf: folder.appendingPathComponent("settings.json")), as: UTF8.self)
        #expect(
            text.contains("\"clip.join\" : [\n") && text.contains("\"⌘J\"") && text.contains("\"keySet\" : \"Yours\""))
        // An app that no longer ships the set the user's copy was made from: the copy still holds its keys.
        let fourth = try start([])
        #expect(fourth.commands.shortcuts.active == "Yours" && fourth.commands.keys(of: "clip.split") == [Key("s")])
        fourth.commands.shortcuts.choose(nil)
        fourth.settings.wait()
        #expect(try start([]).commands.shortcuts.active == nil)
    }

    // SPEC 16: "A bad file (theme, settings, shortcut set, arrangement) is never trusted." The reader is fed broken
    // input, and must never crash, hang or over-read.
    @Test func theReaderOfASetHoldsAgainstBrokenInput() throws {
        var set = ShortcutSet("Left hand", keys: [:])
        for number in 0..<40 {
            set.keys["clip.command\(number)"] = [Key(Character(UnicodeScalar(UInt8(97 + number % 26))), .command)]
        }
        let good = [UInt8](try SetFile(set).text())
        var random = SeededRandom(state: 0x5E75)
        var taken = 0
        for round in 0..<4000 {
            let bytes =
                round % 8 == 0 ? (0..<64).map { _ in UInt8.random(in: 0...255, using: &random) } : mutate(good, &random)
            guard let file = try? SetFile.read(Data(bytes)) else { continue }
            taken += 1
            let (read, _) = file.read()
            #expect(file.isSound && read.keys.count <= SetFile.mostCommands)
            #expect(read.keys.values.allSatisfy { $0.count <= Command.mostKeys })
        }
        // Some broken files are still sets: a changed letter in a name is one.
        #expect(taken > 0)
    }
}
