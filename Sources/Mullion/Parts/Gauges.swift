import CoreGraphics

/// How far work has come that takes longer than a moment (CONTROLS, "Progress").
///
/// ```swift
/// let done = Value<Double?>(nil)          // nil: how much is left is not known yet
/// Progress(done: done, note: status)      // status reads "Exporting, 2 minutes left"
/// ```
///
/// A bar that fills from 0 to 1 with the percentage beside it, and the note under it. While `done` is nil a
/// block moves along the bar beside the word "working"; with the system's "reduce motion" on, the block
/// stands still. At 1 it reads "finished". A screen reader says the note and the percentage when it comes
/// to the bar, and hears them again at every quarter of the way and when the state changes. While `failed`
/// holds a message, the message stands where the bar was.
///
/// Cost: one node. It is drawn at most a few times a second, however often its value is set, and the block
/// moves only while the window shows.
public struct Progress: BuiltIn {
    let done: Reading<Double?>
    let note: Reading<String>?
    let paused: Reading<Bool>?
    let failed: Reading<String?>?

    /// A progress bar that follows `done`.
    /// - Parameters:
    ///   - done: from 0 to 1, or nil while it is not known.
    ///   - note: what is happening and how long is left, shown under the bar and spoken as its name.
    ///   - paused: true while the work rests. The bar then stands still and reads "paused".
    ///   - failed: what went wrong and what to do next, while the work has failed. It takes the bar's place.
    public init(
        done: Reading<Double?>, note: Reading<String>? = nil, paused: Reading<Bool>? = nil,
        failed: Reading<String?>? = nil
    ) {
        self.done = done
        self.note = note
        self.paused = paused
        self.failed = failed
    }

    func node() -> Node { ProgressNode(self) }
}

@MainActor final class ProgressNode: Node {
    /// The bar fills from the leading edge.
    override var mirrorsInside: Bool { true }

    /// Data, not look: how many places the block of an unknown amount has along the bar.
    private static let places = 6
    /// Data, not look: how many steps of the way a screen reader hears of.
    private static let steps = 4.0

    private let progress: Progress
    private var watching: [Watch] = []
    /// The wait before it is next drawn. While it lasts, a change is noted and not drawn.
    private var beat: Beat?
    private(set) var isBehind = false
    /// The bar, counted from the node's corner.
    private(set) var bar = CGRect.zero
    /// The place of the block that shows an unknown amount, counted from 0.
    private(set) var block = 0
    private var room = 0.0
    private var line = 0.0
    private var fitted = FittedText()
    private var lines = ProblemLines(kind: Words.problem)
    /// The message of a failure, as it is broken into lines, and the word for its kind before them.
    var message: [String] { lines.rows }
    var kindShown: String { lines.word.shown }
    /// What a screen reader heard last: the state, and the step of the way. Nil until the bar first shows.
    private var told: String?

    init(_ progress: Progress) {
        self.progress = progress
        super.init()
        let tell: @MainActor () -> Void = { [weak self] in self?.moved() }
        watching.append(progress.done.watch(tell))
        if let note = progress.note { watching.append(note.watch(tell)) }
        if let paused = progress.paused { watching.append(paused.watch(tell)) }
        if let failed = progress.failed { watching.append(failed.watch { [weak self] in self?.failedChanged() }) }
    }

    private var failure: String? { progress.failed?.value }

    /// A failure is shown and said at once, and the part is as tall as its message.
    private func failedChanged() {
        if let failure, let surface { surface.say(Words.problem(surface.look.written(failure))) }
        told = step
        resized()
        changed()
    }

    private var isPaused: Bool { progress.paused?.value == true }

    /// The word beside the bar, as written.
    var word: String {
        if isPaused { return Words.paused }
        guard let done = progress.done.value else { return Words.working }
        return done >= 1 ? Words.finished : Words.percent(done)
    }

    /// True while the block has to move: the amount is unknown, the work runs, and motion is not reduced.
    private var moves: Bool {
        progress.done.value == nil && !isPaused && surface?.look.reducesMotion == false
    }

    private func moved() {
        guard beat == nil else {
            isBehind = true
            return
        }
        show()
    }

    /// Draws it, and lets nothing draw it again for a while.
    private func show() {
        isBehind = false
        tell()
        changed()
        guard let surface else { return }
        beat = surface.beats.after(surface.look.theme[.motionSlow]) { [weak self] in self?.beaten() }
    }

    private func beaten() {
        beat = nil
        if moves { block = (block + 1) % Self.places } else if !isBehind { return }
        show()
    }

