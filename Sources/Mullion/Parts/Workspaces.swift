import CoreGraphics

/// The workspaces of a window: named arrangements of panels, one of which shows (spec section 8).
///
/// ```swift
/// Window("panels") {
///     Workspaces {
///         Workspace("edit") {
///             Split {
///                 Area("media", smallest: 160, folds: true) { Panel("media") { Text("clips") } }
///                 Tabs {
///                     Panel("stage") { Text("the picture") }
///                     Panel("motion") { Text("the curves") }
///                 }
///             }
///         }
///         Workspace("export") { Panel("queue") { Text("nothing to export") } }
///     }
/// }
/// ```
///
/// As the one part of a window's content it fills the window, and the title bar gets the layout button and,
/// with more than one workspace, the workspace tabs at its end. The user moves a panel by its title, or by
/// "move to" in its menu: to an edge of another panel, onto another as a tab, to an edge of the workspace,
/// or out of the window, where it floats. The layout menu lists every panel with its state, brings a hidden
/// one back, keeps arrangements and resets the workspace. Each workspace keeps its own arrangement in the
/// settings file. `current` is the name of the workspace that shows; without it the first shows at the start.
///
/// With `when` the workspaces wait for something, such as a document that is open. While it reads false the title bar has
/// no tabs and no layout button, and the commands that go to a workspace or arrange its panels are off. A page
/// (`Workspace(page:)`) is what shows meanwhile: the app sets `current` to its name.
///
/// `takesDrops` around them takes files dropped anywhere on them, where no part inside takes them first.
///
/// Cost: the panels of the workspace that shows. A workspace that never showed has built nothing, and a
/// panel that is folded, hidden or behind another tab holds no parts.
public struct Workspaces: BuiltIn {
    let desk: Desk

    /// The workspaces between the braces, in the order of their tabs.
    /// - Parameters:
    ///   - current: the name of the workspace that shows.
    ///   - opens: while it reads false the user can go to no workspace but a page.
    ///   - swipes: while it reads false a swipe on the title bar brings no other workspace: for a setting of the app's.
    public init(
        current: Value<String>? = nil, when opens: Reading<Bool>? = nil, swipes: Reading<Bool>? = nil,
        @Parts _ spaces: () -> [any Part]
    ) {
        desk = Desk(spaces(), current: current, when: opens)
        desk.swipes = swipes
    }

    /// Puts commands of the app at the end of the layout menu, under a divider: what belongs with the arrangement and has no
    /// line of its own there, such as the way to a page.
    ///
    /// ```swift
    /// Workspaces(current: current) { … }
    ///     .layoutMenu(adding: Menu(["view.easy"]))
    /// ```
    ///
    /// The lines are those of any `Menu`: name, key, tick, hint and whether they can be chosen come from the command, and a
    /// command the app does not have is no line. Written twice, the last one counts.
    ///
    /// Cost: a few words for each line; nothing is built before the menu opens.
    public func layoutMenu(adding menu: Menu) -> Workspaces {
        desk.ownLines = menu
        return self
    }

    /// A workspace, or panels stacked as tabs, that stand alone in a window: its one workspace.
    init?(alone part: any Part) {
        switch part {
        case let space as Workspace: desk = Desk([space], current: nil)
        case let tabs as Tabs: desk = Desk([Workspace("") { tabs.alone }], current: nil)
        default: return nil
        }
    }

    func node() -> Node { DeskNode(desk) }
}

/// One named arrangement of panels (spec section 8, "A workspace").
///
/// ```swift
/// Workspace("edit", key: Key("1", [.option, .shift])) {
///     Split(.down) {
///         Panel("stage") { Text("the picture") }
///         Panel("timeline") { Text("the clips") }
///     }
/// }
/// ```
///
/// Between the braces stands the arrangement it starts with and goes back to on "reset this workspace": a
/// `Panel`, `Tabs`, or a `Split` of these, whose `Area`s give a share, a smallest size and whether the area
/// folds when the window is too small. `key` runs the command that shows the workspace.
///
/// Cost: its name and its parts as they are written. Nothing is built before it shows.
public struct Workspace: BuiltIn {
    let name: String
    let key: Key?
    let parts: [any Part]
    let isPage: Bool

    /// A workspace that starts with the arrangement between the braces.
    public init(_ name: String, key: Key? = nil, @Parts _ parts: () -> [any Part]) {
        self.name = name
        self.key = key
        self.parts = parts()
        isPage = false
    }

