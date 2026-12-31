import AppKit

// The windows of the library, which wear either frame (spec section 4, `window.frame`). A drawn frame is a window
// without the system's title bar, the one kind whose corners are square. Such a window takes the keyboard only
// when it says so, and the system's own calls of the close and minimise buttons, which the window menu, ⌘M and
// ⌘W send, do nothing in it and are offered as off (measured on macOS 27): there they do what the buttons do.

extension NSWindow {
    /// True for the window that has the keyboard. In a driven app none is ever the key window; there it is the one the
    /// system sends key presses to.
    var hasKeyboard: Bool {
        #if DEBUG
            if Driver.keyed === self { return true }
        #endif
        return isKeyWindow
    }
}

/// A main window.
@MainActor final class FrameWindow: NSWindow {
    /// False for one that shows something on a screen beside the app's work.
    var takesKeyboard = true
    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { takesKeyboard }
    override func makeKey() {
        super.makeKey()
        #if DEBUG
            Driver.gaveKeyboard(to: self)
            // The system tells a window of a driven app nothing of this.
            (delegate as? WindowHost)?.gotKeyboard?(self)
        #endif
    }
    private var unzoomed: CGRect?
    override func performZoom(_ sender: Any?) { if zoomsAsDrawn { zoom(sender) } else { super.performZoom(sender) } }
    // The system's own button and `performZoom` end here too.
    override func zoom(_ sender: Any?) {
        (delegate as? WindowHost)?.zoomed {
            if zoomsAsDrawn { zoomAsDrawn(back: &unzoomed) } else { super.zoom(sender) }
        }
    }
    override func performMiniaturize(_ sender: Any?) {
        if !minimisedAsDrawn(sender) { super.performMiniaturize(sender) }
    }
    override func performClose(_ sender: Any?) {
        if !closedToolInHand(sender), !closedAsDrawn() { super.performClose(sender) }
    }
    // The window comes back from full screen to the frame it was given.
    override func toggleFullScreen(_ sender: Any?) {
        if !collectionBehavior.contains(.fullScreenNone) { (delegate as? WindowHost)?.giveBack() }
        super.toggleFullScreen(sender)
    }
    override func validateMenuItem(_ item: NSMenuItem) -> Bool { drawnAllows(item) ?? super.validateMenuItem(item) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        drawnAllows(item) ?? super.validateUserInterfaceItem(item)
    }
}

/// A tool window, which floats.
@MainActor final class FramePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func makeKey() {
        super.makeKey()
        #if DEBUG
            Driver.gaveKeyboard(to: self)
            // The system tells a window of a driven app nothing of this.
            (delegate as? WindowHost)?.gotKeyboard?(self)
        #endif
    }
    private var unzoomed: CGRect?
    override func performZoom(_ sender: Any?) { if zoomsAsDrawn { zoom(sender) } else { super.performZoom(sender) } }
    // The system's own button and `performZoom` end here too.
    override func zoom(_ sender: Any?) {
        (delegate as? WindowHost)?.zoomed {
            if zoomsAsDrawn { zoomAsDrawn(back: &unzoomed) } else { super.zoom(sender) }
        }
    }
    override func performMiniaturize(_ sender: Any?) {
        if !minimisedAsDrawn(sender) { super.performMiniaturize(sender) }
    }
    override func performClose(_ sender: Any?) {
        if !closedToolInHand(sender), !closedAsDrawn() { super.performClose(sender) }
    }
    override func validateMenuItem(_ item: NSMenuItem) -> Bool { drawnAllows(item) ?? super.validateMenuItem(item) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        drawnAllows(item) ?? super.validateUserInterfaceItem(item)
    }
}

extension NSWindow {
    /// True for a window of a drawn frame: one without the system's title bar.
    var hasDrawnFrame: Bool { !styleMask.contains(.titled) }

    /// True while the window is small, as the app asked (`Window.Compact`): its size is its content's.
    var isCompact: Bool { (delegate as? WindowHost)?.compact != nil }

    /// True for a window over the whole screen, which has no frame at all.
    var fillsScreen: Bool { (delegate as? WindowHost)?.fillsScreen == true }

    /// Whether a window of a drawn frame can be closed, minimised or zoomed now, as the system's buttons say of
    /// its own. Mullion zooms it, also where the system says it cannot be zoomed. Nil for every other
    /// question, and for a window of the system's frame.
    fileprivate func drawnAllows(_ item: any NSValidatedUserInterfaceItem) -> Bool? {
        // A small window is as large as its content, and one over the whole screen as large as that.
        if item.action == #selector(performZoom(_:)), isCompact || fillsScreen { return false }
        guard hasDrawnFrame else { return nil }
        switch item.action {
        case #selector(performClose(_:)): return styleMask.contains(.closable)
        case #selector(performMiniaturize(_:)):
            return styleMask.contains(.miniaturizable) && !styleMask.contains(.fullScreen)
        case #selector(performZoom(_:)) where zoomsAsDrawn: return true
        default: return nil
        }
    }

    /// Minimises a window of a drawn frame. False for one of the system's frame, whose button does it.
    fileprivate func minimisedAsDrawn(_ sender: Any?) -> Bool {
        guard hasDrawnFrame else { return false }
        miniaturize(sender)
        return true
    }

    /// Whether Mullion zooms the window: one of a drawn frame, whose edges are Mullion's too. The system goes back
    /// to the size a person last gave by an edge of its own, and does nothing for a window worked by the test
    /// driver and for a tool window without the title bar (measured in the test process on macOS 27).
    fileprivate var zoomsAsDrawn: Bool { hasDrawnFrame && !styleMask.contains(.fullScreen) && !fillsScreen }

    /// Zooms a window that does not fill the room of its screen to it, and one that does back to the frame it had, or
    /// to its first size where it had none, as the system zooms a window of its own frame. A person's window moves
    /// there as the system moves it.
    fileprivate func zoomAsDrawn(back unzoomed: inout CGRect?) {
        guard let room = (screen ?? NSScreen.main)?.visibleFrame else { return }
        // Not `isZoomed`, which is always true of a window the system does not resize.
        let next = frame == room ? unzoomed ?? (delegate as? WindowHost)?.firstFrame(in: room) ?? room : room
        // One as large as the room that was moved has no smaller size to go back to.
        if frame.size != room.size { unzoomed = frame }
        setFrame(next, display: true, animate: styleMask.contains(.resizable) && !SystemLook.reducesMotion)
    }

    /// The line "close window" and its key come to the window that has the keyboard, which a tool window does not take for a
    /// press on a part that needs no keys: they close that tool window. A window's own button closes that window.
    fileprivate func closedToolInHand(_ sender: Any?) -> Bool {
        guard sender is NSMenuItem, let tool = (delegate as? WindowHost)?.toolInHand?(), tool !== self else {
            return false
        }
        tool.performClose(nil)
        return true
    }

    /// Closes a window of a drawn frame as the system's button does: its delegate is asked first (`onClose`).
    /// False for one of the system's frame.
    fileprivate func closedAsDrawn() -> Bool {
        guard hasDrawnFrame else { return false }
        if delegate?.windowShouldClose?(self) != false { close() }
        return true
    }
}
