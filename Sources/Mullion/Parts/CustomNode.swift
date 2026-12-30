import AppKit

/// A trackpad gesture on its way through the tree, before a part made it its own input.
enum Gesture: Equatable {
    case magnify(Double, Input.Phase)
    case smart
    case swipe(Input.Swipe)
}

/// A custom part in a window (spec section 11).
@MainActor final class CustomNode: Node {
    private let part: any CustomPart
    private let follows: [Follow]
    private let movers: [Mover]
    /// Held so that the watching ends when this node is freed.
    private var watching: [Watch] = []
    /// One layer for each mover, in a layer that ends where the part ends on screen.
    private let holder = TileLayer()
    private var layers: [TileLayer] = []
    /// Where each mover stands now, inside the part.
    private var boxes: [CGRect] = []
    /// What each mover's layer was drawn for last: the mover's size, the point of it at the layer's corner, how much of it
    /// shows from there, and the scale. A layer whose four are the same is moved, not drawn again.
    private var drawn: [(size: CGSize, start: CGPoint, seen: CGSize, scale: Double)?] = []
    /// What of the part shows, on the surface.
    private var shows = CGRect.zero
    /// True while a press goes on that the part did not take: the parts around it are asked when it ends.
    private var passed = false
    private var clicks = 1
    /// What a drag takes out of the part, from the press until the button comes up.
    private var lifted: (name: String, start: CGPoint, stage: Lift)?
    private enum Lift { case pressed, dragged, calledOff }
    /// Whether the part itself takes what is over it now, and not the area it was made into (`Part.takesDrops`).
    private var takesOver = false
    /// Where on the part the pointer is, as it was told last. Nil once it was told that it left.
    private var toldAt: CGPoint?
    /// Where the button was held last: a change of the held keys is told as another move to there.
    private var heldAt: CGPoint?
    #if DEBUG
        /// How often the part and each mover drew, for the test that a mover that moves draws nothing.
        private(set) var drawCount = 0
        private(set) var moverDrawCount = 0
    #endif

    init(_ part: any CustomPart) {
        self.part = part
        follows = part.follows
        movers = part.movers
        super.init()
        // By place: a watcher that held its `Follow` would hold the reading that holds the watcher.
        watching = follows.indices.map { place in
            follows[place].watch { [weak self] in
                guard let self else { return }
                followed(follows[place])
            }
        }
        watching += movers.indices.map { place in movers[place].watch { [weak self] in self?.moved(place) } }
        holder.masksToBounds = true
        for place in movers.indices {
            let layer = TileLayer(painting: { [weak self] layer, context in
                self?.paint(place, on: layer, in: context)
            })
            layers.append(layer)
            holder.addSublayer(layer)
        }
        drawn = Array(repeating: nil, count: movers.count)
    }

    override weak var surface: Surface? {
        didSet {
            guard surface !== oldValue else { return }
            // No move of the pointer and no change of the focus comes to a part that is gone.
            if let oldValue { pointerLeft(oldValue.look.theme) }
            if oldValue?.focused === self { part.keyboardLeft() }
            guard !movers.isEmpty else { return }
            oldValue?.moving.remove(self)
            holder.removeFromSuperlayer()
            guard let surface else { return }
            surface.moving.add(self)
            // With the strips of scrolled areas, over them: what moves is content, and lies over the rest of it.
            surface.lifted.addSublayer(holder)
            moversChanged()
        }
    }

    override var paints: Bool { true }
    override var takesFocus: Bool {
        guard let theme = surface?.look.theme else { return false }
        return part.takesKeys(in: frame.size, theme)
    }
    override var takesPointer: Bool { true }

    /// Data, not look: no part is longer, in points. A timeline of four hours at a hundred points a frame is a tenth
    /// of it, and the strips a scrolled area draws it in are still counted by a whole number.
    private static let longest = 1e9

    override func ask(_ pass: LayoutPass) -> Request {
        pass.turnsOnRoom = true
        let wanted = part.size(in: CGSize(width: pass.room, height: .infinity), pass.theme)
        // Spec section 16: the app's mistake is told, and the window carries on.
        guard abs(wanted.width) <= Self.longest, abs(wanted.height) <= Self.longest else {
            Mistake.found(Words.partSizeNotANumber)
            return Request(least: .zero, wanted: .zero)
        }
        return Request(least: .zero, wanted: wanted)
    }

