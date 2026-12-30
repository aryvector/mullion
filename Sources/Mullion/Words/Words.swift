import Foundation

/// Every text Mullion itself can show, in one place.
///
/// Each text is its own key in the strings table (spec section 10), so a translation needs no code change.
enum Words {
    /// The library's name, written once: the texts below take it from here.
    static let mullion = "Mullion"

    /// What stands where a text was cut because it did not fit (spec section 10). A sign, not a word: it is
    /// the same in every language.
    static let cutMark = "…"

    /// Where the library's own strings table is: its bundle.
    static let table = Bundle.module

    private static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: table)
    }
}

// Texts about a tokens file or a theme file that cannot be read.
extension Words {
    static var jsonAfterEnd: String { text("There is more text after the end of the file's content. Remove it.") }
    static var jsonTooDeep: String { text("The file nests its content too deep to be a tokens file.") }
    static var jsonNoValue: String { text("A value is missing or is not written as JSON.") }
    static var jsonNoName: String { text("A name in quotes is expected here.") }
    static var jsonNoComma: String { text("A comma or a closing bracket is expected here.") }
    static var jsonOpenText: String { text("A text in quotes is not closed.") }
    static var jsonLongText: String { text("A text in quotes is too long.") }
    static var jsonBadText: String { text("A text in quotes holds a character that is not allowed there.") }
    static var jsonBadNumber: String { text("A number is not written as JSON allows.") }
    static func jsonTwice(_ name: String) -> String { text("The name \(name) is given twice. Keep one.") }
    static func jsonNoColon(_ name: String) -> String { text("A colon is expected after the name \(name).") }

    static func fileNotRead(_ reason: String) -> String { text("The file could not be read. \(reason)") }
    static var fileTooLarge: String { text("The file is too large to be a tokens file.") }
    static var notAFile: String { text("This is not a file that can be read as tokens. Choose a tokens file.") }
    static var fileNotObject: String { text("The file must hold one group in curly brackets.") }
    static var noFormat: String { text("The file does not say its format. Add \"format\": 1.") }
    static func newerFormat(_ format: Int) -> String {
        text("This file has format \(format), which is newer than this version of \(mullion) reads. Update the app.")
    }
    static func unknownName(_ name: String) -> String { text("The name \(name) is not known and was skipped.") }
    static func belongsInBase(_ name: String) -> String {
        text("\(name) is the same for every colour of a theme. Write it inside \"base\". It was skipped.")
    }
    static func belongsBesideBase(_ name: String) -> String {
        text("\(name) is a colour. Write it beside \"base\", not inside it. It was skipped.")
    }
    static func missingName(_ name: String, in place: String) -> String {
        text("\(place) does not give \(name). Add it.")
    }
    static func wrongValue(_ name: String, wants: String) -> String { text("\(name) must be \(wants).") }
    static func notGroup(_ name: String) -> String { text("\(name) must be a group in curly brackets.") }
    static func noToken(_ name: String, in theme: String) -> String {
        text("The theme \(theme) has no token named \(name) of this kind.")
    }
    static var fontsMissing: String { text("\(mullion)'s own fonts are missing from the app or were refused.") }
    static func blockNotMade(_ theme: String) -> String {
        text("No block was made: there is no theme named \(theme), or the scale is not above 0 or is over 1,000.")
    }
    static var dropWithoutButton: String {
        text(
            "An empty area takes dragged rows and has no button: a drag is never the only way. Give the area a button that does the same."
        )
    }

    static var partSizeNotANumber: String {
        text(
            "A part of the app's own asked for a size that is no number, has no end or is over 1,000,000,000 points: it is given none."
        )
    }

    static var moverBoxNotANumber: String {
        text("A mover of a part of the app's own stands in a box that is no number or has no end: it is not drawn.")
    }

    static var blockTargetRefused: String {
        text(
            "The block was not drawn: the processor cannot write its texture. Give a two-dimensional texture of one sample, in shared storage and not only for drawing to the screen."
        )
    }
    static var noThemes: String { text("The file holds no theme. Add one under \"themes\".") }
    static func mullionName(_ name: String) -> String {
        text(
            "\(name) is one of \(mullion)'s own names. An app's file adds names that start with app. and cannot replace others; a theme can."
        )
    }
    static func appNameInBoth(_ name: String) -> String { text("\(name) is given in base and in a theme. Keep one.") }
    static func unknownParent(_ name: String) -> String { text("The parent theme \(name) is not known.") }
    static func themeExists(_ name: String) -> String {
        text("A theme named \(name) is there already. Give this one another name.")
    }
    static func kindChanged(_ name: String) -> String { text("\(name) cannot change its kind of value in a theme.") }
    static var bundledMissing: String { text("\(mullion)'s own tokens file is missing from the app.") }

