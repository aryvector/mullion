import AppKit
import Testing

@testable import Mullion

// The demo app's first page, as a user meets it: by keys, by the screen reader's tree, and as pictures.
// SPEC sections 9, 13 and 18.

private let themes = ["dark", "light", "dark-contrast", "light-contrast"]
/// The title bar's height in the pixels of a shot: `size.bar` is 30 points in the bundled tokens, at scale 2.
private let barPixels = 60

/// A new folder for one test's settings.
func scratchFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-test-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@Suite struct DemoKeyboard {
    // SPEC 13: every action has a key path. The page's actions: wear a theme, follow the system, more contrast.
    @Test func everyThemeIsWornByItsKey() throws {
        let app = try DrivenApp()
        for (index, theme) in themes.enumerated() {
            try app.ok("key \(index + 1)")
            #expect(try app.stats()["theme"] == theme)
        }
    }

    @Test func moreContrastIsTurnedOnAndOffByItsKey() throws {
        let app = try DrivenApp()
        try app.ok("key 2")
        try app.ok("key c")
        #expect(try app.stats()["theme"] == "light-contrast")
        try app.ok("key c")
        #expect(try app.stats()["theme"] == "light")
    }

    // CONTROLS, "Where a test holds something no line says", Theme picker: "the "more contrast" switch is the one
    // control for it, and reads "on" while a twin is worn." The page's switch tells the same as the picker's,
    // and C changes what is worn.
    @Test func thePagesMoreContrastReadsOnWhileATwinIsWornAndCTakesItOff() throws {
        let app = try DrivenApp()
        func contrast() throws -> String? { try app.tree().first { $0.name == "more contrast" }?.value }
        try app.ok("key 3")
        #expect(try app.stats()["theme"] == "dark-contrast" && contrast() == "on")
        try app.ok("key c")
        #expect(try app.stats()["theme"] == "dark" && contrast() == "off")
        try app.ok("key c")
        #expect(try app.stats()["theme"] == "dark-contrast" && contrast() == "on")
    }

    // SPEC 6: "Only watchers redraw. A part redraws when a value it shows has changed." CONTROLS, Choice:
    // "`selected` value". The page's choice and switch show the theme that is worn, also when "switch theme"
    // wore it: the switch keeps "more contrast", so the row of the theme is selected, and the switch reads "on".
    @Test func thePagesChoiceFollowsSwitchTheme() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        try app.ok("key c")
        try app.ok("key ⇧⌘P")
        try app.ok("text \"switch theme\"")
        try app.ok("key return")
        #expect(try app.stats()["theme"] == "light-contrast")
        let tree = try app.tree()
        let taken = tree.filter { $0.role == "AXRadioButton" && $0.states.contains("selected") }
        #expect(taken.map(\.name) == ["light"])
        #expect(tree.first { $0.name == "more contrast" }?.value == "on")
    }

    @Test func followingTheSystemComesBackByItsKey() throws {
        let app = try DrivenApp()
        let followed = try #require(try app.stats()["theme"])
        #expect(followed == "dark" || followed == "light")
        try app.ok("key \(followed == "dark" ? 2 : 1)")
        #expect(try app.stats()["theme"] != followed)
        try app.ok("key 0")
        #expect(try app.stats()["theme"] == followed)
    }

    // The page's Choice and Switch are worked by the
    // keyboard alone. CONTROLS: "Tab and shift-tab always move on and back." Choice: "arrow keys move the
    // selection. Tab enters and leaves the whole group as one stop." Switch: "space flips it." "Its focus ring
    // is `line.focus` in `color.focus`, outside its edge."
    @Test func theTokensPageIsWorkedByTabArrowsAndSpace() throws {
        let app = try DrivenApp()
        try app.ok("key 2")
        try app.ok("wait")
        func focused() throws -> [TreeLine] {
            try app.tree().filter { $0.states.contains("focused") && $0.depth > 1 }
        }
        func shot(_ name: String) throws -> Picture {
            let file = app.folder.appendingPathComponent(name)
            try app.ok("shot \(file.path)")
            return try #require(Picture(file: file))
        }
        #expect(try focused().isEmpty)
        let before = try shot("before.png")
        try app.ok("key tab")
        try app.ok("wait")
        // The focus is on the group's taken option, and the ring stands outside the group's edge.
        #expect(try focused().map(\.name) == ["light"])
        let radios = try #require(try app.tree().first { $0.role == "AXRadioGroup" })
        let group = try #require(radios.box)
        let after = try shot("after.png")
        // `color.focus` of the light theme.
        let ring = try #require(try TokenSet.bundled().theme("light"))[.focus]
        let colour = [ring.red, ring.green, ring.blue, ring.alpha].map { UInt8(($0 * 255).rounded()) }
        let outside = (x: Int((group.minX - 3) * 2), y: Int(group.midY * 2))
        #expect(before.pixel(outside.x, outside.y) != colour)
        #expect(after.pixel(outside.x, outside.y) == colour)
        try app.ok("key ↓")
        #expect(try app.stats()["theme"] == "dark-contrast")
        // Space is not a key of a choice: nothing changes.
        try app.ok("key space")
        #expect(try app.stats()["theme"] == "dark-contrast")
        // Tab leaves the group as one stop, for the switch.
        try app.ok("key tab")
        #expect(try focused().map(\.name) == ["more contrast"])
        // CONTROLS, Theme picker: the switch "reads "on" while a twin is worn". Off, the twin gives way to its
        // theme; on again, the app's own setting wears the twin.
        #expect(try focused().first?.value == "on")
        try app.ok("key space")
        #expect(try focused().first?.value == "off" && app.stats()["theme"] == "dark")
        try app.ok("key space")
        #expect(try focused().first?.value == "on" && app.stats()["theme"] == "dark-contrast")
        try app.ok("key ⇧tab")
        #expect(try focused().map(\.name) == ["dark"])
        try app.ok("key ↓")
        #expect(try app.stats()["theme"] == "light-contrast")
        // Return is no key of a choice either, and the page has no main button.
        try app.ok("key return")
        #expect(try app.stats()["theme"] == "light-contrast")
        #expect(try focused().map(\.name) == ["light"])
        // A click gives the focus too: after one on the switch, space flips it again.
        let contrast = try #require(try app.tree().first { $0.name == "more contrast" })
        let place = try #require(contrast.box)
        try app.ok("click \(Int(place.midX)) \(Int(place.midY))")
        #expect(try focused().map(\.name) == ["more contrast"])
        #expect(try focused().first?.value == "off" && app.stats()["theme"] == "light")
        try app.ok("key space")
        #expect(try focused().first?.value == "on")
        // The page's own keys still work while a control has the focus.
        try app.ok("key 1")
        #expect(try app.stats()["theme"] == "dark-contrast")
    }

    // A page's key with ⌘, ⌃, ⌥ or ⇧ held is another command: it reaches the page and changes nothing.
    @Test(arguments: ["⌘2", "⌃2", "⌥2", "⌘⇧2", "⇧2", "⇧c"]) func aPageKeyWithAKeyHeldIsNotThePageKey(key: String) throws
    {
        let app = try DrivenApp()
        try app.ok("key 1")
        try app.ok("key \(key)")
        #expect(try app.stats()["theme"] == "dark")
    }

    // SPEC 7: a key that nothing takes does nothing.
    @Test func aKeyThatNothingTakesChangesNothing() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        let before = try app.stats()
        try app.ok("key z")
        try app.ok("key 9")
        let after = try app.stats()
        #expect(after["theme"] == "dark")
        #expect(after["draws"] == before["draws"])
    }

    // A switch of the theme, as the screen gets it: nothing asks the page to draw. The system draws what changed in
    // its next frame, the content and the window's own parts in one go, and then nothing more.
    @Test func aSwitchIsDrawnByTheSystemInOneFrame() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        try app.ok("wait")
        let before = try app.stats()
        let tiles = try #require(Int(before["tiles"] ?? ""))
        try app.ok("key 2")
        var after = try app.stats()
        let deadline = Date().addingTimeInterval(2)
        while after["drawn"] != "true", Date() < deadline {
            usleep(5000)
            after = try app.stats()
        }
        #expect(after["drawn"] == "true", "the system did not draw the switch within 2 s")
        Thread.sleep(forTimeInterval: 0.3)
        after = try app.stats()
        #expect(Int(after["frames"] ?? "") == (Int(before["frames"] ?? "") ?? 0) + 1)
        #expect(Int(after["draws"] ?? "") == (Int(before["draws"] ?? "") ?? 0) + tiles)
        #expect(after["theme"] == "light")
    }

    // A switch redraws every window within one frame, with no restart.
    @Test func aSwitchRedrawsThePageInOneFrameWithNoRestart() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        try app.ok("wait")
        let before = try app.stats()
        try app.ok("key 2")
        try app.ok("wait")
        let after = try app.stats()
        let tiles = try #require(Int(after["tiles"] ?? ""))
        #expect(Int(after["frames"] ?? "") == (Int(before["frames"] ?? "") ?? 0) + 1)
        #expect(Int(after["draws"] ?? "") == (Int(before["draws"] ?? "") ?? 0) + tiles)
        #expect(after["pid"] == before["pid"])
        #expect(after["pid"] == "\(app.processIdentifier)")
    }

    // SPEC 15, the memory lines: a layer holds 4 bytes a pixel. A layer whose first drawing is the system's own, as
    // in every app that no test drives, is given 8 bytes a pixel, twice the memory of every layer, unless the layer
    // names its format. So this app is left alone until the system has drawn it.
    @Test func aLayerTheSystemDrawsFirstHoldsFourBytesAPixel() throws {
        let app = try DrivenApp()
        // `stats` draws nothing itself: it is asked until the system has drawn.
        #expect(try app.comes { try $0.number("draws") > 0 })
        #expect(try app.stats()["layer-bits"] == "32")
    }

    // SPEC 15: with no input and no value changing, a window draws nothing.
    @Test func nothingIsDrawnWhileNothingChanges() throws {
        let app = try DrivenApp()
        try app.ok("wait")
        let before = try app.number("draws")
        Thread.sleep(forTimeInterval: 1)
        #expect(try app.number("draws") == before)
        // Wearing the theme that is already worn draws only the rows of choices, where the mark moves: on each
        // layer they lie on, that one part and no other, and not every layer of the window.
        let (worn, painted) = (try #require(try app.stats()["theme"]), try app.number("painted"))
        try app.ok("key \(worn == "dark" ? 1 : 2)")
        try app.ok("wait")
        let (layers, all) = (try app.number("draws") - before, try app.number("tiles"))
        let parts = try app.number("painted") - painted
        #expect(layers >= 1 && layers < all)
        #expect(parts == layers)
    }
}

/// What the page itself holds: the lines under the page's group, up to the window's own buttons.
private func pageItems(of app: DrivenApp) throws -> [TreeLine] {
    let tree = try app.tree()
    let page = try #require(tree.firstIndex { $0.depth == 1 && $0.role == "AXGroup" })
    return Array(tree[(page + 1)...].prefix { $0.depth > 1 })
}

/// A shot of the app's window, as a picture.
private func shot(_ app: DrivenApp, _ name: String) throws -> Picture {
    let file = app.folder.appendingPathComponent(name)
    try app.ok("shot \(file.path)")
    return try #require(Picture(file: file))
}

/// How many pixels of a box of the window differ between two shots.
private func changed(_ one: Picture, _ other: Picture, in box: CGRect) -> Int {
    (Int(box.minY * 2)..<Int(box.maxY * 2)).reduce(0) { sum, y in
        sum + (Int(box.minX * 2)..<Int(box.maxX * 2)).count { one.pixel($0, y) != other.pixel($0, y) }
    }
}

extension DemoKeyboard {
    // CONTROLS, "Text area", as built: "it scrolls inside its box at rest too, by the wheel or the trackpad". While
    // it has the keyboard the system's text view scrolls it, by every scroll of the driver.
    @Test func aTextAreaThatIsTypedInScrollsByEveryScroll() throws {
        let app = try DrivenApp(["--page", "fields", "--still"])
        try app.ok("wait")
        let box = try #require(try pageItems(of: app).first { $0.name == "Notes" }?.box)
        try app.ok("click \(Int(box.midX)) \(Int(box.midY))")
        var shots = [try shot(app, "start.png")]
        for (step, distance) in [-30, 30, -10].enumerated() {
            try app.ok("scroll 0 \(distance)")
            try app.ok("wait")
            shots.append(try shot(app, "scrolled-\(step).png"))
        }
        let moved = zip(shots, shots.dropFirst()).map { changed($0, $1, in: box) }
        #expect(moved.allSatisfy { $0 > 50 }, "\(moved)")
    }

