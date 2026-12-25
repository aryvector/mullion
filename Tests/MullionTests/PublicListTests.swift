import Foundation
import Testing

// SPEC 17 and 22.7: the public surface is small, every public item is documented, and it changes only on purpose.
// `public-api.txt` at the top of the repository is the list, written from the compiled public interface by the
// toolchain's own symbol reader; this test fails when the built library and the list differ.

@Suite struct PublicList {
    private static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private struct Symbol: Decodable {
        struct Kind: Decodable { let identifier: String }
        struct Name: Decodable { let precise: String }
        struct Fragment: Decodable { let spelling: String }
        struct Comment: Decodable {
            struct Line: Decodable { let text: String }
            let lines: [Line]
        }
        let kind: Kind
        let identifier: Name
        let pathComponents: [String]
        let declarationFragments: [Fragment]
        let docComment: Comment?

        var path: String { pathComponents.joined(separator: ".") }
        var declaration: String { declarationFragments.map(\.spelling).joined() }
        var comment: String { docComment?.lines.map(\.text).joined(separator: "\n") ?? "" }
        /// What the compiler adds by itself for a conformance, such as `!=` and `hashValue`: not written here.
        var isAdded: Bool { identifier.precise.contains("::SYNTHESIZED::") }
        var isType: Bool { ["swift.struct", "swift.enum", "swift.class", "swift.protocol"].contains(kind.identifier) }
    }

    private struct Graph: Decodable { let symbols: [Symbol] }

    /// The public symbols of the built library, read from its compiled module.
    private static func symbols() throws -> [Symbol] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-api-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let sdk = try runTool("/usr/bin/xcrun", ["--show-sdk-path"]).output.trimmingCharacters(
            in: .whitespacesAndNewlines)
        #if arch(arm64)
            let machine = "arm64"
        #else
            let machine = "x86_64"
        #endif
        let read = try runTool(
            "/usr/bin/xcrun",
            [
                "swift-symbolgraph-extract", "-module-name", "Mullion", "-I", DrivenApp.products.path, "-sdk", sdk,
                "-target", "\(machine)-apple-macos27.0", "-minimum-access-level", "public", "-output-dir", folder.path,
            ])
        try #require(read.status == 0, "the symbol reader failed: \(read.output.suffix(600))")
        let file = folder.appendingPathComponent("Mullion.symbols.json")
        return try JSONDecoder().decode(Graph.self, from: Data(contentsOf: file)).symbols.filter { !$0.isAdded }
    }

    @Test func thePublicListIsTheOneInTheRepository() throws {
        let now = try Self.symbols().map { "\($0.path): \($0.declaration)" }.sorted().joined(separator: "\n") + "\n"
        let candidate = DrivenApp.products.appendingPathComponent("public-api.txt")
        try now.write(to: candidate, atomically: true, encoding: .utf8)
        let kept =
            (try? String(contentsOf: Self.repository.appendingPathComponent("public-api.txt"), encoding: .utf8)) ?? ""
        let (old, new) = (Set(kept.split(separator: "\n")), Set(now.split(separator: "\n")))
        for line in new.subtracting(old).sorted() { Issue.record("public, and not in the list: \(line)") }
        for line in old.subtracting(new).sorted() { Issue.record("in the list, and no longer public: \(line)") }
        #expect(kept == now, "the list as the build has it is at \(candidate.path)")
    }

    // SPEC 22.7: "Every public item has a line on what it does, one example, and its measured cost."
    // Each item has its own comment; each type carries the example and the cost for what belongs to it.
    @Test func everyPublicItemIsDocumented() throws {
        let all = try Self.symbols()
        #expect(all.count > 50, "the reader did not find the public items")
        #expect(all.contains { $0.path == "TokenSet" } && all.contains { $0.path == "Theme.subscript(_:_:_:)" })
        for item in all where item.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Issue.record("\(item.path) has no comment")
        }
        for type in all where type.isType {
            #expect(type.comment.contains("```swift"), "\(type.path) has no example")
            #expect(type.comment.contains("Cost:"), "\(type.path) does not say what it costs")
        }
    }
}
