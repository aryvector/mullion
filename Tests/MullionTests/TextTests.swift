import AppKit
import Testing

@testable import Mullion

// SPEC section 10, "Text and words", and CONTROLS, "Text" and "Heading". The numbers come from the bundled
// tokens: `text.body` is 11, `text.title` 12 and `text.prose` 14 points, `text.lineheight` 1.4, `space.4` 8.

@MainActor @Suite struct TextAndHeading {
    let look: Look
    private static let long = "the quick brown fox jumps over the lazy dog and runs on over the hill"

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    /// Shows the part on a surface of that size and lays it out.
    private func show(_ part: any Part, _ width: Double, _ height: Double = 200) -> (surface: Surface, root: Node) {
        let surface = Surface(look: look, size: CGSize(width: width, height: height))
        let root = part.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        return (surface, root)
    }

    private func texts(_ node: Node) -> [TextNode] {
        ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(texts)
    }

    private func width(_ text: String, _ size: Token<Double> = .textBody, bold: Bool = false) -> Double {
        look.fonts.width(of: text, family: look.theme[.fontMono], size: look.theme[size], bold: bold)
    }

    private func bytes(_ color: Color) -> [UInt8] {
        [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func colours(_ surface: Surface) throws -> Set<[UInt8]> {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return Set((0..<picture.height).flatMap { y in (0..<picture.width).map { picture.pixel($0, y) } })
    }

    /// A folder that is a bundle with one translation in it, made for this test.
    private func bundle(saying pairs: [String: String]) throws -> Bundle {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("mullion-test-" + UUID().uuidString + ".bundle")
        let table = folder.appendingPathComponent("en.lproj")
        try FileManager.default.createDirectory(at: table, withIntermediateDirectories: true)
        let lines = pairs.map { "\"\($0.key)\" = \"\($0.value)\";" }.joined(separator: "\n")
        try Data(lines.utf8).write(to: table.appendingPathComponent("Localizable.strings"))
        return try #require(Bundle(url: folder))
    }

    // CONTROLS, Text: one line, as wide as its words, one line of the theme tall.
    @Test func aTextIsAsWideAsItsWordsAndOneLineTall() {
        let (_, root) = show(Column { Text("hello") }, 300)
        let text = texts(root)[0]
        #expect(text.frame.size == CGSize(width: width("hello"), height: 16))
        #expect(text.rows == ["hello"])
    }

    // SPEC 10: "Case is a token. With `text.case` set to `lower`, labels are shown in lowercase. … The screen
    // reader, the menu bar and copied text always get the text as written." "A `Text` given `verbatim: true` is
    // never looked up in the table and never re-cased."
    @Test func caseIsATokenAndTheScreenReaderGetsTheTextAsWritten() throws {
        let (_, root) = show(
            Column {
                Text("Say Hello")
                Text("Read Me.TXT", verbatim: true)
            }, 300)
        let (plain, verbatim) = (texts(root)[0], texts(root)[1])
        #expect(look.theme.textCase == .lower)
        #expect(plain.rows == ["say hello"])
        #expect(plain.items.map(\.name) == ["Say Hello"])
        #expect(verbatim.rows == ["Read Me.TXT"])

        let file = #"{ "format": 1, "name": "as written", "parent": "dark", "base": { "text.case": "as-written" } }"#
        let tokens = try TokenSet.bundled().adding(theme: Data(file.utf8))
        let other = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
        other.choose(.pinned("as written"))
        let surface = Surface(look: other, size: CGSize(width: 300, height: 100))
        let node = Text("Say Hello").build()
        surface.adopt(node)
        surface.layoutSubtreeIfNeeded()
        #expect(texts(node)[0].rows == ["Say Hello"])
    }

    // SPEC 10: "A text written in code is its own key" in the app's table, "so the app can be translated
    // without code changes"; a verbatim text "is never looked up in the table".
    @Test func aTextIsLookedUpInTheAppsTableAndAVerbatimOneIsNot() throws {
        look.words = try bundle(saying: ["say hello": "sag hallo"])
        let (_, root) = show(
            Column {
                Text("say hello")
                Text("say hello", verbatim: true)
                Text("not in the table")
            }, 300)
        #expect(texts(root).map(\.rows) == [["sag hallo"], ["say hello"], ["not in the table"]])
        // What is spoken is the translated text, as the table writes it.
        #expect(texts(root)[0].items.map(\.name) == ["sag hallo"])
    }

    // SPEC 10, the same: a word that was looked up is kept, for as long as the table is the same one, and what is kept has
    // an end: a clock writes a new text with every frame.
    @Test func aWordIsLookedUpOnceInEachTable() throws {
        look.words = try bundle(saying: ["say hello": "sag hallo"])
        #expect(look.written("say hello") == "sag hallo" && look.known == ["say hello": "sag hallo"])
        look.words = try bundle(saying: ["say hello": "dis bonjour"])
        #expect(look.written("say hello") == "dis bonjour" && look.written("say hello") == "dis bonjour")
        look.giveBack()
        #expect(look.known.isEmpty && look.written("say hello") == "dis bonjour")
        for frame in 0..<3 * Look.mostKnown { #expect(look.written("\(frame)") == "\(frame)") }
        #expect(look.known.count <= Look.mostKnown && look.written("say hello") == "dis bonjour")
        let long = String(repeating: "a word ", count: Look.longestKnown)
        #expect(look.written(long) == long && look.known[long] == nil)
    }

    // SPEC 10: "Text the user typed or opened is never changed: field contents, file names, list rows from user
    // data." "A row of a list, tree or table that shows a value is verbatim by default." A text the row is
    // told is not verbatim is looked up and re-cased as anywhere else.
    @Test func aRowOfAListATreeOrATableShowsItsValueAsGivenUnlessToldOtherwise() throws {
        look.words = try bundle(saying: ["say hello": "sag hallo"])
        let names = ListValue(["Say Hello", "Clip.MOV"])
        let (_, root) = show(
            Column {
                Text("Say Hello")
                List(names, selected: Value<Int?>(nil), named: "Names") { Text($0) }
                Tree(
                    ListValue(["Say Hello"]), holds: { _ in false }, children: { _ in ListValue([]) },
                    open: Value(Set<String>()), selected: Value<String?>(nil), named: "Greetings", row: { Text($0) })
                Table(
                    ListValue(["say hello"]),
                    columns: [
                        TableColumn("Name", cell: { Text($0) }),
                        TableColumn("Kind", cell: { Text($0, verbatim: false) }),
                    ],
                    selected: Value<Int?>(nil), sortedBy: Value<TableSort?>(nil), named: "names")
            }, 400, 600)
        #expect(
            texts(root).map(\.rows) == [
                ["say hello"], ["Say Hello"], ["Clip.MOV"], ["Say Hello"], ["say hello"], ["sag hallo"],
            ])
    }

    // SPEC 6: "Only watchers redraw", and CONTROLS, Text: "the text (fixed or a value)".
    @Test func aTextFollowsItsValueAndTakesItsNewWidth() {
        let value = Value("one")
        let (surface, root) = show(Column { Text(value) }, 300)
        let text = texts(root)[0]
        #expect(text.rows == ["one"])
        value.value = "three and more"
        surface.layoutSubtreeIfNeeded()
        #expect(text.rows == ["three and more"])
        #expect(Double(text.frame.width) == width("three and more"))
        #expect(text.items.map(\.name) == ["three and more"])
    }

    // SPEC 10: "Text that does not fit is cut with "…" at the end, or in the middle for a file path. The full
    // text is in the tooltip and is what the screen reader speaks."
    @Test func aTextThatDoesNotFitIsCutAtTheEndOrInTheMiddle() {
        let room = width("0123456789")
        let (_, root) = show(
            Column {
                Text("the quick brown fox").width(.fixed(room))
                Text("/users/you/movies/clip.mov", cut: .middle).width(.fixed(room))
                Text("short").width(.fixed(room))
            }, 300)
        let all = texts(root)
        #expect(all[0].rows == ["the quick…"])
        #expect(all[1].rows == ["/user….mov"])
        #expect(all[2].rows == ["short"])
        #expect(all[0].items.map(\.name) == ["the quick brown fox"])
        #expect(all[1].items.map(\.name) == ["/users/you/movies/clip.mov"])
        for text in all { #expect(width(text.rows[0]) <= room) }
    }

    // CONTROLS, Text: "`lines`: one line cut with "…", or wrap". A wrapped text takes the width on offer and
    // grows downward; every word is still there.
    @Test func aWrappedTextTakesTheRoomOnOfferAndGrowsDownward() {
        let (_, narrow) = show(Column { Text(Self.long, lines: .wrap) }, 200, 400)
        let text = texts(narrow)[0]
        #expect(text.rows.count > 1)
        #expect(text.rows.joined(separator: " ") == Self.long)
        #expect(text.rows.allSatisfy { width($0) <= 200 })
        #expect(Double(text.frame.height) == Double(text.rows.count * 16))
        #expect(text.frame.width <= 200)

        let (_, wide) = show(Column { Text(Self.long, lines: .wrap) }, 2000, 400)
        #expect(texts(wide)[0].rows == [Self.long])
    }

    // In a row the parts that do not wrap take what they ask for, and the wrapped text gets the rest.
    @Test func inARowAWrappedTextGetsWhatTheOthersLeave() {
        let (_, root) = show(
            Row(align: .start) {
                box(60, 10)
                Text(Self.long, lines: .wrap)
                box(40, 10)
            }, 300, 400)
        let text = texts(root)[0]
        // 300 less the two boxes and the two gaps of `space.4`.
        #expect(text.rows.count > 1)
        #expect(text.rows.allSatisfy { width($0) <= 184 })
        #expect(text.frame.maxX <= 300 - 40 - 8)
    }

    // Beside a part that fills, the row shares what is left: the wrapped text is measured at the width it is
    // then given, so its box holds every line and no more.
    @Test func inARowBesideAPartThatFillsAWrappedTextIsMeasuredAtTheWidthItGets() {
        let (_, root) = show(
            Row(align: .start) {
                box(60, 10).width(.fill)
                Text(Self.long, lines: .wrap).width(.fill)
            }, 300, 400)
        let text = texts(root)[0]
        #expect(text.rows.count > 1 && text.frame.width < 160)
        #expect(text.rows.allSatisfy { width($0) <= Double(text.frame.width) })
        #expect(Double(text.frame.height) == Double(text.rows.count * 16))
    }

    /// The wrapped texts whose lines are wider than the text itself, or taller together, at that width.
    private func runOut(_ part: any Part, _ room: Double) -> [String] {
        let (_, root) = show(Scroll { part }, room, 600)
        return texts(root).filter { $0.wrapsItself }.compactMap { text in
            let widest = text.rows.map { width($0) }.max() ?? 0
            // A word alone can be wider than its place: no line is broken inside a word.
            let word = text.written.split(separator: " ").map { width(String($0)) }.max() ?? 0
            let isWide = widest > max(Double(text.frame.width), word) + 0.5
            let isTall = Double(text.rows.count * 16) > Double(text.frame.height) + 0.5
            return isWide || isTall ? "\(room): \(widest) x \(text.rows.count * 16) in \(text.frame.size)" : nil
        }
    }

    // SPEC 5: "In a row a part that wraps is measured at the width the row then gives it", also beside a part that wraps
    // too and has a smallest width, a largest one or a long word: a form with fields beside a picture and its words.
    @Test(arguments: ["smallest", "largest", "word", "nested", "form"])
    func aWrappedTextKeepsNoLinesOfAWiderPlace(_ beside: String) {
        let words = "built in. new theme makes a copy of it that you can change."
        func part() -> any Part {
            Row(align: .start) {
                switch beside {
                case "smallest": Text(Self.long, lines: .wrap).width(.fill).smallest(width: 200)
                case "largest": Text(Self.long, lines: .wrap).largest(width: 120)
                case "word": Text("a " + String(repeating: "m", count: 28), lines: .wrap).width(.fill)
                case "nested":
                    Row(align: .start) {
                        Text(words, lines: .wrap).width(.fill).smallest(width: 120)
                        Text(words, lines: .wrap).width(.fill)
                    }.width(.fill)
                default:
                    Column { TextField("name", text: Value("a")).width(.fill) }.width(.fill).smallest(width: 200)
                }
                Column {
                    Text("drawn again.", lines: .wrap).width(.fill)
                    Switcher(Value(true)) { if $0 { Text(words, lines: .wrap).width(.fill) } }.width(.fill)
                }.width(.fill)
            }.width(.fill)
        }
        let found = stride(from: 280.0, through: 700, by: 7).flatMap { runOut(part(), $0) }
        #expect(found.isEmpty, "\(found.count) of 61 widths, the first \(found.first ?? "")")
    }

    // SPEC 5, "One pass": a wrapped text does not cost a second pass.
    @Test func aLayoutWithWrappedTextsStillMeasuresEachPartOnce() {
        let root = Column {
            for _ in 0..<50 {
                Row {
                    box(20, 10)
                    Text(Self.long, lines: .wrap)
                }
            }
        }.build()
        let surface = Surface(look: look, size: CGSize(width: 240, height: 4000))
        surface.adopt(root)
        let pass = LayoutPass(theme: look.theme, scale: 2, mirrored: false, view: surface.bounds)
        pass.room = 240
        _ = root.measure(pass)
        root.place(in: surface.bounds, pass)
        #expect(pass.measured == 151 && pass.placed == 151)
    }

    // CONTROLS, Text: "`rank`: `.ink`, `.muted`, `.accent`".
    @Test func aRankIsAColourOfTheTheme() throws {
        for (rank, token) in [(Rank.ink, Token<Color>.ink), (.muted, .muted), (.accent, .accent)] {
            let (surface, _) = show(Text("mmmm", rank: rank), 100, 30)
            let seen = try colours(surface)
            #expect(seen.contains(bytes(look.theme[token])), "\(rank)")
            let others = [Token<Color>.ink, .muted, .accent].filter { $0.name != token.name }
            for other in others { #expect(!seen.contains(bytes(look.theme[other])), "\(rank)") }
        }
    }

    // SPEC 10: "Two faces. … A paragraph meant to be read (a dialog's body, help) uses `font.prose` at `text.prose`,
    // as written."
    @Test func theProseFaceIsLargerAndIsShownAsWritten() {
        let (_, root) = show(Column { Text("Read This.", face: .prose) }, 300)
        let text = texts(root)[0]
        #expect(text.rows == ["Read This."])
        #expect(text.frame.height == 20)
        let font = look.fonts.line("x", family: look.theme[.fontProse], size: look.theme[.textProse], bold: false).font
        #expect(CTFontCopyFamilyName(font) as String == look.theme[.fontProse])
    }

    // SPEC 10: "Numbers line up. Digits have one width in `font.mono`, the face of data, so a counter or a time does
    // not jitter as it changes".
    // Data is set in `font.mono`; a theme may name a face there whose digits differ in width, and is then given
    // that face's digits of one width. Measured: the system's Georgia has none, and a paragraph keeps its own.
    // Seravek is a face of the system whose digits differ in width until it is asked.
    @Test(arguments: ["JetBrains Mono", "Seravek"]) func digitsOfDataHaveOneWidth(family: String) {
        func widths(even: Bool) -> Set<Double> {
            Set(
                "0123456789".map {
                    look.fonts.width(
                        of: String(repeating: $0, count: 8), family: family, size: 14, bold: false, evenDigits: even)
                })
        }
        #expect(widths(even: true).count == 1)
        if family != look.theme[.fontMono] { #expect(widths(even: false).count > 1, "the test's face proves nothing") }
    }

    // CONTROLS, Heading: "bold, `text.title`, with `text.heading.prefix` in `color.accent` in front. The prefix
    // is decoration: it is not spoken." "Spoken: heading, level 1, say hello."
    @Test func aHeadingHasItsPrefixInTheAccentColourAndIsSpokenWithoutIt() throws {
        let (surface, root) = show(
            Column {
                Heading("Say Hello")
                Heading("More", level: 2)
            }, 300, 60)
        let heading = texts(root)[0]
        let prefix = width(look.theme[.headingPrefix] + " ", .textTitle, bold: true)
        #expect(heading.rows == ["say hello"])
        #expect(heading.frame.size == CGSize(width: prefix + width("say hello", .textTitle, bold: true), height: 17))
        let items = texts(root).flatMap(\.items)
        #expect(items.map(\.name) == ["Say Hello", "More"])
        guard case .heading(let first) = items[0].role, case .heading(let second) = items[1].role else {
            Issue.record("a heading is not told as one")
            return
        }
        #expect(first == 1 && second == 2)

        // The prefix is drawn in the accent colour, the words in ink, and the accent stays inside the prefix.
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let accent = bytes(look.theme[.accent])
        let columns = (0..<picture.width).filter { x in (0..<34).contains { picture.pixel(x, $0) == accent } }
        #expect(!columns.isEmpty)
        #expect(Double(columns.max() ?? 0) < prefix * 2)
    }

    // docs/tokens-and-themes.md: with an empty mark "the heading starts where everything else does".
    @Test func aThemeWithoutAHeadingMarkLeavesNoGap() throws {
        let file = #"{ "format": 1, "name": "plain", "parent": "dark", "base": { "text.heading.prefix": "" } }"#
        let look = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        look.choose(.pinned("plain"))
        let surface = Surface(look: look, size: CGSize(width: 300, height: 60))
        let root = Column { Heading("Say Hello") }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        #expect(Double(texts(root)[0].frame.width) == width("say hello", .textTitle, bold: true))
    }

    // CONTROLS: "Its click area is at least `size.target` on each side." A text that can be selected takes a
    // press, so it is that tall, with its line in the middle. A text that cannot is as tall as its line.
    @Test func aSelectableTextIsAsTallAsATarget() throws {
        let (_, root) = show(
            Row(align: .start) {
                Text("clip.mov", selectable: true)
                Text("clip.mov")
            }, 300)
        let (selectable, plain) = (try #require(root.children.first), try #require(root.children.last))
        #expect(selectable.frame.height >= look.theme[.sizeTarget])
        #expect(plain.frame.height < look.theme[.sizeTarget])
    }

    // CONTROLS, "Text", pointer: "text can be selected and copied when `selectable` is on. Off by default."
    // SPEC 13: everything works from the keyboard.
    @Test func aSelectableTextIsSelectedByTabOrAPressAndCopiedAsWritten() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let (surface, root) = show(
            Column {
                Text("Saved To Disk", selectable: true)
                Text("plain")
                Button("Other") {}
            }, 300)
        surface.pasteboard = board
        let (text, plain) = (texts(root)[0], texts(root)[1])
        #expect(text.takesFocus && text.pointer == .text)
        #expect(!plain.takesFocus && !plain.takesPointer && plain.pointer == .arrow)
        // A point of the line's top row, above the letters: the ground, or what the selection lays on it.
        func top() throws -> [UInt8] {
            let image = try #require(surface.picture())
            let picture = try #require(Picture(image))
            return picture.pixel(Int(text.frame.midX * 2), Int(text.frame.minY * 2) + 1)
        }
        let ground = try top()
        surface.keyPressed(.tab)
        #expect(surface.focused === text)
        #expect(try top() != ground)
        // A screen reader is told where the keyboard is (SPEC 13).
        #expect(text.items.first?.hasFocus == true && plain.items.first?.hasFocus == false)
        // Shown in the theme's case, copied as written.
        #expect(text.rows == ["saved to disk"])
        #expect(surface.keyPressed(.command("c")))
        #expect(board.string(forType: .string) == "Saved To Disk")
        // Escape lets go of it, and nothing is copied from where nothing is selected.
        #expect(surface.keyPressed(.escape) && surface.focused == nil)
        #expect(try top() == ground)
        board.clearContents()
        #expect(!surface.keyPressed(.command("c")) && board.string(forType: .string) == nil)
        // A press selects it; a press on a plain text selects nothing.
        surface.pointerDown(at: CGPoint(x: plain.frame.midX, y: plain.frame.midY))
        surface.pointerUp(at: CGPoint(x: plain.frame.midX, y: plain.frame.midY))
        #expect(surface.focused == nil)
        surface.pointerDown(at: CGPoint(x: text.frame.midX, y: text.frame.midY))
        surface.pointerUp(at: CGPoint(x: text.frame.midX, y: text.frame.midY))
        #expect(surface.focused === text)
        #expect(try top() != ground)
    }

    // The Edit menu's "Copy" reaches the same text, and is offered only where there is one to copy.
    @Test func theMenusCopyIsOfferedOnlyForASelectedText() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let (surface, _) = show(
            Column {
                Text("clip.mov", verbatim: true, selectable: true)
                Button("Other") {}
            }, 300)
        surface.pasteboard = board
        let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        #expect(!surface.validateUserInterfaceItem(copy))
        surface.keyPressed(.tab)
        #expect(surface.validateUserInterfaceItem(copy))
        surface.copy(nil)
        #expect(board.string(forType: .string) == "clip.mov")
        surface.keyPressed(.tab)
        #expect(!surface.validateUserInterfaceItem(copy))
        // Any other item of a menu is not this surface's to refuse.
        #expect(surface.validateUserInterfaceItem(NSMenuItem(title: "Other", action: nil, keyEquivalent: "")))
    }

    // A level outside 1 and 2 is a mistake of the app; the heading is then told as level 1 or 2, the nearer.
    @Test func aHeadingsLevelIsOneOrTwo() {
        #expect(Heading("a", level: 0).level == 1)
        #expect(Heading("a", level: 7).level == 2)
    }

    // SPEC 10: "With `text.case` set to `lower`, labels are shown in lowercase." A key keeps the letter the
    // system writes it with: "⌘C" in a sentence is not shown as "⌘c".
    @Test func aKeyInALabelKeepsItsLetterWhenTheLabelIsShownInLowercase() throws {
        #expect(look.theme.textCase == .lower)
        #expect(look.shown("Press it, then ⌘C copies it") == "press it, then ⌘C copies it")
        #expect(
            look.shown("Undo is ⌘Z, redo ⇧⌘Z; ⌃A Goes To The Start") == "undo is ⌘Z, redo ⇧⌘Z; ⌃A goes to the start")
        #expect(look.shown("Save As Preset") == "save as preset")
    }

    // SPEC 10: "A text that follows a value is looked up like a fixed one, each time the value changes."
    @Test func aTextThatFollowsAValueIsLookedUpEachTimeItChanges() throws {
        look.words = try bundle(saying: ["ready": "bereit", "working": "in arbeit"])
        let state = Value("ready")
        let (surface, root) = show(Column { Text(state) }, 300)
        let text = texts(root)[0]
        #expect(text.rows == ["bereit"])
        state.value = "working"
        surface.layoutSubtreeIfNeeded()
        #expect(text.rows == ["in arbeit"] && text.items.map(\.name) == ["in arbeit"])
        state.value = "not in the table"
        surface.layoutSubtreeIfNeeded()
        #expect(text.rows == ["not in the table"])
    }

    // SPEC 10, built note: a cut is "made between whole characters". A letter of several parts, such as a
    // letter with its accent, a family of faces or a flag, is kept whole or left out whole.
    @Test func aCutNeverSplitsALetterOfSeveralParts() {
        for letter in ["e\u{301}", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{1F1E9}\u{1F1EA}"] {
            let long = String(repeating: letter, count: 12)
            for cut in [Text.Cut.end, .middle] {
                for room in stride(from: 24.0, to: width(long), by: 5) {
                    let (_, root) = show(Column { Text(long, cut: cut, verbatim: true).width(.fixed(room)) }, 600)
                    let row = texts(root)[0].rows[0]
                    #expect(row.contains("…"), "\(row) in \(room) points")
                    for kept in row.split(separator: "…") {
                        #expect(
                            String(kept) == String(repeating: letter, count: kept.count), "\(row) in \(room) points")
                    }
                }
            }
        }
    }

    // SPEC 5: "The cells of a grid and an area that scrolls across offer room without end, so a text in them
    // stays on one line".
    @Test func aWrappedTextStaysOnOneLineWhereTheRoomHasNoEnd() {
        let (_, root) = show(
            Column {
                Grid(columns: 2) {
                    Text(Self.long, lines: .wrap)
                    Text("beside")
                }
                Scroll(.across) { Text(Self.long, lines: .wrap) }
                Text(Self.long, lines: .wrap)
            }, 120)
        let rows = texts(root).map(\.rows.count)
        #expect(rows[0] == 1 && rows[2] == 1)
        // The same text in the column's own room is broken.
        #expect(rows[3] > 1)
    }

    // Every control has a name, a role and a value that the screen reader speaks. A text that holds nothing now, such
    // as the place of a message that is not showing, is nothing to stop on.
    @Test func aTextThatHoldsNothingIsNotOfferedToAScreenReader() throws {
        let note = Value("")
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.adopt(Column { Text(note, verbatim: true) }.build())
        surface.layoutSubtreeIfNeeded()
        let text = try #require(surface.root?.children.first)
        #expect(text.items.isEmpty)
        note.value = "Saved."
        surface.layoutSubtreeIfNeeded()
        #expect(text.items.map(\.name) == ["Saved."])
    }

    // CONTROLS, "Text": "A text that follows a value and keeps its width is drawn again alone". What it says stays
    // the new text when an area scrolls or a tooltip shows, which places the parts and measures none, and a text
    // that is shown whole has no tooltip.
    @Test func aTextThatFollowsAValueKeepsItsNewWordsWhenThePartsArePlacedAgain() {
        let value = Value("12")
        let (surface, root) = show(Column { Text(value) }, 300)
        let text = texts(root)[0]
        value.value = "13"
        surface.layoutSubtreeIfNeeded()
        #expect(text.rows == ["13"] && text.told(at: .zero) == nil)
        surface.placesAreStale()
        surface.layoutSubtreeIfNeeded()
        #expect(surface.counts.measured == 0 && text.rows == ["13"])
    }

    // SPEC 10: "Text that does not fit is cut … The full text is in the tooltip": the text it holds now.
    @Test func aCutTextThatFollowsAValueHasItsNewWordsInItsTooltip() {
        let value = Value("the quick brown fox 12")
        let (surface, root) = show(Column { Text(value).smallest(width: 60).width(.fixed(60)) }, 300)
        value.value = "the quick brown fox 13"
        surface.layoutSubtreeIfNeeded()
        #expect(texts(root)[0].told(at: .zero)?.line == "the quick brown fox 13")
    }

    // SPEC 10: "Text that does not fit is cut". A line whose edges went to whole pixels can be a pixel narrower than
    // what stands in it asked for: that text fits.
    @Test func aPixelLostToWholePixelsCutsNoText() {
        let (_, plain) = show(Column { Text("saved") }, 300)
        let wide = Double(texts(plain)[0].frame.width)
        let (_, root) = show(
            Column {
                Row { Text("saved") }.width(.fixed(wide - 0.4))
                Column { Text("saved") }.width(.fixed(wide - 0.4))
                Row { Text("saved") }.width(.fixed(wide - 2))
            }, 300)
        #expect(texts(root).map { $0.rows.first?.hasSuffix("…") } == [false, false, true])
    }

    // SPEC 5: nothing "is cut without a way to reach it". A text beside parts that take all the room keeps the width
    // of a target, so that the pointer can rest on it for its tooltip; one narrower than that is whole.
    @Test func aTextThatGivesWayKeepsAWidthToPointAt() {
        let (_, root) = show(
            Row {
                Text("a name that is long")
                Text("x")
                Column {}.width(.fixed(300))
            }, 300)
        let (long, short) = (texts(root)[0], texts(root)[1])
        #expect(long.frame.width == look.theme[.sizeTarget] && long.rows.first?.hasSuffix("…") == true)
        #expect(long.told(at: .zero)?.line == "a name that is long" && short.rows == ["x"])
    }
}
