import CoreGraphics
import CoreText
import Foundation
import QuartzCore

/// The only way a part draws (spec section 11). Colours, fonts and sizes are asked from the theme by token.
///
/// ```swift
/// func draw(_ painter: Painter, in size: CGSize) {
///     painter.fill(CGRect(origin: .zero, size: size), .card)
///     painter.line(from: CGPoint(x: 0, y: 8), to: CGPoint(x: size.width, y: 8), .accent)
///     painter.text("00:12", at: CGPoint(x: 4, y: 12), .muted)
/// }
/// ```
///
/// Places are in points from the top left corner of the part's box, in a right-to-left window too: a part of the
/// app's own is not turned round, and `isRightToLeft` says the direction. A painter holds no state of its own, so
/// the same calls give the same pixels in a window, in a picture for a test and in a frame of video.
///
/// Cost: each call is one call of the system's drawing, or a few. A line of text is laid out once and kept.
@MainActor public struct Painter {
    /// The theme everything is drawn in.
    public let theme: Theme
    /// The area that needs drawing, in the part's own box: draw what touches it and leave the rest out.
    ///
    /// ```swift
    /// for (place, box) in clipBoxes.enumerated() where box.intersects(painter.area) { drawClip(place, in: box) }
    /// ```
    ///
    /// Cost: nothing.
    public internal(set) var area = CGRect.infinite
    /// True in a right-to-left window (spec section 5). A part of the app's own is not turned round: it reads
    /// this and draws as it likes.
    ///
    /// ```swift
    /// let start = painter.isRightToLeft ? size.width - 8 : 8
    /// painter.text("00:12", at: CGPoint(x: start, y: 4))
    /// ```
    ///
    /// Cost: nothing.
    public internal(set) var isRightToLeft = false
    /// Where the marks go: into the system's drawing at once, or onto a tape that a block plays later.
    private let target: Target
    /// Pixels for one point, to put lines on whole pixels.
    let scale: Double
    let fonts: FontBook
    /// The ink and weight of all text and icons from here in, whatever each asks for: inside a selected row.
    var tone: Tone?
    /// The width of the part's box where what it draws inside is turned round, left for right: a control in
    /// a right-to-left window (spec section 5). A box, a line and a path are turned about the middle of the
    /// part. A text, an icon and a picture keep their shape and change their place.
    var flip: Double?

    private enum Target {
        case context(CGContext)
        case tape(Tape)
    }

    struct Tone {
        var ink: Token<Color>
        var bold: Bool
        /// The colour of every outline that asks for more than `color.line`: behind a dialog. Nil leaves them.
        var lines: Token<Color>?
    }

    /// The scale of a picture made for a test or a readme, whatever screen the Mac has.
    static let pictureScale = 2.0

    init(_ context: CGContext, theme: Theme, scale: Double, fonts: FontBook) {
        self.target = .context(context)
        self.theme = theme
        self.scale = scale
        self.fonts = fonts
        Mark.prepare(context)
    }

    /// A painter that draws nothing now: what it is asked for is kept on the tape, for a block.
    init(onto tape: Tape, theme: Theme, scale: Double, fonts: FontBook) {
        self.target = .tape(tape)
        self.theme = theme
        self.scale = scale
        self.fonts = fonts
    }

    func put(_ mark: Mark) {
        switch target {
        case .context(let context): mark.draw(in: context)
        case .tape(let tape): tape.marks.append(mark)
        }
    }

    private func turned(_ box: CGRect) -> CGRect {
        guard let flip else { return box }
        return CGRect(x: flip - box.maxX, y: box.minY, width: box.width, height: box.height)
    }

    private func turned(_ point: CGPoint) -> CGPoint {
        guard let flip else { return point }
        return CGPoint(x: flip - point.x, y: point.y)
    }

