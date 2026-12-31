/// A window: its title bar, its content as a column, and a status line (spec section 4).
///
/// ```swift
/// Window("hello", width: 360) {
///     Rule()
/// } status: {
///     Spacer()
/// }
/// ```
///
/// The title bar is drawn by Mullion in the theme and moves the window when it is dragged. It can hold a note
/// after the title and parts of the app at its end. A size that is left
/// out fits the content, and the window cannot be made smaller than its content needs. Its place and size are
/// remembered between runs.
///
/// Cost: one surface, and a small layer for each area of it that something draws on. An empty window is inside
/// the budget of spec section 15: 24 MB for the whole app.
@MainActor public struct Window {
    /// What a window is for.
    ///
    /// ```swift
    /// Window("colours", kind: .tool) { Rule() }
    /// ```
    ///
    /// Cost: one byte.
    public enum Kind: Sendable {
        /// A window of the app's work. It goes to full screen.
        case main
        /// A small window that floats over the others and takes the keyboard only when a part of it needs it. It
        /// does not go to full screen, and floats over a main window that is there.
        case tool
        /// The whole screen the app's main window is on, menu bar and Dock too, for one thing to look at: a video, a
        /// picture. It shows its parts from edge to edge and nothing else, so its `bar`, its `status`, its sizes and
        /// `remember` say nothing. A strip beside the camera of a screen that has one stays black.
        ///
        /// It takes the keyboard as it opens and gives it back to the window it came from. The app's commands and their
        /// keys work in it. Escape closes it where no part in it takes the key: before a command of the app that has it.
        /// It leaves with the app when another app comes to the front, and comes back with it.
        ///
        /// ```swift
        /// Window("viewer", kind: .screen, shown: watching) { Viewer() }
        /// ```
        case screen
    }

    /// Whether a window's place and size are kept between runs, and under which name.
    ///
    /// ```swift
    /// Window("untitled 3", remember: .named("document")) { Rule() }
    /// ```
    ///
    /// Cost: one name in the settings file, with four numbers.
    public struct Remember: Sendable, Equatable {
        let isOn: Bool
        let name: String?

        /// Kept under the window's title.
        public static let byTitle = Remember(isOn: true, name: nil)
        /// Not kept: the window opens in the middle of the screen at its starting size.
        public static let off = Remember(isOn: false, name: nil)
        /// Kept under this name, for windows whose title changes or that share one place.
        public static func named(_ name: String) -> Remember { Remember(isOn: true, name: name) }
    }

    /// How a window looks for as long as it is small: a start page, or a form, in a window that fits it.
    ///
    /// ```swift
    /// let page = Value<String?>("start", undo: false)
    /// Window("tasks", width: 1000, compact: page.map { $0 == nil ? nil : .init(width: 480, largestHeight: 600) }) { … }
    /// ```
    ///
    /// Cost: nothing while the window has its own size; one more measuring of the content for each change of it while it
    /// is small.
    public struct Compact: Sendable, Equatable {
        let width: Double
        let largestHeight: Double

        /// - Parameters:
        ///   - width: how wide the window is. It is never narrower than its content needs.
        ///   - largestHeight: it is as high as its content, up to this and never higher than the screen. What scrolls
        ///     scrolls from there on.
        public init(width: Double, largestHeight: Double = .infinity) {
            (self.width, self.largestHeight) = (width, largestHeight)
        }
    }

    let title: String
    /// The id of the command a press on the title runs.
    let titleCommand: String?
    /// What its title follows: that of a panel that floats.
    var follows: Reading<String>?
    let width: Double?
    let height: Double?
    let smallestWidth: Double?
    let smallestHeight: Double?
    let kind: Kind
    let remember: Remember
    let onClose: (@MainActor () -> Bool)?
    let note: Reading<String>?
    let shown: Value<Bool>?
    let on: Reading<String?>?
    let compact: Reading<Compact?>?
    let padded: Bool
    let content: [any Part]
    let bar: [any Part]
    let status: [any Part]

    /// A window with this title, showing the parts between the braces as a column.
    ///
    /// - Parameters:
    ///   - titleCommand: the id of a command that a press on the title runs, such as one that goes back to the start. The
    ///     title is then a button to the keyboard and to a screen reader too, with the command's name and hint. The rest
    ///     of the bar moves the window, and so does the title while the command is off.
    ///   - width, height: the starting size in points. One that is left out fits the content.
    ///   - smallestWidth, smallestHeight: the window cannot be made smaller. It never gets smaller than its
    ///     content needs.
    ///   - kind: `.main`, `.tool` for a small floating window, or `.screen` for one over the whole screen.
    ///   - remember: whether its place and size are kept between runs. They are, under its title.
    ///   - onClose: runs before the window closes. Answer false to keep it open, for example to ask about
    ///     unsaved work.
    ///   - note: a short text after the title, in the muted colour: a document's name, "saved 21:14".
    ///   - shown: for a window among the app's `windows`: it is open while this reads true, and reads false
    ///     once the user closed it.
    ///   - on: for a window of the kind `.screen`: the `Screen.id` of the screen it covers, while the app's work goes on on
    ///     another one. It then never takes the keyboard, and a press in it takes it from nobody. It is there while `shown`
    ///     reads true and that screen is one of `Screen.free`: it goes with a screen that is unplugged, or that a main window
    ///     of the app is taken to, and comes back with it, and `shown` stays as it was. While another app is in front, that
    ///     app's windows lie over it. The app does not stay open for it alone.
    ///   - compact: while this reads something, the window is small: as wide as it says and as high as its content, which
    ///     it follows. Its title bar stays where it is, and a person moves it but does not resize it. When it reads nil
    ///     again the window goes back to the place and size it had, and those alone are remembered. A window in full
    ///     screen stays as it is until it leaves it.
    ///   - padded: false for content that reaches from the title bar to the status line and from side to side, such as a list
    ///     beside a page with a line between them. Its parts then keep their own distance from the edges. Workspaces that
    ///     are all of the content reach the edges by themselves.
    ///   - bar: the app's own parts at the end of the title bar.
    ///   - status: the parts of the status line at the bottom. Without any, the window has none.
    public init(
        _ title: String, titleCommand: String? = nil, width: Double? = nil, height: Double? = nil,
        smallestWidth: Double? = nil,
        smallestHeight: Double? = nil, kind: Kind = .main, remember: Remember = .byTitle,
        onClose: (@MainActor () -> Bool)? = nil, note: Reading<String>? = nil, shown: Value<Bool>? = nil,
        on: Reading<String?>? = nil, compact: Reading<Compact?>? = nil, padded: Bool = true,
        @Parts _ content: () -> [any Part], @Parts bar: () -> [any Part] = { [] },
        @Parts status: () -> [any Part] = { [] }
    ) {
        self.note = note
        self.shown = shown
        self.on = on
        self.compact = compact
        self.padded = padded
        self.bar = bar()
        self.title = title
        self.titleCommand = titleCommand
        self.width = width
        self.height = height
        self.smallestWidth = smallestWidth
        self.smallestHeight = smallestHeight
        self.kind = kind
        self.remember = remember
        self.onClose = onClose
        self.content = content()
        self.status = status()
    }

    /// The name its place is kept under, or nil when it is not kept.
    var keptName: String? { remember.isOn && kind != .screen ? remember.name ?? title : nil }
}
