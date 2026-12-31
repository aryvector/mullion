import AppKit

/// One window on screen: the system's window, the surface in it, and the window's own undo history.
@MainActor final class WindowHost: NSObject, NSWindowDelegate, ThemeWatcher {
    let window: NSWindow
    let surface: Surface
    /// Each window has its own undo history (spec section 4, "Several windows").
    /// What the window's commands changed, a step for each: "undo" of the menu takes the last back.
    let history: History
    let keptName: String?
    private let described: Window
    private var titled: Watch?
    /// Told when the window has closed.
    var closed: ((WindowHost) -> Void)?
    /// Told when the window was given the keyboard.
    var gotKeyboard: ((NSWindow) -> Void)?
    /// The tool window that the user works in now while another window has the keyboard (`Program.toolInHand`).
    var toolInHand: (() -> NSWindow?)?
    /// The title bar, which ends with three buttons of Mullion's in a drawn frame, and whether minimise can be
    /// used: no window is minimised in full screen.
    private var bar: Chrome.Bar?
    private let canMinimise = Value(true, undo: false)
    /// What command search, or content that needs more height for a while, added to the window: height, and how far it moved
    /// to stay on the screen.
    private var grown = (height: 0.0, across: 0.0, up: 0.0)
    /// The height the content needed last, and the sizes of the look it needed it in.
    private var need: (height: CGFloat, measures: [String: TokenValue])?
    /// How much of that height is for content that came since the window was opened, as a message.
    private var extra: CGFloat = 0
    /// True while the host changes the window's frame itself, or zooms it.
    private var isHolding = false
    /// True for a window over the whole screen (`Window.Kind.screen`).
    var fillsScreen: Bool { described.kind == .screen }
    /// True for one over a screen beside the app's work (`Window(on:)`).
    var isBeside: Bool { fillsScreen && described.on != nil }
    /// True for a window that the app's work is in.
    var isMain: Bool { described.kind == .main }
    /// Told when the window lies on another screen.
    var changedScreen: (() -> Void)?
    /// The frame the window was given before it went to full screen, whose frame is the system's; none outside it. A
    /// window over the whole screen has the screen's, for as long as it is open.
    private var windowed: CGRect?
    /// The size a pull on a side alone leads to, how much of its height was added, and the window's top before it.
    private var sidePull: (size: CGSize, grown: Double, top: Double)?
    /// The window's height as the system's pull on an edge began.
    private var pulledFrom: Double?

    /// What the window is small by now, or nil while it has its own size (`Window.Compact`), and the frame it had before:
    /// none where it was small from the start and nothing was kept.
    private(set) var compact: Window.Compact?
    private var ownFrame: CGRect?
    private var following: Watch?

