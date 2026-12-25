import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Key field": "States: shows the current key; recording ("press the new keys"); ... refused (a key
// macOS keeps for itself, with the reason). Keys: return or space starts recording. The next key combination
// is taken. Escape cancels. Delete removes the shortcut. Spoken: "shortcut for split clip, command K, button"."

@MainActor @Suite struct KeyFields {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(@Parts _ parts: () -> [any Part]) -> (surface: Surface, fields: [KeyFieldNode]) {
        let surface = Surface(look: look, size: CGSize(width: 300, height: 200))
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func fields(_ node: Node) -> [KeyFieldNode] {
            ((node as? KeyFieldNode).map { [$0] } ?? []) + node.children.flatMap(fields)
        }
        return (surface, fields(root))
    }

    @Test func itShowsItsKeyAndIsSpokenAsAButtonWithTheKeyInWords() throws {
        let (_, fields) = show {
            KeyField("Shortcut for split clip", key: Value(Key.command("k")))
            KeyField("Shortcut for slip", key: Value(nil))
        }
        #expect(fields.map(\.resting) == ["⌘K", "none"])
        let items = fields.compactMap(\.items.first)
        #expect(items.map(\.name) == ["Shortcut for split clip", "Shortcut for slip"])
        #expect(items.map(\.value) == ["command K", "none"])
        for item in items {
            guard case .button = item.role else {
                Issue.record("\(item.name) is no button")
                continue
            }
        }
    }

    @Test func returnOrSpaceStartsRecordingAndTheNextKeysAreTaken() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.return))
        #expect(field.isRecording && field.resting == "press the new keys")
        #expect(field.items.first?.value == "Press the new keys" && surface.said == "Press the new keys")
        #expect(surface.keyPressed(Key("p", [.command, .shift])))
        #expect(key.value == Key("p", [.command, .shift]) && !field.isRecording)
        #expect(field.resting == "⇧⌘P" && surface.said == "shift command P")
        // A key with nothing held is a shortcut too, and so are space, return and delete while it records.
        for next in [Key("s"), .space, .return, .delete, .function(5), .left] {
            #expect(surface.keyPressed(.space))
            #expect(field.isRecording)
            #expect(surface.keyPressed(next))
            #expect(key.value == next && !field.isRecording)
        }
    }

    // SPEC 5: in a right-to-left window left is "after" for a control. A shortcut is the key on the keyboard: the one
    // pressed is the one that is recorded, shown and spoken, and the one the command runs from.
    @Test func inARightToLeftWindowTheKeyThatIsPressedIsTheOneTaken() throws {
        let key = Value<Key?>(nil)
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        surface.mirrored = true
        let field = try #require(fields.first)
        surface.focus(field)
        let turned = [Key.left, .right, Key.left.holding([.option, .shift]), Key.right.holding(.command)]
        for next in turned + [.up, Key("[")] {
            #expect(surface.keyPressed(.space) && field.isRecording)
            #expect(surface.keyPressed(next))
            #expect(key.value == next && field.resting == next.signs && surface.said == next.spoken)
        }
    }

    // A key may be offered to the window and then to the menu bar before it is a press: a command of the bar that has
    // the key would run, and the field go on listening. So the field takes it at the offer.
    @Test func aFieldThatRecordsTakesAKeyBeforeTheMenuBarDoes() throws {
        let key = Value<Key?>(nil)
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        let sign = try #require(UnicodeScalar(NSLeftArrowFunctionKey).map { String(Character($0)) })
        let press = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0,
                windowNumber: 0, context: nil, characters: sign, charactersIgnoringModifiers: sign, isARepeat: false,
                keyCode: 123))
        surface.focus(fields[0])
        #expect(!surface.performKeyEquivalent(with: press) && key.value == nil)
        surface.keyPressed(.space)
        #expect(surface.performKeyEquivalent(with: press) && key.value == .left)
        // Also where a command has the key: the field hears it and says whose it is, and the command runs once the
        // field no longer listens.
        var ran = 0
        surface.commands = CommandBook { [Command("clip.back", name: "back", key: .left) { ran += 1 }] }
        key.value = nil
        surface.keyPressed(.space)
        #expect(surface.performKeyEquivalent(with: press) && fields[0].problem != nil && ran == 0)
        surface.keyPressed(.escape)
        #expect(surface.performKeyEquivalent(with: press) && ran == 1)
    }

    @Test func aClickStartsRecordingAndASecondOneCallsItOff() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        let field = try #require(fields.first)
        let middle = CGPoint(x: field.frame.midX, y: field.frame.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(field.isRecording && surface.focused === field)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(!field.isRecording && key.value == .command("k"))
    }

    @Test func escapeAndLeavingCallRecordingOffAndKeepTheKey() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show {
            KeyField("Shortcut for split clip", key: key)
            Button("other") {}
        }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(surface.keyPressed(.escape))
        #expect(!field.isRecording && key.value == .command("k"))
        // Escape is taken only while it records.
        #expect(!surface.keyPressed(.escape))
        surface.keyPressed(.space)
        surface.keyPressed(.tab)
        #expect(!field.isRecording && key.value == .command("k") && surface.focused !== field)
    }

    @Test func deleteRemovesTheShortcut() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.delete))
        #expect(key.value == nil && fields.first?.resting == "none")
        key.value = Key("s")
        #expect(surface.keyPressed(.forwardDelete))
        #expect(key.value == nil)
        // With no shortcut there is nothing to remove, and the key goes on.
        #expect(!surface.keyPressed(.delete))
    }

    // "A refused key is not taken, the reason shows under the field, and the field goes on recording." The
    // key of the system's own menus, ⌃↩ unless the user moved it, never arrives as a key: the system calls
    // the window for a menu instead. A field that listens says why that press gave it no key.
    @Test func theSystemsMenuKeyPressedWhileAFieldListensIsRefusedWithAReason() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        // At rest the call is not the field's: it has no menu.
        #expect(!surface.menuAskedByKey() && field.problem == nil)
        surface.keyPressed(.space)
        #expect(surface.menuAskedByKey())
        let reason = "macOS keeps the key that opens a menu for itself. Choose another key."
        #expect(key.value == .command("k") && field.isRecording)
        #expect(field.problem == reason && surface.said == reason)
    }

    @Test func aRefusedKeyIsNotTakenAndTheReasonIsShownAndSpoken() throws {
        let key = Value<Key?>(.command("k"))
        let reason = "macOS keeps ⌘Q for itself. Choose another key."
        let (surface, fields) = show {
            KeyField("Shortcut for split clip", key: key) { $0 == .command("q") ? reason : nil }
        }
        let field = try #require(fields.first)
        let tall = field.frame.height
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(surface.keyPressed(.command("q")))
        surface.layoutSubtreeIfNeeded()
        // The message asks for another key, so the field goes on listening for it.
        #expect(key.value == .command("k") && field.isRecording)
        #expect(field.problem == reason && surface.said == reason)
        #expect(Double(field.frame.height) > Double(tall))
        #expect(field.items.count == 2 && field.items.last?.name == reason)
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        let bad = look.theme[.bad]
        #expect(
            picture.pixel(Int(field.frame.minX * 2), Int((field.frame.minY + field.ringBox.midY) * 2))
                == [bad.red, bad.green, bad.blue, bad.alpha].map { UInt8(($0 * 255).rounded()) })
        // The next key is taken, and the reason goes.
        surface.keyPressed(.command("j"))
        surface.layoutSubtreeIfNeeded()
        #expect(key.value == .command("j") && !field.isRecording)
        #expect(field.problem == nil && Double(field.frame.height) == Double(tall))
        // Escape after a refusal calls the recording off, and the reason goes with it.
        surface.keyPressed(.space)
        surface.keyPressed(.command("q"))
        #expect(field.problem == reason)
        surface.keyPressed(.escape)
        #expect(field.problem == nil && !field.isRecording && key.value == .command("j"))
    }

    // Spec section 7: the focus ring stands outside the control's edge, and ends above the reason under the field, also
    // where the two ways on stand under the reason.
    @Test(arguments: ["dark", "light", "dark-contrast", "light-contrast"], [false, true])
    func theFocusRingEndsAboveTheReason(theme: String, clashes: Bool) throws {
        look.choose(.pinned(theme))
        let (surface, fields) = show {
            KeyField(
                "Shortcut for split clip", key: Value(.command("k")),
                check: { _ in clashes ? nil : "Choose another key." }, clash: { _ in clashes ? "Join clips" : nil })
        }
        let field = try #require(fields.first)
        surface.focus(field)
        surface.keyPressed(.return)
        surface.keyPressed(.command("j"))
        surface.layoutSubtreeIfNeeded()
        let reason = try #require(field.problem)
        try #require(surface.focused === field && field.items.count == (clashes ? 4 : 2))
        var message = ProblemLines()
        message.lay(reason, width: field.frame.width, look.theme, look)
        let below = clashes ? 2 * max(look.theme[.sizeControl], look.theme[.sizeTarget]) : 0
        let lines = Double(message.rows.count) * look.theme.lineHeight(.textSmall)
        #expect(field.ring(in: look.theme).maxY <= field.frame.maxY - below - lines)
    }

    // CONTROLS, "Key field": "clash (names the command that has the key and offers to take it over or keep the
    // old one)".
    @Test func aKeyAnotherCommandHasIsOfferedToTakeOverOrToKeepTheOldOne() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show {
            KeyField("Shortcut for split clip", key: key, clash: { $0 == .command("j") ? "Join clips" : nil })
            Button("Other") {}
        }
        let field = try #require(fields.first)
        let tall = field.frame.height
        func record() {
            surface.focus(field)
            surface.keyPressed(.return)
            #expect(surface.keyPressed(.command("j")))
            surface.layoutSubtreeIfNeeded()
        }
        func click(_ item: Item) {
            let point = CGPoint(x: field.frame.minX + item.box.midX, y: field.frame.minY + item.box.midY)
            surface.pointerDown(at: point)
            surface.pointerUp(at: point)
            surface.layoutSubtreeIfNeeded()
        }
        record()
        // The key is shown and not taken yet; the field says whose it is and offers the two ways on.
        #expect(key.value == .command("k") && !field.isRecording && field.resting == "⌘J")
        #expect(
            field.items.map(\.name) == [
                "Shortcut for split clip", "⌘J is the key for Join clips.", "Take it over", "Keep the old one",
            ])
        #expect(field.items.map(\.value) == ["command J", "", "return", "escape"])
        #expect(
            surface.said
                == "⌘J is the key for Join clips. Press return to take it over, or escape to keep the old one.")
        #expect(Double(field.frame.height) > Double(tall))
        #expect(surface.keyPressed(.escape) && key.value == .command("k") && field.resting == "⌘K")
        surface.layoutSubtreeIfNeeded()
        #expect(field.items.count == 1 && Double(field.frame.height) == Double(tall))
        record()
        #expect(surface.keyPressed(.return) && key.value == .command("j") && field.items.count == 1)
        // The same two by a click, and leaving the field keeps the old one.
        key.value = .command("k")
        record()
        click(field.items[3])
        #expect(key.value == .command("k") && field.items.count == 1)
        record()
        click(field.items[2])
        #expect(key.value == .command("j") && field.items.count == 1)
        key.value = .command("k")
        record()
        surface.keyPressed(.tab)
        #expect(key.value == .command("k") && field.items.count == 1 && surface.focused !== field)
        // A key nobody has is taken at once.
        surface.focus(field)
        surface.keyPressed(.return)
        surface.keyPressed(.command("u"))
        #expect(key.value == .command("u") && field.items.count == 1)
    }

    // A control stays where it is: the field is as wide while it records as at rest.
    @Test func theFieldKeepsItsSizeWhileItRecords() throws {
        let (surface, fields) = show {
            Row {
                KeyField("Shortcut for split clip", key: Value(Key("s")))
                Button("after") {}
            }
        }
        let field = try #require(fields.first)
        let frame = field.frame
        #expect(frame.height == 24 && field.ringBox.height == 22)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        surface.layoutSubtreeIfNeeded()
        #expect(field.frame == frame)
    }

    @Test func aFieldThatIsOffRecordsNothing() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key, when: Value(false)) }
        let field = try #require(fields.first)
        let middle = CGPoint(x: field.frame.midX, y: field.frame.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        surface.keyPressed(.tab)
        #expect(!field.isRecording && surface.focused == nil && field.items.first?.isOff == true)
    }

    // The key changes elsewhere, as when another field takes it over: the field shows the new one.
    @Test func itFollowsItsValue() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Shortcut for split clip", key: key) }
        surface.drawNow()
        let before = surface.counts.draws
        key.value = nil
        surface.drawNow()
        #expect(fields.first?.resting == "none")
        #expect(surface.counts.draws > before)
    }

    // SPEC 7: "Keys the system keeps are refused." CONTROLS, "Key field": "refused (a key macOS keeps for itself,
    // with the reason)". A field the app gave no check of its own refuses them too.
    @Test func aKeyMacOSKeepsIsRefusedByAFieldWithoutACheck() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Second shortcut for split clip", key: key) }
        let field = try #require(fields.first)
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        let kept = Key.tab.holding(.command)
        #expect(surface.keyPressed(kept))
        #expect(key.value == .command("k") && field.isRecording)
        #expect(field.problem == Words.keyKept(kept.signs) && surface.said == Words.keyKept(kept.signs))
    }

    // SPEC 7: "A clash is never silent." CONTROLS, "Key field": "clash (names the command that has the key …)".
    // A field the app gave no way to take a key over refuses a key that a command of the app has, with the
    // command's name, and goes on listening: ⌘Q is Quit's.
    @Test func aKeyACommandHasIsRefusedWithItsNameByAFieldWithoutAClash() throws {
        let key = Value<Key?>(.command("k"))
        let (surface, fields) = show { KeyField("Second shortcut for split clip", key: key) }
        let book = CommandBook { [] }
        surface.commands = book
        let field = try #require(fields.first)
        let quit = try #require(book.command(for: .command("q")))
        let said = Words.keyOfRefused("⌘Q", quit.named(by: look.written))
        surface.keyPressed(.tab)
        surface.keyPressed(.space)
        #expect(surface.keyPressed(.command("q")))
        #expect(key.value == .command("k") && field.isRecording)
        #expect(field.problem == said && surface.said == said)
        // A key no command has is taken.
        #expect(surface.keyPressed(.command("j")))
        #expect(key.value == .command("j") && !field.isRecording && field.problem == nil)
    }
}
