import Mullion

/// The demo's page of buttons (CONTROLS, "Buttons"): a button plain, with an icon, with a key, bare and off;
/// the main button at rest, off and while its action runs; toggle buttons and links.
///
/// Pointer over, pressed and keyboard focus are shown by using a button: move over it, hold it, tab to it.
@MainActor struct ButtonsPage {
    private let presses = Value(0)
    private let pressed = Value("nothing pressed yet")
    private let running = Value(false)
    private let rendering = Value(true)
    private let snap = Value(false)
    private let loop = Value(true)
    private let followed = Value("no link followed yet")

    private func press(_ name: String) {
        presses.value += 1
        pressed.value = "pressed last: \(name). presses so far: \(presses.value)"
    }

    var part: any Part {
        Column {
            Heading("buttons")
            Row {
                // No hint on the first: the picture of the page in use has the keyboard on it and no tooltip.
                Button("Duplicate") { press("duplicate") }
                Button("Add", icon: .add) { press("add") }.hint("Adds a new one at the end.")
                Button("Save as preset", key: .command("s")) { press("save as preset") }
                Button("Close", style: .bare, icon: .close) { press("close") }
                Button("Paste", when: Value(false)) {}.hint("Copy something first.")
            }
            Text(pressed, rank: .muted)
            Heading("main button", level: 2)
            Row {
                Button("Export", style: .main, key: .command("e"), running: running) { [running] in
                    running.value = false
                } action: { [running] in
                    running.value = true
                }
                // The action's progress shows next to its button.
                Progress(
                    done: running.map { on -> Double? in on ? nil : 0 },
                    note: running.map {
                        $0 ? "exporting: press stop, or escape while stop has the focus" : "not exporting"
                    })
            }
            Row {
                Button("Publish", style: .main, when: Value(false)) {}
                // One that runs from the start, to show "stop" without a press. A plain button: the window
                // has one main button, "export".
                Button("Render", running: rendering) { [rendering] in
                    rendering.value = false
                } action: { [rendering] in
                    rendering.value = true
                }
                Progress(
                    done: rendering.map { on -> Double? in on ? nil : 0 },
                    note: rendering.map { $0 ? "rendering: press stop to end it" : "not rendering" })
            }
            Text("publish is turned off; render runs until it is stopped", rank: .muted)
            Heading("toggle button and link", level: 2)
            Row {
                ToggleButton("Snap", on: snap).hint("Clips snap to each other.")
                ToggleButton("Loop", on: loop)
                ToggleButton("Mute", on: Value(true), when: Value(false))
                Link("Show in folder") { [followed] in followed.value = "followed: show in folder" }
                Link("Open the log", when: Value(false)) {}
            }
            Text(followed, rank: .muted)
        }
    }
}