    static var wantsColor: String { text("a colour: #rrggbb, #rrggbbaa or rgba(r, g, b, a)") }
    static var wantsLength: String { text("a number from 0 to \(Int(TokenNames.largestNumber))") }
    static var wantsSize: String { text("a number above 0, up to \(Int(TokenNames.largestNumber))") }
    static var wantsText: String { text("a text in quotes") }
    static var wantsName: String { text("a plain name in quotes, at most \(TokenNames.longestName) characters") }
    static var wantsSteps: String { text("a list of four numbers above 0, up to \(Int(TokenNames.largestNumber))") }
    static var wantsCase: String { text("\"lower\" or \"as-written\"") }
    static var wantsFrame: String { text("\"system\" or \"drawn\"") }
    static var wantsEase: String { text("written as cubic-bezier(x1, y1, x2, y2), with x1 and x2 from 0 to 1") }
    static var wantsScheme: String { text("\"dark\" or \"light\"") }
    static var wantsFormat: String { text("a whole number, 1 or more") }
    static var wantsAppValue: String { text("a number up to \(Int(TokenNames.largestNumber)), a text or a colour") }
    static func theme(_ name: String) -> String { text("The theme \(name)") }
    static var base: String { text("The base group") }
    static var file: String { text("The file") }
}

// Texts about a mistake in an app's code (spec section 16).
extension Words {
    static func partNamesItself(_ part: String) -> String {
        text("The part \(part) names itself as its body. Name the parts it is made of.")
    }
    static func placeBeforeFirst(_ place: Int) -> String {
        text("The selected place \(place) is before the first row, so no row is selected. Use nil for no row.")
    }
    static var undoOfAnotherKind: String {
        text("An undo step holds a value of another kind than the value it belongs to. The step changes nothing.")
    }
    static func buttonWithoutStop(_ name: String) -> String {
        text("The button \(name) has a running value and no stop, so while it reads stop a press does nothing.")
    }
    static func notASpace(_ token: String) -> String {
        text("\(token) is no step of the space scale. A gap or padding takes one, such as space.4.")
    }
}

// Texts about the settings file.
extension Words {
    static func settingsBroken(_ aside: String) -> String {
        text(
            "The settings file could not be read, so the app starts with its usual settings. The file is kept as \(aside) when the settings are next saved."
        )
    }
    static func settingsPartly(_ names: String, _ aside: String) -> String {
        text(
            "Some values of the settings file could not be read and are left out. They stand under: \(names). The other settings are used. The file is kept as \(aside) when the settings are next saved."
        )
    }
    static func settingsMore(_ places: String, _ count: Int) -> String { text("\(places) and \(count) more") }
    static var settingsNewer: String {
        text(
            "The settings file was written by a newer version of this app. It is left as it is, and changes to the settings are not kept. Update the app."
        )
    }
    static func settingsNotKept(_ reason: String) -> String { text("The settings could not be saved. \(reason)") }
    static var settingsTooMuch: String { text("They hold a name or a list that is too long for the settings file.") }
    static func keptThemesGone(_ names: String, usual: Bool) -> String {
        usual
            ? text("No tokens file gives a theme that the settings name: \(names). The app wears its usual theme.")
            : text("No tokens file gives a theme that the settings name: \(names). It is left out.")
    }
    static func keptTextSize(_ asked: Int, last: Int) -> String {
        text("The settings ask for text size \(asked). The theme has sizes 0 to \(last), so the nearest one is used.")
    }
    static func themeNotKnown(_ name: String) -> String {
        text("The app asks for the theme \(name), which no tokens file gives. It wears its usual theme.")
    }
}