    /// Where a mover stands now. A box that is no number or has no end is the app's mistake: it stands nowhere.
    private func box(of place: Int) -> CGRect {
        guard let theme = surface?.look.theme else { return .zero }
        let box = movers[place].box(frame.size, theme)
        guard [box.minX, box.minY, box.width, box.height].allSatisfy(\.isFinite) else {
            Mistake.found(Words.moverBoxNotANumber)
            return .zero
        }
        return box
    }

    override func arrange(_ pass: LayoutPass) {
        ringKept = nil
        guard !movers.isEmpty else { return }
        shows = frame.intersection(pass.view)
        holder.frame = shows.isNull ? .zero : shows
        boxes = movers.indices.map(box(of:))
        for place in boxes.indices { frame(place, scale: pass.scale) }
    }

    /// Lays a mover's layer over what shows of it, and no further: a selection as wide as a timeline zoomed in
    /// has a layer as wide as the window at most. It is drawn again only when the stretch it shows is another.
    private func frame(_ place: Int, scale: Double) {
        let layer = layers[place]
        let whole = boxes[place].offsetBy(dx: frame.minX - shows.minX, dy: frame.minY - shows.minY)
        let seen = shows.isNull ? .null : whole.intersection(CGRect(origin: .zero, size: shows.size))
        layer.frame = seen.isNull ? .zero : seen
        // A layer of no size keeps nothing it drew: it is drawn again when it shows.
        guard !seen.isEmpty else {
            drawn[place] = nil
            return
        }
        let start = CGPoint(x: seen.minX - whole.minX, y: seen.minY - whole.minY)
        let now = (size: whole.size, start: start, seen: seen.size, scale: scale)
        guard drawn[place].map({ $0 != now }) ?? true else { return }
        layer.contentsScale = scale
        drawn[place] = now
        layer.setNeedsDisplay()
    }

    /// The theme changed: each mover is drawn again in its colours, also where nothing is laid out again.
    func themeChanged() {
        for place in drawn.indices { drawn[place] = nil }
        for place in boxes.indices { frame(place, scale: layers[place].contentsScale) }
    }

    private func within(_ box: CGRect) -> CGRect {
        onSurface(box).intersection(frame)
    }

    // MARK: Drawing

    override func draw(_ painter: Painter) {
        #if DEBUG
            drawCount += 1
        #endif
        part.draw(painter, in: frame.size)
        // In a picture, in a block and under a menu or a tooltip the movers are drawn with their part.
        guard surface?.moversOnLayers != true else { return }
        for (mover, box) in zip(movers, boxes) {
            painter.inside(box) { mover.draw(painter, box.size) }
        }
    }

    private func paint(_ place: Int, on layer: TileLayer, in context: CGContext) {
        guard let look = surface?.look else { return }
        #if DEBUG
            moverDrawCount += 1
        #endif
        context.clear(layer.bounds)
        guard let (size, start, _, _) = drawn[place] else { return }
        var painter = Painter(context, theme: look.theme, scale: layer.contentsScale, fonts: look.fonts)
        painter.isRightToLeft = surface?.mirrored == true
        painter.moved(by: CGPoint(x: -start.x, y: -start.y)) { movers[place].draw(painter, size) }
    }

    private func followed(_ follow: Follow) {
        ringKept = nil
        if let area = follow.area {
            if let surface { surface.redraw(within(area(frame.size, surface.look.theme)), of: self) }
            // The ring lies outside the part, where no area reaches.
            if surface?.focused === self { surface?.ringMoved() }
            // The area says what is drawn, not what the part says of itself.
            surface?.shownChanged(on: self)
        } else {
            changed()
        }
        if follow.resizes { resized() }
    }

    private func moved(_ place: Int) {
        ringKept = nil
        guard boxes.indices.contains(place) else { return }
        let (old, new) = (boxes[place], box(of: place))
        boxes[place] = new
        if movers[place].redraws {
            // Also while it is drawn with its part: its layer has the new value when it shows again.
            drawn[place] = nil
            surface?.shownChanged(on: self)
        }
        guard surface?.moversOnLayers == true else {
            surface?.redraw(within(old), of: self)
            surface?.redraw(within(new), of: self)
            return
        }
        frame(place, scale: layers[place].contentsScale)
    }

    /// A menu or a tooltip opened or closed: it is drawn on the window's layers, and a mover's layer lies over
    /// those. While one shows, the movers are drawn with their part, where they stand and nowhere else.
    // shortcut: a mover that moves under an open menu or tooltip draws its part's area again; give what lies
    // over the window layers of its own if that ever shows in a measurement.
    func moversChanged() {
        holder.isHidden = surface?.moversOnLayers != true
        for box in boxes { surface?.redraw(within(box)) }
        // What moved while they were hidden: the layers follow it.
        if !holder.isHidden { for place in boxes.indices { frame(place, scale: layers[place].contentsScale) } }
    }

