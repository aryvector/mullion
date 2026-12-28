import AppKit

/// The layers of one scrolled area (CONTROLS, "Scroll", Cost: "scrolling moves what is drawn already; only
/// newly shown strips are drawn").
///
/// The content is drawn in strips across the area, each on a layer of its own, and all of them on one layer
/// that moves with the scroll. A strip is made when it comes into view and given up when it has left: what
/// they hold is limited by the size of the area, whatever the length of the content. The bar lies over them
/// on a layer that stays. The layers lie over the window's grid, so what the window draws over its parts, a
/// menu or a tooltip, cannot lie over them: while one shows, the area is drawn with the window, as before.
///
/// The grid keeps no layer for what the strips draw, only for what the parts around the area draw under it.
/// Measured on the demo's layout page at 1400 by 880 points, a debug build, the median of five fresh apps:
/// 44.77 MB at rest before the strips and 45.24 MB after its area scrolled; with the strips over the grid's
/// own layers 51.30 MB and 51.95 MB; with those layers given up 45.42 MB and 45.88 MB.
@MainActor final class Strips {
    /// Data, not look: how long a strip is along the way the area scrolls, in points.
    static let long = 128.0

    /// How a surface keeps the strips of its areas: they end with their area.
    struct Kept {
        weak var strips: Strips?
    }

    private let axis: Axis
    private weak var surface: Surface?
    private weak var scroll: ScrollNode?
    private let holder = TileLayer()
    private let moved = TileLayer()
    private lazy var barLayer = TileLayer(painting: { [weak self] layer, context in
        self?.drew(layer)
        self?.paintBar(in: context)
    })
    private var tiles: [Int: TileLayer] = [:]
    /// What shows of the area, and where its content and its bar lie, on the surface.
    private var view = CGRect.zero
    private var content = CGRect.zero
    private var bar = CGRect.zero
    /// The strips whose part past the view may be out of date: something changed there since it was drawn.
    /// A scroll that brings that part in draws them again.
    private var staleBeyond: Set<Int> = []

    init(_ scroll: ScrollNode, on surface: Surface) {
        (self.scroll, self.surface, axis) = (scroll, surface, scroll.axis)
        holder.masksToBounds = true
        holder.isHidden = surface.liesOver(view)
        holder.addSublayer(moved)
        holder.addSublayer(barLayer)
        surface.lift(self, on: holder)
    }

    isolated deinit {
        holder.removeFromSuperlayer()
        #if DEBUG
            if isWaiting { surface?.stripsWaiting -= 1 }
        #endif
    }

    /// True while the content shows on these layers, and not on the window's grid.
    var isShown: Bool { !holder.isHidden }

    /// True when the box lies inside what these layers show: the window's grid draws nothing of it.
    func takes(_ box: CGRect) -> Bool { isShown && view.contains(box) }

    #if DEBUG
        var count: Int { tiles.count }
        /// The layers asked to draw that have not drawn yet, for the time of the first frame.
        private var waiting: Set<ObjectIdentifier> = []
        /// True while a layer that shows has not drawn what it was asked to. The surface counts such strips,
        /// so that a layer drawn need not ask every scrolled area of the window.
        private var isWaiting: Bool { !holder.isHidden && !waiting.isEmpty }

        private func counted(_ change: () -> Void) {
            let was = isWaiting
            change()
            if was != isWaiting { surface?.stripsWaiting += isWaiting ? 1 : -1 }
        }
    #endif

    /// Asks a layer to draw, all of it or a box of it.
    private func mark(_ layer: CALayer, _ box: CGRect? = nil) {
        guard surface?.mayDraw() != false else { return }
        #if DEBUG
            counted { waiting.insert(ObjectIdentifier(layer)) }
        #endif
        if let box { layer.setNeedsDisplay(box) } else { layer.setNeedsDisplay() }
    }

    private func drew(_ layer: CALayer) {
        #if DEBUG
            counted { waiting.remove(ObjectIdentifier(layer)) }
        #endif
    }