// Texts of the menu bar.
extension Words {
    static func about(_ app: String) -> String { text("About \(app)") }
    static func hide(_ app: String) -> String { text("Hide \(app)") }
    static var hideOthers: String { text("Hide Others") }
    static var showAll: String { text("Show All") }
    static func quit(_ app: String) -> String { text("Quit \(app)") }
    static var editMenu: String { text("Edit") }
    static var undo: String { text("Undo") }
    static var redo: String { text("Redo") }
    static var cut: String { text("Cut") }
    static var copy: String { text("Copy") }
    static var paste: String { text("Paste") }
    static var selectAll: String { text("Select All") }
    static var windowMenu: String { text("Window") }
    static var minimise: String { text("Minimise") }
    static var zoom: String { text("Zoom") }
    static var fullScreen: String { text("Enter or Exit Full Screen") }
    static var close: String { text("Close") }
    static var allToFront: String { text("Bring All to Front") }
    static var helpMenu: String { text("Help") }
}

// The names of the library's own commands and of the groups it knows (spec section 7).
extension Words {
    static var fileMenu: String { text("File") }
    static var viewMenu: String { text("View") }
    static var closeWindow: String { text("Close Window") }
    static var commandSearch: String { text("Command Search") }
    static var commandSearchHint: String { text("Finds a command by its name and runs it.") }
    static var settings: String { text("Settings…") }
    static var switchTheme: String { text("Switch Theme") }
    static var switchThemeHint: String { text("Wears the next theme.") }
    static var openMenu: String { text("Open the Menu for This") }
    static var openMenuHint: String { text("Opens the menu of the part that has the keyboard.") }
    static var undoOff: String { text("Nothing to undo.") }
    static var redoOff: String { text("Nothing to redo.") }
    static var zoomOff: String {
        text(
            "The system zooms only a window it resizes, and it does not resize a window worked by the test driver. Switch to a theme with the drawn frame to zoom it."
        )
    }
    static var zoomOffSmall: String { text("The window is as large as what is in it here.") }
    static var fullScreenOff: String {
        text("A window worked by the test driver stays out of sight, so it does not go to full screen.")
    }
    static var fullScreenOffCovered: String { text("This window covers the whole screen already.") }
    static var fullScreenOffInTool: String {
        text(
            "A tool window does not go to full screen. Go to full screen from the main window, and this one floats over it."
        )
    }
    static var editOff: String { text("The part that has the keyboard has no use for it now.") }
    static var moveRowsOff: String { text("Select a row that can move this way.") }
    static var panelsOff: String { text("This window has no panels.") }
    static var foldPanelOff: String { text("Put the keyboard in a panel first.") }
    static var workspacesOff: String { text("This window has no workspaces.") }
    static var workspacesShut: String { text("The workspaces cannot be used yet.") }
    static var noPanelsHere: String { text("This page has no panels to arrange.") }
    static func commandNotLibrarys(_ id: String) -> String {
        text("No command of the library has the id \(id). Nothing was renamed and no key was changed.")
    }
    static func nothingRemoved(_ id: String) -> String {
        text("No command of the library has the id \(id), so there is none to take away.")
    }
    static func commandTwice(_ id: String) -> String {
        text("The command id \(id) is given twice. The first one is used.")
    }
}

