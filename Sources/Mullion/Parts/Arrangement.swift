import Foundation

/// Where the panels of a workspace are (spec section 8): a tree of splits whose leaves are panels stacked as
/// tabs, and which panels are folded, hidden or floating. It is kept as readable text in the settings file,
/// by panel id.
///
/// A panel that is hidden or floats keeps its place in the tree, so it comes back where it was.
struct Arrangement: Equatable, Sendable {
    /// One area: a split of areas, or the panels stacked in it.
    struct Spot: Equatable, Sendable {
        /// Its part of the room, beside the shares of the other areas of its split. 0 for an area the user
        /// folded away with its line.
        var share = 1.0
        var smallest: Least?
        var folds = false
        /// True while the area is no longer than its panels want: until the user moves a line of its split.
        var hugs = false
        /// The areas of a split, and whether they lie side by side. Empty for a stack.
        var areas: [Spot] = []
        var isAcross = true
        /// The ids of the panels stacked here, in the order of their tabs, and the one in front.
        var tabs: [String] = []
        var front: String?
    }

    /// A side of a panel, or of the whole workspace, that a panel is moved to.
    enum Edge: CaseIterable, Sendable {
        case left, right, top, bottom

        var isAcross: Bool { self == .left || self == .right }
        var isFirst: Bool { self == .left || self == .top }
    }

    /// No file holds more panels, or splits inside splits, than this: it is not one this library wrote.
    static let mostPanels = 256
    static let deepest = 16

    var root: Spot?
    var folded: Set<String> = []
    var hidden: Set<String> = []
    var floating: Set<String> = []

    /// Every panel in the tree, in reading order.
    var ids: [String] { root?.ids ?? [] }

    /// The panels that are in the window: neither hidden nor floating.
    func shows(_ id: String) -> Bool { !hidden.contains(id) && !floating.contains(id) }

    func shows(_ spot: Spot) -> Bool { spot.ids.contains(where: shows) }

    /// True when every value is one this library could have written. A file is never trusted.
    var isSound: Bool {
        let all = ids
        return all.count <= Self.mostPanels && Set(all).count == all.count
            && (all + folded + hidden + floating).allSatisfy(Self.isId)
            && [folded, hidden, floating].allSatisfy { $0.count <= Self.mostPanels }
            && (root?.isSound(depth: 0) ?? true)
    }

    static func isId(_ id: String) -> Bool { !id.isEmpty && TokenNames.isShort(id) }
    /// A share or a smallest length.
    static func isLength(_ number: Double) -> Bool { (0...TokenNames.largestNumber).contains(number) }
    static func isLength(_ least: Least) -> Bool {
        switch least {
        case .points(let points): isLength(points)
        case .token(let token): isId(token.name)
        }
    }

    // MARK: What the user does

    /// Takes a panel out of the tree. What is left is tidied: no empty stack, no split of one area.
    mutating func remove(_ id: String) {
        root = root?.without(id)
    }

    /// Stacks a panel on another as a tab, in front.
    mutating func stack(_ id: String, on target: String) {
        guard id != target, ids.contains(target) else { return }
        remove(id)
        root = root?.changing(target) { stack in
            stack.tabs.append(id)
            stack.front = id
        }
        folded.subtract(root?.neighbours(of: id) ?? [])
        show(id)
    }

    /// Puts a panel beside another, or with no other at that edge of the whole workspace.
    mutating func put(_ id: String, at edge: Edge, of target: String? = nil) {
        guard id != target, target.map(ids.contains) != false else { return }
        remove(id)
        let new = Spot(tabs: [id], front: id)
        guard let old = root else {
            root = new
            return show(id)
        }
        root = target.map { old.splitting($0, with: new, at: edge) } ?? old.beside(new, at: edge)
        show(id)
    }

    private mutating func show(_ id: String) {
        hidden.remove(id)
        floating.remove(id)
    }

    /// True for a panel in an area that the user folded away with its line.
    func isShut(_ id: String) -> Bool { root?.isShut(id) ?? false }

    /// Gives every area round a panel that its line folded away its room back: as much as the areas beside
    /// it have on average.
    mutating func open(_ id: String) { root = root?.opened(for: id) }

