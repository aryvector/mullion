import Mullion

@main
struct Tasks: App {
    let tasks = ListValue(["write the spec", "measure on the mac", "build the small window"])
    let selected = Value<Int?>(nil)
    let draft = Value("")

    var commands: [Command] {
        [
            Command("task.remove", name: "remove", key: .delete,
                    hint: "takes the selected task off the list",
                    offHint: "select a task first",
                    when: selected.map { $0 != nil }) {
                if let row = selected.value { tasks.remove(at: row) }
            },
            // A plain button's action is no undo step (docs/values.md), so adding is a command too.
            Command("task.add", name: "add task", key: .command("n"),
                    hint: "puts the typed task at the end of the list") {
                guard !draft.value.isEmpty else { return }
                tasks.append(draft.value)
                draft.value = ""
            },
        ]
    }

    var window: Window {
        // A height lets the list (which fills) grow past the three starting rows.
        Window("tasks", width: 420, height: 360) {
            Panel("tasks") {
                List(tasks, selected: selected, named: "tasks") { task in Text(task, verbatim: true) }
            } actions: {
                Button(command: "task.remove", style: .bare)
            }
            Row {
                TextField("new task", text: draft)
                // Adding is the one action the window is for: its main button, which return in the field presses.
                Button(command: "task.add", style: .main)
            }
        } status: {
            Hint()
        }
    }
}