    // A drag over a field that is typed in goes to the system's text view, which follows the pointer in a loop of its
    // own until the button is let go. It selects what it went over, as a drag in a system text field does: the letter
    // typed after it takes the place of the selection. The app answers.
    @Test(arguments: ["Height", "Filled", "Notes"])
    func aDragOnAFieldThatIsTypedInSelectsAndTheAppGoesOnAnswering(name: String) throws {
        let app = try DrivenApp(["--page", "fields", "--still"])
        try app.ok("wait")
        func field() throws -> TreeLine { try #require(try pageItems(of: app).first { $0.name == name }) }
        let rest = try #require(try field().box)
        try app.ok("click \(Int(rest.minX) + 4) \(Int(rest.midY))")
        // Typed in, the field is the text view's box: a number field's unit stands outside it.
        let box = try #require(try field().box)
        let before = try #require(try field().value)
        try app.ok("drag \(Int(box.minX) + 1) \(Int(box.midY)) \(Int(box.maxX) - 2) \(Int(box.midY))")
        try app.ok("text \"x\"")
        let after = try #require(try field().value)
        #expect(after.contains("x") && after.count < before.count, "\(before) became \(after)")
        try app.ok("wait")
    }

    // A drag on the unit of a field that is typed in is a step, as an arrow key is. The number it brings into the
    // range shows no problem, and escape after it keeps it, whether a key was typed before the drag or not.
    @Test func aDragOnTheUnitOfAFieldThatIsTypedInStepsItAsTheArrowsDo() throws {
        let app = try DrivenApp(["--page", "fields", "--still"])
        try app.ok("wait")
        func field(_ name: String) throws -> TreeLine { try #require(try pageItems(of: app).first { $0.name == name }) }
        func message() throws -> Bool { try pageItems(of: app).contains { $0.name.hasPrefix("This needs a number") } }
        /// Clicks the field: it is typed in. Answers the box it had at rest.
        func click(_ name: String) throws -> CGRect {
            let rest = try #require(try field(name).box)
            try app.ok("click \(Int(rest.minX) + 4) \(Int(rest.midY))")
            return rest
        }
        /// Drags over the unit, which stands between the text view's box and the end of the box at rest, on the text's
        /// line: the box at rest holds the message too, and its middle is no part of the field once that is gone.
        func dragUnit(_ name: String, in rest: CGRect, by distance: Int) throws {
            let text = try #require(try field(name).box)
            let (unit, line) = (Int((text.maxX + rest.maxX) / 2), Int(text.midY))
            try app.ok("drag \(unit) \(line) \(unit + distance) \(line)")
            try app.ok("wait")
        }
        // "Opacity" starts at 140 % with its message: dragged up, it stops at 100 and the message goes.
        #expect(try message())
        let opacity = try click("Opacity")
        try dragUnit("Opacity", in: opacity, by: 20)
        #expect(try field("Opacity").value == "100 %")
        #expect(try !message())
        // A typed number out of the range is held at its end on return, with no message, and dragged on from there.
        try app.ok("text \"150\"")
        try app.ok("key return")
        #expect(try field("Opacity").value == "100 %")
        #expect(try !message())
        try dragUnit("Opacity", in: opacity, by: -20)
        #expect(try field("Opacity").value != "100 %")
        #expect(try !message())
        // Escape after a drag keeps the dragged number, as after an arrow key, also with a key typed before it.
        for typing in [nil, "7"] {
            let height = try click("Height")
            if let typing { try app.ok("text \"\(typing)\"") }
            try dragUnit("Height", in: height, by: 20)
            let dragged = try field("Height").value
            try app.ok("key escape")
            #expect(try field("Height").value == dragged, "typed \(typing ?? "nothing")")
            try app.ok("key tab")
        }
    }

    // CONTROLS, "Collections" and "Table", by the keyboard alone, through the system's own key events: the
    // list, the tree, the heading row and the rows of the table, each a stop of the tab key.
    @Test func theListsPageIsWorkedByTheKeyboardAlone() throws {
        let app = try DrivenApp(["--page", "lists", "--still"])
        try app.ok("wait")
        func named(_ name: String, _ role: String) throws -> [TreeLine] {
            let page = try pageItems(of: app)
            let start = try #require(page.firstIndex { $0.role == role && $0.name == name })
            return Array(page[(start + 1)...].prefix { $0.depth > page[start].depth })
        }
        func selected(_ name: String, _ role: String) throws -> [String] {
            try named(name, role).filter { $0.states.contains("selected") }.map(\.name)
        }
        // The list: down moves, shift extends.
        try app.ok("key tab")
        try app.ok("key ↓")
        #expect(try selected("Kinds", "AXList") == ["lower third, 1"])
        try app.ok("key ⇧↓")
        #expect(try selected("Kinds", "AXList") == ["lower third, 1", "card, 2"])
        // The tree: left folds the title bar, right unfolds it and then goes to its first row.
        try app.ok("key tab")
        try app.ok("key ←")
        #expect(try named("Parts", "AXOutline").map(\.name) == ["window", "title bar", "body", "status line"])
        try app.ok("key →")
        try app.ok("key →")
        #expect(try selected("Parts", "AXOutline") == ["title text"])
        // The heading row: space turns the order of the names round; right and space sort by kind.
        try app.ok("key tab")
        try app.ok("key space")
        #expect(try named("Clips", "AXTable").map(\.name).first == "spring path, clip, 12:07")
        try app.ok("key →")
        try app.ok("key space")
        let headings = try pageItems(of: app).filter { $0.role == "AXButton/AXSortButton" }
        #expect(headings.map(\.value) == [nil, "sorted ascending", nil])
        #expect(try named("Clips", "AXTable").map(\.name).last == "intro take 3, voice, 00:48")
        // The rows: what was selected stays on its thing; return edits its name, return takes it.
        try app.ok("key tab")
        #expect(try selected("Clips", "AXTable") == ["intro take 3, voice, 00:48"])
        try app.ok("key return")
        try app.ok("text \"outro\"")
        try app.ok("key return")
        #expect(try selected("Clips", "AXTable") == ["outro, voice, 00:48"])
        // Escape leaves a cell as it was.
        try app.ok("key return")
        try app.ok("text \"gone\"")
        try app.ok("key escape")
        #expect(try selected("Clips", "AXTable") == ["outro, voice, 00:48"])
    }
}

@Suite struct DemoAccessibility {
    // SPEC 13: every control has a name, a role and a value.
    @Test func everyThingOnThePageHasARoleANameAndAValue() throws {
        let app = try DrivenApp()
        try app.ok("key 1")
        let page = try pageItems(of: app)
        // The heading and the worn theme, the group of five choices with its five, the switch, the sizes, the
        // colours, and the line that names the page's keys.
        #expect(page.count == 2 + 1 + 5 + 1 + 5 + 16 + 1)
        #expect(page.map(\.role).filter { $0 == "AXHeading" || $0 == "AXRadioGroup" }.count == 2)
        for line in page {
            #expect(!line.role.isEmpty && line.role != "-")
            #expect(!line.name.isEmpty, "an element of role \(line.role) has no name")
            // A heading and a group are what their name says; everything else has a value.
            if !["AXHeading", "AXRadioGroup"].contains(line.role) {
                #expect(line.value != nil, "\(line.name) has no value")
            }
            #expect(line.box != nil, "\(line.name) has no place")
        }
    }

    // SPEC 9: the page shows the values of the theme that is worn, from the tokens file.
    @Test(arguments: themes) func theColoursSpokenAreTheThemesOwn(theme: String) throws {
        let tokens = try TokenSet.bundled()
        let worn = try #require(tokens.theme(theme))
        let app = try DrivenApp()
        try app.ok("key \(try #require(themes.firstIndex(of: theme)) + 1)")
        let tree = try app.tree()
        #expect(tree.first { $0.name == "theme" }?.value == theme)
        for name in ["color.bg", "color.ink", "color.accent", "color.warn", "color.bad", "color.edge"] {
            let color = try #require(worn.color(named: name))
            let hex = String(
                format: "#%02x%02x%02x", Int((color.red * 255).rounded()), Int((color.green * 255).rounded()),
                Int((color.blue * 255).rounded()))
            #expect(tree.first { $0.name == name }?.value == hex)
        }
    }

    // SPEC 13, never colour alone: which theme is worn is a value, not only a colour.
    @Test func theWornThemeIsMarkedAsAValue() throws {
        let app = try DrivenApp()
        for (index, theme) in themes.enumerated() {
            try app.ok("key \(index + 1)")
            let options = try app.tree().filter { $0.role == "AXRadioButton" }
            #expect(options.filter { $0.value?.hasSuffix(", selected") == true }.map(\.name) == [theme])
            #expect(options.filter { $0.states.contains("selected") }.map(\.name) == [theme])
        }
        try app.ok("key c")
        // "More contrast" is a setting of its own beside the choice: a switch, not one more option.
        let contrast = try #require(try app.tree().first { $0.name == "more contrast" })
        #expect(contrast.role == "AXCheckBox/AXSwitch")
        // It read "on" while the twin light-contrast was worn (CONTROLS, Theme picker); C took it off.
        #expect(contrast.value == "off")
        #expect(try app.tree().filter { $0.value?.hasSuffix(", selected") == true }.count == 1)
    }

    // CONTROLS, "Text and marks", as a screen reader meets the text page: "heading, level 1, say hello", "the key
    // in words", "image, and its name", and a picture that failed says so.
    @Test func theTextPageIsSpokenAsHeadingsTextsKeysAndImages() throws {
        let app = try DrivenApp(["--page", "text"])
        try app.ok("wait")
        let page = try pageItems(of: app)
        #expect(page.filter { $0.role == "AXHeading" }.map(\.value) == ["1", "2", "2", "2"])
        #expect(page.contains { $0.role == "AXStaticText" && $0.name == "shift command Z" })
        // A text is spoken as written, whatever case the theme shows it in.
        #expect(page.contains { $0.role == "AXStaticText" && $0.name.hasPrefix("A paragraph is set") })
        // Every icon of the set, each with a name here, and four pictures.
        let images = page.filter { $0.role == "AXImage" }
        #expect(images.count == 37 + 4)
        #expect(images.allSatisfy { !$0.name.isEmpty && $0.box != nil })
        #expect(images.last?.name == "missing file")
        #expect(images.last?.value == "could not be shown")
        #expect(images.dropLast().allSatisfy { $0.value == nil })
    }

    // CONTROLS, "Collections", as a screen reader meets the lists page: "kinds, list, 4 items", then "label, 3,
    // 2 of 4, selected"; "title bar, level 2, expanded"; "clips, table, 3 rows, 3 columns", then "intro take 3,
    // voice, 00:48, row 2 of 3"; a heading: "name, sorted ascending, column heading".
    @Test func theListsPageIsSpokenAsAListATreeAndATable() throws {
        let app = try DrivenApp(["--page", "lists", "--still"])
        try app.ok("wait")
        let page = try pageItems(of: app)
        func rows(of name: String, _ role: String) throws -> [TreeLine] {
            let start = try #require(page.firstIndex { $0.role == role && $0.name == name })
            return Array(page[(start + 1)...].prefix { $0.depth > page[start].depth })
        }
        #expect(page.first { $0.role == "AXList" && $0.name == "Kinds" }?.value == "4 items")
        let kinds = try rows(of: "Kinds", "AXList")
        #expect(kinds.map(\.name) == ["window, 2", "label, 3", "lower third, 1", "card, 2"])
        #expect(kinds[1].value == "2 of 4" && kinds[1].states.contains("selected") && kinds[1].role == "AXRow")
        #expect(kinds.filter { $0.states.contains("selected") }.count == 1)
        let parts = try rows(of: "Parts", "AXOutline")
        #expect(parts.allSatisfy { $0.role == "AXRow/AXOutlineRow" })
        #expect(
            parts.map(\.value) == [
                "level 1, expanded, 1 of 2", "level 2, expanded, 1 of 2", "level 3, 1 of 2", "level 3, 2 of 2",
                "level 2, collapsed, 2 of 2", "level 1, 2 of 2",
            ])
        #expect(parts[1].name == "title bar" && parts[1].states.contains("selected"))
        #expect(page.first { $0.role == "AXTable" }?.value == "3 rows, 3 columns")
        let clips = try rows(of: "Clips", "AXTable")
        #expect(clips[1].name == "intro take 3, voice, 00:48" && clips[1].value == "row 2 of 3")
        #expect(clips[1].states.contains("selected"))
        let headings = page.filter { $0.role == "AXButton/AXSortButton" }
        #expect(headings.map(\.name) == ["Name", "Kind", "Length"])
        #expect(headings.map(\.value) == ["sorted ascending", nil, nil])
        // A list of 100,000 rows tells the rows that show, and how many there are.
        #expect(page.first { $0.name == "Numbers" }?.value == "100,000 items")
        #expect(try rows(of: "Numbers", "AXList").count < 20)
        // An empty list says what is missing.
        #expect(page.contains { $0.role == "AXStaticText" && $0.name == "No tasks yet" })
        // Its button adds a task, and the list shows it in place of the words.
        let add = try #require(page.first { $0.role == "AXButton" && $0.name == "Add a task" }?.box)
        try app.ok("click \(Int(add.midX)) \(Int(add.midY))")
        let after = try pageItems(of: app)
        #expect(after.first { $0.name == "Tasks" }?.value == "1 item")
        #expect(!after.contains { $0.name == "No tasks yet" })
        // Every action can be undone.
        try app.ok("key ⌘z")
        #expect(try pageItems(of: app).contains { $0.name == "No tasks yet" })
    }

    // CONTROLS, "Buttons", as a screen reader meets the buttons page: "duplicate, button", "save as preset,
    // button, command S", "export, default button", "stop, button", "snap, toggle button, on", "link".
    @Test func theButtonsPageIsSpokenAsButtonsTogglesAndLinks() throws {
        // Still: the bar beside "render" moves by itself, and its draws would be counted with the button's.
        let app = try DrivenApp(["--page", "buttons", "--still"])
        try app.ok("wait")
        let page = try pageItems(of: app)
        let buttons = page.filter { $0.role == "AXButton" }
        #expect(
            buttons.map(\.name) == [
                "Duplicate", "Add", "Save as preset", "Close", "Paste", "Export", "Publish", "Stop",
            ])
        #expect(buttons.first { $0.name == "Save as preset" }?.value == "command S")
        #expect(buttons.filter { $0.states.contains("default") }.map(\.name) == ["Export"])
        #expect(buttons.filter { $0.states.contains("off") }.map(\.name) == ["Paste", "Publish"])
        #expect(page.filter { $0.role == "AXCheckBox/AXToggle" }.map(\.value) == ["off", "on", "on"])
        #expect(page.filter { $0.role == "AXLink" }.map(\.name) == ["Show in folder", "Open the log"])
        // The pointer over a button draws that button again, and nothing when it moves on inside it.
        let duplicate = try #require(buttons.first?.box)
        let draws = try app.number("draws")
        let rest = try shot(app, "rest.png")
        try app.ok("move \(Int(duplicate.midX)) \(Int(duplicate.midY))")
        try app.ok("wait")
        let over = try app.number("draws")
        #expect(over > draws)
        // "What lies there shows that the pointer is over it": that button looks another way, the next one not.
        let lit = try shot(app, "over.png")
        #expect(changed(rest, lit, in: duplicate) > 0)
        #expect(changed(rest, lit, in: try #require(buttons[1].box)) == 0)
        try app.ok("move \(Int(duplicate.midX) + 2) \(Int(duplicate.midY))")
        try app.ok("wait")
        #expect(try app.number("draws") == over)
        // The main button by its key, then by the keyboard alone: it reads "stop" where it stood.
        let export = try #require(buttons.first { $0.name == "Export" }?.box)
        try app.ok("key ⌘e")
        try app.ok("wait")
        var now = try pageItems(of: app)
        #expect(now.contains { $0.name == "exporting: press stop, or escape while stop has the focus" })
        let stop = try #require(now.first { $0.role == "AXButton" && $0.box == export })
        #expect(stop.name == "Stop" && !stop.states.contains("default"))
        for _ in 0..<5 { try app.ok("key tab") }
        #expect(try pageItems(of: app).first { $0.states.contains("focused") }?.box == export)
        try app.ok("key escape")
        try app.ok("wait")
        now = try pageItems(of: app)
        #expect(now.contains { $0.name == "not exporting" })
        #expect(now.first { $0.role == "AXButton" && $0.box == export }?.name == "Export")
    }

