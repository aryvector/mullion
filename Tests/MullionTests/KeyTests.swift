import AppKit
import Testing

@testable import Mullion

// SPEC section 7 writes a key as `.return`, `.delete` or `.command("n")`. CONTROLS, "Key chip": "Look:
// `text.small`, `color.muted`, in the system's own notation for keys (on the Mac: ⌘, ⌥, ⇧, ⌃). Spoken: the key
// in words: command S."

@MainActor @Suite struct Keys {
    @Test func aKeyIsShownInTheSystemsNotation() {
        #expect(Key.command("s").signs == "⌘S")
        #expect(Key("z", [.command, .shift]).signs == "⇧⌘Z")
        #expect(Key.tab.holding([.control, .shift]).signs == "⌃⇧⇥")
        #expect(Key("p", [.command, .option, .control, .shift]).signs == "⌃⌥⇧⌘P")
        #expect(Key.command(",").signs == "⌘,")
        #expect(Key.space.signs == "space" && Key.space.holding([.shift]).signs == "⇧space")
        #expect(Key.return.signs == "↩")
        #expect(Key.delete.signs == "⌫")
        #expect(Key.escape.signs == "⎋")
        #expect(Key.function(5).signs == "F5")
        #expect([Key.left, .right, .up, .down].map(\.signs) == ["←", "→", "↑", "↓"])
    }

    @Test func aKeyIsSpokenInWords() {
        #expect(Key.command("s").spoken == "command S")
        #expect(Key("z", [.command, .shift]).spoken == "shift command Z")
        #expect(Key.tab.holding(.control).spoken == "control tab")
        #expect(Key.return.spoken == "return")
        #expect(Key.space.spoken == "space")
        #expect(Key.left.holding(.option).spoken == "option left arrow")
        #expect(Key.function(12).spoken == "F12")
    }

    // CONTROLS, Key chip: "Spoken: the key in words". Every key the kit names, as the system's list of keys
    // names them by their place, is said in words, never as a sign: "command comma" for ⌘,.
    @MainActor @Test func everyKeyTheKitNamesIsSpokenInWords() {
        #expect(Key.command(",").spoken == "command comma" && Key.command(".").spoken == "command full stop")
        let keys = (0..<128).compactMap { SystemKeys.key(code: $0, held: 0) }
        #expect(Set(keys).count == 12 + 26 + 10 + 11 + 15 + 2)
        for key in keys {
            let spoken = key.spoken
            #expect(spoken.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " }, "\(key.signs) is said \(spoken)")
        }
    }

    // The same key is the same value however it was written, so that a key can be looked up.
    @Test func aKeyIsTheSameHoweverItIsWritten() {
        #expect(Key.command("N") == Key("n", .command))
        #expect(Key("z", [.shift, .command]) == Key.command("z").holding(.shift))
        #expect(Key.function(0) == Key.function(1))
        #expect(Key.function(40) == Key.function(12))
        #expect(Key.return != Key.keypadEnter)
    }

    @Test func aKeyChipShowsTheSignsSmallAndMutedAndSpeaksTheWords() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        let surface = Surface(look: look, size: CGSize(width: 200, height: 40))
        let node = Column { KeyChip(Key("z", [.command, .shift])) }.build()
        surface.adopt(node)
        surface.layoutSubtreeIfNeeded()
        let chip = try #require(node.children.first as? TextNode)
        // The signs are not words: the theme's lowercase does not reach them.
        #expect(chip.rows == ["⇧⌘Z"])
        #expect(chip.items.map(\.name) == ["shift command Z"])
        #expect(Double(chip.frame.height) == (look.theme[.textSmall] * look.theme[.lineHeightFactor]).rounded(.up))
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let muted = [look.theme[.muted].red, look.theme[.muted].green, look.theme[.muted].blue, 1].map {
            UInt8(($0 * 255).rounded())
        }
        #expect((0..<picture.height).contains { y in (0..<picture.width).contains { picture.pixel($0, y) == muted } })
    }

    // CONTROLS, "Key field": "The next key combination is taken." A key is named by what it writes without
    // shift: shift with 1 is ⇧1, never ⇧!.
    @Test func aKeyPressedWithShiftIsNamedByItsKeyNotByWhatItWrites() throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.shift, .command], timestamp: 0, windowNumber: 0,
                context: nil, characters: "!", charactersIgnoringModifiers: "!", isARepeat: false, keyCode: 18))
        // The key of code 18 writes "1" on the layouts that have the digits in their top row unshifted.
        let plain = try #require(event.characters(byApplyingModifiers: []))
        #expect(Key(event) == Key(Character(plain), [.shift, .command]))
        #expect(plain != "!")
    }
}

// SPEC 7: "A key that nothing takes does nothing and makes no sound." The system makes its sound when a key
// press falls off the end of the chain of responders (`noResponder(for:)` of the window). Read here: no
// press reaches that end, from a part and from a text field that is typed in. Not read: a sound the system's
// text view makes by itself for a key it has no use for.
@MainActor @Suite struct KeysNothingTakes {
    private final class Listening: NSWindow {
        var fell: [Selector] = []
        override func noResponder(for eventSelector: Selector) { fell.append(eventSelector) }
    }

    @Test(arguments: [false, true])
    func aKeyThatNothingTakesReachesNoEndOfTheChain(typing: Bool) throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        let surface = Surface(look: look, size: CGSize(width: 400, height: 300))
        let window = Listening(
            contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        let title = Value("take")
        surface.adopt(
            Column {
                Button("Add") {}
                TextField("Title", text: title)
            }.padding(.space6).build())
        surface.drawNow()
        window.makeFirstResponder(surface)
        surface.keyPressed(.tab)
        if typing { surface.keyPressed(.tab) }
        #expect((surface.editing != nil) == typing)
        #expect(window.firstResponder === (typing ? surface.editor : surface))
        // A letter no part has, a function key, forward delete at the end of the text, and page down in one
        // line.
        let keys: [(String, NSEvent.ModifierFlags, UInt16)] = [
            ("z", [], 6), ("\u{F70C}", [.function], 105), ("\u{F728}", [.function], 117),
            ("\u{F72D}", [.function], 121),
        ]
        for (letters, held, code) in keys {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                let event = try #require(
                    NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: held,
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false,
                        keyCode: code))
                window.sendEvent(event)
            }
        }
        // (A key let go falls off the chain in every app, without a sound.)
        #expect(!window.fell.contains(#selector(NSResponder.keyDown(with:))), "\(window.fell)")
        // The letter was typed where a field takes it, over the text that the tab key selected.
        #expect(surface.editor?.string == (typing ? "z" : nil))
    }
}
