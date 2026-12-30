import CoreGraphics
import Foundation

/// The rows of a list, a tree or a table (CONTROLS, "Collections"). "Only the rows in view exist": a row has
/// nodes while it shows, and a few above and below it, and none before or after. All rows have one height, so
/// where a row stands is its place times that height and "the scroll position never has to be guessed". A list with columns
/// has several rows side by side in each line: what is said of heights here is then said of lines.
@MainActor final class RowsNode: Node {
    /// It draws the rows that show and no others.
    override var drawsByView: Bool { true }

    /// What happened to the rows it shows.
    typealias Change = ListChange

    /// Hands the text of each row from a place on to `take`, in order, until `take` answers false or the rows
    /// end. One call reads many rows: a call for each row cost five times what the app's own text did
    /// (100,000 rows, optimised build: 6.5 ms against 1.4).
    typealias Reads = @MainActor (_ from: Int, _ take: (String) -> Bool) -> Void

    /// Where the rows come from. The node holds none of them.
    struct Source {
        var count: @MainActor () -> Int
        /// The parts of the row at a place.
        var row: @MainActor (Int) -> [Node]
        /// The texts of the rows from a place on, for typing to jump by. Nil where typing does not jump.
        var reads: Reads?
        /// The folding of a tree's rows. Nil for rows that do not fold.
        var folds: Folds?
        /// What a screen reader is told of the row at a place: the kind of collection, and the row's place
        /// in words. Nil for a list.
        var told: (@MainActor (Int) -> (kind: Item.Collection, value: String))?
        /// The cells of a table's rows. Nil for rows that have none.
        var cells: Cells?
        /// How its rows are moved by the user. Nil where the app does not allow it.
        var moves: Moves?
        /// True where the rows can be dragged out, onto a part that takes them. Rows that move can be too.
        var drags = false
    }

    /// The cells of a table's rows (CONTROLS, "Table"), counted from 0 among the columns that show.
    struct Cells {
        /// True where a column can be edited: the keyboard is then on one cell of the row.
        var isEdited: @MainActor () -> Bool
        var count: @MainActor () -> Int
        /// Where a cell stands on the surface, from side to side.
        var span: @MainActor (_ cell: Int) -> (start: Double, width: Double)?
        /// The cell at this distance from the surface's edge.
        var at: @MainActor (_ x: Double) -> Int?
        /// What a screen reader calls the cell: its column's title.
        var name: @MainActor (_ cell: Int) -> String
        /// The text to edit of a cell. Nil for a cell that cannot be edited.
        var text: @MainActor (_ place: Int, _ cell: Int) -> String?
        var take: @MainActor (_ place: Int, _ cell: Int, String) -> Void
        /// Brings a cell's column into view, where the columns need more room than the table has.
        var reveal: @MainActor (_ cell: Int) -> Void
    }

    /// How the rows of a tree fold (CONTROLS, "Tree").
    struct Folds {
        /// True for a row that is unfolded, nil for one that holds nothing.
        var isOpen: @MainActor (Int) -> Bool?
        /// Unfolds or folds a row; with `deep`, everything below it too.
        var set: @MainActor (_ place: Int, _ open: Bool, _ deep: Bool) -> Void
        /// The row that holds this one. Nil at the first level.
        var parent: @MainActor (Int) -> Int?
        /// True when a press this far from the start of the rows is on the fold arrow of the row.
        var hitsArrow: @MainActor (_ place: Int, _ x: Double, Theme) -> Bool
    }

    /// Data, not look: how many rows beyond each end of the view have nodes, so that a short scroll shows a
    /// row that is already there.
    static let spare = 2

