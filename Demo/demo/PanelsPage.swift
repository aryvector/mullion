import Foundation
import Mullion

/// The demo's page of window parts (SPEC 8; CONTROLS, "Window parts"): a title bar with a note, the layout
/// button and workspace tabs; panels with fold arrows, one of them folded; two panels stacked as tabs; the
/// lines between them; a status line with the hint.
///
/// A panel is dragged by its title to an edge of another, onto another, or out of the window. A right click
/// on a title opens its menu. ⌃⇥ goes from panel to panel.
@MainActor struct PanelsPage {
    private let workspace = Value("design", undo: false)
    private let themesFolded = Value(true, undo: false)
    private let kinds = ListValue(DemoData.kinds.map(\.name))
    private let kind = Value<Int?>(0)
    private let added = Value("saved")

    /// The page's command, for the app to hand to the library: the help that the menu of "kinds" lists.
    var commands: [Command] {
        [
            Command("help.kinds", name: "Help for kinds", hint: "Says what the kinds are for.") { [added] in
                added.value = "kinds group the parts of a design"
            },
            // A command, so that the kind it adds is a step of undo.
            Command("kinds.add", name: "Add", hint: "Puts a new kind at the end of the list.") { [kinds, added] in
                kinds.append("kind \(kinds.rows.count + 1)")
                added.value = "a kind was added"
            },
        ]
    }

    var window: Window {
        Window(
            DemoData.name, width: DemoData.windowSize.width, height: DemoData.windowSize.height,
            note: Value("document · saved 21:14")
        ) {
            Workspaces(current: workspace) {
                Workspace("edit", key: Key("1", [.option, .shift])) {
                    Split(.down) {
                        Panel("viewer") { Text("The video as it will be.") }
                        Panel("timeline") { Text("The clips from start to end.") }
                    }
                }
                Workspace("design", key: Key("2", [.option, .shift])) {
                    Split {
                        Area("kinds", smallest: DemoData.sideWidth, folds: true) {
                            Split(.down) {
                                Panel("kinds", count: kinds.count, help: "help.kinds") {
                                    List(kinds, selected: kind, named: "Kinds") { Text($0, verbatim: true) }
                                } actions: {
                                    Button(command: "kinds.add", style: .bare, icon: .add)
                                }
                                Panel("themes", count: Value(DemoData.themeKeys), folded: themesFolded) {
                                    Text("Dark, light and the two of more contrast.", lines: .wrap)
                                }
                            }
                        }
                        Area("stage", share: DemoData.stageShare) {
                            Tabs {
                                Panel("stage", note: Value("preview")) {
                                    Text("The part that is being designed.")
                                }
                                Panel("motion") { Text("How the part comes and goes.") }
                            }
                        }
                        Panel("parts") {
                            Text("title bar")
                            Text("body")
                            Text("border")
                        }
                    }
                }
                Workspace("export", key: Key("3", [.option, .shift])) {
                    Panel("queue") {
                        EmptyState("Nothing to export", "Finish a video, then export it from here.") {
                            Button("Go to edit") { [workspace] in workspace.value = "edit" }
                        }
                    }
                }
            }
        } status: {
            // The hint says what the pointer or the keyboard will do; the last result stands at the line's
            // end, where a hint never hides it.
            Hint()
            Text(added, rank: .muted, size: .textSmall)
        }
    }
}
