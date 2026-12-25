import Foundation
import Testing

@testable import Mullion

// SPEC section 10: "All text an app shows comes from one table of id and text, so the app can be translated
// without code changes. Mullion's own words (undo, cancel, search) are in such a table too." "A text written in
// code is its own key."

@Suite struct WordsTable {
    private static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    /// The keys of the library's table, each with the English text the table gives it.
    private static func table() throws -> [String: String] {
        struct Catalog: Decodable {
            struct Entry: Decodable {
                struct Language: Decodable {
                    struct Unit: Decodable { let value: String }
                    struct Form: Decodable { let stringUnit: Unit }
                    struct Variations: Decodable { let plural: [String: Form] }
                    let stringUnit: Unit?
                    /// A text with a number has a form for each of the language's plurals. Its key is the
                    /// form for many.
                    let variations: Variations?
                    var value: String? { stringUnit?.value ?? variations?.plural["other"]?.stringUnit.value }
                }
                let localizations: [String: Language]
            }
            let sourceLanguage: String
            let strings: [String: Entry]
        }
        let file = repository.appendingPathComponent("Sources/Strings/Localizable.xcstrings")
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: file))
        #expect(catalog.sourceLanguage == "en")
        return catalog.strings.mapValues { $0.localizations["en"]?.value ?? "" }
    }

    /// Every text written in the library's code, as a pattern: what the code fills in at run time stands in the
    /// table as `%@` or, for a whole number, `%lld`.
    private static func written() throws -> [(text: String, pattern: Regex<AnyRegexOutput>)] {
        let folder = repository.appendingPathComponent("Sources/Mullion/Words")
        var all: [(String, Regex<AnyRegexOutput>)] = []
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let code = try String(contentsOf: file, encoding: .utf8)
            for found in code.matches(of: /text\(\s*"((?:[^"\\]|\\.)*)"\s*\)/) {
                let literal = String(found.output.1)
                let pieces = literal.split(separator: /\\\((?:[^()]|\([^()]*\))*\)/, omittingEmptySubsequences: false)
                    .map { NSRegularExpression.escapedPattern(for: $0.replacingOccurrences(of: "\\\"", with: "\"")) }
                all.append((literal, try Regex("^" + pieces.joined(separator: "(%@|%lld)") + "$")))
            }
        }
        return all
    }

    @Test func everyTextOfTheLibraryIsInItsTableAndTheTableHoldsNoOther() throws {
        let (table, written) = (try Self.table(), try Self.written())
        #expect(written.count > 60, "the search did not find the library's texts")
        var used = Set<String>()
        for text in written {
            let keys = table.keys.filter { $0.wholeMatch(of: text.pattern) != nil }
            #expect(keys.count == 1, "\(text.text) has \(keys.count) entries in the table")
            used.formUnion(keys)
        }
        #expect(Set(table.keys).subtracting(used) == [], "the table holds texts that no code shows")
        for (key, english) in table { #expect(english == key, "\(key) has another English text than itself") }
    }

    // The table is in the built library, not only in the repository.
    @Test func theBuiltLibraryCarriesItsTable() {
        let none = "\u{1}"
        #expect(Words.table.localizedString(forKey: "Window", value: none, table: nil) == "Window")
        #expect(Words.table.localizedString(forKey: "no such text", value: none, table: nil) == none)
        #expect(Words.unknownName("x") == "The name x is not known and was skipped.")
        #expect(Words.newerFormat(7).contains("format 7,"))
    }
}