    // MARK: The screen reader, and what is under a point

    /// The part and every item inside it, items of items too, in reading order.
    private var read: [(item: ReaderItem, place: Int?)] {
        func all(_ read: ReaderItem) -> [ReaderItem] { [read] + read.items.flatMap(all) }
        guard let theme = surface?.look.theme else { return [] }
        let whole = part.reader(in: frame.size, theme)
        return [(whole, nil)]
            + whole.items.enumerated().flatMap { place, item in
                [(item, place)] + item.items.flatMap(all).map { ($0, nil) }
            }
    }

    /// A screen reader wants the next item of a kind, and no other is listed on that side.
    func next(of kind: String, after place: Int?, forward: Bool, named fits: (String) -> Bool) -> Int? {
        guard let theme = surface?.look.theme else { return nil }
        return part.next(of: kind, after: place, forward: forward, named: fits, in: frame.size, theme)
    }

    var kinds: [String] { part.kinds }

    /// The box the ring goes round, for the size the part had. It is asked for with every layer that is drawn, and the
    /// part's items once after a change: of what it follows, of its place, or by an input.
    private var ringKept: (box: CGRect, size: CGSize)?

    override var items: [Item] {
        let whole = CGRect(origin: .zero, size: frame.size)
        let read = self.read
        let onItem = surface?.focused === self && read.dropFirst().contains { $0.item.focused && $0.item.box != nil }
        return read.enumerated().compactMap { number, told in
            let (read, place) = told
            if read.saysNothing { return nil }
            // What reaches past the part, as a clip of a timeline zoomed in, is told by the part of it that shows.
            let box = (read.box ?? whole).intersection(whole)
            var item = Item(read.role.item, name: read.name, value: read.value, box: box.isNull ? .zero : box)
            item.hint = read.hint
            item.isSelected = read.selected
            item.press = read.press
            item.adjust = read.adjust
            (item.actions, item.kind, item.place) = (read.actions, read.kind, place)
            item.hasFocus = surface?.focused === self && (onItem ? read.focused && read.box != nil : number == 0)
            return item
        }
    }

    override var ringBox: CGRect {
        if let ringKept, ringKept.size == frame.size { return ringKept.box }
        guard let theme = surface?.look.theme else { return super.ringBox }
        let box = part.keyBox(in: frame.size, theme) ?? super.ringBox
        ringKept = (box, frame.size)
        return box
    }

    private func pointed(at point: CGPoint?) -> ReaderItem? {
        guard let point, let theme = surface?.look.theme else { return nil }
        let items = part.reader(in: frame.size, theme).items
        guard
            let place = part.item(at: point, in: frame.size, theme)
                ?? items.lastIndex(where: { $0.box?.contains(point) == true })
        else { return nil }
        return items.indices.contains(place) ? items[place] : nil
    }

    override func told(at point: CGPoint?) -> Told? {
        guard let item = pointed(at: point), !item.hint.isEmpty else { return super.told(at: point) }
        return Told(name: item.name, key: nil, line: surface?.look.written(item.hint) ?? item.hint)
    }

    override func toldBox(at point: CGPoint?) -> CGRect {
        pointed(at: point)?.box ?? super.toldBox(at: point)
    }

    // MARK: Input

    override func pointerAt(_ point: CGPoint) {
        guard point != toldAt, let theme = surface?.look.theme else { return }
        toldAt = point
        part.pointerMoved(to: point, in: frame.size, theme)
    }

    override func pointerOver(_ over: Bool) {
        if !over, let theme = surface?.look.theme { pointerLeft(theme) }
    }

    private func pointerLeft(_ theme: Theme) {
        guard toldAt != nil else { return }
        toldAt = nil
        part.pointerMoved(to: nil, in: frame.size, theme)
    }

    private func take(_ input: Input) -> Bool {
        // Input reaches a part only from its window.
        guard let theme = surface?.look.theme else { return false }
        defer { ringKept = nil }
        return part.take(input, in: frame.size, theme)
    }

    override func focusChanged() { if let surface, surface.focused !== self { part.keyboardLeft() } }

    override func key(_ key: Key) -> Bool {
        guard take(.key(key)) else { return false }
        // The key may have moved the keyboard to another item: the ring and the screen reader follow it.
        surface?.ringMoved()
        surface?.itemsChanged()
        return true
    }