    /// Puts the layers where the area, its content and its bar are now, makes the strips that came into view
    /// and gives up those that left it.
    func settle(view: CGRect, content: CGRect, bar: CGRect, scale: Double) {
        let scrolled = view.offsetBy(dx: -content.minX, dy: -content.minY) != seen
        (self.view, self.content, self.bar) = (view, content, bar)
        holder.frame = view
        moved.frame = content.offsetBy(dx: -view.minX, dy: -view.minY)
        barLayer.contentsScale = scale
        barChanged(bar)
        let shown = view.intersection(content)
        var wanted = 0..<0
        if !shown.isEmpty {
            let from = axis == .down ? shown.minY - content.minY : shown.minX - content.minX
            wanted = Int(from / Self.long)..<Int(((from + shown.size[axis]) / Self.long).rounded(.up))
        }
        for (index, tile) in tiles where !wanted.contains(index) {
            staleBeyond.remove(index)
            tile.removeFromSuperlayer()
            drew(tile)
            tiles[index] = nil
        }
        for index in wanted {
            let start = Double(index) * Self.long
            let along = min(Self.long, content.size[axis] - start)
            let frame =
                axis == .down
                ? CGRect(x: 0, y: start, width: content.width, height: along)
                : CGRect(x: start, y: 0, width: along, height: content.height)
            fit(tiles[index] ?? makeTile(index), in: frame, scale)
        }
        guard scrolled else { return }
        // The ring of a part beside the area stays where it is while the strips move under it.
        if let ring = surface?.ringDrawn, ring.intersects(view), let scroll, surface?.focused?.isInside(scroll) != true
        {
            return redrawAll()
        }
        for index in staleBeyond { tiles[index].map { mark($0) } }
        staleBeyond = []
    }

    /// What shows of the content, in its own points.
    private var seen: CGRect { view.offsetBy(dx: -content.minX, dy: -content.minY) }

    /// The bar moved or looks another way: its layer follows it and draws it again, and nothing else does.
    func barChanged(_ bar: CGRect) {
        self.bar = bar
        let over = bar.intersection(view)
        let frame = over.isEmpty ? .zero : over.offsetBy(dx: -view.minX, dy: -view.minY)
        if barLayer.frame != frame { barLayer.frame = frame }
        // A layer of no size is never drawn.
        if frame.isEmpty { drew(barLayer) } else { mark(barLayer) }
    }

    private func fit(_ layer: TileLayer, in frame: CGRect, _ scale: Double) {
        guard layer.frame != frame || layer.contentsScale != scale else { return }
        layer.contentsScale = scale
        layer.frame = frame
        mark(layer)
    }

    private func makeTile(_ index: Int) -> TileLayer {
        let tile = TileLayer(painting: { [weak self] tile, context in
            guard let self else { return }
            drew(tile)
            guard let scroll, let part = scroll.children.first else { return }
            let corner = CGPoint(x: content.minX + tile.frame.minX, y: content.minY + tile.frame.minY)
            surface?.paint([part], under: scroll.toneAround, at: corner, scale: tile.contentsScale, in: context)
        })
        tiles[index] = tile
        moved.addSublayer(tile)
        return tile
    }

    private func paintBar(in context: CGContext) {
        guard let scroll, let surface else { return }
        let corner = CGPoint(x: view.minX + barLayer.frame.minX, y: view.minY + barLayer.frame.minY)
        surface.paint([scroll.bar], under: nil, at: corner, scale: barLayer.contentsScale, in: context)
    }

    /// "This area of the surface changed": the strips and the bar under it draw that area again. A strip at an
    /// edge reaches past the view, and a scroll that only moves shows that part next: what changed there is
    /// drawn when it comes into view. A change of all that shows, as a theme switch, draws the strips whole.
    func redraw(_ box: CGRect) {
        if box.contains(view) { return redrawAll() }
        if box.intersection(view).intersects(bar), !barLayer.frame.isEmpty { mark(barLayer) }
        let own = box.offsetBy(dx: -content.minX, dy: -content.minY)
        let shown = own.intersection(seen)
        for (index, tile) in tiles where tile.frame.intersects(own) {
            if tile.frame.intersects(shown) { mark(tile, shown.offsetBy(dx: -tile.frame.minX, dy: -tile.frame.minY)) }
            if !seen.contains(tile.frame.intersection(own)) { staleBeyond.insert(index) }
        }
    }

    /// Everything that shows is drawn again: the content was laid out anew, or the area moved.
    func redrawAll() {
        staleBeyond = []
        if !barLayer.frame.isEmpty { mark(barLayer) }
        for tile in tiles.values { mark(tile) }
    }

    /// Something of the window came to lie over its parts, moved or went: the layers hide while it lies over
    /// the area, and the window's grid draws the area in their place. An area it does not reach keeps them.
    func coverChanged() {
        guard let surface else { return }
        let hidden = surface.liesOver(view)
        guard hidden != holder.isHidden else { return }
        #if DEBUG
            counted { holder.isHidden = hidden }
        #else
            holder.isHidden = hidden
        #endif
        surface.redrawGrid(view)
        // The grid has layers under the area only while it draws the area: they are made or given up anew.
        surface.placesAreStale()
    }

    /// The system is short of memory: strips the window draws in place of, while something lies over them,
    /// are let go of. They are made and drawn again when they show.
    func giveBack() {
        guard holder.isHidden else { return }
        for tile in tiles.values {
            tile.removeFromSuperlayer()
            drew(tile)
        }
        (tiles, staleBeyond) = ([:], [])
    }

    func drawNow() {
        barLayer.displayIfNeeded()
        for tile in tiles.values { tile.displayIfNeeded() }
    }
}
