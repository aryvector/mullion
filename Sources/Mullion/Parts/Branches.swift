import Foundation

/// The rows of a tree that show: every row of the first level, and under each row that is unfolded its
/// children, in order. "Children are asked for when a row is unfolded, not before."
@MainActor final class Branches<T: Hashable> {
    /// One row that could be scrolled to.
    struct Entry {
        let thing: T
        /// Counted from 1.
        let level: Int
        /// True for a row that holds others.
        let folds: Bool
    }

    /// Rows that show, one after the other. A tree keeps the thing and a mark for each such row, and nothing
    /// else. The marks stand apart from the things: a walk through the levels, to the row a row is in or to
    /// the end of the rows inside it, reads plain numbers and asks no thing.
    struct Shown {
        var things: [T] = []
        /// The level of each row, counted from 1, and in the lowest bit whether it holds others.
        var marks: [UInt16] = []

        mutating func append(_ thing: T, level: Int, folds: Bool) {
            things.append(thing)
            marks.append(UInt16(min(level, Self.deepest)) << 1 | (folds ? 1 : 0))
        }

        /// A tree is no deeper than a mark can say: rows further in stand at this level.
        private static var deepest: Int { Int(UInt16.max >> 1) }

        // The walks through the levels. A tree has as many rows as the app gives it, and a walk may pass all
        // of them at a key: each is a plain loop over the marks, with no call for a row.

        /// The first of these places whose row is of `level` or of one further out.
        func first(in places: Range<Int>, atMost level: Int) -> Int? {
            for place in places where Int(marks[place] >> 1) <= level { return place }
            return nil
        }

        /// The last of these places whose row is of `level` or of one further out.
        func last(in places: Range<Int>, atMost level: Int) -> Int? {
            for place in places.reversed() where Int(marks[place] >> 1) <= level { return place }
            return nil
        }

        /// How many rows at these places are of `level`.
        func count(in places: Range<Int>, at level: Int) -> Int {
            var count = 0
            for place in places where Int(marks[place] >> 1) == level { count += 1 }
            return count
        }
    }

    /// What the app holds as selected: things, not places.
    struct Chosen {
        let isMany: Bool
        let get: @MainActor () -> Set<T>
        /// Takes the things in the order of their rows.
        let put: @MainActor ([T]) -> Void
        let watch: @MainActor (@escaping @MainActor () -> Void) -> Watch
    }

    let roots: ListValue<T>
    private let holds: @MainActor (T) -> Bool
    let children: @MainActor (T) -> ListValue<T>
    private let open: Value<Set<T>>
    private let chosen: Chosen
    private(set) var flat = Shown()
    /// The last row that was counted among the rows beside it, kept until the rows change: a screen reader
    /// asks for the rows in view one after the other, and each is counted on from the one before.
    private var counted: (place: Int, nth: Int, of: Int)?
    /// The places of the things that are selected and show. The rows read and set these.
    let places = Value(IndexSet(), undo: false)
    /// The unfolded rows the rows that show were made for.
    private var shown: Set<T> = []
    /// True while the places are set from the things or the things from the places: then neither is set from
    /// the other once more.
    private var follows = false
    private var watching: [Watch] = []
    /// The watch of the children of each row that is unfolded.
    private var lists: [T: Watch] = [:]
    var changed: (@MainActor (RowsNode.Change) -> Void)?
    /// Where the row stands whose rows are about to change, said by the one who changes them: a tree has
    /// as many rows as the app gives it, and the row is then not looked for among them.
    var near: Int?

    init(
        _ roots: ListValue<T>, _ holds: @escaping @MainActor (T) -> Bool,
        _ children: @escaping @MainActor (T) -> ListValue<T>, _ open: Value<Set<T>>, _ chosen: Chosen
    ) {
        (self.roots, self.holds, self.children, self.open, self.chosen) = (roots, holds, children, open, chosen)
        build()
        watching = [
            roots.watch { [weak self] in self?.listChanged(roots, inside: nil, $0) },
            open.watch { [weak self] in self?.openChanged() },
            chosen.watch { [weak self] in self?.follow() },
            places.watch { [weak self] in self?.placesChanged() },
        ]
    }