    // CONTROLS, "Selecting" and "Ranges", as a screen reader meets the choices page.
    @Test func theChoicesPageIsSpokenWithRolesNamesAndValues() throws {
        let app = try DrivenApp(["--page", "choices"])
        try app.ok("wait")
        let page = try pageItems(of: app)
        #expect(page.filter { $0.role == "AXCheckBox" }.map(\.value) == ["not ticked", "ticked", "mixed", "ticked"])
        #expect(
            page.filter { $0.role == "AXRadioGroup" }.map(\.name) == [
                "Export preset", "Export preset, turned off", "Export preset of several, mixed", "What to export",
            ])
        #expect(page.filter { $0.role == "AXRadioButton" && $0.value?.hasSuffix(", selected") == true }.count == 3)
        #expect(page.filter { $0.role == "AXCheckBox/AXSwitch" }.map(\.value) == ["off", "on", "mixed", "on"])
        let sliders = page.filter { $0.role == "AXSlider" }
        #expect(sliders.map(\.name) == ["Opacity", "Zoom", "Opacity, turned off", "Opacity of several"])
        #expect(sliders.last?.value == "mixed")
        // A value is written as it is said: "60%", not 0.6 (SPEC 23).
        #expect(sliders.first?.value == "60%")
        #expect(
            page.filter { $0.role == "AXProgressIndicator" }.map(\.value) == ["42%", "working", "paused", "finished"])
        // A bar that failed is its message.
        #expect(page.contains { $0.role == "AXStaticText" && $0.name.hasPrefix("Problem: The export stopped") })
        #expect(page.first { $0.role == "AXLevelIndicator" }?.value == "minus 6 decibels")
        for line in page where !["AXHeading", "AXRadioGroup"].contains(line.role) {
            #expect(!line.name.isEmpty && line.box != nil, "\(line.role)")
        }
    }

    // SPEC 13: "The demo's choices page names its sliders, choices and meter so": with the name drawn before the
    // control, or over it, "as a text that is not spoken: the control says the name itself, once". So something is
    // drawn between each of these controls and what is told before it, where the tree has nothing.
    @Test func theChoicesPageDrawsTheNameOfEachRangeAndChoiceAndSaysItOnce() throws {
        let app = try DrivenApp(["--page", "choices", "--still"])
        try app.ok("wait")
        let page = try pageItems(of: app)
        let picture = try shot(app, "choices.png")
        let named = page.filter { ["AXSlider", "AXRadioGroup", "AXLevelIndicator"].contains($0.role) }
        #expect(named.count == 4 + 4 + 1)
        #expect(named.filter { $0.role == "AXLevelIndicator" }.map(\.name) == ["Level"])
        for control in named {
            #expect(page.count { $0.name == control.name } == 1, "\(control.name) is said more than once")
            let box = try #require(control.box)
            let others = page.compactMap(\.box).filter { $0 != box && !box.contains($0) }
            let gap: CGRect
            if control.name == "What to export" {
                let top = others.filter { $0.maxY <= box.minY }.map(\.maxY).max() ?? 0
                gap = CGRect(x: box.minX, y: top, width: box.width, height: box.minY - top)
            } else {
                let start =
                    others.filter { $0.maxX <= box.minX && $0.maxY > box.minY && $0.minY < box.maxY }
                    .map(\.maxX).max() ?? 0
                gap = CGRect(x: start, y: box.minY, width: box.minX - start, height: box.height)
            }
            let ground = picture.pixel(2, Int(box.midY * 2))
            let drawn = (Int(gap.minY * 2)..<Int(gap.maxY * 2)).reduce(0) { sum, y in
                sum + (Int(gap.minX * 2)..<Int(gap.maxX * 2)).count { picture.pixel($0, y) != ground }
            }
            #expect(drawn > 50, "\(control.name) has no name drawn in \(gap)")
        }
    }

    // CONTROLS, "Key field": "refused (a key macOS keeps for itself, with the reason)". The keys page refuses
    // ⌘Q. Spec section 23: a press with ⌘ held reaches the part with the focus before any menu, in a window
    // of the test driver as in the front window; the app does not quit.
    @Test func aKeyFieldTakesAPressWithCommandHeldBeforeAnyMenu() throws {
        let app = try DrivenApp(["--page", "keys"])
        try app.ok("wait")
        try app.ok("key tab")
        try app.ok("key return")
        #expect(try pageItems(of: app).first { $0.states.contains("focused") }?.value == "Press the new keys")
        try app.ok("key ⌘q")
        try app.ok("wait")
        var page = try pageItems(of: app)
        #expect(page.contains { $0.role == "AXStaticText" && $0.name.hasPrefix("macOS keeps ⌘Q") })
        // The reason asks for another key, and the field goes on listening for it.
        #expect(page.first { $0.states.contains("focused") }?.value == "Press the new keys")
        // A key a command has reaches the field too, before the menu: the field names the command and goes on
        // listening (SPEC 7: "A clash is never silent").
        try app.ok("key ⌘⇧p")
        page = try pageItems(of: app)
        #expect(page.contains { $0.role == "AXStaticText" && $0.name.hasPrefix("⇧⌘P is the key for") })
        #expect(page.first { $0.states.contains("focused") }?.value == "Press the new keys")
        try app.ok("key ⌘j")
        page = try pageItems(of: app)
        #expect(page.first { $0.states.contains("focused") }?.value == "command J")
        #expect(!page.contains { $0.name.hasPrefix("macOS keeps") || $0.name.hasPrefix("⇧⌘P is") })
        // Not recording, the same press is the menu's again.
        try app.write(["key ⌘q"])
        #expect(app.hasEnded(within: 5))
    }

    // SPEC 13, "Keyboard": "Tab and shift-tab move between controls in reading order." A window starts with
    // the keyboard at no part, also where a text area keeps a text view of the system's: the first key typed
    // changes nothing, and the first tab goes to the first control of the page. One part has the focus then,
    // and the tree marks that one alone.
    @Test(arguments: [("fields", "Empty"), ("keys", "Shortcut for split clip")])
    func aWindowStartsWithTheKeyboardAtNoPart(page: String, first: String) throws {
        let app = try DrivenApp(["--page", page])
        try app.ok("wait")
        #expect(try app.tree().filter { $0.states.contains("focused") && $0.depth > 1 }.isEmpty)
        let before = try app.tree().map(\.value)
        try app.ok("key x")
        #expect(try app.tree().map(\.value) == before)
        try app.ok("key tab")
        #expect(try app.tree().filter { $0.states.contains("focused") }.map(\.name) == [first])
    }

    // SPEC 18: "Focus order equals reading order"; SPEC 13: "Tab and shift-tab move between controls in reading
    // order." On every page of the demo tab goes down the tree the screen reader reads, never back up, until it
    // comes round to the first stop, and no control that can be worked is passed over. Shift-tab goes the same way
    // back.
    @Test(arguments: [
        "tokens", "layout", "text", "buttons", "choices", "fields", "keys", "lists", "commands", "shortcuts", "look",
        "panels", "messages", "more", "own", "hello",
    ])
    func tabGoesDownTheTreeOnEveryPage(page: String) throws {
        let app = try DrivenApp(["--page", page, "--still"])
        try app.ok("wait")
        func focused() throws -> (place: Int, line: TreeLine)? {
            let tree = try app.tree()
            let places = tree.indices.filter { tree[$0].depth > 1 && tree[$0].states.contains("focused") }
            #expect(places.count <= 1, "\(places.map { tree[$0].name }) have the focus")
            return places.first.map { ($0, tree[$0]) }
        }
        func walk(_ key: String) throws -> [(place: Int, line: TreeLine)] {
            var stops: [(place: Int, line: TreeLine)] = []
            while stops.count < 200 {
                try app.ok("key \(key)")
                guard let stop = try focused() else { break }
                if let first = stops.first, first.place == stop.place, first.line.name == stop.line.name { break }
                stops.append(stop)
            }
            return stops
        }
        let stops = try walk("tab")
        let places = stops.map(\.place)
        #expect(places == places.sorted() && Set(places).count == places.count, "\(stops.map(\.line.name))")
        // The walk ended on the first stop: shift-tab goes on from there, to the last.
        let back = try walk("⇧tab")
        #expect(Array(back.map(\.line.name).reversed()) == stops.map(\.line.name))
        let worked = ["AXCheckBox", "AXCheckBox/AXSwitch", "AXSlider", "AXTextArea", "AXTextField", "AXPopUpButton"]
        for line in try app.tree() where worked.contains(line.role) && !line.states.contains("off") {
            #expect(stops.contains { $0.line.name == line.name }, "tab passes over \(line.role) \(line.name)")
        }
    }

    // SPEC section 1, "What the library adds, with no code from you": "Return in the field takes the typed
    // text, then presses the main button", and "the field is announced as "your name, text field", the button
    // as "greet, button"". The demo's page `hello` is that window.
    @Test func theSmallWindowOfTheSpecsFirstSectionGreets() throws {
        let app = try DrivenApp(["--page", "hello"])
        try app.ok("wait")
        let before = try app.tree()
        #expect(before.contains { $0.role == "AXTextField" && $0.name == "your name" })
        #expect(before.contains { $0.role == "AXButton" && $0.name == "greet" })
        #expect(before.contains { $0.role == "AXHeading" && $0.name == "say hello" })
        #expect(before.contains { $0.name == "type a name, then press return" })
        #expect(try app.number("width") == 360)
        try app.ok("key tab")
        try app.ok("text \"world\"")
        try app.ok("key return")
        try app.ok("wait")
        #expect(try app.tree().contains { $0.name == "hello, world" })
    }

    // SPEC 5: "Nothing ever overlaps or is cut without a way to reach it", and with text grown "nothing is
    // clipped". SPEC 7: command search shows a command's `offHint` "while `when` is off". The window of page
    // `hello` is 360 points wide and too short for ten rows: the search lies inside it, fewer rows show, and the
    // line under them still gives the reason of the lit command that cannot run.
    @Test func commandSearchInASmallWindowLiesInsideItAndSaysWhyACommandIsOff() throws {
        let app = try DrivenApp(["--page", "hello"])
        try app.ok("wait")
        for step in ["the theme's size", "the largest text step"] {
            if step != "the theme's size" {
                // T takes the next of the four steps; the last of them is the largest.
                for _ in 0..<4 { try app.ok("key t") }
                try app.ok("wait")
            }
            try app.ok("key ⇧⌘P")
            try app.ok("wait")
            try app.ok("text \"undo\"")
            try app.ok("wait")
            let tree = try app.tree()
            let window = try #require(tree.first { $0.role.hasPrefix("AXWindow") }?.box)
            let off = try #require(tree.first { $0.name == "Undo" && $0.states.contains("off") }, "\(step)")
            #expect(off.states.contains("selected"), "\(step)")
            let reason = try #require(tree.first { $0.role == "AXStaticText" && $0.name == "Nothing to undo." })
            let field = try #require(tree.first { $0.role == "AXTextField/AXSearchField" }?.box)
            let list = try #require(tree.first { $0.role == "AXList" && $0.name == "Commands" }?.box)
            for (part, box) in [("field", field), ("list", list), ("reason", try #require(reason.box))] {
                #expect(window.contains(box), "\(step): the \(part) at \(box) lies outside the window at \(window)")
            }
            try app.ok("key escape")
            try app.ok("wait")
        }
    }

    // CONTROLS, "Text field": "Escape puts back the text the field had when it got focus", and its keys are
    // "the system's own editing keys, selection, undo". SPEC 16: "Mullion never crashes." A text put back by
    // escape is no step of the typing: undo after it finds nothing to take back, and the text stays.
    @Test func undoAfterEscapeLeavesTheTextThatWasPutBack() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        let field = try #require(try pageItems(of: app).first { $0.role == "AXTextField" && $0.name == "Filled" })
        let box = try #require(field.box)
        try app.ok("click \(box.midX) \(box.maxY - 12)")
        try app.ok("key ⌘A")
        try app.ok("text \"abc\"")
        try app.ok("key escape")
        try app.ok("key ⌘Z")
        try app.ok("wait")
        #expect(try pageItems(of: app).first { $0.name == "Filled" }?.value == "the spring path")
        #expect(try app.tree().contains { $0.name == "filled holds: the spring path" })
    }

    // CONTROLS, "Text field": what is typed stays as it is typed, in a running app: two hyphens are no long dash, and two
    // spaces no full stop.
    @Test func aCommandTypedKeyByKeyStaysAsItIsTyped() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        let field = try #require(try pageItems(of: app).first { $0.role == "AXTextField" && $0.name == "Filled" })
        let box = try #require(field.box)
        try app.ok("click \(box.midX) \(box.maxY - 12)")
        try app.ok("key ⌘A")
        for key in ["g", "o", "space", "-", "-", "a", "space", "o", "m", "w", "space", "space", "b", "space"] {
            try app.ok("key \(key)")
        }
        try app.ok("wait")
        #expect(try pageItems(of: app).first { $0.name == "Filled" }?.value == "go --a omw  b ")
    }

    // CONTROLS, "Mixed": "the first change sets the value for all of them". A return gave the things one
    // text. Undo after it does not go back to the empty text the field started with, which was no thing's
    // text: leaving the field then would give every thing an empty one. SPEC 6: "Changes made outside a
    // command, such as typing in a field, are not a step. A text field has its own undo while you type in
    // it." The return ended the typing, and the demo's field is no command: so ⌘Z here takes nothing back,
    // and the field reads the taken text right after it and after it is left.
    @Test func undoAfterAReturnInAMixedFieldLeavesTheTextThatWasTaken() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        let field = try #require(try pageItems(of: app).first { $0.role == "AXTextField" && $0.name == "Mixed" })
        let box = try #require(field.box)
        #expect(field.value == "mixed")
        try app.ok("click \(box.midX) \(box.maxY - 12)")
        try app.ok("text \"hey\"")
        try app.ok("key return")
        func mixed() throws -> String? {
            try app.ok("wait")
            return try pageItems(of: app).first { $0.role == "AXTextField" && $0.name == "Mixed" }?.value
        }
        try app.ok("key ⌘Z")
        #expect(try mixed() == "hey")
        try app.ok("key tab")
        #expect(try mixed() == "hey")
    }

    // CONTROLS, "Escape": "A field of things that differed, and a number field, go back to what stood before
    // the typing", also after a return. Before the typing the things differed: the demo's fields read "mixed"
    // again.
    @Test(arguments: ["AXTextField", "AXIncrementor"])
    func escapeAfterAReturnInAMixedFieldOfTheDemoShowsMixedAgain(role: String) throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        func mixed() throws -> TreeLine? {
            try app.ok("wait")
            return try pageItems(of: app).first { $0.role.hasPrefix(role) && $0.name == "Mixed" }
        }
        let field = try #require(try mixed())
        let box = try #require(field.box)
        #expect(field.value == "mixed")
        try app.ok("click \(box.midX) \(box.maxY - 12)")
        try app.ok("text \"12\"")
        try app.ok("key return")
        #expect(try mixed()?.value != "mixed")
        try app.ok("key escape")
        try app.ok("key tab")
        #expect(try mixed()?.value == "mixed")
    }

    // CONTROLS, "Slider": "A click on its number lets the user type it, as it is shown." A double click there
    // is a click that opens the number and a second one into the text view that is then open: it takes the
    // number as a word, and the app answers on (SPEC 16: Mullion never hangs).
    @Test func aDoubleClickOnASlidersNumberOpensItAndTakesItAsAWord() throws {
        let app = try DrivenApp(["--page", "choices"])
        try app.ok("wait")
        let slider = try #require(try pageItems(of: app).first { $0.role == "AXSlider" && $0.name == "Opacity" })
        let box = try #require(slider.box)
        try app.ok("double click \(box.maxX - 12) \(box.midY)")
        try app.ok("wait")
        try app.ok("text \"40\"")
        try app.ok("key return")
        #expect(try pageItems(of: app).first { $0.role == "AXSlider" && $0.name == "Opacity" }?.value == "40%")
    }

    // CONTROLS, "Text field": "Pointer: click to place the cursor, double-click for a word". The field holds
    // "the spring path"; what is typed after the double-click takes the word's place.
    @Test func aDoubleClickInATextFieldTakesAWord() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        let field = try #require(try pageItems(of: app).first { $0.role == "AXTextField" && $0.name == "Filled" })
        let box = try #require(field.box)
        #expect(field.value == "the spring path")
        // Inside the second of three words, on the line of text: the field's name stands above it.
        try app.ok("double click \(Int(box.minX + box.width * 0.4)) \(Int(box.maxY - 12))")
        try app.ok("text \"x\"")
        try app.ok("wait")
        let after = try pageItems(of: app).first { $0.role == "AXTextField" && $0.name == "Filled" }
        #expect(after?.value == "the x path")
    }

    // CONTROLS, "Colour field": typed, chosen from the theme's colours, spoken as a colour.
    @Test func aColourFieldIsWorkedByTheKeyboard() throws {
        let app = try DrivenApp(["--page", "keys"])
        try app.ok("wait")
        var page = try pageItems(of: app)
        let wells = page.filter { $0.role == "AXColorWell" }
        #expect(wells.map(\.name) == ["Fill", "Edge", "Mixed", "Off"])
        #expect(wells.map(\.value) == ["red 198, green 255, blue 0", "accent", "mixed", "accent"])
        for _ in 0..<4 { try app.ok("key tab") }
        try app.ok("text \"255, 0, 0\"")
        try app.ok("key return")
        try app.ok("wait")
        // What was typed is the field's colour now, spoken as a colour while it has the cursor (CONTROLS, "Colour
        // field": "Spoken: … 'fill, colour, red 198, green 255, blue 0'").
        #expect(try pageItems(of: app).first { $0.name == "Fill" }?.value == "red 255, green 0, blue 0")
        try app.ok("key ↓")
        try app.ok("wait")
        page = try pageItems(of: app)
        let menu = page.filter { $0.role == "AXMenuItem" }
        // The menu opens under the field and shows as many rows as the window has room for; the keys bring
        // the others into view.
        #expect(menu.count > 3 && menu.first?.name == "bg")
        #expect(menu.allSatisfy { withoutPlace($0.value ?? "").isEmpty })
        try app.ok("key end")
        try app.ok("wait")
        #expect(try pageItems(of: app).last { $0.role == "AXMenuItem" }?.name == "Colour picker…")
        try app.ok("key w")
        try app.ok("key return")
        try app.ok("key tab")
        try app.ok("wait")
        page = try pageItems(of: app)
        #expect(page.first { $0.role == "AXColorWell" }?.value == "warn")
        #expect(!page.contains { $0.role == "AXMenuItem" })
    }

    // The demo app shows every control in every state and theme, and a control missing from it is not finished. What
    // a screen reader can tell of a state: at rest, turned off, and mixed where the control can be. The looks of the
    // states are the pictures' to hold.
    @Test(arguments: [
        "text AXStaticText rest", "text AXHeading rest", "text AXImage rest",
        "buttons AXButton rest off default", "buttons AXCheckBox/AXToggle rest off", "buttons AXLink rest off",
        "buttons AXProgressIndicator rest",
        "choices AXCheckBox rest off mixed", "choices AXCheckBox/AXSwitch rest off mixed",
        "choices AXRadioButton rest off selected", "choices AXRadioGroup rest mixed",
        "choices AXSlider rest off mixed", "choices AXProgressIndicator rest", "choices AXLevelIndicator rest",
        "fields AXTextField rest off mixed", "fields AXTextArea rest off", "fields AXIncrementor rest off mixed",
        "fields AXTextField/AXSearchField rest off", "fields AXPopUpButton rest off mixed",
        "keys AXButton rest off", "keys AXColorWell rest off mixed",
        "commands AXButton rest off", "commands AXCheckBox/AXToggle rest", "commands AXRadioGroup rest",
        "commands AXRadioButton rest off selected", "commands AXList rest", "shortcuts AXTable rest",
        "shortcuts AXButton rest off", "shortcuts AXPopUpButton rest", "shortcuts AXTextField/AXSearchField rest",
        "look AXList rest", "look AXPopUpButton rest", "look AXRadioButton rest selected",
        "look AXCheckBox/AXSwitch rest",
        "panels AXGroup rest", "panels AXRadioButton/AXTabButton rest selected", "panels AXMenuButton rest",
        "panels AXSplitter rest", "panels AXButton rest", "panels AXList rest",
        "messages AXStaticText rest", "messages AXButton rest off", "messages AXLink rest",
    ])
    func theDemoShowsEveryControlAtRestOffAndMixed(wanted: String) throws {
        // A page, a role, and the states that page shows it in.
        let words = wanted.split(separator: " ").map(String.init)
        let (page, role, states) = (words[0], words[1], words.dropFirst(2))
        let app = try DrivenApp(["--page", page])
        try app.ok("wait")
        let items = try pageItems(of: app)
        let found = items.enumerated().filter { $0.element.role == role }
        for state in states {
            let shown = found.contains { index, item in
                switch state {
                case "rest": return !item.states.contains("off")
                case "mixed" where role == "AXRadioGroup":
                    // A group of options is mixed when none of its own is taken.
                    let own = items[(index + 1)...].prefix { $0.depth > item.depth }
                    return !own.isEmpty && !own.contains { $0.states.contains("selected") }
                case "mixed": return item.value == "mixed"
                default: return item.states.contains(state)
                }
            }
            #expect(shown, "the \(page) page shows no \(role) that is \(state)")
        }
    }

    // The demo app shows every control in every state and theme. What an app adds itself has a page: a part in the
    // title bar, several rows selected in a tree and a table, the library's command search under the app's name and
    // key, a command that says why it is off, commands made from a list, and a row of the app's own in command
    // search, a choice whose every option has a hint, and a dialog. The four themes are the four pictures `more-…`.
    // The further window that "Inspector" opens and the settings with their shortcut set are windows of their own,
    // which the driver's tree does not list: they are read in the process, by
    // `Windows.aFurtherWindowIsOpenWhileItsValueSaysSo` and the suite `ShortcutsEditors`.
    @Test func thePageOfWhatAnAppAddsShowsIt() throws {
        let app = try DrivenApp(["--page", "more", "--still"])
        try app.ok("wait")
        let rest = try app.tree()
        #expect(rest.contains { $0.role == "AXCheckBox/AXToggle" && $0.name == "Inspector" })
        // The app's part stands in the title bar, above the page and at the window's end, and tab reaches
        // it first. The line at the foot says what it does, and then what the option of the choice is for.
        let window = try #require(rest.first { $0.role.hasPrefix("AXWindow") }?.box)
        let inspector = try #require(rest.first { $0.name == "Inspector" }?.box)
        let heading = try #require(rest.first { $0.role == "AXHeading" }?.box)
        #expect(inspector.maxY <= heading.minY && inspector.maxX > window.maxX - 16)
        func said(_ text: String) throws -> Bool {
            try app.ok("wait")
            return try app.tree().contains { $0.role == "AXStaticText" && $0.name == text }
        }
        try app.ok("key tab")
        #expect(try said("Inspector, Opens a small window beside this one."))
        try app.ok("key tab")
        #expect(try said("medium, Fits a laptop."))
        try app.ok("key →")
        #expect(try said("large, Fits a wall."))
        // The dialog: its question, the way out by escape and the answer return gives.
        let send = try #require(rest.first { $0.name == "Send the report…" }?.box)
        try app.ok("click \(send.midX) \(send.midY)")
        try app.ok("wait")
        let asked = try app.tree()
        #expect(asked.contains { $0.role == "AXGroup/AXDialog" && $0.name == "Send the report?" })
        #expect(asked.contains { $0.name == "Not now" && $0.value == "escape" })
        #expect(asked.contains { $0.name == "Send" && $0.states.contains("default") })
        try app.ok("key escape")
        try app.ok("wait")
        #expect(!(try app.tree().contains { $0.role == "AXGroup/AXDialog" }))
        let chosen = rest.filter { $0.states.contains("selected") && $0.role.hasPrefix("AXRow") }.map(\.name)
        #expect(chosen == ["title bar", "body", "boat scene, 04:12", "spring path, 12:07"])
        try app.ok("key ⌘K")
        try app.ok("wait")
        let search = try app.tree()
        // Twenty-three commands, the library's without "switch theme", and the app's one row. The library's
        // three of the window, minimise, zoom and full screen, push the rows that are off past the ten that show.
        #expect(search.contains { $0.role == "AXList" && $0.name == "Commands" && $0.value == "24 items" })
        #expect(search.contains { $0.name == "Find a command" && $0.value == "View, command K" })
        #expect(search.contains { $0.name == "Bring to the back" })
        #expect(!search.contains { $0.name == Words.switchTheme })
        // SPEC 7: a command "that can be off says why …, and command search shows the reason".
        try app.ok("text \"clear\"")
        #expect(try app.tree().contains { $0.name == "Clear the line" && $0.states.contains("off") })
        #expect(try said("The line is empty."))
    }

    // SPEC 8 through the driver, by keys alone: "next panel", space on a title, left and right on tabs, a
    // key for each workspace. What a screen reader is told changes with each.
    @Test func thePanelsPageIsWorkedByTheKeyboardAlone() throws {
        let app = try DrivenApp(["--page", "panels"])
        try app.ok("wait")
        func tabs() throws -> [String] {
            try app.tree().filter { $0.role == "AXRadioButton/AXTabButton" }.map {
                $0.name + ($0.states.contains("selected") ? ", selected" : "")
            }
        }
        func arrows() throws -> [String] {
            try app.tree().filter { $0.role == "AXButton" && $0.name.contains("old ") }.map(\.name)
        }
        #expect(try tabs() == ["edit", "design, selected", "export", "stage, selected", "motion"])
        #expect(try arrows() == ["Fold kinds", "Unfold themes", "Fold stage", "Fold parts"])
        #expect(try app.tree().contains { $0.role == "AXMenuButton" && $0.name == "Layout" })
        // ⌃⇥ goes to the title of the first panel, and space folds it and opens it, in place.
        try app.ok("key ⌃tab")
        try app.ok("key space")
        try app.ok("wait")
        #expect(try arrows() == ["Unfold kinds", "Unfold themes", "Fold stage", "Fold parts"])
        try app.ok("key space")
        try app.ok("wait")
        #expect(try arrows() == ["Fold kinds", "Unfold themes", "Fold stage", "Fold parts"])
        // On to the tabs of the middle area: right brings the next tab to the front.
        func focused() throws -> [String] {
            try app.tree().filter { $0.states.contains("focused") }.map(\.name)
        }
        try app.ok("key ⌃tab")
        #expect(try focused() == ["themes"])
        try app.ok("key ⌃tab")
        #expect(try focused() == ["stage"])
        try app.ok("key →")
        #expect(try focused() == ["motion"])
        try app.ok("wait")
        #expect(try tabs() == ["edit", "design, selected", "export", "stage", "motion, selected"])
        // A workspace by its key.
        try app.ok("key ⌥⇧1")
        try app.ok("wait")
        #expect(try tabs() == ["edit, selected", "design", "export"])
        #expect(try arrows() == ["Fold viewer", "Fold timeline"])
    }

    // SPEC 18: the demo shows every control in every state: on the lists page the empty list of tasks takes a
    // kind dragged onto it (CONTROLS, "Empty state").
    @Test func theListsPageHasAnEmptyAreaThatTakesARowDraggedOntoIt() throws {
        let app = try DrivenApp(["--page", "lists", "--still"])
        try app.ok("wait")
        let page = try pageItems(of: app)
        let row = try #require(page.first { $0.role == "AXRow" && $0.name == "window, 2" }?.box)
        let area = try #require(page.first { $0.name == "No tasks yet" }?.box)
        try app.ok("drag \(Int(row.midX)) \(Int(row.midY)) \(Int(area.midX)) \(Int(area.midY))")
        try app.ok("wait")
        let after = try pageItems(of: app)
        #expect(after.first { $0.role == "AXList" && $0.name == "Tasks" }?.value == "1 item")
        #expect(after.contains { $0.name == "task for window" })
    }

    // SPEC 23: the keys held with a drag arrive with it. A number field steps ten times as far with shift.
    @Test func keysHeldWithADragArriveWithIt() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        func height() throws -> (number: Double, box: CGRect) {
            let item = try #require(try pageItems(of: app).first { $0.name == "Height" })
            let digits = (item.value ?? "").prefix { $0.isNumber }
            return (try #require(Double(digits)), try #require(item.box))
        }
        let (start, box) = try height()
        let (x, y) = (Int(box.minX) + 30, Int(box.midY))
        try app.ok("drag \(x) \(y) \(x + 16) \(y)")
        try app.ok("wait")
        let plain = try height().number
        try app.ok("drag \(x) \(y) \(x + 16) \(y) ⇧")
        try app.ok("wait")
        let held = try height().number
        #expect(plain > start && held - plain == 10 * (plain - start), "\(start), \(plain), \(held)")
    }

    // SPEC 5: "a right-to-left language mirrors the window without changes to app code."
    @Test func aRightToLeftLanguageMirrorsTheWindow() throws {
        func choice(_ app: DrivenApp) throws -> (box: CGRect, width: Double) {
            try app.ok("wait")
            let line = try #require(try pageItems(of: app).first { $0.role == "AXRadioGroup" })
            return (try #require(line.box), try app.number("width"))
        }
        let usual = try choice(try DrivenApp())
        // The two settings Xcode starts an app with to show it as a right-to-left language would.
        let mirrored = try choice(
            try DrivenApp(["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"]))
        // What stood at the leading edge on the left stands at the leading edge on the right.
        #expect(usual.box.minX < 100 && mirrored.box.minX == usual.width - usual.box.maxX, "\(usual), \(mirrored)")
        #expect(mirrored.box.size == usual.box.size && mirrored.width == usual.width)
    }

    // SPEC 5: "the mirroring of every part that lays others out", and as built: "So it is for every control, a text
    // …". The demo's drawn heading of the tokens page and its count in the status line stand at the mirrored place,
    // and are told to a screen reader there.
    @Test func theDemosDrawnPartsStandAtTheMirroredPlace() throws {
        let turned = ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"]
        func heading(_ arguments: [String]) throws -> (box: CGRect, width: Double) {
            let tokens = try DrivenApp(arguments)
            try tokens.ok("wait")
            return (try #require(try tokens.tree().first { $0.role == "AXHeading" }?.box), try tokens.number("width"))
        }
        let (usual, mirrored) = (try heading([]), try heading(turned))
        let place = usual.width - Double(usual.box.maxX)
        #expect(Double(mirrored.box.minX) == place, "\(usual), \(mirrored)")
        // The count ends where the status line ends, which is its left end there: the box's right end is bare.
        let layout = try DrivenApp(["--page", "layout", "--still"] + turned)
        try layout.ok("wait")
        let count = try #require(try layout.tree().first { $0.name == "changes" }?.box)
        let picture = try shot(layout, "layout.png")
        let ground = picture.pixel(Int(count.midX) * 2, Int(count.minY) * 2 + 1)
        func inked(_ xs: Range<Int>) -> Int {
            (Int(count.minY) * 2..<Int(count.maxY) * 2).reduce(0) { sum, y in
                sum + xs.count { picture.pixel($0, y) != ground }
            }
        }
        let (left, right) = (Int(count.minX + count.width / 4) * 2, Int(count.maxX - count.width / 4) * 2)
        #expect(inked(Int(count.minX) * 2..<left) > 0 && inked(right..<Int(count.maxX) * 2) == 0)
    }

    // CONTROLS, "Icon": "Spoken: … A name of its own when it stands alone", and "The set: fold arrow (open and
    // closed) … note mark": words, not the names of code.
    @Test func theTextPagesIconsAreNamedInWords() throws {
        let app = try DrivenApp(["--page", "text"])
        try app.ok("wait")
        let names = try pageItems(of: app).filter { $0.role == "AXImage" }.map(\.name)
        #expect(
            names.contains("fold arrow closed") && names.allSatisfy { !$0.contains(where: \.isUppercase) }, "\(names)")
    }

    // SPEC 10: "The letter of a key keeps its case in a label that is shown in lowercase: ⌘K, never ⌘k." The
    // text page's "press N to add one" draws its N as a capital: its ink reaches higher than the r of "press".
    @Test func theTextPageDrawsItsKeyLetterAsACapital() throws {
        let app = try DrivenApp(["--page", "text", "--still"])
        try app.ok("wait")
        let box = try #require(try pageItems(of: app).first { $0.name.hasPrefix("press N") }?.box)
        let picture = try shot(app, "text.png")
        let ground = picture.pixel(Int(box.minX) * 2, Int(box.minY) * 2)
        let advance = Double(box.width) / Double("press N to add one: 0".count)
        /// The highest inked row in the columns of the letter at that place.
        func top(_ place: Int) -> Int {
            let xs =
                Int(
                    (Double(box.minX) + advance * Double(place)) * 2)..<Int(
                    (Double(box.minX) + advance * Double(place + 1)) * 2)
            return (Int(box.minY) * 2..<Int(box.maxY) * 2).first { y in xs.contains { picture.pixel($0, y) != ground } }
                ?? .max
        }
        #expect(top(6) < top(1), "N at \(top(6)), r at \(top(1))")
    }

    // SPEC 13, as built: "The demo's choices page names its sliders, choices and meter so": the ones that are turned
    // off too. A drawn name stands before each, so the box a screen reader is told starts after it.
    @Test func theChoicesPageDrawsTheNameOfATurnedOffSliderAndChoice() throws {
        let app = try DrivenApp(["--page", "choices"])
        try app.ok("wait")
        let items = try pageItems(of: app)
        func box(_ name: String) throws -> CGRect { try #require(items.first { $0.name == name }?.box) }
        let (preset, presetOff) = (try box("Export preset"), try box("Export preset, turned off"))
        #expect(presetOff.minX - preset.maxX > 40, "\(preset), \(presetOff)")
        // Three sliders share a row; the name of the one that is off is longer than the zoom slider's.
        #expect(try box("Opacity, turned off").width < box("Zoom").width)
    }

    // SPEC 5, as built: "a text … keep[s] their shape and stand[s] at the mirrored place." The heading's mark keeps
    // the gap before its words, in a heading of the kit and in the demo's drawn one.
    @Test(arguments: [("text", "text and marks"), ("tokens", "tokens")])
    func aHeadingsMarkKeepsItsGapInAWindowThatReadsFromTheRight(page: String, heading: String) throws {
        /// The widest run of bare columns between the first and the last inked column of the heading.
        func gap(_ arguments: [String]) throws -> Int {
            let app = try DrivenApp(["--page", page, "--still"] + arguments)
            try app.ok("wait")
            let box = try #require(try pageItems(of: app).first { $0.name == heading }?.box)
            let picture = try shot(app, "heading.png")
            let ground = picture.pixel(Int(box.minX) * 2, Int(box.minY) * 2)
            let inked = (Int(box.minX) * 2..<Int(box.maxX) * 2).filter { x in
                // Above the rule that the drawn heading has along its foot.
                (Int(box.minY) * 2..<Int(box.maxY) * 2 - 4).contains { picture.pixel(x, $0) != ground }
            }
            return zip(inked, inked.dropFirst()).map { $1 - $0 - 1 }.max() ?? 0
        }
        let usual = try gap([])
        let mirrored = try gap(["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
        // The words stand at a mirrored place that falls between pixels otherwise: a pixel is the edge's shading.
        #expect(usual > 10 && abs(mirrored - usual) <= 1, "\(usual), \(mirrored)")
    }

    // SPEC 5, as built: "a text, an icon and a picture keep their shape and stand at the mirrored place." A number
    // with a sign and no letter, "1×" by the zoom slider, reads "1×" there too, not "×1".
    @Test func aNumberWithASignKeepsItsShapeInAWindowThatReadsFromTheRight() throws {
        /// The ink of the slider's number: the 40 points at the slider's end, cut to what is drawn there.
        func number(_ arguments: [String], atEnd: Bool) throws -> Picture {
            let app = try DrivenApp(["--page", "choices", "--still"] + arguments)
            try app.ok("wait")
            let box = try #require(try pageItems(of: app).first { $0.name == "Zoom" }?.box)
            let picture = try shot(app, "zoom.png")
            let xs = atEnd ? Int(box.maxX - 40) * 2..<Int(box.maxX) * 2 : Int(box.minX) * 2..<Int(box.minX + 40) * 2
            let ys = Int(box.minY) * 2..<Int(box.maxY) * 2
            let ground = picture.pixel(xs.lowerBound, ys.lowerBound)
            let inked = ys.flatMap { y in xs.filter { picture.pixel($0, y) != ground }.map { ($0, y) } }
            let (left, top) = (try #require(inked.map(\.0).min()), try #require(inked.map(\.1).min()))
            let (right, bottom) = (try #require(inked.map(\.0).max()), try #require(inked.map(\.1).max()))
            let bytes = (top...bottom).flatMap { y in (left...right).flatMap { picture.pixel($0, y) } }
            return Picture(width: right - left + 1, height: bottom - top + 1, bytes: bytes)
        }
        let usual = try number([], atEnd: true)
        let mirrored = try number(
            ["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"], atEnd: false)
        #expect(
            mirrored.pixelsOff(from: usual) == 0, "\(usual.width)x\(usual.height), \(mirrored.width)x\(mirrored.height)"
        )
    }

    // The same number while it is typed in, also one that is wider than its field: the line that is typed in, its cursor
    // and what of it shows are those of a window that reads from the left.
    @Test func aNumberThatIsTypedInLooksTheSameInAWindowThatReadsFromTheRight() throws {
        func looks(_ arguments: [String]) throws -> [Picture] {
            let app = try DrivenApp(["--page", "fields", "--still"] + arguments)
            try app.ok("wait")
            func box() throws -> CGRect {
                let field = try pageItems(of: app).first { $0.name == "Height" }
                return try #require(field?.box)
            }
            let rest = try box()
            try app.ok("click \(Int(rest.midX)) \(Int(rest.midY))")
            return try ["text \"-5+3\"", "text \"12345678901234567890\"", "key ⌘←", "key ⌘→"].map { line in
                try app.ok("key ⌘a")
                if line.hasPrefix("key") { try app.ok("key →") }
                try app.ok(line)
                try app.ok("wait")
                let (picture, line) = (try shot(app, "typed.png"), try box())
                let (left, top) = (Int((line.minX * 2).rounded()), Int((line.minY * 2).rounded()))
                let (wide, tall) = (Int(line.width * 2), Int(line.height * 2))
                let bytes = (top..<top + tall).flatMap { y in (left..<left + wide).flatMap { picture.pixel($0, y) } }
                return Picture(width: wide, height: tall, bytes: bytes)
            }
        }
        let usual = try looks([])
        let mirrored = try looks(["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
        let off = zip(usual, mirrored).map { $1.pixelsOff(from: $0) ?? -1 }
        #expect(off == [0, 0, 0, 0], "\(usual.map(\.width)), \(mirrored.map(\.width))")
        // The two ends of a number that is wider than its field are two pictures.
        #expect(usual[2].pixelsOff(from: usual[3]) != 0)
    }

    // Section 6: "Only watchers redraw." N changes the value one text follows.
    @Test func aTextThatFollowsAValueIsDrawnAgainAlone() throws {
        let app = try DrivenApp(["--page", "text"])
        try app.ok("wait")
        let before = try app.stats()
        try app.ok("key n")
        try app.ok("wait")
        let after = try app.stats()
        #expect(try app.tree().contains { $0.name == "press N to add one: 1" })
        func change(_ name: String) -> Int { (Int(after[name] ?? "") ?? 0) - (Int(before[name] ?? "") ?? 0) }
        #expect(change("draws") == 1)
        // The new text is as wide as the old one: nothing is laid out again.
        #expect(change("layouts") == 0)
    }

    // SPEC 13: pointer targets are at least 24 by 24 points.
    @Test func everythingThatTakesAClickIsAtLeast24PointsEachWay() throws {
        let app = try DrivenApp()
        let pressed = try app.tree().filter { ["AXRadioButton", "AXCheckBox/AXSwitch"].contains($0.role) }
        #expect(pressed.count == 6)
        for option in pressed {
            let box = try #require(option.box)
            #expect(box.width >= 24 && box.height >= 24, "\(option.name) is \(box.size)")
        }
    }

    // SPEC 13: focus order equals reading order: the tree lists the page top to bottom, a column at a time.
    @Test func theTreeReadsInReadingOrder() throws {
        let app = try DrivenApp()
        let boxes = try pageItems(of: app).compactMap(\.box)
        #expect(boxes.count == 31)
        for (earlier, later) in zip(boxes, boxes.dropFirst()) {
            #expect(later.minX > earlier.minX || later.minY >= earlier.minY, "\(later) comes after \(earlier)")
        }
    }

    // CONTROLS, "Number field": "Spoken: "height, 30 points, stepper""; "Colour field": "Spoken: "fill, colour,
    // …"". With the focus the field's text is typed in the system's text view, whose role stays a text field's so
    // that the typing is read. The words of its role are the field's: a screen reader asks for them
    // (NSAccessibilityProtocols.h, the role description: "Invokes when clients request
    // NSAccessibilityRoleDescriptionAttribute"), and the tree says them as `described`.
    @Test func aNumberAndAColourFieldThatAreTypedInSayTheirRoleInWords() throws {
        for (page, name, role) in [
            ("fields", "Height", NSAccessibility.Role.incrementor), ("keys", "Fill", .colorWell),
        ] {
            let app = try DrivenApp(["--page", page, "--still"])
            try app.ok("wait")
            let rest = try #require(try pageItems(of: app).first { $0.name == name })
            #expect(rest.role == role.rawValue && rest.described == nil)
            let box = try #require(rest.box)
            try app.ok("click \(Int(box.midX)) \(Int(box.midY))")
            try app.ok("wait")
            let typed = try #require(try pageItems(of: app).first { $0.name == name })
            #expect(typed.role == "AXTextField" && typed.states.contains("focused"))
            #expect(typed.described == role.description(with: nil), "\(name): \(typed.described ?? "none")")
        }
    }
}

@Suite struct DemoFiles {
    // SPEC 15: "No file is read, no picture decoded and no font loaded on it after start." The demo runs from a
    // folder of its own and wears each theme, opens command search with its slanted placeholder, takes other text
    // sizes and opens the settings: none of the kit's fonts, words or tokens is read for it. A read sets the time a
    // file was last read where that lies before its last change, so each file is given such a time before a step.
    @Test func afterTheStartNoFileOfTheKitIsTouched() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["demo", "Mullion_Mullion.bundle"] {
            try FileManager.default.copyItem(
                at: DrivenApp.products.appendingPathComponent(name), to: folder.appendingPathComponent(name))
        }
        let kit = folder.appendingPathComponent("Mullion_Mullion.bundle")
        let control = kit.appendingPathComponent("control")
        try Data("read by the test".utf8).write(to: control)
        let app = try DrivenApp(["--still"], app: folder.appendingPathComponent("demo"))
        try app.ok("wait")
        let found = try #require(
            FileManager.default.enumerator(at: kit, includingPropertiesForKeys: [.isRegularFileKey]))
        let files = try found.compactMap { $0 as? URL }.filter {
            try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        }
        #expect(
            files.contains { $0.pathExtension == "ttf" } && files.contains { $0.lastPathComponent == "tokens.json" })
        func forget() throws {
            for file in files {
                var times = [timeval(tv_sec: 1, tv_usec: 0), timeval(tv_sec: 1_000_000_000, tv_usec: 0)]
                try #require(utimes(file.path, &times) == 0)
            }
        }
        func touched() -> [String] {
            files.filter { file in
                var status = stat()
                return stat(file.path, &status) != 0 || status.st_atimespec.tv_sec != 1
            }.map(\.lastPathComponent)
        }
        for step in [
            "key 2", "key 3", "key 4", "key 1", "key ⇧⌘P", "text \"th\"", "key escape", "key t", "key t", "key ⌘,",
        ] {
            try forget()
            try app.ok(step)
            try app.ok("wait")
            #expect(touched().isEmpty, "\(touched()) read by \(step)")
        }
        // What the test reads itself is seen, so a read of the app's would be.
        try forget()
        _ = try Data(contentsOf: control)
        #expect(touched() == ["control"])
    }
}

@Suite struct DemoPicture {
    // SPEC 18: each of the four themes against a reference picture kept in the repository: the window's
    // content under its title bar, which has a picture of its own below. A page whose reference is not in
    // `Pictures/` yet is a known issue and its render a candidate, until a person has looked at it and accepted it.
    @Test(arguments: themes) func theTokensPageMatchesItsReference(theme: String) throws {
        let app = try DrivenApp()
        try app.ok("key \(try #require(themes.firstIndex(of: theme)) + 1)")
        try app.ok("wait")
        try Pictures.hold(app, against: "tokens-\(theme).png", droppingTop: barPixels)
    }

    // The layout page in its window, with the title bar and the status line.
    @Test(arguments: themes) func theLayoutPageInItsWindowMatchesItsReference(theme: String) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // The theme is worn through the settings, as a user's choice is kept: the page has no key for it.
        let settings = "{ \"format\": 1, \"theme\": \"\(theme)\" }"
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let app = try DrivenApp(["--page", "layout", "--settings", folder.path])
        try app.ok("wait")
        #expect(try app.stats()["theme"] == theme)
        try Pictures.hold(app, against: "layout-\(theme).png")
    }

    // The text page, which shows every icon and a picture in each of its states.
    @Test(arguments: themes) func theTextPageMatchesItsReference(theme: String) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = "{ \"format\": 1, \"theme\": \"\(theme)\" }"
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let app = try DrivenApp(["--page", "text", "--settings", folder.path])
        try app.ok("wait")
        #expect(try app.stats()["theme"] == theme)
        try Pictures.hold(app, against: "text-\(theme).png")
    }

    // The pages of the controls, at rest; the page of collections; the pages of commands, of the shortcuts editor and
    // of the theme picker; the pages of window parts and of messages, and the page of what an app adds; the page of a
    // part an app draws itself, with a hosted view and a block.
    @Test(
        arguments: themes,
        [
            "buttons", "choices", "fields", "keys", "lists", "commands", "shortcuts", "look", "panels", "messages",
            "more", "own",
        ])
    func aPageOfControlsMatchesItsReference(theme: String, page: String) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = "{ \"format\": 1, \"theme\": \"\(theme)\" }"
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let app = try DrivenApp(["--page", page, "--settings", folder.path, "--still"])
        try app.ok("wait")
        #expect(try app.stats()["theme"] == theme)
        try Pictures.hold(app, against: "\(page)-\(theme).png")
    }

    // SPEC 7: "A renamed or rebound command still does what it did." The library's own commands take the keys the
    // app's take: with ⌃ alone and the function keys, which the system offers to the menu bar first, and without ⌘.
    @Test func theLibrarysCommandsTakeKeysWithoutCommandAsTheAppsDo() throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = """
            { "format": 1, "theme": "dark", "keySet": "Mine", "keySets": [{ "format": 1, "name": "Mine", "keys": {
              "view.theme": ["⌃J", "⌃⌥T"], "app.search": ["F5"], "window.minimise": ["⌥⇧8"] } }] }
            """
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let app = try DrivenApp(["--page", "tokens", "--settings", folder.path, "--still"])
        try app.ok("wait")
        for (key, theme) in [("⌃J", "light"), ("⌃⌥T", "dark")] {
            try app.ok("key \(key)")
            #expect(try app.stats()["theme"] == theme, "\(key)")
        }
        try app.ok("key F5")
        #expect(try app.tree().contains { $0.name == Words.searchCommands })
        try app.ok("key escape")
        #expect(try app.stats()["minimised"] == "false")
        try app.ok("key ⌥⇧8")
        #expect(try app.comes { try $0.stats()["minimised"] == "true" })
    }

    // The same of the system's own commands: what the menu bar would send down the front window's chain does its work
    // from ⌃ with a letter and from a function key too, whichever is offered the key first.
    @Test(arguments: ["⌃J", "F5", "F6", "⇧F5", "⌃⌥5", "⌥J"])
    func theSystemsCommandsTakeTheSameKeys(key: String) throws {
        let folder = try scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        func start(_ id: String) throws -> DrivenApp {
            let own = folder.appendingPathComponent(id)
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            let settings = """
                { "format": 1, "theme": "dark", "keySet": "Mine", "keySets": [{ "format": 1, "name": "Mine", "keys": {
                  "\(id)": ["\(key)"] } }] }
                """
            try Data(settings.utf8).write(to: own.appendingPathComponent("settings.json"))
            let app = try DrivenApp(["--page", "panels", "--settings", own.path, "--still"])
            try app.ok("wait")
            return app
        }
        func kinds(_ app: DrivenApp) throws -> Int { try app.tree().filter { $0.role == "AXRow" }.count }
        func add(_ app: DrivenApp) throws {
            let box = try #require(try app.tree().first { $0.role == "AXButton" && $0.name == "Add" }?.box)
            try app.ok("click \(Int(box.midX)) \(Int(box.midY))")
        }
        let undo = try start("edit.undo")
        let before = try kinds(undo)
        try add(undo)
        #expect(try kinds(undo) == before + 1)
        try undo.ok("key \(key)")
        #expect(try kinds(undo) == before)
        let redo = try start("edit.redo")
        try add(redo)
        try redo.ok("key ⌘Z")
        try redo.ok("key \(key)")
        #expect(try kinds(redo) == before + 1)
        let minimise = try start("window.minimise")
        try minimise.ok("key \(key)")
        #expect(try minimise.comes { try $0.stats()["minimised"] == "true" })
        // The window the key was pressed in closes, not the one behind it.
        let close = try start("window.close")
        try close.ok("key ⌘,")
        try close.ok("window Settings")
        try close.ok("key \(key)")
        #expect(try close.send("window Settings") == ["error no window has that title"])
    }

    // SPEC 23: a driven window lies out of sight, and whoever drives it is its screen: what waits for a pause or
    // moves by itself does so as on a screen. Without that no pause ever ends in a driven app.
    @Test func inADrivenAppAPauseEndsAndABlockMoves() throws {
        let fields = try DrivenApp(["--page", "fields"])
        try fields.ok("wait")
        let search = try #require(try pageItems(of: fields).first { $0.name == "Search commands" }?.box)
        try fields.ok("click \(Int(search.midX)) \(Int(search.midY))")
        try fields.ok("text \"fade\"")
        #expect(try fields.comes { try $0.tree().contains { $0.name == "search holds: fade" } })
        // A progress bar of work whose end is not known draws its block further along, again and again.
        let choices = try DrivenApp(["--page", "choices"])
        try choices.ok("wait")
        let drawn = try choices.number("draws")
        #expect(try choices.comes { try $0.ok("wait").isEmpty == false && $0.number("draws") > drawn })
    }

    // SPEC 13: focus is "always visible", and what shows as the focus is where the keys go. A press on a
    // field's clear button or on a row of its menu leaves the keyboard with the field; a press beside every
    // control takes the focus and the text view away, and a press on the field's label brings them back.
    @Test func theKeyboardStaysWithTheFieldThatShowsTheFocus() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        func focused() throws -> TreeLine? { try pageItems(of: app).first { $0.states.contains("focused") } }
        let search = try #require(try pageItems(of: app).first { $0.name == "Search changes" }?.box)
        try app.ok("click \(Int(search.midX)) \(Int(search.midY))")
        try app.ok("text \"zoom\"")
        let clear = try #require(try pageItems(of: app).first { $0.name == "Clear" }?.box)
        try app.ok("click \(Int(clear.midX)) \(Int(clear.midY))")
        try app.ok("text \"abc\"")
        #expect(try focused()?.value == "abc")

        let filled = try #require(try pageItems(of: app).first { $0.name == "Filled" }?.box)
        try app.ok("click \(Int(filled.midX)) \(Int(filled.midY))")
        #expect(try focused()?.name == "Filled")
        try app.ok("click 600 560")
        #expect(try focused() == nil)
        #expect(try pageItems(of: app).first { $0.name == "Filled" }?.box == filled)
        // Its label, above the box.
        try app.ok("click \(Int(filled.midX)) \(Int(filled.minY) + 6)")
        #expect(try focused()?.name == "Filled")

        let keys = try DrivenApp(["--page", "keys"])
        try keys.ok("wait")
        let edge = try #require(try pageItems(of: keys).first { $0.name == "Edge" }?.box)
        try keys.ok("click \(Int(edge.maxX) - 12) \(Int(edge.maxY) - 12)")
        let row = try #require(try keys.tree().first { $0.role == "AXMenuItem" && $0.name == "warn" }?.box)
        try keys.ok("move \(Int(row.midX)) \(Int(row.midY))")
        try keys.ok("click \(Int(row.midX)) \(Int(row.midY))")
        let after = try pageItems(of: keys).first { $0.states.contains("focused") }
        #expect(after?.name == "Edge" && after?.value == "warn")
    }

    // CONTROLS, "Text field": "Keys: the system's own editing keys, selection, undo". In an app that is no
    // front app the driver offers a key to the menu bar as the system would; the clipboard is that of the person at
    // the Mac.
    @Test func aDrivenFieldTakesSelectAllAndUndoAndLeavesTheClipboardAlone() throws {
        let app = try DrivenApp(["--page", "fields"])
        try app.ok("wait")
        let field = try #require(try pageItems(of: app).first { $0.name == "Filled" }?.box)
        try app.ok("click \(Int(field.midX)) \(Int(field.midY))")
        func holds(_ text: String) throws -> Bool {
            try app.ok("wait")
            return try app.tree().contains { $0.name == "filled holds: \(text)" }
        }
        try app.ok("key →")
        try app.ok("text \"s\"")
        #expect(try holds("the spring paths"))
        try app.ok("key ⌘a")
        try app.ok("text \"x\"")
        #expect(try holds("x"))
        try app.ok("key ⌘z")
        #expect(try holds("the spring paths"))
        try app.ok("key ⇧⌘z")
        #expect(try holds("x"))
        for key in ["⌘c", "⌘x", "⌘v"] {
            #expect(try app.send("key \(key)").last?.contains("clipboard") == true)
        }
        #expect(try holds("x"))
        // A key with shift writes what the keyboard gives for it.
        try app.ok("key ⇧'")
        #expect(try holds("x\""))
        // A text that follows what is typed is cut where its room ends: a long name widens no window.
        let wide = try app.number("width")
        let long = String(repeating: "a long name ", count: 20)
        try app.ok("text \"\(long)\"")
        #expect(try holds("x\"\(long)"))
        #expect(try app.number("width") == wide)
    }

    // The same pages in use, in the dark theme: a button with the focus and one under the pointer; a select's
    // menu open; a key field that records, and one that refused a key; the menu of a colour field; a text that
    // is selected; the main button as "stop" while its action runs; a cell of the table that is typed in; the menu of
    // the table's columns; command search open over the page with two letters typed; the menu of a right click on a
    // row.
    @Test(arguments: [
        "buttons-in-use", "fields-menu", "keys-recording", "keys-refused", "keys-colours", "text-selected",
        "buttons-running", "lists-editing", "lists-columns", "commands-search", "commands-menu",
    ])
    func aPageInUseMatchesItsReference(picture: String) throws {
        let page = String(picture.prefix { $0 != "-" })
        let app = try DrivenApp(["--page", page, "--still"])
        try app.ok("wait")
        let items = try pageItems(of: app)
        func middle(_ role: String, _ name: String) throws -> String {
            let box = try #require(items.first { $0.role == role && $0.name == name }?.box)
            return "\(Int(box.midX)) \(Int(box.midY))"
        }
        var keys: [String] = []
        switch picture {
        case "buttons-in-use":
            try app.ok("key tab")
            try app.ok("move \(try middle("AXButton", "Save as preset"))")
        case "buttons-running": try app.ok("click \(try middle("AXButton", "Export"))")
        case "lists-editing":
            try app.ok("click \(try middle("AXRow", "intro take 3, voice, 00:48"))")
            keys = ["return"]
        case "commands-search":
            try app.ok("key ⇧⌘p")
            try app.ok("text \"sn\"")
        case "commands-menu": try app.ok("click \(try middle("AXRow", "Take 2")) right")
        case "lists-columns": try app.ok("click \(try middle("AXButton/AXSortButton", "Kind")) right")
        case "fields-menu": try app.ok("click \(try middle("AXPopUpButton", "Case"))")
        case "keys-recording": keys = ["tab", "tab", "space"]
        case "keys-refused": keys = ["tab", "return", "⌘q"]
        case "text-selected": try app.ok("click \(try middle("AXStaticText", "ProRes 422 LT, 2560 × 1440"))")
        default: keys = ["tab", "tab", "tab", "tab", "tab", "↓"]
        }
        for key in keys { try app.ok("key \(key)") }
        try app.ok("wait")
        try Pictures.hold(app, against: "\(picture).png")
    }

    // The same input gives the same pixels: two apps, the same theme, the same picture, byte for byte.
    @Test func twoRunsGiveTheSamePicture() throws {
        var pictures: [Picture] = []
        for _ in 0..<2 {
            let app = try DrivenApp()
            try app.ok("key 3")
            let file = app.folder.appendingPathComponent("p.png")
            try app.ok("shot \(file.path)")
            pictures.append(try #require(Picture(file: file)))
        }
        #expect(pictures[0].bytes == pictures[1].bytes)
    }

    // The comparison itself: 2 levels pass, 3 do not, unless on at most 0.1% of the pixels.
    @Test func theComparisonAllowsTwoLevelsOnAnyPixelAndMoreOnOneInAThousand() {
        let base = Picture(width: 100, height: 100, bytes: [UInt8](repeating: 100, count: 40_000))
        var near = base
        near.bytes = near.bytes.map { $0 + 2 }
        #expect(near.matches(base))
        var few = base
        for pixel in 0..<10 { few.bytes[pixel * 4] = 200 }
        #expect(few.matches(base))
        var many = base
        for pixel in 0..<11 { many.bytes[pixel * 4] = 103 }
        #expect(!many.matches(base))
        #expect(!Picture(width: 50, height: 200, bytes: base.bytes).matches(base))
    }
}

