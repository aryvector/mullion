import Foundation
import Testing

// The demo's page of an app's own part (SPEC 11, 12 and 13), worked through the test driver, the screen reader's tree
// and the keys.
@Suite struct DemoOwnPage {
    private func clips(_ tree: [TreeLine]) -> [TreeLine] {
        let names = ["boat scene", "intro take 3", "spring path"]
        return tree.filter { $0.role == "AXButton" && names.contains($0.name) }
    }

    // The driver's doc gives `expanded` or `collapsed` to "a group or a menu button of Mullion's" that folds; a part
    // an app draws itself folds nothing, and is told neither. A panel still is.
    @Test func anAppsOwnPartIsToldNeitherOpenNorFolded() throws {
        let own = try DrivenApp(["--page", "own", "--still"])
        let strip = try #require(try own.tree().first { $0.name == "Clips" })
        #expect(strip.role == "AXGroup")
        #expect(strip.states.isDisjoint(with: ["expanded", "collapsed"]), "\(strip.states)")
        let panels = try DrivenApp(["--page", "panels", "--still"])
        #expect(try panels.tree().contains { $0.role == "AXGroup" && $0.states.contains("expanded") })
    }

    // SPEC 11: "The app names it for the screen reader." A plain view of the system's is told as an area of that
    // name, which is not turned off.
    @Test func aHostedPlainViewIsAnAreaWithItsNameThatIsNotOff() throws {
        let app = try DrivenApp(["--page", "own", "--still"])
        let view = try #require(try app.tree().first { $0.name == "A plain view" })
        #expect(view.role == "AXGroup")
        #expect(!view.states.contains("off"))
    }

    // SPEC 13: "Never the only sign … a selected row changes weight", and the screen reader is told the chosen clip.
    // SPEC 11: each item "can be reached and changed from the keyboard"; SPEC 13: "Space or return acts". The arrows
    // move the keyboard from clip to clip, space or return chooses the clip it is on, and the line under the strip
    // says so.
    @Test func theArrowsReachAClipAndSpaceOrReturnChoosesIt() throws {
        let app = try DrivenApp(["--page", "own", "--still"])
        #expect(try clips(app.tree()).filter { $0.states.contains("selected") }.map(\.name) == ["boat scene"])
        try app.ok("key tab")
        try app.ok("key →")
        var shown = try clips(app.tree())
        #expect(shown.filter { $0.states.contains("focused") }.map(\.name) == ["intro take 3"])
        #expect(shown.filter { $0.states.contains("selected") }.map(\.name) == ["boat scene"])
        try app.ok("key space")
        shown = try clips(app.tree())
        #expect(shown.filter { $0.states.contains("selected") }.map(\.name) == ["intro take 3"])
        #expect(try app.tree().contains { $0.role == "AXStaticText" && $0.name == "The keys chose intro take 3." })
        try app.ok("key →")
        try app.ok("key return")
        #expect(try clips(app.tree()).filter { $0.states.contains("selected") }.map(\.name) == ["spring path"])
    }

    // The driver's doc: "the box `tree` gives for a part is the place to click it". After a pinch the clips reach
    // past the part: what the tree gives of each is the part of it that shows.
    @Test func afterAPinchEachClipsBoxLiesInsideThePart() throws {
        let app = try DrivenApp(["--page", "own", "--still"])
        try app.ok("gesture magnify 0.5 400 100")
        let tree = try app.tree()
        let strip = try #require(tree.first { $0.name == "Clips" }?.box)
        let boxes = clips(tree).compactMap(\.box)
        #expect(!boxes.isEmpty)
        for box in boxes { #expect(strip.contains(box), "\(box) of \(strip)") }
    }

    // SPEC 12: "Its own theme and scale. A light card in a dark app; sharp text at 4K." The card is drawn at scale 2
    // and shown at its size in points, one pixel of it for each pixel of a shot.
    @Test func theCardIsShownAtItsSizeInPoints() throws {
        let app = try DrivenApp(["--page", "own", "--still"])
        let card = try #require(try app.tree().first { $0.name == "A card drawn as a block" }?.box)
        #expect(card.width == 320, "\(card)")
    }
}
