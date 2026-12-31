#if DEBUG
    import AppKit

    // SPEC 15: "Only watchers redraw", so a part that changes and does not say so leaves the screen as it was. A window drawn
    // anew cannot show that. Here what the window's layers hold is read, as it is on the screen, and compared with it.
    extension Surface {
        /// What is not compared, by name and box: the system's own views, such as the text that is typed in, which no layer
        /// of the surface holds, and a progress bar that draws its last change at its next beat.
        var leftOut: [(name: String, box: CGRect)] {
            func waiting(_ node: Node) -> [(name: String, box: CGRect)] {
                guard (node as? ProgressNode)?.isBehind == true else { return node.children.flatMap(waiting) }
                return [("the progress bar \(node.items.first?.name ?? "")", node.frame)]
            }
            let views = subviews.filter { !$0.isHidden && !$0.frame.isEmpty }.map { view in
                (view is EditorHost ? "the text typed in" : "the view \(view.accessibilityLabel() ?? "")", view.frame)
            }
            return views + (root.map(waiting) ?? []) + (overlay.map(waiting) ?? [])
        }

        /// The window as it is on the screen, at `Painter.pictureScale` in sRGB: drawn anew, and where the layers hold
        /// something else, what they hold.
        func screenshot() -> CGImage? {
            guard let boxes = stale()?.map(\.box) else { return nil }
            return bitmap(Painter.pictureScale) { context in
                paintAnew(in: context, Painter.pictureScale)
                guard !boxes.isEmpty else { return }
                context.clip(to: boxes)
                renderLayers(in: context)
            }?.makeImage()
        }

        /// The boxes in which the layers hold something else than the window drawn anew, each with the name of what stands
        /// there now. What a layer was already asked to draw is drawn before. Nil where the system makes no bitmap.
        func stale() -> [(name: String, box: CGRect)]? {
            drawNow()
            let (counts, out) = (counts, leftOut.map(\.box))
            defer { self.counts = counts }
            // In the colours of the screen, as the layers are: an edge of a letter is mixed to another colour in another space.
            let space = window?.colorSpace?.cgColorSpace
            guard let held = bitmap(scale, in: space, renderLayers),
                let anew = bitmap(scale, in: space, { self.paintAnew(in: $0, self.scale, typed: false) }),
                var squares = differing(held, anew, without: out)
            else { return nil }
            if !squares.isEmpty {
                // The system draws a slanted line a little differently in a layer than in the whole window, up to 36 of 255
                // at its edge, and again in a strip of the layer. So the layers with a difference are drawn anew once more
                // as they were drawn: each in a bitmap of its own, all of it and then what was drawn again. A part is still
                // asked for the whole window: one that draws something else for each layer is found.
                for (box, own, drawn) in layers(sheet) + layers(lifted)
                where squares.values.contains(where: box.intersects) {
                    // In the colours it was drawn in too: the system chooses them, and they need not be the window's of now.
                    let own = bitmap(scale, of: box, in: own ?? space) { context in
                        for part in drawn {
                            context.saveGState()
                            context.clip(to: part)
                            paintAnew(in: context, scale, typed: false)
                            context.restoreGState()
                        }
                    }
                    guard let image = own?.makeImage() else { continue }
                    anew.saveGState()
                    anew.translateBy(x: box.minX, y: box.maxY)
                    anew.scaleBy(x: 1, y: -1)
                    anew.setBlendMode(.copy)
                    anew.interpolationQuality = .none
                    anew.draw(image, in: CGRect(origin: .zero, size: box.size))
                    anew.restoreGState()
                }
                squares = differing(held, anew, without: out) ?? squares
            }
            // Squares that touch, in one box.
            var boxes: [CGRect] = []
            while let first = squares.keys.min(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
                var (left, box) = ([first], squares.removeValue(forKey: first) ?? .zero)
                while let square = left.popLast() {
                    for row in -1...1 {
                        for column in -1...1 {
                            let next = Cell(column: square.column + column, row: square.row + row)
                            guard let more = squares.removeValue(forKey: next) else { continue }
                            box = box.union(more)
                            left.append(next)
                        }
                    }
                }
                boxes.append(box)
            }
            return boxes.map { (name(at: CGPoint(x: $0.midX, y: $0.midY)), $0) }
        }

        /// Where the layers that draw lie on the surface, each with the boxes it was drawn in, the last one last.
        private func layers(_ layer: CALayer) -> [(box: CGRect, space: CGColorSpace?, drawn: [[CGRect]])] {
            guard !layer.isHidden else { return [] }
            let tile = layer as? TileLayer
            let own = tile?.paint == nil ? [] : [(box: layer.bounds, space: tile?.space, drawn: tile?.drawn ?? [])]
            let (x, y) = (layer.frame.minX - layer.bounds.minX, layer.frame.minY - layer.bounds.minY)
            return (own + (layer.sublayers ?? []).flatMap(layers)).map { one in
                (one.box.offsetBy(dx: x, dy: y), one.space, one.drawn.map { $0.map { $0.offsetBy(dx: x, dy: y) } })
            }
        }

        /// The pixels that differ, gathered in squares. Nil where a bitmap has no bytes.
        private func differing(_ held: CGContext, _ anew: CGContext, without out: [CGRect]) -> [Cell: CGRect]? {
            guard let a = held.data, let b = anew.data else { return nil }
            let (row, high) = (held.bytesPerRow, held.height)
            var squares: [Cell: CGRect] = [:]
            // Written out by byte, and equal runs skipped whole: a debug build walks each pixel slowly.
            for y in 0..<high where memcmp(a + y * row, b + y * row, 4 * held.width) != 0 {
                let (one, two) = (
                    (a + y * row).assumingMemoryBound(to: UInt8.self), (b + y * row).assumingMemoryBound(to: UInt8.self)
                )
                var x = 0
                while x < held.width {
                    let run = min(Self.square, held.width - x)
                    defer { x += run }
                    if memcmp(one + 4 * x, two + 4 * x, 4 * run) == 0 { continue }
                    let end = 4 * (x + run)
                    var byte = 4 * x
                    while byte < end {
                        let (now, new) = (one[byte], two[byte])
                        // As much as a reference picture may be off: two ways to round one colour.
                        guard now > new ? now - new > 2 : new - now > 2 else {
                            byte += 1
                            continue
                        }
                        let pixel = CGRect(
                            x: Double(byte / 4) / scale, y: Double(y) / scale, width: 1 / scale, height: 1 / scale)
                        byte = (byte / 4 + 1) * 4
                        if out.contains(where: { $0.intersects(pixel) }) { continue }
                        let square = Cell(column: x / Self.square, row: y / Self.square)
                        squares[square] = squares[square]?.union(pixel) ?? pixel
                    }
                }
            }
            return squares
        }

        /// Data, not look: how far apart two pixels may lie and count as one box, in pixels.
        private static let square = 16

        /// The name of the innermost part there that has one.
        private func name(at point: CGPoint) -> String {
            func inside(_ node: Node) -> String? {
                guard node.frame.contains(point) || !node.clips else { return nil }
                for child in node.children.reversed() {
                    if let name = inside(child) { return name }
                }
                guard node.frame.contains(point) else { return nil }
                return (node as? PanelNode)?.panel.id ?? node.items.lazy.map(\.name).first { !$0.isEmpty }
            }
            return overlay.flatMap(inside) ?? root.flatMap(inside) ?? ""
        }

        private func renderLayers(in context: CGContext) {
            context.setFillColor(look.theme[.bg].cgColor)
            context.fill(bounds)
            sheet.render(in: context)
            lifted.render(in: context)
        }

        /// The whole surface as a picture in sRGB at `Painter.pictureScale`, whatever screen the Mac has, drawn
        /// with the same calls that draw it on screen. Nil when it has no size or the system makes no bitmap.
        func picture() -> CGImage? {
            layoutSubtreeIfNeeded()
            return bitmap(Painter.pictureScale) { paintAnew(in: $0, Painter.pictureScale) }?.makeImage()
        }

        /// `typed`: also what the text view of a field shows, which no layer of the surface holds.
        private func paintAnew(in context: CGContext, _ scale: Double, typed: Bool = true) {
            let painter = Painter(context, theme: look.theme, scale: scale, fonts: look.fonts)
            painter.fill(bounds, .bg)
            paintAll(painter, typed: typed)
        }

        /// A bitmap of the surface or of a box of it, drawn in the points of the surface, in sRGB unless told otherwise.
        private func bitmap(
            _ scale: Double, of box: CGRect? = nil, in space: CGColorSpace? = nil, _ draw: (CGContext) -> Void
        ) -> CGContext? {
            let box = box ?? bounds
            let (width, height) = (Int(box.width * scale), Int(box.height * scale))
            guard width > 0, height > 0, let space = space ?? CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.translateBy(x: 0, y: box.height * scale)
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            draw(context)
            return context
        }
    }
#endif
