import AppKit
import Testing

@testable import Mullion

// SPEC section 4, "The window frame is the theme's choice": "`drawn`: Square corners. Three square line buttons at
// the end of the title bar: minimise, zoom, close. Mullion draws the frame and must give all of the same." "A
// `drawn` window must do everything a `system` window does, with the same keys and the same menu commands: move,
// resize from every edge and corner, minimise, zoom, full screen, tiling, close, and the same spoken names for
// its buttons." CONTROLS, "Title bar": the buttons "are `size.target` wide, have the states of a bare button, and
// close turns to `color.bad` under the pointer." "The drawn buttons are spoken as 'minimise, button', 'zoom,
// button', 'close, button'."
//
// A window that is moved, minimised or tiled here is never on the screen: it is made and never shown.

private let themes = ["dark", "light", "dark-contrast", "light-contrast"]

@MainActor @Suite struct DrawnFrames {
    let look: Look

    /// Each of the four themes, and the same with a drawn frame, as `drawn-dark` and so on.
    init() throws {
        var tokens = try TokenSet.bundled()
        for theme in themes {
            let file =
                #"{ "format": 1, "name": "drawn-\#(theme)", "parent": "\#(theme)", "base": { "window.frame": "drawn" } }"#
            tokens = try tokens.adding(theme: Data(file.utf8))
        }
        look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("drawn-dark"))
    }

    /// A window as the app would open it. `driven: false` is a window a person resizes.
    private func host(
        _ window: Window = Window("w", width: 400, height: 300) { Button("in the window") {} }, driven: Bool = false,
        kept: CGRect? = nil
    ) -> WindowHost {
        let host = WindowHost(window, look: look, undo: .builtIn, driven: driven, kept: kept)
        host.surface.drawNow()
        return host
    }

    private func buttons(_ host: WindowHost) throws -> [FrameButtonNode] {
        let bar = try #require(host.surface.root?.children.first)
        return bar.children.compactMap { $0 as? FrameButtonNode }
    }

    private func press(_ node: Node, in surface: Surface) {
        let middle = node.onSurface(CGPoint(x: node.frame.width / 2, y: node.frame.height / 2))
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    // CONTROLS, "Title bar": "the system's window buttons" are the first in it. The content reaches under them, and never
    // over them: a press on one is the button's. Also after the window wore another theme, or a drawn frame.
    @Test(arguments: [Window.Kind.main, .tool], [true, false])
    func nothingLiesOverTheSystemsButtons(kind: Window.Kind, driven: Bool) throws {
        look.choose(.pinned("dark"))
        let host = host(Window("w", width: 400, height: 300, kind: kind) { Text("in the window") }, driven: driven)
        func under() throws -> [Bool] {
            let whole = try #require(host.surface.superview)
            let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
            return try kinds.map {
                let button = try #require(host.window.standardWindowButton($0))
                let middle = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: whole.superview)
                return whole.hitTest(middle)?.isDescendant(of: button) == true
            }
        }
        #expect(try under() == [true, true, true])
        // The rest of the bar is the content's own, its title, its tabs, the room between, up to the corner by which the
        // system resizes the window; and a press there moves the window only where the content says so.
        #expect(!host.surface.mouseDownCanMoveWindow)
        let whole = try #require(host.surface.superview)
        let last = try #require(host.window.standardWindowButton(.zoomButton))
        let end = last.convert(last.bounds, to: host.surface).maxX
        for x in stride(from: end + 10, to: host.surface.bounds.width - 16, by: 10) {
            for y in [6.0, 15, 26] {
                let point = host.surface.convert(CGPoint(x: x, y: y), to: whole.superview)
                #expect(whole.hitTest(point)?.isDescendant(of: host.surface) == true, "\(x), \(y)")
            }
        }
        for theme in ["light", "drawn-dark", "light", "drawn-light", "dark"] {
            look.choose(.pinned(theme))
            host.surface.drawNow()
            if !theme.hasPrefix("drawn") { #expect(try under() == [true, true, true], "\(theme)") }
        }
    }

    @Test func aDrawnFrameHasSquareCornersAndThreeSquareButtonsAtTheEndOfTheBar() throws {
        let host = host()
        // Square corners: a window without the system's title bar, and none of its buttons.
        #expect(!host.window.styleMask.contains(.titled))
        let system: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for button in system { #expect(host.window.standardWindowButton(button) == nil) }
        let three = try buttons(host)
        #expect(three.map(\.kind) == [.minimise, .zoom, .close])
        // `size.target` (24) square, the last at the bar's end but its padding of `space.4`.
        #expect(three.map(\.frame.size) == Array(repeating: CGSize(width: 24, height: 24), count: 3))
        #expect(three.last.map { $0.frame.maxX } == 392 as CGFloat, "\(three.map(\.frame))")
        // The title starts after the bar's padding: there is no room for the system's buttons.
        let bar = try #require(host.surface.root?.children.first)
        #expect(bar.children.first?.frame.minX == 8)
        // Spoken as the system's are named: a button each, which a screen reader can press.
        let told = try #require(host.surface.accessibilityChildren() as? [NSAccessibilityElement])
        let named = told.filter { $0.accessibilityRole() == .button }.map { $0.accessibilityLabel() ?? "" }
        #expect(named == ["Minimise", "Zoom", "Close", "in the window"])
        // As the system's, they are no stops of tab: the first tab goes to the window's own control.
        host.surface.keyPressed(.tab)
        #expect(host.surface.focused?.items.first?.name == "in the window")
        // A tool window has the same bar.
        let tool = self.host(Window("palette", kind: .tool) { Button("in the window") {} })
        #expect(!tool.window.styleMask.contains(.titled))
        #expect(try buttons(tool).map(\.kind) == [.minimise, .zoom, .close])
    }

    @Test func theThreeButtonsDoWhatTheSystemsDo() throws {
        let refuses = Value(true, undo: false)
        let host = host(
            Window("w", width: 400, height: 300, onClose: { !refuses.value }) { Button("in the window") {} })
        var closed = 0
        host.closed = { _ in closed += 1 }
        host.show(driven: true)
        let three = try buttons(host)
        let before = host.window.frame
        // Zoom fills the screen's room and gives the window back its size, as the system's does.
        press(three[1], in: host.surface)
        #expect(host.window.frame != before && host.window.isZoomed)
        press(three[1], in: host.surface)
        #expect(host.window.frame == before)
        // Minimise, pressed as a screen reader presses it: the press reaches the window's own minimise, which the
        // window menu reaches too (the test below). That it minimises a drawn window is held in the demo's own
        // process (`aDrawnFrameMinimisesItsWindow`).
        let told = try #require(host.surface.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(told.first { $0.accessibilityLabel() == "Minimise" }?.accessibilityPerformPress() == true)
        // Close asks the window first.
        press(three[2], in: host.surface)
        #expect(closed == 0)
        refuses.value = false
        press(three[2], in: host.surface)
        #expect(closed == 1)
    }

    @Test func aButtonIsOffWhereTheSystemsIs() throws {
        // Mullion resizes a drawn window itself, one worked by the test driver too: it can be zoomed.
        let driven = host(driven: true)
        #expect(try buttons(driven).map(\.isOff) == [false, false, false])
        let host = host()
        #expect(try buttons(host).map(\.isOff) == [false, false, false])
        // No window is minimised in full screen; the green button takes it out of full screen there.
        host.windowDidEnterFullScreen(Notification(name: NSWindow.didEnterFullScreenNotification))
        #expect(try buttons(host).map(\.isOff) == [true, false, false])
        host.windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification))
        #expect(try buttons(host).map(\.isOff) == [false, false, false])
        // A drawn window goes to full screen as a titled one does.
        #expect(host.window.collectionBehavior.contains(.fullScreenPrimary))
    }

    // SPEC 23, "Out of sight": "The Mac stays free to use meanwhile." Full screen would take a Space of the screen,
    // so a driven window does not go there, in either frame.
    @Test func aDrivenWindowDoesNotGoToFullScreen() {
        let full = NSMenuItem(title: "", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
        for theme in ["drawn-dark", "dark"] {
            look.choose(.pinned(theme))
            let behaviour = host(driven: true).window.collectionBehavior
            #expect(behaviour.contains(.fullScreenNone) && !behaviour.contains(.fullScreenPrimary), "\(theme)")
            #expect(!host(driven: true).window.validateUserInterfaceItem(full), "\(theme)")
        }
    }

    // SPEC 4: the `system` frame "gives moving, resizing, full screen, minimise and tiling", and a `drawn` window
    // gives "the same keys and the same menu commands: … minimise, zoom, full screen, tiling". A person's main
    // window goes to full screen in both frames, also after a theme of the other frame, and the command says so.
    // A tool window "floats above the app's other windows": it does not go to full screen itself, it is shown
    // with the window that does (NSWindow.h, `FullScreenAuxiliary`), and its off line names no test driver.
    // Full screen itself is not entered: it would take a Space of the screen. So this holds the bits and the off
    // line, not the floating over a full-screen window, which a person has to look at.
    @Test func aPersonsMainWindowGoesToFullScreenInBothFramesAndAToolWindowIsShownWithIt() throws {
        let book = CommandBook { [] }
        let command = try #require(book.all.first { $0.id == Standard.fullScreen })
        func opened(_ kind: Window.Kind) -> WindowHost {
            WindowHost(
                Window("w", width: 400, height: 300, kind: kind) { Button("in the window") {} }, look: look,
                undo: .builtIn, driven: false, kept: nil
            ) { $0.commands = book }
        }
        for theme in ["dark", "drawn-dark"] {
            look.choose(.pinned(theme))
            let main = opened(.main)
            #expect(main.window.collectionBehavior.contains(.fullScreenPrimary), "\(theme)")
            #expect(book.allows(command, on: main.surface), "\(theme)")
            // Worn in the other frame, it keeps what it gives the system.
            look.choose(.pinned(theme == "dark" ? "drawn-dark" : "dark"))
            #expect(main.window.hasDrawnFrame == (theme == "dark"), "\(theme)")
            #expect(book.allows(command, on: main.surface), "\(theme)")
            look.choose(.pinned(theme))
            let tool = opened(.tool)
            let behaviour = tool.window.collectionBehavior
            #expect(behaviour.contains(.fullScreenAuxiliary) && !behaviour.contains(.fullScreenPrimary), "\(theme)")
            #expect(!book.allows(command, on: tool.surface), "\(theme)")
            #expect(command.offHintIn?(tool.surface) == Words.fullScreenOffInTool, "\(theme)")
        }
    }

    // SPEC 4: a tool window "has the same title bar", and a drawn window zooms as one of the system's frame
    // does. The system zooms a tool window of its frame; it does nothing for one without the title bar
    // (measured in the test process), so Mullion zooms that one, to the screen's room and back.
    @Test func aToolWindowIsZoomedInBothFrames() throws {
        let zoom = NSMenuItem(title: "", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        for theme in ["dark", "drawn-dark"] {
            look.choose(.pinned(theme))
            let tool = host(Window("palette", width: 300, height: 200, kind: .tool) { Button("in the window") {} })
            tool.show(driven: true)
            defer { tool.window.close() }
            #expect(tool.window.validateUserInterfaceItem(zoom), "\(theme)")
            let before = tool.window.frame
            tool.window.performZoom(nil)
            #expect(tool.window.frame != before, "\(theme)")
            tool.window.performZoom(nil)
            #expect(tool.window.frame == before, "\(theme)")
        }
    }

    // SPEC 4: a drawn window "must do everything a `system` window does": one that does not fill the screen's room
    // zooms to it, also after it was zoomed and made smaller, and the size it had is the one it goes back to.
    @Test(arguments: [true, false]) func aZoomedWindowMadeSmallerZoomsAgainAndComesBackToThatSize(driven: Bool) throws {
        let host = host(driven: driven)
        host.show(driven: true)
        defer { host.window.close() }
        let window = host.window
        let room = try #require(window.screen?.visibleFrame)
        for smaller in [window.frame, CGRect(x: 100, y: 200, width: 900, height: 600)] {
            window.setFrame(smaller, display: false)
            window.performZoom(nil)
            #expect(window.frame == room, "from \(smaller)")
            window.performZoom(nil)
            #expect(window.frame == smaller)
            window.performZoom(nil)
            #expect(window.frame == room, "from \(smaller) again")
        }
    }

    // SPEC 4, "zoom": a drawn window that fills the screen from its start, kept so between runs or made so large by
    // the app, has no size to go back to. It zooms to the size the app gives it, in the middle of the screen, and at
    // most to 20 points less than the screen's room, as the system zooms one of its frame; and back.
    @Test(arguments: [true, false]) func aWindowThatFillsTheScreenFromItsStartZooms(driven: Bool) throws {
        let room = try #require(NSScreen.main).visibleFrame
        let huge = CGSize(width: room.width - 20, height: room.height - 20)
        let own = CGSize(width: 400, height: 300)
        for (window, kept, size) in [
            (Window("w", width: 400, height: 300) { Button("in the window") {} }, room, own),
            (Window("w", width: 9000, height: 9000) { Button("in the window") {} }, CGRect?.none, huge),
        ] {
            let host = host(window, driven: driven, kept: kept)
            host.show(driven: true)
            defer { host.window.close() }
            try #require(host.window.frame == room)
            host.window.performZoom(nil)
            let small = host.window.frame
            #expect(small.size == size && room.contains(small))
            #expect(abs(small.midX - room.midX) <= 1 && abs(small.midY - room.midY) <= 1, "\(small)")
            host.window.performZoom(nil)
            #expect(host.window.frame == room)
            host.window.performZoom(nil)
            #expect(host.window.frame == small)
        }
    }

    // SPEC 4: "What command search adds to a low window while it is open is not the window's size". Zoomed while the
    // search is open, a window that fills the screen from its start goes to its own first size, and has it when the
    // search closes.
    @Test func aWindowThatFillsTheScreenFromItsStartZoomsToItsOwnSizeWhileTheSearchIsOpen() throws {
        let room = try #require(NSScreen.main).visibleFrame
        func filled() -> WindowHost {
            let host = WindowHost(
                Window("w", width: 300, height: 80) { Button("in the window") {} }, look: look, undo: .builtIn,
                driven: true, kept: room
            ) { $0.commands = CommandBook { [] } }
            host.show(driven: true)
            return host
        }
        let (plain, searched) = (filled(), filled())
        defer { for host in [plain, searched] { host.window.close() } }
        plain.window.performZoom(nil)
        let (window, surface) = (searched.window, searched.surface)
        try #require(window.frame == room)
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        window.performZoom(nil)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame.height > plain.window.frame.height, "the window does not hold the search")
        #expect(searched.askedFrame == plain.window.frame)
        surface.closeOverlay()
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame == plain.window.frame)
    }

    // SPEC 4: a window is "never under its content's smallest size", also one zoomed back to the size it had before
    // the text was made larger.
    @Test func aZoomBackHoldsWhatALargerTextNeeds() throws {
        let host = host(Window("w") { Button("in the window") {} }, driven: true)
        host.show(driven: true)
        defer { host.window.close() }
        host.resize(to: CGSize(width: 1, height: 1))
        let small = host.window.frame.size
        host.window.performZoom(nil)
        look.setTextStep(look.theme.textSteps.indices.last)
        host.surface.layoutSubtreeIfNeeded()
        host.window.performZoom(nil)
        let least = host.surface.request(room: host.window.frame.width).least
        #expect(least.height > small.height)
        #expect(host.window.frame.width >= least.width && host.window.frame.height >= least.height)
    }

    // SPEC 13, Motion: "With the system's "reduce motion" on: nothing slides, fades or blinks. States still change,
    // at once." A drawn window that a person zooms has its new frame at once then, and slides there without it: the
    // system tells a frame it slides to as the start of a live resize. The system's setting is answered for here,
    // so the test is the same on every Mac.
    @Test(arguments: [true, false]) func aZoomSlidesOnlyWhileMotionIsAllowed(reduced: Bool) throws {
        let getter = #selector(getter: NSWorkspace.accessibilityDisplayShouldReduceMotion)
        let method = try #require(class_getInstanceMethod(type(of: NSWorkspace.shared), getter))
        let answer: @convention(block) (AnyObject) -> Bool = { _ in reduced }
        let before = method_setImplementation(method, imp_implementationWithBlock(answer))
        defer { method_setImplementation(method, before) }
        let host = host()
        host.show(driven: true)
        defer { host.window.close() }
        let start = host.window.frame
        let room = try #require(host.window.screen?.visibleFrame)
        for end in [room, start] {
            var slides = 0
            let watch = NotificationCenter.default.addObserver(
                forName: NSWindow.willStartLiveResizeNotification, object: host.window, queue: nil
            ) { _ in MainActor.assumeIsolated { slides += 1 } }
            host.window.performZoom(nil)
            NotificationCenter.default.removeObserver(watch)
            #expect(host.window.frame == end)
            #expect(slides == (reduced ? 0 : 1))
        }
    }

    @Test func theButtonsShowTheStatesOfABareButtonAndCloseTurnsBad() throws {
        let host = host()
        let three = try buttons(host)
        let scale = Painter.pictureScale
        func corner(_ node: Node) throws -> (inside: [UInt8], edge: [UInt8]) {
            let image = try #require(host.surface.picture())
            let shot = try #require(Picture(image))
            let box = node.onSurface(CGRect(origin: .zero, size: node.frame.size))
            let inside = shot.pixel(Int((box.minX + 3) * scale), Int((box.minY + 3) * scale))
            let edge = shot.pixel(Int(box.minX * scale), Int((box.minY + 3) * scale))
            return (inside, edge)
        }
        // At rest the button is the bar; under the pointer it is tinted, held it is the track.
        let rest = try corner(three[0])
        #expect(rest.inside == bytes(.card) && rest.edge == bytes(.card))
        host.surface.pointerMoved(to: three[0].onSurface(CGPoint(x: 12, y: 12)))
        #expect(try corner(three[0]).inside != rest.inside)
        #expect(try corner(three[0]).edge == bytes(.ink))
        host.surface.pointerDown(at: three[0].onSurface(CGPoint(x: 12, y: 12)))
        #expect(try corner(three[0]).inside == bytes(.track))
        host.surface.pointerMoved(to: three[2].onSurface(CGPoint(x: 12, y: 12)))
        host.surface.pointerUp(at: CGPoint(x: 200, y: 150))
        host.surface.pointerMoved(to: three[2].onSurface(CGPoint(x: 12, y: 12)))
        #expect(try corner(three[2]).edge == bytes(.bad))
    }

    // "Resize from every edge and corner." The system resizes only a window whose frame it draws; Mullion
    // resizes a drawn one from a press within `space.2` (4) of an edge, or `space.6` (12) of a corner along it.
    @Test func eachEdgeAndCornerResizesADrawnWindow() throws {
        let host = host()
        let (window, surface) = (host.window, host.surface)
        let start = CGRect(x: 200, y: 200, width: 400, height: 300)
        // On the screen, which counts up from the bottom: a pull right and down by 30 and 20 points.
        let pull = CGPoint(x: 30, y: -20)
        let cases: [(at: CGPoint, edges: FrameEdges, frame: CGRect)] = [
            (CGPoint(x: 1, y: 150), .left, CGRect(x: 230, y: 200, width: 370, height: 300)),
            (CGPoint(x: 398, y: 150), .right, CGRect(x: 200, y: 200, width: 430, height: 300)),
            (CGPoint(x: 200, y: 1), .top, CGRect(x: 200, y: 200, width: 400, height: 280)),
            (CGPoint(x: 200, y: 298), .bottom, CGRect(x: 200, y: 180, width: 400, height: 320)),
            (CGPoint(x: 10, y: 2), [.top, .left], CGRect(x: 230, y: 200, width: 370, height: 280)),
            (CGPoint(x: 398, y: 10), [.top, .right], CGRect(x: 200, y: 200, width: 430, height: 280)),
            (CGPoint(x: 2, y: 290), [.bottom, .left], CGRect(x: 230, y: 180, width: 370, height: 320)),
            (CGPoint(x: 390, y: 298), [.bottom, .right], CGRect(x: 200, y: 180, width: 430, height: 320)),
        ]
        for (at, edges, frame) in cases {
            window.setFrame(start, display: false)
            surface.pointerMoved(to: at)
            #expect(surface.shown == .frame(edges), "\(edges)")
            let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
            surface.pointerDown(at: at)
            // In two steps: each point is where the pointer is in the window as it is then.
            for step in [0.5, 1.0] {
                let to = CGPoint(x: from.x + pull.x * step, y: from.y + pull.y * step)
                surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
            }
            surface.pointerUp(at: .zero)
            #expect(window.frame == frame, "\(edges)")
        }
        // Never under the content's smallest size: the edge that is not held stays.
        window.setFrame(start, display: false)
        let from = window.convertPoint(toScreen: surface.convert(CGPoint(x: 1, y: 150), to: nil))
        surface.pointerDown(at: CGPoint(x: 1, y: 150))
        let far = CGPoint(x: from.x + 1000, y: from.y)
        surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: far), from: nil))
        surface.pointerUp(at: .zero)
        #expect(window.frame.width == window.contentMinSize.width && window.frame.maxX == start.maxX)
        // `space.2` is 4 points and `space.6` is 12: just inside each reach, and just outside.
        window.setFrame(start, display: false)
        #expect(surface.frameEdges(at: CGPoint(x: 3.5, y: 150)) == .left)
        #expect(surface.frameEdges(at: CGPoint(x: 4.5, y: 150)).isEmpty)
        #expect(surface.frameEdges(at: CGPoint(x: 11.5, y: 1)) == [.top, .left])
        #expect(surface.frameEdges(at: CGPoint(x: 12.5, y: 1)) == .top)
        // Away from the edges a press is the window's own, and the pointer is an arrow.
        window.setFrame(start, display: false)
        surface.pointerMoved(to: CGPoint(x: 200, y: 150))
        #expect(surface.shown == .arrow)
        #expect(surface.frameEdges(at: CGPoint(x: 200, y: 150)).isEmpty)
        // A window of the system's frame is resized by the system; a driven one of the drawn frame by Mullion.
        look.choose(.pinned("dark"))
        #expect(surface.frameEdges(at: CGPoint(x: 1, y: 150)).isEmpty)
        look.choose(.pinned("drawn-dark"))
        #expect(self.host(driven: true).surface.frameEdges(at: CGPoint(x: 1, y: 150)) == .left)
    }

    // SPEC 4: resized "never under the content's smallest size nor over the screen's room". An edge pulled past
    // the edge of the screen's visible frame stops there, as the system keeps a window's top under the menu bar,
    // and the edges not held stay.
    @Test func anEdgePulledPastTheScreenStopsAtItsVisibleEdge() throws {
        let host = host()
        let (window, surface) = (host.window, host.surface)
        let room = try #require(window.screen ?? NSScreen.main).visibleFrame
        let start = CGRect(x: room.minX + 100, y: room.minY + 100, width: 400, height: 300)
        let far = 3000.0
        let cases: [(at: CGPoint, pull: CGPoint, frame: CGRect)] = [
            (
                CGPoint(x: 1, y: 150), CGPoint(x: -far, y: 0),
                CGRect(x: room.minX, y: start.minY, width: 500, height: 300)
            ),
            (
                CGPoint(x: 398, y: 150), CGPoint(x: far, y: 0),
                CGRect(x: start.minX, y: start.minY, width: room.maxX - start.minX, height: 300)
            ),
            (
                CGPoint(x: 200, y: 1), CGPoint(x: 0, y: far),
                CGRect(x: start.minX, y: start.minY, width: 400, height: room.maxY - start.minY)
            ),
            (
                CGPoint(x: 200, y: 298), CGPoint(x: 0, y: -far),
                CGRect(x: start.minX, y: room.minY, width: 400, height: 400)
            ),
            (
                CGPoint(x: 10, y: 2), CGPoint(x: -far, y: far),
                CGRect(x: room.minX, y: start.minY, width: 500, height: room.maxY - start.minY)
            ),
            (
                CGPoint(x: 398, y: 10), CGPoint(x: far, y: far),
                CGRect(x: start.minX, y: start.minY, width: room.maxX - start.minX, height: room.maxY - start.minY)
            ),
            (
                CGPoint(x: 2, y: 290), CGPoint(x: -far, y: -far),
                CGRect(x: room.minX, y: room.minY, width: 500, height: 400)
            ),
            (
                CGPoint(x: 390, y: 298), CGPoint(x: far, y: -far),
                CGRect(x: start.minX, y: room.minY, width: room.maxX - start.minX, height: 400)
            ),
        ]
        for (at, pull, frame) in cases {
            window.setFrame(start, display: false)
            let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
            surface.pointerDown(at: at)
            let to = CGPoint(x: from.x + pull.x, y: from.y + pull.y)
            surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
            surface.pointerUp(at: .zero)
            #expect(window.frame == frame, "\(at)")
            #expect(room.contains(window.frame), "\(at)")
        }
        // An edge that lay past the screen's edge already is not pulled in by a pull of its own.
        let out = CGRect(x: room.maxX - 300, y: start.minY, width: 400, height: 300)
        window.setFrame(out, display: false)
        let from = window.convertPoint(toScreen: surface.convert(CGPoint(x: 398, y: 150), to: nil))
        surface.pointerDown(at: CGPoint(x: 398, y: 150))
        let to = CGPoint(x: from.x + 20, y: from.y)
        surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
        surface.pointerUp(at: .zero)
        #expect(window.frame == out)
        // Zoom, which Mullion does for a driven window, fills the screen's visible frame, no more.
        let driven = self.host(driven: true)
        driven.show(driven: true)
        defer { driven.window.close() }
        driven.window.performZoom(nil)
        #expect(driven.window.frame == (driven.window.screen ?? NSScreen.main)?.visibleFrame)
    }

    // The test driver's `size`: "The window keeps its smallest size and stays inside its screen", in both frames:
    // one of the system's frame with its title bar inside too.
    @Test(arguments: ["dark", "drawn-dark"]) func aSizeLargerThanTheScreenKeepsTheWindowInsideIt(theme: String) throws {
        look.choose(.pinned(theme))
        let host = host(driven: true)
        let window = host.window
        let room = try #require(window.screen ?? NSScreen.main).visibleFrame
        host.resize(to: CGSize(width: 100_000, height: 100_000))
        #expect(room.contains(window.frame), "\(window.frame) \(room)")
        // A window near the screen's far corner, made larger than the room left there, moves in.
        window.setFrameOrigin(CGPoint(x: room.maxX - 300, y: room.minY + 10))
        host.resize(to: CGSize(width: 600, height: 500))
        #expect(host.surface.bounds.size == CGSize(width: 600, height: 500))
        #expect(room.contains(window.frame), "\(window.frame) \(room)")
        host.resize(to: CGSize(width: 400, height: room.height + 30))
        #expect(room.contains(window.frame), "\(window.frame) \(room)")
    }

    // SPEC 5: the smallest height is that of the width the window gets. A drawn window pulled narrower by its
    // right edge is held, while the pull lasts, as tall as its wrapped text needs at the new width, and its top
    // stays where it was (the smallest height the system is told is that of the widest window, so it may be lower).
    @Test func aDrawnWindowPulledNarrowerIsHeldAsTallAsItsTextNeeds() throws {
        let words = Array(repeating: "one two three four five six seven eight", count: 8).joined(separator: " ")
        let host = host(Window("w", width: 400) { Text(words, lines: .wrap).width(.fill).smallest(width: 200) })
        let (window, surface) = (host.window, host.surface)
        func least(_ width: Double) -> Double { surface.request(room: width).least.height.rounded(.up) }
        let start = CGRect(x: 200, y: 200, width: 400, height: least(400))
        window.setFrame(start, display: false)
        let at = CGPoint(x: 398, y: 100)
        let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
        surface.pointerDown(at: at)
        let to = CGPoint(x: from.x - 150, y: from.y)
        surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
        surface.pointerUp(at: .zero)
        #expect(least(250) > least(400))
        #expect(window.frame == CGRect(x: 200, y: start.maxY - least(250), width: 250, height: least(250)))
    }

    // SPEC 4: the edge "stops there, so the title bar stays below the menu bar": also where the narrower width needs
    // more height, which then goes the other way.
    @Test func aPullThatWrapsTextAtTheScreensEdgeStaysInsideTheScreen() throws {
        let words = Array(repeating: "one two three four five six seven eight", count: 8).joined(separator: " ")
        let host = host(Window("w", width: 400) { Text(words, lines: .wrap).width(.fill).smallest(width: 200) })
        let (window, surface) = (host.window, host.surface)
        let room = try #require(window.screen ?? NSScreen.main).visibleFrame
        func least(_ width: Double) -> Double { surface.request(room: width).least.height.rounded(.up) }
        let (low, high) = (least(400), least(250))
        #expect(high > low)
        func pulled(from start: CGRect, at: CGPoint) -> CGRect {
            window.setFrame(start, display: false)
            let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
            surface.pointerDown(at: at)
            let to = CGPoint(x: from.x - 150, y: from.y)
            surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
            surface.pointerUp(at: .zero)
            return window.frame
        }
        let (corner, side) = (CGPoint(x: 398, y: 2), CGPoint(x: 398, y: 100))
        let top = CGRect(x: 200, y: room.maxY - low, width: 400, height: low)
        #expect(pulled(from: top, at: corner) == CGRect(x: 200, y: room.maxY - high, width: 250, height: high))
        let bottom = CGRect(x: 200, y: room.minY, width: 400, height: low)
        #expect(pulled(from: bottom, at: side) == CGRect(x: 200, y: room.minY, width: 250, height: high))
        // One that lay past the screen's edge already is not pulled in.
        let past = CGRect(x: 200, y: room.minY - 50, width: 400, height: low)
        #expect(pulled(from: past, at: side) == CGRect(x: 200, y: room.minY - 50, width: 250, height: high))
    }

    // SPEC 4: "Mullion resizes it from every edge and corner: a press within `space.2` of an edge". CONTROLS,
    // Command search, as built: "When the search closes, the window has the size and place it was last given by
    // anyone but the search". A press on the free band of a drawn window's edge while command search is open
    // resizes the window, as the system's frame does, and the search stays open.
    @Test func anEdgePressWhileCommandSearchIsOpenResizesAndLeavesItOpen() throws {
        let host = WindowHost(
            Window("w", width: 400, height: 300) { Button("in the window") {} }, look: look, undo: .builtIn,
            driven: true, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.surface.drawNow()
        let (window, surface) = (host.window, host.surface)
        let start = CGRect(x: 200, y: 200, width: 400, height: 300)
        window.setFrame(start, display: false)
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
        let search = try #require(surface.overlay as? CommandSearchNode)
        let at = CGPoint(x: 399, y: 150)
        #expect(!search.frame.contains(at) && surface.frameEdges(at: at) == .right)
        let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
        surface.pointerDown(at: at)
        let to = CGPoint(x: from.x + 50, y: from.y)
        surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
        surface.pointerUp(at: .zero)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame == CGRect(x: 200, y: 200, width: 450, height: 300))
        #expect(surface.overlay === search, "the search closed")
    }

    // CONTROLS, Command search, as built: a low window the search grew has, when the search closes, "the size and
    // place it was last given by anyone but the search". "Zoom" chosen there zooms the window, and the zoom stays;
    // the size it comes back to is the one it had before the search grew it.
    @Test func zoomChosenInCommandSearchThatGrewTheWindowStaysAndComesBackToTheSizeBefore() throws {
        let host = WindowHost(
            Window("w") { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        let (window, surface) = (host.window, host.surface)
        host.resize(to: CGSize(width: 1, height: 1))
        surface.layoutSubtreeIfNeeded()
        let before = window.frame
        surface.openSearch()
        try #require(surface.editor).insertText("zoom", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame.height > before.height, "the search did not grow the window")
        #expect(surface.keyPressed(.return))
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay == nil && window.frame == window.screen?.visibleFrame, "window at \(window.frame)")
        window.performZoom(nil)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame == before, "zoomed back to \(window.frame), not \(before)")
    }

    /// A driven window of a drawn frame at 200, 200, 400 × 300, with two commands, one in a submenu.
    private func hostWithCommands(@Parts _ parts: () -> [any Part]) -> WindowHost {
        let host = WindowHost(
            Window("w", width: 400, height: 300, parts), look: look, undo: .builtIn, driven: true, kept: nil
        ) {
            $0.commands = CommandBook {
                [Command("a.one", name: "One") {}, Command("a.two", name: "Two") {}]
            }
        }
        host.surface.drawNow()
        host.window.setFrame(CGRect(x: 200, y: 200, width: 400, height: 300), display: false)
        host.surface.layoutSubtreeIfNeeded()
        return host
    }

    /// Pulls the right edge 50 points out, from half way down it.
    private func pullTheRightEdge(of host: WindowHost) {
        let (window, surface) = (host.window, host.surface)
        let at = CGPoint(x: surface.bounds.width - 1, y: 150)
        #expect(surface.frameEdges(at: at) == .right && surface.overlay?.frame.contains(at) != true)
        let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
        surface.pointerDown(at: at)
        let to = CGPoint(x: from.x + 50, y: from.y)
        surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
        surface.pointerUp(at: .zero)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame == CGRect(x: 200, y: 200, width: 450, height: 300))
    }

    // CONTROLS, Menu: a menu "closes on a click outside". SPEC 4: a drawn window resizes "from every edge and
    // corner". A press on the edge's band is a press outside the menu: it closes the menu, its submenu with it,
    // and resizes in the same press.
    @Test func anEdgePressClosesAnOpenMenuAndItsSubmenuAndResizes() throws {
        let host = hostWithCommands { Text("a clip").menu(Menu(["a.one", .submenu("More", ["a.two"])])) }
        let surface = host.surface
        // The first text after the title bar's.
        let after = surface.root?.children.dropFirst()
        let text = try #require(after?.lazy.compactMap { find(TextNode.self, in: $0) }.first)
        surface.menuAsked(at: text.onSurface(CGPoint(x: text.frame.width / 2, y: text.frame.height / 2)))
        surface.keyPressed(Key("m"))
        surface.keyPressed(.right)
        surface.layoutSubtreeIfNeeded()
        #expect((surface.overlay as? MenuStack)?.menus.count == 2)
        pullTheRightEdge(of: host)
        #expect(surface.overlay == nil, "the menu stayed open")
        #expect(!surface.layersOver.contains("menu"))
    }

    // The same for a select's menu, which keeps its old selection, as escape keeps it.
    @Test func anEdgePressClosesASelectsMenuKeepsItsSelectionAndResizes() throws {
        let selected = Value(1)
        let host = hostWithCommands { Select("Case", options: ["one", "two", "three"], selected: selected) }
        let surface = host.surface
        let select = try #require(find(SelectNode.self, in: surface.root))
        surface.focus(select)
        surface.keyPressed(.space)
        surface.keyPressed(.down)
        surface.layoutSubtreeIfNeeded()
        #expect(surface.overlay is MenuNode)
        pullTheRightEdge(of: host)
        #expect(surface.overlay == nil, "the menu stayed open")
        #expect(selected.value == 1)
    }

    // CONTROLS, Dialog: it closes by its choice, "escape is the safe choice". An edge press resizes the window and
    // the dialog stays open with the keyboard in it, as with the system's frame, whose edge press never reaches
    // the window.
    @Test func anEdgePressWhileADialogIsOpenResizesAndLeavesItOpen() throws {
        let shown = Value(false)
        let host = hostWithCommands {
            Button("behind") {}
            Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
        }
        let surface = host.surface
        surface.answer { shown.value = true }
        surface.layoutSubtreeIfNeeded()
        let dialog = try #require(surface.overlay as? DialogNode)
        #expect(surface.focused?.isInside(dialog) == true)
        pullTheRightEdge(of: host)
        #expect(surface.overlay === dialog && shown.value)
        #expect(surface.focused?.isInside(dialog) == true)
    }

    // A part within `space.2` of an edge keeps its press. Close's top right corner is 3 points under the top edge and
    // 8 from the right one, inside the corner's reach.
    @Test func aPressAtTheTopRightCornerOfCloseClosesTheWindow() throws {
        let host = host()
        var closed = 0
        host.closed = { _ in closed += 1 }
        host.show(driven: true)
        let close = try #require(try buttons(host).last)
        let corner = close.onSurface(CGPoint(x: close.frame.width - 0.5, y: 0.5))
        #expect(corner.y < 4 && corner.x >= 388, "\(corner)")
        let before = host.window.frame
        host.surface.pointerMoved(to: corner)
        #expect(host.surface.shown == .arrow)
        host.surface.pointerDown(at: corner)
        host.surface.pointerUp(at: corner)
        #expect(closed == 1)
        #expect(host.window.frame == before)
    }

    // "The same keys and the same menu commands": the window menu's lines and ⌘W, which the menu bar sends to
    // the window that has the keyboard, act on a drawn window as on one of the system's frame. The lines the
    // system adds itself (full screen and the tiling of "Move & Resize") are its own: what they send is the
    // window's, and macOS 27 gave a window without the title bar each of them.
    @Test func theWindowMenuAndCloseWindowWorkADrawnWindow() throws {
        let book = CommandBook { [] }
        let menus = Menus(book: book, appName: "Hello")
        let lines = try #require(menus.windowMenu).items
        func send(_ title: String, to window: NSWindow) throws {
            let line = try #require(lines.first { $0.title == title })
            let action = try #require(line.action)
            #expect(NSApplication.shared.sendAction(action, to: window, from: line))
        }
        let host = host()
        host.show(driven: true)
        let before = host.window.frame
        try send("Zoom", to: host.window)
        #expect(host.window.frame != before)
        // Tiling is the system's: its lines are added to the window menu only as the menu opens, and no test sees them
        // tile a drawn window. What the window gives the system for it (NSWindow.h: "any
        // window" takes part in full screen tiling "as long as it meets certain requirements, such as being resizable
        // and not a panel or sheet"): it can be resized, it is no panel, it does not refuse a tile, and it goes to
        // full screen.
        #expect(host.window.styleMask.contains(.resizable) && !(host.window is NSPanel))
        let behaviour = host.window.collectionBehavior
        #expect(behaviour.contains(.fullScreenPrimary) && !behaviour.contains(.fullScreenDisallowsTiling))
        // Minimise is offered, and taken: the window's own minimise does it (see above).
        let minimise = try #require(lines.first { $0.title == "Minimise" })
        #expect(host.window.validateMenuItem(minimise))
        try send("Minimise", to: host.window)
        // ⌘W runs "close window", down the chain of the window it is asked in.
        let closing = WindowHost(
            Window("w") { Button("in the window") {} }, look: look, undo: .builtIn, driven: false, kept: nil
        ) {
            $0.commands = book
        }
        var closed = 0
        closing.closed = { _ in closed += 1 }
        closing.show(driven: true)
        let asked = NSMenuItem(title: "", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "")
        #expect(closing.window.validateUserInterfaceItem(asked))
        #expect(book.run(Standard.close, on: closing.surface))
        #expect(closed == 1)
        // Full screen is offered to it as to a titled window.
        let full = NSMenuItem(title: "", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
        #expect(host.window.validateUserInterfaceItem(full))
    }

    // The window menu lists "the open windows". The system lists a main window of its frame and no tool window, and
    // so it is with a drawn one, also once the bar is filled again and the system is handed a new menu.
    @Test func theWindowMenuListsADrawnWindowAsOneOfTheSystemsFrame() {
        let application = NSApplication.shared
        let old = (application.mainMenu, application.windowsMenu)
        defer { (application.mainMenu, application.windowsMenu) = old }
        // As the program does it: the bar first. A started app without a bar does not take a window menu.
        func giveMenu() {
            let bar = NSMenu()
            let item = NSMenuItem()
            item.submenu = NSMenu()
            bar.addItem(item)
            application.mainMenu = bar
            application.windowsMenu = item.submenu
        }
        for theme in ["dark", "drawn-dark"] {
            look.choose(.pinned(theme))
            giveMenu()
            let title = UUID().uuidString
            let main = host(Window("\(title) main") { Button("in the window") {} })
            let tool = host(Window("\(title) tool", kind: .tool) { Button("in the window") {} })
            let hosts = [main, tool]
            for host in hosts { host.show(driven: true) }
            defer { for host in hosts { host.window.close() } }
            for _ in 0..<2 {
                let listed = application.windowsMenu?.items.map(\.title).filter { $0.hasPrefix(title) }
                #expect(listed == ["\(title) main"], "\(theme)")
                giveMenu()
            }
        }
    }

    // `remember` and the window's sizes hold as for `system`: the same place and size, the same smallest size,
    // also when the theme changes the frame while the window is open.
    @Test func aDrawnFrameKeepsThePlaceAndSizeOfTheSystemsFrame() throws {
        let kept = CGRect(x: 120, y: 140, width: 500, height: 320)
        let drawn = host(kept: kept)
        look.choose(.pinned("dark"))
        let system = host(kept: kept)
        #expect(system.window.styleMask.contains(.titled))
        #expect(drawn.window.frame == system.window.frame)
        #expect(drawn.window.contentMinSize == system.window.contentMinSize)
        #expect(drawn.surface.bounds == system.surface.bounds)
        // The theme switches the frame of every open window, which keeps its place and size.
        #expect(!drawn.window.hasDrawnFrame)
        #expect(try buttons(drawn).isEmpty)
        look.choose(.pinned("drawn-light"))
        #expect(system.window.hasDrawnFrame && system.window.frame == kept)
        #expect(try buttons(system).map(\.kind) == [.minimise, .zoom, .close])
        #expect(system.window.standardWindowButton(.closeButton) == nil)
    }

    /// A key press as the system hands it to the window, which gives it to what has the keyboard.
    private func send(_ letters: String, _ code: Int, held: NSEvent.ModifierFlags = [], to host: WindowHost) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: held,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: host.window.windowNumber, context: nil,
                characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: UInt16(code)))
        host.window.sendEvent(event)
        host.surface.layoutSubtreeIfNeeded()
    }

    // SPEC 8: "Everything here works from the keyboard". SPEC 4: a theme may change the frame of a window that is
    // open. What had the keyboard has it after that too: a control, a field with its cursor, an open menu, a dialog.
    // (The system hands it to the window itself as the title bar comes or goes.)
    @Test(arguments: [Window.Kind.main, .tool], [true, false]) func anotherFrameLeavesTheKeyboardWhereItWas(
        kind: Window.Kind, driven: Bool
    ) throws {
        let (text, picked, shown, pressed) = (Value("hello there"), Value(1), Value(false), Value(0))
        look.choose(.pinned("dark"))
        let host = host(
            Window("w", width: 400, height: 300, kind: kind) {
                Button("Ask") { shown.value = true }
                Button("Count") { pressed.value += 1 }
                TextField("Name", text: text)
                Select("Size", options: ["one", "two", "three"], selected: picked)
                Dialog("Delete?", body: "It goes.", safe: "Keep", act: "Delete", shown: shown) {}
            }, driven: driven)
        host.show(driven: true)
        defer { host.window.close() }
        let (surface, window) = (host.surface, host.window)
        surface.layoutSubtreeIfNeeded()
        func buttons(_ node: Node) -> [ButtonNode] {
            [node as? ButtonNode].compactMap(\.self) + node.children.flatMap(buttons)
        }
        let ask = try #require(surface.root.map(buttons)?.first)
        func change() {
            look.choose(.pinned(window.hasDrawnFrame ? "dark" : "drawn-dark"))
            surface.layoutSubtreeIfNeeded()
        }
        // Each both ways, from the one frame and from the other.
        for _ in 0..<2 {
            text.value = "hello there"
            surface.focus(ask)
            change()
            #expect(window.firstResponder === surface)
            try send("\t", 48, to: host)
            let before = pressed.value
            try send(" ", 49, to: host)
            #expect(pressed.value == before + 1)
            // Typed in: the cursor stays, and what is typed goes on there.
            try send("\t", 48, to: host)
            surface.editor?.setSelectedRange(NSRange(location: 5, length: 0))
            change()
            #expect(surface.editor != nil && window.firstResponder === surface.editor)
            #expect(surface.editor?.selectedRange() == NSRange(location: 5, length: 0))
            try send("x", 7, to: host)
            #expect(surface.editor?.string == "hellox there")
            // An open menu.
            try send("\t", 48, to: host)
            try send(" ", 49, to: host)
            #expect(surface.overlay != nil)
            change()
            try send("\u{1B}", 53, to: host)
            #expect(surface.overlay == nil, "escape did not close the menu")
            // A dialog.
            surface.focus(ask)
            try send(" ", 49, to: host)
            #expect(surface.overlay is DialogNode)
            change()
            try send("\u{1B}", 53, to: host)
            #expect(surface.overlay == nil && !shown.value, "escape did not answer the dialog")
        }
    }

    // SPEC 4: a window is "never larger than the screen it is on", and one that fills the screen from its start zooms
    // "to the size the app gives it". One kept when the screen had more room, as with the Dock hidden, starts inside
    // the room there is now, and so does one of the screen's size that was kept at another place.
    @Test(arguments: [true, false]) func aWindowKeptAsLargeAsTheScreenStartsInsideItAndZooms(driven: Bool) throws {
        let screen = try #require(NSScreen.main)
        let (room, full) = (screen.visibleFrame, screen.frame)
        for kept in [
            CGRect(x: full.minX, y: full.minY, width: room.width, height: room.height + 60),
            CGRect(x: -500, y: -500, width: 5000, height: 5000), room.offsetBy(dx: 0, dy: -60),
        ] {
            let host = host(driven: driven, kept: kept)
            host.show(driven: true)
            defer { host.window.close() }
            #expect(host.window.frame == room, "kept \(kept)")
            host.window.performZoom(nil)
            #expect(host.window.frame.size == CGSize(width: 400, height: 300), "kept \(kept)")
        }
        // As wide as the screen alone, it keeps its height and its place up the screen; a smaller one keeps both.
        let wide = host(kept: CGRect(x: room.minX - 30, y: room.minY + 100, width: room.width + 90, height: 300))
        #expect(wide.window.frame == CGRect(x: room.minX, y: room.minY + 100, width: room.width, height: 300))
        let past = CGRect(x: room.minX - 30, y: room.minY - 20, width: 500, height: 300)
        #expect(host(kept: past).window.frame == past)
        // One of that size that was moved since goes to the room first, and then smaller.
        let moved = host(driven: driven, kept: room)
        moved.show(driven: true)
        defer { moved.window.close() }
        moved.window.setFrameOrigin(CGPoint(x: room.minX + 40, y: room.minY - 40))
        moved.window.performZoom(nil)
        #expect(moved.window.frame == room)
        moved.window.performZoom(nil)
        #expect(moved.window.frame.size == CGSize(width: 400, height: 300))
    }

    // SPEC 7: "A renamed or rebound command still does what it did", also by a key without ⌘, which the menu bar
    // offers to no window, while the field of command search is typed in too. (The demo's test minimises one so.)
    @Test func aKeyWithoutCommandRunsTheWindowsOwnCommands() throws {
        for (id, key, letters, code, held, searching) in [
            (Standard.zoom, Key("8", [.option, .shift]), "*", 28, NSEvent.ModifierFlags([.option, .shift]), false),
            (Standard.close, Key("o"), "o", 31, [], false),
            (Standard.close, Key("j", .control), "j", 38, .control, false),
            (Standard.close, .function(5), "\u{F708}", 96, .function, false),
            (Standard.close, Key("j", .control), "j", 38, .control, true),
            (Standard.close, .function(5), "\u{F708}", 96, .function, true),
        ] {
            let host = WindowHost(
                Window("w", width: 400, height: 300) { Button("in the window") {} }, look: look, undo: .builtIn,
                driven: true, kept: nil
            ) { $0.commands = CommandBook { [.standard(id, keys: [key])] } }
            var closed = false
            host.closed = { _ in closed = true }
            host.show(driven: true)
            defer { host.window.close() }
            if searching { host.surface.openSearch() }
            #expect((host.surface.editor != nil) == searching)
            let before = host.window.frame
            try send(letters, code, held: held, to: host)
            #expect(id == Standard.zoom ? host.window.frame != before : closed, "\(key.signs) \(searching)")
        }
    }

    // The title bar of a drawn frame in the four themes, with the pointer over close, against its reference picture.
    @Test(arguments: themes) func theBarOfADrawnFrameMatchesItsPicture(theme: String) throws {
        look.choose(.pinned("drawn-\(theme)"))
        let host = host(Window("hello", width: 360, note: Reading("saved 21:14")) { Text("hello, world") })
        let three = try buttons(host)
        host.surface.pointerMoved(to: three[2].onSurface(CGPoint(x: 12, y: 12)))
        let image = try #require(host.surface.picture())
        let shot = try #require(Picture(image))
        let rows = Int(30 * Painter.pictureScale)
        let bar = Picture(width: shot.width, height: rows, bytes: Array(shot.bytes[0..<(shot.width * rows * 4)]))
        try Pictures.hold(bar, against: "frame-drawn-\(theme).png")
    }
}
