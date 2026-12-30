import AppKit

/// The name of a thing in its row of a list or a tree, where it is typed too (CONTROLS, "List", "Names").
///
/// ```swift
/// List(folders, selected: selected, named: "Folders") { folder in
///     RowName(folder.name)
///     Text(folder.files.formatted(), rank: .muted)
/// }
/// .takesNames(asks: asksForName) { row, name in folders.rename(row, name) }
/// ```
///
/// It is a text of one line, shown as written, and takes the room the other parts of its row leave. In a list without
/// `takesNames`, and anywhere else, it is that text and nothing more.
///
/// Cost: one text.
public struct RowName: BuiltIn {
    let make: @MainActor () -> RowNameNode

    /// A name in a row, drawn as a `Text` of this rank, weight and cut is.
    public init(_ name: String, rank: Rank = .ink, bold: Bool = false, cut: Text.Cut = .end) {
        make = { RowNameNode(.fixed(name), rank: rank, cut: cut, verbatim: true, bold: bold) }
    }

    func node() -> Node { make() }
}

/// That text, which gives way to the text view while the name is typed.
@MainActor final class RowNameNode: TextNode {
    var isTyped = false {
        didSet { if isTyped != oldValue { changed() } }
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func draw(_ painter: Painter) { if !isTyped { super.draw(painter) } }
}

extension List {
    /// The same list, in whose rows the names are typed: each row has a `RowName` where its name stands.
    ///
    /// ```swift
    /// let asksForName = Value<Int?>(nil, undo: false)
    ///
    /// List(folders, selected: selected, named: "Folders") { RowName($0.name) }
    ///     .takesNames(asks: asksForName) { row, name in folders.replace(at: row, with: Folder(name)) }
    /// // in the command "new folder":
    /// folders.append(Folder("New folder"))
    /// asksForName.value = folders.rows.count - 1
    /// ```
    ///
    /// Return begins it in the row the keyboard is on, and so does a click on the name of the one row that is selected. In a
    /// list with `onOpen` that click waits until it cannot become a double click, which opens, and ⌘↓ opens from the
    /// keyboard. A row without a `RowName` is opened by return, as before.
    ///
    /// While it is typed, return takes the name, as leaving the row does; escape keeps the old one; tab takes it and leaves
    /// the list. An empty name and the name it had are not handed over. What `take` changes is one step of undo.
    ///
    /// Cost: nothing between names.
    /// - Parameters:
    ///   - asks: the place of a row whose name is to be typed now, such as that of a new folder. The row is selected and
    ///     brought into view. The value goes back to nil by itself, so that it can ask again.
    ///   - take: gets the row's place and its new name.
    public func takesNames(asks: Value<Int?>? = nil, _ take: @escaping @MainActor (Int, String) -> Void) -> List<T> {
        List(from: self) { rows in
            rows.takeNames(
                RowsNode.Names(take: take, asked: { asks?.value }, answered: { asks?.value = nil }),
                asks?.watch { [weak rows] in rows?.askForName() })
        }
    }
}

extension Tree {
    /// The same tree, in whose rows the names are typed: each row has a `RowName` where its name stands. It is as in a list,
    /// see `List.takesNames(asks:_:)`, with the things in place of their places: `asks` is a thing whose row shows.
    ///
    /// ```swift
    /// Tree(folders, holds: { _ in true }, children: { $0.inside }, open: open, selected: selected, named: "Folders") {
    ///     RowName($0.name)
    /// }
    /// .takesNames { folder, name in rename(folder, name) }
    /// ```
    ///
    /// Cost: nothing between names; a look through the rows for a thing that is asked for.
    public func takesNames(asks: Value<T?>? = nil, _ take: @escaping @MainActor (T, String) -> Void) -> Tree<T> {
        Tree(from: self) { rows in
            guard let branches = rows.keeps as? Branches<T> else { return }
            rows.takeNames(
                RowsNode.Names(
                    take: { [weak branches] place, name in
                        if let thing = branches?.entry(place)?.thing { take(thing, name) }
                    },
                    asked: { [weak branches] in
                        asks?.value.flatMap { asked in branches?.flat.things.firstIndex(of: asked) }
                    }, answered: { asks?.value = nil }),
                asks?.watch { [weak rows] in rows?.askForName() })
        }
    }
}

// The typing itself. The text is typed in the system's text view, which the surface lends as it lends it to a cell of a table
// (`RowsCells.swift`): `edited` and `draft` are the same.
extension RowsNode {
    /// The names of a list's rows, where the user types them.
    struct Names {
        var take: @MainActor (Int, String) -> Void
        /// The row the app asks a name for.
        var asked: @MainActor () -> Int?
        var answered: @MainActor () -> Void
        /// The name that is typed now, as it was.
        var old = ""
        /// A click on the name of the selected row that may become a double click still.
        var waits: Beat?
        /// The row under a press that begins the typing when it ends as a click.
        var pressed: Int?
    }

