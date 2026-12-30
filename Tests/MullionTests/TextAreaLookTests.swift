import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Text area": the face a paragraph is read in, paragraphs with looks of their own, and the marks of the
// system's spelling checker.

@MainActor @Suite struct AreaLooks {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    static func heading(_ paragraph: String) -> TextArea.Paragraph {
        if paragraph.hasPrefix("#") { return TextArea.Paragraph(bold: true) }
        return paragraph.hasPrefix(">") ? TextArea.Paragraph(rank: .muted) : TextArea.Paragraph()
    }

    private func show(@Parts _ parts: () -> [any Part]) throws -> (surface: Surface, area: TextAreaNode) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 400))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func find(_ node: Node) -> TextAreaNode? { node as? TextAreaNode ?? node.children.lazy.compactMap(find).first }
        return (surface, try #require(find(root)))
    }

    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func font(_ view: FieldEditor, _ place: Int) -> NSFont? {
        view.textStorage?.attribute(.font, at: place, effectiveRange: nil) as? NSFont
    }

    private func ink(_ view: FieldEditor, _ place: Int) -> NSColor? {
        view.textStorage?.attribute(.foregroundColor, at: place, effectiveRange: nil) as? NSColor
    }

    private func color(_ token: Token<Color>) -> NSColor? { NSColor(cgColor: look.theme[token].cgColor) }

    // The text is typed in the face it is drawn in, and its box is as tall in the one as in the other.
    @Test(arguments: [Text.Face.mono, .prose]) func theFaceIsThatOfTheTextAtRestAndWhileItIsTyped(face: Text.Face)
        throws
    {
        let text = Value("one\ntwo\nthree\nfour")
        let (surface, area) = try show {
            TextArea("Notes", text: text, lines: 1...8, face: face)
            Button("Other") {}
        }
        let tall = area.box.height
        #expect(abs(tall - 4 * surface.areaLines(face).pitch - 2 * look.theme[.space2]) < 1.5)
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        #expect(font(view, 0) == surface.font(face) as NSFont && font(view, 14) == surface.font(face) as NSFont)
        #expect(font(view, 0).map { Double($0.pointSize) } == look.theme[face == .prose ? .textProse : .textBody])
        surface.layoutSubtreeIfNeeded()
        #expect(area.box.height == tall)
        // The next area that is lent the view has its own face again.
        surface.keyPressed(.tab)
        #expect(surface.editor == nil)
    }

    @Test func eachAreaWearsItsOwnFaceInTheOneTextView() throws {
        let (surface, _) = try show {
            TextArea("Script", text: Value("# one\ntwo"), face: .prose, paragraphs: Self.heading)
            TextArea("Notes", text: Value("three"))
        }
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        #expect(font(view, 0) == surface.font(.prose, bold: true) as NSFont)
        surface.keyPressed(.tab)
        #expect(surface.editor === view && view.string == "three" && view.dress == nil)
        #expect(font(view, 0) == surface.font(.mono) as NSFont && ink(view, 0) == color(.ink))
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(font(view, 0) == surface.font(.prose, bold: true) as NSFont)
        #expect(font(view, 7) == surface.font(.prose) as NSFont)
    }

    // A paragraph gets its look as it is typed, and loses it so; the others are not asked again.
    @Test func aParagraphLooksAsTheAppSaysWhileItIsTyped() throws {
        var asked = [String]()
        let text = Value("# title\nbody\n> aside")
        let (surface, _) = try show {
            TextArea("Script", text: text, face: .prose) { paragraph in
                asked.append(paragraph)
                return Self.heading(paragraph)
            }
        }
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        let (plain, bold) = (surface.font(.prose) as NSFont, surface.font(.prose, bold: true) as NSFont)
        #expect(font(view, 0) == bold && font(view, 6) == bold && font(view, 8) == plain)
        #expect(ink(view, 8) == color(.ink) && ink(view, 14) == color(.muted))
        asked = []
        view.setSelectedRange(NSRange(location: 8, length: 0))
        try type("# ", into: surface)
        #expect(text.value == "# title\n# body\n> aside" && font(view, 12) == bold && ink(view, 17) == color(.muted))
        view.setSelectedRange(NSRange(location: 8, length: 2))
        try type("", into: surface)
        #expect(text.value == "# title\nbody\n> aside" && font(view, 8) == plain)
        // A new line after a title is no title.
        view.setSelectedRange(NSRange(location: 7, length: 0))
        #expect(surface.keyPressed(.return))
        try type("more", into: surface)
        #expect(text.value == "# title\nmore\nbody\n> aside" && font(view, 9) == plain && font(view, 3) == bold)
        view.undoManager?.undo()
        #expect(font(view, 3) == bold)
        // Placed again, as at every layout, nothing is dressed anew.
        surface.layoutSubtreeIfNeeded()
        asked = []
        surface.needsLayout = true
        surface.layoutSubtreeIfNeeded()
        #expect(!asked.contains("> aside"))
        // Another theme has other inks.
        look.choose(.pinned("light"))
        surface.themeChanged(to: look.theme)
        surface.layoutSubtreeIfNeeded()
        #expect(ink(view, view.string.utf16.count - 1) == color(.muted))
        #expect(font(view, 0) == surface.font(.prose, bold: true) as NSFont)
    }

    // A paragraph without an end is not handed over whole.
    @Test func theAppIsAskedWithTheStartOfALongParagraph() throws {
        var longest = 0
        let (surface, _) = try show {
            TextArea("Script", text: Value(String(repeating: "word ", count: 2_000)), face: .mono) { paragraph in
                longest = max(longest, paragraph.count)
                return TextArea.Paragraph(bold: true)
            }
        }
        _ = surface.picture()
        surface.keyPressed(.tab)
        #expect(longest == 1_000)
    }

    // At rest the painter breaks a bold paragraph where the text view does, and draws each in its look.
    @Test func aPictureShowsEachParagraphInItsLook() throws {
        let words = "a title that is long enough to go on in another row of the area it is in"
        func rows(_ text: String) throws -> [Int] {
            let (surface, area) = try show {
                TextArea("Script", text: Value(text), lines: 1...9, face: .prose, paragraphs: Self.heading)
            }
            let theme = look.theme
            let rows = AreaRows(
                fonts: look.fonts, family: theme[.fontProse], size: theme[.textProse],
                width: area.box.width - 2 * theme[.space3], pitch: surface.areaLines(.prose).pitch,
                lift: surface.areaLines(.prose).lift, face: .prose, looks: Self.heading)
            let atRest = rows.rows(of: text as NSString, from: 0).rows.map(\.length)
            surface.keyPressed(.tab)
            surface.layoutSubtreeIfNeeded()
            let view = try #require(surface.editor)
            let layout = try #require(view.layoutManager)
            var (typed, glyph) = ([Int](), 0)
            layout.ensureLayout(for: try #require(view.textContainer))
            while glyph < layout.numberOfGlyphs {
                var run = NSRange()
                layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &run)
                typed.append(run.length)
                glyph = NSMaxRange(run)
            }
            #expect(atRest == typed)
            return atRest
        }
        #expect(try rows("# " + words).count >= 2)
        #expect(try rows("  " + words).count >= 2)
        // Muted ink where the app says so, and nothing but ink elsewhere.
        func inks(_ text: String) throws -> Set<[UInt8]> {
            let (surface, area) = try show {
                TextArea("Script", text: Value(text), lines: 1...3, paragraphs: Self.heading)
            }
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            var found = Set<[UInt8]>()
            let box = area.box.offsetBy(dx: area.frame.minX, dy: area.frame.minY).insetBy(dx: 4, dy: 4)
            for y in Int(box.minY * 2)..<Int(box.maxY * 2) {
                for x in Int(box.minX * 2)..<Int(box.maxX * 2) { found.insert(picture.pixel(x, y)) }
            }
            return found
        }
        func bytes(_ token: Token<Color>) -> [UInt8] {
            let color = look.theme[token]
            return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
        }
        let (muted, plain) = (try inks("> ▇▇▇▇"), try inks("▇▇▇▇"))
        #expect(muted.contains(bytes(.muted)) && !muted.contains(bytes(.ink)))
        #expect(plain.contains(bytes(.ink)) && !plain.contains(bytes(.muted)))
    }

    // The system's own checker marks a word that is none, in any language it is set to; the marks stay at rest, come back
    // with the text view, and go with the text.
    @Test func unknownWordsAreMarkedAndStayMarked() async throws {
        let text = Value("qzxvkw stands here")
        let (surface, area) = try show {
            TextArea("Script", text: text, spelling: true)
            TextArea("Notes", text: Value("qzxvkw"))
        }
        surface.keyPressed(.tab)
        let view = try #require(surface.editor)
        #expect(view.isContinuousSpellCheckingEnabled && !view.isAutomaticSpellingCorrectionEnabled)
        for _ in 0..<250 where view.unknownWords.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(view.unknownWords.first == NSRange(location: 0, length: 6))
        surface.keyPressed(.tab)
        #expect(!view.isContinuousSpellCheckingEnabled && view.unknownWords.isEmpty)
        #expect(area.shown.unknown.first == NSRange(location: 0, length: 6))
        // Dots under the word, and none under the next one.
        surface.layoutSubtreeIfNeeded()
        let bad = look.theme[.bad]
        let ink = [bad.red, bad.green, bad.blue, bad.alpha].map { UInt8(($0 * 255).rounded()) }
        func dotted() throws -> [Int] {
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            let box = area.box.offsetBy(dx: area.frame.minX, dy: area.frame.minY)
            return (Int(box.minX * 2)..<Int(box.maxX * 2)).filter { x in
                (Int(box.minY * 2)..<Int(box.maxY * 2)).contains { picture.pixel(x, $0) == ink }
            }
        }
        let dots = try dotted()
        let word = look.fonts.width(
            of: "qzxvkw", family: look.theme[.fontMono], size: look.theme[.textBody], bold: false, kept: false)
        #expect(!dots.isEmpty && dots.count < Int(word * 2))
        #expect(Double((dots.last ?? 0) - (dots.first ?? 0)) <= word * 2)
        surface.keyPressed(Key.tab.holding(.shift))
        #expect(
            view.unknownWords.first == NSRange(location: 0, length: 6), "marked at once, before the checker answers")
        surface.keyPressed(.tab)
        text.value = "all is well"
        #expect(area.shown.unknown.isEmpty)
        #expect(try dotted().isEmpty)
    }
}
