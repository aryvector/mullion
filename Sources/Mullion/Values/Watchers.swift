/// Those who asked to hear of a change, and the way each one stops hearing.
@MainActor struct Watchers<Event> {
    /// In the order they began to watch, so that the same change always redraws in the same order.
    private var told: [(key: UInt, tell: @MainActor (Event) -> Void)] = []
    private var next: UInt = 0

    var count: Int { told.count }

    mutating func add(_ tell: @escaping @MainActor (Event) -> Void) -> UInt {
        next += 1
        told.append((next, tell))
        return next
    }

    mutating func remove(_ key: UInt) { told.removeAll { $0.key == key } }

    func tell(_ event: Event) {
        // The list as it is now: one who stops watching while it is told is still told this once.
        for watcher in told { watcher.tell(event) }
    }
}

/// One watching. It ends when this is let go of, so a part that leaves the tree stops watching by being freed
/// (spec section 15, "No leaks").
@MainActor package final class Watch {
    private var end: (@MainActor () -> Void)?

    init(end: @escaping @MainActor () -> Void) { self.end = end }

    isolated deinit { end?() }
}