extension DemoKeyboard {
    // CONTROLS, "Search field": "Spoken: 'search commands, search field', and the number of results when it
    // changes." The field is typed in from the moment the search opens, so it is the text view that has to
    // say the name. The number is read by `CommandSearches.theNumberOfCommandsFoundIsSaidWhenItChanges`.
    @Test func commandSearchSaysItsNameWhileItIsTypedIn() throws {
        let app = try DrivenApp(["--page", "commands", "--still"])
        try app.ok("wait")
        try app.ok("key ⇧⌘p")
        let fields = try app.tree().filter { $0.role == "AXTextField/AXSearchField" }
        #expect(fields.map(\.name) == ["Search commands"])
    }

    // SPEC 7: "It is written once and Mullion uses it everywhere": as a button, a key chip, a toggle, a line of a
    // menu, a tool of a strip, and by its key. CONTROLS, "Tool strip" and "Collections". All of it through the
    // system's own key events.
    @Test func theCommandsPageIsWorkedByTheKeyboardAlone() throws {
        let app = try DrivenApp(["--page", "commands", "--still"])
        try app.ok("wait")
        func texts() throws -> [String] { try pageItems(of: app).filter { $0.role == "AXStaticText" }.map(\.name) }
        func selected(_ role: String) throws -> [String] {
            try pageItems(of: app).filter { $0.role == role && $0.states.contains("selected") }.map(\.name)
        }
        let page = try pageItems(of: app)
        #expect(
            page.filter { $0.role == "AXButton" }.map(\.name)
                == ["Split clip", "Paste clip", "Show names", "Hide names"])
        #expect(page.filter { $0.role == "AXMenuButton" }.map(\.name) == ["Clip"])
        // A command that cannot run now: its button is off. The key chip reads the command's key.
        #expect(page.first { $0.name == "Paste clip" }?.states.contains("off") == true)
        #expect(page.contains { $0.role == "AXStaticText" && $0.name == "command K" })
        try app.ok("key ⌘k")
        #expect(try texts().contains("ran last: split clip"))
        try app.ok("key s")
        #expect(try pageItems(of: app).first { $0.name == "Snap" }?.value == "on")
        // A tool's own key selects it, in both strips: they show one value.
        try app.ok("key r")
        #expect(try selected("AXRadioButton") == ["Record", "Record"])
        // The tool is named as its button names it, not by the command's id.
        #expect(try texts().contains("tool in use: record"))
        // The strip is one stop of the tab key: the arrows move in it, space selects.
        for _ in 0..<4 { try app.ok("key tab") }
        try app.ok("key ↓")
        try app.ok("key space")
        #expect(try selected("AXRadioButton") == ["Zoom", "Zoom"])
        // The list: "move down" by its key takes the selected take one place down.
        try app.ok("key tab")
        try app.ok("key tab")
        try app.ok("key ⌥⌘↓")
        let takes = try pageItems(of: app).filter { $0.role == "AXRow" }
        #expect(takes.map(\.name) == ["Take 1", "Take 3", "Take 2", "Take 4"])
        #expect(takes.filter { $0.states.contains("selected") }.map(\.name) == ["Take 2"])
        // A control stays where it is. Hiding the names of the strip that runs down moves nothing else: not the strip
        // over it, not the rows under it.
        func others() throws -> [CGRect?] {
            let page = try pageItems(of: app)
            return [page.first { $0.name == "Record" }?.box, page.first { $0.name == "Take 1" }?.box]
        }
        let still = try others()
        let hide = try #require(try pageItems(of: app).first { $0.name == "Hide names" }?.box)
        try app.ok("click \(Int(hide.midX)) \(Int(hide.midY))")
        #expect(try others() == still && !still.contains(nil))
        #expect(try pageItems(of: app).last { $0.name == "Show names" }?.box?.origin == hide.origin)
        try app.ok("click \(Int(hide.midX)) \(Int(hide.midY))")
        // The strip that runs across keeps its length and its last item, names shown or hidden.
        let plus = try #require(try pageItems(of: app).first { $0.name == "Show names" }?.box)
        try app.ok("click \(Int(plus.midX)) \(Int(plus.midY))")
        #expect(try pageItems(of: app).first { $0.name == "Hide names" }?.box == plus)
        #expect(try others().last == still.last)
        try app.ok("click \(Int(plus.midX)) \(Int(plus.midY))")
        // CONTROLS, "Menu": "A ticked item has a tick at its start." The tool in use is the ticked one.
        let clip = try #require(try pageItems(of: app).first { $0.role == "AXMenuButton" }?.box)
        try app.ok("click \(Int(clip.midX)) \(Int(clip.midY))")
        let tool = try #require(try app.tree().first { $0.role == "AXMenuItem" && $0.name == "Tool" }?.box)
        try app.ok("click \(Int(tool.midX)) \(Int(tool.midY))")
        let ticked = try app.tree().filter { $0.role == "AXMenuItem" && $0.value?.contains("ticked") == true }
        #expect(ticked.map(\.name) == ["Snap", "Zoom"])
    }

    // SPEC 18: "each control gives the role, name and value its entry states". A place, a count or a state in
    // words that an entry speaks stands in the value (CONTROLS, "Spoken places and counts").
    @Test func thePlacesCountsAndStatesThatAreSpokenStandInTheTree() throws {
        let commands = try DrivenApp(["--page", "commands", "--still"])
        try commands.ok("wait")
        func values(_ role: String, of app: DrivenApp) throws -> [String?] {
            try pageItems(of: app).filter { $0.role == role }.map(\.value)
        }
        // "split, 2 of 3, not selected, C": the place among the tools, the state, the key.
        let down = [
            "1 of 4, selected, P", "2 of 4, not selected, R", "3 of 4, not selected, Z", "4 of 4, not selected, L",
        ]
        #expect(try values("AXRadioButton", of: commands) == down + down)
        // "snap, toggle button, on".
        #expect(try values("AXCheckBox/AXToggle", of: commands) == ["off"])
        try commands.ok("key s")
        #expect(try values("AXCheckBox/AXToggle", of: commands) == ["on"])
        // "menu, 5 items", then "lowercase, ticked, 2 of 5": a divider is no item, an item that is off is one.
        let clip = try #require(try pageItems(of: commands).first { $0.role == "AXMenuButton" }?.box)
        try commands.ok("click \(Int(clip.midX)) \(Int(clip.midY))")
        let open = try commands.tree()
        #expect(open.filter { $0.role == "AXMenu" }.map(\.value) == ["4 items"])
        #expect(
            open.filter { $0.role == "AXMenuItem" }.map(\.value)
                == ["1 of 4, command K", "ticked, 2 of 4, S", "3 of 4", "4 of 4"])
        // "stage, tab, 1 of 2, selected" and "design, tab, 2 of 3, selected": selected is the state.
        let panels = try DrivenApp(["--page", "panels", "--still"])
        try panels.ok("wait")
        let tabs = try panels.tree().filter { $0.role == "AXRadioButton/AXTabButton" }
        #expect(tabs.map(\.value) == ["1 of 3", "2 of 3", "3 of 3", "1 of 2", "2 of 2"])
        #expect(tabs.filter { $0.states.contains("selected") }.map(\.name) == ["design", "stage"])
        // "source region, tick box, ticked", "mixed"; "faster export, 1 of 3, selected"; "word wrap, switch, on".
        let choices = try DrivenApp(["--page", "choices"])
        try choices.ok("wait")
        #expect(try values("AXCheckBox", of: choices) == ["not ticked", "ticked", "mixed", "ticked"])
        #expect(try values("AXCheckBox/AXSwitch", of: choices) == ["off", "on", "mixed", "on"])
        let options = try values("AXRadioButton", of: choices)
        #expect(
            options.prefix(9) == [
                "1 of 3, selected", "2 of 3, not selected", "3 of 3, not selected",
                "1 of 3, selected", "2 of 3, not selected", "3 of 3, not selected",
                "1 of 3, not selected", "2 of 3, not selected", "3 of 3, not selected",
            ])
        #expect(options.suffix(3) == ["1 of 3, not selected", "2 of 3, selected", "3 of 3, not selected"])
    }

    // The note "preview" that the bar of tabs "stage" and "motion" draws at its end is told too: the panel in
    // front is a group named by its title, with its note as the value.
    @Test func theNoteOfThePanelInFrontOfAStackIsInTheTree() throws {
        let panels = try DrivenApp(["--page", "panels", "--still"])
        try panels.ok("wait")
        let tree = try panels.tree()
        #expect(tree.contains { $0.role == "AXGroup" && $0.name == "stage" && $0.value == "preview" })
    }

    // CONTROLS, "Shortcuts editor" and "Theme picker", in a running app: the editor lists the app's commands
    // and the library's, its search finds one, and a row of the picker wears a theme.
    @Test func theShortcutsEditorAndTheThemePickerWorkInARunningApp() throws {
        let editor = try DrivenApp(["--page", "shortcuts", "--still"])
        try editor.ok("wait")
        let rows = try pageItems(of: editor).filter { $0.role == "AXRow" }.map(\.name)
        // CONTROLS, "Key chip": "Spoken: the key in words".
        #expect(rows.contains("demo, Next text size, T") && rows.contains("Edit, Move Up, option command up arrow"))
        try editor.ok("key tab")
        try editor.ok("text \"theme\"")
        #expect(
            try editor.comes {
                try pageItems(of: $0).filter { $0.role == "AXRow" }.map(\.name) == ["View, Switch Theme"]
            })

        let picker = try DrivenApp(["--page", "look", "--still"])
        try picker.ok("wait")
        try picker.ok("key tab")
        try picker.ok("key ↓")
        #expect(try picker.stats()["theme"] == "dark")
        try picker.ok("key ↓")
        #expect(try picker.stats()["theme"] == "light")
        let chosen = try pageItems(of: picker).filter { $0.role == "AXRow" && $0.states.contains("selected") }
        #expect(chosen.map(\.name) == ["light"])
    }
}
