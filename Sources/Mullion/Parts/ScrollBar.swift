import CoreGraphics

/// The bar of an area that shows a part of something longer (CONTROLS, "Scroll"): it says where the part
/// lies, and it is dragged to move it.
///
/// It shows while the area scrolls and for a moment after, while the pointer is over the area, and always
/// where the system's setting says so. It is thin to look at; its own box is the thumb's, `size.target` wide
/// and long at the least, so beside the thumb a press goes to what lies under it.
@MainActor final class ScrollBarNode: Node {
    let axis: Axis
    /// Moves the area so that this much of its content lies before what shows.
    private let move: (Double) -> Void
    private var area = CGRect.zero
    private var mirrored = false
    /// The scrolled area it is the bar of; nil for the bar of a list or a table.
    private var owner: ScrollNode? { parent as? ScrollNode }
    private var span = (view: 0.0, content: 0.0, offset: 0.0)
    /// The bar as it is drawn, on the surface. Empty while it does not show.
    private(set) var thumb = CGRect.zero
    private var pointerIsOver = false
    /// Held from a scroll until the pause after it is over.
    private var lingers: Beat?
    /// A drag of the thumb: where along the area it began, and how far the area was moved then.
    private var grabbed: (at: Double, offset: Double)?

    init(_ axis: Axis, move: @escaping (Double) -> Void) {
        self.axis = axis
        self.move = move
    }

    var shows: Bool {
        guard span.content > span.view, let look = surface?.look else { return false }
        return look.barsAlwaysShow || pointerIsOver || lingers != nil || grabbed != nil
    }

    override var paints: Bool { true }
    override var takesPointer: Bool { true }

    /// Its box for an area that shows `area.size` of `content`, moved by `offset`. Called by the area when
    /// it lays itself out.
    func fit(in area: CGRect, content: Double, offset: Double, _ pass: LayoutPass) {
        (self.area, mirrored) = (area, pass.mirrored)
        span = (area.size[axis], content, offset)
        let theme = pass.theme
        guard shows else {
            thumb = .zero
            return place(in: CGRect(origin: area.origin, size: .zero), pass)
        }
        let (inset, thin, grab) = (theme[.space1], theme[.lineFocus], theme[.sizeTarget])
        let track = max(span.view - 2 * inset, 0)
        // As long as the part that shows is of the whole, and never too short to see and to take.
        let length = min(max(track * span.view / span.content, grab), track)
        let start = inset + (track - length) * min(offset / (span.content - span.view), 1)
        // Along the far edge of the area: the trailing one, or the bottom for an area that scrolls across.
        let atStart = axis == .down && mirrored
        var (drawn, box) = (CGRect.zero, CGRect.zero)
        drawn.size[axis] = length
        drawn.size[axis.other] = thin
        box.size[axis] = max(length, min(grab, span.view))
        box.size[axis.other] = min(grab, area.size[axis.other])
        let far = area.size[axis.other]
        let along = min(max(start + length / 2 - box.size[axis] / 2, 0), span.view - box.size[axis])
        if axis == .down {
            drawn.origin = CGPoint(x: atStart ? inset : far - inset - thin, y: start)
            box.origin = CGPoint(x: atStart ? 0 : far - box.width, y: along)
        } else {
            drawn.origin = CGPoint(x: start, y: far - inset - thin)
            box.origin = CGPoint(x: along, y: far - box.height)
        }
        thumb = drawn.offsetBy(dx: area.minX, dy: area.minY)
        place(in: box.offsetBy(dx: area.minX, dy: area.minY), pass)
        changed()
    }

    /// Its own state changed: it comes or goes without a layout of the window.
    private func refit() {
        guard let surface else { return }
        let old = thumb
        // Placed alone, and the tiles settled: where nothing else draws there is no tile for it yet.
        surface.placeOver { [self] _ in
            let pass = LayoutPass(theme: surface.look.theme, scale: surface.scale, mirrored: mirrored, view: area)
            // On a layer of its own it marks nothing of the content where it stood and where it stands.
            pass.drawnWhole = owner?.isLifted == true
            fit(in: area, content: span.content, offset: span.offset, pass)
        }
        if owner?.barChanged() != true { surface.redraw(old.union(thumb)) }
    }

    /// The area was moved: the bar shows until the pause after the last move is over.
    func scrolled() {
        guard let surface, !surface.look.barsAlwaysShow else { return }
        let shown = shows
        defer { if !shown { refit() } }
        // shortcut: the pause is the time of one blink of the cursor; a token of its own when a theme wants
        // another.
        lingers = surface.beats.after(surface.look.theme[.motionBlink]) { [weak self] in
            self?.lingers = nil
            self?.refit()
        }
    }

    /// The pointer came over the area or left it.
    func areaHasPointer(_ over: Bool) {
        guard over != pointerIsOver else { return }
        pointerIsOver = over
        refit()
    }

    /// On a layer of its own it marks that layer and nothing of the content under it.
    override func changed() {
        if owner?.barChanged() != true { super.changed() }
    }

    override func draw(_ painter: Painter) {
        painter.fill(thumb.offsetBy(dx: -frame.minX, dy: -frame.minY), .edge)
    }

    /// How far along the area a point of its own box lies.
    private func along(_ point: CGPoint) -> Double {
        axis == .down ? point.y + frame.minY - area.minY : point.x + frame.minX - area.minX
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        grabbed = (along(point), span.offset)
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        guard let grabbed else { return }
        // The way the thumb can go stands for what is out of view.
        let free = span.view - 2 * (surface?.look.theme[.space1] ?? 0) - thumb.size[axis]
        guard free > 0 else { return }
        move(grabbed.offset + (along(point) - grabbed.at) * (span.content - span.view) / free)
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        grabbed = nil
        refit()
    }

    override func cancelPress() -> Bool {
        guard let grabbed else { return false }
        move(grabbed.offset)
        self.grabbed = nil
        refit()
        return true
    }
}
