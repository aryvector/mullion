import AppKit
import CoreText

// The text view of a text area (CONTROLS, "Text area"): the system's own, like a field's, lent to the area that
// has the keyboard, and kept in its box while it has it, so that it scrolls and wraps by the system's own rules.
// An area without the keyboard is drawn by the painter (`AreaText.swift`). One view serves every area of a
// surface: a view of its own in each area held 63 KB of the allocator's and took 2.8 ms to make and draw.

extension Surface {
    /// How the system's text view sets lines of the theme's text: how far one line is from the next, and how
    /// far down from the top of such a line the painter's line box starts for its text to stand on the same
    /// baseline. The painter's box is the taller one, so this is less than nothing.
    func areaLines() -> (pitch: Double, lift: Double) {
        let theme = look.theme
        let font = look.fonts.line("", family: theme[.fontMono], size: theme[.textBody], bold: false).font
        let layout = NSLayoutManager()
        let tall = theme.lineHeight()
        let lift =
            layout.defaultBaselineOffset(for: font as NSFont)
            - Painter.baseline(of: font, inLineAt: 0, tall: tall, scale: scale)
        // A theme file may give the text almost no size: a row is a point tall at the least, so that rows can be
        // counted.
        return (max(layout.defaultLineHeight(for: font as NSFont), 1), lift)
    }

    /// Lends the text view of the surface's areas to this one, for the typing that starts now: with its text,
    /// what of it was selected, the row it was scrolled to and the steps of its typing, as the area kept them.
    func lend(
        areaTo node: Node, named label: String, _ kept: AreaText, steps: UndoManager, in box: CGRect,
        typed: @escaping (String) -> Void
    ) {
        endEditing()
        let (host, editor) = lentArea ?? newArea()
        lentArea = (host, editor)
        addSubview(host)
        self.editor = editor
        editing = node
        editor.setAccessibilityLabel(label)
        editor.setAccessibilityHelp(node.hintLine.isEmpty ? nil : look.written(node.hintLine))
        // The text first, which forgets the steps the view held, then the area's own steps.
        editor.string = kept.text
        editor.steps = steps
        editor.breakUndoCoalescing()
        editor.typed = typed
        place(area: editor, in: box, showing: view(of: node), isOff: false)
        let length = editor.textStorage?.length ?? 0
        let start = min(kept.selected.location, length)
        editor.setSelectedRange(NSRange(location: start, length: min(kept.selected.length, length - start)))
        if let scroll = editor.enclosingScrollView {
            // Only the lines that show are laid out, and those before them stand where the system guesses from
            // their length. The system first shows the row with the lines around it, which then stand where
            // they are drawn; then the row is put at the top.
            editor.scrollRangeToVisible(NSRange(location: kept.top, length: 0))
            for _ in 0..<Self.mostScrollTries {
                scroll.contentView.scroll(to: CGPoint(x: 0, y: kept.offset(in: editor)))
                guard let shows = AreaText.topRow(of: editor), shows.character != kept.top else { break }
            }
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        window?.makeFirstResponder(editor)
        itemsChanged()
    }

    /// Data, not look: how often a row is looked for whose place changes while the rows round it are laid out.
    static let mostScrollTries = 3

    /// The text view that every area of the surface is lent in turn. One is kept rather than one made for
    /// each area typed in: the system keeps records of its own for every scroll view laid out.
    private func newArea() -> (host: EditorHost, editor: FieldEditor) {
        let (host, editor) = newEditor()
        host.scroll?.hasVerticalScroller = true
        host.scroll?.autohidesScrollers = true
        editor.isFieldEditor = false
        // Lines as wide as the box, and as many as the text has: the view scrolls up and down.
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.maxSize = CGSize(width: Double.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        // Only the lines that show are laid out, however long the text is.
        editor.layoutManager?.allowsNonContiguousLayout = true
        return (host, editor)
    }

    /// Puts the area's text view into this box of the surface, in the theme worn now.
    func place(area editor: FieldEditor, in box: CGRect, showing view: CGRect, isOff: Bool) {
        guard let host = editor.host, let scroll = host.scroll else { return }
        wear(editor, ink: isOff ? .off : .ink)
        editor.isEditable = !isOff
        editor.isSelectable = !isOff
        editor.setAccessibilityEnabled(!isOff)
        guard host.put(in: box, showing: view) else { return }
        editor.minSize = CGSize(width: 0, height: scroll.contentSize.height)
        editor.setFrameSize(CGSize(width: scroll.contentSize.width, height: max(editor.frame.height, box.height)))
    }
}

extension FieldEditor {
    /// Scrolls by this many points, down for more than nothing. False when the rows did not move.
    ///
    /// Only the rows that showed are laid out, and the system guesses how tall the others are. Left to scroll by
    /// itself it lays them out as they come into view and moves the text by what it guessed wrong, so that a scroll
    /// went another way than it was asked. Here the rows it passes are laid out first, and the row at the top is
    /// found again where they put it.
    func scroll(by distance: Double) -> Bool {
        guard let layoutManager, let textContainer, let scroll = enclosingScrollView,
            let (character, top, y) = AreaText.topRow(of: self)
        else { return false }
        var place = y
        for _ in 0..<Surface.mostScrollTries {
            let shows = scroll.documentVisibleRect.size
            let passed = CGRect(x: 0, y: min(place, place + distance), width: shows.width, height: abs(distance))
            layoutManager.ensureLayout(
                forBoundingRect: passed.insetBy(dx: 0, dy: -shows.height), in: textContainer)
            let row = layoutManager.lineFragmentRect(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: character), effectiveRange: nil)
            guard row.minY + y - top != place else { break }
            place = row.minY + y - top
        }
        // As tall as its text is known to be now: else the scroll ends where the guess did.
        sizeToFit()
        let new = min(max(place + distance, 0), max(frame.height - scroll.documentVisibleRect.height, 0))
        scroll.contentView.scroll(to: CGPoint(x: 0, y: new))
        scroll.reflectScrolledClipView(scroll.contentView)
        return new != place
    }
}