    override var paints: Bool { true }
    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    // A message in the bar's place is as tall as the bar's width makes it.
    override var wrapsItself: Bool { progress.failed != nil }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        func wide(_ text: String, _ size: Token<Double>) -> Double {
            look.fonts.width(of: text, family: theme[.fontMono], size: theme[size], bold: false)
        }
        // The room of the longest word is kept, so the bar is as long in every state.
        let words = [Words.percent(1), Words.working, Words.paused, Words.finished]
        room = theme[.space4] + (words.map { wide(look.shown($0), .textBody) }.max() ?? 0)
        line = theme.lineHeight()
        var tall = line
        if let failure {
            pass.turnsOnRoom = true
            // Measured on a copy: the lines that are drawn are those of the width the part was given, and a
            // window that asks again for its smallest size does not break them anew.
            var measured = lines
            measured.lay(failure, width: pass.placed(pass.room.isFinite ? pass.room : wanted(theme)), theme, look)
            let size = CGSize(width: least(theme), height: max(measured.height(theme), line))
            return Request(least: size, wanted: CGSize(width: wanted(theme), height: size.height))
        }
        if progress.note != nil {
            tall += theme.lineHeight(.textSmall)
        }
        // A bar that entered a window, or was told that motion is allowed again, starts to move here.
        if moves, beat == nil { show() }
        return Request(
            least: CGSize(width: least(theme), height: tall), wanted: CGSize(width: wanted(theme), height: tall))
    }

    private func least(_ theme: Theme) -> Double { theme[.sizeTarget] + room }
    private func wanted(_ theme: Theme) -> Double { ControlNode.targetsWide * theme[.sizeTarget] + room }

    override func arrange(_ pass: LayoutPass) {
        lines.lay(failure, width: frame.width, pass.theme, surface?.look)
        let thick = pass.theme[.space2]
        bar = CGRect(
            x: 0, y: pass.onPixels((line - thick) / 2), width: max(frame.width - room, 0), height: thick)
    }

    override func draw(_ painter: Painter) {
        guard failure == nil else { return lines.draw(painter, bottom: frame.height) }
        let theme = painter.theme
        let fill: Token<Color> = isPaused ? .muted : .accent
        painter.fill(bar, .track)
        if let done = progress.done.value {
            painter.fill(
                CGRect(x: bar.minX, y: bar.minY, width: bar.width * min(max(done, 0), 1), height: bar.height), fill)
        } else {
            let wide = bar.width / Double(Self.places)
            painter.fill(
                CGRect(x: bar.minX + Double(block) * wide, y: bar.minY, width: wide, height: bar.height), fill)
        }
        let look = surface?.look
        painter.text(
            look?.shown(word) ?? word,
            at: CGPoint(x: bar.maxX + theme[.space4], y: (line - painter.lineHeight()) / 2), .muted)
        guard let given = progress.note?.value, let look else { return }
        let shown = fitted(look.shown(look.written(given)), to: frame.width, size: .textSmall, painter)
        painter.text(shown, at: CGPoint(x: 0, y: line), size: .textSmall, .muted)
    }

    /// The step a screen reader hears of: the state, or how many quarters of the way are done.
    private var step: String {
        guard !isPaused, let done = progress.done.value, done < 1 else { return word }
        return "\(Int(min(max(done, 0), 1) * Self.steps))"
    }

    private var name: String {
        progress.note.map { surface?.look.written($0.value) ?? $0.value } ?? Words.progress
    }

    /// Says the note and the word when a step was passed since they were last said. Never for every change.
    private func tell() {
        guard failure == nil, step != told else { return }
        if told != nil { surface?.say(Words.listed(name, word), now: false) }
        told = step
    }

    override var items: [Item] {
        if let failure, let look = surface?.look {
            return [
                Item(.text, name: Words.problem(look.written(failure)), box: CGRect(origin: .zero, size: frame.size))
            ]
        }
        return [
            Item(
                .progress(done: progress.done.value), name: name, value: word,
                box: CGRect(origin: .zero, size: frame.size))
        ]
    }
}

/// A level that changes all the time: sound, memory in use, disk space (CONTROLS, "Meter").
///
/// ```swift
/// Meter("Level", level: loudness, range: -60...0, warnFrom: -12, badFrom: -3) { "\(Int($0)) dB" }
/// ```
///
/// Twelve segments, lit up to the level, with the number beside them when `shows` says how to write it. The
/// segments from `warnFrom` on are lit in the warning colour and those from `badFrom` on in the colour for
/// what is wrong; they are also the last ones, so the level reads without colour. A screen reader says its
/// name and its number when asked.
///
/// Cost: one node. An update marks its own small area, and the area is drawn once a frame at most.
public struct Meter: BuiltIn {
    let name: String
    let level: Reading<Double>
    let range: ClosedRange<Double>
    let warnFrom: Double?
    let badFrom: Double?
    let shows: (@MainActor (Double) -> String)?
    let speaks: (@MainActor (Double) -> String)?

