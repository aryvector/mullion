import Foundation
import Mullion

/// The demo's page of messages (SPEC 14; CONTROLS, "Messages"): an empty state, the three kinds of inline
/// message, a dialog for a choice that cannot be undone, buttons with a hint and so with a tooltip, and the
/// hint in the status line. No toast: the kit has none.
@MainActor struct MessagesPage {
    private let asks = Value(false, undo: false)
    private let said = Value("nothing was removed")
    private let check = Value(DemoData.check)
    private let problem = Value(DemoData.failure ?? "")

    var window: Window {
        Window(DemoData.name, width: DemoData.windowSize.width, height: DemoData.windowSize.height) {
            Column {
                EmptyState("No recordings yet", "Drop recordings here, or bring them in.") {
                    Button("Bring in recordings") { [said] in said.value = "the demo has no recordings to bring in" }
                        .hint("Opens the place your recordings are in.")
                }
                Message(.note, "The project is saved as you work.")
                Message(.warning, check, dismissible: true)
                Message(.problem, problem) {
                    Link("Free up space") { [problem, said] in
                        problem.value = ""
                        said.value = "space was freed: export can run again"
                    }
                }
                Row {
                    Button("Remove every clip…") { [asks] in asks.value = true }
                        .hint("Asks first: this cannot be undone.")
                    Button("Export", when: problem.map(\.isEmpty)) { [said] in said.value = "the export ran" }
                        .hint("Makes the video. It needs free space on the disk.")
                    // A message that was dismissed shows again when it says something anew.
                    Button("Show the messages again") { [check, problem, said] in
                        check.value = ""
                        check.value = DemoData.check
                        problem.value = DemoData.failure ?? ""
                        said.value = "the messages are back"
                    }
                    .hint("Brings back the messages that were dismissed or settled.")
                    Text(said)
                }
                Dialog(
                    "Remove every clip?", body: "The 12 clips of this project are removed. This cannot be undone.",
                    safe: "Keep the clips", act: "Remove 12 clips", destroys: true, shown: asks
                ) { [said] in
                    said.value = "12 clips were removed"
                }
            }
        } status: {
            Hint(said)
        }
    }
}