    let name: String
    let source: Source
    let picked: Picked
    private let tall: Token<Double>
    /// The least width of a thing where several stand side by side. Nil for rows as wide as the collection.
    private let least: Token<Double>?
    /// How many stand side by side: one, but for a list with columns that has the room for more.
    private(set) var lanes = 1
    var hasColumns: Bool { least != nil }
    var onOpen: (@MainActor (Int) -> Void)?
    /// The names its rows show, where the user types them (`RowsNames.swift`).
    var names: Names?
    /// True for the press that brought the keyboard here, until it is over.
    var cameByPress = false
    /// What shows in place of the rows while there are none.
    private let blank: EmptyStateNode
    /// The rows that have nodes, by place.
    private(set) var rows: [Int: RowNode] = [:]
    /// Rows that left the view, emptied, for the rows that come into it (SPEC 15, "Scrolling reuses them"):
    /// no more than showed, and none after the system reported pressure.
    private var spares: [RowNode] = []
    /// How far the rows are moved up, from nought to what is out of view.
    private(set) var offset = 0.0
    private(set) lazy var bar = ScrollBarNode(.down) { [weak self] in
        // As with the wheel: what was typed in a cell is taken before its row can leave the view.
        self?.commitCell()
        self?.move(to: $0)
    }
    /// The height it had when its rows were last placed, and that of a row then.
    private var placed = (tall: 0.0, pitch: 0.0, lanes: 1)
    /// The height of a row in the theme of the last layout.
    private(set) var pitch = 0.0
    /// Where a range that shift extends starts, and the row the keyboard is on.
    var anchor: Int?
    var lead: Int?
    /// True while the rows are selected from here.
    private var selects = false
    /// The cell the keyboard is on in a table whose cells can be edited, the cell that is typed in, and what
    /// was typed there.
    var cell = 0
    var edited: (place: Int, cell: Int)?
    var draft = ""
    /// A drag of the selected rows that may be under way: where the press was, and the gap it is over now.
    var drag: (start: CGPoint, gap: Int?)?
    /// True once the drag went towards an edge or away from both: one that begins at an edge scrolls nothing by a hand
    /// that is not quite still.
    var scrollsUnderDrag = false
    /// A press that selects when it ends as a click, and not before, since it may be a drag: one on one of several
    /// selected rows, which drags them all, and one with ⌘, which may be held for the drop.
    var pressedOne: Int?
    /// The keys that were held at that press.
    var pressedHeld: Key.Held = []
    /// The places in the app's list of the rows that are dragged out: worked out once, and again when the rows change.
    var carriedRows: IndexSet?
    /// What was typed to jump by, and the beat that forgets it.
    var typed = ""
    /// The first eight letters of each row's text as far as the rows were asked, for typing to jump, and how
    /// many rows were looked at for what is typed now. Both start anew when the rows change.
    var firsts: [UInt64] = []
    var sought = 0
    /// The beats that forget what was typed, and that look further where a press had no time left.
    var forgets: Beat?
    var seeks: Beat?
    /// How long a press or a beat may look for the row, in milliseconds. SPEC 15 gives each piece of the look
    /// 2 ms on the main thread, the key or the beat and the drawing with it: with 2 ms of looking a piece took
    /// 2.01 to 2.16 ms (debug build, 100,000 rows), so the look leaves a quarter of a millisecond for the rest.
    var seekTime = 1.75
    /// Held so that the watching ends when this node is freed.
    var watching: [Watch] = []
    /// What makes the rows, where it lives no longer than they do: the rows of a tree.
    var keeps: AnyObject?
    #if DEBUG
        /// How many rows were given nodes since the start, for the tests of "only the rows in view exist".
        private(set) var built = 0
        private(set) var made = 0
    #endif
    var spareCount: Int { spares.count }

    /// The system is short of memory: the rows that wait to be reused are let go of.
    func giveBack() { spares = [] }

    init(
        named name: String, _ source: Source, picked: Picked, tall: Token<Double>, columns least: Token<Double>? = nil,
        empty: [Node]
    ) {
        self.name = name
        self.source = source
        self.picked = picked
        self.tall = tall
        self.least = least
        // "Empty: an empty state (see Messages)": loose parts of the app stand in its dashed outline too.
        if empty.count == 1, let state = empty[0] as? EmptyStateNode {
            blank = state
        } else {
            let lines = LineNode(.down, gap: .space4, align: .center)
            lines.hold(empty)
            blank = EmptyStateNode()
            blank.hold([lines])
        }
        super.init()
        if source.count() == 0 { hold([blank]) }
        watching.append(
            picked.watch { [weak self] in
                self?.showStates()
                if let self { surface?.announce(.selection, of: self) }
            })
    }

    var count: Int { source.count() }

    override func joined() { askForName() }

