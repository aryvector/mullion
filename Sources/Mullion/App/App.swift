import Foundation

/// An app: one per program. Mullion starts it, builds the menu bar, and quits when the last window closes
/// (spec section 4).
///
/// ```swift
/// import Mullion
///
/// @main
/// struct Hello: App {
///     var window: Window {
///         Window("hello", width: 360) {
///             Rule()
///         }
///     }
/// }
/// ```
///
/// The app wears a theme, follows the system's dark or light setting unless it says otherwise, and keeps its
/// settings in one readable text file in the user's own folder for app data.
///
/// An app with commands, rows of its own in command search, a shipped shortcut set and a second window that
/// is open while a value says so:
///
/// ```swift
/// @main
/// struct Tasks: App {
///     let inspecting = Value(false)
///     var window: Window { Window("tasks") { Button(command: "task.add") } }
///     var windows: [Window] {
///         [Window("inspector", kind: .tool, shown: inspecting) { Text("nothing selected") }]
///     }
///     var commands: [Command] {
///         [Command("task.add", name: "add task", key: .command("n")) { add() }]
///     }
///     var searchRows: [SearchRow] { [SearchRow("Adding a task", group: "Help") { openHelp() }] }
///     var shortcutSets: [ShortcutSet] { [ShortcutSet("Left hand", keys: ["task.add": [Key("a")]])] }
///     var quitsWithLastWindow: Bool { false }
/// }
/// ```
///
/// Cost: an app with one empty window stays inside 24 MB, reaches its first frame inside 200 ms, and uses no
/// processor time while nothing changes (spec section 15).
@MainActor public protocol App {
    /// An app is made once, by `main()`.
    init()

    /// The first window.
    var window: Window { get }

    /// The app's further windows (spec section 4, "Several windows"). One that has a `shown` value is open
    /// while it reads true; one without is open from the start. They share the theme and the commands.
    var windows: [Window] { get }

    /// Whether the app quits when its last window closes. An app that says false stays in the Dock, and a
    /// click on its icon opens its first window again.
    var quitsWithLastWindow: Bool { get }

    /// The tokens and themes the app can wear. Mullion's own, unless the app lays its own files over them.
    var tokens: TokenSet { get throws }

    /// A number the app counts up when its `tokens` are others than before, such as when a theme of the user's was made,
    /// changed or taken away. Mullion asks for them again: the theme picker lists what there is now, and a worn theme that
    /// changed is worn anew at once. Where the worn one is gone, the app wears the theme it starts with. Tokens that cannot be
    /// read then are said on the error output, and the ones before stay.
    ///
    /// ```swift
    /// let themes = Value(0, undo: false)
    /// var tokensVersion: Reading<Int>? { themes }     // themes.value += 1 after a theme was saved
    /// ```
    ///
    /// Cost: nothing until it changes; then the reading of the tokens and a change of theme.
    var tokensVersion: Reading<Int>? { get }

    /// The theme the app starts with, until the user chooses another. It follows the system unless named.
    var theme: ThemeChoice { get }

    /// The size of the text that the app calls 100%, against the size its tokens give it: 1.15 for text that is 15% larger.
    /// The rows, bars and controls grow with it, and the user's four text sizes go from there. From 0.5 to 3.
    ///
    /// ```swift
    /// var textScale: Double { 1.15 }
    /// ```
    ///
    /// Cost: nothing while the app runs.
    var textScale: Double { get }

    /// A value of the app's that Mullion keeps true while the user's choices in the theme picker, the theme, the text size
    /// or "more contrast", make another look than the app starts with. Set to false, it puts them all back. For a page of
    /// settings that says what was changed and resets it.
    ///
    /// ```swift
    /// let lookIsChanged: Value<Bool>? = settings.lookIsChanged
    /// Button("Reset the look", when: settings.lookIsChanged) { settings.lookIsChanged.value = false }
    /// ```
    ///
    /// Cost: one comparison for each choice.
    var lookIsChanged: Value<Bool>? { get }

    /// Whether tooltips show, for a setting of the app's: none does while it reads false. The status line's hint and a
    /// screen reader go on saying the same words.
    ///
    /// ```swift
    /// var tooltips: Reading<Bool>? { showsTooltips }
    /// ```
    ///
    /// Cost: one read as a tooltip is about to show.
    var tooltips: Reading<Bool>? { get }