    var isMany: Bool { chosen.isMany }

    var count: Int { flat.things.count }

    func entry(_ place: Int) -> Entry? {
        guard flat.things.indices.contains(place) else { return nil }
        return Entry(thing: flat.things[place], level: level(place), folds: folds(place))
    }

    func level(_ place: Int) -> Int { Int(flat.marks[place] >> 1) }
    private func folds(_ place: Int) -> Bool { flat.marks[place] & 1 == 1 }

    /// Puts `made` in the place of the rows at `range`. Every change of the rows that show is made here.
    private func put(_ made: Shown, in range: Range<Int>) {
        flat.things.replaceSubrange(range, with: made.things)
        flat.marks.replaceSubrange(range, with: made.marks)
        counted = nil
    }

    // MARK: The rows

    private func build() {
        lists = [:]
        var (path, made): (Set<T>, Shown) = ([], Shown())
        // Room for the first level at once, and the rows made are the rows kept: a tree of 100,000 rows is
        // held once, with nothing left over from growing or from a copy.
        made.things.reserveCapacity(roots.rows.count)
        made.marks.reserveCapacity(roots.rows.count)
        add(roots.rows, level: 1, to: &made, &path)
        (flat, counted) = (made, nil)
        shown = open.value
        follow()
    }

    /// Adds these things to `made` as rows of a level, each with the rows inside it where it is unfolded.
    private func add(_ things: some Sequence<T>, level: Int, to made: inout Shown, _ path: inout Set<T>) {
        for thing in things {
            let folds = holds(thing)
            made.append(thing, level: level, folds: folds)
            // A thing that an app put inside itself is unfolded once, not without end.
            guard folds, open.value.contains(thing), path.insert(thing).inserted else { continue }
            let inside = children(thing)
            lists[thing] = inside.watch { [weak self] in self?.listChanged(inside, inside: thing, $0) }
            add(inside.rows, level: level + 1, to: &made, &path)
            path.remove(thing)
        }
    }

    private func rebuild() {
        build()
        changed?(.all)
    }