    /// Folds or opens a panel, and with it all those it is stacked with: whichever is in front then, the stack is folded
    /// or open.
    mutating func fold(_ id: String, _ isFolded: Bool) {
        let stack = root?.neighbours(of: id) ?? []
        if isFolded { folded.formUnion(stack) } else { folded.subtract(stack) }
    }

    /// True for a panel whose parts show: in a window of its own, or in front of a stack that is open, in an area that
    /// is not folded away by its line.
    func isSeen(_ id: String) -> Bool {
        guard !hidden.contains(id) else { return false }
        if floating.contains(id) { return true }
        guard !isShut(id), !folded.contains(id), let stack = root?.stack(of: id) else { return false }
        let shown = stack.tabs.filter(shows)
        return (stack.inFront.flatMap { shown.contains($0) ? $0 : nil } ?? shown.first) == id
    }

    /// Brings a tab to the front of its stack, which opens with it where it was folded.
    mutating func bringToFront(_ id: String) {
        root = root?.changing(id) { $0.front = id }
        folded.subtract(root?.neighbours(of: id) ?? [])
    }

    /// The same whichever panel is in front of each stack, and whether or not the stacks are folded.
    var behindFronts: Arrangement {
        func behind(_ spot: Spot) -> Spot {
            var spot = spot
            (spot.front, spot.areas) = (nil, spot.areas.map(behind))
            return spot
        }
        var same = self
        (same.root, same.folded) = (root.map(behind), [])
        return same
    }

    /// The shares of the areas of the split at `path` that show, as the user dragged them: each keeps its
    /// part of what those areas had together.
    mutating func share(_ lengths: [Double], hugging: Set<Int> = [], at path: [Int]) {
        guard let root else { return }
        self.root = root.changing(at: path[...]) { split in
            let shown = split.areas.indices.filter { shows(split.areas[$0]) }
            let (had, total) = (shown.reduce(0) { $0 + split.areas[$1].share }, lengths.reduce(0, +))
            guard shown.count == lengths.count, total > 0, had > 0 else { return }
            for (place, index) in shown.enumerated() {
                split.areas[index].share = lengths[place] / total * had
                split.areas[index].hugs = hugging.contains(place)
            }
        }
    }

    /// This arrangement for the panels of `start`: a panel that is no longer there is skipped, and one that
    /// is new stands where `start` has it.
    func fitted(to start: Arrangement) -> Arrangement {
        let known = Set(start.ids)
        var fitted = self
        for id in ids where !known.contains(id) { fitted.remove(id) }
        fitted.folded.formIntersection(known)
        fitted.hidden.formIntersection(known)
        fitted.floating.formIntersection(known)
        let new = start.ids.filter { !fitted.ids.contains($0) }
        // With a place for none of the panels, each has its default place.
        if fitted.root == nil { fitted.root = start.root }
        for id in new {
            if !fitted.ids.contains(id) {
                let place = start.root?.neighbour(of: id) { fitted.ids.contains($0) }
                switch place {
                case .tab(let other): fitted.stack(id, on: other)
                case .beside(let other, let edge): fitted.put(id, at: edge, of: other)
                case nil: fitted.put(id, at: .right)
                }
            }
            if start.folded.contains(id) { fitted.folded.insert(id) }
            if start.hidden.contains(id) { fitted.hidden.insert(id) }
        }
        fitted.root = fitted.root?.limited(by: start.root)
        return fitted
    }
}

extension Arrangement.Spot {
    typealias Edge = Arrangement.Edge

    var isStack: Bool { areas.isEmpty }
    var ids: [String] { isStack ? tabs : areas.flatMap(\.ids) }

    func isSound(depth: Int) -> Bool {
        guard Arrangement.isLength(share), smallest.map(Arrangement.isLength) != false, depth <= Arrangement.deepest
        else { return false }
        if isStack { return !tabs.isEmpty && front.map(tabs.contains) != false }
        return tabs.isEmpty && front == nil && areas.allSatisfy { $0.isSound(depth: depth + 1) }
    }

    var isShut: Bool { share == 0 && folds }

