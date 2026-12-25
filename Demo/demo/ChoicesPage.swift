import Mullion

/// The demo's page of the controls that select and of ranges (CONTROLS, "Selecting" and "Ranges"): tick
/// boxes, a choice as a row and as a list, switches, sliders, progress bars and a level meter.
@MainActor struct ChoicesPage {
    private let region = Value(false)
    private let ticked = Value(true)
    private let some = Value(true)
    private let preset = Value(0)
    private let presets = Value(0)
    private let shape = Value(1)
    private let wrap = Value(false)
    private let grid = Value(true)
    private let grids = Value(true)
    private let opacity = Value(DemoData.opacity)
    private let opacities = Value(DemoData.opacity)
    private let zoom = Value(1.0)

    var part: any Part {
        Column {
            Heading("selecting")
            Row {
                TickBox("Source region", on: region)
                TickBox("Ticked", on: ticked)
                TickBox("Some", on: some, mixed: Differing.mixed(some))
                TickBox("Keep audio", on: ticked, when: Value(false))
            }
            Row {
                // A choice, a slider and a meter draw their name where they are asked to, and say it once.
                Choice("Export preset", options: DemoData.presets, selected: preset).labelled()
                Choice("Export preset, turned off", options: DemoData.presets, selected: preset, when: Value(false))
                    .labelled()
            }
            Row {
                Choice(
                    "Export preset of several", options: DemoData.presets, selected: presets,
                    mixed: Differing.mixed(presets)
                ).labelled()
            }
            Choice("What to export", options: DemoData.ranges, selected: shape, shape: .list).labelled(above: true)
            Row {
                Switch("Word wrap", on: wrap).hint("Long lines go on in the next line.")
                Switch("Snap to grid", on: grid)
                Switch("Rulers", on: grids, mixed: Differing.mixed(grids))
                Switch("Guides", on: grid, when: Value(false)).hint("Show the rulers first.")
            }
            Heading("ranges", level: 2)
            Row {
                Slider("Opacity", number: opacity) { DemoData.percent($0) }.labelled()
                Slider(
                    "Zoom", number: zoom, range: DemoData.zoomRange, step: DemoData.zoomStep,
                    marks: DemoData.zoomMarks
                ) { DemoData.times($0) }.labelled()
                Slider("Opacity, turned off", number: opacity, when: Value(false)) { DemoData.percent($0) }.labelled()
            }
            Row {
                Slider("Opacity of several", number: opacities, mixed: Differing.mixed(opacities)) {
                    DemoData.percent($0)
                }.labelled()
            }
            Row(align: .start) {
                Progress(done: Value(DemoData.done), note: Value("Exporting, 2 minutes left"))
                Progress(done: Value(nil))
                Progress(done: Value(DemoData.done), paused: Value(true))
            }
            Row(align: .start) {
                Progress(done: Value(1), note: Value("Exported to the Renders folder"))
                Progress(done: Value(DemoData.done), failed: Value(DemoData.failure))
            }
            Meter(
                "Level", level: Value(DemoData.level), range: DemoData.levelRange,
                warnFrom: DemoData.levelWarn, badFrom: DemoData.levelBad
            ) {
                DemoData.decibels($0)
            } speaks: {
                DemoData.decibelsSpoken($0)
            }.labelled()
        }
    }
}