    /// The first level changed (`owner` nil), or the rows inside an unfolded row. Rows that were put in or
    /// taken out are put into the rows that show or taken out of them, as a fold does; a row that was
    /// replaced, and a list set anew, make the rows anew.
    private func listChanged(_ list: ListValue<T>, inside owner: T?, _ change: ListValue<T>.Change) {
        // The row is looked for among all that show, but where a move said where it stands.
        let above = owner.flatMap { owner in
            near.flatMap { flat.things.indices.contains($0) && flat.things[$0] == owner ? $0 : nil }
                ?? flat.things.firstIndex(of: owner)
        }
        near = nil
        guard owner == nil || above != nil else { return }
        let first = (above ?? -1) + 1
        let last = above.map { end(of: $0) } ?? count
        let level = (above.map(level) ?? 0) + 1
        /// The place of the row that was the `nth` of this level before the change, or the place after the last.
        func place(_ nth: Int, of count: Int) -> Int {
            // With no row of the level unfolded, the rows of the level stand one after the other.
            if last - first == count || nth == 0 { return first + min(nth, count) }
            var place = first
            for _ in 0..<min(nth, count) { place = end(of: place) }
            return place
        }
        switch change {
        case .added(let range):
            var path = path(to: above)
            let at = place(range.lowerBound, of: list.rows.count - range.count)
            var made = Shown()
            add(list.rows[range], level: level, to: &made, &path)
            put(made, in: at..<at)
            follow()
            changed?(.added(at..<at + made.things.count))
        case .removed(let range):
            let before = list.rows.count + range.count
            let gone = place(range.lowerBound, of: before)..<place(range.upperBound, of: before)
            for place in gone where folds(place) { lists[flat.things[place]] = nil }
            put(Shown(), in: gone)
            follow()
            changed?(.removed(gone))
        case .moved(let nth, let to):
            guard let one = nth.first, let end = nth.last else { return }
            let span = min(one, to)..<max(end + 1, to + nth.count)
            let starts = starts(span, level: level, in: first..<last, of: list.rows.count)
            guard starts.count == span.count + 1 else { return rebuild() }
            /// The row that was the `nth` of the level, with the rows inside it.
            func rows(_ nth: Int) -> Range<Int> { starts[nth - span.lowerBound]..<starts[nth - span.lowerBound + 1] }
            // The rows between the first that goes or comes and the last, in their new order: the others stay.
            let stays = span.filter { !nth.contains($0) }
            var (made, gone) = (Shown(), IndexSet())
            func take(_ range: Range<Int>) {
                made.things += flat.things[range]
                made.marks += flat.marks[range]
            }
            for nth in stays.prefix(to - span.lowerBound) { take(rows(nth)) }
            let at = starts[0] + made.things.count
            for nth in nth {
                gone.insert(integersIn: rows(nth))
                take(rows(nth))
            }
            for nth in stays.dropFirst(to - span.lowerBound) { take(rows(nth)) }
            put(made, in: starts[0]..<starts[span.count])
            // Where the first of them stands among the rows beside it is known: it is said without counting.
            counted = (at, to + 1, list.rows.count)
            // The rows are told first, so that the keyboard's row is mapped once, when the selection is set.
            let was = places.value
            changed?(.moved(gone, to: at))
            // What is selected went along with its things: no row is asked for its thing again.
            follows = true
            places.value = IndexSet(was.map { ListValue<T>.Change.place($0, after: gone, to: at) })
            follows = false
        case .replaced, .all: rebuild()
        }
    }

    /// The places of the rows of a level that are the `nth` among the `count` rows of it in `within`, and
    /// after them the place of the next such row, or the end of `within`.
    func starts(_ nth: Range<Int>, level: Int, in within: Range<Int>, of count: Int) -> [Int] {
        // With no row of the level unfolded, its rows stand one after the other.
        if within.count == count { return (nth.lowerBound...nth.upperBound).map { within.lowerBound + $0 } }
        var (found, passed) = ([Int](), 0)
        let marks = flat.marks
        for place in within where Int(marks[place] >> 1) == level {
            if passed >= nth.lowerBound { found.append(place) }
            if passed == nth.upperBound { return found }
            passed += 1
        }
        return found + [within.upperBound]
    }

    /// A row's place among the rows beside it, from 1, and how many they are ("2 of 3"). It is counted when a
    /// screen reader asks, through the rows of the level it is on.
    func beside(_ place: Int) -> (nth: Int, of: Int) {
        guard flat.marks.indices.contains(place) else { return (0, 0) }
        let level = level(place)
        if let counted, counted.place == place { return (counted.nth, counted.of) }
        // The next row of a level is one further than the one counted before it.
        if let counted, counted.place < place, self.level(counted.place) == level,
            flat.first(in: counted.place..<place, atMost: level - 1) == nil
        {
            let nth = counted.nth + flat.count(in: counted.place + 1..<place + 1, at: level)
            self.counted = (place, nth, counted.of)
            return (nth, counted.of)
        }
        let first = (parent(of: place) ?? -1) + 1
        let last = flat.first(in: place..<count, atMost: level - 1) ?? count
        let nth = flat.count(in: first..<place + 1, at: level)
        let of = nth + flat.count(in: place + 1..<last, at: level)
        counted = (place, nth, of)
        return (nth, of)
    }

