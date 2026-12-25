import Foundation
import Mullion

/// The demo's page of what an app says of itself, which no other page shows: parts of its own in the title
/// bar, a second window that is open while a value says so, rows of its own in command search, a shortcut set
/// it ships, commands made from a list, and commands of the library's renamed and taken away. Under them a
/// choice with a hint for each option, a question that destroys nothing, and a tree and a table with several
/// rows selected.
@MainActor struct MorePage {
    private let inspecting = Value(false)
    private let asks = Value(false)
    private let said = Value("")
    private let size = Value(1)
    private let places = ListValue(["front", "back"])
    private let roots = ListValue(DemoData.partRoots)
    private let inside = DemoData.partsInside.mapValues { ListValue($0) }
    private let leaf = ListValue<String>([])
    private let open = Value<Set<String>>(DemoData.partsOpen)
    private let parts = Value<Set<String>>(["title bar", "body"])
    private let clips = ListValue(DemoData.clips)
    private let chosen = Value(IndexSet([0, 2]))

    var window: Window {
        Window(DemoData.name, width: DemoData.windowSize.width, height: DemoData.windowSize.height) {
            page
        } bar: {
            ToggleButton("Inspector", on: inspecting).hint("Opens a small window beside this one.")
        } status: {
            Hint(said)
        }
    }

    /// Open while the button in the title bar is on. Closing it turns the button off.
    var windows: [Window] {
        [
            Window(
                DemoData.toolName, width: DemoData.toolSize.width, height: DemoData.toolSize.height, kind: .tool,
                shown: inspecting
            ) { Text("Nothing is selected.") }
        ]
    }

    var commands: [Command] {
        [
            Command(
                "more.clear", name: "Clear the line", hint: "Empties the line at the bottom of the window.",
                offHint: "The line is empty.", when: said.map { !$0.isEmpty }
            ) { [said] in
                said.value = ""
            },
            // The library's own: one under another name and key, one taken away.
            Command.standard("app.search", name: "Find a command", keys: [.command("k")]),
            Command.remove("view.theme"),
        ]
            // One for each row of a list, made again when the list changes.
            + Command.each(places) { [said] place in
                Command("more.bring.\(place)", name: "Bring to the \(place)") { said.value = "brought to the \(place)" }
            }
    }

    var searchRows: [SearchRow] {
        [SearchRow("About this page", group: "Help") { [said] in said.value = "this page shows what an app adds" }]
    }

    var shortcutSets: [ShortcutSet] { [ShortcutSet("Left hand", keys: ["more.clear": [Key("e")]])] }

    private var columns: [TableColumn<DemoData.Clip>] {
        [
            TableColumn("Name", cell: { Text($0.name, verbatim: true) }),
            TableColumn(
                "Length", align: .end, width: .fixed(DemoData.lengthWidth), cell: { Text($0.length, verbatim: true) }),
        ]
    }

    private var page: any Part {
        Column {
            Heading("an app's own")
            Text("⇧⌘P is ⌘K here, and lists a help page; the settings offer a shortcut set", rank: .muted)
            Row {
                Choice(
                    "Size", options: ["small", "medium", "large"], selected: size,
                    hints: ["Fits a phone.", "Fits a laptop.", "Fits a wall."])
                Button("Send the report…") { [asks] in asks.value = true }
                    .hint("Asks first, with the acting button as the main one: nothing is destroyed.")
                Button("Add a place") { [places] in places.append("place \(places.rows.count + 1)") }
                    .hint("Adds a row to the list the commands are made from.")
            }
            Heading("several rows selected", level: 2)
            Row(align: .start) {
                Column {
                    Text("Tree: shift and command select more", rank: .muted, size: .textSmall)
                    Tree(
                        roots, holds: { inside[$0] != nil }, children: { inside[$0] ?? leaf }, open: open,
                        selected: parts, named: "Parts", onOpen: { [said] in said.value = "opened \($0)" },
                        row: { Text($0, verbatim: true) })
                }
                Column {
                    Text("Table: return opens, a drag moves the rows", rank: .muted, size: .textSmall)
                    Table(
                        clips, columns: columns, selected: chosen, named: "Clips",
                        onOpen: { [said, clips] in said.value = "opened \(clips.rows[$0].name)" }, reorder: true)
                }
            }
            .height(.fixed(DemoData.collectionHeight))
            Dialog(
                "Send the report?", body: "It goes to the three people on the list.", safe: "Not now", act: "Send",
                shown: asks
            ) { [said] in
                said.value = "the report was sent"
            }
        }
    }
}
