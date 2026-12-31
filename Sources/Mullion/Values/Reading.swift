/// A piece of state that can be read and is watched by what shows it, and that cannot be set from outside:
/// a value worked out from others (spec section 6, "derived"). A `Value` is a reading that can be set as well.
///
/// ```swift
/// let selected = Value<Int?>(nil)
/// let canRemove = selected.map { $0 != nil }    // a Reading<Bool>, true while a row is selected
/// ```
///
/// A reading is made from readings that exist already, so none can depend on itself.
/// It is read on the main thread only; the compiler refuses any other.
///
/// Cost: one small object. A change of its source runs its block once, and tells its watchers only when the
/// result differs from the one before.
@MainActor public class Reading<T> {
    var held: T
    private var watchers = Watchers<Void>()
    /// What a derived reading is worked out from, kept alive as long as the reading is.
    private var sources: [(from: AnyObject, watch: Watch)] = []

    init(_ value: T) { held = value }

    /// What it holds now.
    public var value: T { held }

    /// A reading worked out from this one. Its block runs once now and once after each change of this one.
    public func map<U: Equatable>(_ work: @escaping @MainActor (T) -> U) -> Reading<U> {
        let derived = Reading<U>(work(held))
        let watch = watch { [weak self, weak derived] in
            guard let self, let derived else { return }
            derived.take(work(self.held))
        }
        derived.follows(self, watch)
        return derived
    }

    /// Keeps what it is worked out from, and the watch on it, for as long as it lives.
    func follows(_ source: AnyObject, _ watch: Watch) { sources.append((source, watch)) }

    /// `tell` runs after each change, until the watch that is handed back is let go of.
    // Of `package` access, for the demo: an app acts on a change with `Part.onChange`.
    package func watch(_ tell: @escaping @MainActor () -> Void) -> Watch {
        let key = watchers.add { tell() }
        return Watch { [weak self] in self?.watchers.remove(key) }
    }

    #if DEBUG
        /// How many watch it now, for the tests that a part that is gone watches no more.
        var watcherCount: Int { watchers.count }
    #endif

    func tellWatchers() { watchers.tell(()) }
}

extension Reading where T: Equatable {
    /// Holds the new value and tells the watchers. The same value again does nothing (spec section 6).
    func take(_ new: T) {
        guard new != held else { return }
        held = new
        tellWatchers()
    }
}
