/// How an app's changes are undone (spec section 6, "Undo").
///
/// ```swift
/// struct Tasks: App {
///     // … its window and the rest of the app
///     var undo: Undo { .builtIn(steps: 50) }    // or .own, for an app that keeps its own history
/// }
/// ```
///
/// Cost: for each step, the values a command changed and what each held before and after. The oldest step goes
/// when the history is full.
public struct Undo: Sendable, Equatable {
    static let usualSteps = 200

    /// How many steps a window keeps. Nought when the app keeps its own history.
    let steps: Int

    /// Mullion notes the values each command changes and puts them back: 200 steps for each window.
    public static let builtIn = Undo(steps: usualSteps)

    /// The same, with another number of steps for each window: 1 or more.
    public static func builtIn(steps: Int) -> Undo { Undo(steps: max(steps, 1)) }

    /// The app keeps its own history and gives its own undo and redo commands. Mullion records nothing.
    public static let own = Undo(steps: 0)
}

/// Something a history can set back to what it held.
@MainActor protocol Restored: AnyObject {
    /// What it holds now, for `hold(_:)` later.
    var standing: Any { get }
    /// Holds this again and tells nobody yet. False where it holds it already.
    func hold(_ old: Any) -> Bool
    /// Tells its watchers, after `hold(_:)`.
    func tellHeld()
}

/// The undo history of one window: what each command changed, newest last.
@MainActor final class History {
    /// What a command now running has changed so far. Set for the time a command runs, and for that task only.
    @TaskLocal static var recording: Recording?

    /// One step that is being noted.
    @MainActor final class Recording {
        fileprivate var notes: [(value: any Restored, was: Any, now: @MainActor () -> Any?)] = []
        private var noted: Set<ObjectIdentifier> = []
        /// True for a field's own change, which escape takes back whole: it notes also the values that the app
        /// keeps out of the undo history.
        let ofField: Bool

        init(ofField: Bool = false) { self.ofField = ofField }

        /// Called before a value changes. Only what it held when the command began is kept. `now` gives what
        /// it holds when the command has ended, or nothing when that is what it held before.
        func note(_ value: any Restored, was: Any, now: @escaping @MainActor () -> Any?) {
            guard noted.insert(ObjectIdentifier(value)).inserted else { return }
            notes.append((value, was, now))
        }

        /// Puts back what each noted value held before, as no step: for a field that takes back its own change.
        /// In the order they changed: a value the app set from another, as it was told of it, is put back after
        /// that one has told it again.
        func putBack() {
            History.put(notes.map { ($0.value, $0.was) })
        }
    }

    private struct Step {
        var name: String
        var changes: [(value: any Restored, before: Any, after: Any)]
    }

    private let limit: Int
    private var done: [Step] = []
    private var undone: [Step] = []

    init(_ undo: Undo) { limit = undo.steps }

    /// The name of the step that undo would put back, and of the one redo would apply again.
    var undoName: String? { done.last?.name }
    var redoName: String? { undone.last?.name }
    var count: Int { done.count }

    /// Runs a command's block and keeps what it changed as one step named after the command. A block that
    /// changes no value leaves no step. With `Undo.own` nothing is noted.
    func run(_ name: String, _ work: @MainActor () -> Void) {
        guard limit > 0 else { return work() }
        let recording = Recording()
        Self.$recording.withValue(recording, operation: work)
        let changes = recording.notes.compactMap { note in
            note.now().map { (value: note.value, before: note.was, after: $0) }
        }
        guard !changes.isEmpty else { return }
        done.append(Step(name: name, changes: changes))
        if done.count > limit { done.removeFirst(done.count - limit) }
        undone = []
    }

    /// Puts back what the newest step changed. False when there is none.
    @discardableResult func undo() -> Bool {
        guard var step = done.popLast() else { return false }
        // A value may have changed since outside a command, which no step holds: redo then brings back what stood here, and
        // that change is not lost. The same the other way round.
        for place in step.changes.indices { step.changes[place].after = step.changes[place].value.standing }
        Self.put(step.changes.reversed().map { ($0.value, $0.before) })
        undone.append(step)
        return true
    }

    /// Applies the step that was undone last once more. False when there is none.
    @discardableResult func redo() -> Bool {
        guard var step = undone.popLast() else { return false }
        for place in step.changes.indices { step.changes[place].before = step.changes[place].value.standing }
        Self.put(step.changes.map { ($0.value, $0.after) })
        done.append(step)
        return true
    }

    /// Puts several values back as one: all of them hold what they held before the first watcher hears of it, so that none reads
    /// a chosen place of one time in the rows of another. It is no new step, also when undo itself runs as a command.
    private static func put(_ old: [(value: any Restored, held: Any)]) {
        $recording.withValue(nil) {
            for one in old.filter({ $0.value.hold($0.held) }) { one.value.tellHeld() }
            // A watcher may have set one of them from another, as the app does while a user works. What was held counts.
            for one in old where one.value.hold(one.held) { one.value.tellHeld() }
        }
    }
}