    func isShut(_ id: String) -> Bool {
        areas.contains { $0.ids.contains(id) && ($0.isShut || $0.isShut(id)) }
    }

    func opened(for id: String) -> Self {
        var new = self
        let open = areas.filter { $0.share > 0 }
        for index in areas.indices where areas[index].ids.contains(id) {
            new.areas[index] = areas[index].opened(for: id)
            guard areas[index].share == 0 else { continue }
            new.areas[index].share = open.isEmpty ? 1 : open.reduce(0) { $0 + $1.share } / Double(open.count)
        }
        return new
    }

    /// The panels stacked with a panel, itself among them.
    func neighbours(of id: String) -> [String] { stack(of: id)?.tabs ?? [] }

    /// The stack that holds a panel.
    func stack(of id: String) -> Self? {
        if isStack { return tabs.contains(id) ? self : nil }
        return areas.lazy.compactMap { $0.stack(of: id) }.first
    }

    /// The tab in front: the one named, or the first.
    var inFront: String? { front.flatMap { tabs.contains($0) ? $0 : nil } ?? tabs.first }

    /// Its panels, the one in front of a stack before the others.
    var inOrder: [String] { inFront.map { front in [front] + tabs.filter { $0 != front } } ?? ids }

    func without(_ id: String) -> Self? {
        var new = self
        if isStack {
            guard let place = tabs.firstIndex(of: id) else { return self }
            new.tabs.remove(at: place)
            // The tab beside the one that left comes to the front.
            if front == id { new.front = new.tabs.indices.contains(place) ? new.tabs[place] : new.tabs.last }
            return new.tabs.isEmpty ? nil : new
        }
        var freed = 0.0
        new.areas = []
        for area in areas {
            guard var left = area.without(id) else {
                // The room of an area that is gone goes to the one before it, or to the one after the first.
                if let last = new.areas.indices.last { new.areas[last].share += area.share } else { freed = area.share }
                continue
            }
            left.share += freed
            freed = 0
            new.areas.append(left)
        }
        if new.areas.isEmpty { return nil }
        guard new.areas.count == 1, var only = new.areas.first else { return new }
        // A split of one area is that area, in the split's own room.
        (only.share, only.smallest, only.folds, only.hugs) = (share, smallest ?? only.smallest, folds, hugs)
        return only
    }

    /// Changes the stack that holds a panel.
    func changing(_ id: String, _ change: (inout Self) -> Void) -> Self {
        var new = self
        if isStack {
            if tabs.contains(id) { change(&new) }
        } else {
            new.areas = areas.map { $0.changing(id, change) }
        }
        return new
    }

    /// This area and every area inside it.
    var all: [Self] { [self] + areas.flatMap(\.all) }

    /// This area with a smallest length and a fold only as the app gave them to one of its own areas, and
    /// with neither otherwise: the two are the app's to say, and a file is not believed for them. A user who
    /// moves a panel into an area of the app's leaves them as they are, so what a run kept is read back the
    /// same. An area that may not fold and was folded away has a share again.
    func limited(by own: Self?) -> Self {
        var new = self
        let isOwn = own?.all.contains { $0.smallest == smallest && $0.folds == folds } ?? false
        if !isOwn { (new.smallest, new.folds) = (nil, false) }
        if own?.all.contains(where: \.hugs) != true { new.hugs = false }
        if !new.folds, new.share == 0 { new.share = 1 }
        new.areas = areas.map { $0.limited(by: own) }
        return new
    }

    /// The area at a path of area numbers.
    func spot(at path: ArraySlice<Int>) -> Self? {
        guard let first = path.first else { return self }
        return areas.indices.contains(first) ? areas[first].spot(at: path.dropFirst()) : nil
    }

    /// Changes the split at a path of area numbers.
    func changing(at path: ArraySlice<Int>, _ change: (inout Self) -> Void) -> Self {
        var new = self
        if let first = path.first {
            guard areas.indices.contains(first) else { return self }
            new.areas[first] = areas[first].changing(at: path.dropFirst(), change)
        } else {
            change(&new)
        }
        return new
    }

