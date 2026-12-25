/// What was typed into command search, held against a name (CONTROLS, "Command search": "Typing filters every
/// command by name; the letters that matched are marked").
///
/// A name matches when it holds the typed letters in their order. Spaces in what was typed stand for nothing.
struct NameMatch {
    /// How well a name matches, the best first.
    enum Rank {
        static let start = 0
        static let wordStart = 1
        static let inside = 2
        static let spread = 3
    }

    private let typed: [Character]

    init(_ typed: String) { self.typed = Array(typed.lowercased()).filter { $0 != " " } }

    /// Where the typed letters stand in a name, given in small letters, and how good the match is: the name
    /// starts with them, a word of it does, it holds them side by side, or it holds them apart. Nil for a
    /// name that does not hold them.
    func places(in name: [Character]) -> (marks: [Int], rank: Int)? {
        guard !typed.isEmpty else { return ([], Rank.start) }
        guard typed.count <= name.count else { return nil }
        var inside: Int?
        for start in 0...(name.count - typed.count) where name[start] == typed[0] {
            var same = 1
            while same < typed.count, name[start + same] == typed[same] { same += 1 }
            guard same == typed.count else { continue }
            let marks = Array(start..<start + typed.count)
            if start == 0 { return (marks, Rank.start) }
            if name[start - 1] == " " { return (marks, Rank.wordStart) }
            inside = inside ?? start
        }
        if let inside { return (Array(inside..<inside + typed.count), Rank.inside) }
        var marks: [Int] = []
        var place = 0
        while place < name.count, marks.count < typed.count {
            if name[place] == typed[marks.count] { marks.append(place) }
            place += 1
        }
        return marks.count == typed.count ? (marks, Rank.spread) : nil
    }
}
