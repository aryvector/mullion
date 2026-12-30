import CoreGraphics

/// The list of what can be done here: on a right click, from a "more" button (CONTROLS, "Menu"). Its items
/// are made from command ids: the name, the key, the tick and whether an item can be chosen come from the
/// command.
///
/// ```swift
/// List(tasks, selected: selected, named: "tasks") { Text($0) }
///     .menu(Menu(["task.rename", .divider, .submenu("Move", ["task.top", "task.end"]), "task.remove"]))
/// ```
///
/// A command the app does not have is left out of the menu, and so is a divider with nothing on one side of it.
///
/// Cost: a few words for each item; nothing is built before the menu opens.
public struct Menu: Sendable {
    /// One line of a menu: a command by its id, a line between two groups, or a name that opens a menu of
    /// its own.
    ///
    /// ```swift
    /// let items: [Menu.Item] = ["task.rename", .divider, .submenu("Move", ["task.top", "task.end"])]
    /// ```
    ///
    /// Cost: the id or the name, and for a submenu its items.
    public indirect enum Item: Sendable, ExpressibleByStringLiteral {
        /// The command of this id. "preset.*" stands for every command whose id begins with "preset." as the menu opens, but
        /// those the menu names in full: for the commands of a list (`Command.each`).
        case command(String)
        /// A line between two groups of items.
        case divider
        /// A name that opens a menu of its own, beside it.
        case submenu(String, [Item])

        /// A text written where an item is expected is the id of a command.
        public init(stringLiteral id: String) { self = .command(id) }

        /// The ids it names, also in its submenu.
        var ids: [String] {
            switch self {
            case .command(let id): [id]
            case .divider: []
            case .submenu(_, let items): items.flatMap(\.ids)
            }
        }
    }

    let items: [Item]

    /// A menu of these items, from the top down.
    public init(_ items: [Item]) { self.items = items }
}

extension Part {
    /// Gives the part a menu: a right click on it opens the menu at the pointer, and the command "open the
    /// menu for this" opens it while the keyboard is inside the part. In a list, a tree or a table the row
    /// under the pointer is selected first, so the menu's commands act on it.
    ///
    /// Cost: one reference; the menu is built when it opens.
    public func menu(_ menu: Menu) -> any Part { self.menu { menu } }

    /// Gives the part a menu that is asked for each time it opens, for a part that holds several kinds of things, such
    /// as a timeline. A part of the app's own first takes `.menu(at:)`, where it selects what lies under the pointer.
    /// With an empty menu none opens here, and the part around it is asked.
    ///
    /// ```swift
    /// Timeline(project).menu { Menu(project.selectedIsClip ? ["clip.split", "clip.delete"] : ["chapter.rename"]) }
    /// ```
    ///
    /// Cost: one reference; the menu is built when it opens.
    public func menu(_ menu: @escaping @MainActor () -> Menu) -> any Part {
        Shaped(part: self) { $0.contextMenu = menu }
    }
}

extension Surface {
    /// False for a menu none of whose commands is there now: it would open as an empty box.
    func hasLines(_ menu: Menu) -> Bool {
        guard let commands else { return false }
        return menu.items.lazy.flatMap(\.ids).contains { id in
            id.hasSuffix(".*")
                ? commands.all.contains { $0.id.hasPrefix(id.dropLast()) } : commands.find(id) != nil
        }
    }

    /// Opens a menu of commands over the window: at a point, or hanging under a box.
    func open(_ menu: Menu, at anchor: CGRect, for owner: Node) {
        open(MenuStack(menu, at: anchor), for: owner) { _, room in room }
    }
}