// Shortcut sets (spec section 7; CONTROLS, "Shortcuts editor").
extension Words {
    static var defaultSet: String { text("Default") }
    static var yourSet: String { text("Yours") }
    static var setTooLarge: String {
        text("The file is too large to be a shortcut set. Choose a file that was exported here.")
    }
    static var setTooMany: String {
        text("There is no room for another shortcut set, so this one was not imported.")
    }
    static var setNotASet: String { text("The file is not a shortcut set. Choose a file that was exported here.") }
    static var setNewer: String {
        text("The shortcut set was written by a newer version of the app. Update the app to use it.")
    }
    static func setKeyUnread(_ key: String, set: String) -> String {
        text("The shortcut set \(set) holds a key that cannot be read: \(key). That key is left out.")
    }
    static func setKeysOver(_ command: String, set: String) -> String {
        text("The shortcut set \(set) gives \(command) more than two keys. The first two are used.")
    }
    static func setMoreNotes(_ count: Int, set: String) -> String {
        text("More lines of the shortcut set \(set) were not used as written. Notes not shown: \(count).")
    }
    static func setNewerUsed(_ set: String) -> String {
        text(
            "The shortcut set \(set) was written by a newer version of the app. It is used as far as this version reads it."
        )
    }
    static func keyClash(_ key: String, runs: String, not other: String) -> String {
        text("\(key) is the key for both \(runs) and \(other). It runs \(runs). Give one of them another key.")
    }
    static func keyClash(_ key: String, runs: String, of names: String) -> String {
        text("\(key) is the key for each of these: \(names). It runs \(runs). Give the others another key.")
    }
    static func keyTaken(_ key: String, by runs: String, from other: String) -> String {
        text(
            "\(key) is the key for \(runs) in this set, so \(other) does not have it. Choose another key for one of them."
        )
    }
    static func keysReset(_ set: String) -> String {
        text("The keys of \(set) are as they were before you changed them. Undo brings yours back.")
    }
    static var changeShortcut: String { text("Change shortcut") }
    static func keyKept(_ key: String) -> String { text("macOS keeps \(key) for itself. Choose another key.") }
    static var menuKeyKept: String {
        text("macOS keeps the key that opens a menu for itself. Choose another key.")
    }
    static func keyOf(_ key: String, _ command: String) -> String { text("\(key) is the key for \(command).") }
    static func keyOfRefused(_ key: String, _ command: String) -> String {
        text("\(key) is the key for \(command). Choose another key.")
    }
    static func keyOfSaid(_ key: String, _ command: String) -> String {
        text(
            "\(key) is the key for \(command). Press return to take it over, or escape to keep the old one.")
    }
    static var takeOver: String { text("Take it over") }
    static var keepOld: String { text("Keep the old one") }
    static var systemKeysUnread: String {
        text(
            "The list of keys that macOS keeps for itself could not be read. A key of this set that is on it will not work."
        )
    }
    static func setKeyKept(_ key: String, for command: String) -> String {
        text("macOS keeps \(key) for itself, so \(command) does not have it. Choose another key for it.")
    }
}

// Command search (CONTROLS, "Command search").
extension Words {
    static var searchCommands: String { text("Search commands") }
    static var commands: String { text("Commands") }
    static func noCommands(_ typed: String) -> String { text("No commands match “\(typed)”") }
    /// Not shown: words of a question that say nothing about what is looked for, in small letters with a space between.
    static var smallWords: String {
        text("a an and are at can do does for from how i in is it my of on or the to what when where which why with")
    }
    static var searchOther: String { text("Try another name or another key.") }
    static var clearSearch: String { text("Clear the search") }
}

// A strip of tools (CONTROLS, "Tool strip").
extension Words {
    static var tools: String { text("Tools") }
    static var hideNames: String { text("Hide names") }
    static var showNames: String { text("Show names") }
    static var selected: String { text("selected") }
    static var notSelected: String { text("not selected") }
}

// The names of keys, as a screen reader says them (CONTROLS, "Key chip").
extension Words {
    static var keyCommand: String { text("command") }
    static var keyShift: String { text("shift") }
    static var keyOption: String { text("option") }
    static var keyControl: String { text("control") }
    static var keyReturn: String { text("return") }
    static var keyEnter: String { text("enter") }
    static var keyTab: String { text("tab") }
    static var keySpace: String { text("space") }
    static var keyDelete: String { text("delete") }
    static var keyForwardDelete: String { text("forward delete") }
    static var keyEscape: String { text("escape") }
    /// The escape key as a button shows it.
    static var keyEscapeShort: String { text("esc") }
    static var keyLeft: String { text("left arrow") }
    static var keyRight: String { text("right arrow") }
    static var keyUp: String { text("up arrow") }
    static var keyDown: String { text("down arrow") }
    static var keyHome: String { text("home") }
    static var keyEnd: String { text("end") }
    static var keyPageUp: String { text("page up") }
    static var keyPageDown: String { text("page down") }
    static var keyComma: String { text("comma") }
    static var keyFullStop: String { text("full stop") }
    static var keyMinus: String { text("minus") }
    static var keyPlus: String { text("plus") }
    static var keyAsterisk: String { text("asterisk") }
    static var keyEquals: String { text("equals") }
    static var keyLeftBracket: String { text("left bracket") }
    static var keyRightBracket: String { text("right bracket") }
    static var keyBackslash: String { text("backslash") }
    static var keySemicolon: String { text("semicolon") }
    static var keyApostrophe: String { text("apostrophe") }
    static var keySlash: String { text("slash") }
    static var keyGrave: String { text("grave accent") }
    /// A function key is written and said the same way in every language.
    static func keyFunction(_ number: Int) -> String { "F\(number)" }
}

// What a screen reader is told about a picture (CONTROLS, "Picture").
extension Words {
    static var pictureFailed: String { text("could not be shown") }
}

