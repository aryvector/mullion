import Foundation
import Testing

// SPEC section 18, "Token tests": a search of the library's code finds no colour, font name or size typed in.
// SPEC section 9: "No library code and no app code contains a colour, a font name, a size or a duration", so the
// demo app is searched like the library. Numbers that are data live in one named file of data constants.
// SPEC 22.3: "Colours, sizes, spaces and durations come from `tokens.json`."

@Suite struct Literals {
    private static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    /// Where look values may be written: the tokens reader (it names the tokens and their limits), and the
    /// demo's file of data constants.
    private static let exempt = ["/Tokens/", "/DemoData.swift"]

    /// What must not be typed into library code, outside the tokens reader.
    private static let forbidden: [(what: String, pattern: String)] = [
        ("a colour as text", "\"#[0-9a-fA-F]{3,8}\""),
        ("a colour as text", "rgba?\\([0-9]"),
        ("a colour by parts", "(NSColor|CGColor|Color)\\([^)]*(red|white|gray|srgbRed|hue): *[0-9.]"),
        ("a named system colour", "NSColor\\.[a-z][A-Za-z]*"),
        ("a font name", "\"(JetBrains|Georgia|Menlo|Monaco|Helvetica|Courier|SF |Times)"),
        ("a system font", "(systemFont|monospacedSystemFont|NSFont\\(name)"),
        // A nought is a look value too: `radius` is 0 in this look, and it still comes from the token.
        (
            "a size or time of the look",
            "(ofSize|fontSize|lineWidth|cornerRadius|radius|spacing|padding|duration): *-?\\.?[0-9]"
        ),
        // An offset of nought moves nothing, so it is geometry; any other typed offset is a look value.
        ("an offset of the look", "(inset|dx|dy): *-?[0-9]*\\.?[0-9]*[1-9]"),
        ("a place or size in points", "\\b(x|y|width|height): *-?(0*[2-9]|[1-9][0-9]+|[0-9]*\\.[0-9]*[1-9])"),
        // Sizes and times that are passed by their place in a call, with no name to search for.
        ("a font size by position", "CTFont(Descriptor)?Create[A-Za-z]*\\([^)]*, *[0-9]"),
        ("a size by its label", "\\b(size|withSize): *-?\\.?[0-9]"),
        ("a font size", "withSize\\( *[.0-9]"),
        ("a time", "(timeInterval|withTimeInterval|deadline|after|delay|forTimeInterval|duration): *[.0-9]"),
        ("a time", "\\.(seconds|milliseconds|microseconds|nanoseconds)\\( *[0-9]"),
        ("a time", "(asyncAfter|usleep|sleep)\\("),
        ("a time", "\\.now\\(\\) *\\+ *[.0-9]"),
    ]

    private static func lines(
        in folders: [String] = ["Sources/Mullion", "Demo"]
    ) throws -> [(file: String, number: Int, text: String)] {
        var all: [(String, Int, String)] = []
        for folder in folders {
            let start = repository.appendingPathComponent(folder)
            let files = try #require(FileManager.default.enumerator(at: start, includingPropertiesForKeys: nil))
            for case let file as URL in files
            where file.pathExtension == "swift" && !exempt.contains(where: file.path.contains) {
                let text = try String(contentsOf: file, encoding: .utf8)
                for (index, line) in text.components(separatedBy: "\n").enumerated() {
                    // A comment may name a number; code may not.
                    let code = line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
                    all.append((file.lastPathComponent, index + 1, code))
                }
            }
        }
        return all
    }

    @Test func noLookValueIsTypedIntoTheLibrarysCode() throws {
        let lines = try Self.lines()
        #expect(lines.count > 500, "the search did not find the library's code")
        #expect(lines.contains { $0.file == "TokensPage.swift" }, "the search did not find the demo's code")
        #expect(!lines.contains { $0.file == "TokenFile.swift" || $0.file == "DemoData.swift" })
        for (what, pattern) in Self.forbidden {
            for line in lines where line.text.range(of: pattern, options: .regularExpression) != nil {
                Issue.record(
                    "\(line.file):\(line.number) has \(what): \(line.text.trimmingCharacters(in: .whitespaces))")
            }
        }
    }