    /// This area with another at one of its edges. In a split that lies the same way the other is one more
    /// area; else the two become a split, in this area's room.
    func beside(_ other: Self, at edge: Edge) -> Self {
        var other = other
        if !isStack, isAcross == edge.isAcross {
            var new = self
            other.share = areas.reduce(0) { $0 + $1.share } / Double(areas.count)
            new.areas.insert(other, at: edge.isFirst ? 0 : areas.count)
            return new
        }
        var inner = self
        (inner.share, inner.smallest, inner.folds, inner.hugs, other.share) = (1, nil, false, false, 1)
        return Self(
            share: share, smallest: smallest, folds: folds, hugs: hugs,
            areas: edge.isFirst ? [other, inner] : [inner, other], isAcross: edge.isAcross)
    }

    /// Puts `other` at an edge of the stack that holds the panel `id`. In a split that lies the same way the
    /// two share the room the stack had.
    func splitting(_ id: String, with other: Self, at edge: Edge) -> Self {
        if isStack { return tabs.contains(id) ? beside(other, at: edge) : self }
        var new = self
        guard isAcross == edge.isAcross, let place = areas.firstIndex(where: { $0.isStack && $0.tabs.contains(id) })
        else {
            new.areas = areas.map { $0.splitting(id, with: other, at: edge) }
            return new
        }
        var other = other
        new.areas[place].share = areas[place].share / 2
        other.share = areas[place].share / 2
        new.areas.insert(other, at: edge.isFirst ? place : place + 1)
        return new
    }

    enum Neighbour: Equatable {
        case tab(String)
        case beside(String, Edge)
    }

    /// Where a panel stands in this tree, told by a panel near it that `has` answers true for: a tab of
    /// its stack, or the nearest area of its split.
    func neighbour(of id: String, has: (String) -> Bool) -> Neighbour? {
        if isStack { return tabs.contains(id) ? tabs.first { $0 != id && has($0) }.map(Neighbour.tab) : nil }
        guard let place = areas.firstIndex(where: { $0.ids.contains(id) }) else { return nil }
        if let inner = areas[place].neighbour(of: id, has: has) { return inner }
        // The area before it first, then the one after: the panel goes to the side it was on.
        if let before = areas[..<place].reversed().compactMap({ $0.ids.last(where: has) }).first {
            return .beside(before, isAcross ? .right : .bottom)
        }
        if let after = areas[(place + 1)...].compactMap({ $0.ids.first(where: has) }).first {
            return .beside(after, isAcross ? .left : .top)
        }
        return nil
    }
}

// In the file, which `KeptReader` reads, an area has only what is not usual: `"tabs": ["media", "kinds"]`, or
// `"across": [...]` and `"down": [...]` with its areas.
extension Arrangement.Spot: Encodable {
    private enum Keys: String, CodingKey {
        case share, smallest, folds, hugs, across, down, tabs, front
    }

    func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: Keys.self)
        if share != 1 { try file.encode(share, forKey: .share) }
        switch smallest {
        case .points(let points): try file.encode(points, forKey: .smallest)
        case .token(let token): try file.encode(token.name, forKey: .smallest)
        case nil: break
        }
        if folds { try file.encode(folds, forKey: .folds) }
        if hugs { try file.encode(hugs, forKey: .hugs) }
        if isStack {
            try file.encode(tabs, forKey: .tabs)
            if tabs.count > 1 { try file.encodeIfPresent(front, forKey: .front) }
        } else {
            try file.encode(areas, forKey: isAcross ? .across : .down)
        }
    }
}

// `"layout"` is the tree; the three lists are in the order of the alphabet, so that the same arrangement is
// the same text.
extension Arrangement: Encodable {
    private enum Keys: String, CodingKey {
        case layout, folded, hidden, floating
    }

    func encode(to encoder: any Encoder) throws {
        var file = encoder.container(keyedBy: Keys.self)
        try file.encodeIfPresent(root, forKey: .layout)
        for (list, key) in [(folded, Keys.folded), (hidden, .hidden), (floating, .floating)] where !list.isEmpty {
            try file.encode(list.sorted(), forKey: key)
        }
    }
}