// The words a control shows for its state (CONTROLS, "Switch" and "Mixed").
// Looked up once: every switch asks, and an app's language is the one it was started in.
extension Words {
    static let on = text("on")
    static let off = text("off")
    static let mixed = text("mixed")
    /// What a button reads while its action runs (CONTROLS, "Main button").
    static var stop: String { text("Stop") }
}

// The words of a key field (CONTROLS, "Key field").
extension Words {
    /// Shown and spoken while the field waits for the new shortcut.
    static var pressKeys: String { text("Press the new keys") }
    /// Shown and spoken where there is no shortcut.
    static var noKey: String { text("none") }
}

// What a screen reader says of a menu item that has a tick (CONTROLS, "Menu").
extension Words {
    static var ticked: String { text("ticked") }
    static var notTicked: String { text("not ticked") }
}

// The words of a search field (CONTROLS, "Search field").
extension Words {
    /// The name of the button that empties a field.
    static var clear: String { text("Clear") }
    /// How many things a search found, for a screen reader.
    /// The table gives each language its own forms: "1 result", "3 results".
    static func results(_ count: Int) -> String { text("\(count) results") }
}

// What a number field says of a text it cannot take (CONTROLS, "Number field").
extension Words {
    static var needsNumber: String { text("This needs a number. Type one, or a sum such as 30+12.") }
    static func needsNumber(from low: String, to high: String) -> String {
        text("This needs a number from \(low) to \(high).")
    }
}

// The words of a colour field (CONTROLS, "Colour field").
extension Words {
    static var needsColor: String { text("This needs a colour. Type one as #c6ff00 or as 198, 255, 0.") }
    /// The last row of the menu of a colour field: it opens the system's colour picker.
    static var colorPicker: String { text("Colour picker…") }
    /// The name of the button that opens the menu of a colour field.
    static var themeColors: String { text("Theme colours") }
    static func themeColors(of field: String) -> String { text("Theme colours for \(field)") }
    /// A colour in words, each part from 0 to 255.
    static func color(red: Int, green: Int, blue: Int) -> String {
        text("red \(red), green \(green), blue \(blue)")
    }
    /// The same for a colour that lets what is beneath through: `opacity` is a percentage in words.
    static func color(red: Int, green: Int, blue: Int, opacity: String) -> String {
        text("red \(red), green \(green), blue \(blue), opacity \(opacity)")
    }
}

// The words of a progress bar and of a number in a range (CONTROLS, "Ranges").
extension Words {
    static var working: String { text("working") }
    static var paused: String { text("paused") }
    static var finished: String { text("finished") }
    /// What a screen reader calls a progress bar that has no note.
    static var progress: String { text("progress") }
    /// A part of a whole, from 0 to 1, as a whole percentage, written the way the user's region writes one.
    /// Only what is complete reads 100. It is in no table: the system knows every region's way.
    static func percent(_ part: Double) -> String {
        let whole = 100.0
        let shown = min((min(max(part, 0), 1) * whole).rounded(), part < 1 ? whole - 1 : whole)
        return (shown / whole).formatted(.percent.precision(.fractionLength(0)))
    }
}

// Texts of a list, a tree and a table.
extension Words {
    /// What a list shows while it holds nothing and the app gave it nothing else to show.
    static var noRows: String { text("Nothing here yet") }
    /// How many rows a collection holds, as a screen reader is told.
    static func items(_ count: Int) -> String { text("\(count) items") }
    /// Where a row stands among all rows, counted from 1, as a screen reader is told.
    static func place(_ place: Int, of count: Int) -> String { text("\(place) of \(count)") }
    /// A row of a tree: its level, whether it is unfolded, and its place among the rows beside it (CONTROLS,
    /// "Tree": "title bar, level 2, expanded, 2 of 3").
    static func branch(level: Int, open: Bool?, _ place: Int, of count: Int) -> String {
        switch open {
        case true?: text("level \(level), expanded, \(place) of \(count)")
        case false?: text("level \(level), collapsed, \(place) of \(count)")
        case nil: text("level \(level), \(place) of \(count)")
        }
    }
    /// A table and one of its rows (CONTROLS, "Table": "clips, table, 3 rows, 3 columns", "row 2 of 3").
    static func table(rows: Int, columns: Int) -> String {
        listed(text("\(rows) rows"), text("\(columns) columns"))
    }
    static func row(_ place: Int, of count: Int) -> String { text("row \(place) of \(count)") }
    /// The heading of a column, as a screen reader is told ("name, sorted ascending, column heading").
    static var columnHeading: String { text("column heading") }
    static var sortedAscending: String { text("sorted ascending") }
    static var sortedDescending: String { text("sorted descending") }
    /// The name of the menu that shows and hides the columns of a table.
    static var columns: String { text("Columns") }
    /// What a screen reader calls a menu of commands (CONTROLS, "Menu": "menu, 5 items").
    static var menu: String { text("Menu") }
}

