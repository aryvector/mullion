import Mullion

/// The demo's page of key fields and colour fields (CONTROLS, "Key field" and "Colour field").
///
/// A key field shows its key, none, and off; the first refuses ⌘Q, to show a reason under the field. A
/// colour field shows a colour of its own, a colour of the theme, colours that differ, and off.
@MainActor struct KeysPage {
    private let split = Value<Key?>(.command("k"))
    private let second = Value<Key?>(Key("s"))
    private let none = Value<Key?>(nil)
    private let fill = Value(ColorField.Pick.fixed(DemoData.lime))
    private let fills = Value(ColorField.Pick.fixed(DemoData.lime))
    private let edge = Value(ColorField.Pick.token(.accent))

    var part: any Part {
        Column {
            Heading("key field")
            Text("Split clip")
            Row(align: .start) {
                KeyField("Shortcut for split clip", key: split) { DemoData.refusal(of: $0) }
                KeyField("Second shortcut for split clip", key: second)
                KeyField("Third shortcut for split clip", key: none)
                // A key field draws no name: the word beside it says why this one is grey.
                Row {
                    Text("Off", rank: .muted)
                    KeyField("Shortcut that is off", key: second, when: Value(false))
                }
            }
            Text("return or a click records the next key; ⌘Q is refused here, to show a reason", rank: .muted)
            Heading("colour field", level: 2)
            Row(align: .start) {
                ColorField("Fill", color: fill)
                ColorField("Edge", color: edge)
                ColorField("Mixed", color: fills, mixed: Differing.mixed(fills))
                ColorField("Off", color: edge, when: Value(false))
            }
            Text("type #c6ff00 or 198, 255, 0; the down arrow opens the theme's colours", rank: .muted)
        }
    }
}