    override var clips: Bool { true }
    override var paints: Bool { true }
    // As many stand side by side as the width has room for, so the width says how tall they all are.
    override var wrapsItself: Bool { hasColumns }
    override var takesFocus: Bool { count > 0 }
    /// An empty one has no row to press: a press in its empty state is one beside every control. A drag goes on.
    override var takesPointer: Bool { count > 0 || drag != nil }
    // Typing that jumps is no text: the letters it uses are taken as keys, and every other key goes on to the commands.
    override var takesText: Bool { edited != nil }
    override var keepsTab: Bool { edited != nil }
    override var speaksAlone: Bool { count > 0 }
    /// The keyboard's row, or the first: a collection that takes the focus in a scrolled area does not move
    /// the area to its end.
    override var takesDoubleClick: Bool { onOpen != nil || names != nil || source.cells?.isEdited() == true }
    override var shownWithFocus: CGRect { count > 0 ? box(of: min(lead ?? 0, count - 1)) : frame }
    /// CONTROLS: "Its focus ring goes round the rows", not round the room a collection that fills is given
    /// under its last row.
    override var ringBox: CGRect {
        let tall = count > 0 ? length : frame.height
        let box = CGRect(x: 0, y: 0, width: frame.width, height: min(frame.height, tall))
        guard let surface else { return box }
        // From wall to wall there is no room outside: the ring stands just inside, where nothing cuts it.
        let (reach, view) = (Self.ringReach(surface.look.theme), surface.view(of: self))
        let hasRoom = frame.minX - reach >= view.minX && frame.maxX + reach <= view.maxX
        return hasRoom ? box : box.insetBy(dx: reach, dy: reach)
    }
    /// A selected row that shows is filled while the keyboard is here, and says it: no ring as well, but for a user who
    /// asked for more contrast.
    override var needsRing: Bool {
        guard let surface, !surface.look.wantsContrast else { return true }
        let view = surface.view(of: self)
        return !rows.contains { place, row in
            picked.rows.contains(place) && row.frame.intersection(view).height >= pitch / 2
        }
    }
    override func ownWish() -> Pair<Wish.Kind> {
        Pair(width: .fill, height: surface?.laysOutABlock == true ? .hug : .fill)
    }

    // MARK: Layout

    override func ask(_ pass: LayoutPass) -> Request {
        // A row is a target for the pointer, never lower than the smallest one. A theme file may give both any
        // height above nought: a row is never under one point, so the rows in view are never more than the
        // points of the room.
        pitch = max(pass.theme[tall], pass.theme[.sizeTarget], 1)
        guard count > 0 else { return blank.measure(pass) }
        let side = pass.theme[.sizeTarget]
        if hasColumns { pass.turnsOnRoom = true }
        // Not kept: a window may only ask what it would be in another width.
        let tall = length(lanes(in: pass.room, pass.theme))
        return Request(least: CGSize(width: side, height: pitch), wanted: CGSize(width: side, height: tall))
    }

    private func lanes(in width: Double, _ theme: Theme) -> Int {
        guard let least, width.isFinite else { return 1 }
        // Never more than there are points: a theme file may give any width above nought.
        return max(Int(width / max(theme[least], theme[.sizeTarget], 1)), 1)
    }

    /// How tall all of them are together, so many side by side.
    private func length(_ lanes: Int) -> Double { Double((count + lanes - 1) / lanes) * pitch }
    private var length: Double { length(lanes) }

    /// How far down in all of them the line of this one begins.
    func top(of place: Int) -> Double { Double(place / lanes) * pitch }

    override func arrange(_ pass: LayoutPass) {
        if count > 0 { settle(pass, marks: pass.measures) } else { blank.place(in: frame, pass) }
    }