// Texts a screen reader is told.
extension Words {
    /// What a screen reader calls the line of a split, after the word for what it is (CONTROLS, "Split":
    /// "splitter between kinds and stage, 190 points"), and an area that the app gave no name.
    static func between(_ first: String, _ second: String) -> String { text("Between \(first) and \(second)") }
    static func area(_ place: Int) -> String { text("area \(place)") }
    /// The table gives each language its own forms: "1 point", "190 points".
    static func points(_ count: Int) -> String { text("\(count) points") }
    /// A number and its unit, in the order the language says them: "30 points".
    static func amount(_ number: String, of unit: String) -> String { text("\(number) \(unit)") }
    /// Two things said one after the other, as the language lists two: a name and its state, a tick and a key.
    static func listed(_ first: String, _ second: String) -> String { text("\(first), \(second)") }
    /// The kind of an inline message that says something went wrong (CONTROLS, "Inline message"), as it is
    /// shown before the message, and the two as a screen reader says them.
    static var problem: String { text("Problem") }
    static func problem(_ message: String) -> String { text("Problem: \(message)") }
    /// The two other kinds: something to know, and something to look at before going on.
    static var note: String { text("Note") }
    static func note(_ message: String) -> String { text("Note: \(message)") }
    static var check: String { text("Check") }
    static func check(_ message: String) -> String { text("Check: \(message)") }
    /// The button that takes an inline message away.
    static var dismiss: String { text("Dismiss") }
    /// What a screen reader calls a dialog, after its title.
    static var dialog: String { text("Dialog") }
}

// The shortcuts editor.
extension Words {
    static var searchShortcuts: String { text("Search shortcuts") }
    static var searchShortcutsHint: String { text("Finds a command by its name or by its key.") }
    static var shortcutSet: String { text("Shortcut set") }
    static var shortcuts: String { text("Shortcuts") }
    static var groupColumn: String { text("Group") }
    static var commandColumn: String { text("Command") }
    static var keyColumn: String { text("Key") }
    static var secondKeyColumn: String { text("Second key") }
    static var clashColumn: String { text("Clashes with") }
    static func keyFor(_ command: String) -> String { text("Key for \(command)") }
    static func secondKeyFor(_ command: String) -> String { text("Second key for \(command)") }
    static var resetKey: String { text("Reset this key") }
    static var resetAll: String { text("Reset all") }
    static var showChanged: String { text("Show changed") }
    static var duplicateSet: String { text("Duplicate") }
    static var exportSet: String { text("Export…") }
    static var importSet: String { text("Import…") }
    static var keyFieldHint: String { text("Click or press space, then press the new keys.") }
    static var resetKeyHint: String { text("Puts back the keys this command had at first.") }
    static var resetAllHint: String { text("Puts back the keys every command had at first.") }
    static var showChangedHint: String { text("Lists only the commands whose keys you changed.") }
    static var duplicateSetHint: String { text("Makes a copy of this set of keys and uses the copy.") }
    static var exportSetHint: String { text("Saves this set of keys as a file.") }
    static var importSetHint: String { text("Reads a set of keys from a file.") }
    static var shortcutSetHint: String { text("Chooses the set of keys in use.") }
    /// How many commands there are and how many have a key, and for a set of the user's own how many were changed. The
    /// table gives each language its own forms.
    static func commandCounts(_ all: Int, keyed: Int, changed: Int?) -> String {
        let counts = listed(text("\(all) commands"), text("\(keyed) with a key"))
        return changed.map { listed(counts, text("\($0) changed")) } ?? counts
    }
    static func setNotSaved(_ reason: String) -> String {
        text("The shortcut set could not be saved. \(reason) Choose another folder and export it again.")
    }
    static func setInUse(_ name: String) -> String { text("The shortcut set \(name) is in use.") }
    static var noFilePanel: String {
        text("A window worked by the test driver shows no file panel, so no set is exported or imported here.")
    }
}

