import Foundation
import Testing

@testable import Mullion

// SPEC 8: "move a panel", "stack panels as tabs", "hide a panel", and "Arrangements are saved as readable
// text in the settings file, by panel id. A panel id that no longer exists is skipped; a new panel appears
// at its default place."

@Suite struct Arrangements {
    typealias Spot = Arrangement.Spot

    private func stack(_ ids: String..., share: Double = 1) -> Spot {
        Spot(share: share, tabs: ids, front: ids.first)
    }

    /// media | (stage over timeline) | inspector
    private var start: Arrangement {
        Arrangement(
            root: Spot(areas: [
                stack("media"),
                Spot(share: 3, areas: [stack("stage", share: 2), stack("timeline")], isAcross: false),
                stack("inspector"),
            ]))
    }

    /// The tree in one line: `[a | b]` side by side, `[a / b]` one over the other, `a+b` tabs.
    private func shape(_ spot: Spot?) -> String {
        guard let spot else { return "-" }
        if spot.isStack { return spot.tabs.joined(separator: "+") }
        return "[" + spot.areas.map(shape).joined(separator: spot.isAcross ? " | " : " / ") + "]"
    }

    @Test func aPanelIsMovedBesideAnotherAtAnyOfItsEdges() {
        var now = start
        #expect(shape(now.root) == "[media | [stage / timeline] | inspector]")
        now.put("inspector", at: .left, of: "media")
        #expect(shape(now.root) == "[inspector | media | [stage / timeline]]")
        // The room the panel left goes to the area beside it; where it arrives, in a split that lies the
        // same way, the two share the room the other had.
        #expect(now.root?.areas.map(\.share) == [0.5, 0.5, 4])
        now.put("inspector", at: .bottom, of: "media")
        #expect(shape(now.root) == "[[media / inspector] | [stage / timeline]]")
        #expect(now.root?.areas.map(\.share) == [1, 4])
        now.put("inspector", at: .top, of: "timeline")
        #expect(shape(now.root) == "[media | [stage / inspector / timeline]]")
        now.put("media", at: .right, of: "stage")
        #expect(shape(now.root) == "[[stage | media] / inspector / timeline]")
        // A panel is not moved beside itself, nor beside one that is not there.
        let before = now
        now.put("media", at: .left, of: "media")
        now.put("media", at: .left, of: "nothing")
        #expect(now == before)
    }

    @Test func aPanelIsMovedToAnEdgeOfTheWholeWorkspace() {
        var now = start
        now.put("timeline", at: .bottom)
        #expect(shape(now.root) == "[[media | stage | inspector] / timeline]")
        now.put("media", at: .right)
        #expect(shape(now.root) == "[[[stage | inspector] / timeline] | media]")
        now.put("media", at: .top)
        #expect(shape(now.root) == "[media / [stage | inspector] / timeline]")
    }

    @Test func aPanelIsStackedOnAnotherAsATabAndTakenOutAgain() {
        var now = start
        now.folded = ["inspector"]
        now.stack("inspector", on: "stage")
        #expect(shape(now.root) == "[media | [stage+inspector / timeline]]")
        // The tab that was dropped is in front, and a stacked panel is not folded.
        #expect(now.root?.areas[1].areas[0].inFront == "inspector" && now.folded.isEmpty)
        now.bringToFront("stage")
        #expect(now.root?.areas[1].areas[0].inFront == "stage")
        // "Drag the tab out": the stack is left by the tab, and the one beside it comes to the front.
        now.put("stage", at: .right)
        #expect(shape(now.root) == "[media | [inspector / timeline] | stage]")
        #expect(now.root?.areas[1].areas[0].inFront == "inspector")
    }

    // SPEC 8: "a new panel appears at its default place." Where a file has a place for none of them, all do.
    @Test func anArrangementWithNoPanelOfTheAppIsTheDefaultOne() {
        var own = start
        own.folded = ["media"]
        #expect(Arrangement().fitted(to: own) == own)
        #expect(Arrangement(root: stack("gone")).fitted(to: own) == own)
        #expect(Arrangement(hidden: ["stage"]).fitted(to: start) == Arrangement(root: start.root, hidden: ["stage"]))
    }

