import CoreGraphics

// The cells of a table's rows that the user edits (CONTROLS, "Table": "return or double-click starts, return
// commits, escape cancels, tab goes to the next cell"). The text is typed in the system's text view, which
// the surface lends as it lends it to a field.
extension RowsNode {
    /// Starts to edit the cell the keyboard is on, in this row. False where that cell cannot be edited.
    @discardableResult func edit(_ place: Int) -> Bool {
        guard let cells = source.cells, let surface, let text = cells.text(place, cell) else { return false }
        if lead != place || !picked.rows.contains(place) { walk(to: place, extend: false) }
        (edited, draft) = ((place, cell), text)
        // A cell that is typed in shows whole.
        cells.reveal(cell)
        // The cell's own content gives way before the row is measured again.
        rows[place]?.spokenBefore = rows[place]?.spoken
        rows[place]?.cells?.blanked = cell
        surface.edit(text, for: self, named: cells.name(cell)) { [weak self] in self?.draft = $0 }
        relay()
        return true
    }

    /// Ends the typing and leaves the cell as it was.
    /// `relays: false` is for a caller that places the rows again itself, after it changed them.
    func stopEditing(relays: Bool = true) {
        guard let now = edited else { return }
        edited = nil
        rows[now.place]?.spokenBefore = nil
        rows[now.place]?.cells?.blanked = nil
        rows[now.place]?.name?.isTyped = false
        surface?.endEditing()
        if relays { relay() }
    }

    /// Ends the typing and hands what was typed to the app. What the app changes then is one step of undo.
    func commitCell() {
        guard let now = edited else { return }
        guard let cells = source.cells else { return commitName(at: now.place) }
        let text = draft
        stopEditing()
        step(Words.editCell) { cells.take(now.place, now.cell, text) }
    }

    /// A key while a cell is typed in. Every key that writes is the text view's.
    func cellKey(_ key: Key) -> Bool {
        switch key {
        case .return, .keypadEnter: commitCell()
        case .escape: stopEditing()
        // From a name tab goes on to the next part.
        case .tab, Key.tab.holding(.shift):
            guard names == nil else {
                commitCell()
                return false
            }
            editNext(back: key != .tab)
        default: return false
        }
        return true
    }

    /// "Tab goes to the next cell": the next one that can be edited, in this row and then in the rows after
    /// it. At the last one the typing ends.
    private func editNext(back: Bool) {
        guard let from = edited, let cells = source.cells else { return }
        commitCell()
        let (wide, count, step) = (cells.count(), source.count(), back ? -1 : 1)
        guard wide > 0 else { return }
        var at = from.place * wide + from.cell + step
        // shortcut: looks through one row's worth of cells past the one that was edited, so a table of which
        // whole rows cannot be edited ends the typing there; and in a sorted table the row that was edited
        // may stand elsewhere now, and tab goes on from where it stood.
        for _ in 0..<wide where (0..<count * wide).contains(at) {
            if cells.text(at / wide, at % wide) != nil {
                cell = at % wide
                edit(at / wide)
                return
            }
            at += step
        }
    }

    /// Marks the cell the keyboard is on, and gives the text view the box of the one that is typed in.
    func showCell(_ theme: Theme) {
        defer { takeOfALostRow() }
        if names != nil { return showName(theme) }
        guard let cells = source.cells, cells.isEdited() else { return }
        let at = edited?.place ?? lead ?? picked.rows.first
        let focused = surface?.focused === self
        for (place, row) in rows {
            let now = edited?.place == place ? edited?.cell : nil
            row.cells?.blanked = now
            guard focused, place == at, let span = cells.span(now ?? cell) else {
                row.mark = nil
                continue
            }
            let box = CGRect(x: span.start - row.frame.minX, y: 0, width: span.width, height: row.frame.height)
            row.mark = (box, now != nil)
            guard now != nil else { continue }
            let (line, pad) = (theme.lineHeight(.textBody), theme[RowNode.inset])
            surface?.placeEditor(
                in: CGRect(
                    x: span.start + pad, y: row.frame.midY - line / 2, width: max(span.width - pad - pad, 0),
                    height: line))
        }
    }

    private func takeOfALostRow() {
        // A cell whose row left the view, as when the window is made small, has no box to be typed in: what was
        // typed is taken, as at a scroll. Not here: a layout or a change of the list is under way, and what the app
        // does with it is a step of undo of its own, after that change.
        if let edited, rows[edited.place] == nil { Task { [weak self] in self?.commitCell() } }
    }
}
