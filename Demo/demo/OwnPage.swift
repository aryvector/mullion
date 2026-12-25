import AppKit
import CoreVideo
import Mullion

/// The demo's page of what an app draws itself: a strip of clips as a custom part, with a playhead on a layer
/// of its own and a line that says what input reached it; a view of the system's in a box of the layout; and a
/// block, the same parts drawn into a picture.
@MainActor struct OwnPage {
    private let clips = DemoData.clips
    private let chosen = Value(0)
    private let keyed = Value(0)
    private let time = Value(DemoData.stripTime)
    private let zoom = Value(1.0)
    private let said = Value("Nothing reached the strip yet.")

    var part: any Part {
        Column {
            Heading("A part of the app's own")
            ClipStrip(clips: clips, chosen: chosen, keyed: keyed, time: time, zoom: zoom, said: said).width(.fill)
            Text(said, rank: .muted)
            Heading("A view of the system's", level: 2)
            Hosted("A plain view", view: Self.plainView()).width(.fixed(DemoData.hostedSize.width))
                .height(.fixed(DemoData.hostedSize.height))
            Heading("A block", level: 2)
            if let card = Self.card() { CardPicture(image: card.image, points: card.points) }
        }
    }

    private static func plainView() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = DemoData.hostedColour
        return view
    }

    /// A light card, whatever the window wears: drawn into a pixel buffer as a frame of video would be, and
    /// shown here as a picture of its size in points.
    private static func card() -> (image: CGImage, points: CGSize)? {
        let block = Block(theme: "light", scale: 2) {
            Window("inspect", width: DemoData.cardWidth) {
                Heading("map key")
                Text("the gate is north of the bridge")
            }
        }
        var made: CVPixelBuffer?
        let surfaced = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(
            nil, block.pixels.width, block.pixels.height, kCVPixelFormatType_32BGRA, surfaced, &made)
        guard let made, block.draw(at: 0, into: made) else { return nil }
        CVPixelBufferLockBaseAddress(made, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(made, .readOnly) }
        let order = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let image = CGColorSpace(name: CGColorSpace.sRGB).flatMap { space in
            CGContext(
                data: CVPixelBufferGetBaseAddress(made), width: block.pixels.width, height: block.pixels.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space, bitmapInfo: order)
        }?.makeImage()
        return image.map { ($0, block.size) }
    }
}

/// The card at its size in points, so that its pixels of scale 2 are those of a sharp screen, with the window's
/// edge round it: a light card shows where it ends in a light window too.
struct CardPicture: CustomPart {
    let image: CGImage
    let points: CGSize

    func size(in room: CGSize, _ theme: Theme) -> CGSize { points }

    func draw(_ painter: Painter, in size: CGSize) {
        let box = CGRect(origin: .zero, size: size)
        painter.picture(image, in: box)
        painter.outline(box)
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(.picture, name: "A card drawn as a block")
    }
}

/// Clips side by side, each as wide as it is long; the one that is chosen is filled and named in bold. A pinch
/// makes them wider, a click chooses one, the arrow keys move the keyboard from clip to clip and space or return
/// chooses the one it is on, and the playhead stands at `time`.
struct ClipStrip: CustomPart {
    let clips: [DemoData.Clip]
    let chosen: Value<Int>
    let keyed: Value<Int>
    let time: Value<Double>
    let zoom: Value<Double>
    let said: Value<String>

    func size(in room: CGSize, _ theme: Theme) -> CGSize {
        CGSize(width: DemoData.stripSize.width, height: DemoData.stripSize.height)
    }

    /// The box of each clip in a strip of that size.
    private func boxes(in size: CGSize) -> [CGRect] {
        let whole = Double(clips.reduce(0) { $0 + $1.seconds })
        var start = 0.0
        return clips.map { clip in
            let wide = size.width * zoom.value * Double(clip.seconds) / max(whole, 1)
            defer { start += wide }
            return CGRect(x: start, y: 0, width: wide, height: size.height)
        }
    }

    func draw(_ painter: Painter, in size: CGSize) {
        painter.fill(CGRect(origin: .zero, size: size), .card)
        for (place, box) in boxes(in: size).enumerated() where box.intersects(painter.area) {
            let isChosen = place == chosen.value
            if isChosen { painter.fill(box, .tint) }
            painter.outline(box)
            painter.clipped(to: box) {
                let pad = painter.theme[.space3]
                // What does not fit is cut with "…", and the whole name is in the clip's tooltip.
                let room = box.width - 2 * pad
                painter.text(
                    painter.fitted(clips[place].name, to: room), at: CGPoint(x: box.minX + pad, y: pad), bold: isChosen)
                painter.text(
                    painter.fitted(clips[place].length, to: room),
                    at: CGPoint(x: box.minX + pad, y: pad + painter.lineHeight()), .muted)
            }
        }
    }

    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        switch input {
        case .press(let point, _, _):
            guard let place = boxes(in: size).firstIndex(where: { $0.contains(point) }) else { return false }
            (chosen.value, keyed.value) = (place, place)
            said.value = "A click chose \(clips[place].name)."
        case .key(.left) where keyed.value > 0: keyed.value -= 1
        case .key(.right) where keyed.value < clips.count - 1: keyed.value += 1
        case .key(.space), .key(.return):
            chosen.value = keyed.value
            said.value = "The keys chose \(clips[keyed.value].name)."
        case .magnify(let amount, _, .changed):
            let range = DemoData.zoomRange
            zoom.value = min(max(zoom.value * (1 + amount), range.lowerBound), range.upperBound)
            said.value = "A pinch set the zoom to \(DemoData.percent(zoom.value))."
        case .smartMagnify:
            zoom.value = 1
            said.value = "A two-finger double tap set the zoom back."
        case .swipe(.left): said.value = "A swipe to the left."
        case .swipe(.right): said.value = "A swipe to the right."
        case .swipe(.up): said.value = "A swipe up."
        case .swipe(.down): said.value = "A swipe down."
        case .scroll(_, .ended, _, _): said.value = "A scroll ended."
        default: return false
        }
        return true
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            name: "Clips", value: "\(clips.count) clips",
            items: zip(clips, boxes(in: size)).enumerated().map { place, pair in
                ReaderItem(
                    .button, name: pair.0.name, value: pair.0.length, hint: "Chooses this clip.", box: pair.1,
                    focused: place == keyed.value, selected: place == chosen.value
                ) { [chosen, keyed] in (chosen.value, keyed.value) = (place, place) }
            })
    }

    var follows: [Follow] { [Follow(chosen), Follow(keyed), Follow(zoom)] }

    var movers: [Mover] {
        [
            Mover(
                time,
                box: { time, size, theme in CGRect(x: time, y: 0, width: theme[.lineFocus], height: size.height) },
                draw: { painter, size in painter.fill(CGRect(origin: .zero, size: size), .accent) })
        ]
    }

    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
}