    /// - Parameters:
    ///   - driven: true for an app worked by the test driver. Its window has no edge the system takes hold of:
    ///     the system takes a click on the first and the last point of a resizable window's content for a pull
    ///     on its edge, and a double-click there widens the window, so that every later shot has another size.
    ///     The edges of a drawn frame are Mullion's, and it resizes and zooms such a window in a driven app too.
    ///   - kept: the place and size it had when it was last open.
    ///   - screen: the frame of the screen that a window over the whole screen covers.
    ///   - prepare: gives the surface what the app's parts look for when they are built: the commands.
    init(
        _ described: Window, look: Look, undo: Undo, driven: Bool, kept: CGRect?, screen: CGRect? = nil,
        prepare: (Surface) -> Void = { _ in }
    ) {
        self.described = described
        history = History(undo)
        keptName = described.keptName
        surface = Surface(look: look, size: .zero)
        // One that opens again has the title of now.
        let title = described.follows?.value ?? described.title
        surface.name = title
        surface.history = history
        prepare(surface)
        surface.movesItsWindow = !driven

        surface.showsPanels = !driven
        surface.pasteboard = driven ? nil : .general
        // The content reaches under the system's title bar, which shows nothing but its buttons: the bar is
        // drawn by Mullion (spec section 4).
        let fills = described.kind == .screen
        var style: NSWindow.StyleMask =
            fills ? [.closable] : [.titled, .closable, .miniaturizable, .fullSizeContentView]
        if !driven, !fills { style.insert(.resizable) }
        if described.kind == .tool {
            let panel = FramePanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
            panel.isFloatingPanel = true
            panel.becomesKeyOnlyIfNeeded = true
            window = panel
        } else {
            let made = FrameWindow(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
            made.takesKeyboard = !fills || described.on == nil
            window = made
        }
        super.init()
        if !driven {
            surface.barDoubleClicked = { [weak self] in
                let setting = UserDefaults.standard.string(forKey: Chrome.BarAction.settingName)
                switch Chrome.BarAction(setting: setting) {
                case .zoom: self?.window.performZoom(nil)
                case .minimise: self?.window.performMiniaturize(nil)
                case .nothing: break
                }
            }
        }
        window.title = title
        titled = described.follows.map { title in
            title.watch { [weak self] in
                self?.window.title = title.value
                self?.surface.name = title.value
            }
        }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        // A driven window stays where it is, also when a command presses on its title bar.
        window.isMovable = !driven
        // Place and size are kept in the app's own settings file, and nowhere else.
        window.isRestorable = false
        // "A window must have ... FullScreenPrimary included in the collectionBehavior" to go to full screen
        // (NSWindow.h, `toggleFullScreen:`): a person's main window has it in either frame (spec section 4). A tool
        // window is shown with the window in full screen, over which it floats, and so is one over the whole screen, which
        // so needs no Space of its own and no slide to it. A driven window stays out of sight
        // (spec section 23): it takes no Space of the screen.
        window.collectionBehavior.insert(
            driven ? .fullScreenNone : described.kind == .main ? .fullScreenPrimary : .fullScreenAuxiliary)
        surface.fill(window)
        window.delegate = self
        let buttons = [
            FrameButtonNode(.minimise, when: canMinimise), FrameButtonNode(.zoom),
            FrameButtonNode(.close),
        ]
        let made = Chrome.made(for: described, buttons: buttons)
        surface.adopt(made.frame)
        bar = made.bar
        wear(look.theme.windowFrame)
        look.watch(self)
        // The keyboard starts at no part. Left to itself the window gives it, when it first shows, to the first
        // view that takes keys, and that is the text view of the first text area.
        window.initialFirstResponder = surface
        window.makeFirstResponder(surface)

        if fills {
            // It is there and gone in one frame. The system hides it with the app, and a driven app is never in front.
            window.animationBehavior = .none
            window.hidesOnDeactivate = !driven && !isBeside
            cover(screen)
            return
        }

        // A window with a width wraps its text at that width; one without is as wide as its text.
        (compact, ownFrame) = (described.compact?.value, kept)
        let request = surface.request(
            room: compact?.width ?? kept.map { Double($0.width) } ?? described.width ?? .infinity)
        let least = smallest(for: request)
        var size = firstSize(for: request)
        if let kept { size = CGSize(width: max(kept.width, least.width), height: max(kept.height, least.height)) }
        size = compact.map(compactSize) ?? fitted(size)
        tellSmallest(request)
        window.setContentSize(size)
        if let kept, compact != nil {
            // Small, it has its title bar where that of its own size is.
            let room = NSScreen.screens.map(\.visibleFrame).first { $0.intersects(kept) }
            if room != nil {
                place(CGPoint(x: kept.minX, y: kept.maxY - size.height), in: room)
            } else {
                window.center()
            }
        } else if let kept,
            let room = NSScreen.screens.map(\.visibleFrame).first(where: {
                $0.intersects(CGRect(origin: kept.origin, size: size))
            })
        {
            // As wide or as high as the screen has room for, as one kept while the Dock was hidden, it fits one
            // place alone; a smaller one keeps the place it was left at.
            window.setFrameOrigin(
                CGPoint(
                    x: size.width < room.width ? kept.minX : room.minX,
                    y: size.height < room.height ? kept.minY : room.minY))
            // Higher than it was left, for what the content needs now: that is no height it was given.
            if size.height > kept.height { noteGrown(from: kept) }
        } else {
            window.center()
            if compact == nil, let own = kept?.height ?? described.height.map({ CGFloat($0.rounded(.up)) }) {
                grown.height = max(window.frame.height - own, 0)
            }
        }
        extra = grown.height
        noteNeed()
        surface.requestChanged = { [weak self] in self?.took($0) }
        following = described.compact?.watch { [weak self] in self?.follow() }
    }

    /// Lays the window over the whole of a screen, whatever its content needs.
    func cover(_ screen: CGRect?) {
        guard let frame = screen ?? NSScreen.main?.frame else { return }
        windowed = frame
        window.setFrame(frame, display: false)
    }

    // MARK: Small

    /// The frame the window is remembered by: its own size, also while it is small. None where it had no such yet.
    var keptFrame: CGRect? { compact == nil ? askedFrame : ownFrame }

    /// How large the window is while it is small: as wide as asked for, and as high as its content up to the height it
    /// may have, but never under what the content needs, nor larger than the screen.
    private func compactSize(_ compact: Window.Compact) -> CGSize {
        let wide = max(compact.width, surface.request(room: compact.width).least.width).rounded(.up)
        let request = surface.request(room: wide, holdingSearch: false)
        let height = max(min(request.wanted.height, compact.largestHeight), request.least.height)
        return fitted(CGSize(width: wide, height: height.rounded(.up)))
    }

    /// Makes the window small, or gives it its own size back, as the app says. One in full screen waits until it has
    /// left it.
    private func follow() {
        let next = described.compact?.value
        guard windowed == nil, next != compact else { return }
        giveBack()
        if compact == nil { ownFrame = window.frame }
        compact = next
        let request = surface.request(room: next?.width ?? ownFrame?.width ?? described.width ?? .infinity)
        tellSmallest(request)
        if let next { return keepBar(compactSize(next)) }
        let least = smallest(for: request)
        let size = fitted(
            ownFrame.map { CGSize(width: max($0.width, least.width), height: max($0.height, least.height)) }
                ?? firstSize(for: request))
        holding {
            window.setContentSize(size)
            // Its own place, wholly on the screen it is on now; the first time the middle of it.
            if let ownFrame {
                place(CGPoint(x: ownFrame.minX, y: ownFrame.maxY - size.height))
            } else {
                window.center()
            }
        }
    }

    /// Gives the window a size with its title bar where it is.
    private func keepBar(_ size: CGSize) {
        let frame = window.frame
        guard size != frame.size else { return }
        holding {
            window.setContentSize(size)
            place(CGPoint(x: frame.minX, y: frame.maxY - size.height))
        }
    }

    /// Puts the window at a place, moved in where it would reach past the screen it is on.
    private func place(_ origin: CGPoint, in room: CGRect? = nil) {
        guard let room = room ?? (window.screen ?? NSScreen.main)?.visibleFrame else {
            return window.setFrameOrigin(origin)
        }
        let size = window.frame.size
        window.setFrameOrigin(
            CGPoint(
                x: min(max(origin.x, room.minX), room.maxX - size.width),
                y: min(max(origin.y, room.minY), room.maxY - size.height)))
    }

    /// The size the app gives the window, or the content where the app gives none.
    private func firstSize(for request: Request) -> CGSize {
        let least = smallest(for: request)
        let width = max((described.width ?? request.wanted.width).rounded(.up), least.width)
        // As high as the content is at that width: a part that keeps a shape has no height where the width has no end.
        let tall = described.width == nil ? surface.request(room: width, holdingSearch: false) : request
        return CGSize(
            width: width,
            height: max(
                (described.height ?? tall.wanted.height).rounded(.up), least.height, smallest(for: tall).height))
    }

    /// Where a zoom takes a window that fills its screen's room from the start, so that it has no frame to go back
    /// to: its first size, in the middle of the room and at most 20 points less than it each way, as the system
    /// zooms such a window of its own frame (measured on macOS 27). What command search needs is no part of it.
    func firstFrame(in room: CGRect) -> CGRect {
        let first = firstSize(for: surface.request(room: described.width ?? .infinity, holdingSearch: false))
        let size = CGSize(width: min(first.width, room.width - 20), height: min(first.height, room.height - 20))
        return CGRect(
            x: (room.midX - size.width / 2).rounded(), y: (room.midY - size.height / 2).rounded(), width: size.width,
            height: size.height)
    }

    /// No larger than the screen shows, the system's title bar included: a theme's sizes come from a file, and a
    /// file is never trusted.
    private func fitted(_ size: CGSize) -> CGSize {
        guard let most = roomNow ?? roomOnScreen() else { return size }
        return CGSize(width: min(size.width, most.width), height: min(size.height, most.height))
    }

    /// The largest content its screen has room for. The system asks another process each time.
    private func roomOnScreen() -> CGSize? {
        (window.screen ?? NSScreen.main).map { window.contentRect(forFrameRect: $0.visibleFrame).size }
    }

    /// The same while the window takes a new request, which needs it several times.
    private var roomNow: CGSize?

    /// The smallest size the window may have: what its content needs, or what the app asked for when that is
    /// more (spec section 4, `smallestWidth`).
    private func smallest(for request: Request) -> CGSize {
        // In whole points, as the system sizes a window, and never under what the content needs.
        // What the app asked for is for the window's own size.
        let (width, height) = compact == nil ? (described.smallestWidth ?? 0, described.smallestHeight ?? 0) : (0, 0)
        return fitted(
            CGSize(
                width: max(width, request.least.width).rounded(.up),
                height: max(height, request.least.height).rounded(.up)))
    }

    /// Tells the system the smallest size: the width the content needs, and the height it needs at the widest
    /// the window can be. So it stays one value while only the width changes, as AppKit keeps a tracking area
    /// for each new smallest size it is told. The height a narrower width needs is held by
    /// `windowWillResize` and `fit`.
    /// While command search is open, the height it needs is held by those two alone, and the system keeps the
    /// smallest height it had: the system keeps a tracking area for each smallest size it is told, so one told
    /// at each opening and closing would grow without end.
    private func tellSmallest(_ request: Request) {
        let widest = fitted(CGSize(width: Double.infinity, height: 0)).width
        let height =
            surface.overlay is CommandSearchNode
            ? window.contentMinSize.height : smallest(for: surface.request(room: widest)).height
        let least = CGSize(width: smallest(for: request).width, height: height)
        if window.contentMinSize != least { window.contentMinSize = least }
    }

    private var isSearching: Bool { surface.overlay is CommandSearchNode }

    /// The frame the window was last given by a person, a command, the app or the system: the height that command search or
    /// the content added is not in it, nor the frame of full screen. It is what zoom comes back to and what is kept between runs.
    var askedFrame: CGRect {
        if let windowed { return windowed }
        let frame = window.frame
        return CGRect(
            x: frame.minX - grown.across, y: frame.minY + grown.height - grown.up, width: frame.width,
            height: frame.height - grown.height)
    }

    /// The content needs another size than before: after a theme with other sizes, or a step of the text size.
    /// "Then the window refuses to shrink further" (spec section 5), so a window that is now too small grows. It gets the
    /// height it was given back when the content needs no more than that again, as after a message that is gone, and when
    /// the command search that a low window grew for closes.
    private func took(_ request: Request) {
        roomNow = roomOnScreen()
        defer { roomNow = nil }
        tellSmallest(request)
        // In full screen the size is the system's: the window is held to its content as it comes back.
        guard windowed == nil else { return }
        if isSearching { return growForSearch() }
        if let compact {
            giveBack()
            return keepBar(compactSize(compact))
        }
        noteNeed()
        let asked = askedFrame
        if needed(for: asked.size) != window.frame.size {
            giveBack()
            fit(asked.size)
        }
        // A larger look makes the window larger for good: only what content added is taken off again.
        if extra > 0 { noteGrown(from: asked) } else { grown = (0, 0, 0) }
    }

    /// Notes how much more height the content needs than it did, where the look is the same. The need is that of the widest
    /// window, which a change of the width leaves alone.
    private func noteNeed() {
        let now = (height: window.contentMinSize.height, measures: surface.look.theme.measures)
        if let need, need.measures == now.measures { extra = max(extra + now.height - need.height, 0) }
        need = now
    }

    /// Notes what was added to the window's height since it had this frame.
    private func noteGrown(from asked: CGRect) {
        let now = window.frame
        grown = (now.height - asked.height, now.minX - asked.minX, now.maxY - asked.maxY)
    }

    /// Holds the window to what it needs at the size it has now.
    private func settle() { took(surface.request(room: window.frame.width)) }

    /// True while a change of the window's frame gives it none: the host changes it, or it is in full screen.
    private var givesNone: Bool { isHolding || windowed != nil }

    /// Grows a window lower than command search needs, and notes what that added.
    private func growForSearch() {
        guard isSearching, !givesNone else { return }
        let asked = askedFrame
        fit(window.frame.size)
        noteGrown(from: asked)
    }

    /// Takes what command search or the content added off the window.
    func giveBack() {
        guard windowed == nil else { return }
        let asked = askedFrame
        grown = (0, 0, 0)
        if asked != window.frame { holding { window.setFrame(asked, display: false) } }
    }

    /// Zooms the window from the frame it was given, to one it is given. The zoom moves there in steps: command
    /// search, where it is open, or a text made larger since, grows the window after the last.
    func zoomed(_ zoom: () -> Void) {
        guard compact == nil else { return }
        giveBack()
        holding(zoom)
        settle()
    }

    /// Runs a change of the window by the host itself, which gives the window no size of its own.
    private func holding(_ change: () -> Void) {
        let before = isHolding
        isHolding = true
        change()
        isHolding = before
    }

    func windowWillStartLiveResize(_ notification: Notification) { pulledFrom = window.frame.height }
    func windowDidEndLiveResize(_ notification: Notification) { pulledFrom = nil }

    /// A pull on the window's edge is held at the height its width needs: a wide window may be lower than a
    /// narrow one, whose text wraps (spec section 5).
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        // The system's zoom asks too: it goes back to the frame the window was given, and the search grows after.
        guard !givesNone else { return frameSize }
        // Small, it is as large as its content.
        if compact != nil { return sender.frame.size }
        let least = smallest(for: surface.request(room: frameSize.width)).height
        let held = CGSize(width: frameSize.width, height: max(frameSize.height, least))
        // A pull on a side alone gives a width: the height that was added stays its own.
        let from = surface.frameHeld?.frame.height ?? pulledFrom ?? sender.frame.height
        let isSide = (isSearching || grown.height > 0) && frameSize.height == from
        sidePull = isSide ? (held, max(held.height - askedFrame.height, 0), sender.frame.maxY) : nil
        return held
    }

