import AppKit
import Synchronization
import Testing

@testable import Mullion

// SPEC section 4, "App and windows", and section 5, "Text can grow". The numbers come from the bundled tokens:
// `size.bar` is 30, `size.status` is 24, `space.6` is 12 and `space.4` is 8 points.
//
// A size is compared whole, as a `CGSize` or a `CGRect`: inside `#expect`, a `CGFloat` held against whole
// numbers added up (`height == 30 + 24`) is compared as two kinds of number and never equal (seen with this
// toolchain: the plain `==` is true, the one inside the macro false).

@MainActor @Suite struct Windows {
    let look: Look

    init() throws {
        look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
    }

    /// A window as the app would open it, made and laid out but never shown.
    private func host(_ window: Window, driven: Bool = true, kept: CGRect? = nil, undo: Undo = .builtIn) -> WindowHost {
        let host = WindowHost(window, look: look, undo: undo, driven: driven, kept: kept)
        host.surface.drawNow()
        return host
    }

    /// The boxes of the window's rows. The kit's own status line, which a window without a hint has for a
    /// problem of the settings file, takes no room while there is none (spec sections 8 and 14).
    private func frames(_ host: WindowHost) throws -> [CGRect] {
        try #require(host.surface.root).children.map(\.frame).filter { !$0.isEmpty }
    }

