import AppKit

/// What a screen reader is told about one thing inside a tile.
package struct Item {
    package enum Role {
        case text
        /// The heading of what follows it, of level 1 or 2.
        case heading(level: Int)
        /// One of several choices of which one is taken. Options that follow one another with the same `of`
        /// are told as one group of that name.
        case option(on: Bool, of: String)
        /// A switch: a setting of its own that is on or off, at once. Nil when what it sets differs: mixed.
        case toggle(on: Bool?)
        /// A tick box. Nil for some of them, or mixed.
        case tick(on: Bool?)
        /// A button that stays on or off.
        case toggleButton(on: Bool)
        /// Text that leads somewhere.
        case link
        /// A picture or an icon that has a name of its own.
        case image
        /// Something that acts when it is pressed.
        case button
        /// One line of text that the user types.
        case textField
        /// Several lines of text that the user types.
        case textArea
        /// A closed select: it opens a menu of its options.
        case popUp
        /// One item of a menu, `lit` when the pointer or the arrow keys are on it. Items that follow one
        /// another with the same `of` are told as one menu of that name, which says how many items it has.
        case menuItem(lit: Bool, of: String, count: Int)
        /// One row of a collection, at a place counted from 0 among `count`. The rows of one collection are
        /// told as one list, tree or table of the name `of`.
        case row(place: Int, count: Int, selected: Bool, of: String, in: Collection)
        /// The heading of a table's column. True when the table is sorted by it with the smallest first,
        /// false with the largest first, nil when it is not sorted by it.
        case columnHeading(ascending: Bool?)
        /// A text field that filters what is shown.
        case searchField
        /// A number that is typed or stepped.
        case stepper
        /// A colour that the user sets.
        case colorWell
        /// A number in a range that the user sets.
        case slider(now: Double, in: ClosedRange<Double>)
        /// How far work has come, from 0 to 1. Nil while it is not known.
        case progress(done: Double?)
        /// A number in a range that is only shown.
        case level(now: Double, in: ClosedRange<Double>)
        /// The line between two areas, which the user moves: the length of the area before it, in points.
        case splitter(now: Double, in: ClosedRange<Double>)
        /// A titled area that is open or folded (CONTROLS, "Panel").
        case group(open: Bool)
        /// One of the names in a row of which one is in front (CONTROLS, "Tabs", "Workspace tabs").
        case tab(place: Int, count: Int, selected: Bool)
        /// An area an app draws itself, which holds the items that follow it (spec section 11).
        case area
        /// The same, where the places of the items mean something: they are told as inside it.
        case layout
        /// One of the things in such an area.
        case layoutItem
        /// A button that opens a menu (CONTROLS, "Layout menu").
        case menuButton(open: Bool)
    }

    package var role: Role
    package var name: String
    package var value: String
    /// Its place inside the tile, from the tile's top leading corner.
    package var box: CGRect
    /// One line on what it will do, for a screen reader's help. Empty: the hint of its part, if it has one.
    var hint = ""
    /// What pressing it does, for a screen reader's "press". Nil when it only shows something.
    package var press: (() -> Void)?
    /// What a screen reader's "increase" and "decrease" do, by this many steps up. Nil when it has no steps.
    var adjust: ((Int) -> Void)?
    /// True for a control that is turned off: it is still read, as dimmed.
    var isOff = false
    /// True for the control the keyboard works now.
    var hasFocus = false
    /// True for the main button of its window, which a screen reader calls the default button.
    var isDefault = false
    /// True for an item of an app's own part that is chosen (spec section 11).
    var isSelected = false
    /// What else can be done with an item of an app's own part, by name.
    var actions: [(name: String, run: @MainActor () -> Void)] = []
    /// The name of what an item of an app's own part is one of: a screen reader jumps from one to the next.
    var kind = ""
    /// Its place among the items the app's own part lists. Nil for the part itself and for an item of an item.
    var place: Int?

    package init(_ role: Role, name: String, value: String = "", box: CGRect, press: (() -> Void)? = nil) {
        self.role = role
        self.name = name
        self.value = value
        self.box = box
        self.press = press
    }
}

extension Item {
    /// The kind of collection a row is in, with what a screen reader is told of the row besides its place.
    package enum Collection: Equatable {
        case list
        /// The row's level, counted from 1, and whether it is unfolded. Nil for a row that holds nothing.
        case tree(level: Int, open: Bool?)
        /// How many columns the table shows.
        case table(columns: Int)
    }
}

extension Item.Role {
    /// The name of the group this item is told as a part of, and what kind of group that is.
    var group: (name: String, kind: NSAccessibility.Role)? {
        switch self {
        case .option(_, let name): (name, .radioGroup)
        case .menuItem(_, let name, _): (name, .menu)
        case .row(_, _, _, let name, let kind):
            switch kind {
            case .list: (name, .list)
            case .tree: (name, .outline)
            case .table: (name, .table)
            }
        default: nil
        }
    }
}

/// One item as the system's accessibility sees it.
final class ItemElement: NSAccessibilityElement, NSAccessibilityElementProtocol {
    /// True for what is open or folded: a panel, and a button that opens a menu.
    var folds = false
    var press: (() -> Void)?
    var adjust: ((Int) -> Void)?
    var box = CGRect.zero
    weak var surface: Surface?
    /// The group or the area it is told in. Nil for one that is told in its window.
    weak var holder: ItemElement?
    /// The part it is told of, the kind of thing it is there, and its place among the part's items.
    weak var node: Node?
    var kind = ""
    var place: Int?

    override func accessibilityFrame() -> NSRect {
        let (surface, box) = (surface, box)
        // The system asks about accessibility on the main thread.
        return MainActor.assumeIsolated {
            guard let surface, let window = surface.window else { return .zero }
            return window.convertToScreen(surface.convert(box, to: nil))
        }
    }

    // The protocol, which a jump's result asks for, wants these two said here.
    override func accessibilityParent() -> Any? { super.accessibilityParent() }
    override func accessibilityIdentifier() -> String { super.accessibilityIdentifier() ?? "" }

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        press()
        return true
    }

    override func accessibilityPerformIncrement() -> Bool { step(1) }
    override func accessibilityPerformDecrement() -> Bool { step(-1) }

    private func step(_ steps: Int) -> Bool {
        guard let adjust else { return false }
        adjust(steps)
        return true
    }
}