    func takeNames(_ names: Names, _ watch: Watch?) {
        self.names = names
        if let watch { watching.append(watch) }
    }

    /// The app asks for the name of a row: it is typed once the row has its place.
    func askForName() {
        guard let surface, names?.asked() != nil else { return }
        if let other = surface.asksForName, other !== self { other.names?.answered() }
        surface.askedByUser = Surface.answeringAnywhere > 0
        surface.asksForName = self
        surface.needsLayout = true
    }

    /// Now it has. False where the row has no name to type, and where a dialog that is open keeps the keyboard.
    func typeAskedName() -> Bool {
        let place = names?.asked()
        names?.answered()
        return surface?.overlay?.isModal != true && place.map(typeName) == true
    }

    /// Starts to type the name of this row. False where the row shows none, or is gone.
    @discardableResult func typeName(_ place: Int) -> Bool {
        guard names != nil, let surface, pitch > 0, (0..<count).contains(place) else { return false }
        if let row = rows[place], row.name == nil { return false }
        names?.waits = nil
        commitCell()
        // What was typed before may have changed the rows.
        guard place < count else { return false }
        surface.focus(self)
        if lead != place || picked.rows != [place] { walk(to: place, extend: false) } else { reveal(place) }
        guard surface.focused === self, let row = rows[place], let name = row.name else { return false }
        (edited, draft) = ((place, 0), name.words)
        names?.old = draft
        row.spokenBefore = row.spoken
        surface.edit(draft, for: self, named: Words.rowName) { [weak self] in self?.draft = $0 }
        relay()
        return true
    }

    /// Ends the typing and hands the name to the app, unless there is none or it is the one the row had.
    func commitName(at place: Int) {
        let new = draft
        stopEditing()
        guard let names, new != names.old, !new.allSatisfy(\.isWhitespace) else { return }
        step(Words.rename) { names.take(place, new) }
    }

    /// Gives the text view the box of the name that is typed. The row of a name that is typed no more shows it again.
    func showName(_ theme: Theme) {
        for (place, row) in rows where place != edited?.place && row.mark != nil {
            row.mark = nil
            row.name?.isTyped = false
        }
        guard let edited, let row = rows[edited.place], let name = row.name else { return }
        name.isTyped = true
        let pad = theme[.space2]
        let box = CGRect(x: name.frame.minX - row.frame.minX, y: 0, width: name.frame.width, height: row.frame.height)
        row.mark = (box.insetBy(dx: -pad, dy: 0).intersection(CGRect(origin: .zero, size: row.frame.size)), true)
        let line = theme.lineHeight(.textBody)
        surface?.placeEditor(
            in: CGRect(x: name.frame.minX, y: row.frame.midY - line / 2, width: name.frame.width, height: line))
    }

    /// A press on the name of the one row that is selected types it, once it ended as a click. Not the press that brought the
    /// keyboard here, or the window to the front: that one says which list is meant.
    func pressOnName(at point: CGPoint, of place: Int, clicks: Int) {
        names?.waits = nil
        names?.pressed = nil
        guard names != nil, let surface, clicks == 1, !cameByPress, !surface.pressBroughtWindow, surface.held.isEmpty,
            picked.rows == [place], let name = rows[place]?.name
        else { return }
        let spot = onSurface(point)
        let words = CGRect(x: 0, y: 0, width: min(name.wide ?? 0, name.frame.width), height: name.frame.height)
        if words.laid(in: name.frame, mirrored: surface.mirrored).contains(spot) { names?.pressed = place }
    }

    func clickedOnName(inside: Bool) {
        guard let place = names?.pressed, let surface else { return }
        names?.pressed = nil
        guard inside else { return }
        guard onOpen != nil else {
            typeName(place)
            return
        }
        names?.waits = surface.beats.after(NSEvent.doubleClickInterval * Beats.millisecondsInASecond) { [weak self] in
            guard let self else { return }
            names?.waits = nil
            if surface.focused === self, edited == nil, picked.rows == [place] { typeName(place) }
        }
    }
}
