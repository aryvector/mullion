import CoreGraphics
import Foundation
import Testing

@testable import Mullion

/// SPEC 10: "An app can name the size that is its 100%, and its own sizes grow too where their names begin with `app.size.`."
@MainActor @Suite struct TextScale {
    private static let own = Token<Double>("app.size.time")
    private static let gap = Token<Double>("app.gap")

    private func look() throws -> Look {
        let own = #"{ "format": 1, "name": "own", "base": { "app.size.time": 54, "app.gap": 5 }, "themes": {} }"#
        let theme = #"{ "format": 1, "name": "roomy", "parent": "dark", "base": { "size.row": 40, "text.body": 12 } }"#
        let tokens = try TokenSet.bundled().adding(appTokens: Data(own.utf8)).adding(theme: Data(theme.utf8))
        let look = try #require(Look(tokens: tokens, systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        return look
    }

    @Test func theAppsScaleIsTheHundredPercentTheStepsGoFrom() throws {
        struct Large: App {
            let textScale: Double
            var theme: ThemeChoice { .pinned("dark") }
            var window: Window { Window("large") { Text("a") } }
            init() { self.init(textScale: 1.15) }
            init(textScale: Double) { self.textScale = textScale }
        }
        let look = try look()
        Program.take(Large(), into: look)
        #expect(look.theme[.textBody] == 11 * 1.15)
        // 30 x 1.15 is 34.5: sizes are whole points, rounded up.
        #expect(look.theme[.sizeBar] == 35 && look.theme[Self.own] == 63)
        #expect(look.theme[.space6] == 12 && look.theme[Self.gap] == 5)
        #expect(!look.isChanged && look.theme.textSteps == [0.9, 1, 1.15, 1.3])
        // Smaller than the app's 100%: the text is, and no row or control.
        look.setTextStep(0)
        #expect(look.theme[.textBody] == 11 * (1.15 * 0.9) && look.theme[.sizeBar] == 35)
        look.setTextStep(3)
        #expect(look.theme[.textBody] == 11 * (1.15 * 1.3) && look.theme[.sizeBar] == 45)
        // A theme file of the user's gets both too, and "more contrast".
        look.choose(.pinned("roomy"))
        #expect(look.theme[.textBody] == 12 * (1.15 * 1.3) && look.theme[.sizeRow] == 60)
        look.setMoreContrast(true)
        #expect(look.theme[.sizeRow] == 60)
        // What no window can be used at is held to what one can.
        for (asked, held) in [(0, 0.5), (40, 3), (Double.nan, 1), (.infinity, 1)] {
            #expect(Program.held(asked) == held)
        }
    }

    // An app that names none has the numbers of its tokens, also those that are no whole points.
    @Test func withoutAScaleNoSizeChanges() throws {
        let bundled = try #require(try TokenSet.bundled().theme("dark"))
        #expect(bundled.scaled(by: 1).values == bundled.values)
        let small = bundled.scaled(by: 1, step: 0.9)
        #expect(small[.sizeBar] == bundled[.sizeBar] && small[.textBody] < bundled[.textBody])
    }

    // Editor's finding 177: at 1.15 a select asked for 105.1 points and got 105, and cut its longest name for a tenth.
    @Test(arguments: [0.9, 1, 1.15, 1.3, 1.495]) func aSelectShowsItsLongestNameWhole(scale: Double) throws {
        let look = try look()
        look.textScale = scale
        for names in [["recording", "none"], ["built in", "usb"], ["a", "eleven names"]] {
            let longest = names.indices.max { names[$0].count < names[$1].count } ?? 0
            let surface = Surface(look: look, size: CGSize(width: 501.5, height: 200))
            surface.show(
                Row {
                    Text("a:")
                    Select("Sound", options: names, selected: Value(longest)).unlabelled()
                })
            _ = surface.picture()
            #expect(
                try #require(find(SelectNode.self, in: surface.root)).isCut == false, "\(names[longest]) at \(scale)")
        }
    }

    @Test func aLimitThatIsATokenFollowsTheSizeOfTheText() throws {
        let look = try look()
        let surface = Surface(look: look, size: CGSize(width: 600, height: 300))
        surface.show(
            Row(gap: .space0) {
                box(10, 10).smallest(width: Self.own, height: .sizeRow)
                box(10, 10).width(.fill).largest(width: Self.own)
                box(10, 10)
            })
        func widths() -> [Double] {
            surface.drawNow()
            return surface.root?.children.map { Double($0.frame.width) } ?? []
        }
        #expect(widths() == [54, 54, 10])
        #expect(surface.root?.children.first?.frame.height == 24)
        look.textScale = 1.15
        #expect(widths() == [63, 63, 10])
        #expect(surface.root?.children.first?.frame.height == 28)
        look.textScale = 1
        #expect(widths() == [54, 54, 10])
    }

    // docs/test-driver.md, `--text-scale`: a picture is compared with a design that was drawn at the size of the tokens.
    @Test func aDrivenAppTakesItsHundredPercentFromTheCommandLine() throws {
        func bar(_ more: [String]) throws -> CGRect {
            let app = try DrivenApp(["--page", "fields"] + more)
            try app.ok("wait")
            return try #require(try app.tree().first { $0.role == "AXTextField" }?.box)
        }
        let (plain, large) = (try bar([]), try bar(["--text-scale", "1.3"]))
        #expect(large.height > plain.height)
        #expect(Driver.textScale(in: ["demo", "--text-scale", "1.15"]) == 1.15)
        #expect(Driver.textScale(in: ["demo"]) == nil)
    }
}
