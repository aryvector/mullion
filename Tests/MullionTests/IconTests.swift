import AppKit
import Testing

@testable import Mullion

// CONTROLS, "Icon": "`size.icon`, one stroke of `line.icon`, square line ends, no fill. One set, one weight. …
// Stroke paths written in Swift on a 14-point grid. No SF Symbols, no picture files, no SVG reading."
// An icon is coloured by the theme, and every icon has a name that tooltips and VoiceOver use.

@MainActor @Suite struct Icons {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private func bytes(_ color: Token<Color>, in look: Look) -> [UInt8] {
        let color = look.theme[color]
        return [color.red, color.green, color.blue, color.alpha].map { UInt8(($0 * 255).rounded()) }
    }

    /// The icon alone on a surface of its own size, as a picture.
    private func picture(_ icon: Icon, in look: Look) throws -> Picture {
        let side = look.theme[.sizeIcon]
        let surface = Surface(look: look, size: CGSize(width: side, height: side))
        surface.show(icon)
        let image = try #require(surface.picture())
        return try #require(Picture(image))
    }

    private func count(_ picture: Picture, of colour: [UInt8]) -> Int {
        (0..<picture.height).reduce(0) { sum, y in
            sum + (0..<picture.width).filter { picture.pixel($0, y) == colour }.count
        }
    }

    @Test func theSetHasEveryIconTheSpecNames() {
        let named = [
            "foldArrow", "foldArrowClosed", "tick", "dash", "close", "minimise", "zoom", "search", "clear", "more",
            "add", "remove", "layout", "noteMark", "warningMark", "problemMark", "play", "stepBack", "stepForward",
            "stop",
            "record", "lock", "hide", "mute", "folder", "file", "loop", "select", "split", "roll", "slip", "slide",
            "ripple", "rateStretch", "zoomIn", "trimStart", "trimEnd",
        ]
        #expect(Icon.Name.allCases.map { "\($0)" } == named)
    }

    @Test func everyIconIsDrawnInItsRankInsideItsBoxAndNoTwoAreAlike() throws {
        let (ink, ground) = (bytes(.ink, in: look), bytes(.bg, in: look))
        var seen: [[UInt8]: Icon.Name] = [:]
        for name in Icon.Name.allCases {
            let picture = try picture(Icon(name), in: look)
            #expect(picture.width == 28 && picture.height == 28, "\(name)")
            #expect(count(picture, of: ink) >= 8, "\(name) draws nothing in the ink colour")
            // Nothing is cut off: the outermost pixels are the ground.
            let edge =
                (0..<28).flatMap {
                    [picture.pixel($0, 0), picture.pixel($0, 27), picture.pixel(0, $0), picture.pixel(27, $0)]
                }
            #expect(edge.allSatisfy { $0 == ground }, "\(name) touches the edge of its box")
            if let twin = seen[picture.bytes] { Issue.record("\(name) and \(twin) are drawn alike") }
            seen[picture.bytes] = name
        }
    }

    @Test func anIconTakesTheColourOfItsRank() throws {
        let picture = try picture(Icon(.search, rank: .accent), in: look)
        #expect(count(picture, of: bytes(.accent, in: look)) >= 8)
        #expect(count(picture, of: bytes(.ink, in: look)) == 0)
    }

    // "One weight": the stroke is `line.icon`, so a theme that makes it heavier makes every icon heavier.
    @Test func theStrokeIsTheThemesIconLine() throws {
        let file = #"{ "format": 1, "name": "heavy", "parent": "dark", "base": { "line.icon": 2.5 } }"#
        let heavy = try #require(
            Look(
                tokens: try TokenSet.bundled().adding(theme: Data(file.utf8)), systemIsDark: true,
                systemWantsContrast: false))
        heavy.choose(.pinned("heavy"))
        let thin = count(try picture(Icon(.add), in: look), of: bytes(.ink, in: look))
        let thick = count(try picture(Icon(.add), in: heavy), of: bytes(.ink, in: heavy))
        #expect(thick > thin + thin / 2)
    }

    // "Spoken: nothing when it sits beside its name. A name of its own when it stands alone."
    @Test func anIconIsSpokenOnlyWhenItHasANameOfItsOwn() {
        let surface = Surface(look: look, size: CGSize(width: 100, height: 40))
        let root = Row {
            Icon(.folder)
            Icon(.search, name: "Search")
        }.build()
        surface.adopt(root)
        surface.layoutSubtreeIfNeeded()
        #expect(root.children[0].items.isEmpty)
        let spoken = root.children[1].items
        #expect(spoken.map(\.name) == ["Search"])
        guard case .image = spoken.first?.role else {
            Issue.record("an icon with a name is not told as a picture")
            return
        }
        #expect(root.children.map(\.frame.size) == [CGSize(width: 14, height: 14), CGSize(width: 14, height: 14)])
    }

    // "One stroke of `line.icon`, square line ends, no fill."
    @Test func aLineEndsSquareAndNoIconIsFilled() throws {
        let ground = bytes(.bg, in: look)
        let dash = try picture(Icon(.dash), in: look)
        func rows(_ x: Int) -> Int { (0..<28).count { dash.pixel(x, $0) != ground } }
        let columns = (0..<28).filter { rows($0) > 0 }
        // The dash runs from 4.5 to 9.5 of the 14 points. A square end reaches half the stroke past each.
        let reach = look.theme[.lineIcon] / 2
        let (first, last) = (try #require(columns.first), try #require(columns.last))
        #expect(first == Int((4.5 - reach) * 2) && last == Int(((9.5 + reach) * 2).rounded(.up)) - 1)
        // Its last column is as tall as its middle: a round end would be lower there.
        #expect(rows(first) == rows(14) && rows(last) == rows(14))
        // A shape is its outline alone: the middle of a closed one is the ground.
        for name in [Icon.Name.zoom, .stop, .record, .folder, .file] {
            let drawn = try picture(Icon(name), in: look)
            #expect(drawn.pixel(14, 15) == ground, "\(name) is filled")
        }
    }
}