    /// Gives nodes to the rows that show now and to no other, and each its box. Where rows went is drawn again if `marks`:
    /// not after a scroll, which moves or draws again all that shows.
    private func settle(_ pass: LayoutPass, marks: Bool) {
        let count = count
        guard pitch > 0 else { return }
        let tall = frame.height
        lanes = lanes(in: frame.width, pass.theme)
        // Lower than it was: the chosen row that was in sight stays there, and no more is scrolled than that takes.
        let chosen = picked.rows
        let kept = lead.map(chosen.contains) == true ? lead : chosen.last
        func wasInSight(_ place: Int) -> Bool {
            let top = Double(place / placed.lanes) * pitch
            return top < offset + placed.tall && top + pitch > offset
        }
        if placed.pitch == pitch, placed.lanes != lanes {
            // Others stand side by side than before: the chosen one, or else the first that showed, stays where it was.
            let stays = kept.flatMap { wasInSight($0) ? $0 : nil } ?? Int(offset / pitch) * placed.lanes
            offset += Double(stays / lanes - stays / placed.lanes) * pitch
            if kept == stays { offset = min(max(offset, top(of: stays) + pitch - tall), top(of: stays)) }
        } else if tall < placed.tall, tall > 0, pitch == placed.pitch, let kept, wasInSight(kept) {
            let top = top(of: kept)
            offset = max(offset, min(top, top + pitch - tall))
        }
        placed = (tall, pitch, lanes)
        offset = min(max(offset, 0), max(length - tall, 0))
        // What shows of its own box: in a scrolled area the collection is as tall as all its rows.
        let seen = frame.intersection(pass.view)
        let (top, bottom) = seen.isEmpty ? (0, 0) : (seen.minY - frame.minY, seen.maxY - frame.minY)
        let first = min(max(Int((offset + top) / pitch) - Self.spare, 0) * lanes, count)
        let last = min((Int(((offset + bottom) / pitch).rounded(.up)) + Self.spare) * lanes, count)
        let wanted = first..<max(last, first)
        var differs = children.count != wanted.count + 1
        // No more wait than showed.
        let most = max(rows.count, wanted.count)
        for (place, row) in rows where !wanted.contains(place) {
            rows[place] = nil
            if spares.count < most { spares.append(row.emptied()) }
            differs = true
        }
        for place in wanted where rows[place] == nil {
            if let spare = spares.popLast() {
                rows[place] = spare.reused(place, source.row(place))
            } else {
                rows[place] = RowNode(place, source.row(place))
                #if DEBUG
                    made += 1
                #endif
            }
            differs = true
            #if DEBUG
                built += 1
            #endif
        }
        if differs { hold(wanted.compactMap { rows[$0] } + [bar], marks: marks) }
        let (selected, focused) = (picked.rows, surface?.focused === self)
        // The rows are measured while the window is placed: what is measured after them, a dialog over the window,
        // has the room it had before.
        let offered = pass.room
        defer { pass.room = offered }
        for place in wanted {
            guard let row = rows[place] else { continue }
            row.state = selected.contains(place) ? (focused ? .selected : .marked) : .plain
            let box = box(of: place, mirrored: pass.mirrored)
            pass.room = box.width
            _ = row.measure(pass)
            row.place(in: box, pass)
        }
        showCell(pass.theme)
        bar.fit(in: frame, content: length, offset: offset, pass)
    }

    override func pointerIsOverArea(_ over: Bool) -> Bool {
        bar.areaHasPointer(over)
        return true
    }

    /// Places the rows again without a layout of the window: after a scroll, or a change of the rows that
    /// leaves the box of the collection as it is.
    func relay() {
        guard let surface, count > 0, children.first !== blank else { return resized() }
        let pass = LayoutPass(
            theme: surface.look.theme, scale: surface.scale, mirrored: surface.mirrored,
            view: surface.view(of: self).intersection(frame))
        settle(pass, marks: false)
        changed()
        surface.partsMoved()
    }

    override func scrollAtEdge(_ point: CGPoint, moves: Bool) -> Bool {
        guard let surface else { return false }
        let new = held(offset + surface.edgeStep(at: point, of: self, .down))
        guard moves else { return new != offset }
        // As under the wheel: the row of a cell that is typed in may go out of view.
        commitCell()
        return move(to: new)
    }

    /// The nearest place it can be scrolled to.
    private func held(_ new: Double) -> Double { min(max(new, 0), max(length - frame.height, 0)) }