    private func turned(_ path: CGPath) -> CGPath {
        guard let flip else { return path }
        var turn = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: flip, ty: 0)
        return path.copy(using: &turn) ?? path
    }

    /// A colour of the theme, as the theme keeps it for drawing.
    private func ink(_ color: Token<Color>) -> Mark.Ink {
        if let kept = theme.ink(color) { .kept(kept) } else { .plain(theme[color]) }
    }

    private func onPixels(_ value: Double) -> Double { (value * scale).rounded() / scale }

    /// A length of the look in whole pixels, and never thinner than one.
    private func pixels(_ width: Token<Double>) -> Double { max(onPixels(theme[width]), 1 / scale) }

    /// A filled box in a colour of the theme.
    ///
    /// ```swift
    /// painter.fill(CGRect(origin: .zero, size: size), .card)
    /// ```
    ///
    /// `rounded` gives it the corners that Mullion's own controls have in this theme: `radius`, which is 0 in the bundled
    /// themes. An outline round it takes the same.
    ///
    /// Cost: one call of the system's drawing.
    public func fill(_ box: CGRect, _ color: Token<Color>, rounded: Bool = false) {
        let corner = rounded ? corner(of: box) : 0
        put(corner > 0 ? .shape(Self.path(turned(box), corner: corner), ink(color)) : .fill(turned(box), ink(color)))
    }

    /// How far the corners of a control in this box are rounded: `radius`, and no more than makes its ends half circles. A
    /// box smaller than a control, such as a tick box, keeps the look of a box: a quarter of its side at the most.
    func corner(of box: CGRect) -> Double {
        let radius = theme[.radius]
        guard radius > 0 else { return 0 }
        let side = min(box.width, box.height)
        return max(min(radius, side / (side < theme[.sizeControl] ? 4 : 2)), 0)
    }

    /// The system stops the app at a corner of more than half a side.
    private static func path(_ box: CGRect, corner: Double) -> CGPath {
        let corner = max(min(corner, box.width / 2, box.height / 2), 0)
        return CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil)
    }

    /// Draws what `draw` draws inside the rounded corners of this box: what fills a part of a control or of a menu.
    func rounded(_ box: CGRect, _ draw: () -> Void) {
        let corner = corner(of: box)
        guard corner > 0 else { return draw() }
        saved(.clipInside(Self.path(turned(box), corner: corner)), then: draw)
    }

    /// A box in a colour given by value, for a part that shows colours as its data, such as a swatch.
    ///
    /// ```swift
    /// painter.fill(swatch, color: clip.colour)
    /// ```
    ///
    /// Cost: one call of the system's drawing.
    public func fill(_ box: CGRect, color: Color) { put(.fill(turned(box), .plain(color))) }

    /// A line along the top edge of the box, on whole pixels so that it never blurs. A line in a colour of its
    /// own is a mark, such as a link's underline, and takes the ink that all text takes.
    ///
    /// ```swift
    /// painter.rule(across: CGRect(x: 0, y: 20, width: size.width, height: 0))
    /// ```
    ///
    /// Cost: one call of the system's drawing.
    public func rule(across box: CGRect, _ color: Token<Color> = .line, width: Token<Double> = .lineThin) {
        let color = color == .line ? color : tone?.ink ?? color
        fill(CGRect(x: box.minX, y: onPixels(box.minY), width: box.width, height: pixels(width)), color)
    }

    /// An upright divider from this point down, `line.thin` wide: between two tabs.
    func upright(at x: Double, top: Double = 0, tall: Double, _ color: Token<Color> = .line) {
        fill(CGRect(x: onPixels(x), y: top, width: pixels(.lineThin), height: tall), color)
    }

    /// The outline of a box, drawn inside it.
    ///
    /// ```swift
    /// painter.outline(clipBox, .line)
    /// ```
    ///
    /// `rounded` gives it the corners that Mullion's own controls have in this theme, as ``fill(_:_:rounded:)`` does.
    ///
    /// Cost: four calls of the system's drawing, or one path where the corners are round.
    public func outline(
        _ box: CGRect, _ color: Token<Color> = .edge, width: Token<Double> = .lineThin, rounded: Bool = false
    ) {
        outline(box, color, width: width, corner: rounded ? corner(of: box) : 0)
    }

    func outline(_ box: CGRect, _ color: Token<Color>, width: Token<Double>, corner: Double) {
        let (line, box) = (pixels(width), turned(box))
        let (left, top) = (onPixels(box.minX), onPixels(box.minY))
        let (right, bottom) = (onPixels(box.maxX), onPixels(box.maxY))
        // The outline of a control that is off is the quietest there is, and stays.
        let ink = ink(color == .line ? color : tone?.lines ?? color)
        if corner > 0 {
            // The line lies inside the box: its middle is half its width in.
            let middle = CGRect(x: left, y: top, width: right - left, height: bottom - top)
                .insetBy(dx: line / 2, dy: line / 2)
            guard !middle.isNull else { return }
            return put(.stroke(Self.path(middle, corner: corner - line / 2), ink, width: line))
        }
        // Measured: four boxes filled one by one take half the time of the four handed over as a list.
        put(.fill(CGRect(x: left, y: top, width: right - left, height: line), ink))
        put(.fill(CGRect(x: left, y: bottom - line, width: right - left, height: line), ink))
        put(.fill(CGRect(x: left, y: top + line, width: line, height: bottom - top - 2 * line), ink))
        put(.fill(CGRect(x: right - line, y: top + line, width: line, height: bottom - top - 2 * line), ink))
    }

    /// A dashed outline, for an area that is empty (CONTROLS, "Empty state"): dashes of `space.3` with as
    /// much between them, from each corner along its edges.
    package func dashes(_ box: CGRect, _ color: Token<Color> = .edge) {
        // A theme file may make a box of any length: a side has 5,000 dashes at the most, more than a window shows.
        let line = pixels(.lineThin)
        let dash = max(onPixels(3 * theme[.lineThin]), 1 / scale, max(box.width, box.height) / 10_000)
        let (left, top) = (onPixels(box.minX), onPixels(box.minY))
        let (right, bottom) = (onPixels(box.maxX), onPixels(box.maxY))
        let ink = ink(color)
        for x in stride(from: left, to: right, by: 2 * dash) {
            let wide = min(dash, right - x)
            put(.fill(CGRect(x: x, y: top, width: wide, height: line), ink))
            put(.fill(CGRect(x: x, y: bottom - line, width: wide, height: line), ink))
        }
        for y in stride(from: top, to: bottom, by: 2 * dash) {
            let tall = min(dash, bottom - y)
            put(.fill(CGRect(x: left, y: y, width: line, height: tall), ink))
            put(.fill(CGRect(x: right - line, y: y, width: line, height: tall), ink))
        }
    }

    /// A straight line from one point to another, square at its ends.
    ///
    /// ```swift
    /// painter.line(from: CGPoint(x: 0, y: 8), to: CGPoint(x: size.width, y: 8), .accent)
    /// ```
    ///
    /// Cost: one path, stroked once.
    public func line(
        from start: CGPoint, to end: CGPoint, _ color: Token<Color> = .ink, width: Token<Double> = .lineThin
    ) {
        let path = CGMutablePath()
        path.move(to: turned(start))
        path.addLine(to: turned(end))
        put(.stroke(path, ink(tone?.ink ?? color), width: pixels(width)))
    }

    /// A path: filled in one colour, drawn along in another, or both. In a selected row it takes the ink that all text
    /// takes there.
    ///
    /// ```swift
    /// painter.path(CGPath(ellipseIn: keyframeBox, transform: nil), fill: .accent, line: .edge)
    /// ```
    ///
    /// Cost: one call of the system's drawing for the fill and one for the line.
    public func path(
        _ path: CGPath, fill: Token<Color>? = nil, line: Token<Color>? = nil, width: Token<Double> = .lineThin
    ) {
        let path = turned(path)
        if let fill { put(.shape(path, ink(tone?.ink ?? fill))) }
        if let line { put(.stroke(path, ink(tone?.ink ?? line), width: pixels(width))) }
    }

    /// Draws what `draw` draws only inside the box.
    ///
    /// ```swift
    /// painter.clipped(to: clipBox) { painter.text(clip.name, at: CGPoint(x: clipBox.minX + 4, y: 4)) }
    /// ```
    ///
    /// Cost: a save and a restore of the drawing state around what it draws.
    public func clipped(to box: CGRect, _ draw: () -> Void) {
        saved(.clip(turned(box)), then: draw)
    }

    /// Draws what `draw` draws moved by `offset`, and then `scale` times as large from there.
    ///
    /// ```swift
    /// painter.moved(by: CGPoint(x: 0, y: -scrolled), scale: zoom) { drawWaveform(painter) }
    /// ```
    ///
    /// Cost: a save and a restore of the drawing state around what it draws.
    public func moved(by offset: CGPoint, scale: Double = 1, _ draw: () -> Void) {
        // Turned round, what is drawn inside is turned about the part's middle and not about the moved corner.
        saved(.move(flip.map { $0 * (1 - scale) - offset.x } ?? offset.x, offset.y, scale, scale), then: draw)
    }

    /// The same, for the library's own parts: mirrored top to bottom about a line across.
    func flipped(about y: Double, _ draw: () -> Void) {
        saved(.move(0, y + y, 1, -1), then: draw)
    }

    /// Everything but the holes, inside `bounds`: what follows is not drawn where a hole is.
    func clipped(to bounds: CGRect, around holes: [CGRect], _ draw: () -> Void) {
        saved(.clipAround(bounds, holes), then: draw)
    }

    /// Draws between a save and a restore of the drawing state, after these marks.
    private func saved(_ marks: Mark..., then draw: () -> Void) {
        put(.save)
        for mark in marks { put(mark) }
        draw()
        put(.restore)
    }

    /// One part of the tree: inside its box, counted from the box's corner.
    func inside(_ box: CGRect, _ draw: () -> Void) {
        saved(.clip(box), .move(box.minX, box.minY, 1, 1), then: draw)
    }

    /// Takes away what was drawn in the box, so that what lies under the window's layers shows: a hosted view.
    func clear(_ box: CGRect) { put(.clear(box)) }

    /// What a layer of the system's shows, laid in at the box: a hosted view's own frame in a picture of the
    /// window (spec section 23, `shot`). A block, drawn later and on any thread, holds none.
    func lay(_ layer: CALayer, flipped: Bool, in box: CGRect) {
        guard case .context(let context) = target else { return }
        let box = turned(box)
        context.saveGState()
        context.clip(to: box)
        context.translateBy(x: box.minX, y: box.minY)
        // A layer of a view that is not flipped counts up from its bottom edge.
        if !flipped {
            context.translateBy(x: 0, y: box.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        context.restoreGState()
    }

    /// The strokes of an icon, scaled from its grid into the box: one line of `line.icon`, square at its ends
    /// and its corners, nothing filled (CONTROLS, "Icon").
    func stroke(_ strokes: [IconStroke], grid: Double, in box: CGRect, _ color: Token<Color>) {
        let path = CGMutablePath()
        let box = turned(box)
        let fit = CGAffineTransform(translationX: box.minX, y: box.minY)
            .scaledBy(x: box.width / grid, y: box.height / grid)
        for stroke in strokes {
            switch stroke {
            case .line(let points), .shape(let points):
                path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }, transform: fit)
                if case .shape = stroke { path.closeSubpath() }
            case .ring(let x, let y, let far):
                path.addEllipse(
                    in: CGRect(x: x - far, y: y - far, width: far + far, height: far + far), transform: fit)
            }
        }
        put(.stroke(path, .plain(theme[tone?.ink ?? color]), width: theme[.lineIcon]))
    }

    /// A picture in a box: whole inside it, covering it, pulled to it, or one point for each of its `own` pixels (CONTROLS,
    /// "Picture"). Nothing is drawn outside the box.
    func picture(_ image: CGImage, size own: CGSize, in box: CGRect, fit: Picture.Fit) {
        guard own.width > 0, own.height > 0, !box.isEmpty else { return }
        let box = turned(box)
        var scale = 1.0
        switch fit {
        case .fit: scale = min(box.width / own.width, box.height / own.height)
        case .fill: scale = max(box.width / own.width, box.height / own.height)
        case .stretch: return put(.image(image, box, clip: box))
        case .trueSize: break
        }
        let size = CGSize(width: own.width * scale, height: own.height * scale)
        let placed = CGRect(
            x: onPixels(box.midX - size.width / 2), y: onPixels(box.midY - size.height / 2), width: size.width,
            height: size.height)
        put(.image(image, placed, clip: box))
    }

    /// A picture in a box: whole inside it, covering it, pulled to it, or at its true size. Nothing is drawn outside the box.
    ///
    /// ```swift
    /// painter.picture(thumbnail, in: CGRect(x: 0, y: 0, width: 64, height: 36), fit: .fill)
    /// ```
    ///
    /// Cost: one call of the system's drawing; the picture is not copied.
    public func picture(_ image: CGImage, in box: CGRect, fit: Picture.Fit = .fit) {
        picture(image, size: CGSize(width: image.width, height: image.height), in: box, fit: fit)
    }

    /// One line of text. `corner` is the top left corner of its line box, which is `lineHeight(size)` tall.
    ///
    /// ```swift
    /// painter.text("00:12", at: CGPoint(x: 4, y: 12), .muted)
    /// ```
    ///
    /// Cost: a line of text is laid out once and kept; drawing it again is one call of the system's drawing.
    public func text(
        _ text: String, at corner: CGPoint, size: Token<Double> = .textBody, _ color: Token<Color> = .ink,
        face: Text.Face = .mono, bold: Bool = false
    ) {
        self.text(text, at: corner, size: size, color, face: face, bold: bold, italic: false)
    }

    /// One line of text, slanted where `italic`: a placeholder's second sign beside its colour (spec section 13).
    func text(
        _ text: String, at corner: CGPoint, size: Token<Double> = .textBody, _ color: Token<Color> = .ink,
        face: Text.Face = .mono, bold: Bool = false, italic: Bool
    ) {
        let (family, points, bold) = (theme[face.family], theme[size], bold || tone?.bold == true)
        let ink = ink(tone?.ink ?? color)
        var corner = corner
        if let flip { corner.x = flip - corner.x - width(of: text, size: size, face: face, bold: bold) }
        // A tape is played on another thread, and a laid-out line is not for sharing between threads: the
        // tape takes the text and its face, and the line is laid out where it is drawn.
        if case .tape = target {
            let font = fonts.face(
                family: family, size: points, bold: bold, italic: italic, evenDigits: face.isData)
            let baseline = Self.baseline(of: font, inLineAt: corner.y, tall: lineHeight(size), scale: scale)
            return put(.text(text, font, at: CGPoint(x: onPixels(corner.x), y: baseline), ink))
        }
        let (line, font) = fonts.line(
            text, family: family, size: points, bold: bold, italic: italic, evenDigits: face.isData)
        let baseline = Self.baseline(of: font, inLineAt: corner.y, tall: lineHeight(size), scale: scale)
        put(.line(line, at: CGPoint(x: onPixels(corner.x), y: baseline), ink))
    }

    /// Where the baseline of a line of text lies, on a whole pixel: the face's own height stands in the middle
    /// of the line box that starts at `top`.
    static func baseline(of font: CTFont, inLineAt top: Double, tall: Double, scale: Double) -> Double {
        let (ascent, descent) = (CTFontGetAscent(font), CTFontGetDescent(font))
        return ((top + (tall - (ascent + descent)) / 2 + ascent) * scale).rounded() / scale
    }

    /// How tall a line of text of that size is.
    ///
    /// ```swift
    /// let second = CGPoint(x: 4, y: 4 + painter.lineHeight())
    /// ```
    ///
    /// Cost: one lookup in the theme.
    public func lineHeight(_ size: Token<Double> = .textBody) -> Double {
        theme.lineHeight(size)
    }

    /// How wide the text will be drawn, to place what follows it.
    ///
    /// ```swift
    /// let after = 4 + painter.width(of: clip.name) + painter.theme[.space2]
    /// ```
    ///
    /// Cost: the line is laid out once and kept.
    public func width(
        of text: String, size: Token<Double> = .textBody, face: Text.Face = .mono, bold: Bool = false
    ) -> Double {
        width(of: text, size: size, face: face, bold: bold, kept: true)
    }

    /// Where the cursor stands before the character at `index` of a line of text, from the line's leading corner, in
    /// whole points. A space at the end of a text that is read from the right hangs out before the corner; the cursor
    /// stays at it, as in the system's text view.
    func place(of index: Int, in text: String) -> Double {
        let line = fonts.line(text, family: theme[.fontMono], size: theme[.textBody], bold: false).line
        return max(CTLineGetOffsetForStringIndex(line, index, nil), 0).rounded(.up)
    }

    /// `kept: false` is for a text that is only tried for its width and not drawn.
    fileprivate func width(
        of text: String, size: Token<Double>, face: Text.Face = .mono, bold: Bool = false, kept: Bool
    ) -> Double {
        fonts.width(
            of: text, family: theme[face.family], size: theme[size], bold: bold, evenDigits: face.isData, kept: kept)
    }

    /// The text, or as much of it as fits in `width` with "…" at its end (spec section 10). No try of the
    /// search is kept: the line that is drawn is.
    ///
    /// ```swift
    /// painter.text(painter.fitted(clip.name, to: clipBox.width - 8), at: CGPoint(x: clipBox.minX + 4, y: 4))
    /// ```
    ///
    /// Cost: a search by halves, a few measures of the text's width, none of them kept.
    public func fitted(_ text: String, to width: Double, size: Token<Double> = .textBody) -> String {
        TextNode.fitted(text, to: width, .end) { self.width(of: $0, size: size, kept: false) }
    }
}

