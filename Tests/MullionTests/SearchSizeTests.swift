import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Command search", as built: a window keeps the size it was last given by anyone but the search, a
// person, a command, the app or the system. The search shows it as tall as it needs, and closing gives back the
// size and place it was given. What zooms, keeps or remembers the window's frame reads those.

@MainActor @Suite struct SearchSizes {
    let look: Look

    init() throws {
        let drawn = #"{ "format": 1, "name": "drawn", "parent": "dark", "base": { "window.frame": "drawn" } }"#
        let tokens = try TokenSet.bundled().adding(theme: Data(drawn.utf8))
        look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
    }

    /// A window of the test driver with the library's commands, and one of the app's that does nothing.
    private func host(_ theme: String) -> WindowHost {
        look.choose(.pinned(theme))
        let host = WindowHost(
            Window("w") { Text("one label") }, look: look, undo: .builtIn, driven: true, kept: nil
        ) { $0.commands = CommandBook { [Command("a.nothing", name: "do nothing") {}] } }
        host.show(driven: true)
        host.surface.layoutSubtreeIfNeeded()
        return host
    }

    private func type(_ text: String, into surface: Surface) throws {
        let editor = try #require(surface.editor)
        editor.string = ""
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.layoutSubtreeIfNeeded()
    }

    private func press(_ key: Key, in surface: Surface) {
        surface.keyPressed(key)
        surface.layoutSubtreeIfNeeded()
    }

    private func open(_ surface: Surface) {
        surface.openSearch()
        surface.layoutSubtreeIfNeeded()
    }

    private func size(_ host: WindowHost, _ width: Double, _ height: Double) {
        host.resize(to: CGSize(width: width, height: height))
        host.surface.layoutSubtreeIfNeeded()
    }

    @Test(arguments: ["dark", "drawn"]) func aSizeGivenWhileTheSearchIsOpenComesBackAlsoWhenTheSearchGrowsAfterIt(
        theme: String
    ) throws {
        let host = host(theme)
        defer { host.window.close() }
        let surface = host.surface
        open(surface)
        try type("full screen", into: surface)
        try type("undo", into: surface)
        size(host, 172, 1)
        let given = host.window.frame
        try type("full screen", into: surface)
        #expect(host.window.frame.height > given.height, "the search did not grow the window")
        // What the app keeps between runs is the size given too.
        #expect(host.askedFrame == given)
        press(.escape, in: surface)
        #expect(host.window.frame == given)
        // The rows alone, with nothing typed after the size was given.
        open(surface)
        try type("o", into: surface)
        size(host, 260, 101)
        let second = host.window.frame
        for _ in 0..<20 { press(.down, in: surface) }
        #expect(host.window.frame.height > second.height, "the search did not grow the window")
        press(.escape, in: surface)
        #expect(host.window.frame == second)
    }

