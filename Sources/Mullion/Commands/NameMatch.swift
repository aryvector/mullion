/// What was typed into command search, held against a name (CONTROLS, "Command search": "Typing filters every
/// command by name; the letters that matched are marked").
///
/// A name matches when it holds the typed letters in their order, with or without the spaces that were typed. `words(in:)`
/// finds the names by single words, as for a question.
struct NameMatch {
    /// How well a name matches, the best first.
    enum Rank {
        static let start = 0
        static let wordStart = 1
        static let inside = 2
        static let words = 3
        static let spread = 4
    }

    private let typed: [Character]
    /// The same with one space between words. Nil where no space was typed.
    private let spaced: [Character]?
    /// The words that were typed, without the small ones, which say nothing about what is looked for. All of them
    /// where there are only small ones.
    private let words: [[Character]]

    init(_ typed: String) {
        let small = typed.lowercased()
        let parts = small.split(separator: " ")
        self.typed = Array(small).filter { $0 != " " }
        spaced = parts.count > 1 ? Array(parts.joined(separator: " ")) : nil
        let all = Self.words(of: Array(small)).map { Array($0) }
        let dropped = parts.count > 1 ? Set(Words.smallWords.split(separator: " ").map(Array.init)) : []
        let telling = all.filter { !dropped.contains($0) }
        words = parts.count > 1 ? (telling.isEmpty ? all : telling) : []
    }

    /// How many of the typed words are looked for. None for a single one.
    var wordCount: Int { words.count }

    private static func words(of name: [Character]) -> [ArraySlice<Character>] {
        name.split { !$0.isLetter && !$0.isNumber }
    }

    /// How many of the typed words a name has, and where their letters stand in it. A word of the name counts when it
    /// starts with a typed one, "cap" in "Add captions", or a typed one with it, "fades" in "Fade the sound". None for a
    /// single typed word: `places(in:)` answers for that.
    func words(in name: [Character]) -> (count: Int, marks: [Int]) {
        guard !words.isEmpty else { return (0, []) }
        let own = Self.words(of: name)
        var marks: Set<Int> = []
        let count = words.count { typed in
            let hit = own.first { word in
                word.starts(with: typed) || (word.count >= Self.leastStem && typed.starts(with: word))
            }
            if let hit { marks.formUnion(hit.startIndex..<hit.startIndex + min(hit.count, typed.count)) }
            return hit != nil
        }
        return (count, marks.sorted())
    }

    /// Data, not look: how many letters a word of a name has at least for a longer typed word to stand for it.
    private static let leastStem = 4

    /// Where the typed letters stand in a name, given in small letters, and how good the match is: the name
    /// starts with them, a word of it does, it holds them side by side, or it holds them apart. Nil for a
    /// name that does not hold them.
    func places(in name: [Character]) -> (marks: [Int], rank: Int)? {
        guard !typed.isEmpty else { return ([], Rank.start) }
        if let spaced, let whole = Self.sideBySide(spaced, in: name) {
            return (whole.marks.filter { name[$0] != " " }, whole.rank)
        }
        if let whole = Self.sideBySide(typed, in: name) { return whole }
        var marks: [Int] = []
        var place = 0
        while place < name.count, marks.count < typed.count {
            if name[place] == typed[marks.count] { marks.append(place) }
            place += 1
        }
        return marks.count == typed.count ? (marks, Rank.spread) : nil
    }

    private static func sideBySide(_ typed: [Character], in name: [Character]) -> (marks: [Int], rank: Int)? {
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
        return inside.map { (Array($0..<$0 + typed.count), Rank.inside) }
    }
}