/// A text cut to a width, for a part that cuts where it draws. The cut is searched for once and kept until
/// the text, its size or the width changes (spec section 15, "Text is laid out once").
@MainActor struct FittedText {
    private var last: (text: String, width: Double, size: Double, shown: String)?

    mutating func callAsFunction(
        _ text: String, to width: Double, size: Token<Double> = .textBody, _ painter: Painter
    ) -> String {
        self(text, to: width, size: painter.theme[size]) { painter.width(of: $0, size: size, kept: false) }
    }

    /// How many letters could show in a row this wide: none is narrower than an eighth of the face's size. Held to a
    /// number of letters no row shows, as a theme file may give a text any size above nought.
    static func mostLetters(in width: Double, size: Double) -> Int { Int(min(max(1, 8 * width / size), 10_000)) }

    /// The same cut where nothing is drawn, for a part that is asked what it cut.
    mutating func callAsFunction(
        _ text: String, to width: Double, size: Double, measure: (String) -> Double
    ) -> String {
        if let last, last.text == text, last.width == width, last.size == size { return last.shown }
        // Only what can show is measured: the text of a field may be a million letters long.
        let start = text.prefix(Self.mostLetters(in: width, size: size))
        let shown = TextNode.fitted(
            start.endIndex < text.endIndex ? start + Words.cutMark : text, to: width, .end, measure: measure)
        last = (text, width, size, shown)
        return shown
    }
}