    // Section 4: a window that grew for what its content needs has its own height again when that is gone, at the same top.
    @Test(arguments: ["dark", "drawn"]) func aWindowIsAsHighAsItWasWhenAMessageIsGone(theme: String) throws {
        look.choose(.pinned(theme))
        let (shown, more) = (Value(false, undo: false), Value(false, undo: false))
        func message(_ on: Value<Bool>) -> Switcher<Bool> {
            Switcher(on) { on in if on { Message(.note, "Export stopped. The disk is full, free up some space.") } }
        }
        func host(kept: CGRect?) -> WindowHost {
            let host = WindowHost(
                Window("w", width: 300, height: 80) {
                    Text("one label")
                    message(shown)
                    message(more)
                }, look: look, undo: .builtIn, driven: true, kept: kept
            ) { $0.commands = CommandBook { [] } }
            host.show(driven: true)
            host.surface.layoutSubtreeIfNeeded()
            return host
        }
        func set(_ value: Value<Bool>, _ on: Bool, _ host: WindowHost) -> CGRect {
            value.value = on
            host.surface.layoutSubtreeIfNeeded()
            return host.window.frame
        }
        let first = host(kept: nil)
        defer { first.window.close() }
        first.window.setFrame(CGRect(x: 300, y: 400, width: 300, height: 90), display: false)
        first.surface.layoutSubtreeIfNeeded()
        let given = first.window.frame
        let one = set(shown, true, first)
        #expect(one.height > given.height && first.keptFrame == given)
        let two = set(more, true, first)
        #expect(two.height > one.height && first.keptFrame == given)
        #expect(set(more, false, first) == one && set(shown, false, first) == given)
        // Command search over a window that has grown, and the message goes while it is open.
        _ = set(shown, true, first)
        open(first.surface)
        _ = set(shown, false, first)
        press(.escape, in: first.surface)
        #expect(first.window.frame == given)
        // A height that is given while the message shows is the window's own.
        _ = set(shown, true, first)
        size(first, 300, 260)
        let own = first.window.frame
        #expect(own.height == 260 && set(shown, false, first) == own && first.keptFrame == own)
        // What a larger text made it grow by stays, and a message that comes and goes after that takes nothing of it.
        size(first, 300, 1)
        look.setTextStep(3)
        first.surface.layoutSubtreeIfNeeded()
        let larger = first.window.frame
        #expect(larger.height > one.height - given.height && first.keptFrame == larger)
        _ = set(shown, true, first)
        #expect(first.window.frame.height > larger.height && first.keptFrame == larger)
        #expect(set(shown, false, first) == larger)
        look.setTextStep(nil)
        first.surface.layoutSubtreeIfNeeded()
        #expect(first.window.frame == larger)
        // Opened again with the message there: it is remembered at the height it was left, and has that when it goes.
        shown.value = true
        let second = host(kept: given)
        defer { second.window.close() }
        #expect(second.window.frame.height > given.height && second.keptFrame == given)
        #expect(set(shown, false, second) == given)
    }