    private func openChanged() {
        let now = open.value
        let differs = now.symmetricDifference(shown)
        guard let thing = differs.first else { return }
        guard differs.count == 1 else {
            let before = flat.things
            build()
            deselect(Set(before).subtracting(flat.things))
            changed?(.all)
            return
        }
        shown = now
        guard let place = flat.things.firstIndex(of: thing), folds(place) else { return }
        let end = end(of: place)
        if now.contains(thing) {
            var path = path(to: place)
            let inside = children(thing)
            lists[thing] = inside.watch { [weak self] in self?.listChanged(inside, inside: thing, $0) }
            var made = Shown()
            add(inside.rows, level: level(place) + 1, to: &made, &path)
            put(made, in: place + 1..<place + 1)
            follow()
            if !made.things.isEmpty { changed?(.added(place + 1..<place + 1 + made.things.count)) }
        } else {
            let gone = flat.things[place + 1..<end]
            for place in place..<end where folds(place) { lists[flat.things[place]] = nil }
            put(Shown(), in: place + 1..<end)
            deselect(Set(gone))
            if end > place + 1 { changed?(.removed(place + 1..<end)) }
        }
        changed?(.replaced(place))
    }

    /// "A row that is folded away is no longer selected."
    private func deselect(_ gone: Set<T>) {
        let left = chosen.get().subtracting(gone)
        if left != chosen.get() { chosen.put(flat.things.filter(left.contains)) }
        follow()
    }

    /// The thing of the row at `place` and of every row it is inside.
    private func path(to place: Int?) -> Set<T> {
        var path: Set<T> = []
        var up = place
        while let place = up {
            path.insert(flat.things[place])
            up = parent(of: place)
        }
        return path
    }

    /// The place after the last row inside the row at `place`.
    func end(of place: Int) -> Int {
        flat.first(in: place + 1..<count, atMost: level(place)) ?? count
    }

    // MARK: Folding

    func isOpen(_ place: Int) -> Bool? {
        guard let entry = entry(place), entry.folds else { return nil }
        return open.value.contains(entry.thing)
    }

    func parent(of place: Int) -> Int? {
        guard flat.marks.indices.contains(place), level(place) > 1 else { return nil }
        return flat.last(in: 0..<place, atMost: level(place) - 1)
    }

    /// Unfolds or folds the row. "Option with the arrow does the same for everything below": with `deep`,
    /// every row inside it too. Unfolding those asks for their children, as unfolding by hand would.
    func set(_ place: Int, open isOpen: Bool, deep: Bool) {
        guard let entry = entry(place), entry.folds else { return }
        var things: Set<T> = [entry.thing]
        if deep, isOpen {
            func gather(_ thing: T) {
                for inside in children(thing).rows where holds(inside) && things.insert(inside).inserted {
                    gather(inside)
                }
            }
            gather(entry.thing)
        } else if deep {
            things.formUnion((place..<end(of: place)).filter(folds).map { flat.things[$0] })
        }
        open.value = isOpen ? open.value.union(things) : open.value.subtracting(things)
    }

    // MARK: What is selected

    /// Sets the places from the things the app holds.
    // shortcut: every row is asked whether its thing is selected, after each change of the rows and each
    // change the app makes to its selection; with 100,000 rows and one of them selected that took 3.9 ms
    // (measured, optimised build), once for a change and off every frame. A row the user selects is not
    // looked for: an arrow key took 4.1 ms for it. Keep the place of each thing when a tree's rows change
    // at every frame.
    private func follow() {
        guard !follows else { return }
        let wanted = chosen.get()
        var found = IndexSet()
        if !wanted.isEmpty {
            let things = flat.things
            for place in things.indices where wanted.contains(things[place]) { found.insert(place) }
        }
        guard found != places.value else { return }
        follows = true
        places.value = found
        follows = false
    }

    /// The rows selected other places: the app's things follow.
    private func placesChanged() {
        guard !follows else { return }
        let things = places.value.compactMap { entry($0)?.thing }
        guard Set(things) != chosen.get() else { return }
        follows = true
        chosen.put(things)
        follows = false
    }
}
