import Foundation
import Testing

@testable import Mullion

// SPEC 16: "A bad file (theme, settings, shortcut set, arrangement) is never trusted." SPEC 22.9: a reader never
// crashes, hangs or over-reads. The settings are read before the first window, so a file that asked for more work
// than it is long would keep the app from starting. What is held here is the work, counted, and not the time.

extension JSONValue {
    /// How many values the text holds, this one among them.
    fileprivate var count: Int {
        switch kind {
        case .object(let members): members.reduce(1) { $0 + $1.value.count }
        case .list(let items): items.reduce(1) { $0 + $1.count }
        default: 1
        }
    }
}

/// Reads a settings file and holds what the reader promises of any file: it looks at no value twice, it names a few
/// places at the most, and what it takes is sound and is read back the same once it is written. Nil for a text that
/// is no JSON, or no settings file.
@discardableResult func readKept(_ data: Data, _ place: SourceLocation = #_sourceLocation) throws -> (
    kept: Kept, places: String
)? {
    guard let root = try? JSONReader.read(data, deepest: Kept.deepest) else { return nil }
    var reader = KeptReader()
    let kept = reader.settings(root)
    #expect(reader.looked <= root.count, "\(reader.looked) looks at \(root.count) values", sourceLocation: place)
    #expect(reader.left.count <= KeptReader.mostNamed, sourceLocation: place)
    guard let kept else { return nil }
    #expect(kept.isSound, sourceLocation: place)
    var again = KeptReader()
    let written = try JSONReader.read(try JSONEncoder().encode(kept), deepest: Kept.deepest)
    #expect(again.settings(written) == kept && again.leftCount == 0, "\(again.places)", sourceLocation: place)
    return (kept, reader.places)
}

/// The good file with a few values of its own replaced by what a crafted file would hold in their place, still JSON:
/// a deep chain, a long list, a number too large to be one, a long name. The value that stood there comes after it,
/// under a name no reader knows.
func crafted(_ good: String, _ random: inout SeededRandom) -> Data {
    var pieces = good.components(separatedBy: " : ")
    let leaves = ["1e999", "-1e309", "0", "null", "true", "\"kinds\"", "[1, 2, 3, 4]", "{\"tabs\": [\"stage\"]}"]
    for number in 0..<Int.random(in: 1...3, using: &random) {
        let leaf = leaves[Int.random(in: 0..<leaves.count, using: &random)]
        func chain(_ open: String, _ close: String, _ most: Int) -> String {
            let levels = Int.random(in: 1...most, using: &random)
            return String(repeating: open, count: levels) + leaf + String(repeating: close, count: levels)
        }
        let long = String(repeating: "\\u202En", count: Int.random(in: 1...1_000, using: &random))
        let piece =
            switch Int.random(in: 0..<6, using: &random) {
            case 0: chain("[", "]", Kept.deepest - 1)
            case 1: chain("{\"across\": [", "]}", Arrangement.deepest + 1)
            case 2: chain("{\"edit\": ", "}", Kept.deepest - 1)
            case 3:
                "[\(repeatElement(leaf, count: Int.random(in: 1...3_000, using: &random)).joined(separator: ","))]"
            case 4: "{\"\(long)\": \(leaf)}"
            default: leaf
            }
        let at = Int.random(in: 1..<pieces.count, using: &random)
        pieces[at] = piece + ", \"other \(number)\" : " + pieces[at]
    }
    return Data(pieces.joined(separator: " : ").utf8)
}

@Suite struct KeptReaders {
    // A chain of brackets round a number too large to be one: each level is looked at once. Looked at twice, a file of
    // 110 bytes would take days.
    @Test(arguments: 1..<Kept.deepest) func aDeepChainIsReadInAsManyStepsAsItHasLevels(levels: Int) throws {
        for (open, close) in [("[", "]"), ("{\"a\":", "}"), ("{\"across\":[", "]}")] {
            let deep = String(repeating: open, count: levels) + "1e999" + String(repeating: close, count: levels)
            for name in ["theme", "windows", "workspaces", "keySets"] {
                let read = try readKept(Data("{\"format\":1,\"day\":\"light\",\"\(name)\":\(deep)}".utf8))
                // A chain of lists twice as deep is no settings file.
                guard open.count < 7 || 2 * levels < Kept.deepest else { continue }
                // A workspace with nothing in it but a name no reader knows is a workspace all the same.
                let isWorkspace = name == "workspaces" && open == "{\"a\":" && levels > 1
                #expect(read?.kept.day == "light" && read?.places == (isWorkspace ? "" : name))
            }
        }
    }

    // A list of half a million numbers, just under the largest file: a place of a window, the panels of a stack, the
    // keys of a command.
    @Test(arguments: [
        ("{\"windows\":{\"a\":LIST}", "windows"),
        ("{\"workspaces\":{\"a\":{\"now\":{\"folded\":LIST}}}", "workspaces"),
        ("{\"workspaces\":{\"a\":{\"now\":{\"layout\":{\"tabs\":LIST}}}}", "workspaces"),
        ("{\"workspaces\":{\"a\":{\"now\":{\"layout\":{\"across\":LIST}}}}", "workspaces"),
        ("{\"workspaces\":{\"a\":{\"saved\":LIST}}", "workspaces"),
        ("{\"keySets\":[{\"format\":1,\"name\":\"a\",\"keys\":{\"b\":LIST}}]", "keySets"),
        ("{\"keySets\":LIST", "keySets"),
    ]) func aLongListIsReadOnce(text: String, place: String) throws {
        let list = "[" + repeatElement("0", count: 500_000).joined(separator: ",") + "]"
        let start = text.replacingOccurrences(of: "LIST", with: list)
        let file = Data((start + ",\"format\":1,\"theme\":\"light\"}").utf8)
        #expect(file.count <= Settings.largestFile)
        let read = try readKept(file)
        #expect(read?.kept.theme == "light" && read?.places == place)
    }

    // Every length is bounded, and an entry left out costs only itself: the shortcut set keeps its other keys, and a
    // kept arrangement its name.
    @Test func aBadEntryDeepInsideCostsOnlyItself() throws {
        let file = """
            { "format": 1,
              "keySets": [
                { "format": 1, "name": "mine", "from": 5, "keys": { "a": ["k", 7], "": ["b"], "c": ["d"] } },
                { "format": 1, "name": "mine", "keys": {} }, { "name": "no format", "keys": {} } ],
              "workspaces": { "edit": { "saved": [
                { "name": "one", "arrangement": { "layout": { "down": [
                  { "tabs": ["x"], "smallest": 1e999 }, { "tabs": ["x"] }, { "tabs": ["y"], "front": "x" } ] } } },
                { "name": "one", "arrangement": {} }, { "name": "two" } ] } } }
            """
        let read = try #require(try readKept(Data(file.utf8)))
        #expect(read.kept.keySets?.map(\.name) == ["mine"] && read.kept.keySets?.first?.from == nil)
        #expect(read.kept.keySets?.first?.keys == ["a": ["k"], "c": ["d"]])
        let saved = read.kept.workspaces?["edit"]?.saved
        #expect(saved?.map(\.name) == ["one"] && saved?.first?.arrangement.ids == ["x", "y"])
        let spot = "workspaces.edit.saved[0].arrangement.layout.down"
        let left = [
            "keySets[0].keys.a[1]", "keySets[0].keys.", "keySets[0].from", "keySets[1]", "keySets[2]",
            "\(spot)[0].smallest", "\(spot)[1]", "\(spot)[2].front",
        ]
        #expect(read.places == left.joined(separator: ", ") + " and 2 more")
    }
}
