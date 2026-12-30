import CoreGraphics
import Foundation

// Which row a press or a key means, and what it does to the rows that are selected (CONTROLS, "Collections").
extension RowsNode {
    /// Brings a row into view. Scrolls no further than it takes for the row to show whole: in its own box, and in the
    /// scrolled areas around it, where the collection is as tall as all its rows. Those scroll for the keyboard alone:
    /// while it is elsewhere, a row the app selects moves no panel under the user's hand.
    func reveal(_ place: Int) {
        let top = top(of: place)
        if top < offset {
            move(to: top)
        } else if top + pitch > offset + frame.height {
            move(to: top + pitch - frame.height)
        }
        if surface?.focused === self { revealAround(box(of: place)) }
    }

    /// Where a row is on the surface.
    func box(of place: Int) -> CGRect { box(of: place, mirrored: surface?.mirrored == true) }

    func box(of place: Int, mirrored: Bool) -> CGRect {
        let wide = frame.width / Double(lanes)
        return CGRect(x: Double(place % lanes) * wide, y: top(of: place) - offset, width: wide, height: pitch)
            .laid(in: frame, mirrored: mirrored)
    }

    func place(at point: CGPoint) -> Int? {
        guard pitch > 0, point.y >= 0 else { return nil }
        let place = Int((point.y + offset) / pitch) * lanes + lane(at: point.x)
        return place < count ? place : nil
    }

    /// Which of those side by side is at this distance from the collection's left edge.
    private func lane(at x: Double) -> Int {
        guard lanes > 1, frame.width > 0 else { return 0 }
        let along = surface?.mirrored == true ? frame.width - x : x
        return min(max(Int(along / frame.width * Double(lanes)), 0), lanes - 1)
    }

    /// The gap nearest to this point: over or under a row, and before or after a thing among columns.
    func gap(at point: CGPoint) -> Int {
        guard hasColumns else { return min(max(Int(((point.y + offset) / pitch).rounded()), 0), count) }
        let line = max(Int((point.y + offset) / pitch), 0)
        let along = surface?.mirrored == true ? frame.width - point.x : point.x
        let aside = min(max(Int((along / max(frame.width, 1) * Double(lanes)).rounded()), 0), lanes)
        return min(line * lanes + aside, count)
    }

    /// The place so many lines further down, or up, in the same column. Past the first line and the last it stays; under a
    /// last line that is not full stands the last of all.
    func line(_ lines: Int, from place: Int?) -> Int {
        guard let place else { return lines < 0 ? count + lines : lines - 1 }
        let to = place + lines * lanes
        guard hasColumns else { return to }
        let last = (count - 1) / lanes
        if to < 0 { return place % lanes }
        return to < count ? to : (place / lanes < last ? min(last * lanes + place % lanes, count - 1) : place)
    }

    // "Click selects. Command-click adds or removes one. Shift-click selects the range."
    func pick(_ place: Int, _ held: Key.Held) {
        var selected = picked.rows
        if picked.isMany, held.contains(.shift), let anchor {
            selected = IndexSet(integersIn: min(anchor, place)...max(anchor, place))
        } else if picked.isMany, held.contains(.command) {
            if selected.contains(place) { selected.remove(place) } else { selected.insert(place) }
            // A range that shift extends starts at a row that is selected.
            anchor = selected.contains(place) ? place : selected.first
        } else {
            selected = IndexSet(integer: place)
            anchor = place
        }
        lead = place
        select(selected, lead: place)
    }

    /// The keyboard goes to this row: it is selected, alone or with the rows from the anchor to it.
    func walk(to place: Int, extend: Bool) {
        // The keyboard's row first: what follows the selection, as the outline of a cell does, reads it.
        lead = place
        if extend, picked.isMany, let anchor {
            select(IndexSet(integersIn: min(anchor, place)...max(anchor, place)), lead: place)
        } else {
            anchor = place
            select(IndexSet(integer: place), lead: place)
        }
        reveal(place)
        surface?.itemsChanged()
    }

    // "Right unfolds a row or goes to its first child; left folds it or goes to its parent. Option with the
    // arrow does the same for everything below."
    func fold(_ folds: Folds, at place: Int, open: Bool, deep: Bool) {
        let isOpen = folds.isOpen(place)
        if open {
            if isOpen == false || (deep && isOpen == true) {
                setFold(folds, at: place, open: true, deep: deep)
            } else if isOpen == true, place + 1 < count, folds.parent(place + 1) == place {
                // Only to a row it holds: an open folder may hold nothing.
                walk(to: place + 1, extend: false)
            }
        } else if isOpen == true {
            setFold(folds, at: place, open: false, deep: deep)
        } else if let parent = folds.parent(place) {
            walk(to: parent, extend: false)
        }
    }

    // "Typing jumps to the first row that starts with what was typed."
    // A press has 4 ms on the main thread (spec section 15), and a list has as many rows as the app gives it, each
    // read by the app's own code: asking 100,000 rows of a list for their text took 6 ms, and comparing each
    // with the system's own compare 16 ms (measured, optimised build). So a press looks for `seekTime` and no
    // longer, and what is left is looked at piece by piece, with a rest after each. The first eight letters
    // of every row that was asked are kept, eight bytes a row, until the rows change: a second letter asks
    // only the rows that start as the first did.
    func jump(_ start: String, _ reads: @escaping Reads) -> Bool {
        (typed, sought) = (start, 0)
        if let surface {
            forgets = surface.beats.after(MenuNode.pause * surface.look.theme[.motionSlow]) { [weak self] in
                self?.typed = ""
                self?.seeks = nil
            }
        }
        seek(reads)
        return true
    }