// The theme picker and the library's settings window.
extension Words {
    static var theme: String { text("Theme") }
    static var followSystem: String { text("Follow the system") }
    static var dayTheme: String { text("Day theme") }
    static var nightTheme: String { text("Night theme") }
    static var textSize: String { text("Text size") }
    static var moreContrast: String { text("More contrast") }
    static var dayThemeHint: String { text("Chooses the theme for the system's light look.") }
    static var nightThemeHint: String { text("Chooses the theme for the system's dark look.") }
    static var dayNightOff: String { text("Choose \"Follow the system\" to set a day and a night theme.") }
    static var textSizeHint: String { text("Makes every text of the app smaller or larger.") }
    static var moreContrastHint: String { text("Makes texts and lines stand out more.") }
    static var useByDay: String { text("Use as day theme") }
    static var useByNight: String { text("Use as night theme") }
    /// The table gives each language its own forms: "too little contrast in 1 colour pair", "… in 3 colour pairs".
    static func themeFails(_ pairs: Int) -> String { text("too little contrast in \(pairs) colour pairs") }
    static func pair(_ foreground: String, on background: String) -> String { text("\(foreground) on \(background)") }
    static func themeUnderFloor(_ theme: String, _ pairs: String) -> String {
        text(
            "The theme \(theme) has too little contrast for \(pairs). Choose another theme, or switch on more contrast."
        )
    }
    /// A factor as a whole percentage, as the user's region writes one: 1.15 is "115%". It is in no table.
    static func factor(_ factor: Double) -> String { factor.formatted(.percent.precision(.fractionLength(0))) }
    static var settingsTitle: String { text("Settings") }
    static var look: String { text("Look") }
}

// Rows that the user moves.
extension Words {
    static var moveUp: String { text("Move Up") }
    static var moveDown: String { text("Move Down") }
    static var moveUpHint: String { text("Moves the selected rows of a list one place up.") }
    static var moveDownHint: String { text("Moves the selected rows of a list one place down.") }
    /// The name of the step in "undo".
    static var moveRows: String { text("Move rows") }
    /// The step of undo of what was dragged and let go.
    static var drop: String { text("Drop") }
    static var editCell: String { text("Edit cell") }
    /// The step of undo of a name typed in its row, and what a screen reader can do there.
    static var rename: String { text("Rename") }
    /// What a screen reader calls the field of such a name.
    static var rowName: String { text("Name") }
    static var headSortHint: String { text("Click to sort by this column. Drag to move it.") }
    static var headMoveHint: String { text("Drag to move this column.") }
    static var headWidthHint: String { text("Drag to change the width of this column.") }
    /// Said after a move, with the row's new place as the collection tells it: "Moved to row 2 of 4".
    static func movedTo(_ place: String) -> String { text("Moved to \(place)") }

    // MARK: Panels (CONTROLS, "Panel")

