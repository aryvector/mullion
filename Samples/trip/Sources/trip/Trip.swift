import Foundation
import Mullion

/// Clear and roomy: white and sea blue, larger controls and sentence case.
let harbour = """
    { "format": 1, "name": "harbour", "parent": "light", "scheme": "light",
      "base": { "font.mono": "Helvetica Neue", "text.case": "as-written", "text.heading.prefix": "—",
                "text.small": 12, "text.body": 14, "text.title": 18, "space.4": 12, "space.6": 20,
                "size.control": 32, "size.main": 38, "size.row": 32, "size.tick": 16, "size.bar": 38,
                "size.status": 30 },
      "color.bg": "#f4f9fd", "color.card": "#e3eff8", "color.raised": "#ffffff", "color.track": "#cfe1ef",
      "color.ink": "#0f2a40", "color.muted": "#46637a", "color.line": "#c3d8e8", "color.edge": "#5f7f99",
      "color.accent": "#0b5c94", "color.solid": "#0b5c94", "color.on-solid": "#ffffff",
      "color.tint": "rgba(11, 92, 148, 0.08)", "color.focus": "#0b5c94" }
    """

@main
struct Trip: App {
    static let places = ["The lake", "The island", "The old town", "The mountains"]
    static let ways = ["Train", "Boat", "Bus"]

    let name = Value("")
    let place = Value(1)
    let way = Value(0)
    let people = Value(2.0)
    let nights = Value(4.0)
    let breakfast = Value(true)
    let quiet = Value(false)
    let notes = Value("")
    let saved = Value("", undo: false)

    var tokens: TokenSet { get throws { try TokenSet.bundled().adding(theme: Data(harbour.utf8)) } }
    var theme: ThemeChoice { .pinned("harbour") }

    var window: Window {
        Window("Trip", width: 560) {
            Heading("Plan a trip")
            Row(align: .start) {
                TextField("Name of the trip", text: name, placeholder: "Summer by the sea")
                Select("Where to", options: Self.places, selected: place)
            }
            Row(align: .start) {
                Slider("People", number: people, range: 1...12, step: 1) { "\(Int($0.rounded()))" }.labelled()
                Slider("Nights", number: nights, range: 1...30, step: 1) { "\(Int($0.rounded()))" }.labelled()
            }
            Choice("Travel by", options: Self.ways, selected: way).labelled()
            Row {
                TickBox("Breakfast", on: breakfast)
                Switch("Quiet room", on: quiet)
            }
            TextArea("Notes", text: notes, placeholder: "Anything the others should know", lines: 2...5)
            Message(.note, saved, dismissible: true)
            Row {
                Spacer()
                Button("Save the plan", style: .main, key: .return, when: name.map(Self.isName)) { save() }
            }
        } status: {
            Hint(name.map { Self.isName($0) ? "Ready to save" : "Give the trip a name to save it" })
        }
    }

    /// More than blanks.
    static func isName(_ text: String) -> Bool { !text.allSatisfy(\.isWhitespace) }

    func save() {
        saved.value =
            "\(name.value). \(Self.places[place.value]) by \(Self.ways[way.value].lowercased()). "
            + "People: \(Int(people.value.rounded())). Nights: \(Int(nights.value.rounded()))."
            + (breakfast.value ? " With breakfast." : "") + (quiet.value ? " A quiet room." : "")
            + (notes.value.isEmpty ? "" : " Notes: \(notes.value)")
    }
}
