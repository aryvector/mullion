import CoreGraphics

/// One stroke of an icon, in points of the icon's grid.
enum IconStroke {
    /// Straight lines from point to point.
    case line([(Double, Double)])
    /// The same, closed back to its first point.
    case shape([(Double, Double)])
    /// A circle: its middle, then how far its line is from it.
    case ring(Double, Double, Double)

    /// The same stroke turned round, left for right, on a grid of that side.
    func turned(in grid: Double) -> IconStroke {
        switch self {
        case .line(let points): .line(points.map { (grid - $0.0, $0.1) })
        case .shape(let points): .shape(points.map { (grid - $0.0, $0.1) })
        case .ring(let x, let y, let far): .ring(grid - x, y, far)
        }
    }
}

/// The strokes of Mullion's icon set (CONTROLS, "Icon"). They are drawings, written as data: each
/// number is a place on the grid, counted from the top leading corner.
enum IconShapes {
    /// The grid every icon is drawn on, in points a side. An icon is scaled from it to `size.icon`.
    static let grid = 14.0
}

extension Icon.Name {
    var strokes: [IconStroke] {
        switch self {
        case .foldArrow: [.line([(3.5, 5.5), (7, 9), (10.5, 5.5)])]
        case .foldArrowClosed: [.line([(5.5, 3.5), (9, 7), (5.5, 10.5)])]
        case .tick: [.line([(3, 7.5), (6, 10.5), (11.5, 4)])]
        case .dash: [.line([(4.5, 7), (9.5, 7)])]
        case .close: [.line([(3.5, 3.5), (10.5, 10.5)]), .line([(10.5, 3.5), (3.5, 10.5)])]
        case .minimise: [.line([(3, 10.5), (11, 10.5)])]
        // Two corners that point apart, not a square: a square of another size is stop.
        case .zoom: [.line([(7.5, 3.5), (10.5, 3.5), (10.5, 6.5)]), .line([(3.5, 7.5), (3.5, 10.5), (6.5, 10.5)])]
        case .search: [.ring(6, 6, 3.5), .line([(8.6, 8.6), (11.5, 11.5)])]
        case .clear: [.ring(7, 7, 5), .line([(5.2, 5.2), (8.8, 8.8)]), .line([(8.8, 5.2), (5.2, 8.8)])]
        case .more: [.line([(2.75, 7), (3.25, 7)]), .line([(6.75, 7), (7.25, 7)]), .line([(10.75, 7), (11.25, 7)])]
        case .add: [.line([(7, 3), (7, 11)]), .line([(3, 7), (11, 7)])]
        case .remove: [.line([(3, 7), (11, 7)])]
        case .layout:
            [
                .shape([(2.5, 3), (11.5, 3), (11.5, 11), (2.5, 11)]), .line([(6, 3), (6, 11)]),
                .line([(6, 7), (11.5, 7)]),
            ]
        case .noteMark: [.ring(7, 7, 5), .line([(7, 6.5), (7, 10)]), .line([(7, 4.1), (7, 4.3)])]
        // A warning's triangle for what is to be checked: a tick would say that all is well.
        case .warningMark:
            [.shape([(7, 2.5), (12, 11.5), (2, 11.5)]), .line([(7, 6), (7, 8.4)]), .line([(7, 9.9), (7, 10.1)])]
        case .problemMark: [.ring(7, 7, 5), .line([(5, 5), (9, 9)]), .line([(9, 5), (5, 9)])]
        case .play: [.shape([(4.5, 3), (11, 7), (4.5, 11)])]
        case .stepBack: [.line([(3.5, 3), (3.5, 11)]), .shape([(11, 3.5), (6, 7), (11, 10.5)])]
        case .stepForward: [.shape([(3, 3.5), (8, 7), (3, 10.5)]), .line([(10.5, 3), (10.5, 11)])]
        case .stop: [.shape([(4, 4), (10, 4), (10, 10), (4, 10)])]
        // A ring with a small one in it for the dot, since no icon is filled.
        case .record: [.ring(7, 7, 5), .ring(7, 7, 2)]
        case .lock:
            [
                .shape([(3.5, 6.5), (10.5, 6.5), (10.5, 11.5), (3.5, 11.5)]),
                .line([(5, 6.5), (5, 4), (6, 3), (8, 3), (9, 4), (9, 6.5)]),
            ]
        case .hide:
            [
                .shape([(2, 7), (4.5, 4.5), (9.5, 4.5), (12, 7), (9.5, 9.5), (4.5, 9.5)]), .ring(7, 7, 1.25),
                .line([(3, 11.5), (11, 2.5)]),
            ]
        case .mute:
            [
                .shape([(2.5, 5.5), (5, 5.5), (8, 3), (8, 11), (5, 8.5), (2.5, 8.5)]),
                .line([(10, 5.5), (12.5, 8.5)]), .line([(12.5, 5.5), (10, 8.5)]),
            ]
        case .folder: [.shape([(2, 4), (5.5, 4), (7, 5.5), (12, 5.5), (12, 11), (2, 11)])]
        case .file:
            [.shape([(3.5, 2), (8.5, 2), (10.5, 4), (10.5, 12), (3.5, 12)]), .line([(8.5, 2), (8.5, 4), (10.5, 4)])]
        // Two arrows that go round.
        case .loop:
            [
                .line([(2.5, 7), (2.5, 4), (11.5, 4)]), .line([(9.5, 2), (11.5, 4), (9.5, 6)]),
                .line([(11.5, 7), (11.5, 10), (2.5, 10)]), .line([(4.5, 8), (2.5, 10), (4.5, 12)]),
            ]
        case .select:
            [.shape([(3.5, 2.5), (3.5, 10.5), (5.75, 8.25), (7.5, 11.5), (8.75, 11), (7, 7.5), (10.5, 7.5)])]
        case .split:
            [
                .line([(7, 2), (7, 12)]), .line([(4, 4.75), (2, 7), (4, 9.25)]),
                .line([(10, 4.75), (12, 7), (10, 9.25)]),
            ]
        // An edge as wide as two lines, which goes both ways.
        case .roll:
            [
                .shape([(6.25, 2.5), (7.75, 2.5), (7.75, 11.5), (6.25, 11.5)]), .line([(2, 7), (4.5, 7)]),
                .line([(9.5, 7), (12, 7)]), .line([(3.75, 5.25), (2, 7), (3.75, 8.75)]),
                .line([(10.25, 5.25), (12, 7), (10.25, 8.75)]),
            ]
        // The arrow is in the piece for slip, and goes out of it for slide.
        case .slip:
            [
                .shape([(1.75, 3.25), (12.25, 3.25), (12.25, 10.75), (1.75, 10.75)]), .line([(4, 7), (10, 7)]),
                .line([(5.5, 5.5), (4, 7), (5.5, 8.5)]), .line([(8.5, 5.5), (10, 7), (8.5, 8.5)]),
            ]
        case .slide:
            [
                .shape([(5, 3.5), (9, 3.5), (9, 10.5), (5, 10.5)]), .line([(3, 5.75), (1.75, 7), (3, 8.25)]),
                .line([(11, 5.75), (12.25, 7), (11, 8.25)]),
            ]
        case .ripple:
            [.line([(3, 3), (3, 11)]), .line([(3, 7), (11, 7)]), .line([(8.75, 4.75), (11, 7), (8.75, 9.25)])]
        case .rateStretch:
            [
                .line([(2, 3.5), (2, 10.5)]), .line([(12, 3.5), (12, 10.5)]), .line([(4, 7), (10, 7)]),
                .line([(5.5, 5.5), (4, 7), (5.5, 8.5)]), .line([(8.5, 5.5), (10, 7), (8.5, 8.5)]),
            ]
        case .zoomIn:
            [
                .ring(6, 6, 3.5), .line([(8.6, 8.6), (11.5, 11.5)]), .line([(4.75, 6), (7.25, 6)]),
                .line([(6, 4.75), (6, 7.25)]),
            ]
        // An arrow that goes to an edge.
        case .trimStart:
            [.line([(11, 3), (11, 11)]), .line([(2.5, 7), (8.5, 7)]), .line([(6, 4.5), (8.5, 7), (6, 9.5)])]
        case .trimEnd: Icon.Name.trimStart.strokes.map { $0.turned(in: IconShapes.grid) }
        }
    }
}