    // The search must be able to find what it looks for.
    @Test(arguments: [
        "let c = \"#c6ff00\"", "NSColor(red: 0.2, green: 1, blue: 0, alpha: 1)",
        "view.layer?.backgroundColor = NSColor.black.cgColor",
        "NSFont.systemFont(ofSize: 11)", "CTFontCreateWithName(\"Menlo\" as CFString, 11, nil)",
        "context.setLineWidth(lineWidth: 2)",
        "CGRect(x: 8, y: 0, width: 0, height: 0)", "CGSize(width: 0.5, height: 1)", "animate(duration: 0.2)",
        "box.insetBy(dx: 4, dy: 0)", "box.insetBy(dx: 0, dy: 0.5)", "layer.cornerRadius = radius(cornerRadius: 10)",
        "path(cornerRadius: 0)", "arc(radius: 0)", "stack(padding: 0)", "stack(spacing: 0)", "font(ofSize: 0)",
        "stroke(lineWidth: 0)", "label(fontSize: 0.0)", "fade(duration: 0)",
        "CTFontCreateWithName(name, 11, nil)", "CTFontCreateWithFontDescriptor(descriptor, 12.5, nil)",
        "Timer(timeInterval: 0.5, repeats: true) { _ in }",
        "Timer.scheduledTimer(withTimeInterval: 1, repeats: false) {}",
        "DispatchQueue.main.asyncAfter(deadline: later) { }", "queue.schedule(after: .now() + 0.2)",
        "try await Task.sleep(for: .milliseconds(80))", "Thread.sleep(forTimeInterval: 0.1)",
        "let wait = Duration.seconds(2)",
        "usleep(2000)",
        "painter.text(name, at: corner, size: 11)", "let small = font.withSize(9)",
        "CTFontDescriptorCreateWithNameAndSize(name, 11)",
    ])
    func theSearchFindsALookValue(line: String) {
        #expect(
            Self.forbidden.contains { line.range(of: $0.pattern, options: .regularExpression) != nil },
            "\(line) was not found")
    }

    @Test(arguments: [
        "CGRect(x: 0, y: 0, width: size.width, height: 1 / scale)", "CGAffineTransform(scaleX: 1, y: -1)",
        "painter.fill(box, .accent)", "let gap = theme[.space4]", "CGPoint(x: content.bounds.midX, y: 0)",
        "box.insetBy(dx: 0, dy: theme[.lineThin])",
        "CTFontCreateWithFontDescriptor(descriptor, face.size, nil)", "animate(duration: theme[.motionFast])",
        "let seconds = theme[.motionBase] / thousand",
        "painter.text(name, at: corner, size: .textSmall)", "CTFontDescriptorCreateWithAttributes(attributes)",
        "look.fonts.width(of: text, family: theme[family], size: theme[size])",
    ])
    func theSearchLeavesGeometryAndTokensAlone(line: String) {
        #expect(
            !Self.forbidden.contains { line.range(of: $0.pattern, options: .regularExpression) != nil },
            "\(line) was taken for a look value")
    }

    // SPEC 10: Mullion's own words are in one table.
    @Test func mullionsOwnWordsAreInOnePlace() throws {
        for line in try Self.lines() where line.file != "Words.swift" {
            #expect(
                !line.text.contains("String(localized"),
                "\(line.file):\(line.number) makes a text outside the words table")
        }
    }

    // All text lives in one place. A word that a part of the library draws, speaks or names a thing with comes from
    // the table, never from a text typed where it is used. The demo's words are an app's: a `Text` looks them up in
    // the app's table.
    private static let typedWord =
        "(painter\\.text|\\bsay|addItem)\\(\\s*(withTitle: )?\"|"
        + "\\b(name|value|label|title|withTitle|placeholder): \"[^\"]*[A-Za-z]"

    @Test func noWordIsTypedWhereTheLibraryDrawsOrSpeaksIt() throws {
        let lines = try Self.lines(in: ["Sources/Mullion"])
        #expect(lines.count > 500, "the search did not find the library's code")
        for line in lines where line.text.range(of: Self.typedWord, options: .regularExpression) != nil {
            Issue.record("\(line.file):\(line.number) types a word outside the words table: \(line.text)")
        }
    }

    @Test(arguments: [
        "painter.text(\"stop\", at: corner, .ink)", "surface.say(\"done\")", "item(.button, name: \"Clear\")",
        "menu.addItem(withTitle: \"Quit\", action: nil, keyEquivalent: \"q\")",
        "Item(.text, name: name, value: \"on\")",
    ])
    func theSearchFindsATypedWord(line: String) {
        #expect(line.range(of: Self.typedWord, options: .regularExpression) != nil, "\(line) was not found")
    }

    // No icon is a picture file, an SF Symbol or a read SVG. An icon is strokes written in Swift.
    private static let notDrawn = "systemSymbolName|systemName:|NSImage\\(named|SFSymbol|\\.svg|SVG|\\.symbol"

    @Test func noIconIsASymbolAPictureFileOrAReadSVG() throws {
        for line in try Self.lines() where line.text.range(of: Self.notDrawn, options: .regularExpression) != nil {
            Issue.record("\(line.file):\(line.number) takes an icon from elsewhere: \(line.text)")
        }
    }

    @Test(arguments: [
        "NSImage(systemSymbolName: \"play\", accessibilityDescription: nil)", "Image(systemName: \"play\")",
        "NSImage(named: \"play\")", "bundle.url(forResource: \"play\", withExtension: \".svg\")",
    ])
    func theSearchFindsAnIconFromElsewhere(line: String) {
        #expect(line.range(of: Self.notDrawn, options: .regularExpression) != nil, "\(line) was not found")
    }

    // SPEC 16 and 22.10: Mullion does not use the network.
    @Test func noNetworkingInterfaceIsUsed() throws {
        let network =
            "import Network|URLSession|NWConnection|NWListener|CFSocket|CFStream|[^a-zA-Z]socket\\(|getaddrinfo"
            // By their headers these may fetch a face that is not on the Mac, for a name out of a theme file: the calls that
            // take `CTFontOptions` can be told not to.
            + "|CTFontCreateWithName\\(|CTFontCreateWithFontDescriptor\\(|[^a-zA-Z](CT|NS)Font\\("
        for line in try Self.lines() where line.text.range(of: network, options: .regularExpression) != nil {
            Issue.record("\(line.file):\(line.number) uses the network: \(line.text)")
        }
        // A call that takes the options is given both against it, on its own line or the three after.
        let lines = try Self.lines()
        let calls = lines.indices.filter { lines[$0].text.contains("AndOptions(") }
        #expect(!calls.isEmpty)
        for call in calls {
            let text = lines[call...].prefix(4).map(\.text).joined()
            #expect(
                text.contains(".preventAutoDownload") && text.contains(".preventAutoActivation"),
                "\(lines[call].file):\(lines[call].number) may fetch a font")
        }
    }
}
