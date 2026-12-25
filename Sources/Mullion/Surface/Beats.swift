import Foundation

/// One thing that will happen once, a while from now, unless whoever asked lets go of it first.
@MainActor final class Beat {
    let seconds: Double
    fileprivate let action: () -> Void
    fileprivate var timer: Timer?

    fileprivate init(seconds: Double, action: @escaping () -> Void) {
        self.seconds = seconds
        self.action = action
    }

    isolated deinit { timer?.invalidate() }
}

/// The only clock of a surface: what moves by itself (the block of a progress bar, the text cursor) asks here
/// for its next step (spec section 15, "Idle costs nothing" and "Motion stops when hidden").
///
/// No timer runs while nothing waits, and none while the window does not show: what waits then, waits until
/// the window shows again.
@MainActor final class Beats {
    private struct Waiting {
        weak var beat: Beat?
    }

    private var waiting: [Waiting] = []

    /// True while at least a part of the window is on screen.
    var isShowing = false {
        didSet {
            guard isShowing != oldValue else { return }
            for beat in alive() { isShowing ? start(beat) : stop(beat) }
        }
    }

    private func alive() -> [Beat] {
        waiting.removeAll { $0.beat == nil }
        return waiting.compactMap(\.beat)
    }

    /// Runs `action` once, this many milliseconds from now, counted only while the window shows. Letting go
    /// of the beat that is handed back calls it off.
    func after(_ milliseconds: Double, _ action: @escaping () -> Void) -> Beat {
        // `max` with the floor first also turns what is no number into the floor.
        wait(max(Self.shortest, milliseconds), action)
    }

    /// Runs `action` once after a rest shorter than a frame, for work that is done piece by piece: the
    /// events that came meanwhile are handled between two pieces. The rest is the caller's own number, never
    /// a theme's, and it is never under `least`.
    func soon(_ milliseconds: Double, _ action: @escaping () -> Void) -> Beat {
        wait(max(Self.least, milliseconds), action)
    }

    private func wait(_ milliseconds: Double, _ action: @escaping () -> Void) -> Beat {
        let beat = Beat(seconds: milliseconds / Self.millisecondsInASecond, action: action)
        // Beats that were called off are forgotten here, so a pause that starts again at every key leaves none.
        waiting.removeAll { $0.beat == nil }
        waiting.append(Waiting(beat: beat))
        if isShowing { start(beat) }
        return beat
    }

    private static let millisecondsInASecond = 1000.0
    /// No beat is shorter, in milliseconds: a frame of the fastest screen. A theme file may give a time of
    /// nought, and a beat that asks for the next one would then come round without an end.
    static let shortest = 1000.0 / 120
    /// No rest between two pieces of work is shorter, in milliseconds.
    static let least = 1.0
    /// How late a beat may be, as a part of its wait, so that the system can wake the processor less often.
    private static let slack = 0.1

    private func start(_ beat: Beat) {
        guard beat.timer == nil else { return }
        let timer = Timer(timeInterval: beat.seconds, repeats: false) { [weak self, weak beat] _ in
            // A timer of the main run loop fires on the main thread.
            MainActor.assumeIsolated {
                if let self, let beat { self.fire(beat) }
            }
        }
        timer.tolerance = beat.seconds * Self.slack
        RunLoop.main.add(timer, forMode: .common)
        beat.timer = timer
    }

    private func stop(_ beat: Beat) {
        beat.timer?.invalidate()
        beat.timer = nil
    }

    private func fire(_ beat: Beat) {
        stop(beat)
        waiting.removeAll { $0.beat === beat || $0.beat == nil }
        beat.action()
    }

    #if DEBUG
        /// How many beats wait, and how many of them have a timer running.
        var count: Int { alive().count }
        var running: Int { alive().count { $0.timer != nil } }

        /// Lets every beat that waits happen now, for a test that cannot wait.
        func fireAll() { alive().forEach(fire) }

        /// Lets one beat that waits happen now, where the others are to go on waiting.
        func fireNow(_ beat: Beat) { fire(beat) }
    #endif
}
