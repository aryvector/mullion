#if DEBUG
    import AppKit
    import Carbon.HIToolbox

    /// One key press as the test driver writes it, such as `⌘K`, `space` or `⇧←`.
    struct DriverKey {
        var code: UInt16
        var characters: String
        var flags: NSEvent.ModifierFlags
        /// True for a key with a name, such as `space` or `←`: what it sends is the same on every keyboard.
        var isNamed = true
        /// ⌃↩: the key the system has for "show the context menu" until the user moves it.
        var isMenuKey: Bool { code == UInt16(kVK_Return) && flags == .control }
        /// True for a key the driver offers to its window before the menu bar has it: with ⌘ or ⌃ held, an arrow, a
        /// function key and the like. Which keys the system offers to a front window was not measured; one it does not
        /// offer comes to the window as a press, and goes the same way there. ⌃⇥ is taken before that, by the app.
        var isOffered: Bool {
            code != UInt16(kVK_Tab) && !flags.isDisjoint(with: [.command, .control, .function])
        }

        private static let modifiers: [Character: NSEvent.ModifierFlags] = [
            "⌘": .command, "⇧": .shift, "⌥": .option, "⌃": .control,
        ]

        private static func special(_ key: NSEvent.SpecialKey) -> String {
            Unicode.Scalar(UInt32(key.rawValue)).map { String(Character($0)) } ?? ""
        }

        /// Keys with a name. The codes are those of the ANSI keyboard; other layouts were not tried.
        private static let named: [String: (code: Int, characters: String, flags: NSEvent.ModifierFlags)] = [
            "space": (kVK_Space, " ", []), "return": (kVK_Return, "\r", []), "↩": (kVK_Return, "\r", []),
            "tab": (kVK_Tab, "\t", []), "⇥": (kVK_Tab, "\t", []),
            "escape": (kVK_Escape, "\u{1B}", []), "esc": (kVK_Escape, "\u{1B}", []), "⎋": (kVK_Escape, "\u{1B}", []),
            // The keypad's key, which is not the return key.
            "enter": (kVK_ANSI_KeypadEnter, "\u{03}", .numericPad), "⌤": (kVK_ANSI_KeypadEnter, "\u{03}", .numericPad),
            "delete": (kVK_Delete, special(.delete), []), "⌫": (kVK_Delete, special(.delete), []),
            "⌦": (kVK_ForwardDelete, special(.deleteForward), .function),
            "←": (kVK_LeftArrow, special(.leftArrow), [.function, .numericPad]),
            "→": (kVK_RightArrow, special(.rightArrow), [.function, .numericPad]),
            "↑": (kVK_UpArrow, special(.upArrow), [.function, .numericPad]),
            "↓": (kVK_DownArrow, special(.downArrow), [.function, .numericPad]),
            "home": (kVK_Home, special(.home), .function), "end": (kVK_End, special(.end), .function),
            "pageup": (kVK_PageUp, special(.pageUp), .function),
            "pagedown": (kVK_PageDown, special(.pageDown), .function),
        ]

        /// The key codes of `f1` to `f12`, in their order. Their characters follow one another from the first.
        private static let functionKeys = [
            kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12,
        ]

        private static let plain: [Character: Int] = [
            "a": kVK_ANSI_A, "b": kVK_ANSI_B, "c": kVK_ANSI_C, "d": kVK_ANSI_D, "e": kVK_ANSI_E, "f": kVK_ANSI_F,
            "g": kVK_ANSI_G, "h": kVK_ANSI_H, "i": kVK_ANSI_I, "j": kVK_ANSI_J, "k": kVK_ANSI_K, "l": kVK_ANSI_L,
            "m": kVK_ANSI_M, "n": kVK_ANSI_N, "o": kVK_ANSI_O, "p": kVK_ANSI_P, "q": kVK_ANSI_Q, "r": kVK_ANSI_R,
            "s": kVK_ANSI_S, "t": kVK_ANSI_T, "u": kVK_ANSI_U, "v": kVK_ANSI_V, "w": kVK_ANSI_W, "x": kVK_ANSI_X,
            "y": kVK_ANSI_Y, "z": kVK_ANSI_Z,
            "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5,
            "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
            "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket,
            "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon, "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma,
            ".": kVK_ANSI_Period, "/": kVK_ANSI_Slash, "`": kVK_ANSI_Grave,
        ]

        /// The held keys at the start of a word such as `⌘⇧`, and what is left of the word.
        ///
        /// For a key press the last character is always the key. For the held keys of a click, every sign counts.
        static func held(in word: Substring, keepingAKey: Bool = true) -> (
            flags: NSEvent.ModifierFlags, rest: Substring
        ) {
            var flags: NSEvent.ModifierFlags = []
            var rest = word
            // A sign written twice is not taken: it is left for the caller, who knows no key by that name.
            while let first = rest.first, let flag = modifiers[first], !flags.contains(flag),
                rest.count > (keepingAKey ? 1 : 0)
            {
                flags.insert(flag)
                rest = rest.dropFirst()
            }
            return (flags, rest)
        }

        init?(_ word: Substring) {
            let (held, rest) = Self.held(in: word)
            let name = rest.lowercased()
            if let key = Self.named[name] {
                (code, characters, flags) = (UInt16(key.code), key.characters, held.union(key.flags))
            } else if name.hasPrefix("f"), let number = Int(name.dropFirst()),
                (1...Self.functionKeys.count).contains(number)
            {
                let shown = Self.special(NSEvent.SpecialKey(rawValue: NSF1FunctionKey + number - 1))
                (code, characters, flags) = (UInt16(Self.functionKeys[number - 1]), shown, held.union(.function))
            } else if rest.count == 1, let letter = rest.lowercased().first, let code = Self.plain[letter] {
                // With shift held the system hands a letter over in upper case. What ⌥ and ⌃ would make of a
                // key depends on the keyboard layout and is not worked out here.
                let shown = held.contains(.shift) ? String(letter).uppercased() : String(letter)
                (self.code, characters, flags, isNamed) = (UInt16(code), shown, held, false)
            } else {
                return nil
            }
        }
    }
#endif
