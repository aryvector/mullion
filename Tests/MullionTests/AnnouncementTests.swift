import AppKit
import Testing

@testable import Mullion

// SPEC 13, "Screen reader": "Changes of value are announced." SPEC 18, "Screen reader tests": "changes post
// the announcements it states." A change made by the user or by the app posts the system's notice for the
// element that speaks for the part, while a screen reader reads the window.

@MainActor @Suite struct Announcements {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(_ window: Window) -> Surface {
        let surface = Surface(look: look, size: CGSize(width: 700, height: 400))
        surface.commands = CommandBook { [] }
        surface.adopt(Chrome.node(for: window))
        surface.layoutSubtreeIfNeeded()
        // A screen reader reads the window.
        _ = surface.accessibilityChildren()
        return surface
    }

    @Test func aChangeOfAControlsValueIsAnnounced() throws {
        let (slider, tick, flip, choice, pick, toggle) = (
            Value(0.5), Value(false), Value(false), Value(0), Value(0), Value(false)
        )
        let fill = Value(ColorField.Pick.token(.accent))
        let cases: [(String, any Part, () -> Void)] = [
            ("slider", Slider("Zoom", number: slider), { slider.value = 0.7 }),
            ("tick box", TickBox("Bold", on: tick), { tick.value = true }),
            ("switch", Switch("Wrap", on: flip), { flip.value = true }),
            ("choice", Choice("When", options: ["Hold", "Leave"], selected: choice), { choice.value = 1 }),
            ("select", Select("Case", options: ["Upper", "Lower"], selected: pick), { pick.value = 1 }),
            ("toggle button", ToggleButton("Snap", on: toggle), { toggle.value = true }),
            ("colour field", ColorField("Fill", color: fill), { fill.value = .token(.ink) }),
        ]
        for (name, part, change) in cases {
            let surface = show(Window("w") { part })
            change()
            #expect(surface.posted == [.valueChanged], "\(name): \(surface.posted)")
        }
    }

    // CONTROLS, "Tabs": "Spoken: 'stage, tab, 1 of 2, selected'": the tab brought to the front says so.
    @Test func theTabBroughtToTheFrontIsAnnounced() throws {
        let surface = show(
            Window("w") {
                Tabs {
                    Panel("stage") { Text("the stage") }
                    Panel("motion") { Text("curves") }
                }
            })
        func find(_ node: Node?) -> TabBarNode? {
            node.flatMap { $0 as? TabBarNode ?? $0.children.lazy.compactMap(find).first }
        }
        surface.focus(find(surface.root))
        #expect(surface.focused is TabBarNode)
        surface.keyPressed(.right)
        #expect(surface.posted.contains(.valueChanged), "\(surface.posted)")
    }

    // CONTROLS, "Panel": "`count` or `note`"; SPEC 13: "Gives a role, a name and a value." The panel in front of
    // a stack is told as a group, by its title and its note or count, as a panel alone is; when another comes
    // to the front the group says so.
    @Test func thePanelInFrontOfAStackIsToldWithItsNote() throws {
        let surface = show(
            Window("w") {
                Tabs {
                    Panel("stage", note: Value("preview")) { Text("the stage") }
                    Panel("motion", count: Value(2)) { Text("curves") }
                }
            })
        func group() -> NSAccessibilityElement? {
            (surface.accessibilityChildren() ?? []).lazy.compactMap { $0 as? NSAccessibilityElement }.first {
                $0.accessibilityRole() == .group && ["stage", "motion"].contains($0.accessibilityLabel() ?? "")
            }
        }
        #expect(group()?.accessibilityLabel() == "stage" && group()?.accessibilityValue() as? String == "preview")
        func find(_ node: Node?) -> TabBarNode? {
            node.flatMap { $0 as? TabBarNode ?? $0.children.lazy.compactMap(find).first }
        }
        surface.focus(find(surface.root))
        let before = surface.posted.count
        surface.keyPressed(.right)
        #expect(group()?.accessibilityLabel() == "motion" && group()?.accessibilityValue() as? String == "2")
        // The tab that came to the front, and the group.
        #expect(surface.posted.dropFirst(before) == [.valueChanged, .valueChanged], "\(surface.posted)")
    }

    // CONTROLS, "List": "label, 3, 2 of 4, selected"; "Tree": "expanded". A selection and a fold are told.
    @Test func aSelectionAndAFoldOfACollectionAreAnnounced() throws {
        let selected = Value<Int?>(0)
        let surface = show(
            Window("w") { List(ListValue(["one", "two"]), selected: selected, named: "Numbers") { Text($0) } })
        selected.value = 1
        #expect(surface.posted == [.selectedRowsChanged])
        surface.keyPressed(.tab)
        surface.keyPressed(.up)
        #expect(surface.posted.last == .selectedRowsChanged && surface.posted.count == 2)
        let open = Value<Set<String>>([])
        let tree = show(
            Window("w") {
                Tree(
                    ListValue(["parts", "loose"]), holds: { $0 == "parts" },
                    children: { $0 == "parts" ? ListValue(["wheel"]) : ListValue([]) }, open: open,
                    selected: Value<String?>("parts"), named: "Parts", row: { Text($0, verbatim: true) })
            })
        tree.keyPressed(.tab)
        tree.keyPressed(.right)
        #expect(open.value == ["parts"] && tree.posted.contains(.rowExpanded))
        tree.keyPressed(.left)
        #expect(open.value.isEmpty && tree.posted.contains(.rowCollapsed))
    }

    // Nothing is made for it while nobody reads the window.
    @Test func nothingIsPostedWhileNobodyReads() {
        let number = Value(0.5)
        let surface = Surface(look: look, size: CGSize(width: 300, height: 100))
        surface.show(Slider("Zoom", number: number))
        number.value = 0.7
        #expect(surface.posted.isEmpty)
    }
}
