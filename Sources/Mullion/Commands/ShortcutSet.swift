import Foundation

/// A named set of shortcuts: the keys of some commands, by id (spec section 7).
///
/// ```swift
/// struct Editor: App {
///     // … its window and the rest of the app
///     var shortcutSets: [ShortcutSet] {
///         [ShortcutSet("Left hand", keys: ["clip.split": [Key("s")], "clip.slip": []])]
///     }
/// }
/// ```
///
/// A command the set names has the set's keys, none where it gives none. Every other command keeps its own
/// keys, less any the set gave to another command. The user chooses a set in the shortcuts editor; a key
/// changed there goes into a copy of the set that is the user's own.
///
/// Cost: an id and a few bytes for each command it names.
public struct ShortcutSet: Sendable, Equatable {
    var name: String
    var keys: [String: [Key]]
    /// For a set of the user's: the name of the set it was copied from, which "reset" goes back to. Nil for
    /// one that started from the commands' own keys.
    var from: String?

    /// A set with a name the user reads, and the keys of the commands it names.
    public init(_ name: String, keys: [String: [Key]]) {
        self.name = name
        self.keys = keys
    }
}

/// A shortcut set as a file holds it: readable text of id and keys (CONTROLS, "Shortcuts editor": "Sets are
/// text files of id and key; they can be exported and imported"). A file is never trusted (spec section 16).
struct SetFile: Codable, Equatable, Sendable {
    static let newestFormat = 1
    /// No set this library writes is near these: more is not a shortcut set.
    static let largestFile = 1 << 18
    static let mostCommands = 4096
    static let longestId = 128
    /// A command has two keys at most; a list much longer than that was not written here.
    static let mostKeysRead = 8
    /// The notes one set gives on what it could not use, before it says only how many more there were.
    static let mostNotes = 8

    var format = SetFile.newestFormat
    var name: String
    var from: String?
    var keys: [String: [String]]

    init(_ set: ShortcutSet) {
        name = set.name
        from = set.from
        keys = set.keys.mapValues { $0.map(\.written) }
    }

    /// True when every length and count is one this library could have written.
    var isSound: Bool {
        let names = [name] + (from.map { [$0] } ?? [])
        return format >= 1 && names.allSatisfy(isName)
            && keys.count <= Self.mostCommands
            && keys.allSatisfy { id, keys in
                Self.isId(id) && keys.count <= Self.mostKeysRead
            }
    }

    static func isId(_ id: String) -> Bool { !id.isEmpty && id.unicodeScalars.count <= longestId }

    /// The set, and a line for each key that names none: such a key is left out, and said.
    func read() -> (set: ShortcutSet, notes: [String]) {
        // A set kept by a newer version of the app: what this version reads of it is used, and that is said.
        var notes = format > Self.newestFormat ? [Words.setNewerUsed(name)] : []
        var set = ShortcutSet(name, keys: [:])
        set.from = from
        for (id, written) in keys.sorted(by: { $0.key < $1.key }) {
            var taken: [Key] = []
            var isOver = false
            for text in written {
                guard let key = Key(written: text) else {
                    notes.append(Words.setKeyUnread(shown(text), set: name))
                    continue
                }
                guard !taken.contains(key) else { continue }
                if taken.count < Command.mostKeys { taken.append(key) } else { isOver = true }
            }
            if isOver { notes.append(Words.setKeysOver(shown(id), set: name)) }
            set.keys[id] = taken
        }
        // A file that is wrong in every line says so in a few: the notes are shown in a window, spoken and
        // written to the error output.
        let more = notes.count - Self.mostNotes
        if more > 0 { notes = notes.prefix(Self.mostNotes) + [Words.setMoreNotes(more, set: name)] }
        return (set, notes)
    }

    /// The file as text: the names in order, one key a line, so that two files can be held side by side.
    func text() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads the text of a file. The library's own reader goes first: it refuses a name that is given twice
    /// and a file that nests too deep, where the system's would take either.
    static func read(_ data: Data) throws(SetProblem) -> SetFile {
        guard data.count <= largestFile else { throw .tooLarge }
        // The format is read alone and first: a newer one may write a set in a way this one cannot read.
        struct Head: Decodable {
            var format: Int
        }
        guard (try? JSONReader.read(data)) != nil, let head = try? JSONDecoder().decode(Head.self, from: data) else {
            throw .notASet
        }
        guard head.format <= newestFormat else { throw .newer }
        guard let file = try? JSONDecoder().decode(SetFile.self, from: data), file.isSound else { throw .notASet }
        return file
    }
}

/// Why a file is no shortcut set.
enum SetProblem: Error, Equatable {
    case tooLarge, notASet, newer, tooMany

    var message: String {
        switch self {
        case .tooLarge: Words.setTooLarge
        case .notASet: Words.setNotASet
        case .newer: Words.setNewer
        case .tooMany: Words.setTooMany
        }
    }
}