    /// Where the app's strings table is (spec section 10): the bundle that holds its `Localizable` table.
    /// An app built as a Swift package names `.module` here.
    var words: Bundle { get }

    /// Whether the app keeps settings between runs: the theme, the text size, and where each window was.
    var settings: Bool { get }

    /// `.builtIn`, or `.own` for an app that keeps its own history (spec section 6).
    var undo: Undo { get }

    /// The app's commands (spec section 7): each gives the menu bar a line, and buttons, command search and
    /// the shortcuts editor take their names and keys from them. Mullion's own commands, such as undo and
    /// quit, are there without being listed.
    var commands: [Command] { get }

    /// The menus of the menu bar, between the app menu and the window menu. None gives each group of commands a menu of its
    /// own, which is right for a few groups. See `BarMenu`. It is asked for again each time the commands change.
    var menuBar: [BarMenu] { get }

    /// Rows the app adds to command search, under the commands: help pages, recent projects. They are asked
    /// for each time command search opens.
    var searchRows: [SearchRow] { get }

    /// The shortcut sets the app ships, beside the commands' own keys (spec section 7). The user chooses one
    /// in the shortcuts editor.
    var shortcutSets: [ShortcutSet] { get }

    /// Told of a mistake in the app's code that a release build found and carried on from (spec section 16):
    /// two commands with one id, a token no file gave. A debug build stops on it instead, at the line. The
    /// message names the mistake and where it was found; it is also written to the error output. Told on the
    /// main thread, from the app's start on, and once for each message, however often it is found.
    ///
    /// ```swift
    /// func mistake(_ message: String) { log.append(message) }
    /// ```
    ///
    /// Cost: nothing until a mistake is found; then one line and one call for each new message.
    func mistake(_ message: String)

    /// Told the id of each of the app's commands after it ran: from a key, a menu, a button or command search. For a
    /// record of what was done, or for a count of what is used. The id is all it is told, nothing that was typed or
    /// chosen. What it changes in values is undone with the command. Mullion's own commands, such as undo and copy, are
    /// not told, nor one that was off.
    ///
    /// ```swift
    /// func ran(_ command: String) { log.append(command) }
    /// ```
    ///
    /// Cost: one call for each command that runs.
    func ran(_ command: String)
}

extension App {
    /// Mullion's own tokens and its four themes.
    public var tokens: TokenSet { get throws { try TokenSet.bundled() } }

    /// The tokens stay as they were at the start.
    public var tokensVersion: Reading<Int>? { nil }

    /// Follows the system, with `light` by day and `dark` by night.
    public var theme: ThemeChoice { .followSystem() }

    /// The text has the size the tokens give it.
    public var textScale: Double { 1 }

    /// The app is not told.
    public var lookIsChanged: Value<Bool>? { nil }

    /// Tooltips show.
    public var tooltips: Reading<Bool>? { nil }

    /// The app's own bundle.
    public var words: Bundle { .main }

    /// Settings are kept.
    public var settings: Bool { true }

    /// Mullion notes what each command changes and puts it back.
    public var undo: Undo { .builtIn }

    /// No commands of its own: the library's, such as undo and quit, are there all the same.
    public var commands: [Command] { [] }

    /// A menu for each group of commands.
    public var menuBar: [BarMenu] { [] }

    /// No further window.
    public var windows: [Window] { [] }

    /// It quits with its last window.
    public var quitsWithLastWindow: Bool { true }

    /// No rows of its own.
    public var searchRows: [SearchRow] { [] }

    /// No sets beside the commands' own keys.
    public var shortcutSets: [ShortcutSet] { [] }

    /// Does nothing more: the message is on the error output already.
    ///
    /// ```swift
    /// struct Tasks: App { var window: Window { Window("tasks") { Text("no tasks") } } }   // no mistake(_:) of its own
    /// ```
    ///
    /// Cost: nothing.
    public func mistake(_ message: String) {}

    /// Does nothing.
    ///
    /// ```swift
    /// struct Tasks: App { var window: Window { Window("tasks") { Text("no tasks") } } }   // no ran(_:) of its own
    /// ```
    ///
    /// Cost: nothing.
    public func ran(_ command: String) {}

    /// Starts the app. `@main` on the app's type calls it. It does not return: the program ends when the app quits.
    public static func main() { Program.run(Self()) }
}
