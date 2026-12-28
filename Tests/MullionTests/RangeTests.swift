import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Ranges": slider, progress and meter. SPEC 15: "Idle costs nothing", "Motion stops when hidden".

@MainActor @Suite struct Ranges {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func show(mirrored: Bool = false, @Parts _ parts: () -> [any Part]) -> (surface: Surface, nodes: [Node]) {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 200))
        surface.mirrored = mirrored
        let root = Column(parts).padding(.space6).build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        func leaves(_ node: Node) -> [Node] { node.children.isEmpty ? [node] : node.children.flatMap(leaves) }
        return (surface, leaves(root))
    }

    private func pixel(_ surface: Surface, _ x: Double, _ y: Double) throws -> [UInt8] {
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        return picture.pixel(Int(x * 2), Int(y * 2))
    }

    private func bytes(_ color: Token<Color>) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

    private static let percent: @MainActor (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }

    // "Keys: left and right change it by a step; with shift, ten steps; home and end jump to the ends."
    @Test func aSliderIsMovedByTheArrowKeys() {
        let opacity = Value(0.5)
        let (surface, _) = show { Slider("Opacity", number: opacity, range: 0...1, step: 0.05) }
        surface.keyPressed(.tab)
        #expect(surface.keyPressed(.right))
        #expect(near(opacity.value, 0.55))
        surface.keyPressed(.left)
        surface.keyPressed(.left)
        #expect(near(opacity.value, 0.45))
        surface.keyPressed(Key.right.holding(.shift))
        #expect(near(opacity.value, 0.95))
        surface.keyPressed(Key.right.holding(.shift))
        #expect(opacity.value == 1)
        surface.keyPressed(.home)
        #expect(opacity.value == 0)
        surface.keyPressed(.end)
        #expect(opacity.value == 1)
        // Up, down and letters are not its keys.
        #expect(!surface.keyPressed(.up) && !surface.keyPressed(Key("a")))
    }

    // "Pointer: drag the knob, or click the track to move the knob there. Double-click puts back the default."
    @Test func aSliderFollowsThePointer() throws {
        let zoom = Value(0.2)
        let (surface, nodes) = show { Slider("Zoom", number: zoom, range: 0...1, step: 0.01) }
        let slider = try #require(nodes.first as? SliderNode)
        let track = slider.track.offsetBy(dx: slider.frame.minX, dy: slider.frame.minY)
        func point(_ part: Double) -> CGPoint { CGPoint(x: track.minX + track.width * part, y: track.midY) }
        surface.pointerDown(at: point(0.75))
        #expect(near(zoom.value, 0.75))
        surface.pointerDragged(to: point(0.4))
        #expect(near(zoom.value, 0.4))
        // Beyond the end the knob stays at the end, and the drag goes on outside the slider.
        surface.pointerDragged(to: CGPoint(x: 399, y: 190))
        #expect(zoom.value == 1)
        surface.pointerUp(at: CGPoint(x: 399, y: 190))
        surface.pointerDown(at: point(0.5), clicks: 2)
        surface.pointerUp(at: point(0.5))
        #expect(near(zoom.value, 0.2))
    }

    // "dragged: … true from the start of a drag until the button is let go, or escape puts back the number": all the
    // numbers of a drag come while it is true, however long the pointer rests, and so does the one escape puts back.
    @Test(arguments: ["slider", "field"]) func anAppIsToldOfADragFromItsStartToItsEnd(kind: String) throws {
        let (number, dragged, there) = (Value(50.0), Value(false, undo: false), Value(true))
        var steps: [[Double]] = []
        let watches = [
            dragged.watch { if dragged.value { steps.append([]) } },
            number.watch {
                if dragged.value { steps[steps.count - 1].append(number.value) } else { steps.append([-1]) }
            },
        ]
        let (surface, _) = show {
            Switcher(there) { there in
                if there, kind == "slider" {
                    Slider("Volume", number: number, range: 0...100, step: 1, dragged: dragged)
                } else if there {
                    NumberField("Volume", number: number, range: 0...100, dragged: dragged)
                }
            }
        }
        func control(_ node: Node?) -> ControlNode? {
            node.flatMap { $0 as? ControlNode ?? $0.children.lazy.compactMap(control).first }
        }
        let node = try #require(control(surface.root))
        let at: CGPoint
        if let slider = node as? SliderNode {
            at = CGPoint(x: node.frame.minX + slider.track.midX, y: node.frame.midY)
        } else {
            let field = try #require(node as? EntryNode)
            at = CGPoint(x: node.frame.minX + field.box.midX, y: node.frame.minY + field.box.midY)
        }
        func move(_ x: Double) { surface.pointerDragged(to: CGPoint(x: at.x + x, y: at.y)) }
        surface.pointerDown(at: at)
        move(20)
        move(40)
        let end = number.value
        #expect(dragged.value && end > 50)
        surface.pointerUp(at: at)
        #expect(!dragged.value && steps.count == 1 && steps[0].count == 2 && steps[0].last == end, "\(steps)")
        // Escape puts the number back, as part of the same drag, and what is left of the drag does nothing.
        surface.pointerDown(at: at)
        move(-20)
        move(-40)
        #expect(number.value < end && surface.keyPressed(.escape))
        #expect(number.value == end && !dragged.value && steps.count == 2 && steps[1].last == end, "\(steps)")
        move(-60)
        surface.pointerUp(at: at)
        #expect(number.value == end && !dragged.value && steps.count == 2 && node.isPressed == false)
        // It goes while it is dragged.
        surface.pointerDown(at: at)
        move(-20)
        #expect(dragged.value)
        there.value = false
        #expect(!dragged.value)
        surface.pointerUp(at: at)
        _ = watches
    }

    // A window that closes in a drag ends it; and undo of a command that ended one does not start it again.
    @Test(arguments: ["slider", "field"]) func aDragEndsWithItsWindowAndIsNoStepOfUndo(kind: String) throws {
        let (number, dragged, folded) = (Value(50.0), Value(false), Value(false))
        let host = WindowHost(
            Window("app", width: 400, height: 200) {
                Panel("a", folded: folded) {
                    if kind == "slider" {
                        Slider("Volume", number: number, range: 0...100, dragged: dragged)
                    } else {
                        NumberField("Volume", number: number, dragged: dragged)
                    }
                }
            }, look: look, undo: .builtIn, driven: true, kept: nil)
        let surface = host.surface
        func control(_ node: Node?) -> ControlNode? {
            node.flatMap { $0 as? SliderNode ?? $0 as? NumberFieldNode ?? $0.children.lazy.compactMap(control).first }
        }
        func drag() throws {
            surface.layoutSubtreeIfNeeded()
            let node = try #require(control(surface.root))
            let box = (node as? SliderNode)?.track ?? (node as? EntryNode)?.box ?? .zero
            let at = CGPoint(x: node.frame.minX + box.midX, y: node.frame.minY + box.midY)
            surface.pointerDown(at: at)
            surface.pointerDragged(to: CGPoint(x: at.x + 40, y: at.y))
            #expect(dragged.value)
        }
        try drag()
        surface.history?.run("Fold") { folded.value = true }
        #expect(!dragged.value)
        surface.pointerUp(at: .zero)
        #expect(surface.history?.undo() == true && !folded.value && !dragged.value)
        try drag()
        let end = number.value
        host.window.close()
        #expect(!dragged.value && number.value == end)
    }

    // A slider that is off starts no drag, and a click on its written number is none.
    @Test func noDragStartsOnASliderThatIsOffOrOnItsNumber() throws {
        let (number, dragged, on) = (Value(0.5), Value(false, undo: false), Value(false))
        let (surface, nodes) = show {
            Slider("Opacity", number: number, when: on, dragged: dragged, shows: Self.percent)
        }
        let slider = try #require(nodes.first as? SliderNode)
        let (line, end) = (
            CGPoint(x: slider.frame.minX + slider.track.midX, y: slider.frame.midY),
            CGPoint(x: slider.frame.maxX - 3, y: slider.frame.midY)
        )
        surface.pointerDown(at: line)
        #expect(!dragged.value && !surface.keyPressed(.escape))
        surface.pointerUp(at: line)
        on.value = true
        surface.pointerDown(at: end)
        #expect(!dragged.value)
        surface.pointerUp(at: end)
    }

    // "`marks` (ticks at given numbers, which the knob snaps to)."
    @Test func theKnobSnapsToAMark() throws {
        let speed = Value(0.0)
        let (surface, nodes) = show { Slider("Speed", number: speed, range: 0...2, step: 0.01, marks: [1]) }
        let slider = try #require(nodes.first as? SliderNode)
        let track = slider.track.offsetBy(dx: slider.frame.minX, dy: slider.frame.minY)
        surface.pointerDown(at: CGPoint(x: track.minX + track.width * 0.505, y: track.midY))
        #expect(speed.value == 1)
        surface.pointerDragged(to: CGPoint(x: track.minX + track.width * 0.6, y: track.midY))
        #expect(near(speed.value, 1.2))
    }

    // "Spoken: 'opacity, 60 percent, slider'." A screen reader can step it. "Mixed" shows the word.
    @Test func aSliderIsSpokenWithItsNumber() throws {
        let (opacity, mixed) = (Value(0.6), Value(false))
        let (surface, nodes) = show {
            Slider("Opacity", number: opacity, range: 0...1, step: 0.1, mixed: mixed, shows: Self.percent)
        }
        let slider = try #require(nodes.first as? SliderNode)
        var item = try #require(slider.items.first)
        guard case .slider = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Opacity" && item.value == "60%")
        let adjust = try #require(item.adjust)
        adjust(1)
        #expect(near(opacity.value, 0.7))
        mixed.value = true
        item = try #require(slider.items.first)
        #expect(item.value == "mixed")
        // The filled part of the line is gone while the things differ; the first change sets them all.
        let track = slider.track.offsetBy(dx: slider.frame.minX, dy: slider.frame.minY)
        #expect(try pixel(surface, track.minX + 2, track.midY) == bytes(.edge))
        mixed.value = false
        #expect(try pixel(surface, track.minX + 2, track.midY) == bytes(.accent))
    }

    // "States: known (a bar and a percentage)." "Spoken: 'exporting, 42 percent, 2 minutes left'."
    @Test func aProgressBarShowsHowMuchIsDone() throws {
        let done = Value<Double?>(0.42)
        let (surface, nodes) = show { Progress(done: done, note: Value("Exporting, 2 minutes left")) }
        let progress = try #require(nodes.first as? ProgressNode)
        let bar = progress.bar.offsetBy(dx: progress.frame.minX, dy: progress.frame.minY)
        #expect(try pixel(surface, bar.minX + bar.width * 0.2, bar.midY) == bytes(.accent))
        #expect(try pixel(surface, bar.minX + bar.width * 0.8, bar.midY) == bytes(.track))
        let item = try #require(progress.items.first)
        guard case .progress = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        // A percentage is written the way the region of this Mac writes one: "42%" in most.
        #expect(item.name == "Exporting, 2 minutes left" && item.value == Words.percent(0.42))
        #expect(progress.word.contains("42") && Words.percent(0.999) == Words.percent(0.99))
        done.value = 1
        #expect(progress.word == "finished")
        done.value = nil
        #expect(progress.word == "working")
    }

    // "Cost: it redraws at most a few times a second, however often its value is set."
    @Test func aProgressBarIsNotDrawnForEveryChange() throws {
        let done = Value<Double?>(0)
        let (surface, _) = show { Progress(done: done) }
        surface.drawNow()
        let before = surface.counts.draws
        done.value = 0.01
        surface.drawNow()
        #expect(surface.counts.draws > before)
        let shown = surface.counts.draws
        for step in 2...60 { done.value = Double(step) / 100 }
        surface.drawNow()
        #expect(surface.counts.draws == shown)
        // When the wait is over the newest value is drawn, once, and a new wait starts.
        #expect(surface.beats.count == 1)
        surface.beats.fireAll()
        surface.drawNow()
        let after = surface.counts.draws
        #expect(after > shown)
        #expect(surface.beats.count == 1)
        // A wait in which nothing changed is the last: no timer is left behind.
        surface.beats.fireAll()
        surface.drawNow()
        #expect(surface.counts.draws == after)
        #expect(surface.beats.count == 0)
    }

    // "Unknown (a block that moves, with the word 'working')." "Reduced motion: the unknown block stands
    // still; the word stays." SPEC 15: no timer while nothing needs one.
    @Test func theBlockOfAnUnknownAmountMovesByBeatsAndStandsStillWhenMotionIsReduced() throws {
        let done = Value<Double?>(0.5)
        let (surface, nodes) = show { Progress(done: done) }
        let progress = try #require(nodes.first as? ProgressNode)
        #expect(surface.beats.count == 0)
        done.value = nil
        surface.layoutSubtreeIfNeeded()
        #expect(surface.beats.count == 1)
        let first = progress.block
        surface.beats.fireAll()
        #expect(progress.block != first)
        // Nothing runs while the window does not show: this surface is in no window.
        #expect(surface.beats.running == 0)
        look.reducesMotion = true
        let still = progress.block
        surface.beats.fireAll()
        #expect(progress.block == still && surface.beats.count == 0)
        #expect(progress.word == "working")
        // Motion is allowed again: the next layout starts it.
        look.reducesMotion = false
        surface.layoutSubtreeIfNeeded()
        #expect(surface.beats.count == 1)
        surface.beats.fireAll()
        #expect(progress.block != still)
        // Known again, the last wait ends and none follows.
        done.value = 0.7
        surface.beats.fireAll()
        surface.beats.fireAll()
        #expect(surface.beats.count == 0)
    }

    // "States: … failed (an inline message takes its place)." The message is text, with the mark of a problem,
    // and it is said once when it comes.
    @Test func aFailedProgressBarGivesItsPlaceToTheMessage() throws {
        let failed = Value<String?>(nil)
        let (surface, nodes) = show {
            Progress(done: Value(0.42), note: Value("Exporting, 2 minutes left"), failed: failed)
        }
        let progress = try #require(nodes.first as? ProgressNode)
        let bar = progress.bar.offsetBy(dx: progress.frame.minX, dy: progress.frame.minY)
        let spot = CGPoint(x: bar.minX + bar.width * 0.2, y: bar.midY)
        #expect(try pixel(surface, spot.x, spot.y) == bytes(.accent))
        failed.value = "The export stopped: the disk is full. Free some space, then export again."
        surface.layoutSubtreeIfNeeded()
        #expect(try pixel(surface, spot.x, spot.y) != bytes(.accent))
        let item = try #require(progress.items.first)
        guard case .text = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        // "Spoken: 'problem: export stopped, the disk is full.'"
        let spoken = "Problem: The export stopped: the disk is full. Free some space, then export again."
        #expect(progress.items.count == 1 && item.name == spoken)
        #expect(surface.said == spoken)
        // The message wraps in the bar's width and is whole: the part is as tall as its lines.
        #expect(progress.frame.height > 2 * look.theme[.textSmall])
        failed.value = nil
        surface.layoutSubtreeIfNeeded()
        #expect(try pixel(surface, spot.x, spot.y) == bytes(.accent))
    }

    // "Failed (an inline message takes its place)": the message is broken at the width the part has, not at
    // the least it could have, and the part is as tall as those lines and no taller.
    @Test func aFailedBarsMessageIsBrokenAtTheWidthItHas() throws {
        let failed = Value<String?>("The export stopped: the disk is full. Free some space, then export again.")
        // Beside another bar in a row, where a part that does not say it wraps is asked with no width.
        let (surface, nodes) = show {
            Row(align: .start) {
                Progress(done: Value(1))
                Progress(done: Value(0.42), failed: failed)
            }
        }
        surface.layoutSubtreeIfNeeded()
        func bars(_ node: Node) -> [ProgressNode] {
            ((node as? ProgressNode).map { [$0] } ?? []) + node.children.flatMap(bars)
        }
        let progress = try #require(nodes.flatMap(bars).last)
        var lines = ProblemLines(kind: Words.problem)
        lines.lay(failed.value, width: progress.frame.width, look.theme, look)
        #expect(progress.frame.width > 150 && lines.rows.count <= 4)
        #expect(progress.message == lines.rows)
        // To a point: the part's box lies on whole pixels.
        #expect(abs(progress.frame.height - max(lines.height(look.theme), look.theme.lineHeight())) < 1)
    }

    // CONTROLS, "Inline message": "an outline in … `color.bad`; a mark and the kind as a word in bold; the
    // text". "Spoken: 'problem: export stopped, the disk is full.'"
    @Test func aFailedBarsMessageHasTheOutlineAndTheKindOfAnInlineMessage() throws {
        let failed = Value<String?>("The export stopped: the disk is full.")
        let (surface, nodes) = show { Progress(done: Value(0.42), failed: failed) }
        let progress = try #require(nodes.first as? ProgressNode)
        let frame = progress.frame
        // The outline, on each side of the part's box.
        #expect(try pixel(surface, frame.minX + 0.25, frame.midY) == bytes(.bad))
        #expect(try pixel(surface, frame.maxX - 0.75, frame.midY) == bytes(.bad))
        #expect(try pixel(surface, frame.midX, frame.minY + 0.25) == bytes(.bad))
        #expect(try pixel(surface, frame.midX, frame.maxY - 0.75) == bytes(.bad))
        // The kind in bold, before the text and in the colour of the outline.
        #expect(progress.kindShown == "problem")
        let item = try #require(progress.items.first)
        #expect(item.name == "Problem: The export stopped: the disk is full.")
        surface.said = ""
        failed.value = "The drive is gone. Connect it, then export again."
        #expect(surface.said == "Problem: The drive is gone. Connect it, then export again.")
    }

    // "Spoken: 'exporting, 42 percent, 2 minutes left'. Read at steps, not on every change." A step is a
    // quarter of the way, and every change of state: paused, working, finished.
    @Test func aProgressBarIsReadAtStepsNotOnEveryChange() throws {
        let done = Value<Double?>(0.1)
        let paused = Value(false)
        let (surface, _) = show { Progress(done: done, note: Value("Exporting"), paused: paused) }
        func after(_ change: () -> Void) -> String {
            surface.said = ""
            change()
            surface.beats.fireAll()
            return surface.said
        }
        // Nothing is said of a bar that only came to the window.
        #expect(surface.said.isEmpty)
        #expect(after { done.value = 0.2 }.isEmpty)
        #expect(after { done.value = 0.26 } == "Exporting, \(Words.percent(0.26))")
        #expect(after { done.value = 0.4 }.isEmpty)
        #expect(after { paused.value = true } == "Exporting, paused")
        #expect(after { paused.value = false } == "Exporting, \(Words.percent(0.4))")
        #expect(after { done.value = nil } == "Exporting, working")
        #expect(after { done.value = 1 } == "Exporting, finished")
    }

    // "Segments filled up to the level, in `color.accent`, then `color.warn`, then `color.bad`, with the
    // number beside it." "Spoken: 'level, minus 6 decibels'."
    @Test func aMeterFillsItsSegmentsUpToTheLevel() throws {
        let level = Value(-6.0)
        let (surface, nodes) = show {
            Meter("Level", level: level, range: -60...0, warnFrom: -12, badFrom: -3) {
                "\(Int($0)) dB"
            } speaks: {
                "\($0 < 0 ? "minus " : "")\(Int(abs($0))) decibels"
            }
        }
        let meter = try #require(nodes.first as? MeterNode)
        #expect(meter.items.first?.value == "minus 6 decibels")
        let boxes = meter.segments.map { $0.offsetBy(dx: meter.frame.minX, dy: meter.frame.minY) }
        #expect(boxes.count == 12)
        func colour(_ index: Int) throws -> [UInt8] { try pixel(surface, boxes[index].midX, boxes[index].midY) }
        // Each segment is 5 dB. Eleven are lit, up to the one the level is in. Those that end above -12 warn.
        #expect(try colour(0) == bytes(.accent))
        #expect(try colour(8) == bytes(.accent))
        #expect(try colour(10) == bytes(.warn))
        #expect(try colour(11) == bytes(.track))
        level.value = 0
        #expect(try colour(11) == bytes(.bad))
        let item = try #require(meter.items.first)
        guard case .level = item.role else {
            Issue.record("spoken as \(item.role)")
            return
        }
        #expect(item.name == "Level" && item.value == "0 decibels")
        // Without `speaks`, what is written beside it is said.
        let (_, plain) = show { Meter("Level", level: level, range: -60...0) { "\(Int($0)) dB" } }
        #expect((plain.first as? MeterNode)?.items.first?.value == "0 dB")
    }

    // A level may go past the end of the range. The number beside it is then longer than those at the ends, and it is
    // written whole all the same (SPEC 10: text is not cut without a mark).
    @Test func aMeterHasTheRoomForANumberPastItsRange() throws {
        let level = Value(20.0)
        let (surface, nodes) = show { Meter("Spent", level: level, range: 0...100) { "\(Int($0)) of 100" } }
        let meter = try #require(nodes.first as? MeterNode)
        let before = meter.frame.width
        level.value = 12345
        surface.layoutSubtreeIfNeeded()
        func wide(_ text: String) -> Double {
            look.fonts.width(of: text, family: look.theme[.fontMono], size: look.theme[.textBody], bold: false)
        }
        #expect(Double(meter.frame.width - before) == wide("12345 of 100") - wide("100 of 100"))
    }

    // "Cost: one small area redrawn per update, at most once per frame."
    @Test func manyUpdatesOfAMeterAreOneDraw() {
        let level = Value(0.0)
        let (surface, _) = show { Meter("Memory", level: level, range: 0...100) }
        surface.drawNow()
        let before = surface.counts.draws
        for step in 1...100 { level.value = Double(step) }
        surface.drawNow()
        #expect(surface.counts.draws == before + 1)
        #expect(surface.counts.layouts == 1)
    }

    // "Never while the window is hidden." SPEC 15: "Motion stops when hidden." What changed while the window
    // was out of sight is drawn when it shows again.
    @Test func aMeterIsNotDrawnWhileItsWindowIsHidden() throws {
        let level = Value(0.0)
        let (surface, nodes) = show { Meter("Memory", level: level, range: 0...100) }
        let meter = try #require(nodes.first as? MeterNode)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.contentView = surface
        // The test is the window's screen: it says when the window shows.
        surface.runsUnseen = true
        surface.drawNow()
        let before = surface.counts.draws
        surface.runsUnseen = false
        for step in 1...100 { level.value = Double(step) }
        surface.drawNow()
        #expect(surface.counts.draws == before)
        surface.runsUnseen = true
        surface.drawNow()
        #expect(surface.counts.draws > before)
        let last = try #require(meter.segments.last).offsetBy(dx: meter.frame.minX, dy: meter.frame.minY)
        #expect(try pixel(surface, last.midX, last.midY) == bytes(.accent))
    }

    // SPEC 16: a theme file is not trusted. One that sets a time to nought does not make a beat that comes
    // round at once, again and again: no beat is shorter than a frame.
    @Test func noBeatIsShorterThanAFrame() {
        let beats = Beats()
        #expect(beats.after(0) {}.seconds == Beats.shortest / 1000)
        #expect(beats.after(-5) {}.seconds == Beats.shortest / 1000)
        #expect(beats.after(.nan) {}.seconds == Beats.shortest / 1000)
        #expect(beats.after(240) {}.seconds == 0.24)
    }

    // SPEC 16: "Mullion never crashes, hangs or …". Work that is done piece by piece rests between two pieces
    // for a time of its own, shorter than a frame. That rest is never nothing either: a piece that asks for the
    // next would come round without an end.
    @Test func aRestBetweenTwoPiecesOfWorkIsNeverNothing() {
        let beats = Beats()
        #expect(beats.soon(2.5) {}.seconds == 0.0025)
        #expect(beats.soon(0) {}.seconds == Beats.least / 1000 && beats.soon(.nan) {}.seconds == Beats.least / 1000)
        #expect(beats.soon(-1) {}.seconds == Beats.least / 1000)
    }

    // "Mixed": "the first change sets the value for all of them", also to the number the value holds already.
    @Test func fromMixedASliderTellsTheNumberItHoldsAlready() throws {
        let (zoom, mixed) = (Value(0.5), Value(true))
        var told = 0
        let watch = zoom.watch { told += 1 }
        let (surface, nodes) = show { Slider("Zoom", number: zoom, range: 0...1, step: 0.5, mixed: mixed) }
        let slider = try #require(nodes.first as? SliderNode)
        let track = slider.track.offsetBy(dx: slider.frame.minX, dy: slider.frame.minY)
        let middle = CGPoint(x: track.midX, y: track.midY)
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(zoom.value == 0.5 && told == 1)
        mixed.value = false
        surface.pointerDown(at: middle)
        surface.pointerUp(at: middle)
        #expect(told == 1)
        _ = watch
    }

    // "`shows`: the number at its end, which can be clicked and typed." A click on the number moves no knob:
    // it puts the cursor into it. The number is typed as it is shown: 75 for "75%".
    @Test func aSlidersNumberIsClickedAndTyped() throws {
        let opacity = Value(0.6)
        let (surface, nodes) = show {
            Slider("Opacity", number: opacity, range: 0...1, step: 0.01, shows: Self.percent)
            Button("Other") {}
        }
        let slider = try #require(nodes.first as? SliderNode)
        let number = CGPoint(x: slider.frame.maxX - 6, y: slider.frame.midY)
        func click() {
            surface.pointerDown(at: number)
            surface.pointerUp(at: number)
        }
        let knob = slider.ringBox
        click()
        #expect(opacity.value == 0.6 && surface.focused === slider)
        #expect(surface.editor?.string == "60")
        // The focus ring goes where the keys go: round the number while it is typed, not round the knob.
        #expect(slider.ringBox.minX > knob.maxX && slider.ringBox.maxX == slider.frame.width)
        // The text view has the keyboard and says so itself: the slider is not told as focused beside it.
        #expect(slider.items.first?.hasFocus == false)
        try #require(surface.editor).insertText("75", replacementRange: NSRange(location: NSNotFound, length: 0))
        // Typing sets nothing yet, and the arrows are the text's while it is typed.
        #expect(opacity.value == 0.6 && !surface.keyPressed(.left))
        #expect(!surface.keyPressed(.return) && surface.editor == nil)
        #expect(near(opacity.value, 0.75))
        #expect(slider.ringBox.size == knob.size)
        // Escape leaves the number as it was; so does a text that is no number. Beyond the range it stops.
        click()
        try #require(surface.editor).insertText("10", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(surface.keyPressed(.escape) && surface.editor == nil && near(opacity.value, 0.75))
        click()
        try #require(surface.editor).insertText("lots", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.keyPressed(.return)
        #expect(near(opacity.value, 0.75))
        // "As it is shown": the number may be typed with what the slider writes after it.
        click()
        try #require(surface.editor).insertText("40%", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.keyPressed(.return)
        #expect(near(opacity.value, 0.4))
        click()
        try #require(surface.editor).insertText("250", replacementRange: NSRange(location: NSNotFound, length: 0))
        // Leaving the slider takes what was typed, as leaving a field does.
        surface.keyPressed(.tab)
        #expect(opacity.value == 1 && surface.editor == nil)
    }

    // As in a number field: up and down step the number while it is typed, by ten with shift, from what was typed. It is
    // open still, to be typed over, and escape leaves what the arrows set.
    @Test func upAndDownStepASlidersNumberWhileItIsTyped() throws {
        let level = Value(0.0)
        let (surface, nodes) = show {
            Slider("Level", number: level, range: -60...12, step: 0.1) { "\(($0 * 10).rounded() / 10) dB" }
        }
        let slider = try #require(nodes.first as? SliderNode)
        func type(_ text: String) throws {
            try #require(surface.editor).insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        // On the slider itself they are for the area around it, as before.
        surface.focus(slider)
        #expect(!surface.keyPressed(.up) && level.value == 0)
        clickNumber(of: slider, on: surface)
        #expect(surface.keyPressed(.up) && level.value == 0.1)
        #expect(surface.editor?.string == "0.1" && surface.focused === slider)
        // The number is selected: what is typed next stands in its place.
        try type("-9")
        #expect(surface.keyPressed(.up) && level.value == -8.9 && surface.editor?.string == "-8.9")
        #expect(surface.keyPressed(Key.down.holding(.shift)) && level.value == -9.9)
        // Also where the step ends on the number that the slider holds already.
        try type("-10")
        #expect(surface.keyPressed(.up) && level.value == -9.9 && surface.editor?.string == "-9.9")
        #expect(surface.keyPressed(.escape) && surface.editor == nil && level.value == -9.9)
        clickNumber(of: slider, on: surface)
        try type("12")
        #expect(surface.keyPressed(.up) && level.value == 12 && surface.editor?.string == "12.0")
    }

    /// A press and a release on the number at the slider's end.
    private func clickNumber(of slider: SliderNode, on surface: Surface) {
        let number = CGPoint(x: slider.frame.maxX - 16, y: slider.frame.midY)
        surface.pointerDown(at: number)
        surface.pointerUp(at: number)
    }

    // "A number the app sets is kept as it is": to look at it is no change. A number is taken only when it was typed.
    @Test func leavingASlidersNumberWithNothingTypedSetsNothing() throws {
        let opacity = Value(0.333)
        var told = 0
        let watch = opacity.watch { told += 1 }
        let (surface, nodes) = show {
            Slider("Opacity", number: opacity, range: 0...1, step: 0.01, shows: Self.percent)
            Button("Other") {}
        }
        let slider = try #require(nodes.first as? SliderNode)
        for leave in [Key.tab, .return] {
            clickNumber(of: slider, on: surface)
            #expect(surface.editor?.string == "33")
            surface.keyPressed(leave)
            #expect(surface.editor == nil && opacity.value == 0.333 && told == 0)
        }
        _ = watch
    }

    // "Click the track to move the knob there", also while the number is typed: the press ends the typing, and the
    // number the knob was moved to stays.
    @Test func aPressOnTheLineEndsTheTypingAndItsNumberStays() throws {
        let opacity = Value(0.6)
        let (surface, nodes) = show {
            Slider("Opacity", number: opacity, range: 0...1, step: 0.01, shows: Self.percent)
            Button("Other") {}
        }
        let slider = try #require(nodes.first as? SliderNode)
        func press(at part: Double) {
            let x = slider.frame.minX + slider.track.minX + part * slider.track.width
            surface.pointerDown(at: CGPoint(x: x, y: slider.frame.midY))
            surface.pointerUp(at: CGPoint(x: x, y: slider.frame.midY))
        }
        clickNumber(of: slider, on: surface)
        press(at: 0.8)
        #expect(near(opacity.value, 0.8) && surface.editor == nil && surface.focused === slider)
        surface.keyPressed(.tab)
        #expect(near(opacity.value, 0.8))
        // Also where the knob stands already, with another number half typed.
        clickNumber(of: slider, on: surface)
        try #require(surface.editor).insertText("25", replacementRange: NSRange(location: NSNotFound, length: 0))
        press(at: 0.8)
        surface.keyPressed(.tab)
        #expect(near(opacity.value, 0.8))
    }

    // A number set from elsewhere while the slider's is typed shows in the text view, as in a field, and stays when
    // the slider is left. The number it had before can be typed again.
    @Test func aSlidersNumberThatIsOpenFollowsAChangeFromElsewhere() throws {
        let opacity = Value(0.6)
        let (surface, nodes) = show {
            Slider("Opacity", number: opacity, range: 0...1, step: 0.01, shows: Self.percent)
            Button("Other") {}
        }
        let slider = try #require(nodes.first as? SliderNode)
        clickNumber(of: slider, on: surface)
        opacity.value = 0.8
        #expect(surface.editor?.string == "80")
        surface.keyPressed(.tab)
        #expect(opacity.value == 0.8)
        // Escape leaves the number of the change as well, whatever was typed.
        clickNumber(of: slider, on: surface)
        opacity.value = 0.7
        try #require(surface.editor).insertText("10", replacementRange: NSRange(location: 0, length: 2))
        #expect(surface.keyPressed(.escape) && opacity.value == 0.7)
        clickNumber(of: slider, on: surface)
        opacity.value = 0.6
        let editor = try #require(surface.editor)
        editor.selectAll(nil)
        editor.insertText("80", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.keyPressed(.tab)
        #expect(near(opacity.value, 0.8))
    }

    // Where the number stands it is typed, also after the slider was scrolled or the window made wider; what a
    // scrolled area cuts off of the slider is cut off of the text view.
    @Test func theTextViewOfASlidersNumberMovesWithTheSlider() throws {
        let surface = Surface(look: look, size: CGSize(width: 400, height: 120))
        surface.show(
            Scroll {
                // Beside the area's bar, which is met first over the end of what it scrolls.
                Column { Slider("Opacity", number: Value(0.6), range: 0...1, step: 0.01, shows: Self.percent) }
                    .padding(.space6)
                Spacer().height(.fixed(400))
            })
        surface.layoutSubtreeIfNeeded()
        let scroll = try #require(surface.root as? ScrollNode)
        func sliders(_ node: Node) -> [SliderNode] {
            ((node as? SliderNode).map { [$0] } ?? []) + node.children.flatMap(sliders)
        }
        let slider = try #require(sliders(scroll).first)
        clickNumber(of: slider, on: surface)
        surface.layoutSubtreeIfNeeded()
        let host = try #require(surface.editor?.host)
        let before = (box: host.box, end: slider.frame.maxX)
        #expect(before.box.minX > slider.frame.midX && before.box.height > 0)
        surface.setFrameSize(CGSize(width: 500, height: 120))
        surface.layoutSubtreeIfNeeded()
        #expect(slider.frame.maxX > before.end)
        #expect(host.box.minX - before.box.minX == slider.frame.maxX - before.end)
        #expect(host.box.minY == before.box.minY)
        #expect(scroll.scroll(by: CGSize(width: 0, height: -100)))
        surface.layoutSubtreeIfNeeded()
        #expect(host.box.minY == before.box.minY - 100 && host.frame.height == 0)
    }

    // SPEC 5: "In a right-to-left window a control is turned round inside its own box: what it draws, where it is
    // pressed, its focus ring". The number stands at the slider's left end, and is typed there, inside its ring.
    @Test func rightToLeftASlidersNumberIsTypedWhereItStands() throws {
        let (surface, nodes) = show(mirrored: true) {
            Slider("Opacity", number: Value(0.6), range: 0...1, step: 0.01, shows: Self.percent)
        }
        let slider = try #require(nodes.first as? SliderNode)
        let number = CGPoint(x: slider.frame.minX + 6, y: slider.frame.midY)
        surface.pointerDown(at: number)
        surface.pointerUp(at: number)
        let host = try #require(surface.editor?.host).frame
        let ring = slider.onSurface(slider.ringBox)
        #expect(ring.minX == slider.frame.minX && ring.maxX < slider.frame.midX)
        #expect(host.minX >= ring.minX && host.maxX <= ring.maxX)
    }

    // "Mixed": "It then shows the word 'mixed' in `color.muted`", also on a slider that writes no number. The
    // room of the word is kept while the slider can be mixed, so the line is as long when it is not.
    @Test func aMixedSliderThatWritesNoNumberShowsTheWord() throws {
        let mixed = Value(true)
        let (surface, nodes) = show { Slider("Zoom", number: Value(0.5), mixed: mixed) }
        let slider = try #require(nodes.first as? SliderNode)
        let word = look.fonts.width(
            of: look.shown(Words.mixed), family: look.theme[.fontMono], size: look.theme[.textBody], bold: false)
        #expect(slider.track.maxX <= slider.frame.width - word)
        let end = CGRect(
            x: slider.frame.maxX - word, y: slider.frame.minY, width: word, height: slider.frame.height)
        let image = try #require(surface.picture())
        let picture = try #require(Picture(image))
        func isInked() -> Bool {
            (Int(end.minY * 2)..<Int(end.maxY * 2)).contains { y in
                (Int(end.minX * 2)..<Int(end.maxX * 2)).contains { picture.pixel($0, y) != bytes(.bg) }
            }
        }
        #expect(isInked())
        let track = slider.track
        mixed.value = false
        surface.layoutSubtreeIfNeeded()
        #expect(slider.track == track)
    }

    // "States: rest, pointer over, dragging, focus, off." "No state is shown by colour alone": the knob that
    // is dragged is wider than the one at rest.
    // "`shows`: the number at its end": all of it, also where it is wider than the numbers at the ends of the range:
    // "62.5" is not cut to "62." in 0 to 100.
    @Test func aSlidersNumberIsNeverCut() throws {
        let level = Value(62.5)
        let (surface, nodes) = show {
            Slider("Level", number: level, range: 0...100, shows: { String(format: "%g", $0) })
        }
        let slider = try #require(nodes.first as? SliderNode)
        let theme = look.theme
        func fits(_ word: String) -> Bool {
            let room = slider.frame.width - slider.track.maxX - theme[.space4] / 2 - 2 * theme[.lineFocus]
            return room - theme[.space4] >= slider.width(word, theme) - 1e-9
        }
        #expect(fits("62.5"))
        level.value = 12.25
        surface.layoutSubtreeIfNeeded()
        #expect(fits("12.25"))
    }

    // A control stays where it is. The line's ends stay while the slider is worked and while its number is set from
    // elsewhere: "level" of the sample `panels`, written as that sample writes it, from 63 to 87.5, which its bars
    // give. By keys, by a drag and by a typed number with one digit after the point the ends stay too.
    @Test func theEndsOfTheLineStayWhileTheNumberChanges() throws {
        let level = Value(63.0)
        let written: @MainActor (Double) -> String = { $0 == $0.rounded() ? "\(Int($0))" : "\($0)" }
        let (surface, nodes) = show {
            Slider("level", number: level, range: 0...100, shows: written).labelled()
            Button("Other") {}
        }
        let slider = try #require(nodes.lazy.compactMap { $0 as? SliderNode }.first)
        let ends = slider.onSurface(slider.track)
        func stays(_ why: String) {
            surface.layoutSubtreeIfNeeded()
            let now = slider.onSurface(slider.track)
            #expect(now.minX == ends.minX && now.maxX == ends.maxX, "\(why): \(ends) became \(now)")
        }
        level.value = 87.5
        stays("87.5 from the bars")
        surface.focus(slider)
        surface.keyPressed(.left)
        surface.keyPressed(.end)
        stays("the keys")
        surface.pointerDown(at: CGPoint(x: ends.minX + ends.width * 0.333, y: ends.midY))
        surface.pointerDragged(to: CGPoint(x: ends.minX + ends.width * 0.7, y: ends.midY))
        surface.pointerUp(at: CGPoint(x: ends.minX + ends.width * 0.7, y: ends.midY))
        stays("a drag")
        let number = CGPoint(x: slider.frame.maxX - 2, y: slider.frame.midY)
        surface.pointerDown(at: number)
        surface.pointerUp(at: number)
        try #require(surface.editor).insertText("12.5", replacementRange: NSRange(location: NSNotFound, length: 0))
        surface.keyPressed(.return)
        #expect(level.value == 12.5)
        stays("a typed number")
    }

    // The slider "level" of the sample `panels`: "33.33" typed into it leaves the line's ends where they are. The
    // number the app gets is rounded to the digits of the low end and of half a step, and the screen reader is given
    // that number, not what was typed.
    @Test func aTypedNumberWithMoreDigitsLeavesTheEndsOfTheLineWhereTheyWere() throws {
        let level = Value(50.0)
        let written: @MainActor (Double) -> String = { $0 == $0.rounded() ? "\(Int($0))" : "\($0)" }
        let (surface, nodes) = show {
            Slider("level", number: level, range: 0...100, shows: written).labelled()
            Button("Other") {}
        }
        let slider = try #require(nodes.lazy.compactMap { $0 as? SliderNode }.first)
        let ends = slider.onSurface(slider.track)
        let number = CGPoint(x: slider.frame.maxX - 2, y: slider.frame.midY)
        func spoken() -> NSAccessibilityElement? {
            (surface.accessibilityChildren() ?? []).lazy.compactMap { $0 as? NSAccessibilityElement }.first {
                $0.accessibilityRole() == .slider
            }
        }
        for (typed, taken, said) in [("33.33", 33.3, "33.3"), ("7.123456", 7.1, "7.1"), ("99.99", 100, "100")] {
            surface.pointerDown(at: number)
            surface.pointerUp(at: number)
            try #require(surface.editor).insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
            surface.keyPressed(.return)
            surface.layoutSubtreeIfNeeded()
            let now = slider.onSurface(slider.track)
            #expect(level.value == taken, "\(typed) was taken as \(level.value)")
            #expect(now.minX == ends.minX && now.maxX == ends.maxX, "\(typed): \(ends) became \(now)")
            let element = try #require(spoken())
            #expect(element.accessibilityValueDescription() == said && element.accessibilityValue() as? Double == taken)
        }
    }

    // "Double-click puts back the default", and the line's ends stay while the user works the slider. A default with
    // more digits than a step, 12.25 in 0 to 100 by 1, is room the slider knows of beforehand.
    @Test func aDoubleClickOnADefaultWithMoreDigitsLeavesTheEndsOfTheLineWhereTheyWere() throws {
        let level = Value(50.0)
        let written: @MainActor (Double) -> String = { $0 == $0.rounded() ? "\(Int($0))" : "\($0)" }
        let (surface, nodes) = show {
            Slider("level", number: level, range: 0...100, step: 1, default: 12.25, shows: written).labelled()
        }
        let slider = try #require(nodes.lazy.compactMap { $0 as? SliderNode }.first)
        let ends = slider.onSurface(slider.track)
        let line = CGPoint(x: ends.midX, y: ends.midY)
        surface.pointerDown(at: line, clicks: 2)
        surface.pointerUp(at: line)
        surface.layoutSubtreeIfNeeded()
        let now = slider.onSurface(slider.track)
        #expect(level.value == 12.25)
        #expect(now.minX == ends.minX && now.maxX == ends.maxX, "\(ends) became \(now)")
    }

    // A step binary cannot hold (0.1), with every digit written: a key never leaves a float's tail
    // ("0.30000000000000004"), which would widen the room under the hand.
    @Test(arguments: [0.0...1.0, 0.0...10.0, -5.0...5.0])
    func keysOnAStepOfATenthLeaveTheEndsOfTheLineWhereTheyWere(range: ClosedRange<Double>) throws {
        let level = Value(range.lowerBound)
        let (surface, nodes) = show {
            Slider("level", number: level, range: range, step: 0.1, shows: { "\($0)" })
            Button("Other") {}
        }
        let slider = try #require(nodes.lazy.compactMap { $0 as? SliderNode }.first)
        let ends = slider.onSurface(slider.track)
        surface.focus(slider)
        var seen: Set<String> = []
        for key in Array(repeating: Key.right, count: 110) + Array(repeating: Key.left, count: 110) {
            surface.keyPressed(key)
            surface.layoutSubtreeIfNeeded()
            let now = slider.onSurface(slider.track)
            seen.insert("\(level.value)")
            #expect(now.minX == ends.minX && now.maxX == ends.maxX, "at \(level.value): \(ends) became \(now)")
        }
        #expect(seen.allSatisfy { $0.count <= 4 }, "\(seen.filter { $0.count > 4 })")
    }

    @Test func aKnobThatIsDraggedIsWider() throws {
        let (surface, nodes) = show { Slider("Zoom", number: Value(0.5)) }
        let slider = try #require(nodes.first as? SliderNode)
        let rest = slider.ringBox
        let knob = CGPoint(x: slider.frame.minX + rest.midX, y: slider.frame.minY + rest.midY)
        surface.pointerDown(at: knob)
        #expect(slider.ringBox.width > rest.width && slider.ringBox.midX == rest.midX)
        surface.pointerUp(at: knob)
        #expect(slider.ringBox == rest)
    }

    // "Double-click puts back the default": the number the app names, or the one the slider started with.
    @Test func aDoubleClickPutsBackTheDefaultTheAppNames() throws {
        let zoom = Value(3.0)
        let (surface, nodes) = show { Slider("Zoom", number: zoom, range: 0...4, default: 1) }
        let slider = try #require(nodes.first as? SliderNode)
        let middle = CGPoint(x: slider.frame.midX, y: slider.frame.midY)
        surface.pointerDown(at: middle, clicks: 2)
        surface.pointerUp(at: middle)
        #expect(zoom.value == 1)
    }

    // SPEC 13: focus is "always visible", and never left behind: the ring follows a knob that the keys move, so
    // that the place it was drawn at last is the place that is drawn again when the focus leaves.
    @Test func theRingFollowsAKnobThatTheKeysMove() throws {
        let zoom = Value(0.2)
        let (surface, _) = show {
            Slider("Zoom", number: zoom, range: 0...1, step: 0.1)
            Button("Other") {}
        }
        surface.keyPressed(.tab)
        let before = try #require(surface.ringDrawn)
        surface.keyPressed(.right)
        let after = try #require(surface.ringDrawn)
        #expect(after.minX > before.minX)
    }

    // SPEC 15: "Text is laid out once and kept until its text, font or width changes." A text that is cut
    // where it is drawn keeps the line that shows, and none of the tries of the search for the cut.
    @Test func aNoteThatIsCutKeepsTheLineThatShowsAndNoTry() throws {
        let note = Value("Exporting frame 1 of 9000 to the folder of the project")
        let surface = Surface(look: look, size: CGSize(width: 150, height: 200))
        surface.show(
            Column {
                Progress(done: Value(0.4), note: note)
                TextField("Name", text: Value("a value that is far too long for its field"))
            })
        _ = surface.picture()
        let first = look.fonts.keptLines
        _ = surface.picture()
        #expect(look.fonts.keptLines == first)
        for frame in 2...21 {
            note.value = "Exporting frame \(frame) of 9000 to the folder of the project"
            _ = surface.picture()
        }
        // One line for each note as it is shown, cut.
        #expect(look.fonts.keptLines == first + 20)
    }
}