    /// Looks on from the row it came to for the first row that starts with what was typed, and goes there.
    private func seek(_ reads: @escaping Reads) {
        seeks = nil
        // A list that left the window looks no further: a beat that was waiting still comes.
        guard surface != nil, !typed.isEmpty else { return }
        let (typed, wanted, started) = (typed, Self.letters(typed), ContinuousClock.now)
        // A letter outside ASCII may be another case of a plain one: the system says.
        func may(_ kept: UInt64) -> Bool { (kept ^ wanted.kept) & wanted.plain == 0 || kept & Self.others != 0 }
        func rests() -> Bool {
            sought % Self.seekRows == 0 && ContinuousClock.now - started >= .milliseconds(seekTime)
        }
        var (found, rested) = (false, false)
        // Rows that were asked before are told apart by their first letters, and only those that may start
        // with what was typed are asked again.
        while sought < firsts.count, !found, !rested {
            if may(firsts[sought]) {
                reads(sought) {
                    found = Self.starts($0, with: typed)
                    return false
                }
            }
            if !found {
                sought += 1
                rested = rests()
            }
        }
        if !found, !rested {
            // Room for every row at once: grown by doubling, 100,000 rows held room for 196,604 (1.5 MB).
            if firsts.isEmpty { firsts.reserveCapacity(count) }
            reads(sought) { text in
                let kept = Self.letters(text).kept
                firsts.append(kept)
                found = may(kept) && Self.starts(text, with: typed)
                guard !found else { return false }
                sought += 1
                rested = rests()
                return !rested
            }
        }
        if found {
            walk(to: sought, extend: false)
        } else if rested {
            seeks = surface?.beats.soon(Self.seekRest) { [weak self] in self?.seek(reads) }
        }
    }

    /// The rest after each piece of the look, in milliseconds. With 2 ms of looking before it, no frame of
    /// 8.3 ms holds more than two pieces: 4 ms of the main thread. A rest of a whole frame put the row on
    /// screen after 44 to 67 ms in 100,000 rows; the budget is 50 (spec section 15).
    static let seekRest = 2.5

    /// The clock is read once in so many rows: reading it at every row would cost more than the row.
    static let seekRows = 256

    /// True where a text starts with what was typed, whatever the case of its letters. Plain letters are
    /// compared here, which is the faster way by far; other letters are the system's to compare.
    static func starts(_ text: String, with typed: String) -> Bool {
        var (has, wanted) = (text.utf8.makeIterator(), typed.utf8.makeIterator())
        while let next = wanted.next() {
            guard let byte = has.next() else { return false }
            guard byte < 0x80, next < 0x80 else {
                return text.range(of: typed, options: [.caseInsensitive, .anchored]) != nil
            }
            if small(byte) != small(next) { return false }
        }
        // A mark that joins the last letter makes another letter of it.
        if let after = has.next(), after >= 0x80 {
            return text.range(of: typed, options: [.caseInsensitive, .anchored]) != nil
        }
        return true
    }

    /// A plain capital as its small letter.
    private static func small(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte + 32 : byte }

    /// The bit that only a byte outside ASCII has, in each of the eight bytes.
    private static let others: UInt64 = 0x8080_8080_8080_8080

    /// The first eight bytes of a text as they are kept: the first in the lowest byte, capitals small, nought
    /// after the text's end, and every byte from the first one outside ASCII on set whole. `plain` covers the
    /// bytes before that one: the ones two texts are compared by.
    static func letters(_ text: String) -> (kept: UInt64, plain: UInt64) {
        // Every row's text goes through here at a letter typed to jump: the eight bytes are taken and made
        // small at once, not byte by byte, which took 25 ms of 100,000 rows in a debug build.
        var (bytes, count): (UInt64, Int) = (0, 0)
        let copied: Void? = text.utf8.withContiguousStorageIfAvailable { start in
            count = min(start.count, 8)
            guard let from = start.baseAddress else { return }
            withUnsafeMutableBytes(of: &bytes) { $0.baseAddress?.copyMemory(from: from, byteCount: count) }
            bytes = UInt64(littleEndian: bytes)
        }
        if copied == nil {
            for byte in text.utf8.prefix(8) {
                bytes |= UInt64(byte) << (8 * count)
                count += 1
            }
        }
        let others = bytes & Self.others
        let plain = Self.bytes(others == 0 ? count : others.trailingZeroBitCount / 8)
        let ascii = bytes & plain
        // A byte from A to Z gets its top bit from the first sum and keeps it clear in the second.
        let capitals = (ascii &+ 0x3F3F_3F3F_3F3F_3F3F) & ~(ascii &+ 0x2525_2525_2525_2525) & Self.others
        return (ascii | capitals >> 2 | (others == 0 ? 0 : ~plain), plain)
    }

    /// The first `count` bytes of eight, set whole.
    private static func bytes(_ count: Int) -> UInt64 { count >= 8 ? ~0 : (1 << (8 * UInt64(count))) - 1 }
}