    /// A page among the workspaces: any parts, as they are, in a column with the padding of a window's content.
    ///
    /// ```swift
    /// Workspaces(current: current, when: isOpen) {
    ///     Workspace(page: "start") {
    ///         Heading("Start")
    ///         Button(command: "file.new", style: .main)
    ///     }
    ///     Workspace("edit") { Panel("stage") { Text("the picture") } }
    /// }
    /// ```
    ///
    /// It has no tab, and nothing in it is moved, floated or kept: the layout button is off while it shows. The app shows
    /// it with `current`, and the user with its command, "view.workspace." and its name, which has the `key`.
    ///
    /// Cost: its parts while it shows. They are let go of when another workspace does.
    public init(page name: String, key: Key? = nil, @Parts _ parts: () -> [any Part]) {
        self.name = name
        self.key = key
        self.parts = parts()
        isPage = true
    }

    func node() -> Node { DeskNode(Desk([self], current: nil)) }
}

/// Panels that share one area (CONTROLS, "Tabs"): only the one in front shows, and only it does work.
///
/// ```swift
/// Tabs {
///     Panel("stage") { Text("the picture") }
///     Panel("motion") { Text("the curves") }
/// }
/// ```
///
/// Their names stand in a row at the start of the title bar, the front one in bold with a line of
/// `color.accent` under it. A click brings a tab to the front, left and right change it by keyboard, and a
/// tab is dragged out to stand alone.
///
/// `front` is the id of the panel in front. Set it to bring a tab to the front, from a command or as something is
/// selected; it is set in turn when the user does:
///
/// ```swift
/// let shown = Value("clip", undo: false)
/// Tabs(front: shown) {
///     Panel("clip") { ClipFields() }
///     Panel("sound") { SoundFields() }
/// }
/// ```
///
/// A tab that is brought to the front opens the stack where it was folded, and shows again where it was hidden. The
/// keyboard stays where it is. The value is empty while none of the panels shows, and so while the stack is folded or its
/// area has no room: any of them is then brought back by its name, also the one that was in front. A panel that floats in
/// a window of its own may be the one it names. In a workspace whose arrangement was kept, it starts as the kept one says.
/// Give each stack a value of its own: one that two of them share says what the last of them did.
///
/// Inside a panel, `style: .row` draws the names as a boxed row like a `Choice`, without an arrow: the panel around them
/// folds. The row stands `space.6` from the edges of that panel, and each tab's own `padding` goes from edge to edge, so
/// the panel around them has none:
///
/// ```swift
/// Panel("inspector", padding: .space0) {
///     Tabs(style: .row) {
///         Panel("picture") { PictureFields() }
///         Panel("effects", padding: .space0) { EffectList() }
///     }
/// }
/// ```
///
/// Cost: the parts of the panel in front, and a name for each of the others.
public struct Tabs: BuiltIn {
    /// How the names of the panels are drawn.
    ///
    /// ```swift
    /// Tabs(style: .row) { Panel("rows") { Text("one") } }
    /// ```
    ///
    /// Cost: one byte.
    public enum Style: Sendable {
        /// In a title bar, after the arrow that folds the panels: for panels that stand by themselves.
        case bar
        /// As a boxed row, for tabs inside a panel. They do not fold and are not dragged apart. Among the panels of a
        /// workspace it counts as `bar`.
        case row
    }

    private(set) var panels: [Panel]
    let front: Value<String>?
    let style: Style

    /// The panels between the braces as tabs. Without `front`, or where it names none of them, the first is in front.
    public init(front: Value<String>? = nil, style: Style = .bar, @Parts _ panels: () -> [any Part]) {
        self.front = front
        self.style = style
        self.panels = panels().compactMap { part in
            if let panel = part as? Panel { return panel }
            Mistake.found(Words.onlyPanels)
            return nil
        }
    }

    /// The same outside workspaces, where no menu brings a panel back: none starts hidden.
    fileprivate var alone: Tabs {
        var tabs = self
        for index in tabs.panels.indices { tabs.panels[index].hidden = false }
        return tabs
    }

    func node() -> Node {
        let desk = Desk([Workspace("") { alone }], current: nil)
        desk.inRow = style == .row
        return DeskNode(desk)
    }
}

/// A part that is made by a block: an area of a workspace, a panel in a window of its own.
struct Made: BuiltIn {
    let make: @MainActor () -> Node

    func node() -> Node { make() }
}
