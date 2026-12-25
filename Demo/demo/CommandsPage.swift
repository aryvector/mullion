import Foundation
import Mullion

/// The demo's page of commands (SPEC 7; CONTROLS, "Tool strip", "Menu" and "Collections"): a button, a toggle
/// button, a key chip and a menu made from commands, a command that cannot run, a tool strip down and one
/// across, and a list whose rows move.
///
/// ⇧⌘P searches every command, and ⌘, opens the settings with the theme picker and the shortcuts editor.
@MainActor struct CommandsPage {
    private let tool = Value(DemoData.tools[0].id)
    private let names = Value(true)
    private let namesAcross = Value(false)
    private let snap = Value(false)
    private let ran = Value("no command ran yet")
    private let takes = ListValue(DemoData.takes)
    private let take = Value(IndexSet(integer: 1))

    /// The page's commands, for the app to hand to the library.
    var commands: [Command] {
        [
            Command("clip.split", name: "Split clip", key: .command("k"), hint: "Cuts the clip in two.") { [ran] in
                ran.value = "ran last: split clip"
            },
            Command("clip.snap", name: "Snap", key: Key("s"), hint: "Clips snap to each other.", on: snap) { [snap] in
                snap.value.toggle()
            },
            Command("clip.paste", name: "Paste clip", hint: "Copy a clip first.", when: Value(false)) {},
        ]
            + DemoData.tools.map { tool in
                // The last tool cannot be used now: a tool strip shows such a tool turned off.
                let enabled: Reading<Bool>? = tool.id == DemoData.tools.last?.id ? Value(false) : nil
                // The tool in use is the ticked one wherever the tools are listed, as in the menu of "Clip".
                let inUse = self.tool.map { $0 == tool.id }
                return Command(tool.id, name: tool.name, key: tool.key, when: enabled, on: inUse, icon: tool.icon) {
                    [ran] in
                    ran.value = "ran last: the tool \(tool.name.lowercased())"
                }
            }
    }

    var part: any Part {
        let tools = DemoData.tools.map(\.id)
        return Column {
            Heading("commands")
            Row {
                Button(command: "clip.split")
                KeyChip(command: "clip.split")
                ToggleButton(command: "clip.snap")
                Button(command: "clip.paste")
                Button(
                    "Clip",
                    menu: Menu([
                        "clip.split", "clip.snap", "clip.paste", .divider,
                        .submenu("Tool", tools.map(Menu.Item.command)),
                    ])
                )
                .hint("Opens the commands for a clip.")
            }
            Text(ran, rank: .muted)
            Text("⇧⌘P searches every command; ⌘, opens the settings; paste clip cannot run", rank: .muted)
            Heading("tool strip", level: 2)
            ToolStrip(tools, selected: tool, showsNames: namesAcross, .across)
            Text(tool.map { DemoData.toolLine($0) }, rank: .muted, verbatim: true)
            // Last before the next heading, with nothing beside it: hiding its names moves nothing.
            ToolStrip(tools, selected: tool, showsNames: names)
            Heading("rows that move", level: 2)
            List(takes, selected: take, named: "Takes", reorder: true) {
                Text($0, verbatim: true)
            }
            .menu(Menu([.command("edit.rowsUp"), .command("edit.rowsDown")]))
            .height(.fixed(DemoData.takesHeight))
            Text("drag a take, or select takes and press ⌥⌘↑ or ⌥⌘↓; a right click opens the same two", rank: .muted)
        }
    }
}
