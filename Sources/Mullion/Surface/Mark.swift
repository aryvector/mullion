import CoreGraphics
import CoreText
import Foundation

/// One thing a painter draws, after the theme gave its colours and sizes: all that is left is a call of the
/// system's drawing. A window draws each mark as it is made; a block keeps them and draws them later, on any
/// thread, so there is one drawing code for both (spec section 12).
enum Mark {
    enum Ink {
        /// A colour as the theme keeps it for drawing.
        case kept(CGColor)
        case plain(Color)
    }

    case fill(CGRect, Ink)
    case shape(CGPath, Ink)
    /// A line along a path, square at its ends and its corners.
    case stroke(CGPath, Ink, width: Double)
    /// A picture in the box it is placed in, cut off at `clip`.
    case image(CGImage, CGRect, clip: CGRect)
    /// A laid-out line of text with its start on the baseline.
    case line(CTLine, at: CGPoint, Ink)
    /// The same, not laid out yet.
    case text(String, CTFont, at: CGPoint, Ink)
    case save
    case restore
    case clip(CGRect)
    case clipInside(CGPath)
    /// Everything of the first box but the others.
    case clipAround(CGRect, [CGRect])
    /// What follows is moved by the first two and then made larger by the last two.
    case move(Double, Double, Double, Double)
    case clear(CGRect)

    /// Stated outright, so that a window's layer, a picture's bitmap and a block's target shape text the same.
    static func prepare(_ context: CGContext) {
        context.setShouldAntialias(true)
        context.setAllowsFontSmoothing(false)
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setAllowsFontSubpixelQuantization(true)
        context.setShouldSubpixelQuantizeFonts(true)
    }

    /// The text with its face, taking its colour from where it is drawn.
    static func string(_ text: String, _ font: CTFont) -> CFAttributedString {
        // A text without a letter, digits and signs alone, reads left to right as it is written: in a window
        // that reads from the right the system would turn "1×" into "×1" and "100." into ".100" (spec section
        // 5, "a text keeps its shape"). A text with a letter takes the direction of its first letter.
        // shortcut: a wrapped line of digits alone in a paragraph of a right-to-left language reads left to
        // right too; give each line its paragraph's direction when such a language is shipped.
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font, kCTForegroundColorFromContextAttributeName: true,
            kCTParagraphStyleAttributeName: hasLetter(text) ? natural : leftToRight,
        ]
        return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) ?? NSAttributedString()
    }

    // One of each for every text: with one of its own each line held a kilobyte more, and took longer to make.
    // They are never changed, and the system reads them on any thread.
    nonisolated(unsafe) private static let natural = style(.natural)
    nonisolated(unsafe) private static let leftToRight = style(.leftToRight)

    private static func style(_ direction: CTWritingDirection) -> CTParagraphStyle {
        withUnsafePointer(to: direction) { value in
            var setting = CTParagraphStyleSetting(
                spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: value)
            return CTParagraphStyleCreate(&setting, 1)
        }
    }

    static func hasLetter(_ text: String) -> Bool { text.unicodeScalars.contains { $0.properties.isAlphabetic } }

    func draw(in context: CGContext) {
        switch self {
        case .fill(let box, let ink):
            ink.fills(context)
            context.fill(box)
        case .shape(let path, let ink):
            ink.fills(context)
            context.addPath(path)
            context.fillPath()
        case .stroke(let path, let ink, let width):
            context.saveGState()
            ink.strokes(context)
            context.setLineWidth(width)
            context.setLineCap(.square)
            context.setLineJoin(.miter)
            context.addPath(path)
            context.strokePath()
            context.restoreGState()
        case .image(let image, let placed, let clip):
            context.saveGState()
            context.clip(to: clip)
            // The box counts down from its top; a picture is drawn for a page that counts up.
            context.translateBy(x: placed.minX, y: placed.maxY)
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(origin: .zero, size: placed.size))
            context.restoreGState()
        case .line(let line, let start, let ink): Self.draw(line, at: start, ink, in: context)
        case .text(let text, let font, let start, let ink):
            Self.draw(CTLineCreateWithAttributedString(Self.string(text, font)), at: start, ink, in: context)
        case .save: context.saveGState()
        case .restore: context.restoreGState()
        case .clip(let box): context.clip(to: box)
        case .clipInside(let path):
            context.addPath(path)
            context.clip()
        case .clipAround(let bounds, let holes):
            context.addRect(bounds)
            for hole in holes { context.addRect(hole) }
            context.clip(using: .evenOdd)
        case .move(let x, let y, let wider, let taller):
            context.translateBy(x: x, y: y)
            context.scaleBy(x: wider, y: taller)
        case .clear(let box): context.clear(box)
        }
    }

    private static func draw(_ line: CTLine, at start: CGPoint, _ ink: Ink, in context: CGContext) {
        ink.fills(context)
        context.saveGState()
        // The box counts down from its top; text is shaped for a page that counts up.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = start
        CTLineDraw(line, context)
        context.restoreGState()
    }
}

extension Mark.Ink {
    // A plain colour is named by its three numbers in the system's plain RGB, which the system shows as sRGB
    // on any surface (held by the test `aColourIsSRGBAlsoWhereTheSurfaceHoldsMoreColours`).
    func fills(_ context: CGContext) {
        switch self {
        case .kept(let color): context.setFillColor(color)
        case .plain(let color):
            context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        }
    }

    func strokes(_ context: CGContext) {
        switch self {
        case .kept(let color): context.setStrokeColor(color)
        case .plain(let color):
            context.setStrokeColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        }
    }
}

/// The marks of one drawing, in the order they were made. Filled on the main thread by a painter.
@MainActor final class Tape {
    var marks: [Mark] = []
}
