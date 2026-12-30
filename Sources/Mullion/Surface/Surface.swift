import AppKit

/// Where parts are drawn in a window: the root of a window's content.
///
/// It lays the tree of parts out, draws it on a grid of small layers, passes input on, and answers the screen
/// reader. Nothing here runs unless something changed: no timer, no redraw of what stayed the same.
@MainActor package final class Surface: NSView, ThemeWatcher {
    package let look: Look

    /// What a screen reader calls this area.
    package var name = ""

    /// The tree it shows.
    private(set) var root: Node?

    /// Told after a layout in which the tree asked for another size than in the one before, or command search
    /// opened or closed, so that the window can hold its smallest size to what its content needs.
    var requestChanged: ((Request) -> Void)?
    private var lastRequest: Request?
    /// What the tree asked for at the last layout that measured it, in which width, and whether a part turned on that.
    private var laidFor: (request: Request, room: Double, turnsOnRoom: Bool)?
    /// True while the layout is stale only because `request(room:)` asked for another width: what the last one found holds.
    private var wasOnlyAsked = false
    /// Whether command search was open at the last layout.
    private var wasSearching = false
    /// The theme the tree was last laid out in.
    private var worn: Theme?
    /// False for a window that must stay where it is: one worked by the test driver.
    var movesItsWindow = true
    /// What a double-click on the free room of the title bar does. The window's host says.
    var barDoubleClicked: (() -> Void)?
    /// True for a window that may put a panel of the system on the screen: not one worked by the test driver,
    /// and not a surface that stands in no window.
    var showsPanels = false
    /// True for the surface a block is laid out on (spec section 12): a list, a tree or a table on it that is
    /// given no height is as tall as its rows.
    var laysOutABlock = false
    /// Where a copied text goes: the system's own in a window on the screen. None in a test and in a window
    /// that a test drives, which must not write over what the person at this Mac has copied.
    var pasteboard: NSPasteboard?
    /// Hears the system's colour picker for the colour field that opened it last.
    /// The system's colour picker is one panel for the app, so the windows of an app share this one.
    var colorPicker = ColorPicker()
    /// The app's commands and the library's (spec section 7). A surface without them has no command keys.
    var commands: CommandBook?
    /// How many presses, keys and commands of the user are handled now. A dialog opens only inside one
    /// (spec section 14: "Each appears only after the user's pointer or key").
    var answering = 0 {
        didSet {
            Self.answeringAnywhere += answering - oldValue
            if answering > oldValue { Self.answeredLast = self }
            inputMayBeOver()
        }
    }
    /// What waits for the end of the press, the key or the command that is handled now.
    private var afterInput: [() -> Void] = []
    /// Runs this once the press, from the button going down until what it did when it came up, the key or the command is
    /// over; at once where none is handled.
    func onceInputIsOver(_ work: @escaping () -> Void) {
        afterInput.append(work)
        inputMayBeOver()
    }
    private func inputMayBeOver() {
        guard !afterInput.isEmpty, answering == 0, pressed == nil else { return }
        let all = afterInput
        afterInput = []
        for work in all { work() }
    }
    /// The same over all windows of the app: a command that one window runs may ask for a part of another.
    private(set) static var answeringAnywhere = 0
    /// The window whose press, key or command began last.
    private(set) static weak var answeredLast: Surface?

    /// Runs what a press or a key of the user asked for, when it comes another way than the pointer and the
    /// keyboard of this view: a command of the menu bar, a screen reader's press.
    func answer<T>(_ work: () -> T) -> T {
        answering += 1
        defer { answering -= 1 }
        return work()
    }
    /// The undo steps of the surface's window: what a command changes is one of them.
    var history: History?
    /// Opens the app's settings, where the program gave a way.
    var openSettings: (() -> Void)?
    /// The workspaces of the window, where it has them (spec section 8).
    weak var desk: DeskNode? { didSet { deskTurned() } }
    /// Counts what may change which commands of the workspaces can run here: another one shows, or they can be used.
    private let deskTurns = Reading(0)
    func deskTurned() { deskTurns.take(deskTurns.value + 1) }

    /// Whether a command can run, for a control made from it. One that a window with workspaces brings goes by this window.
    func enabled(_ command: Command) -> Reading<Bool>? {
        guard Desk.brings(command.id), let can = command.can else { return command.enabled }
        return deskTurns.map { [weak self] _ in self.map(can) ?? false }
    }
    /// How the workspaces read and write the settings file. Nil for a window that keeps nothing.
    var deskStore: Desk.Store?
    /// Opens a window that is open while its value says so: for a panel that floats.
    var followWindow: ((Window) -> Void)?

    /// True for a right-to-left language: the layout is mirrored (spec section 5).
    var mirrored = NSApplication.shared.userInterfaceLayoutDirection == .rightToLeft {
        didSet { if mirrored != oldValue { layoutIsStale() } }
    }

    /// One layer of the grid, by its column and row.
    struct Cell: Hashable {
        var column: Int
        var row: Int
    }

    /// The side of a grid layer in points. Data, not look: small enough that a layer drawn again and again
    /// stays cheap, large enough that a window is some tens of layers (40 were counted for a large window).
    private static let cellWidth = 256.0
    private static let cellHeight = 128.0
    private static let cell = CGSize(width: cellWidth, height: cellHeight)

    let sheet = CALayer()
    private var tiles: [Cell: TileLayer] = [:]
    private(set) var scale = Painter.pictureScale
    private var pending: Set<Cell> = []
    private var isStale = true
    private var placesStale = false
    private var laidOut = CGSize.zero
    /// The cells that something drew on in the layout now running.
    private var covered: Set<Cell> = []
    /// What is dragged over the window now, and the box of the area that is outlined for it (`SurfaceDrops.swift`). Set
    /// there only.
    var carried: Carried?
    var dropBox: CGRect?
    // What the pointer and the keyboard are on (`SurfaceInput.swift`). Set there only.
    weak var pressed: Node? { didSet { inputMayBeOver() } }
    weak var over: Node?
    /// The area that something dragged rests at the edge of.
    var atEdge: EdgeScroll?
    /// The areas that scroll around the pointer, which show their bars meanwhile. Held weakly.
    let overAreas = NSHashTable<Node>.weakObjects()
    /// The part the keyboard works. Nil when none has the focus.
    weak var focused: Node?
    /// The part that had the focus before it was let go: tab moves on from there.
    weak var left: Node?
    /// Where that part stood: it may have left the tree since, and tab goes on from its place.
    var leftAt: CGRect?
    /// Where the focus ring was drawn last.
    var ringDrawn: CGRect?
    /// What a screen reader was given last, until something it tells changes (`SurfaceSpoken.swift`).
    var elements: [NSObject]?
    /// The jumps a screen reader is offered, one for each kind of thing, with the first part that has some of it.
    var rotors: [Jumps] = []
    /// The elements made for each part, so that a part is the same object to a screen reader from one
    /// reading to the next and the reader keeps its place.
    var kept: [ObjectIdentifier: Spoken] = [:]
    /// True once the system asked what is in the window: a screen reader, or a test, is reading it.
    var isRead = false
    /// The system's text view, while a field has the focus, and the field (`Editing.swift`). Set there only.
    var editor: FieldEditor?
    weak var editing: Node?
    /// The text view lent to each field in turn, once a field was typed in (`Editing.swift`), and the one lent
    /// to each text area in turn (`EditingAreas.swift`).
    var lent: (host: EditorHost, editor: FieldEditor)?
    var lentArea: (host: EditorHost, editor: FieldEditor)?
    /// What lies over the tree for a while, such as a menu, with the part that opened it and where it wants
    /// to be (`Overlay.swift`). Set there only.
    var overlay: Node? {
        didSet { if (overlay == nil) != (oldValue == nil) { coverChanged() } }
    }
    weak var overlayOwner: Node?
    /// The window that had the keyboard until the overlay took it.
    weak var hadKeyboard: NSWindow?
    var overlayPlace: ((CGSize, CGRect) -> CGRect)?
    /// The part under the pointer that says something of itself, and what it says (`SurfaceHints.swift`).
    weak var pointedBy: Node?
    var pointedTold: Told?
    /// Where the pointer was last, on the surface. Nil once it left.
    var pointedAt: CGPoint?
    /// True from the moment the app's own line says something new until the pointer moves or a key takes the focus
    /// on: what just happened comes before what would happen under a pointer that rests.
    var ownLineIsNews = false
    /// The key that is down now of a command that lasts while it is: `Command.whileHeld(_:)`.
    var heldKey: HeldKey?
    /// Why the key pressed last did nothing: the command that has it is off. The hint says it until the pointer moves or
    /// another key is pressed.
    var refused: Told? {
        didSet {
            guard refused != oldValue else { return }
            if let refused { say(Words.listed(refused.name, refused.line), now: false) }
            hintMayHaveChanged()
        }
    }
    /// The tooltip that shows, the part it belongs to, and the wait for the pointer to rest.
    var tip: TooltipNode? {
        didSet { if (tip == nil) != (oldValue == nil) { coverChanged() } }
    }
    /// A line the library itself has to say in this window: the settings file could not be read or kept. The
    /// status line's hint shows it while the app's own line is empty and nothing is pointed at.
    var notice = "" {
        didSet { if notice != oldValue { hintMayHaveChanged() } }
    }
    /// The custom parts with something that moves on a layer of its own (spec section 11). Held weakly.
    let moving = NSHashTable<CustomNode>.weakObjects()
    /// The views of the system's that stand in a box of the layout (spec section 11). Held weakly.
    let hosting = NSHashTable<NSView>.weakObjects()
    /// What an app is told of when it comes on screen or goes off (`Part.onScreen`).
    let onScreen = NSHashTable<OnScreen>.weakObjects()
    /// Those whose part left. They are told once the other parts have their places: what they are told may change a list
    /// that is being laid out.
    var offScreen: [OnScreen] = []
    /// The hosted views that wear the theme.
    let wearing = NSHashTable<HostedNode>.weakObjects()
    /// The watch on which view of the window has the keyboard: a click gives it to a hosted view.
    private var responder: NSKeyValueObservation?
    /// True while a picture or a block is made of the surface: nothing is on a layer of its own there.
    var isPictured = false
    /// The layer over the grid that holds what moves as a whole: the strips of scrolled areas.
    let lifted = TileLayer()
    private var scrolled: [Strips.Kept] = []
    private var pruneAt = 16
    /// True while what moves over a custom part is on its own layer: nothing of the window lies over it.
    var moversOnLayers: Bool { overlay == nil && tip == nil && !isPictured && desk?.aim == nil && dropBox == nil }

    /// True while what the window draws over its parts lies over this box of the surface: a menu, a dialog,
    /// a tooltip, the mark of a panel that is dragged. A layer over the grid there would hide it.
    func liesOver(_ box: CGRect) -> Bool {
        if isPictured || desk?.aim != nil || dropBox != nil || overlay?.isModal == true { return true }
        if let tip, tip.frame.intersects(box) { return true }
        return overlay?.covering.contains { $0.intersects(box) } == true
    }
    /// True when what the hint and the tooltip say of a part may be old: it is asked again before the next frame.
    var toldStale = false
    weak var tipOwner: Node?
    /// The part that had the keyboard before it came into one whose fields give it back on return.
    weak var outside: Node?
    /// Where in its part the pointer was that the tooltip is for. Nil for one the keyboard brought.
    var tipPoint: CGPoint?
    var resting: Beat?
    /// Until when the next tooltip shows at once: the pointer left a part whose tooltip showed, and nothing was pressed.
    var tipsGoOnUntil: ContinuousClock.Instant?
    var hintWatchers = Watchers<Void>()
    /// True while a key press is handled: a focus that moves then shows its tooltip at once.
    var movesByKey = false
    /// True while a press gives a part the focus: nothing scrolls before the press has its meaning.
    var focusesByPress = false
    /// True while the keyboard is where a press put it, until a key or the app moves it.
    var focusCameByPress = false
    /// The part that a value of the app's asked the keyboard for, until the layout that places it.
    weak var asksForKeyboard: Node?
    /// The rows one of whose names a value of the app's asked for (`List.takesNames`).
    weak var asksForName: RowsNode?
    /// When the window got the keyboard last, and whether the press that is down now is the one that brought it.
    var gotKeyboardAt = 0.0
    var pressBroughtWindow = false
    /// The part whose menu a value of the app's asked for (`Part.opensMenu`).
    weak var asksForMenu: Node? { didSet { broughtForMenu = false } }
    private var broughtForMenu = false
    /// The part that comes into view (`Part.comesIntoView`), and what the user pressed or typed in for it. It is due once the
    /// press is over; then the next layout brings it.
    struct IntoView {
        weak var part: Node?
        weak var hand: Node?
        var isDue = false
        var waits: Beat?
    }
    var intoView: IntoView?
    /// True where a press or a key of the user asked for either: its window then takes the keyboard for it.
    var askedByUser = false
    /// The keys held at the last pointer event.
    var held: Key.Held = []
    /// The shape the pointer was last given.
    var shown = Pointer.arrow
    /// The edges of a drawn frame held by the pointer, with the window's frame and the pointer on the screen when
    /// it took hold (`SurfaceFrame.swift`).
    var frameHeld: (edges: FrameEdges, frame: CGRect, from: CGPoint)?
    /// The clock of what moves by itself. It runs only while the window shows.
    let beats = Beats()

    #if DEBUG
        /// What happened on this surface, for tests (the test driver's `stats`).
        var counts = Counts()
        private var inFrame = false
        private var switchStarted: UInt64?
        /// What a screen reader was last asked to say, and the changes it was told of.
        var said = ""
        var posted: [NSAccessibility.Notification] = []
        var tileCount: Int { tiles.count }
        var layers: [CALayer] { Array(tiles.values) }
    #endif

    package init(look: Look, size: CGSize) {
        self.look = look
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.addSublayer(sheet)
        layer?.addSublayer(lifted)
        registerForDraggedTypes([.fileURL])
        look.watch(self)
        worn = look.theme
        wear(look.theme)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    package override var isFlipped: Bool { true }
    package override var acceptsFirstResponder: Bool { true }
    package override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // It moves the window itself, where a part says so: left to the system, a drag on a tab in the title bar would too.
    package override var mouseDownCanMoveWindow: Bool { false }

    /// Pixels for one point, for a surface that stands in no window: a block.
    func setScale(_ new: Double) {
        scale = new
        layoutIsStale()
    }

    // While a menu or a dialog lies over the window every press is the surface's own, also over a hosted view. So is a
    // press on a part that lies over the view in a stack.
    package override func hitTest(_ point: NSPoint) -> NSView? {
        let found = super.hitTest(point)
        guard let found, found !== self else { return found }
        if overlay != nil { return self }
        // A part that lies over a hosted view and takes the pointer has the press. One around the view has not.
        guard let host = hosting.allObjects.first(where: { found.isDescendant(of: $0) }) else { return found }
        func holds(_ node: Node) -> Bool { node.hostedView === host || node.children.contains(where: holds) }
        let over = control(at: superview.map { convert(point, from: $0) } ?? point)
        // A view that something is dragged out of leaves the pointer to its part.
        return over.map { !holds($0) || $0 is HostedNode } == true ? self : found
    }

    /// Shows this part, in place of what it showed.
    package func show(_ part: any Part) { adopt(part.build()) }

    func adopt(_ node: Node?) {
        root?.surface = nil
        closeOverlay()
        (pressed, over, focused, ringDrawn) = (nil, nil, nil, nil)
        endEditing()
        endTip()
        // The new tree joins last: a dialog in it that is shown from the start opens over it.
        root = node
        node?.surface = self
        layoutIsStale()
        redraw(bounds)
    }

    /// What the tree needs at least, and what it would like, in the theme worn now, when `room` is the width
    /// on offer: a text that wraps is as tall as that width makes it. While command search is open, what it needs
    /// is in it, or not where `holdingSearch` is false.
    func request(room: Double = .infinity, holdingSearch holds: Bool = true) -> Request {
        guard let root else { return Request() }
        let pass = LayoutPass(theme: look.theme, scale: scale, mirrored: mirrored, view: bounds)
        (pass.room, pass.onlyAsks) = (room, true)
        let request: Request
        if !isStale || wasOnlyAsked, let laidFor, !laidFor.turnsOnRoom || laidFor.room == room {
            // It is this width, or nothing is another size in another one.
            request = laidFor.request
        } else {
            request = root.measure(pass)
            // The parts keep what they worked out for this width, as the lines of a text that wraps: those on show are
            // laid out again for theirs.
            if laidOut != .zero {
                let holds = !isStale || wasOnlyAsked
                layoutIsStale()
                wasOnlyAsked = holds
            }
        }
        guard holds else { return request }
        _ = (overlay as? CommandSearchNode)?.measure(pass)
        return holdingSearch(request, look.theme)
    }

    // MARK: Layout

    /// "The tree needs other boxes": it is laid out once, before the next frame is drawn.
    func layoutIsStale() {
        (isStale, wasOnlyAsked) = (true, false)
        needsLayout = true
    }

    /// An area scrolled: its parts are placed again, and none is measured, since a scroll changes what no part
    /// asks for. Measured on an area of 1,000 controls: three quarters of a scroll's layout was the measuring.
    func placesAreStale() {
        placesStale = true
        needsLayout = true
    }

    /// Places what lies over the tree and is no part of it, the tooltip, alone: the tree keeps its boxes.
    /// Measured in a window of 400 controls: a tooltip that laid the window out took 2.9 ms to appear.
    func placeOver(_ place: (LayoutPass) -> Void) {
        // A layout that is to come places it with the rest.
        guard !isStale, !placesStale, laidOut == bounds.size, !bounds.isEmpty else { return layoutIsStale() }
        place(LayoutPass(theme: look.theme, scale: scale, mirrored: mirrored, view: bounds))
        settleTiles()
        stripsCovered()
    }

    package override func layout() {
        super.layout()
        sheet.frame = bounds
        // The grid counts from the top. Whether the view's own layer already does depends on the system.
        sheet.isGeometryFlipped = !(layer?.contentsAreFlipped() ?? false)
        (lifted.frame, lifted.isGeometryFlipped) = (bounds, sheet.isGeometryFlipped)
        // A surface with no size yet shows nothing: its tree is laid out when it has one.
        // A part may ask for another layout while this one runs, as a scroll that follows the keyboard does.
        // The system forgets what is asked of it inside `layout()` (seen in a test), so that layout is run
        // here, before the frame is drawn. Five at most: a part that asked every time would let no frame be
        // drawn.
        for _ in 0..<Self.mostLayouts where !bounds.isEmpty {
            let lays = isStale || placesStale || laidOut != bounds.size
            let asks = asksForKeyboard != nil || asksForName != nil || asksForMenu != nil || intoView?.isDue == true
            guard lays || toldStale || asks else { break }
            if lays {
                layOut()
                partsMoved()
            }
            giveAskedKeyboard()
            typeAskedName()
            openAskedMenu()
            showAskedPart()
            if toldStale { followWhatIsTold() }
        }
    }

    /// The keyboard goes where a value of the app's asked for it (`Part.takesKeyboard`): now each part has its place.
    private func giveAskedKeyboard() {
        guard let asked = asksForKeyboard else { return }
        asksForKeyboard = nil
        guard asked.surface === self, isStillAsked(asked.askedByValue, { $0.asksForKeyboard?.askedByValue }) else {
            return
        }
        asked.askedByValue?.value = false
        // An open dialog keeps the keyboard.
        if let overlay, overlay.isModal, !asked.isInside(overlay) { return }
        func stop(in node: Node) -> Node? { node.takesFocus ? node : node.children.lazy.compactMap(stop).first }
        guard let stop = stop(in: asked) else { return }
        focus(stop)
        if askedByUser, window?.hasKeyboard == false { window?.makeKey() }
    }

    /// The name that a value of the app's asked for is typed: now its row has its place.
    private func typeAskedName() {
        guard let asked = asksForName, !isStale, !placesStale else { return }
        asksForName = nil
        guard asked.surface === self else { return }
        // Another window with the same list may have the keyboard: the name is typed there.
        let elsewhere =
            window?.hasKeyboard == false
            && NSApplication.shared.windows.contains { other in
                other.hasKeyboard && (other.contentView as? Surface)?.asksForName?.names?.asked() != nil
            }
        guard !elsewhere else { return }
        if asked.typeAskedName(), askedByUser, window?.hasKeyboard == false { window?.makeKey() }
    }

    /// False for a value that was answered meanwhile in another window with the same part, or will be in the one that
    /// has the keyboard: the first to be laid out would have it otherwise, and both would answer.
    private func isStillAsked(_ value: Value<Bool>?, _ asked: (Surface) -> Value<Bool>?) -> Bool {
        guard let value, value.value else { return false }
        return window?.hasKeyboard != false
            || !NSApplication.shared.windows.contains { other in
                other.hasKeyboard && (other.contentView as? Surface).flatMap(asked) === value
            }
    }

    /// The menu that a value of the app's asked for (`Part.opensMenu`) opens: now its part has its place.
    private func openAskedMenu() {
        guard let asked = asksForMenu, !isStale, !placesStale else { return }
        guard isStillAsked(asked.menuAskedByValue, { $0.asksForMenu?.menuAskedByValue }) else {
            asksForMenu = nil
            return
        }
        func owner(in node: Node) -> Node? {
            node.hasMenu ? node : node.children.lazy.compactMap(owner).first
        }
        let found = asked.surface === self && overlay?.isModal != true ? owner(in: asked) : nil
        // One that was scrolled out of sight comes back first, and the menu hangs at its new place.
        if let found, !broughtForMenu {
            broughtForMenu = true
            found.revealAround(found.frame)
            if placesStale { return }
        }
        asksForMenu = nil
        asked.menuAskedByValue?.value = false
        // It is the user's own press or key that opens it: a window without the keyboard takes it for the menu.
        if askedByUser { answer { found?.openMenu() } } else { found?.openMenu() }
        (overlay as? MenuStack)?.wasAsked = found != nil
    }

    /// A part follows what is pressed or typed in now, and comes into view with it (`Part.comesIntoView`). Only where that is
    /// in a scrolled area with it: a press elsewhere moves nothing here.
    func bringIntoView(_ part: Node) {
        guard answering > 0, let hand = pressed ?? focused, !hand.isInside(part) else { return }
        let areas = sequence(first: part, next: \.parent).dropFirst().filter { $0 is ScrollNode }
        guard areas.contains(where: hand.isInside) else { return }
        // Nothing moves under a pointer that is down: `pressIsOver` goes on.
        intoView = IntoView(part: part, hand: hand, isDue: pressed == nil)
        if pressed == nil { needsLayout = true }
    }

    /// The pointer was let go of on this part. A second click counts for what lies under it: where one means something, all
    /// stays where it is until none can come.
    func pressIsOver(on part: Node?) {
        guard intoView != nil else { return }
        let due = { [weak self] in
            self?.intoView?.isDue = true
            self?.needsLayout = true
        }
        guard part?.takesDoubleClick == true else { return due() }
        intoView?.waits = beats.after(NSEvent.doubleClickInterval * Beats.millisecondsInASecond, due)
    }

    /// The part that is due comes into view: now it has its new size.
    private func showAskedPart() {
        guard let due = intoView, due.isDue, !isStale, !placesStale else { return }
        intoView = nil
        guard let part = due.part, part.surface === self, !part.frame.isEmpty else { return }
        part.revealAround(part.frame, keeping: due.hand)
    }

    /// Data, not look: how many layouts one frame runs where each asks for the next.
    // One for the change, one after the window asked what the content needs now, one for a field that scrolls into view,
    // one for a button that does, one for its menu.
    static let mostLayouts = 5

    private func layOut() {
        let measures = isStale || laidOut != bounds.size
        (isStale, wasOnlyAsked, placesStale) = (false, false, false)
        // The parts were asked what they show: what is said of them is asked again with it.
        if measures { toldStale = true }
        laidOut = bounds.size
        // A field that left the tree while it had the focus takes the text view with it.
        if editor != nil, editing?.surface !== self { endEditing() }
        covered = []
        var request = (measures ? nil : lastRequest) ?? Request()
        if let root {
            let pass = LayoutPass(theme: look.theme, scale: scale, mirrored: mirrored, view: bounds)
            pass.room = bounds.width
            pass.measures = measures
            if measures {
                request = root.measure(pass)
                laidFor = (request, bounds.width, pass.turnsOnRoom)
            }
            root.place(in: bounds, pass)
            placeOverlay(pass)
            if measures { request = holdingSearch(request, look.theme) }
            placeTip(pass)
            #if DEBUG
                counts.layouts += 1
                counts.measured = pass.measured
                counts.placed = pass.placed
            #endif
        }
        settleTiles()
        ringMoved()
        // What lies over the window was placed with the tree: the areas under it are drawn by the window.
        stripsCovered()
        itemsChanged()
        // Told as command search opens and closes too, also where the content needs the same: the window it grew
        // goes back to its size then.
        let searching = overlay is CommandSearchNode
        if request != lastRequest || searching != wasSearching {
            (lastRequest, wasSearching) = (request, searching)
            requestChanged?(request)
        }
    }

    /// Called by a node that draws, with the part of its box that shows.
    func cover(_ box: CGRect) {
        for cell in cells(in: box) { covered.insert(cell) }
    }

    private func cells(in box: CGRect) -> [Cell] {
        let box = box.intersection(bounds)
        guard !box.isEmpty else { return [] }
        let columns = Int(box.minX / Self.cell.width)...Int((box.maxX / Self.cell.width).rounded(.up)) - 1
        let rows = Int(box.minY / Self.cell.height)...Int((box.maxY / Self.cell.height).rounded(.up)) - 1
        return rows.flatMap { row in columns.map { Cell(column: $0, row: row) } }
    }

    /// A layer for each cell that something draws on, and none for the others: an empty area costs no memory.
    private func settleTiles() {
        for (cell, tile) in tiles where !covered.contains(cell) {
            tile.removeFromSuperlayer()
            tiles[cell] = nil
            pending.remove(cell)
        }
        for cell in covered {
            let whole = CGRect(
                x: Double(cell.column) * Self.cell.width, y: Double(cell.row) * Self.cell.height,
                width: Self.cell.width, height: Self.cell.height)
            let frame = whole.intersection(bounds)
            let tile = tiles[cell] ?? makeTile(cell)
            guard tile.frame != frame else { continue }
            tile.frame = frame
            mark(cell, tile, nil)
        }
    }

    private func makeTile(_ cell: Cell) -> TileLayer {
        let tile = TileLayer(painting: { [weak self] tile, context in self?.paint(cell, tile, in: context) })
        tile.contentsScale = scale
        tiles[cell] = tile
        sheet.addSublayer(tile)
        return tile
    }

    // MARK: Drawing

    package override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard let new = window?.backingScaleFactor, new != scale else { return }
        scale = new
        for tile in tiles.values { tile.contentsScale = new }
        layoutIsStale()
        redraw(bounds)
    }

    package override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        guard let window else { return }
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
    }

    package override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        responder = window?.observe(\.firstResponder) { [weak self] window, _ in
            // The window's first responder is changed on the main thread.
            MainActor.assumeIsolated { self?.responderChanged(window.firstResponder) }
        }
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(showsOrHides), name: NSWindow.didChangeOcclusionStateNotification,
                object: window)
        }
        showsOrHides()
    }

    /// Spec section 15, "Motion stops when hidden": the clock stands while no part of the window is on screen.
    @objc private func showsOrHides() {
        beats.isShowing = runsUnseen || window?.occlusionState.contains(.visible) == true
        // The parts have their places once the surface was laid out.
        if laidOut == bounds.size { lookAtScreen() }
        // No move of the pointer is told while the window is not seen: a tooltip that waits is given up.
        guard beats.isShowing else { return endTip() }
        hasShown = true
        guard changedUnseen else { return }
        changedUnseen = false
        for (cell, tile) in tiles { mark(cell, tile, nil) }
        for kept in scrolled { kept.strips?.redrawAll() }
    }

    /// The window closes: its parts are told now, whoever still holds the surface.
    func windowCloses() {
        runsUnseen = false
        beats.isShowing = false
        lookAtScreen()
        pressed?.windowCloses()
    }

    /// True once the window was on screen. Before that everything is drawn, so that it opens complete.
    private var hasShown = false
    /// True when something changed while the window was hidden: it is drawn when the window shows again.
    private var changedUnseen = false

    /// True in an app that a test drives: its window lies out of sight, where the system calls it hidden, and
    /// whoever drives it is its screen, so its clock runs all the same (spec section 23).
    var runsUnseen = false {
        didSet { showsOrHides() }
    }

    // SPEC 15: "Every cache … gives memory back when the system reports pressure: … row parts", and the
    // strips that are covered.
    package func memoryIsShort() {
        var left = root.map { [$0] } ?? []
        while let node = left.popLast() {
            (node as? RowsNode)?.giveBack()
            (node as? ScrollNode)?.strips?.giveBack()
            left += node.children
        }
    }

    package func themeChanged(to theme: Theme) {
        #if DEBUG
            switchStarted = Measure.threadNanoseconds()
        #endif
        wear(theme)
        // The system's text views are no part of what the surface draws: they are given the new colours here.
        for case let host as EditorHost in subviews {
            guard let view = host.scroll?.documentView as? FieldEditor else { continue }
            wear(view, ink: view.isEditable ? .ink : .off)
            view.updateInsertionPointStateAndRestartTimer(true)
        }
        // A theme may change sizes and spaces: then the tree is laid out again, and so it is when the same
        // theme is told again, because then something else of the look changed, such as "reduce motion". A
        // switch to a theme that differs only in colour measures nothing. No part is ever built again.
        let isSame = theme.name == worn?.name && theme.values == worn?.values
        if theme.measures != worn?.measures || isSame {
            layoutIsStale()
            // The window hears of other sizes also where the content needs the same.
            lastRequest = nil
        }
        worn = theme
        redraw(bounds)
        // A collection has its ring only with more contrast while its selected row shows.
        ringMoved()
        for node in moving.allObjects { node.themeChanged() }
        for node in wearing.allObjects { node.wear(theme) }
    }

    /// The content's ground and the system's own parts of the window (its buttons, its edge, the colour behind
    /// the content) change in the same turn, so one frame shows the whole switch.
    private func wear(_ theme: Theme) {
        // On the view's own layer, under everything: a hosted view lies between it and the grid.
        layer?.backgroundColor = theme[.bg].cgColor
        if let window { dress(window, theme) }
    }

    /// Makes this the content of a window, which wears the theme before: a window whose colour is set while its content
    /// moves in puts the content over its title bar, and its buttons are hidden and take no press (measured on macOS 27).
    func fill(_ window: NSWindow) {
        layer?.backgroundColor = look.theme[.bg].cgColor
        dress(window, look.theme)
        window.contentView = self
    }

    private func dress(_ window: NSWindow, _ theme: Theme) {
        window.backgroundColor = NSColor(cgColor: theme[.bg].cgColor)
        let name: NSAppearance.Name = theme.scheme == .dark ? .darkAqua : .aqua
        // Measured: setting an appearance costs main-thread time even when it is the one already worn.
        if window.appearance?.name != name { window.appearance = NSAppearance(named: name) }
    }

    /// "This area of the surface changed": the layers under it draw that area again on the next frame.
    func redraw(_ box: CGRect) {
        // The grid draws nothing of what an area shows on its strips: a change inside one is the strips' alone.
        if !scrolled.contains(where: { $0.strips?.takes(box) == true }) { redrawGrid(box) }
        for kept in scrolled { kept.strips?.redraw(box) }
        itemsChanged()
    }

    /// Spec section 15: nothing is drawn while no part of the window is on screen. False then, and what was
    /// asked is drawn when the window shows again.
    func mayDraw() -> Bool {
        guard hasShown, !beats.isShowing else { return true }
        changedUnseen = true
        return false
    }

    /// The same for the box of a part: the layers of the scrolled area it is in, where it is in one, and the
    /// grid where that area does not show them. The other areas are not asked: measured on 1,000 areas that
    /// scroll, asking each of them at each part placed took most of the first frame.
    func redraw(_ box: CGRect, of node: Node) {
        // Asked twice for each part that is placed: a plain walk, and none in a window that scrolls nothing.
        var (strips, around): (Strips?, Node?) = (nil, scrolled.isEmpty ? nil : node)
        while strips == nil, let part = around {
            strips = (part as? ScrollNode)?.strips
            around = part.parent
        }
        if strips?.isShown != true { redrawGrid(box) }
        strips?.redraw(box)
        itemsChanged()
    }

    /// The same for the window's grid alone, and not for the layers that lie over it.
    func redrawGrid(_ box: CGRect) {
        for cell in cells(in: box) {
            if let tile = tiles[cell] { mark(cell, tile, box) }
        }
    }

    /// Takes the layers of a scrolled area: they lie over the grid, and under the movers of custom parts,
    /// which may stand in the area.
    func lift(_ strips: Strips, on layer: CALayer) {
        // Those of areas that left are given up once the list has doubled, not at each new area: measured on
        // 1,000 areas that scroll, a walk of the list at each was half the layout.
        if scrolled.count >= pruneAt {
            scrolled.removeAll { $0.strips == nil }
            pruneAt = 2 * max(scrolled.count, 8)
        }
        scrolled.append(Strips.Kept(strips: strips))
        lifted.insertSublayer(layer, at: 0)
    }

    private func mark(_ cell: Cell, _ tile: TileLayer, _ box: CGRect?) {
        guard mayDraw() else { return }
        pending.insert(cell)
        if let box {
            tile.setNeedsDisplay(box.offsetBy(dx: -tile.frame.minX, dy: -tile.frame.minY))
        } else {
            tile.setNeedsDisplay()
        }
    }

    /// Something of the window came to lie over its parts, or went.
    func coverChanged() {
        for node in moving.allObjects { node.moversChanged() }
        stripsCovered()
    }

    private func stripsCovered() {
        for kept in scrolled { kept.strips?.coverChanged() }
    }

    /// Passes a scroll on with its phase, for a part that wants it (spec section 11).
    func scroll(_ distance: CGSize, phase: Input.Phase, momentum: Bool, from start: Node?) {
        guard let start else { return }
        // Who scrolls by hand decides what shows.
        intoView = nil
        // The first part that takes it, from the part under the pointer out.
        _ = sequence(first: start, next: \.parent).contains {
            $0.scroll(by: distance, phase: phase, momentum: momentum)
        }
    }

    /// True while the part with the focus is in the layer over the window, as the field of command search is:
    /// its ring is drawn on that layer.
    private var focusIsInOverlay: Bool { overlay.map { focused?.isInside($0) == true } ?? false }

    /// True while the part with the focus shows on the layers of a scrolled area around it.
    private var focusIsLifted: Bool {
        sequence(first: focused, next: { $0?.parent }).dropFirst().contains { ($0 as? ScrollNode)?.isLifted == true }
    }

    /// Clears what a layer is asked to draw, moves the context to the layer's corner on the surface, and gives
    /// the painter and the area asked, on the surface.
    private func painting(in context: CGContext, at corner: CGPoint, scale: Double) -> (Painter, CGRect) {
        let box = context.boundingBoxOfClipPath
        context.clear(box)
        context.translateBy(x: -corner.x, y: -corner.y)
        let area = box.offsetBy(dx: corner.x, dy: corner.y)
        return (Painter(context, theme: look.theme, scale: scale, fonts: look.fonts), area)
    }

    private func paint(_ cell: Cell, _ tile: TileLayer, in context: CGContext) {
        // First: what a part changes while it is drawn may ask for this layer once more.
        pending.remove(cell)
        let (painter, area) = painting(in: context, at: tile.frame.origin, scale: tile.contentsScale)
        if let root { paint(root, behind(painter), area) }
        // The ring in a scrolled area moves with the area's own layers: one drawn here under them would stay behind.
        if !focusIsInOverlay, !focusIsLifted { paintRing(painter) }
        if let overlay { paint(overlay, painter, area) }
        if focusIsInOverlay { paintRing(painter) }
        if let tip { paint(tip, painter, area) }
        #if DEBUG
            counts.draws += 1
            counts.layerBits = max(counts.layerBits, context.bitsPerPixel)
            if !inFrame {
                inFrame = true
                counts.frames += 1
                // Every layer drawn before the main thread is free again belongs to the same frame.
                DispatchQueue.main.async { [weak self] in self?.inFrame = false }
            }
            frameMayBeWhole()
        #endif
    }

    #if DEBUG
        /// The first frame and a theme switch end with the last layer drawn, of the grid or of a strip.
        private func frameMayBeWhole() {
            guard pending.isEmpty, stripsWaiting == 0 else { return }
            if counts.firstFrameMilliseconds == 0 { counts.firstFrameMilliseconds = Measure.sinceStart() }
            if let started = switchStarted {
                counts.switchMilliseconds = Double(Measure.threadNanoseconds() - started) / 1e6
                switchStarted = nil
            }
        }
    #endif

    /// The painter of the window's parts. Behind a dialog they are dimmed: their text and marks are in
    /// `color.off`, the colour of what cannot be used now.
    private func behind(_ painter: Painter) -> Painter {
        guard overlay?.isModal == true else { return painter }
        var dimmed = painter
        dimmed.tone = Painter.Tone(ink: .off, bold: false, lines: .edge)
        return dimmed
    }

    /// Draws the nodes that touch `area`, parents before children, each inside its own box. The painter counts
    /// in points of the surface.
    private func paint(_ node: Node, _ painter: Painter, _ area: CGRect) {
        guard node.frame.intersects(area) else { return }
        if node.paints {
            var own = painter
            own.isRightToLeft = mirrored
            if node.isTurned { own.flip = node.frame.width }
            // What of the part is drawn now, in its own points.
            own.area = area.intersection(node.frame).offsetBy(dx: -node.frame.minX, dy: -node.frame.minY)
            painter.inside(node.frame) { node.draw(own) }
            count(\.painted)
        }
        let children = node.paintedChildren
        guard !children.isEmpty else { return }
        var inner = painter
        if let tone = node.tone { inner.tone = tone }
        if node.clips {
            painter.clipped(to: node.frame) { paint(children, inner, area) }
        } else {
            paint(children, inner, area)
        }
    }

    /// By place, and with a painter of its own only where a node sets a tone: measured on a theme switch of
    /// 1,000 controls, where the build is not optimised `for … in` and a copy of the painter for each node
    /// took 1 of every 8 parts of the drawing.
    private func paint(_ nodes: [Node], _ painter: Painter, _ area: CGRect) {
        var place = 0
        while place < nodes.count {
            paint(nodes[place], painter, area)
            place += 1
        }
    }

    /// Lays out and draws what changed now, without waiting for the screen's next frame: before a window is
    /// shown, so that it never shows an empty frame first (spec section 4), and for a test that cannot wait on one.
    func drawNow() {
        layoutSubtreeIfNeeded()
        for (cell, tile) in tiles where pending.contains(cell) { tile.displayIfNeeded() }
        for kept in scrolled { kept.strips?.drawNow() }
    }

    /// Draws parts on a layer of their own that lies over the grid, a strip of a scrolled area or its bar.
    /// `corner` is where the layer's corner lies on the surface now, and `tone` what the parts around them
    /// ask of everything inside.
    func paint(_ nodes: [Node], under tone: Painter.Tone?, at corner: CGPoint, scale: Double, in context: CGContext) {
        let (plain, area) = painting(in: context, at: corner, scale: scale)
        var toned = plain
        toned.tone = tone
        for node in nodes { paint(node, toned, area) }
        // Also the ring of a part beside the area, which reaches over its edge.
        if !focusIsInOverlay { paintRing(plain) }
        count(\.draws)
        #if DEBUG
            frameMayBeWhole()
        #endif
    }

    #if DEBUG
        /// True when every change has been laid out and drawn, on the grid and on the strips.
        var isDrawn: Bool { pending.isEmpty && !isStale && stripsWaiting == 0 }
        /// How many scrolled areas have a layer that shows and has not drawn yet.
        var stripsWaiting = 0
    #endif

    /// Everything the surface shows, drawn in one go with the calls that draw it on screen: for a picture and
    /// for a block.
    func paintAll(_ painter: Painter, typed: Bool = true) {
        isPictured = true
        defer { isPictured = false }
        if let root { paint(root, behind(painter), bounds) }
        // As on the screen: the text view of the field with the focus lies over everything.
        if !focusIsInOverlay { paintRing(painter) }
        if let overlay { paint(overlay, painter, bounds) }
        if focusIsInOverlay { paintRing(painter) }
        if let tip { paint(tip, painter, bounds) }
        if typed { paintEditor(painter) }
    }
}

/// What a surface counts in a debug build. A release build compiles no counting.
struct Counts {
    var frames = 0
    /// How often a layer of the grid was drawn, and how often a part was drawn on one.
    var draws = 0
    var painted = 0
    /// The most bits a pixel had in any layer that was drawn.
    var layerBits = 0
    var down = 0
    var dragged = 0
    var up = 0
    var rightDown = 0
    var scroll = 0
    var keys = 0
    /// How often a press on a title bar handed the window to the system to be moved.
    var windowDrags = 0
    /// How often the tree was laid out, and how many nodes the last layout measured and placed.
    var layouts = 0
    var measured = 0
    var placed = 0
    /// From the start of the process to the first frame drawn, for the start budget.
    var firstFrameMilliseconds = 0.0
    /// Main-thread processor time from the last theme change to its last layer drawn, the window's own parts
    /// included.
    var switchMilliseconds = 0.0
}