    @discardableResult func move(to new: Double) -> Bool {
        let new = held(new)
        guard new != offset else { return false }
        offset = new
        bar.scrolled()
        relay()
        return true
    }

    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        guard count > 0 else { return false }
        // The row of a cell that is typed in may scroll out of view: what was typed is taken first.
        if distance.height != 0 { commitCell() }
        return move(to: offset - distance.height)
    }

    // MARK: The rows changed

    /// The app's list changed by these rows. What is selected stays on the things it was on.
    func rowsChanged(_ change: Change) {
        (firsts, sought) = ([], 0)
        names?.pressed = nil
        names?.waits = nil
        // A cell that is typed in stays with its row. The typing ends only where that row is gone, is another
        // now, or may stand elsewhere.
        switch change {
        case .added(let range):
            if let now = edited, now.place >= range.lowerBound { edited = (now.place + range.count, now.cell) }
        case .removed(let range):
            if let now = edited, range.contains(now.place) {
                stopEditing(relays: false)
            } else if let now = edited, now.place >= range.upperBound {
                edited = (now.place - range.count, now.cell)
            }
        case .replaced(let place): if edited?.place == place { stopEditing(relays: false) }
        case .moved, .all: stopEditing(relays: false)
        }
        carriedRows = nil
        defer { carryAnew() }
        var selected = picked.rows
        func moved(_ place: Int?, from start: Int, by count: Int) -> Int? {
            place.map { $0 >= start ? $0 + count : $0 }
        }
        switch change {
        case .added(let range):
            selected.shift(startingAt: range.lowerBound, by: range.count)
            (anchor, lead, pressedOne) = (
                moved(anchor, from: range.lowerBound, by: range.count),
                moved(lead, from: range.lowerBound, by: range.count),
                moved(pressedOne, from: range.lowerBound, by: range.count)
            )
            rows = Dictionary(
                uniqueKeysWithValues: rows.map {
                    ($0.key >= range.lowerBound ? $0.key + range.count : $0.key, $0.value)
                })
        case .removed(let range):
            selected.remove(integersIn: range)
            selected.shift(startingAt: range.upperBound, by: -range.count)
            if let place = anchor, range.contains(place) { anchor = nil }
            if let place = lead, range.contains(place) { lead = nil }
            if let place = pressedOne, range.contains(place) { pressedOne = nil }
            (anchor, lead, pressedOne) = (
                moved(anchor, from: range.upperBound, by: -range.count),
                moved(lead, from: range.upperBound, by: -range.count),
                moved(pressedOne, from: range.upperBound, by: -range.count)
            )
            rows = Dictionary(
                uniqueKeysWithValues: rows.filter { !range.contains($0.key) }.map {
                    ($0.key >= range.upperBound ? $0.key - range.count : $0.key, $0.value)
                })
        case .replaced(let place): rows[place] = nil
        case .moved(let places, let at):
            // The rows that show go along with their things, and so does what is selected and the keyboard.
            func went(_ place: Int) -> Int { Change.place(place, after: places, to: at) }
            if !picked.followsThings { selected = IndexSet(selected.map(went)) }
            (anchor, lead, pressedOne) = (anchor.map(went), lead.map(went), pressedOne.map(went))
            rows = Dictionary(uniqueKeysWithValues: rows.map { (went($0.key), $0.value) })
            // The same places show as before, with other rows at them: the rows are put in their new order.
            if children.first !== blank { hold(rows.keys.sorted().compactMap { rows[$0] } + [bar]) }
        case .all:
            // shortcut: a list that is set anew keeps the places that were selected, not the things; a table
            // that sorts hands over where each row went.
            (rows, pressedOne) = ([:], nil)
            selected = selected.filteredIndexSet { $0 < count }
            if let place = anchor, place >= count { anchor = nil }
            if let place = lead, place >= count { lead = nil }
            // Where the rows stand in a new order, the keyboard stays with what is selected.
            if picked.followsThings, source.cells != nil { (anchor, lead) = (picked.rows.first, picked.rows.first) }
        }
        for (place, row) in rows { row.place = place }
        if !picked.followsThings, selected != picked.rows { select(selected, lead: lead) }
        // A collection that fills its room keeps its box whatever its rows; any other is as tall as they are. So is a
        // small window (`Window.Compact`).
        let wasBlank = children.first === blank
        if wasBlank != (count == 0) {
            rows = [:]
            hold(count == 0 ? [blank] : [])
            resized()
        } else if held.height.fills, surface?.window?.isCompact != true {
            relay()
        } else {
            resized()
        }
    }

    // MARK: Selecting

    /// Selects rows from here. What is selected from elsewhere, as an undo does, takes the keyboard's row
    /// along; what is selected here leaves it where the press or the key put it.
    func select(_ rows: IndexSet, lead: Int?) {
        selecting { picked.set(rows, lead: lead) }
    }

    /// Runs work that selects rows as the rows' own: the keyboard's row is not taken along.
    func selecting(_ work: () -> Void) {
        selects = true
        defer { selects = false }
        work()
    }

    private func showStates() {
        let (selected, focused) = (picked.rows, surface?.focused === self)
        if !selects, let first = selected.first, lead.map({ !selected.contains($0) }) ?? true {
            (anchor, lead) = (first, first)
            // Not before the first layout: until then no row has a place.
            if pitch > 0, first < count, surface?.focusesByPress != true { reveal(first) }
        }
        for (place, row) in rows {
            row.state = selected.contains(place) ? (focused ? .selected : .marked) : .plain
        }
        if let surface { showCell(surface.look.theme) }
        if focused { surface?.ringMoved() }
        surface?.itemsChanged()
    }

    override func takeTyped() { commitCell() }

    override func focusChanged() {
        // Leaving the table takes what was typed in a cell, as leaving a field does.
        if surface?.focused !== self { commitCell() } else { cameByPress = surface?.focusesByPress == true }
        showStates()
    }

    // By the keyboard the menu is about the selected rows: it opens at the row the keyboard is on where
    // that one is selected, else at the first selected row; with nothing selected, at the keyboard's row.
    override var keySpot: CGPoint {
        let rows = picked.rows
        guard let place = lead.flatMap({ rows.contains($0) ? $0 : nil }) ?? rows.first ?? lead, pitch > 0 else {
            return super.keySpot
        }
        let box = box(of: place)
        return CGPoint(x: box.midX - frame.minX, y: min(max(box.midY - frame.minY, 0), max(frame.height - 1, 0)))
    }

    // A right click on a row that is not selected selects it, so that the menu that opens is about it. By the
    // keyboard there is no row under a pointer: the menu is about the selected rows, or else about the keyboard's
    // row, and where there is none of either no row is selected for it.
    override func menu(at point: CGPoint, byKey: Bool) -> Bool {
        // Where no menu will open, here or around the rows, nothing is selected.
        guard opensMenu else { return false }
        let about = byKey ? (picked.rows.isEmpty ? lead : nil) : place(at: point)
        if let about, !picked.rows.contains(about) { pick(about, []) }
        // The commands of the menu are about the collection the keyboard is on, "move up" for one: it is
        // put here, as a press of the main button puts it. The menu may be that of the table around the rows.
        if takesFocus { surface?.focus(self, byPress: !byKey) }
        return super.menu(at: point, byKey: byKey)
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        commitCell()
        guard let place = place(at: point) else {
            // A press under the last row selects nothing.
            (anchor, lead) = (nil, nil)
            return select(IndexSet(), lead: nil)
        }
        // A press on the fold arrow folds, and selects nothing: the arrow is "in the same spot whether it is
        // folded or open", so a second press there takes the first one back.
        if let folds = source.folds, let open = folds.isOpen(place), let surface,
            folds.hitsArrow(place, surface.mirrored ? frame.width - point.x : point.x, surface.look.theme)
        {
            return setFold(folds, at: place, open: !open, deep: surface.held.contains(.option))
        }
        if let cells = source.cells, cells.isEdited(), let at = cells.at(frame.minX + point.x) { cell = at }
        pressOnName(at: point, of: place, clicks: clicks)
        // The first press of a double click selected the row. "Return or double-click starts."
        if clicks == 2 {
            if edit(place) { return }
            if let onOpen { return onOpen(place) }
            if typeName(place) { return }
        }
        let canDrag = source.moves != nil || source.drags
        let held = surface?.held ?? []
        let waits = held.isEmpty ? picked.rows.count > 1 && picked.rows.contains(place) : held == .command
        if canDrag, picked.isMany, waits {
            (pressedOne, pressedHeld) = (place, held)
        } else {
            pick(place, held)
        }
        if canDrag { (drag, scrollsUnderDrag) = ((point, nil), false) }
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        dragRows(to: point)
        // Rows that go somewhere are no click.
        if drag?.gap != nil || surface?.carried != nil { names?.pressed = nil }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        dropRows()
        cameByPress = false
        clickedOnName(inside: inside && place(at: point) == names?.pressed)
    }

    override func cancelPress() -> Bool {
        names?.pressed = nil
        return callOffDrag()
    }

    override var toldWhileHeld: Told? {
        drag?.gap == nil ? nil : Told(name: "", key: nil, line: Words.dropRow)
    }

    // "Arrow keys move; with shift they extend. Command-A selects all."
    override func key(_ key: Key) -> Bool {
        let count = count
        guard count > 0 else { return false }
        if edited != nil { return cellKey(key) }
        let selected = picked.rows
        let plain = Key(key.base)
        let aside: [Key] = hasColumns ? [.left, .right] : []
        let moves: [Key] = [.up, .down, .home, .end, .pageUp, .pageDown] + aside
        if moves.contains(plain), key.held.isEmpty || key.held == .shift {
            let page = max(Int(frame.height / max(pitch, 1)) - 1, 1)
            let to: Int
            switch plain {
            case .home: to = 0
            case .end: to = count - 1
            case .up, .pageUp: to = line(plain == .up ? -1 : -page, from: lead ?? selected.first)
            case .down, .pageDown: to = line(plain == .down ? 1 : page, from: lead ?? selected.last)
            default:
                let isBack = (plain == .left) != (surface?.mirrored == true)
                to = isBack ? (lead ?? selected.first ?? count) - 1 : (lead ?? selected.last ?? -1) + 1
            }
            walk(to: min(max(to, 0), count - 1), extend: key.held == .shift)
            return true
        }
        if let folds = source.folds, plain == .left || plain == .right, key.held.subtracting(.option).isEmpty,
            let place = lead ?? selected.first
        {
            fold(
                folds, at: place, open: (plain == .right) != (surface?.mirrored == true),
                deep: key.held.contains(.option))
            return true
        }
        if key == .command("a"), picked.isMany {
            select(IndexSet(integersIn: 0..<count), lead: lead)
            return true
        }
        // "Left and right between cells when editing is on."
        if let cells = source.cells, cells.isEdited(), key == .left || key == .right {
            let step = (key == .right) != (surface?.mirrored == true) ? 1 : -1
            cell = min(max(cell + step, 0), cells.count() - 1)
            cells.reveal(cell)
            showStates()
            return true
        }
        // Where return types a name, the row is opened as in the Finder.
        if key == Key.down.holding(.command), names != nil, let onOpen, let place = lead ?? selected.first {
            onOpen(place)
            return true
        }
        if key == .return || key == .keypadEnter, let place = lead ?? selected.first {
            if edit(place) || typeName(place) { return true }
            if let onOpen {
                onOpen(place)
                return true
            }
        }
        if let reads = source.reads, key.held.subtracting(.shift).isEmpty {
            switch key.base {
            case .character(let letter): return jump(typed + String(letter), reads)
            case .named(.space) where !typed.isEmpty: return jump(typed + " ", reads)
            case .named(.delete) where !typed.isEmpty: return jump(String(typed.dropLast()), reads)
            default: break
            }
        }
        return false
    }

    // MARK: Spoken

    /// Folds or unfolds a row of a tree, and tells a screen reader.
    func setFold(_ folds: Folds, at place: Int, open: Bool, deep: Bool) {
        folds.set(place, open, deep)
        let index = items.firstIndex {
            guard case .row(let at, _, _, _, _) = $0.role else { return false }
            return at == place
        }
        surface?.announce(open ? .opened : .closed, of: self, at: index)
    }

    // "kinds, list, 4 items", then "label, 3, 2 of 4, selected". Rows out of view have no element; the
    // keyboard brings each into view and it is told then.
    override var items: [Item] {
        let (count, selected, focused) = (count, picked.rows, surface?.focused === self)
        let view = CGRect(origin: .zero, size: frame.size)
        return children.compactMap { $0 as? RowNode }.compactMap { row in
            let box = row.frame.offsetBy(dx: -frame.minX, dy: -frame.minY).intersection(view)
            guard !box.isEmpty else { return nil }
            let place = row.place
            let told = source.told?(place) ?? (.list, Words.place(place + 1, of: count))
            var item = Item(
                .row(place: place, count: count, selected: selected.contains(place), of: name, in: told.kind),
                name: row.spoken, value: told.value, box: box
            ) { [weak self] in self?.pick(place, []) }
            item.hasFocus = focused && place == lead
            if row.name != nil, names != nil {
                let types: @MainActor () -> Void = { [weak self] in self?.typeName(place) }
                item.actions = [(Words.rename, types)]
            }
            return item
        }
    }
}