    // Editor's finding 193: a window asks what its content needs as wide as the screen, and at each width it could get. What
    // the parts would want there is not what they have wanted: it leaves no empty room.
    @Test func aQuestionOfTheWindowMakesNoAreaThatHugsLonger() throws {
        func split(width: Double) throws -> (host: WindowHost, split: SplitNode) {
            let host = self.host(
                Window("w", width: width, height: 600, padded: false) {
                    Split(.down) {
                        Area("viewer", hugs: true) {
                            Rule().width(.fill).shape(Value(CGSize(width: 2, height: 1)))
                        }
                        Area("scopes") {}
                    }
                })
            func find(_ node: Node) -> SplitNode? { node as? SplitNode ?? node.children.lazy.compactMap(find).first }
            return (host, try #require(host.surface.root.flatMap(find)))
        }
        // Opened narrow, never wide.
        let narrow = try split(width: 400)
        #expect(narrow.split.lengths.first == 200)
        narrow.host.surface.layoutIsStale()
        narrow.host.surface.drawNow()
        #expect(narrow.split.lengths.first == 200)
        // Made narrower.
        let wide = try split(width: 500)
        #expect(wide.split.lengths.first == 250)
        wide.host.resize(to: CGSize(width: 440, height: 600))
        wide.host.surface.drawNow()
        #expect(wide.split.lengths.first == 220)
        _ = wide.host.surface.request(room: 800)
        wide.host.surface.drawNow()
        #expect(wide.split.lengths.first == 220)
    }

    // Editor's finding 207: a window without a width is as wide as its content, and as high as the content is at that width. A
    // part that keeps a shape has no height before it has a width.
    @Test func aWindowThatTakesItsSizeFromItsContentHasTheHeightOfAShape() throws {
        func window(width: Double? = nil) -> WindowHost {
            host(
                Window("w", width: width, kind: .tool, padded: false) {
                    box(480, 20)
                    Rule().width(.fill).shape(Value(CGSize(width: 16, height: 9)))
                    box(100, 30)
                })
        }
        let (own, given) = (window(), window(width: 480))
        #expect(own.surface.frame.width == 480)
        #expect(own.surface.frame.height == given.surface.frame.height)
        #expect(try frames(own).contains { $0.height >= 270 })
        // One the screen has no room for is held to it.
        let large = host(
            Window("w", kind: .tool, padded: false) {
                box(480, 20)
                Rule().width(.fill).shape(Value(CGSize(width: 1, height: 100)))
            })
        let room = try #require(NSScreen.main?.visibleFrame)
        #expect(large.window.frame.height <= room.height)
    }

    // "A window with its title bar... The title bar is `size.bar` tall." "`status`: the status line at the
    // bottom." Section 5: padding around the content of a window is `space.6`, at each end of a bar `space.4`.
    @Test func aWindowHasATitleBarItsContentAsAColumnAndAStatusLine() throws {
        let host = host(
            Window("w", width: 360, height: 200) {
                box(10, 10)
                box(10, 10)
            } status: {
                box(10, 10)
            })
        #expect(host.surface.bounds.size == CGSize(width: 360, height: 200))
        #expect(
            try frames(host) == [
                CGRect(x: 0, y: 0, width: 360, height: 30), CGRect(x: 0, y: 30, width: 360, height: 146),
                CGRect(x: 0, y: 176, width: 360, height: 24),
            ])
        let root = try #require(host.surface.root)
        // The content is a column: `space.6` around it and `space.4` between its parts.
        #expect(
            root.children[1].children.map(\.frame) == [
                CGRect(x: 12, y: 42, width: 10, height: 10), CGRect(x: 12, y: 60, width: 10, height: 10),
            ])
        #expect(root.children[2].children.map(\.frame) == [CGRect(x: 8, y: 183, width: 10, height: 10)])
        // Without status parts the window has no status line.
        #expect(try frames(self.host(Window("w", width: 360, height: 200) { box(10, 10) })).count == 2)
    }

    // "`padded`: false for content that reaches from the title bar to the status line and from side to side."
    @Test func theContentOfAWindowThatIsNotPaddedReachesItsEdges() throws {
        let host = host(
            Window("w", width: 360, height: 200, padded: false) {
                Rule().width(.fill).height(.fill)
            } status: {
                box(10, 10)
            })
        let root = try #require(host.surface.root)
        #expect(root.children[1].children.map(\.frame) == [CGRect(x: 0, y: 30, width: 360, height: 146)])
        #expect(host.surface.bounds.size == CGSize(width: 360, height: 200))
        let fitted = self.host(Window("w", padded: false) { box(300, 50) })
        #expect(fitted.surface.bounds.size == CGSize(width: 300, height: 30 + 50))
    }

    // "`width`, `height`: starting size in points. Leave one out and it fits the content."
    @Test func aSizeThatIsLeftOutFitsTheContent() {
        let fitted = host(Window("w") { box(300, 50) })
        #expect(fitted.surface.bounds.size == CGSize(width: 300 + 2 * 12, height: 30 + 50 + 2 * 12))
        let wide = host(Window("w", width: 500) { box(300, 50) })
        #expect(wide.surface.bounds.size == CGSize(width: 500, height: 30 + 50 + 2 * 12))
        let tall = host(Window("w", height: 400) { box(300, 50) })
        #expect(tall.surface.bounds.size == CGSize(width: 300 + 2 * 12, height: 400))
    }

    // "`smallestWidth`, `smallestHeight`: the window cannot be made smaller. Default: the content's smallest size."
    // Section 5: "Then the window refuses to shrink further."
    @Test func theWindowCannotBeMadeSmallerThanItsContentNeeds() {
        let needed = CGSize(width: 300 + 2 * 12, height: 30 + 50 + 2 * 12)
        let host = host(Window("w", width: 500, height: 400) { box(300, 50) })
        #expect(host.window.contentMinSize == needed)
        host.resize(to: CGSize(width: 10, height: 10))
        #expect(host.surface.bounds.size == needed)
        // A width the app gives is too small for the content: the content's need wins.
        #expect(self.host(Window("w", width: 100) { box(300, 50) }).surface.bounds.width == needed.width)
        let asked = self.host(Window("w", smallestWidth: 400, smallestHeight: 300) { box(300, 50) })
        #expect(asked.window.contentMinSize == CGSize(width: 400, height: 300))
        #expect(asked.surface.bounds.size == CGSize(width: 400, height: 300))
        // A part that fills shrinks first, down to its smallest size, and then the window refuses.
        let filling = self.host(
            Window("w", width: 500, height: 400) { box(300, 50).width(.fill).smallest(width: 320) })
        #expect(filling.window.contentMinSize == CGSize(width: 320 + 2 * 12, height: 30 + 50 + 2 * 12))
    }

    // "The window ... can be resized" (section 1). SPEC 23: "A driven window cannot be resized by its edge."
    @Test func aWindowCanBeResizedByItsEdgeUnlessItIsDriven() throws {
        let free = host(Window("w", width: 300, height: 200) { box(10, 10).width(.fill).height(.fill) }, driven: false)
        #expect(free.window.styleMask.contains(.resizable))
        #expect(free.window.isMovable)
        free.window.setContentSize(CGSize(width: 500, height: 300))
        free.surface.drawNow()
        // The part that fills takes the room the window gained.
        let content = try #require(free.surface.root).children[1]
        #expect(content.children.map(\.frame) == [CGRect(x: 12, y: 42, width: 476, height: 246)])
        let driven = host(Window("w", width: 300, height: 200) { box(10, 10) })
        #expect(!driven.window.styleMask.contains(.resizable))
        #expect(!driven.window.isMovable)
    }

    // "`kind`: `.main` or `.tool` (a small floating window)."
    @Test func aToolWindowFloatsAndAMainWindowDoesNot() throws {
        let tool = host(Window("tool", kind: .tool) { box(100, 40) })
        let panel = try #require(tool.window as? NSPanel)
        #expect(panel.isFloatingPanel)
        #expect(panel.becomesKeyOnlyIfNeeded)
        #expect(!(host(Window("main") { box(100, 40) }).window is NSPanel))
    }

    // "`onClose`: runs before closing. It can refuse." "Title: shown in the title bar and spoken by the screen
    // reader."
    @Test func closingCanBeRefusedAndTheTitleIsTheWindowsName() {
        var asked = 0
        let refusing = host(
            Window(
                "Unsaved Work",
                onClose: {
                    asked += 1
                    return false
                }
            ) { box(10, 10) })
        #expect(!refusing.windowShouldClose(refusing.window))
        #expect(asked == 1)
        #expect(refusing.window.title == "Unsaved Work")
        #expect(refusing.surface.accessibilityLabel() == "Unsaved Work")
        let plain = host(Window("w") { box(10, 10) })
        #expect(plain.windowShouldClose(plain.window))
    }

    // "`remember`: keep place and size between runs, under this name. Default: on, by title."
    @Test func aWindowTakesThePlaceAndSizeItHadAndIsKeptUnderItsTitleOrAName() throws {
        #expect(Window("notes") { box(10, 10) }.keptName == "notes")
        #expect(Window("notes", remember: .named("document")) { box(10, 10) }.keptName == "document")
        #expect(Window("notes", remember: .off) { box(10, 10) }.keptName == nil)
        let screen = try #require(NSScreen.main).visibleFrame
        let kept = CGRect(x: screen.minX + 40, y: screen.minY + 50, width: 420, height: 300)
        let back = host(Window("notes", width: 360) { box(100, 50) }, kept: kept)
        #expect(back.window.frame == kept)
        // What was kept is too small for what the window shows now: it opens as large as its content needs.
        let grown = host(Window("notes") { box(600, 50) }, kept: kept)
        #expect(grown.window.frame.size == CGSize(width: 600 + 2 * 12, height: 300))
        // A place that is on no screen any more is not taken: the window opens where it can be seen.
        let lost = host(Window("notes") { box(100, 50) }, kept: CGRect(x: 90_000, y: 90_000, width: 420, height: 300))
        #expect(NSScreen.screens.contains { $0.visibleFrame.intersects(lost.window.frame) })
        // "Opened in the middle of the screen": where the system centres a window, whole on the screen.
        #expect(abs(lost.window.frame.midX - screen.midX) <= 1 && screen.contains(lost.window.frame))
        #expect(lost.window.frame.size == kept.size)
    }

    // "Several windows share the app's theme and commands. Each has its own focus and its own undo history."
    @Test func severalWindowsShareTheThemeAndEachHasItsOwnUndoHistory() {
        let first = host(Window("first") { box(10, 10) }, undo: .builtIn(steps: 3))
        let second = host(Window("second") { box(10, 10) }, undo: .builtIn(steps: 3))
        look.choose(.pinned("light"))
        #expect(!first.surface.isDrawn && !second.surface.isDrawn)
        first.surface.drawNow()
        second.surface.drawNow()
        #expect(first.surface.isDrawn && second.surface.isDrawn)
        let value = Value(1)
        first.history.run("change") { value.value = 2 }
        #expect(first.history.count == 1)
        #expect(second.history.count == 0)
        #expect(!second.history.undo())
        #expect(value.value == 2)
        #expect(first.history.undo())
        #expect(value.value == 1)
    }

    // A size comes from a theme file, and a file is never trusted. A part that asks for 100,000 points makes no
    // window larger than the screen and no layer outside the window.
    @Test func aSizeFromAFileNeverMakesAWindowOrALayerLargerThanTheScreen() throws {
        let screen = try #require(NSScreen.main).visibleFrame.size
        let host = host(
            Window("w") {
                box(100_000, 100_000, draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .card) })
            })
        let size = host.surface.bounds.size
        #expect(size.width <= screen.width && size.height <= screen.height)
        #expect(host.window.contentMinSize.width <= screen.width)
        #expect(host.window.contentMinSize.height <= screen.height)
        let cells = (size.width / 256).rounded(.up) * (size.height / 128).rounded(.up)
        #expect(Double(host.surface.tileCount) <= cells)
    }

    // Section 5, "Text can grow": "a text size setting with four steps, the factors in `text.steps`. … It scales
    // every `text` size and every `size` token, so rows, bars and controls grow with it. … Layout is done again;
    // nothing is clipped".
    @Test func aStepOfTheTextSizeGrowsTextBarsAndRowsAndTheWindowWithThem() throws {
        let host = host(Window("w") { box(100, 20).height(.fixed(.sizeRow)) })
        #expect(host.surface.bounds.size == CGSize(width: 100 + 2 * 12, height: 30 + 24 + 2 * 12))
        let layouts = host.surface.counts.layouts
        look.setTextStep(3)
        host.surface.drawNow()
        // The bundled factors are 0.9, 1, 1.15 and 1.3.
        #expect(look.theme[.textBody] == 11 * 1.3)
        #expect(look.theme[.sizeBar] == 39)
        #expect(look.theme[.space6] == 12)
        #expect(look.theme[.lineHeightFactor] == 1.4)
        // The bar is 39 points now and the row 32, 31.2 rounded up: 95 with the padding.
        #expect(try frames(host)[0] == CGRect(x: 0, y: 0, width: 124, height: 39))
        // The window was as small as its content allowed: it grew with the content, and nothing is cut off.
        #expect(host.surface.bounds.size == CGSize(width: 124, height: 95))
        #expect(host.window.contentMinSize == CGSize(width: 124, height: 95))
        #expect(host.surface.counts.layouts - layouts <= 2)
        look.setTextStep(0)
        host.surface.drawNow()
        #expect(look.theme[.textBody] == 11 * 0.9)
        // A window does not shrink by itself: it keeps the size it has, and may now be made smaller.
        #expect(host.window.contentMinSize.height < host.surface.bounds.height)
        look.setTextStep(nil)
        #expect(look.theme[.textBody] == 11)
        // A step the theme does not have is held to the last one it has.
        look.setTextStep(99)
        #expect(look.theme[.textBody] == 11 * 1.3)
    }

    // Section 9: "A custom theme is a text file... It may change `base` values too." "A broken file does not load:
    // the app keeps its current theme and says what is wrong and on which line." Here the file is taken while the app
    // runs.
    // SPEC 15: "The main thread never waits. No file is read ... on it after start."
    @Test func aThemeFileIsTakenWhileTheAppRunsAndABrokenOneChangesNothing() async throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("roomy.json")
        try Data(
            ##"{ "format": 1, "name": "roomy", "parent": "dark", "base": { "size.row": 40 }, "color.accent": "#ff8800" }"##
                .utf8
        ).write(to: file)
        let host = host(Window("w") { box(100, 20).height(.fixed(.sizeRow)) })
        #expect(host.surface.bounds.size == CGSize(width: 100 + 2 * 12, height: 30 + 24 + 2 * 12))
        #expect(try await look.add(themeAt: file) == "roomy")
        #expect(look.themeFilesReadOnMain == 0)
        #expect(look.theme.name == "dark")
        #expect(look.choose(.pinned("roomy")))
        host.surface.drawNow()
        #expect(look.theme[.sizeRow] == 40)
        // Worn while the window is open: the part is placed again, and the window makes room for it.
        #expect(host.surface.bounds.size == CGSize(width: 100 + 2 * 12, height: 30 + 40 + 2 * 12))
        let broken = folder.appendingPathComponent("broken.json")
        try Data("{ \"format\": 1,\n \"name\": \"torn\",\n \"parent\": \"dark\",\n \"color.accent\": \"#12\" }".utf8)
            .write(to: broken)
        await #expect(throws: TokenProblem.self) { try await look.add(themeAt: broken) }
        #expect(look.theme.name == "roomy")
        #expect(!look.tokens.themeNames.contains("torn"))
        // The same file twice: the name is taken, and the set stays as it was.
        await #expect(throws: TokenProblem.self) { try await look.add(themeAt: file) }
        #expect(look.themeFilesReadOnMain == 0)
    }

    // CONTROLS, "Title bar": "From its start: the system's window buttons, the title in bold." The title
    // starts after the room the system's buttons take.
    @Test func theTitleStartsAfterTheSystemsButtons() throws {
        let host = host(Window("a title") { box(300, 20) }, driven: false)
        let bar = try #require(host.surface.root).children[0]
        let buttons = try #require(host.window.standardWindowButton(.zoomButton))
        let end = buttons.convert(buttons.bounds, to: host.surface).maxX
        #expect(end > 0)
        #expect(bar.children[1].frame.minX == CGFloat(end + 8))
        // The window is never narrower than its bar needs for the buttons and the title.
        #expect(host.window.contentMinSize.width >= bar.children[1].frame.maxX + 8)
    }

    // SPEC 4: "`onClose` | Runs before closing. It can refuse, for example to ask about unsaved work." Quitting
    // closes every window, so it asks each first.
    @Test func quittingAsksEveryWindowAndStaysWhenOneRefuses() throws {
        let (asked, lets) = (Value(0), Value(false))
        let hosts = [
            host(Window("free", width: 200, height: 100) {}),
            host(
                Window(
                    "unsaved", width: 200, height: 100,
                    onClose: {
                        asked.value += 1
                        return lets.value
                    }
                ) {}),
        ]
        #expect(!Program.mayQuit(hosts) && asked.value == 1)
        lets.value = true
        #expect(Program.mayQuit(hosts) && asked.value == 2)
    }

    // What is typed and not returned is not lost as a window closes: `onClose`, where an app saves, has it already. So it is
    // by the close button and ⌘W, as the app quits, also for what is typed in another window, and where the app closes it.
    @Test(arguments: ["close", "quit", "app"]) func whatIsTypedIsTakenBeforeAWindowCloses(way: String) throws {
        let (name, width) = (Value("intro"), Value(30.0))
        var saved: [String] = []
        let main = host(
            Window(
                "project", width: 300, height: 200,
                onClose: {
                    saved.append("\(name.value) \(Int(width.value))")
                    return true
                }
            ) { TextField("Name", text: name, commit: .whenDone) })
        let tool = host(Window("size", width: 300, height: 200) { NumberField("Width", number: width) })
        for (host, text) in [(main, "outro"), (tool, "120")] {
            host.surface.layoutSubtreeIfNeeded()
            host.surface.keyPressed(.tab)
            let editor = try #require(host.surface.editor)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        #expect(name.value == "intro" && width.value == 30)
        switch way {
        case "close": #expect(main.windowShouldClose(main.window) && saved == ["outro 30"])
        case "quit": #expect(Program.mayQuit([main, tool]) && saved == ["outro 120"])
        default:
            tool.windowWillClose(Notification(name: NSWindow.willCloseNotification))
            #expect(width.value == 120)
        }
    }

    // SPEC 4: "`onClose` ... It can refuse, for example to ask about unsaved work." The user closed the window or quit,
    // so the dialog that asks may open, though no press or key came through the window's parts. It is answered first:
    // until then the app is not asked again.
    @Test func aDialogMayAskWhileAWindowClosesAndWhileTheAppQuits() {
        for quits in [false, true] {
            let (asks, asked) = (Value(false), Value(0))
            let heard = Mutex<[String]>([])
            let host = host(
                Window(
                    "unsaved", width: 400, height: 300,
                    onClose: {
                        asked.value += 1
                        asks.value = true
                        return false
                    }
                ) { Dialog("Save it?", body: "It has changes.", safe: "Keep", act: "Save", shown: asks) {} })
            let closes = { quits ? Program.mayQuit([host]) : host.windowShouldClose(host.window) }
            let hear: @Sendable (String) -> Void = { text in heard.withLock { $0.append(text) } }
            Mistake.$heard.withValue(hear) {
                #expect(!closes())
                #expect(host.surface.overlay is DialogNode && asks.value)
                #expect(!closes() && asked.value == 1)
            }
            #expect(heard.withLock { $0 }.isEmpty)
        }
    }

    // The same for a window that was minimised before the app quits: it comes back, so that the question is seen.
    @Test func aMinimisedWindowThatAsksComesBack() {
        let asks = Value(false)
        let host = host(
            Window(
                "unsaved", width: 400, height: 300,
                onClose: {
                    asks.value = true
                    return false
                }
            ) { Dialog("Save it?", body: "It has changes.", safe: "Keep", act: "Save", shown: asks) {} })
        host.show(driven: true)
        defer { host.window.close() }
        /// The Dock takes one window at a time, about a second each.
        func waits(for minimised: Bool) -> Bool {
            let end = Date(timeIntervalSinceNow: 30)
            while host.window.isMiniaturized != minimised, end.timeIntervalSinceNow > 0 {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
            }
            return host.window.isMiniaturized == minimised
        }
        host.window.miniaturize(nil)
        #expect(waits(for: true))
        #expect(!Program.mayQuit([host]) && host.surface.overlay is DialogNode)
        #expect(waits(for: false))
    }

    // And for one that another window covers: Return would answer a question that nobody sees.
    @Test func aCoveredWindowThatAsksComesToTheFront() {
        let asks = Value(false)
        let asking = host(
            Window(
                "unsaved", width: 400, height: 300,
                onClose: {
                    asks.value = true
                    return false
                }
            ) { Dialog("Save it?", body: "It has changes.", safe: "Keep", act: "Save", shown: asks) {} })
        let covering = host(Window("over it", width: 400, height: 300) {})
        defer { for host in [asking, covering] { host.window.close() } }
        for host in [asking, covering] { host.show(driven: true) }
        #expect(covering.window.orderedIndex < asking.window.orderedIndex)
        #expect(!Program.mayQuit([asking, covering]) && asking.surface.overlay is DialogNode)
        #expect(asking.window.orderedIndex < covering.window.orderedIndex)
    }

    // SPEC 4: "A tool window takes the keyboard only while a part in it needs keys." One that opens beside a main window
    // leaves it there; where no main window shows, as while it is minimised, the keys go to the tool window.
    @Test func aToolWindowThatOpensTakesTheKeyboardOnlyWhereItIsNeeded() throws {
        // A main window of another test is put away meanwhile.
        let others = NSApplication.shared.windows.filter { $0.canBecomeMain && $0.isVisible }
        for window in others { window.orderOut(nil) }
        defer { for window in others { window.orderFrontRegardless() } }
        let main = host(Window("main") { box(100, 40) })
        let tool = host(
            Window("tool", kind: .tool) {
                Button("Go") {}
                TextField("Name", text: Value(""))
            })
        defer { for host in [main, tool] { host.window.close() } }
        #expect(main.takesKeyboard && tool.takesKeyboard)
        main.show(driven: true)
        tool.show(driven: true)
        #expect(main.takesKeyboard && !tool.takesKeyboard)
        tool.surface.keyPressed(.tab)
        #expect(!tool.takesKeyboard)
        tool.surface.keyPressed(.tab)
        #expect(tool.surface.editor != nil && tool.takesKeyboard)
        tool.surface.focus(nil)
        main.window.orderOut(nil)
        #expect(tool.takesKeyboard)
    }

    // "The app starts with no window flash: the first frame is drawn before the window is shown."
    @Test func theFirstFrameIsDrawnInTheTurnThatShowsTheWindow() {
        let host = WindowHost(
            Window("w", width: 200, height: 100) { box(10, 10) }, look: look, undo: .builtIn, driven: true, kept: nil)
        #expect(!host.surface.isDrawn)
        host.show(driven: true)
        #expect(host.window.isVisible && host.surface.isDrawn)
        host.window.close()
    }

    // "A tool window floats above the app's other windows and has the same title bar."
    @Test func aToolWindowHasTheSameTitleBar() throws {
        let tool = host(Window("palette", kind: .tool) { box(100, 40) })
        let main = host(Window("palette") { box(100, 40) })
        let (bars, same) = (try frames(tool), try frames(main))
        #expect(bars == same)
        #expect(bars.first.map { Double($0.height) } == 30)
        #expect(tool.window.title == "palette")
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for button in buttons { #expect(tool.window.standardWindowButton(button) != nil) }
    }

    // Section 5: the smallest height is that of the width the window gets, also while a person pulls its edge:
    // narrow, it is held as tall as its wrapped text needs, wide it may be lower. The system is told one smallest
    // size whatever the width, as AppKit keeps a tracking area for each new one it is told.
    @Test func aPullOnTheEdgeIsHeldAtTheHeightOfTheWidthItGives() throws {
        let words = Array(repeating: "one two three four five six seven eight", count: 8).joined(separator: " ")
        let host = host(
            Window("w", width: 720) { Text(words, lines: .wrap).width(.fill).smallest(width: 200) }, driven: false)
        func least(_ width: Double) -> Double { host.surface.request(room: width).least.height.rounded(.up) }
        #expect(least(340) > least(1200))
        let told = host.window.contentMinSize
        for width in [340.0, 1200, 720] {
            host.resize(to: CGSize(width: width, height: 1))
            host.surface.drawNow()
            #expect(host.surface.bounds.size == CGSize(width: width, height: least(width)))
            #expect(host.window.contentMinSize == told)
        }
        func pulled(_ width: Double) -> CGSize? {
            let window = host.window
            let asked = window.frameRect(forContentRect: CGRect(x: 0, y: 0, width: width, height: 1)).size
            guard let given = (host as NSWindowDelegate).windowWillResize?(window, to: asked) else { return nil }
            return window.contentRect(forFrameRect: CGRect(origin: .zero, size: given)).size
        }
        #expect(pulled(340) == CGSize(width: 340, height: least(340)))
        #expect(pulled(1200) == CGSize(width: 1200, height: least(1200)))
    }

    // "Several windows share the app's theme and commands. Each has its own focus".
    @Test func eachWindowHasItsOwnFocus() {
        let first = host(Window("first") { Button("one") {} })
        let second = host(Window("second") { Button("two") {} })
        first.surface.keyPressed(.tab)
        #expect(first.surface.focused?.items.first?.name == "one" && second.surface.focused == nil)
        second.surface.keyPressed(.tab)
        #expect(first.surface.focused?.items.first?.name == "one")
        #expect(second.surface.focused?.items.first?.name == "two")
    }

    // SPEC 5: "The cells of a grid and an area that scrolls across offer room without end, so a text in them
    // stays on one line; so does the text of a window that was given no width."
    @Test func aWindowWithoutAWidthIsAsWideAsItsTextOnOneLine() throws {
        let host = host(Window("w") { Text("one two three four five six seven eight", lines: .wrap) })
        func texts(_ node: Node) -> [TextNode] {
            ((node as? TextNode).map { [$0] } ?? []) + node.children.flatMap(texts)
        }
        let root = try #require(host.surface.root)
        let text = try #require(texts(root).last)
        #expect(text.rows.count == 1 && text.rows.first?.hasSuffix("eight") == true)
    }

    // "The menu bar … Its menus, in order: the app menu (about, settings, hide, quit) … then 'window' (minimise,
    // zoom, the open windows), then 'help'." An app without commands of its own has the library's: the edit menu of
    // the text fields, command search and the theme under "view", "close window". (`MenuBarTests` holds the bar of an
    // app with commands.)
    @Test func theMenuBarOfAnAppWithoutCommandsHoldsTheLibrarysOwn() {
        let built = Menus(book: CommandBook { [] }, appName: "Hello")
        let menus = built.bar.items.compactMap(\.submenu)
        func lines(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }
        #expect(menus.map(\.title) == ["", "Edit", "View", "Window", "Help"])
        #expect(
            lines(menus[0]) == [
                "About Hello", "-", "Settings…", "-", "Hide Hello", "Hide Others", "Show All", "-", "Quit Hello",
            ])
        #expect(
            lines(menus[1]) == [
                "Undo", "Redo", "-", "Cut", "Copy", "Paste", "Select All", "-", "Move Up", "Move Down", "-",
                "Open the Menu for This",
            ])
        #expect(
            lines(menus[2]) == [
                "Command Search", "Switch Theme", "-", "Next Panel", "Previous Panel", "Fold or Unfold the Panel",
            ])
        #expect(
            lines(menus[3]) == [
                "Minimise", "Zoom", "Enter or Exit Full Screen", "-", "Close Window", "-", "Bring All to Front",
            ])
        #expect(lines(menus[4]).isEmpty)
        // The system adds the open windows and its help search to the menus it is told of: the program tells it.
        #expect(built.windowMenu === menus[3] && built.helpMenu === menus[4])
        func key(_ menu: NSMenu, _ title: String) -> String? { menu.items.first { $0.title == title }?.keyEquivalent }
        #expect(key(menus[0], "Quit Hello") == "q" && key(menus[0], "Hide Hello") == "h")
        #expect(key(menus[3], "Minimise") == "m" && key(menus[1], "Undo") == "z" && key(menus[1], "Redo") == "z")
        let redo = menus[1].items.first { $0.title == "Redo" }
        #expect(redo?.keyEquivalentModifierMask == [.command, .shift])
    }

    // SPEC 4: "then 'window' (minimise, zoom, the open windows)". Tiling is the system's, in both frames: it adds its
    // lines to the menu it is told lists the windows (NSApplication.h, `windowsMenu`), and the program tells it, as
    // it tells it the help menu. The test's own app gets its menus back.
    @Test func theSystemIsToldWhichMenuListsTheWindows() throws {
        let application = NSApplication.shared
        let before = (application.mainMenu, application.windowsMenu, application.helpMenu)
        defer { (application.mainMenu, application.windowsMenu, application.helpMenu) = before }
        let program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
        program.showMenus(in: application)
        let menus = try #require(program.menus)
        #expect(application.windowsMenu === menus.windowMenu && menus.windowMenu != nil)
        #expect(application.helpMenu === menus.helpMenu && menus.helpMenu != nil)
    }

    // SPEC 15: "Motion stops when hidden. A window that is covered, minimised or on another desktop animates
    // nothing." The system tells all three the same way: no part of the window is on screen. A driven window
    // lies under the desktop, which covers it.
    @Test func aWindowThatIsCoveredAnimatesNothing() {
        let host = WindowHost(
            Window("w", width: 200, height: 100) { Progress(done: Value<Double?>(nil)) }, look: look, undo: .builtIn,
            driven: true, kept: nil)
        host.show(driven: true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        #expect(!host.window.occlusionState.contains(.visible))
        #expect(!host.surface.beats.isShowing && host.surface.beats.running == 0)
        // Shown again, the block moves again.
        host.surface.runsUnseen = true
        #expect(host.surface.beats.isShowing && host.surface.beats.running == 1)
        host.window.close()
    }

    // SPEC 13, Motion: "With the system's "reduce motion" on: nothing slides, fades or blinks. States still change,
    // at once." Every part that changes what it shows is worked in a window: what it shows right after is what it
    // still shows once everything that waits has happened, and the system moves or fades no layer of the window.
    @Test func withReducedMotionEveryStateChangesAtOnceAndNothingMovesAfter() throws {
        look.reducesMotion = true
        look.barsAlwaysShow = true
        let (on, choice, amount, known) = (Value(false), Value(0), Value(0.2), Value<Double?>(0.1))
        let (folded, place, failed) = (Value(false), Value(20.0), Value<String?>(nil))
        let host = host(
            Window("w", width: 600, height: 500) {
                Row {
                    TickBox("tick", on: on)
                    Switch("switch", on: on)
                    ToggleButton("toggle", on: on)
                }
                Choice("choice", options: ["one", "two"], selected: choice)
                Slider("slider", number: amount)
                Meter("meter", level: amount)
                Progress(done: Value<Double?>(nil), note: Value("working on it"))
                Progress(done: known, failed: failed)
                Strip(log: StripLog(), level: amount, time: place)
                Panel("panel", folded: folded) { Text("inside") }
                Scroll { for line in 0..<40 { Text("line \(line)") } }.height(.fixed(80))
            })
        host.show(driven: true)
        let surface = host.surface
        surface.runsUnseen = true
        defer { host.window.close() }
        func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }
        func seen() throws -> Picture {
            surface.drawNow()
            // The system animates a change of a layer it was handed before, and of no other.
            CATransaction.flush()
            let image = try #require(surface.picture())
            return try #require(Picture(image))
        }
        let scroll = try #require(find(ScrollNode.self, in: surface.root))
        let changes: [(name: String, work: () -> Void)] = [
            ("on", { on.value = true }), ("chosen", { choice.value = 1 }), ("amount", { amount.value = 0.9 }),
            ("known", { known.value = 0.7 }), ("moved", { place.value = 150 }), ("folded", { folded.value = true }),
            ("opened", { folded.value = false }), ("scrolled", { scroll.move(to: 200) }),
            ("failed", { failed.value = "The disk is full." }), ("theme", { look.choose(.pinned("light")) }),
        ]
        var last = try seen()
        for (name, work) in changes {
            work()
            let after = try seen()
            #expect(after.bytes != last.bytes, "\(name) shows nothing")
            let moving = layers(try #require(surface.layer)).filter { $0.animationKeys()?.isEmpty == false }
            #expect(moving.isEmpty, "\(name): \(moving.count) layers are moved by the system")
            for _ in 0..<3 { surface.beats.fireAll() }
            last = try seen()
            #expect(last.bytes == after.bytes, "\(name) goes on moving")
        }
    }

    // CONTROLS, "Title bar": "From its start: the system's window buttons, the title in bold, an optional note
    // in `color.muted` (a document name, 'saved 21:14'), free room, the app's own parts." SPEC 4, `bar`.
    @Test func theTitleBarHasANoteAfterTheTitleAndTheAppsPartsAtItsEnd() throws {
        let note = Value("saved 21:14")
        var pressed = 0
        let host = host(
            Window("w", width: 360, height: 200, note: note) {
                box(10, 10)
            } bar: {
                Button("layout") { pressed += 1 }
            })
        let surface = host.surface
        let bar = try #require(surface.root?.children.first)
        let texts = bar.children.compactMap { $0 as? TextNode }
        #expect(texts.count == 2 && texts[1].written == "saved 21:14" && texts[0].frame.maxX < texts[1].frame.minX)
        let button = try #require(bar.children.last as? ButtonNode)
        #expect(button.frame.maxX == 360 - look.theme[.space4] && bar.frame.contains(button.frame))
        // The note follows its value, and is gone while it says nothing.
        note.value = ""
        surface.layoutSubtreeIfNeeded()
        #expect(texts[1].frame.width == 0)
        // A part in the bar takes its press; the free room is the window's to move.
        let middle = CGPoint(x: button.frame.midX, y: button.frame.midY)
        #expect(surface.pointerDown(at: middle))
        surface.pointerUp(at: middle)
        #expect(pressed == 1)
        #expect(!surface.pointerDown(at: CGPoint(x: 200, y: bar.frame.midY)))
    }

    // "Double-click does what the system setting says (zoom or minimise)."
    @Test func aDoubleClickOnTheBarsFreeRoomDoesWhatTheSystemsSettingSays() throws {
        let host = host(Window("w", width: 360, height: 200) { Button("in the window") {} })
        let surface = host.surface
        var asked = 0
        surface.barDoubleClicked = { asked += 1 }
        let bar = try #require(surface.root?.children.first)
        surface.pointerDown(at: CGPoint(x: 200, y: bar.frame.midY), clicks: 2)
        #expect(asked == 1)
        // The third click of three is no second double-click.
        surface.pointerDown(at: CGPoint(x: 200, y: bar.frame.midY), clicks: 3)
        #expect(asked == 1)
        surface.pointerDown(at: CGPoint(x: 200, y: bar.frame.midY))
        surface.pointerDown(at: CGPoint(x: 200, y: 100), clicks: 2)
        #expect(asked == 1)
        #expect(Chrome.BarAction(setting: "Minimize") == .minimise)
        #expect(Chrome.BarAction(setting: "None") == .nothing)
        // What this Mac says, what older systems say, and no setting at all: the window is zoomed.
        for setting in ["Fill", "Maximize", nil] { #expect(Chrome.BarAction(setting: setting) == .zoom) }
    }

    // SPEC 7: next panel is ⌃⇥ and previous panel ⌃⇧⇥. macOS hands the two to no window, so the app takes them
    // first: for the window they were pressed in, and only these two.
    @Test func controlWithTabIsTakenForTheWindowItWasPressedIn() throws {
        let program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
        program.follow([
            Window("panels") {
                Split {
                    Panel("kinds") { Text("window") }
                    Panel("themes") { Text("dark") }
                }
            }
        ])
        let host = try #require(program.hosts.first)
        let number = host.window.windowNumber
        #expect(host.surface.panelWithFocus == nil)
        #expect(program.takesKept(Key.tab.holding(.control), inWindow: number))
        #expect(host.surface.panelWithFocus?.panel.id == "kinds")
        #expect(program.takesKept(Key.tab.holding([.control, .shift]), inWindow: number))
        #expect(host.surface.panelWithFocus?.panel.id == "themes")
        // Tab alone is the window's own, and a window of another app's number is no one's.
        #expect(!program.takesKept(.tab, inWindow: number))
        #expect(!program.takesKept(Key.tab.holding(.control), inWindow: number + 1000))
    }

    // `docs/starting.md`: "⌘W and "close window" are for the window you pressed last, so they close a tool window that did not
    // take the keyboard too." The line comes to the window that has the keyboard, the main one, which passes it on.
    @Test func closeWindowIsForTheToolWindowThatWasPressedLast() throws {
        let program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
        program.quitsWithLastWindow = false
        let shown = Value(true, undo: false)
        program.follow([
            Window("main", width: 300, height: 200) { box(100, 40) },
            Window("inspector", kind: .tool, shown: shown) { box(100, 40) },
        ])
        let (main, tool) = (try #require(program.hosts.first?.window), try #require(program.hosts.last?.window))
        #expect(program.toolInHand == nil)
        /// What the system tells a window that gets the keyboard, which it never does in a test.
        func gets(_ window: NSWindow) {
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        }
        // Whatever says that the user works in the main window again, and what does not.
        let ways: [(String, () -> Void, Bool)] = [
            ("a press in it", { program.pressed(inWindow: main.windowNumber) }, false),
            ("a key typed into it", { program.typed(.space, inWindow: main.windowNumber) }, false),
            ("a command's key", { program.typed(.command("w"), inWindow: main.windowNumber) }, true),
            ("a press in another app's window", { program.pressed(inWindow: main.windowNumber + 1000) }, true),
            ("the keyboard given to it again", { main.makeKey() }, true),
            // The app was left for another and comes back: the system gives the keyboard to the window that had it.
            ("the app at the front again", { gets(main) }, true),
            ("the tool window hidden", { tool.orderOut(nil) }, false),
        ]
        for (way, happens, staysInHand) in ways {
            program.pressed(inWindow: tool.windowNumber)
            #expect(program.toolInHand === tool, "before \(way)")
            happens()
            #expect((program.toolInHand === tool) == staysInHand, "\(way)")
        }
        // The keyboard went to a window that had it not.
        tool.orderFrontRegardless()
        program.pressed(inWindow: tool.windowNumber)
        gets(tool)
        gets(main)
        #expect(program.toolInHand == nil)
        program.pressed(inWindow: tool.windowNumber)
        main.performClose(NSMenuItem())
        #expect(!shown.value && program.hosts.map(\.window) == [main])
        main.performClose(NSMenuItem())
        #expect(program.hosts.isEmpty)
    }

    @Test func theCloseButtonClosesItsOwnWindowWhateverWasPressed() throws {
        let program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
        program.quitsWithLastWindow = false
        let shown = Value(true, undo: false)
        program.follow([
            Window("main", width: 300, height: 200) { box(100, 40) },
            Window("inspector", kind: .tool, shown: shown) { box(100, 40) },
        ])
        let (main, tool) = (try #require(program.hosts.first?.window), try #require(program.hosts.last?.window))
        program.pressed(inWindow: tool.windowNumber)
        // As a screen reader presses it, with no press of the pointer before.
        main.performClose(nil)
        #expect(shown.value && program.hosts.map(\.window) == [tool])
        tool.close()
    }

    // SPEC 4: "Several windows share the app's theme and commands." A further window is open while its value
    // says so, and closing it says so to the value.
    @Test func aFurtherWindowIsOpenWhileItsValueSaysSo() throws {
        let shown = Value(false)
        let program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
        program.follow([
            Window("inspector", kind: .tool, shown: shown) { box(10, 10) },
            Window("always") { box(10, 10) },
        ])
        // One without a value is open from the start.
        #expect(program.hosts.map(\.window.title) == ["always"])
        shown.value = true
        #expect(program.hosts.map(\.window.title) == ["always", "inspector"])
        // Shown again while it is open, it is the same window.
        let inspector = try #require(program.hosts.last)
        shown.value = true
        #expect(program.hosts.last === inspector)
        shown.value = false
        #expect(program.hosts.map(\.window.title) == ["always"] && !inspector.window.isVisible)
        // Closed by the user, its value reads false.
        shown.value = true
        program.hosts.last?.window.close()
        #expect(!shown.value && program.hosts.count == 1)
        // A window that is closed is let go of, however it was closed.
        #expect(program.opened.isEmpty)
        program.hosts.first?.window.close()
    }

    // "It quits when the last window closes, unless the app says otherwise."
    @Test func anAppMayStayOpenWithoutAWindow() {
        let program = Program(look: look, settings: Settings(folder: nil), undo: .builtIn, driven: true)
        #expect(program.applicationShouldTerminateAfterLastWindowClosed(.shared))
        program.quitsWithLastWindow = false
        #expect(!program.applicationShouldTerminateAfterLastWindowClosed(.shared))
        // A click on its Dock icon then opens its first window again.
        program.first = Window("w") { box(10, 10) }
        #expect(program.applicationShouldHandleReopen(.shared, hasVisibleWindows: false))
        #expect(program.hosts.map(\.window.title) == ["w"])
        _ = program.applicationShouldHandleReopen(.shared, hasVisibleWindows: true)
        #expect(program.hosts.count == 1)
        program.hosts.first?.window.close()
    }

}
