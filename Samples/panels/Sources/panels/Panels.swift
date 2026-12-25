import CoreGraphics
import CoreVideo
import Mullion

/// The level as it is written: "50", "12.5".
func written(_ level: Double) -> String {
    level == level.rounded() ? "\(Int(level))" : "\(level)"
}

/// Eight bars. Bar n stands for n eighths of the level and grows with the level up to that share.
struct Bars: CustomPart {
    let level: Value<Double>

    static let shares = (1...8).map { Double($0) * 12.5 }

    func size(in room: CGSize, _ theme: Theme) -> CGSize {
        CGSize(width: 8 * theme[.sizeTarget], height: 4 * theme[.sizeRow])
    }

    /// The box of each bar's column, which takes its clicks.
    private func columns(in size: CGSize) -> [CGRect] {
        let wide = size.width / 8
        return Self.shares.indices.map { CGRect(x: Double($0) * wide, y: 0, width: wide, height: size.height) }
    }

    func draw(_ painter: Painter, in size: CGSize) {
        for (place, column) in columns(in: size).enumerated() where column.intersects(painter.area) {
            let bar = column.insetBy(dx: column.width / 8, dy: 0)
            painter.fill(bar, .track)
            let share = Self.shares[place]
            let tall = bar.height * min(level.value, share) / 100
            painter.fill(
                CGRect(x: bar.minX, y: bar.maxY - tall, width: bar.width, height: tall),
                level.value >= share ? .accent : .muted)
        }
    }

    func take(_ input: Input, in size: CGSize, _ theme: Theme) -> Bool {
        switch input {
        case .press(let point, _, _):
            guard let place = columns(in: size).firstIndex(where: { $0.contains(point) }) else { return false }
            level.value = Self.shares[place]
        case .key(.left): level.value = max(0, ((level.value / 12.5).rounded(.up) - 1) * 12.5)
        case .key(.right): level.value = min(100, ((level.value / 12.5).rounded(.down) + 1) * 12.5)
        default: return false
        }
        return true
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(
            name: "Level bars", value: written(level.value),
            items: columns(in: size).enumerated().map { place, box in
                let share = Self.shares[place]
                return ReaderItem(
                    .button, name: "Bar \(place + 1)", value: written(share),
                    hint: "Sets the level to \(written(share)).", box: box
                ) { [level] in level.value = share }
            })
    }

    var follows: [Follow] { [Follow(level)] }

    func takesKeys(in size: CGSize, _ theme: Theme) -> Bool { true }
}

/// The block of a video frame that shows the level, drawn again when the level changes.
struct Frame: CustomPart {
    let level: Value<Double>

    /// Half the block's own 640 by 360.
    func size(in room: CGSize, _ theme: Theme) -> CGSize { CGSize(width: 320, height: 180) }

    func draw(_ painter: Painter, in size: CGSize) {
        guard let picture = Self.picture(of: level.value) else { return }
        painter.picture(picture, in: CGRect(origin: .zero, size: size), fit: .fit)
        // The frame is dark on dark: an outline shows where it ends. Its box is the `.fit` box, worked out again.
        let tall = min(size.height, size.width * 9 / 16)
        painter.outline(CGRect(x: (size.width - tall * 16 / 9) / 2, y: (size.height - tall) / 2, width: tall * 16 / 9, height: tall))
    }

    func reader(in size: CGSize, _ theme: Theme) -> ReaderItem {
        ReaderItem(.picture, name: "Frame", value: "level \(written(level.value))")
    }

    var follows: [Follow] { [Follow(level)] }

    /// A block of 640 by 360 drawn into a pixel buffer, as a frame of video would be.
    static func picture(of level: Double) -> CGImage? {
        let block = Block(theme: "dark") {
            Column {
                Column {
                    Heading("level")
                    Text(written(level), verbatim: true)
                }
                .padding(.space6)
            }
            .width(.fixed(640))
            .height(.fixed(360))
        }
        assert(block.pixels.width == 640 && block.pixels.height == 360, "the block is \(block.size)")
        var made: CVPixelBuffer?
        let surfaced = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        CVPixelBufferCreate(nil, block.pixels.width, block.pixels.height, kCVPixelFormatType_32BGRA, surfaced, &made)
        guard let made, block.draw(at: 0, into: made) else { return nil }
        CVPixelBufferLockBaseAddress(made, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(made, .readOnly) }
        let order = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return CGColorSpace(name: CGColorSpace.sRGB).flatMap { space in
            CGContext(
                data: CVPixelBufferGetBaseAddress(made), width: block.pixels.width, height: block.pixels.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space, bitmapInfo: order)
        }?.makeImage()
    }
}

@main
struct Panels: App {
    let level = Value(50.0)

    var window: Window {
        Window("panels", width: 760, height: 480) {
            Workspaces {
                Workspace("edit", key: Key("1", [.option, .shift])) {
                    Split {
                        Area("levels") { levels }
                        Area("frame", share: 2) { frame }
                    }
                }
                Workspace("review", key: Key("2", [.option, .shift])) {
                    Split(.down) {
                        Area("frame", share: 2) { frame }
                        Area("levels") { levels }
                    }
                }
            }
        }
    }

    var levels: any Part {
        Panel("levels") {
            Slider("level", number: level, range: 0...100, shows: written).labelled()
            Bars(level: level).width(.fill)
        }
    }

    var frame: any Part {
        Panel("frame") {
            Frame(level: level).width(.fill)
        }
    }
}
