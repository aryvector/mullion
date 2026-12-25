import Carbon.HIToolbox

/// The keys macOS keeps for itself (spec section 7, "Keys the system keeps are refused"). They follow the
/// user's own settings, so they are read from the system when the set of keys changes; a short fixed list
/// adds what the system's list leaves out.
@MainActor struct SystemKeys {
    /// The keys the system's list has switched on now. A test gives its own.
    /// Nil where the system's list could not be read.
    var switchedOn: @MainActor () -> Set<Key>? = SystemKeys.read

    /// What the system's list leaves out: switching apps, force quit, the lock screen, logging out, and the keys
    /// Mullion's own menu bar gives to hide, hide the others and minimise.
    static let fixed: Set<Key> = [
        Key.tab.holding(.command), Key.tab.holding([.command, .shift]), Key.escape.holding([.command, .option]),
        Key("q", [.command, .control]), Key("q", [.command, .shift]), .command("h"), Key("h", [.command, .option]),
        .command("m"),
    ]

    /// Every key that is kept now.
    func all() -> Set<Key> { Self.fixed.union(switchedOn() ?? []) }

    /// Reads the system's list. The call is not safe from two threads at once, and takes longer the more hot
    /// keys there are: it is made when a set is loaded and when a key is recorded, and at no other time.
    static func read() -> Set<Key>? {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else {
            return nil
        }
        return keys(in: entries)
    }

    /// The keys of the entries that are switched on.
    static func keys(in entries: [[String: Any]]) -> Set<Key> {
        var keys: Set<Key> = []
        for entry in entries where entry[kHISymbolicHotKeyEnabled as String] as? Bool == true {
            guard let code = entry[kHISymbolicHotKeyCode as String] as? Int,
                let held = entry[kHISymbolicHotKeyModifiers as String] as? Int, let key = key(code: code, held: held)
            else { continue }
            keys.insert(key)
        }
        return keys
    }

    /// A key by the number of its place on the keyboard, with the held keys as the system's older interfaces
    /// count them.
    // shortcut: the places are those of the US keyboard; a key the user's layout has elsewhere is told by its
    // US name. Other layouts were not tried; read the user's own layout once a wrong name is met.
    static func key(code: Int, held bits: Int) -> Key? {
        var held: Key.Held = []
        if bits & controlKey != 0 { held.insert(.control) }
        if bits & optionKey != 0 { held.insert(.option) }
        if bits & shiftKey != 0 { held.insert(.shift) }
        if bits & cmdKey != 0 { held.insert(.command) }
        if bits & kEventKeyModifierFnMask != 0, needsGlobe(code, held) { return nil }
        if let named = named[code] { return Key(.named(named), held) }
        if let number = functions.firstIndex(of: code) { return Key(.function(number + 1), held) }
        return characters[code].map { Key($0, held) }
    }

    /// True where an entry with the bit of the globe key means a key held with that key: the system takes it, and the
    /// key alone is the app's. The events of a function key, an arrow and a page key have the bit by themselves
    /// (measured on macOS 27), so there it says nothing. The system's arrows with the globe key are told by what is
    /// held with them: a plain arrow and ⌥← reach every app.
    // shortcut: ⌃← stands twice in the list, for a space to the left and with the globe key for half the screen, so
    // it stays refused when the user switches the first off; tell them apart once the list names its entries.
    private static func needsGlobe(_ code: Int, _ held: Key.Held) -> Bool {
        switch code {
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow:
            [[], .option, [.control, .option, .shift]].contains(held)
        case kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete: false
        default: !functions.contains(code)
        }
    }

    private static let named: [Int: Key.Named] = [
        kVK_Return: .return, kVK_ANSI_KeypadEnter: .keypadEnter, kVK_Tab: .tab, kVK_Space: .space,
        kVK_Delete: .delete, kVK_ForwardDelete: .forwardDelete, kVK_Escape: .escape, kVK_LeftArrow: .left,
        kVK_RightArrow: .right, kVK_UpArrow: .up, kVK_DownArrow: .down, kVK_Home: .home, kVK_End: .end,
        kVK_PageUp: .pageUp, kVK_PageDown: .pageDown,
    ]

    private static let functions = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
    ]

    private static let characters: [Int: Character] = [
        kVK_ANSI_A: "a", kVK_ANSI_B: "b", kVK_ANSI_C: "c", kVK_ANSI_D: "d", kVK_ANSI_E: "e", kVK_ANSI_F: "f",
        kVK_ANSI_G: "g", kVK_ANSI_H: "h", kVK_ANSI_I: "i", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_L: "l",
        kVK_ANSI_M: "m", kVK_ANSI_N: "n", kVK_ANSI_O: "o", kVK_ANSI_P: "p", kVK_ANSI_Q: "q", kVK_ANSI_R: "r",
        kVK_ANSI_S: "s", kVK_ANSI_T: "t", kVK_ANSI_U: "u", kVK_ANSI_V: "v", kVK_ANSI_W: "w", kVK_ANSI_X: "x",
        kVK_ANSI_Y: "y", kVK_ANSI_Z: "z", kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
        kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
        kVK_ANSI_Keypad0: "0", kVK_ANSI_Keypad1: "1", kVK_ANSI_Keypad2: "2", kVK_ANSI_Keypad3: "3",
        kVK_ANSI_Keypad4: "4", kVK_ANSI_Keypad5: "5", kVK_ANSI_Keypad6: "6", kVK_ANSI_Keypad7: "7",
        kVK_ANSI_Keypad8: "8", kVK_ANSI_Keypad9: "9", kVK_ANSI_KeypadPlus: "+", kVK_ANSI_KeypadMinus: "-",
        kVK_ANSI_KeypadMultiply: "*",
    ]
}
