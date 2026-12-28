import AppKit

/// A view of the system's in a box of the layout, for content Mullion cannot draw: a video frame from the
/// graphics card (spec section 11).
///
/// ```swift
/// Hosted("program viewer", view: videoView)
///     .width(.fill)
///     .height(.fill)
/// ```
///
/// Mullion gives the view its box and keeps it in the focus order when the view takes the keyboard. What
/// Mullion draws over the box, as a menu, lies over the view. The app names it for the screen reader.
///
/// With `lifts` something is dragged out of the view, onto a part that takes it (`Dragged.part`):
///
/// ```swift
/// Hosted("source viewer", view: videoView) { _ in "source" }
/// ```
///
/// The pointer is Mullion's then: the view hears no press, no scroll and no gesture. A press that takes nothing out is one
/// on what holds the view, as a row of a list.
///
/// With `wears` the view is dressed in the theme:
///
/// ```swift
/// Hosted("script", view: script, wears: { theme in
///     script.font = theme.font(.textProse, face: .prose)
///     let ink = theme[.ink]
///     script.textColor = NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha)
/// })
/// ```
///
/// Cost: one node and the view. Mullion draws nothing in the box.
public struct Hosted: BuiltIn {
    let name: String
    let view: NSView
    let lifts: (@MainActor (CGPoint) -> String?)?
    let wears: (@MainActor (Theme) -> Void)?

    /// - Parameters:
    ///   - name: what a screen reader calls the view.
    ///   - view: the view. It asks for the size the system says fits it; give it a width and a height.
    ///   - lifts: the name of what a drag that starts at this point takes out of the view, for `Dragged.part`. Nil where
    ///     nothing is there to take. Asked at a press, with the point counted from the top left corner.
    ///   - wears: called with the theme when the view comes into a window, and again at each change of the theme, of the text
    ///     size or of "more contrast".
    public init(
        _ name: String, view: NSView, lifts: (@MainActor (CGPoint) -> String?)? = nil,
        wears: (@MainActor (Theme) -> Void)? = nil
    ) {
        self.name = name
        self.view = view
        self.lifts = lifts
        self.wears = wears
    }

    func node() -> Node { HostedNode(self) }
}

@MainActor final class HostedNode: Node {
    /// Its view lies under the window's grid, and shows through a hole in it.
    override var drawsByView: Bool { true }

    private let hosted: Hosted
    private let cut = CALayer()

    init(_ hosted: Hosted) {
        self.hosted = hosted
        super.init()
        hosted.view.setAccessibilityLabel(hosted.name)
        // A view of no kind of its own, as a plain one, is told as an area of that name, which is not turned off.
        if [nil, .unknown].contains(hosted.view.accessibilityRole()) {
            hosted.view.setAccessibilityElement(true)
            hosted.view.setAccessibilityRole(.group)
            hosted.view.setAccessibilityEnabled(true)
        }
        cut.backgroundColor = .black
    }

    override weak var surface: Surface? {
        didSet {
            guard surface !== oldValue else { return }
            oldValue?.hosting.remove(hosted.view)
            oldValue?.wearing.remove(self)
            hosted.view.removeFromSuperview()
            guard let surface else { return }
            surface.hosting.add(hosted.view)
            surface.addSubview(hosted.view)
            hosted.view.wantsLayer = true
            // Under the window's own layers: Mullion leaves a hole over the view, and what it draws there
            // later, as a menu, lies over the view.
            hosted.view.layer?.zPosition = -1
            hosted.view.layer?.mask = cut
            if hosted.wears != nil {
                surface.wearing.add(self)
                wear(surface.look.theme)
            }
        }
    }

    func wear(_ theme: Theme) { hosted.wears?(theme) }

    // MARK: What is dragged out of it

    /// What the press may take out, where it was, and whether it is on its way.
    private var lifted: (name: String, start: CGPoint, goes: Bool)?
    /// The clicks of a press that may still be one on what holds the view: it has no use for a click itself.
    private var clicks: Int?

    override var takesPointer: Bool { hosted.lifts != nil }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        lifted = hosted.lifts?(point).map { ($0, point, false) }
        self.clicks = clicks
        // Where nothing is there to take, what holds it has the whole press.
        if lifted == nil, surface?.passPress(of: self, at: onSurface(point), clicks: clicks) == true {
            self.clicks = nil
        }
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        guard let now = lifted, let surface else { return }
        let distance = hypot(point.x - now.start.x, point.y - now.start.y)
        guard now.goes || distance >= surface.look.theme[.space2] else { return }
        lifted?.goes = true
        clicks = nil
        surface.carry(.part(now.name), to: onSurface(point))
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        let (goes, clicks) = (lifted?.goes == true, clicks)
        (lifted, self.clicks) = (nil, nil)
        if goes { surface?.letGo() }
        if inside, let clicks { surface?.passClick(of: self, at: onSurface(point), clicks: clicks) }
    }

    override func cancelPress() -> Bool {
        let goes = lifted?.goes == true
        (lifted, clicks) = (nil, nil)
        if goes { surface?.callOffCarry() }
        return goes
    }

    override var paints: Bool { true }
    override var takesFocus: Bool { hosted.view.acceptsFirstResponder }
    override var hostedView: AnyObject? { hosted.view }

    override func ask(_ pass: LayoutPass) -> Request {
        let fits = hosted.view.fittingSize
        return Request(least: .zero, wanted: CGSize(width: max(fits.width, 0), height: max(fits.height, 0)))
    }

    override func arrange(_ pass: LayoutPass) {
        hosted.view.frame = frame
        // What a scrolled area cuts off of the box is cut off of the view.
        let shows = frame.intersection(pass.view)
        hosted.view.isHidden = shows.isEmpty
        // A view that is not flipped counts up from its bottom edge, and so does its layer.
        let y = hosted.view.isFlipped ? shows.minY - frame.minY : frame.maxY - shows.maxY
        cut.frame =
            shows.isEmpty ? .zero : CGRect(x: shows.minX - frame.minX, y: y, width: shows.width, height: shows.height)
    }

    override func draw(_ painter: Painter) {
        let whole = CGRect(origin: .zero, size: frame.size)
        painter.clear(whole)
        // In a picture of the window the view hands over its own frame, laid in at its box.
        if surface?.isPictured == true, let layer = hosted.view.layer {
            // Where the view is see-through, the window shows the ground of the surface under it.
            painter.fill(whole, .bg)
            painter.lay(layer, flipped: hosted.view.isFlipped, in: whole)
        }
    }

    // A click in the view gives it the keyboard by the system's own rules: the surface hears it and moves its
    // focus here.
    override func focusChanged() {
        guard let surface, let window = surface.window else { return }
        if surface.focused === self {
            window.makeFirstResponder(hosted.view)
        } else if let view = window.firstResponder as? NSView, view.isDescendant(of: hosted.view) {
            window.makeFirstResponder(surface)
        }
    }
}