    /// Whoever sets another size gives it to the window. A frame set from outside, as the system's tiling sets
    /// it, is not asked of `windowWillResize`: while command search is open, a window left lower than the search
    /// needs grows to hold it, and the system is told no smallest size for it.
    func windowDidResize(_ notification: Notification) {
        guard !givesNone else { return }
        if let sidePull, sidePull.size == window.frame.size {
            // The height that is needed at the new width may have moved the window up, off the screen's edge.
            grown = (sidePull.grown, 0, grown.up + window.frame.maxY - sidePull.top)
        } else {
            grown = (0, 0, 0)
        }
        sidePull = nil
        growForSearch()
    }

    /// Whoever moves the window gives it that place: what it moved by as it grew is no longer taken off. The system
    /// says so only of a move without another size (measured on macOS 27).
    func windowDidMove(_ notification: Notification) {
        guard !givesNone else { return }
        (grown.across, grown.up) = (0, 0)
    }

    /// Gives the window this size, or the smallest it may have where that is more.
    func resize(to size: CGSize) {
        guard compact == nil, !fillsScreen else { return }
        fit(size)
        grown = (0, 0, 0)
    }

    /// This size, or the smallest the window may have where that is more.
    private func needed(for size: CGSize) -> CGSize {
        // The smallest height is that of the width the window gets: text that wraps needs less of a wide one.
        let wide = max(size.width, window.contentMinSize.width)
        let least = smallest(for: surface.request(room: wide))
        return fitted(CGSize(width: max(wide, least.width), height: max(size.height, least.height)))
    }

