import AppKit

/// The commands that come with the library (spec section 7, "Standard commands come with the library. An app
/// can rename, rebind or remove any of them"): those a window can run by itself. The program adds the ones
/// that reach past a window.
@MainActor enum Standard {
    static let undo = "edit.undo"
    static let redo = "edit.redo"
    static let cut = "edit.cut"
    static let copy = "edit.copy"
    static let paste = "edit.paste"
    static let selectAll = "edit.selectAll"
    static let minimise = "window.minimise"
    static let zoom = "window.zoom"
    static let fullScreen = "window.fullScreen"
    static let close = "window.close"
    static let quit = "app.quit"
    static let search = "app.search"
    static let settings = "app.settings"
    static let menu = "menu.open"
    static let theme = "view.theme"
    static let rowsUp = "edit.rowsUp"
    static let rowsDown = "edit.rowsDown"
    static let nextPanel = "view.nextPanel"
    static let previousPanel = "view.previousPanel"
    static let foldPanel = "view.foldPanel"

    /// Those that use the clipboard, and all that work on a text that is typed in.
    static let clips: Set<String> = [cut, copy, paste]
    static let edits: Set<String> = clips.union([undo, redo, selectAll])

    /// Before these a menu has a line, where it has something above them.
    static let afterALine: Set<String> = [cut, rowsUp, menu, nextPanel, close]

    static var commands: [Command] {
        let edit = Command.Group.edit
        return [
            Command(
                undo, name: Words.undo, keys: [.command("z")], offHint: Words.undoOff,
                work: .system(#selector(FieldEditor.undo(_:)))),
            Command(
                redo, name: Words.redo, keys: [Key("z", [.command, .shift])], offHint: Words.redoOff,
                work: .system(#selector(FieldEditor.redo(_:)))),
            Command(
                cut, name: Words.cut, keys: [.command("x")], offHint: Words.editOff,
                work: .system(#selector(NSText.cut(_:)))),
            Command(
                copy, name: Words.copy, keys: [.command("c")], offHint: Words.editOff,
                work: .system(#selector(NSText.copy(_:)))),
            Command(
                paste, name: Words.paste, keys: [.command("v")], offHint: Words.editOff,
                work: .system(#selector(NSText.paste(_:)))),
            Command(
                selectAll, name: Words.selectAll, keys: [.command("a")], offHint: Words.editOff,
                work: .system(#selector(NSText.selectAll(_:)))),
            // With option alone the arrows are the text system's "paragraph up" and "paragraph down", and the
            // menu bar takes a key with option before the window: with command too they are free.
            Command(
                rowsUp, name: Words.moveUp, keys: [Key.up.holding([.option, .command])], hint: Words.moveUpHint,
                offHint: Words.moveRowsOff,
                work: .window { ($0.focused as? RowsNode)?.shift(by: -1) ?? false },
                can: { ($0.focused as? RowsNode)?.canShift(by: -1) ?? false }),
            Command(
                rowsDown, name: Words.moveDown, keys: [Key.down.holding([.option, .command])], hint: Words.moveDownHint,
                offHint: Words.moveRowsOff,
                work: .window { ($0.focused as? RowsNode)?.shift(by: 1) ?? false },
                can: { ($0.focused as? RowsNode)?.canShift(by: 1) ?? false }),
            Command(
                // No key of its own: the system has one, ⌃↩ unless the user moved it, and makes this call. So a text
                // that is typed in opens the system's menu, as by the key.
                menu, name: Words.openMenu, hint: Words.openMenuHint,
                group: edit, work: .system(#selector(NSResponder.showContextMenuForSelection(_:)))),
            // The window's own: a drawn frame answers them as its buttons do (spec section 4).
            Command(
                minimise, name: Words.minimise, keys: [.command("m")],
                work: .system(#selector(NSWindow.performMiniaturize(_:)))),
            // A window that stays where it is, one worked by the test driver, has no zoom of the system's frame
            // and no full screen (spec section 23), and a tool window no full screen: each says why.
            Command(
                zoom, name: Words.zoom, work: .system(#selector(NSWindow.performZoom(_:))),
                offHintIn: {
                    if $0.window?.isCompact == true { return Words.zoomOffSmall }
                    if $0.window?.fillsScreen == true { return Words.fullScreenOffCovered }
                    return $0.movesItsWindow || $0.window?.hasDrawnFrame != false ? "" : Words.zoomOff
                }),
            Command(
                fullScreen, name: Words.fullScreen, keys: [Key("f", [.command, .control])],
                work: .system(#selector(NSWindow.toggleFullScreen(_:))),
                offHintIn: {
                    if $0.window?.fillsScreen == true { return Words.fullScreenOffCovered }
                    return !$0.movesItsWindow
                        ? Words.fullScreenOff : $0.window is NSPanel ? Words.fullScreenOffInTool : ""
                }),
            Command(
                close, name: Words.closeWindow, keys: [.command("w")],
                work: .system(#selector(NSWindow.performClose(_:)))),
            Command(
                quit, name: Words.quit(Program.appName), keys: [.command("q")],
                work: .system(#selector(NSApplication.terminate(_:)))),
            Command(
                search, name: Words.commandSearch, keys: [Key("p", [.command, .shift])],
                hint: Words.commandSearchHint, group: Command.Group.view,
                work: .window {
                    $0.openSearch()
                    return true
                }),
            Command(settings, name: Words.settings, keys: [.command(",")], work: .window { $0.openSettings?() != nil }),
            Command(
                theme, name: Words.switchTheme, hint: Words.switchThemeHint,
                work: .window { surface in
                    let look = surface.look
                    if let history = surface.history {
                        history.run(Words.switchTheme) { look.wearNext() }
                    } else {
                        look.wearNext()
                    }
                    return true
                }),
            Command(
                nextPanel, name: Words.nextPanel, keys: [Key.tab.holding(.control)], hint: Words.nextPanelHint,
                offHint: Words.panelsOff,
                work: .window { $0.focusPanel(forward: true) }, can: { !$0.panels.isEmpty }),
            Command(
                previousPanel, name: Words.previousPanel, keys: [Key.tab.holding([.control, .shift])],
                hint: Words.previousPanelHint, offHint: Words.panelsOff,
                work: .window { $0.focusPanel(forward: false) },
                can: { !$0.panels.isEmpty }),
            Command(
                foldPanel, name: Words.foldPanel, hint: Words.foldPanelHint, offHint: Words.foldPanelOff,
                work: .window { surface in
                    guard let panel = surface.panelsAroundFocus.first(where: \.folds) else { return false }
                    panel.set(folded: !panel.isFolded)
                    return true
                }, can: { $0.panelsAroundFocus.contains(where: \.folds) }),
        ]
    }
}