    @Test func aHiddenPanelKeepsItsPlace() {
        var now = start
        now.hidden.insert("stage")
        #expect(!now.shows("stage") && now.shows("media"))
        #expect(shape(now.root) == "[media | [stage / timeline] | inspector]")
        now.hidden = ["stage", "timeline"]
        #expect(now.root.map { !now.shows($0.areas[1]) && now.shows($0.areas[0]) } == true)
    }

    @Test func theSharesTheUserDraggedAreKeptForTheAreasThatShow() {
        var now = start
        now.hidden.insert("inspector")
        // Two areas show, of shares 1 and 3: dragged to equal lengths, they keep 4 between them.
        now.share([200, 200], at: [])
        #expect(now.root?.areas.map(\.share) == [2, 2, 1])
        now.share([100, 300], at: [1])
        #expect(now.root?.areas[1].areas.map(\.share) == [0.75, 2.25])
    }

    @Test func anArrangementIsReadableTextByPanelId() throws {
        var now = start
        now.stack("inspector", on: "media")
        now.folded = ["timeline"]
        now.hidden = ["stage"]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let text = String(decoding: try encoder.encode(now), as: UTF8.self)
        #expect(
            text
                == #"{"folded":["timeline"],"hidden":["stage"],"layout":{"across":[{"front":"inspector","tabs":["media","inspector"]},{"down":[{"share":2,"tabs":["stage"]},{"tabs":["timeline"]}],"share":4}]}}"#
        )
        let read = try #require(try read(text))
        #expect(read.arrangement == now && read.places.isEmpty)
    }

    // "A panel id that no longer exists is skipped; a new panel appears at its default place."
    @Test func aKeptArrangementIsFittedToThePanelsThatAreThere() {
        var kept = Arrangement(
            root: Spot(areas: [stack("media", "gone"), stack("timeline")], isAcross: false), folded: ["gone", "media"],
            hidden: ["gone"])
        kept = kept.fitted(to: start)
        // "stage" stood over the timeline, and "inspector" after the middle area.
        #expect(shape(kept.root) == "[media / stage / [timeline | inspector]]")
        #expect(kept.folded == ["media"] && kept.hidden.isEmpty)
        #expect(Set(kept.ids) == Set(start.ids))
        // An arrangement that has every panel is left as it is.
        #expect(start.fitted(to: start) == start)
        // A panel that floats and is no longer there floats no more; the others still do.
        let floats = Arrangement(root: start.root, floating: ["media", "gone"]).fitted(to: start)
        #expect(floats.floating == ["media"])
        // A new tab joins its stack.
        var tabs = start
        tabs.stack("inspector", on: "media")
        #expect(shape(Arrangement(root: stack("media")).fitted(to: tabs).root).hasPrefix("[media+inspector"))
    }

    // A file is never trusted (spec section 16).
    // Every file reader treats its input as hostile. The smallest length of an area and whether it folds are the
    // app's own, not the user's: a kept arrangement has them only as the app gave them to one of its areas. A file
    // cannot make an area that asks for 100,000 points and holds the window at the size of the screen. An area of the
    // app's keeps them when the user moves another panel into it.
    @Test func theSmallestLengthAndTheFoldOfAnAreaAreTheAppsAndNeverTheFiles() {
        var own = start
        own.root?.areas[0].smallest = .points(120)
        own.root?.areas[0].folds = true
        func limits(_ spot: Spot?) -> [String] {
            guard let spot else { return [] }
            var least = "-"
            if case .points(let points) = spot.smallest { least = "\(Int(points))" }
            return ["\(least) \(spot.folds)"] + spot.areas.flatMap(limits)
        }
        var kept = own
        kept.root?.areas[1].smallest = .points(100_000)
        kept.root?.areas[1].areas[0].folds = true
        kept.root?.areas[2].smallest = .points(100_000)
        kept.root?.areas[2].folds = true
        #expect(
            limits(kept.fitted(to: own).root) == ["- false", "120 true", "- false", "- false", "- false", "- false"])
        // The user put the timeline under the media, in the app's own area: read back, it is as it was kept.
        var moved = own
        moved.put("timeline", at: .bottom, of: "media")
        #expect(moved.fitted(to: own) == moved && limits(moved.root).contains("120 true"))
        // An area that was folded away by its line and may not fold has a share again.
        var gone = own
        gone.root?.areas[1].share = 0
        #expect(gone.fitted(to: own).root?.areas[1].share == 1)
        gone = own
        gone.root?.areas[0].share = 0
        #expect(gone.fitted(to: own).root?.areas[0].share == 0)
    }

    /// The arrangement the settings file holds as this text, and the places of what was left out of it.
    private func read(_ text: String) throws -> (arrangement: Arrangement?, places: String)? {
        try readKept(Data("{\"format\":1,\"workspaces\":{\"edit\":{\"now\":\(text)}}}".utf8)).map {
            ($0.kept.workspaces?["edit"]?.now, $0.places)
        }
    }

    @Test func anArrangementThatThisLibraryCouldNotHaveWrittenIsNotSound() throws {
        func isSound(_ spot: Spot) -> Bool { Arrangement(root: spot).isSound }
        #expect(isSound(Spot(tabs: ["a", "b"])))
        #expect(!isSound(Spot(tabs: ["a", "a"])) && !isSound(Spot()) && !isSound(Spot(tabs: [""])))
        #expect(!isSound(Spot(share: -1, tabs: ["a"])) && !isSound(Spot(share: .infinity, tabs: ["a"])))
        #expect(!isSound(Spot(tabs: ["a"], front: "b")) && !isSound(Spot(areas: [Spot(tabs: ["b"])], tabs: ["a"])))
        var deep = Spot(tabs: ["a"])
        for _ in 0..<20 { deep = Spot(areas: [deep]) }
        #expect(!isSound(deep))
        // No share: an area its line folded away. It comes back with its panel.
        let text = #"{"layout":{"across":[{"tabs":["a"],"share":0,"folds":true},{"tabs":["b"]}]}}"#
        var shut = try #require(try read(text)?.arrangement)
        #expect(shut.isSound && shut.isShut("a") && !shut.isShut("b"))
        shut.open("a")
        #expect(shut.root?.areas.map(\.share) == [1, 1] && !shut.isShut("a"))
    }

    // CONTROLS, "Settings file": "A value that cannot be read is left out and named, and the rest of the file is
    // used." Nil where nothing of the arrangement is left.
    @Test(arguments: [
        (#"{"tabs":["a","a"]}"#, ["a"], "workspaces.edit.now.layout.tabs[1]"), (#"{"tabs":[]}"#, nil, "workspaces"),
        (#"{"tabs":["a"],"share":-1}"#, ["a"], "workspaces.edit.now.layout.share"),
        (#"{"tabs":["a"],"front":"b"}"#, ["a"], "workspaces.edit.now.layout.front"),
        (#"{"tabs":["a"],"across":[{"tabs":["b"]}]}"#, ["b"], "workspaces.edit.now.layout.tabs"),
        (
            #"{"down":[{"tabs":["a"]}],"across":[{"tabs":["b"]}]}"#, ["a"], "workspaces.edit.now.layout.across"
        ),
        (#"{"tabs":[""]}"#, nil, "workspaces"), (#"{"tabs":7}"#, nil, "workspaces"),
        (
            String(repeating: #"{"down":["#, count: 17) + #"{"tabs":["a"]}"# + String(repeating: "]}", count: 17),
            nil, "workspaces"
        ),
    ]) func whatOfAnArrangementCannotBeReadIsLeftOutAndNamed(layout: String, ids: [String]?, places: String) throws {
        let read = try #require(try read("{\"layout\":\(layout)}"))
        #expect(read.arrangement?.ids == ids && read.places == places)
    }
}
