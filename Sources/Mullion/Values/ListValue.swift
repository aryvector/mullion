import Foundation

/// An ordered list that reports what changed, by row (spec section 6).
///
/// ```swift
/// let tasks = ListValue(["write the spec", "measure on the mac"])
/// tasks.append("build the small window")      // a list that shows it draws one new row
/// tasks.remove(at: 0)
/// ```
///
/// Read and changed on the main thread only. A row that does not exist is not removed or replaced: the call
/// does nothing.
///
/// Cost: the rows, and one entry for each part that shows the list. A change tells each watcher once, with the
/// rows it touched and nothing about the others.
@MainActor public final class ListValue<T: Equatable> {
    typealias Change = ListChange

    /// The rows now, in order.
    public private(set) var rows: [T]
    /// How many rows there are, as a reading that follows the list.
    public let count: Reading<Int>

    private let isUndone: Bool
    private var watchers = Watchers<Change>()
    /// False between `hold(_:)` and `tellHeld()` where the count is another one now.
    private var countIsTold = true

    /// A list that starts with `rows`. With `undo: false` a command's change of it is no part of an undo step.
    public init(_ rows: [T] = [], undo: Bool = true) {
        self.rows = rows
        isUndone = undo
        count = Reading(rows.count)
    }

    /// Puts one row at the end.
    public func append(_ row: T) { insert(row, at: rows.count) }

    /// Puts one row in at `place`, from 0 to the count. Any other place does nothing.
    public func insert(_ row: T, at place: Int) {
        guard (0...rows.count).contains(place) else { return }
        change(.added(place..<place + 1)) { $0.insert(row, at: place) }
    }

    /// Takes the row at `place` out. A place that holds no row does nothing.
    public func remove(at place: Int) {
        guard rows.indices.contains(place) else { return }
        change(.removed(place..<place + 1)) { $0.remove(at: place) }
    }

    /// Puts `row` in the place of the row at `place`. The same row again, or a place that holds none, does nothing.
    public func replace(at place: Int, with row: T) {
        guard rows.indices.contains(place), rows[place] != row else { return }
        change(.replaced(place)) { $0[place] = row }
    }

    /// Sets the whole list. The same rows again do nothing.
    public func set(_ new: [T]) {
        guard new != rows else { return }
        change(.all) { $0 = new }
    }

    private func change(_ what: Change, _ work: (inout [T]) -> Void) {
        if let recording = History.recording, isUndone || recording.ofField {
            recording.note(self, was: rows) { [weak self, rows] in self.flatMap { $0.rows == rows ? nil : $0.rows } }
        }
        work(&rows)
        count.take(rows.count)
        watchers.tell(what)
    }

    /// The row at a place that is a value of its own, as the chosen one of a list: a reading that follows both. Nil where no row
    /// is there.
    ///
    /// ```swift
    /// List(tasks, selected: picked, named: "Tasks") { Text($0, verbatim: true) }
    /// Text(tasks.row(at: picked).map { $0 ?? "nothing chosen" }, verbatim: true)
    /// ```
    ///
    /// Cost: one small object. A change of the place or of the list compares one row.
    public func row(at place: Reading<Int?>) -> Reading<T?> {
        func now() -> T? { place.value.flatMap { rows.indices.contains($0) ? rows[$0] : nil } }
        let row = Reading<T?>(now())
        let tell: @MainActor () -> Void = { [weak row] in row?.take(now()) }
        row.follows(self, watch { _ in tell() })
        row.follows(place, place.watch(tell))
        return row
    }

    /// `tell` runs after each change with the rows it touched, until the watch that is handed back is let go of.
    func watch(_ tell: @escaping @MainActor (Change) -> Void) -> Watch {
        let key = watchers.add(tell)
        return Watch { [weak self] in self?.watchers.remove(key) }
    }
}

extension ListValue {
    /// Puts the rows at `places` side by side before the row that is at `gap` now, from 0 to the count, in
    /// the order they have, and answers where they are then. It is one change of the list. Nil, and no
    /// change, where they stand there already or a place holds no row.
    func move(_ places: IndexSet, toGap gap: Int) -> IndexSet? {
        guard let now = went(places, toGap: gap), let first = places.first, let last = places.last,
            let at = now.first
        else { return nil }
        // Only the rows from the first that goes or comes to the last stand elsewhere, and the watchers are
        // told only that span. Inside an undo step the list as it was is kept whole, as for any change of it.
        let span = min(first, at)..<max(last + 1, at + places.count)
        var part = span.filter { !places.contains($0) }.map { rows[$0] }
        part.insert(contentsOf: places.map { rows[$0] }, at: at - span.lowerBound)
        change(.moved(places, to: at)) { $0.replaceSubrange(span, with: part) }
        return now
    }

    /// Where the rows at `places` stand once `move` put them at that gap. Nil where it would change nothing.
    func went(_ places: IndexSet, toGap gap: Int) -> IndexSet? {
        guard let first = places.first, let last = places.last, first >= 0, last < rows.count,
            (0...rows.count).contains(gap)
        else { return nil }
        let at = gap - places.count(in: 0..<gap)
        let now = IndexSet(integersIn: at..<at + places.count)
        return now == places ? nil : now
    }
}

extension ListValue: Restored {
    var standing: Any { rows }

    func hold(_ old: Any) -> Bool {
        guard let old = old as? [T] else {
            Mistake.found(Words.undoOfAnotherKind)
            return false
        }
        guard old != rows else { return false }
        rows = old
        countIsTold = count.held == old.count
        count.held = old.count
        return true
    }

    func tellHeld() {
        if !countIsTold { count.tellWatchers() }
        countIsTold = true
        watchers.tell(.all)
    }
}

/// What happened to a list.
enum ListChange: Equatable {
    /// Rows were put in; these are their places now.
    case added(Range<Int>)
    /// The rows that were at these places are gone.
    case removed(Range<Int>)
    /// The row at this place holds something else.
    case replaced(Int)
    /// The rows that were at these places stand side by side from `to` on, in the order they had. The other
    /// rows keep their order.
    case moved(IndexSet, to: Int)
    /// The whole list was set anew.
    case all

    /// Where the row that stood at `place` stands after the rows at `moved` went to `at`.
    static func place(_ place: Int, after moved: IndexSet, to at: Int) -> Int {
        let before = moved.count(in: 0..<place)
        if moved.contains(place) { return at + before }
        return place - before < at ? place - before : place - before + moved.count
    }
}