    /// What the fold arrow of an open panel does: "Fold kinds".
    static func fold(_ panel: String) -> String { text("Fold \(panel)") }
    static func unfold(_ panel: String) -> String { text("Unfold \(panel)") }
    /// After the count in the title bar of a folded panel, and after its name in the layout menu.
    static var folded: String { text("folded") }
    static var dialogUnasked: String {
        text("A dialog opens only while a press or a key of the user is handled. This one was not shown.")
    }
    static var foldHint: String { text("Folds the panel to its title bar.") }
    static var unfoldHint: String { text("Opens the panel again.") }
    /// The same for a panel that is a part of another one.
    static var foldPartHint: String { text("Hides what is under this title.") }
    static var unfoldPartHint: String { text("Shows what is under this title.") }
    static var panelTitleHint: String { text("Drag the title to move the panel. A right click opens its menu.") }
    static var tabHint: String { text("Brings this panel to the front. Drag it away to make it stand alone.") }
    static var rowTabHint: String { text("Brings this one to the front.") }
    static var morePanels: String { text("More panels") }
    static var morePanelsHint: String { text("Lists the ones that have no room for their names here.") }
    static var lineHint: String { text("Drag to give one side more room. A double click gives the first sizes back.") }
    static var lineHeld: String { text("Let go to keep these sizes. Escape gives the old ones back.") }
    static var workspaceHint: String { text("Shows this workspace.") }
    static func dropTab(_ panel: String) -> String { text("Let go to stack it on \(panel) as a tab.") }
    static func dropLeft(_ panel: String) -> String { text("Let go to put it left of \(panel).") }
    static func dropRight(_ panel: String) -> String { text("Let go to put it right of \(panel).") }
    static func dropAbove(_ panel: String) -> String { text("Let go to put it above \(panel).") }
    static func dropBelow(_ panel: String) -> String { text("Let go to put it below \(panel).") }
    static var dropLeftOfAll: String { text("Let go to put it left of all panels.") }
    static var dropRightOfAll: String { text("Let go to put it right of all panels.") }
    static var dropAboveAll: String { text("Let go to put it above all panels.") }
    static var dropBelowAll: String { text("Let go to put it below all panels.") }
    static var dropFloat: String { text("Let go to float it in a window of its own.") }
    static var dropNowhere: String { text("Let go to leave it where it is.") }
    static var dropRow: String { text("Let go to move the row here. Escape leaves it where it was.") }
    static var dropColumn: String { text("Let go to keep the column here. Escape puts it back.") }
    static var dropWidth: String { text("Let go to keep this width. Escape gives the old one back.") }
    static var nextPanel: String { text("Next Panel") }
    static var nextPanelHint: String { text("Moves the keyboard to the title of the next panel.") }
    static var previousPanel: String { text("Previous Panel") }
    static var previousPanelHint: String { text("Moves the keyboard to the title of the panel before this one.") }
    static var foldPanel: String { text("Fold or Unfold the Panel") }
    static var foldPanelHint: String { text("Folds the panel the keyboard is in, or unfolds it.") }

    // MARK: Workspaces (spec section 8; CONTROLS, "Layout menu", "Workspace tabs")

    /// The command that shows a workspace: "Workspace edit".
    static func workspace(_ name: String) -> String { text("Workspace \(name)") }
    static var nextWorkspace: String { text("Next Workspace") }
    static var nextWorkspaceHint: String { text("Shows the workspace after this one.") }
    static var layout: String { text("Layout") }
    static var layoutHint: String { text("Tick a panel to show it. Every hidden panel is listed here.") }
    static var movePanel: String { text("Move the Panel") }
    static var movePanelHint: String { text("Lists the places the panel with the keyboard can go.") }
    static var moveTo: String { text("Move To") }
    static var leftOf: String { text("Left Of") }
    static var rightOf: String { text("Right Of") }
    static var above: String { text("Above") }
    static var below: String { text("Below") }
    static var asTabWith: String { text("As a Tab With") }
    static var allPanels: String { text("All Panels") }
    static var float: String { text("Float") }
    static var dock: String { text("Dock") }
    static var hide: String { text("Hide") }
    /// The state of a panel as the layout menu says it to a screen reader.
    static var shown: String { text("shown") }
    static var ownWindow: String { text("in its own window") }
    static var hidden: String { text("hidden") }
    /// The name an arrangement is kept under: "Arrangement 2".
    static func arrangement(_ number: Int) -> String { text("Arrangement \(number)") }
    /// The command that shows a kept arrangement of a workspace: "Arrangement 2 in edit".
    static func keptArrangement(_ name: String, in workspace: String) -> String { text("\(name) in \(workspace)") }
    static var saveArrangement: String { text("Save This Arrangement") }
    /// The field that asks for its name, its button, and what may be wrong with a name.
    static var arrangementName: String { text("Name of the arrangement") }
    static var save: String { text("Save") }
    static var noName: String { text("Type a name.") }
    static var longName: String { text("A name has at most \(TokenNames.longestName) characters.") }
    static var nameTaken: String { text("Another arrangement has this name. Type a different one.") }
    static func removeArrangement(_ name: String) -> String { text("Remove \(name)") }
    static var resetWorkspace: String { text("Reset This Workspace") }
    static var undoReset: String { text("Undo Reset") }
    static var noPanels: String { text("No panel is shown") }
    static var noPanelsToDo: String { text("Tick one in the layout menu.") }
    static var onlyPanels: String {
        text("A workspace holds panels, tabs and splits of them. Another part in it is not shown.")
    }
    static var onlyWorkspaces: String { text("Workspaces holds workspaces. Another part in it is not shown.") }
    static var panelTwice: String { text("A panel id is given twice in one workspace. The first one is used.") }
}