    /// A meter that follows `level`.
    /// - Parameters:
    ///   - name: what a screen reader calls it. `labelled()` draws it before the meter.
    ///   - warnFrom: the level from which it warns. Nil for a level that never warns.
    ///   - badFrom: the level from which something is wrong.
    ///   - shows: the level as it is written beside the segments and spoken. A percentage of the range when
    ///     nil, spoken only.
    ///   - speaks: the level as a screen reader says it, where that is not what is written: "minus 6
    ///     decibels" for "-6 dB".
    public init(
        _ name: String, level: Reading<Double>, range: ClosedRange<Double> = 0...1, warnFrom: Double? = nil,
        badFrom: Double? = nil, shows: (@MainActor (Double) -> String)? = nil,
        speaks: (@MainActor (Double) -> String)? = nil
    ) {
        self.name = name
        self.level = level
        self.range = range
        self.warnFrom = warnFrom
        self.badFrom = badFrom
        self.shows = shows
        self.speaks = speaks
    }

    func node() -> Node { MeterNode(self) }
}

@MainActor final class MeterNode: Node {
    /// The meter fills from the leading edge.
    override var mirrorsInside: Bool { true }

    /// Data, not look: how many segments a meter has.
    private static let count = 12

    private let meter: Meter
    private var watching: [Watch] = []
    private var written = ""
    /// The segments from the low end to the high end, counted from the node's corner.
    private(set) var segments: [CGRect] = []
    private var numberAt = 0.0

    init(_ meter: Meter) {
        self.meter = meter
        super.init()
        watching.append(meter.level.watch { [weak self] in self?.follow() })
    }

    /// The level changed. Only a number wider than the room that is kept has the window laid out again.
    private func follow() {
        changed()
        guard meter.shows != nil, let look = surface?.look, numberAt + room(for: word, look) > frame.width else {
            return
        }
        resized()
    }

    private func room(for text: String, _ look: Look) -> Double {
        look.fonts.width(of: text, family: look.theme[.fontMono], size: look.theme[.textBody], bold: false)
    }

    private var low: Double { meter.range.lowerBound }
    private var span: Double { meter.range.upperBound - meter.range.lowerBound }

    private var word: String {
        let level = meter.level.value
        if let shows = meter.shows { return shows(level) }
        return Words.percent(span > 0 ? (min(max(level, low), meter.range.upperBound) - low) / span : 0)
    }

    override var paints: Bool { true }

    override func ask(_ pass: LayoutPass) -> Request {
        guard let look = surface?.look else { return Request() }
        let theme = pass.theme
        written = look.written(meter.name)
        let (wide, gap, tall) = (theme[.space3], theme[.space1], theme[.sizeTick])
        let line = theme.lineHeight()
        let height = max(tall, line)
        segments = (0..<Self.count).map {
            CGRect(x: Double($0) * (wide + gap), y: (height - tall) / 2, width: wide, height: tall)
        }
        numberAt = (segments.last?.maxX ?? 0) + theme[.space4]
        // The room of the longest number is kept, so nothing beside the meter moves when the level does.
        // A level past the range may be longer still.
        let widest = meter.shows.flatMap {
            [$0(low), $0(meter.range.upperBound), word].map { room(for: $0, look) }.max()
        }
        let size = CGSize(width: widest.map { numberAt + $0 } ?? (segments.last?.maxX ?? 0), height: height)
        return Request(least: size, wanted: size)
    }

    /// The colour of a segment that is lit: by the zone its far end lies in.
    private func zone(upTo end: Double) -> Token<Color> {
        if let bad = meter.badFrom, end > bad { return .bad }
        if let warn = meter.warnFrom, end > warn { return .warn }
        return .accent
    }

    override func draw(_ painter: Painter) {
        let level = meter.level.value
        let each = span / Double(Self.count)
        for (index, box) in segments.enumerated() {
            // A segment is lit as soon as the level is inside it.
            let start = low + Double(index) * each
            painter.fill(box, level > start ? zone(upTo: start + each) : .track)
        }
        guard meter.shows != nil else { return }
        painter.text(word, at: CGPoint(x: numberAt, y: (frame.height - painter.lineHeight()) / 2), .muted)
    }

    override var items: [Item] {
        [
            Item(
                .level(now: meter.level.value, in: meter.range), name: written,
                value: meter.speaks?(meter.level.value) ?? word,
                box: CGRect(origin: .zero, size: frame.size))
        ]
    }
}
