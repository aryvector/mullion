import Foundation
import Mullion

/// The demo's page of fields (CONTROLS, "Entering"): text fields empty, filled, with a problem and turned
/// off, and what a field writes into its value.
@MainActor struct FieldsPage {
    private let empty = Value("")
    private let name = Value("the spring path")
    private let slashed = Value("a/b")
    private let kept = Value("old")
    private let off = Value("cannot be changed")
    private let names = Value("")
    private let greeting = Value("type a name, then press return")
    private let height = Value(30.0)
    private let heights = Value(30.0)
    private let opacity = Value(140.0)
    private let scale = Value(0.5)
    private let query = Value("")
    private let found = Value("fade")
    private let textCase = Value(1)
    private let textCases = Value(1)
    private let notes = Value(DemoData.notes)
    private let blank = Value("")

    var part: any Part {
        Column {
            Heading("fields")
            // Fields stand in a line by their tops, so that a message under one moves no other.
            Row(align: .start) {
                TextField("Empty", text: empty, placeholder: "Untitled")
                TextField("Filled", text: name)
                TextField("Checked", text: slashed) { DemoData.problem(in: $0) }
                TextField("Mixed", text: names, mixed: Differing.mixed(names))
                TextField("Off", text: off, when: Value(false))
            }
            Row {
                TextField("Taken on return", text: kept, commit: .whenDone)
                Button("Greet", style: .main, key: .return) { [greeting, kept] in
                    greeting.value = "hello, \(kept.value)"
                }
            }
            // A text that follows what is typed fills its line, so a long one is cut and widens no window.
            Text(greeting, rank: .muted).width(.fill)
            Row(align: .start) {
                NumberField("Height", number: height, unit: "pt", unitSpoken: "points", range: 0...400)
                NumberField("Opacity", number: opacity, unit: "%", range: 0...100)
                NumberField("Scale", number: scale, step: 0.1, digits: 2)
                NumberField(
                    "Mixed", number: heights, unit: "pt", unitSpoken: "points", mixed: Differing.mixed(heights))
                NumberField("Off", number: height, unit: "pt", unitSpoken: "points", when: Value(false))
            }
            Row {
                SearchField("Search commands", text: query)
                SearchField("Search changes", text: found)
                SearchField("Off", text: found, when: Value(false))
            }
            Text(query.map { "search holds: \($0)" }, rank: .muted, verbatim: true).width(.fill)
            Row(align: .start) {
                TextArea("Notes", text: notes, lines: 2...4)
                TextArea("Empty", text: blank, placeholder: "Say what changed", lines: 2...4)
                TextArea("Off", text: notes, lines: 2...4, when: Value(false))
            }
            Row(align: .start) {
                Select("Case", options: DemoData.cases, selected: textCase)
                Select("Mixed", options: DemoData.cases, selected: textCases, mixed: Differing.mixed(textCases))
                Select("Off", options: DemoData.cases, selected: textCase, when: Value(false))
            }
            Text(name.map { "filled holds: \($0)" }, rank: .muted, verbatim: true).width(.fill)
        }
    }
}
