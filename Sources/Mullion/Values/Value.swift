/// A box with one piece of state in it: the only way state reaches the screen (spec section 6).
///
/// ```swift
/// let name = Value("")
/// name.value = "world"      // whatever shows `name` is drawn again on the next frame, and nothing else
/// let search = Value("", undo: false)    // kept out of the undo history
/// ```
///
/// Read and set on the main thread only; the compiler refuses any other. Setting the value it holds already
/// does nothing: no redraw, no event.
///
/// Cost: one small object and one entry for each part that shows it. A set compares the two values once and
/// tells each watcher once.
@MainActor public final class Value<T: Equatable>: Reading<T> {
    private let isUndone: Bool

    /// A value that starts as `value`. With `undo: false` a command's change of it is no part of an undo step.
    public init(_ value: T, undo: Bool = true) {
        isUndone = undo
        super.init(value)
    }

    /// What it holds now. Setting it tells whatever shows it.
    public override var value: T {
        get { held }
        set {
            guard newValue != held else { return }
            if let recording = History.recording, isUndone || recording.ofField {
                recording.note(self, was: held) { [weak self, held] in self.flatMap { $0.held == held ? nil : $0.held }
                }
            }
            // Compared once, above: a long text is not walked twice for every key.
            held = newValue
            tellWatchers()
        }
    }
}

extension Value {
    /// A control's change of the value. With `forAll`, from "mixed", the watchers are told also when the value
    /// holds the new one already: the things it stands for did not all have it, and "the first change sets
    /// the value for all of them" (CONTROLS, "Mixed").
    func set(_ new: T, forAll: Bool) {
        if forAll, new == held { tellWatchers() } else { value = new }
    }
}

extension Value: Restored {
    var standing: Any { held }

    func hold(_ old: Any) -> Bool {
        guard let old = old as? T else {
            Mistake.found(Words.undoOfAnotherKind)
            return false
        }
        guard old != held else { return false }
        held = old
        return true
    }

    func tellHeld() { tellWatchers() }
}
