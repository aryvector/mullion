import AppKit
import Testing

@testable import Mullion

/// `Part.shape(_:)`: "as wide as its room, and as tall as the shape makes it. Where there is not that much height it is as
/// tall as there is and narrower, in the middle across."
@MainActor @Suite struct Shapes {
    let look: Look

    init() throws {
        let look = try #require(Look(tokens: try TokenSet.bundled(), systemIsDark: true, systemWantsContrast: false))
        look.choose(.pinned("dark"))
        self.look = look
    }

    private final class Seen { var size = CGSize.zero }

    /// A viewer in this shape over a line of controls 20 points tall, without a gap. The boxes of the two.
    private func boxes(
        _ width: Double, _ height: Double, _ shape: Reading<CGSize>, on old: Surface? = nil,
        _ more: (any Part) -> any Part = { $0 }
    ) throws -> (surface: Surface, viewer: CGRect, controls: CGRect) {
        let surface = old ?? Surface(look: look, size: CGSize(width: width, height: height))
        if old == nil {
            surface.adopt(
                Column(gap: .space0) {
                    more(Rule().width(.fill).height(.fill).shape(shape))
                    box(60, 20)
                }.build())
        }
        surface.layoutSubtreeIfNeeded()
        let column = try #require(surface.root)
        return (surface, try #require(column.children[0].children.first).frame, column.children[1].frame)
    }

    private let wide = Value(CGSize(width: 1920, height: 1080))

    @Test func itIsAsWideAsItsRoomAndWhatStandsUnderItFollowsAtOnce() throws {
        let made = try boxes(400, 500, wide)
        #expect(made.viewer == CGRect(x: 0, y: 0, width: 400, height: 225))
        #expect(made.controls == CGRect(x: 0, y: 225, width: 60, height: 20))
        // Another shape lays the window out again.
        wide.value = CGSize(width: 1000, height: 1000)
        let square = try boxes(400, 500, wide, on: made.surface)
        #expect(square.viewer == CGRect(x: 0, y: 0, width: 400, height: 400) && square.controls.minY == 400)
    }

    @Test func withTooLittleHeightItIsNarrowerInTheMiddleAndCutsNothingBesideIt() throws {
        let made = try boxes(400, 110, wide)
        #expect(made.controls == CGRect(x: 0, y: 90, width: 60, height: 20))
        #expect(made.viewer == CGRect(x: 120, y: 0, width: 160, height: 90))
        wide.value = CGSize(width: 1080, height: 1920)
        let tall = try boxes(400, 110, wide, on: made.surface).viewer
        #expect(tall.height == 90 && abs(tall.width - 50.5) <= 0.5 && abs(tall.midX - 200) <= 0.5)
    }

    // A height that lost part of a pixel leaves no stripe beside a wide picture.
    @Test(arguments: [399.0, 400.5, 401, 633.5, 977]) func itFillsItsWidthAtEverySize(width: Double) throws {
        let film = Value(CGSize(width: 2560, height: 1080))
        let viewer = try boxes(width, 700, film).viewer
        #expect(viewer.minX == 0 && viewer.width == width)
        #expect(abs(viewer.height - width * 1080 / 2560) <= 0.5)
    }

    @Test func aLeastAndALargestHeightHoldAndNoShapeIsAllTheRoom() throws {
        let least = try boxes(400, 110, wide) { $0.smallest(height: 100) }
        #expect(least.viewer.height == 100 && least.controls.minY == 100)
        let most = try boxes(400, 500, wide) { $0.largest(height: 90) }
        #expect(most.viewer == CGRect(x: 120, y: 0, width: 160, height: 90) && most.controls.minY == 90)
        let none = try boxes(400, 500, Value(CGSize.zero))
        #expect(none.viewer == CGRect(x: 0, y: 0, width: 400, height: 480))
        // One that had no shape yet keeps the limit the app set as it gets one.
        let later = Value(CGSize.zero)
        let first = try boxes(400, 500, later) { $0.largest(height: 90) }
        later.value = CGSize(width: 16, height: 9)
        #expect(try boxes(400, 500, later, on: first.surface).viewer.height == 90)
    }

    // An area that gets another width than it was offered: the height follows the width it has.
    @Test func inAnAreaOfASplitItFollowsTheLine() throws {
        let surface = Surface(look: look, size: CGSize(width: 801, height: 600))
        surface.adopt(
            Split {
                Column {}
                Column(gap: .space0) {
                    Rule().width(.fill).height(.fill).shape(wide)
                    box(60, 20)
                }
            }.build())
        surface.layoutSubtreeIfNeeded()
        let split = try #require(surface.root as? SplitNode)
        let line = try #require(split.lines.first)
        func check() throws {
            let column = try #require(split.holders[1].children.first)
            let viewer = try #require(column.children[0].children.first).frame
            #expect(viewer.width == column.frame.width && viewer.width > 0)
            #expect(abs(viewer.height - viewer.width * 9 / 16) <= 0.5)
            #expect(abs(column.children[1].frame.minY - viewer.maxY) <= 0.5)
        }
        try check()
        let from = CGPoint(x: line.frame.midX, y: 300)
        surface.pointerDown(at: from)
        surface.pointerDragged(to: CGPoint(x: 250, y: 300))
        surface.pointerUp(at: CGPoint(x: 250, y: 300))
        surface.layoutSubtreeIfNeeded()
        try check()
    }
}