    private func fit(_ size: CGSize) {
        let new = needed(for: size)
        guard new != window.frame.size else { return }
        if new.height < window.contentMinSize.height { window.contentMinSize.height = new.height }
        holding {
            window.setContentSize(new)
            // It stays inside the screen's visible frame, which it fits: it moves in where it grew past an edge.
            place(window.frame.origin)
        }
    }

    /// The first frame is drawn in the same turn that shows the window, so nothing flashes (spec section 4).
    func show(driven: Bool) {
        surface.drawNow()
        if driven {
            // A window that was never shown gets no pointer events. Below the desktop it is shown, out of sight.
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            window.orderFrontRegardless()
        } else {
            window.orderFront(nil)
        }
        // No window of a driven app is ever the key window: there key presses are sent to this one.
        if takesKeyboard { window.makeKey() }
    }

    /// Whether the window has the keyboard once it shows. A tool window has it only while a part in it needs keys (spec
    /// section 4), or where no main window shows that could have it.
    var takesKeyboard: Bool {
        guard !isBeside else { return false }
        guard window is NSPanel, surface.focused?.needsKeys != true else { return true }
        return !NSApplication.shared.windows.contains { $0 !== window && $0.canBecomeMain && $0.isVisible }
    }

    // A dialog is answered first: its window does not close under it, and the app does not quit. The user closes the
    // window or quits, so `onClose` may open one to ask. When the app quits, a covered or minimised window would ask unseen.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        takeTyped()
        let closes = surface.overlay?.isModal != true && surface.answer { described.onClose?() ?? true }
        if surface.overlay?.isModal == true {
            if window.isMiniaturized { window.deminiaturize(nil) } else if window.isVisible { window.orderFront(nil) }
        }
        return closes
    }

    /// What is typed in the window and not yet taken is taken, so that what the app saves as it closes has it.
    func takeTyped() { if surface.overlay?.isModal != true { surface.focused?.takeTyped() } }

    func windowDidBecomeKey(_ notification: Notification) {
        surface.gotKeyboardAt = ProcessInfo.processInfo.systemUptime
        gotKeyboard?(window)
    }

    func windowDidChangeScreen(_ notification: Notification) { changedScreen?() }

    func windowWillClose(_ notification: Notification) {
        // Also where the app closes it, which asks nobody.
        takeTyped()
        surface.windowCloses()
        closed?(self)
    }

    func themeChanged(to theme: Theme) { wear(theme.windowFrame) }

    func windowWillEnterFullScreen(_ notification: Notification) { windowed = askedFrame }

    func windowDidEnterFullScreen(_ notification: Notification) { canMinimise.value = false }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) { cameBack() }

    func windowDidExitFullScreen(_ notification: Notification) {
        canMinimise.value = true
        wear(surface.look.theme.windowFrame)
        cameBack()
    }

    /// Out of full screen, the window is held to what it needs again.
    private func cameBack() {
        windowed = nil
        follow()
        settle()
    }

    /// The frame the theme asks for (spec section 4): the system's, or Mullion's own, a window without the
    /// system's title bar, so that its corners are square. Both keep the window's place and size: the content
    /// reaches under the system's bar in the one as it fills the window in the other.
    private func wear(_ frame: WindowFrame) {
        guard !fillsScreen else { return }
        let drawn = frame == .drawn
        // shortcut: a theme worn in full screen takes its frame when the window leaves it; changing the frame of
        // a window in full screen was not tried.
        guard drawn != window.hasDrawnFrame, !window.styleMask.contains(.fullScreen) else { return }
        let titled: NSWindow.StyleMask = [.titled, .fullSizeContentView]
        let keyboard = window.firstResponder
        holding { if drawn { window.styleMask.subtract(titled) } else { window.styleMask.formUnion(titled) } }
        // The system takes the keyboard from the view that has it as the title bar comes or goes, and gives it to
        // the window itself, which does nothing with a key.
        if window.firstResponder !== keyboard { window.makeFirstResponder(keyboard) }
        // The system lists a titled main window in the window menu of itself, no tool window, and one without the
        // bar when asked. It keeps the list as it is handed another menu (measured on macOS 27).
        if drawn, described.kind == .main {
            NSApplication.shared.addWindowsItem(window, title: window.title, filename: false)
        }
        bar?.wear(drawn: drawn)
    }
}
