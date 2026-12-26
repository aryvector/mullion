import Foundation

// A tree's rows that the user moves: among the rows they stand beside, inside the row they are in.
extension Branches {
    /// The rows that stand beside each other in one row, or at the first level: the list they are rows of, and
    /// where its rows stand among the rows that show.
    private struct Beside {
        let list: ListValue<T>
        let level: Int
        /// From the first of the rows to the place after the last, with every row inside them.
        let within: Range<Int>
    }

    /// Nil where the rows at `places` are not rows of one list. No row but the ones between them and the row
    /// they are in is looked at: a tree has as many rows as the app gives it.
    private func beside(_ places: IndexSet) -> Beside? {
        guard let first = places.first, let last = places.last, first >= 0, last < count else { return nil }
        let level = level(first)
        guard places.allSatisfy({ self.level($0) == level }), flat.first(in: first..<last + 1, atMost: level - 1) == nil
        else { return nil }
        let above = parent(of: first)
        return Beside(
            list: above.map { children(flat.things[$0]) } ?? roots, level: level,
            within: ((above ?? -1) + 1)..<(above.map { end(of: $0) } ?? count))
    }

    /// The gap among the rows of `found` that is nearest to `wanted`. A gap is named by the row after it.
    private func gap(nearest wanted: Int, of found: Beside) -> Int {
        let wanted = min(max(wanted, found.within.lowerBound), found.within.upperBound)
        guard wanted < found.within.upperBound,
            let before = flat.last(in: 0..<wanted + 1, atMost: found.level)
        else { return found.within.upperBound }
        let after = end(of: before)
        return wanted - before <= after - wanted ? before : after
    }

    /// The rows at `places` and a gap among the rows beside them, as the list they are rows of counts them. Nil where they
    /// have no such place.
    private func counted(_ places: IndexSet, _ gap: Int) -> (found: Beside, nths: IndexSet, gap: Int)? {
        guard let found = beside(places), found.within.contains(gap) || gap == found.within.upperBound,
            gap == found.within.upperBound || level(gap) == found.level
        else { return nil }
        let count = found.list.rows.count
        if found.within.count == count {
            return (found, IndexSet(places.map { $0 - found.within.lowerBound }), gap - found.within.lowerBound)
        }
        // How many rows of the level stand before each place and before the gap, in one pass.
        var (nths, nthOfGap, passed) = (IndexSet(), count, 0)
        for place in found.within where level(place) == found.level {
            if place == gap { nthOfGap = passed }
            if places.contains(place) { nths.insert(passed) }
            passed += 1
        }
        return (found, nths, nthOfGap)
    }

    func moves(onMove: (@MainActor ([T], Int, T?) -> Void)? = nil) -> RowsNode.Moves {
        var moves = RowsNode.Moves(
            gap: { [weak self] places, wanted, step in
                guard let self, let found = beside(places), let first = places.first, let last = places.last else {
                    return nil
                }
                if step < 0 {
                    guard first > found.within.lowerBound else { return nil }
                    return flat.last(in: 0..<first, atMost: found.level)
                }
                // The gap after the rows is where they stand: one further is a place down.
                if step > 0 {
                    let next = end(of: last)
                    return next < found.within.upperBound ? end(of: next) : nil
                }
                return gap(nearest: wanted, of: found)
            },
            move: { [weak self] places, gap in
                guard let self, let first = places.first, let (found, nths, nthOfGap) = counted(places, gap)
                else { return nil }
                let count = found.list.rows.count
                let thing = flat.things[first]
                // The row these rows are in stands before the first of them. A move that changes nothing
                // leaves it set for no later change.
                near = found.within.lowerBound > 0 ? found.within.lowerBound - 1 : nil
                defer { near = nil }
                guard let went = found.list.move(nths, toGap: nthOfGap), let to = went.first
                else { return nil }
                // The tree moved the rows that show as the list told it. Where the app gave another list than
                // the one that shows, nothing moved here.
                var place = starts(to..<to, level: found.level, in: found.within, of: count)[0]
                guard entry(place)?.thing == thing else { return nil }
                var now = IndexSet()
                for _ in went {
                    now.insert(place)
                    place = end(of: place)
                }
                return now
            })
        guard let onMove else { return moves }
        moves.hands = { [weak self] places, gap in
            guard let self, let (found, nths, nthOfGap) = counted(places, gap),
                found.list.went(nths, toGap: nthOfGap) != nil
            else { return false }
            let above = found.within.lowerBound - 1
            onMove(nths.map { found.list.rows[$0] }, nthOfGap, above < 0 ? nil : flat.things[above])
            return true
        }
        return moves
    }
}