    override func pointerDown(at point: CGPoint, clicks: Int) {
        lifted = surface.flatMap { part.lifts(at: point, in: frame.size, $0.look.theme) }.map { ($0, point, .pressed) }
        self.clicks = clicks
        passed = !take(.press(at: point, clicks: clicks, held: surface?.held ?? []))
        // One that a drag may still take something out of keeps the press until the button comes up.
        if passed, lifted == nil, surface?.passPress(of: self, at: onSurface(point), clicks: clicks) == true {
            passed = false
        }
    }

    /// The held keys changed while the button is down and the pointer rests.
    func heldChanged() {
        if let heldAt { pointerDragged(to: heldAt, inside: true) }
    }

    override func pointerDragged(to point: CGPoint, inside: Bool) {
        heldAt = point
        if let lifted, let surface {
            let distance = hypot(point.x - lifted.start.x, point.y - lifted.start.y)
            switch lifted.stage {
            case .calledOff: return
            case .pressed where distance < surface.look.theme[.space2]: return
            case .pressed:
                // The press is no click any more, neither of the part nor of what holds it.
                if !passed { _ = take(.cancel) }
                passed = false
                self.lifted?.stage = .dragged
            case .dragged: break
            }
            surface.carry(.part(lifted.name), to: onSurface(point))
            return
        }
        if !passed { _ = take(.drag(to: point, held: surface?.held ?? [])) }
    }

    override func pointerUp(at point: CGPoint, inside: Bool) {
        let stage = lifted?.stage ?? .pressed
        (lifted, heldAt) = (nil, nil)
        if stage == .dragged { surface?.letGo() }
        guard stage == .pressed else { return }
        guard passed else {
            _ = take(.release(at: point))
            return
        }
        passed = false
        // "It handles the input or passes it on": a press the part had no use for is the click of what holds it.
        if inside { surface?.passClick(of: self, at: onSurface(point), clicks: clicks) }
    }

    override func cancelPress() -> Bool {
        heldAt = nil
        guard lifted?.stage == .dragged else {
            // What was only pressed is not dragged off later in the same press.
            lifted?.stage = .calledOff
            return !passed && take(.cancel)
        }
        // The part heard `.cancel` when the drag began, and hears no more of this press.
        lifted?.stage = .calledOff
        surface?.callOffCarry()
        return true
    }

    // "It handles the input or passes it on": tab moves on where the part has no use for it.
    override var keepsTab: Bool { true }

    // The things of a part lie beside each other as the parts of a window do: the tooltip of one keeps clear of that one.
    override var tipMayCoverItsOtherRows: Bool { pointed(at: surface?.tipPoint) != nil }

    // MARK: What is dragged onto it

    override func dropHint(_ drop: Drop) -> String? {
        guard let theme = surface?.look.theme else { return nil }
        let hint = part.dropHint(drop, in: frame.size, theme)
        // It took it at the last point and does not at this one, where its area does.
        if takesOver, hint == nil { part.dropLeft() }
        takesOver = hint != nil
        return hint ?? super.dropHint(drop)
    }

    override var outlinesDrop: Bool { !takesOver && super.outlinesDrop }

    override func dropLeft() {
        if takesOver { part.dropLeft() }
        takesOver = false
    }

    override func dropped(_ drop: Drop) {
        guard let theme = surface?.look.theme else { return }
        if takesOver { part.drop(drop, in: frame.size, theme) } else { super.dropped(drop) }
        takesOver = false
    }

    override func scroll(by distance: CGSize, phase: Input.Phase, momentum: Bool) -> Bool {
        take(.scroll(by: distance, phase: phase, momentum: momentum, held: surface?.held ?? []))
    }

    override func menu(at point: CGPoint, byKey: Bool) -> Bool {
        if !byKey, opensMenu { _ = take(.menu(at: point)) }
        return super.menu(at: point, byKey: byKey)
    }

    override func gesture(_ gesture: Gesture, at point: CGPoint) -> Bool {
        switch gesture {
        case .magnify(let amount, let phase): take(.magnify(by: amount, at: point, phase: phase))
        case .smart: take(.smartMagnify(at: point))
        case .swipe(let way): take(.swipe(way))
        }
    }
}

extension ReaderItem.Role {
    var item: Item.Role {
        switch self {
        case .group: .area
        case .text: .text
        case .button: .button
        case .picture: .image
        case .slider(let now, let range): .slider(now: now, in: range)
        case .layout: .layout
        case .layoutItem: .layoutItem
        }
    }
}
