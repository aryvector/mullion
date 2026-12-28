/// One menu of the menu bar, for an app that has more groups of commands than the bar has room for (spec section 7): the
/// everyday commands as lines, and the others in submenus.
///
/// ```swift
/// struct Editor: App {
///     // … its window and its commands
///     var menuBar: [BarMenu] {
///         [
///             BarMenu("file", lines: [["file.new", "file.open"], ["export.start"]], groups: ["Export", "Versions"]),
///             BarMenu("edit", groups: ["Nudge"]),
///             BarMenu("view", submenus: [BarMenu("Panels", lines: [["view.nextPanel", "view.previousPanel"]])]),
///             BarMenu("Clip", lines: [["clip.split"]], groups: ["Speed", "Colour"]),
///         ]
///     }
/// }
/// ```
///
/// Every command is in the bar once. What a menu or a submenu names in `lines` is left out of its group, and a group in no
/// menu gets a menu of its own after the others, so nothing is lost. A menu whose title is the name of a group no menu names
/// in `groups` has the rest of that group's commands as lines, after its own: "edit" above has undo, copy and paste. The app
/// menu is always first and keeps its commands.
///
/// Cost: the bar is filled when the commands change. An id or a group is looked up once each time.
public struct BarMenu: Sendable, Equatable {
    var title: String
    var lines: [[String]]
    var submenus: [BarMenu]
    var groups: [String]

    /// The menu and every menu in it.
    var withSubmenus: [BarMenu] { [self] + submenus.flatMap(\.withSubmenus) }

    /// - Parameters:
    ///   - title: What the user reads, looked up in the app's strings table. "file", "edit", "view", "window" and "help" are
    ///     the menus the system knows. "window" and "help" are always last, and keep what Mullion and the system put there.
    ///   - lines: The ids of the commands that are lines of the menu itself, in blocks with a line between them. An id that no
    ///     command has now, or that stands in the bar already, is left out. "saved.*" stands for every command whose id
    ///     begins with "saved.", but those named in full.
    ///   - submenus: Submenus the app puts together itself, for a part of a group or for several groups. One without a
    ///     command now is left out.
    ///   - groups: The groups of commands that are submenus, after `submenus`. One without a command now is left out.
    public init(_ title: String, lines: [[String]] = [], submenus: [BarMenu] = [], groups: [String] = []) {
        self.title = title
        self.lines = lines
        self.submenus = submenus
        self.groups = groups
    }
}
