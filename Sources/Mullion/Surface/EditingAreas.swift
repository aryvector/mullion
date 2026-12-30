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
    func areaLines(_ face: Text.Face = .mono) -> (pitch: Double, lift: Double) {
        let theme = look.theme
        let font = self.font(face)
        let layout = NSLayoutManager()
        let tall = theme.lineHeight(face.size)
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
        editor.isContinuousSpellCheckingEnabled = (node as? TextAreaNode)?.spelling == true
        // The text first, which forgets the steps the view held, then the area's own steps.
        editor.string = kept.text
        for word in kept.unknown { editor.setSpellingState(1, range: word) }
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
        if editor.isContinuousSpellCheckingEnabled { editor.checkSpelling() }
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
    /// How the paragraphs of the area it is lent to look: the faces, the ink of each rank, and what the app says of each.
    struct Dress {
        let plain, bold: NSFont
        let ink: @MainActor (Rank) -> NSColor
        let looks: @MainActor (String) -> TextArea.Paragraph
    }

    /// Gives the paragraphs that this range touches their looks.
    func dress(_ range: NSRange) {
        guard let dress, let storage = textStorage else { return }
        let text = storage.mutableString
        let whole = text.paragraphRange(for: range)
        storage.addAttributes([.font: dress.plain, .foregroundColor: dress.ink(.ink)], range: whole)
        var place = whole.location
        while place < NSMaxRange(whole) {
            let paragraph = text.paragraphRange(for: NSRange(location: place, length: 0))
            let look = dress.looks(AreaRows.asked(of: text, paragraph))
            if look != TextArea.Paragraph() {
                storage.addAttributes(
                    [.font: look.bold ? dress.bold : dress.plain, .foregroundColor: dress.ink(look.rank)],
                    range: paragraph)
            }
            place = max(NSMaxRange(paragraph), place + 1)
        }
    }

    // Typed text wears what its paragraph wears. Here, before the lines are laid out, they are laid out once.
    func textStorage(
        _ storage: NSTextStorage, willProcessEditing edited: NSTextStorageEditActions, range: NSRange,
        changeInLength delta: Int
    ) {
        if edited.contains(.editedCharacters) { dress(range) }
    }

    /// Data, not look: a text of no more characters has all its words looked up as its area gets the keyboard, and a longer
    /// one those that show. What is typed the system looks up by itself.
    private static let mostLookedUp = 20_000

    /// Has the words of the text looked up, by the system and off the main thread. They are marked if the text is still the
    /// same then. The text view does this for what is typed, and not for a text it was given.
    func checkSpelling() {
        guard let text = textStorage?.mutableString, text.length > 0 else { return }
        var range = NSRange(location: 0, length: text.length)
        if range.length > Self.mostLookedUp, let layoutManager, let textContainer, let scroll = enclosingScrollView {
            let glyphs = layoutManager.glyphRange(forBoundingRect: scroll.documentVisibleRect, in: textContainer)
            range = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        }
        let (asked, start) = (text.substring(with: range), range.location)
        NSSpellChecker.shared.requestChecking(
            of: asked, range: NSRange(location: 0, length: range.length),
            types: NSTextCheckingResult.CheckingType.spelling.rawValue, options: nil,
            inSpellDocumentWithTag: spellCheckerDocumentTag
        ) { @Sendable [weak self] _, results, _, _ in
            let words = results.map(\.range)
            Task { @MainActor in self?.mark(words, in: asked, at: start) }
        }
    }

    private func mark(_ words: [NSRange], in asked: String, at start: Int) {
        let range = NSRange(location: start, length: (asked as NSString).length)
        guard isContinuousSpellCheckingEnabled, let text = textStorage?.mutableString, NSMaxRange(range) <= text.length,
            text.substring(with: range) == asked
        else { return }
        for word in words {
            setSpellingState(1, range: NSRange(location: word.location + start, length: word.length))
        }
    }

    /// Data, not look: no more words than these stay marked when the keyboard leaves.
    private static let mostMarked = 1_000

    /// The words that are marked as unknown.
    var unknownWords: [NSRange] {
        guard isContinuousSpellCheckingEnabled, let layoutManager, let length = textStorage?.length else { return [] }
        var (found, place): ([NSRange], Int) = ([], 0)
        while place < length, found.count < Self.mostMarked {
            var run = NSRange()
            let state = layoutManager.temporaryAttribute(
                .spellingState, atCharacterIndex: place, longestEffectiveRange: &run,
                in: NSRange(location: place, length: length - place))
            if (state as? Int ?? 0) != 0 { found.append(run) }
            place = max(NSMaxRange(run), place + 1)
        }
        return found
    }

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