    // The search never makes a window wider: a pull on a side gives a width, and the height it was not given
    // stays the search's own.
    @Test func aPullOnASideGivesNoHeight() throws {
        let host = host("drawn")
        defer { host.window.close() }
        let (window, surface) = (host.window, host.surface)
        window.setFrame(CGRect(x: 300, y: 400, width: 300, height: 80), display: false)
        surface.layoutSubtreeIfNeeded()
        open(surface)
        try type("full screen", into: surface)
        let grown = window.frame
        #expect(grown.height > 80)
        let at = CGPoint(x: surface.bounds.width - 1, y: surface.bounds.height / 2)
        let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
        surface.pointerDown(at: at)
        // Narrower first, where the reason takes more lines, then wider.
        for moved in [-90.0, 40] {
            let to = CGPoint(x: from.x + moved, y: from.y)
            surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
            surface.layoutSubtreeIfNeeded()
            if moved < 0 { #expect(window.frame.height > grown.height) }
        }
        surface.pointerUp(at: .zero)
        #expect(surface.overlay is CommandSearchNode && window.frame.width == 340)
        press(.escape, in: surface)
        #expect(window.frame == CGRect(x: 300, y: 400, width: 340, height: 80))
    }

    // "Zoom" of the menu bar runs while the search is still open.
    @Test func aZoomWhileTheSearchIsOpenComesBackToTheSizeGiven() throws {
        let host = host("drawn")
        defer { host.window.close() }
        let (window, surface) = (host.window, host.surface)
        size(host, 1, 1)
        let given = window.frame
        open(surface)
        try type("full screen", into: surface)
        #expect(window.frame.height > given.height)
        window.performZoom(nil)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame == window.screen?.visibleFrame && surface.overlay is CommandSearchNode)
        window.performZoom(nil)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame.height > given.height, "the search is cut")
        press(.escape, in: surface)
        #expect(window.frame == given)
    }

    // The system's own zoom, of a person's window: it goes back to the size given too.
    @Test func theSystemsZoomWhileTheSearchIsOpenComesBackToTheSizeGiven() throws {
        look.choose(.pinned("dark"))
        let host = WindowHost(
            Window("w") { Text("one label") }, look: look, undo: .builtIn, driven: false, kept: nil
        ) { $0.commands = CommandBook { [] } }
        host.show(driven: true)
        defer { host.window.close() }
        host.surface.layoutSubtreeIfNeeded()
        let given = host.window.frame
        open(host.surface)
        try type("full screen", into: host.surface)
        try #require(host.window.frame.height > given.height)
        host.window.performZoom(nil)
        host.surface.layoutSubtreeIfNeeded()
        #expect(host.window.frame == host.window.screen?.visibleFrame)
        host.window.performZoom(nil)
        host.surface.layoutSubtreeIfNeeded()
        press(.escape, in: host.surface)
        #expect(host.window.frame == given)
    }

    // A window that wears the other frame keeps its size, and what the search added stays the search's.
    @Test func anotherFrameWhileTheSearchIsOpenGivesNoSize() throws {
        let host = host("dark")
        defer { host.window.close() }
        size(host, 300, 1)
        let given = host.window.frame
        open(host.surface)
        try type("full screen", into: host.surface)
        #expect(host.window.frame.height > given.height)
        look.choose(.pinned("drawn"))
        host.surface.layoutSubtreeIfNeeded()
        press(.escape, in: host.surface)
        #expect(host.window.hasDrawnFrame && host.window.frame == given)
    }

    // At the screen's bottom, and past its side, the window moves in as the search grows it; closing gives back
    // its place too.
    @Test(arguments: ["dark", "drawn"]) func aWindowAtTheScreensEdgeGetsItsPlaceBack(theme: String) throws {
        let host = host(theme)
        defer { host.window.close() }
        let room = try #require(host.window.screen?.visibleFrame)
        let given = CGRect(x: room.maxX - 200, y: room.minY, width: 300, height: 80)
        host.window.setFrame(given, display: false)
        host.surface.layoutSubtreeIfNeeded()
        open(host.surface)
        try type("full screen", into: host.surface)
        #expect(host.window.frame.minY == room.minY && host.window.frame.maxY > given.maxY)
        press(.escape, in: host.surface)
        #expect(host.window.frame == given)
    }

    // "The size and place it was last given": a window the search moved in from the screen's bottom, then moved by
    // someone else ("Center" of the window menu, another app), stays where it was moved to.
    @Test(arguments: ["dark", "drawn"]) func aMoveWhileTheSearchIsOpenGivesThePlaceAndNoSize(theme: String) throws {
        let host = host(theme)
        defer { host.window.close() }
        let (window, surface) = (host.window, host.surface)
        let room = try #require(window.screen?.visibleFrame)
        let given = CGRect(x: room.maxX - 200, y: room.minY, width: 300, height: 80)
        window.setFrame(given, display: false)
        surface.layoutSubtreeIfNeeded()
        open(surface)
        try type("full screen", into: surface)
        try #require(window.frame.maxY > given.maxY && window.frame.minX < given.minX)
        window.setFrameOrigin(CGPoint(x: room.minX + 200, y: room.minY + 300))
        let moved = window.frame
        press(.escape, in: surface)
        #expect(window.frame == CGRect(x: moved.minX, y: moved.maxY - 80, width: 300, height: 80))
    }

    // SPEC 4: a window's own size is kept between runs, and full screen is the system's. The window is told as the
    // system tells it, and never goes there: that would take a Space of the screen.
    @Test(arguments: ["dark", "drawn"]) func fullScreenGivesAWindowNoSize(theme: String) throws {
        look.choose(.pinned(theme))
        let settings = Settings(folder: nil)
        let program = Program(
            look: look, settings: settings, undo: .builtIn, driven: true, commands: CommandBook { [] })
        program.open(Window("w") { Text("one label") })
        let host = try #require(program.hosts.first)
        let (window, surface) = (host.window, host.surface)
        defer { window.close() }
        let screen = try #require(window.screen).frame
        let given = CGRect(x: 100, y: 200, width: 300, height: 80)
        window.setFrame(given, display: false)
        surface.layoutSubtreeIfNeeded()
        let told = Notification(name: NSWindow.willEnterFullScreenNotification, object: window)
        host.windowWillEnterFullScreen(told)
        window.setFrame(screen, display: false)
        host.windowDidEnterFullScreen(told)
        surface.layoutSubtreeIfNeeded()
        program.keep()
        #expect(settings.window("w") == given)
        // Command search opens there without another size, and closes so. (The place is the system's: out of full
        // screen it moves a titled window this tall under the menu bar.)
        open(surface)
        try type("full screen", into: surface)
        #expect(window.frame.size == screen.size)
        press(.escape, in: surface)
        #expect(window.frame.size == screen.size)
        // Left with the search open, the window holds it.
        open(surface)
        try type("full screen", into: surface)
        window.setFrame(given, display: false)
        host.windowDidExitFullScreen(told)
        surface.layoutSubtreeIfNeeded()
        #expect(window.frame.height > given.height, "the search is cut")
        press(.escape, in: surface)
        program.keep()
        #expect(window.frame == given && settings.window("w") == given)
        // One that could not go there has its own size again.
        host.windowWillEnterFullScreen(told)
        host.windowDidFailToEnterFullScreen(window)
        size(host, 320, 200)
        program.keep()
        #expect(settings.window("w") == window.frame && window.frame.size == CGSize(width: 320, height: 200))
    }

    private enum Step: CaseIterable {
        case open, type, down, size, sameSize, place, move, pull, zoom, text, frame, choose, escape
    }

    /// The smallest size the window may have at its width now: its content's, and the search's while it is open.
    private func least(_ host: WindowHost) -> CGSize {
        let least = host.surface.request(room: host.window.frame.width).least
        return CGSize(width: least.width.rounded(.up), height: least.height.rounded(.up))
    }

    /// SPEC 4: a window under that size grows, with its top where it was, and "moves in where it grew past an edge".
    private func grown(_ frame: CGRect, to least: CGSize, in room: CGRect) -> CGRect {
        let (wide, tall) = (max(frame.width, least.width), max(frame.height, least.height))
        guard frame.size != CGSize(width: wide, height: tall) else { return frame }
        return CGRect(
            x: min(max(frame.minX, room.minX), room.maxX - wide),
            y: min(max(frame.maxY - tall, room.minY), room.maxY - tall), width: wide, height: tall)
    }

    /// Pulls one edge, or the lower right corner, of a drawn window. Gives the frame the pull asks for, before what
    /// its text needs, or nil where there is no such edge to take hold of.
    private func pull(_ edges: FrameEdges, by far: CGVector, of host: WindowHost, in room: CGRect) -> CGRect? {
        let (window, surface) = (host.window, host.surface)
        let (start, low, box) = (window.frame, window.contentMinSize, surface.bounds)
        let at = CGPoint(
            x: edges.contains(.right) ? box.maxX - 1 : edges.contains(.left) ? 1 : box.midX,
            y: edges.contains(.bottom) ? box.maxY - 1 : box.midY)
        guard surface.frameEdges(at: at) == edges else { return nil }
        let from = window.convertPoint(toScreen: surface.convert(at, to: nil))
        surface.pointerDown(at: at)
        // In two steps, as a pull comes in many.
        for part in [0.5, 1] {
            let to = CGPoint(x: from.x + far.dx * part, y: from.y + far.dy * part)
            surface.pointerDragged(to: surface.convert(window.convertPoint(fromScreen: to), from: nil))
            surface.layoutSubtreeIfNeeded()
        }
        surface.pointerUp(at: .zero)
        surface.layoutSubtreeIfNeeded()
        // Up to the screen's edge, or where the edge lay past it, and no larger than the screen's room.
        var asked = start
        if edges.contains(.right) {
            let most = min(max(room.maxX, start.maxX) - start.minX, room.width)
            asked.size.width = min(max(start.width + far.dx, low.width), most)
        }
        if edges.contains(.left) {
            let most = min(start.maxX - min(room.minX, start.minX), room.width)
            asked.size.width = min(max(start.width - far.dx, low.width), most)
            asked.origin.x = start.maxX - asked.width
        }
        if edges.contains(.bottom) {
            let most = min(start.maxY - min(room.minY, start.minY), room.height)
            asked.size.height = min(max(start.height - far.dy, low.height), most)
            asked.origin.y = start.maxY - asked.height
        }
        return asked
    }

    /// Whether a key press that the system hands the window reaches what has the keyboard: F12, which nothing has.
    private func takesKeys(_ host: WindowHost) throws -> Bool {
        let before = host.surface.counts.keys
        let press = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .function,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: host.window.windowNumber, context: nil,
                characters: "\u{F70F}", charactersIgnoringModifiers: "\u{F70F}", isARepeat: false, keyCode: 111))
        host.window.sendEvent(press)
        return host.surface.counts.keys == before + 1
    }

    /// The rule itself, in many orders: after each close the window has the frame it was last given, while the search
    /// is open it is that frame grown to hold it, and what is kept between runs is the frame given.
    /// A theme with the other frame gives no size, and after every step the window still takes keys.
    @Test(arguments: ["dark", "drawn"]) func inAnyOrderClosingGivesBackTheFrameLastGiven(theme: String) throws {
        look.choose(.pinned(theme))
        let settings = Settings(folder: nil)
        let program = Program(
            look: look, settings: settings, undo: .builtIn, driven: true,
            commands: CommandBook { [Command("a.nothing", name: "do nothing") {}] })
        program.open(Window("w") { Text("one label") })
        let host = try #require(program.hosts.first)
        defer { host.window.close() }
        let (window, surface) = (host.window, host.surface)
        let room = try #require(window.screen?.visibleFrame)
        surface.layoutSubtreeIfNeeded()
        size(host, 1, 1)
        var (random, closes, grew, seen) = (SeededRandom(state: 20), 0, 0, Set<Step>())
        // The frame given, the frame it shows, the one a zoom goes back to, and the content's smallest size.
        var (given, shown, back, content) = (window.frame, window.frame, CGRect?.none, least(host))
        for run in 0..<150 {
            var steps: [String] = []
            for index in 0..<12 {
                // Each run starts with a low window, which the search has to grow.
                let step = index == 0 ? .size : Step.allCases.randomElement(using: &random) ?? .open
                let isOpen = surface.overlay != nil
                let before = window.frame
                switch step {
                case .open:
                    open(surface)
                    shown = grown(before, to: least(host), in: room)
                case .type where isOpen:
                    let words = ["zoom", "undo", "full screen", "copy", "o", "", "nothing like it"]
                    try type(words.randomElement(using: &random) ?? "", into: surface)
                    shown = grown(before, to: least(host), in: room)
                case .down where isOpen:
                    press(.down, in: surface)
                    shown = grown(before, to: least(host), in: room)
                case .size:
                    let wide = Double(Int.random(in: 1...500, using: &random))
                    let most = index == 0 || Bool.random(using: &random) ? 60 : 400
                    let tall = Double(Int.random(in: 1...most, using: &random))
                    size(host, wide, tall)
                    let taken = CGSize(width: max(wide, least(host).width), height: max(tall, least(host).height))
                    if taken != before.size {
                        let asked = CGRect(x: before.minX, y: before.maxY, width: 0, height: 0)
                        shown = grown(asked, to: taken, in: room)
                    }
                    given = shown
                case .sameSize:
                    size(host, before.width, before.height)
                    given = before
                case .place, .move:
                    // As the system's tiling sets a frame, which asks nobody how low the window may be.
                    let up = Bool.random(using: &random) ? 0 : 300.0
                    let place = CGPoint(x: room.minX + up / 5 - 30, y: room.minY + up)
                    var next = CGRect(origin: place, size: before.size)
                    if step == .place {
                        next.size.width = Double(Int.random(in: Int(content.width)...500, using: &random))
                        next.size.height = content.height + Double(Int.random(in: 0...60, using: &random))
                    }
                    guard next != before else { continue }
                    window.setFrame(next, display: false)
                    surface.layoutSubtreeIfNeeded()
                    if next.size == before.size {
                        // Moved alone, it keeps the height it was given, under the top it was moved to.
                        given.origin = CGPoint(x: next.minX, y: next.maxY - given.height)
                        shown = next
                    } else {
                        (given, shown) = (next, grown(next, to: least(host), in: room))
                    }
                case .pull where window.hasDrawnFrame:
                    let edges: [FrameEdges] = [.left, .right, .bottom, [.bottom, .right]]
                    let held = edges.randomElement(using: &random) ?? .right
                    let far = CGVector(
                        dx: Double(Int.random(in: -150...150, using: &random)),
                        dy: Double(Int.random(in: -150...150, using: &random)))
                    guard let asked = pull(held, by: far, of: host, in: room) else { continue }
                    shown = grown(asked, to: least(host), in: room)
                    if shown.size != before.size {
                        // A side alone gives a width.
                        let isSide = isOpen && !held.contains(.bottom)
                        given =
                            isSide
                            ? CGRect(x: shown.minX, y: given.minY, width: shown.width, height: given.height) : shown
                    }
                // A driven window of the system's frame has no zoom.
                case .zoom where window.hasDrawnFrame:
                    window.performZoom(nil)
                    surface.layoutSubtreeIfNeeded()
                    if given == room {
                        given = back ?? given
                    } else {
                        // A window as large as the screen that was moved has no smaller size to go back to.
                        if given.size != room.size { back = given }
                        given = room
                    }
                    // The size of before the zoom may be under what a larger text needs since.
                    if !isOpen { given = grown(given, to: least(host), in: room) }
                    shown = grown(given, to: least(host), in: room)
                case .text, .frame:
                    if step == .frame {
                        look.choose(.pinned(window.hasDrawnFrame ? "dark" : "drawn"))
                    } else {
                        look.setTextStep(look.theme.textSteps.indices.randomElement(using: &random))
                    }
                    surface.layoutSubtreeIfNeeded()
                    shown = grown(before, to: least(host), in: room)
                    given.size.width = shown.width
                    if !isOpen { given = shown }
                case .choose where isOpen:
                    try type("do nothing", into: surface)
                    press(.return, in: surface)
                    #expect(surface.overlay == nil)
                case .escape where isOpen: press(.escape, in: surface)
                default: continue
                }
                seen.insert(step)
                steps.append("\(step)")
                if surface.overlay == nil {
                    if isOpen {
                        closes += 1
                        given = grown(given, to: least(host), in: room)
                        shown = given
                    }
                    content = least(host)
                }
                if shown.height > given.height { grew += 1 }
                program.keep()
                #expect(window.frame == shown, "run \(run): \(steps), from \(before)")
                #expect(settings.window("w") == given, "run \(run): \(steps), from \(before)")
                let takes = try takesKeys(host)
                #expect(takes, "run \(run): \(steps): the keyboard is lost")
                // One wrong order is told once.
                if !takes || window.frame != shown || settings.window("w") != given { return }
            }
        }
        #expect(closes > 80 && grew > 60, "\(closes) closes, \(grew) steps with a grown window")
        #expect(seen.count == Step.allCases.count, "\(seen)")
    }
}
