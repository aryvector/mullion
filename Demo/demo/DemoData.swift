import CoreGraphics
import Foundation
import Mullion

/// The demo's numbers that are data, not look: they are no token.
enum DemoData {
    static let name = "mullion demo"
    /// The panels page: the smallest width of its side area, and the share of its middle beside two of one.
    static let sideWidth = 190.0
    static let stageShare = 3.0
    /// The window's size at start, in points.
    static let windowSize = CGSize(width: 720, height: 590)
    static let toolName = "demo tool"
    /// How wide the small window of the spec's first section is, in points.
    static let helloWidth = 360.0
    /// The tokens page shows a size to this part of a point.
    static let hundred = 100.0
    /// How many themes have a key of their own on the tokens page: 1 to 4.
    static let themeKeys = 4
    /// What the fields page's text areas hold: more lines than their boxes show.
    static let notes = "Cut the long pause before the talk.\nRaise the voice track.\nNew title card.\nCheck the end."
    /// The options of the fields page's selects.
    static let cases = ["As written", "Lowercase", "Uppercase", "Title case"]
    /// What the fields page's checked field says of a text: a name cannot hold a slash.
    static func problem(in text: String) -> String? {
        text.contains("/") ? "A name cannot hold a slash. Remove it." : nil
    }
    /// The options of the choices page.
    static let presets = ["Faster", "Balanced", "Smaller"]
    static let ranges = ["The whole timeline", "From the in mark to the out mark", "The selected clips"]
    /// The numbers the choices page's ranges start on.
    static let opacity = 0.6
    static let zoomRange = 0.25...4.0
    static let zoomStep = 0.25
    static let zoomMarks = [1.0, 2.0]
    static let done = 0.42
    /// What the choices page's failed bar says: what happened, and what to do next.
    static let check = "Two clips have no sound."
    static let failure: String? = "The export stopped: the disk is full. Free some space, then export again."
    static let level = -6.0
    static let levelRange = -60.0...0.0
    static let levelWarn = -12.0
    static let levelBad = -3.0
    static func percent(_ part: Double) -> String { part.formatted(.percent.precision(.fractionLength(0))) }
    static func times(_ zoom: Double) -> String { "\(zoom.formatted())×" }
    static func decibels(_ level: Double) -> String { "\(Int(level.rounded())) dB" }
    static func decibelsSpoken(_ level: Double) -> String {
        "\(level < 0 ? "minus " : "")\(Int(abs(level).rounded())) decibels"
    }
    /// A fixed colour of the keys page, no token: the lime that is the accent of the dark theme.
    static let lime = Color(red: 198.0 / 255, green: 1, blue: 0)
    /// Why the keys page's first field refuses a key: one key stands for those macOS keeps.
    static func refusal(of key: Key) -> String? {
        key == .command("q") ? "macOS keeps ⌘Q for quitting an app. Choose another key." : nil
    }
    /// The rows of the lists page: kinds of element with how many there are, the parts of a window, clips.
    struct Kind: Equatable {
        let name: String
        let count: Int
    }
    struct Clip: Equatable {
        let name: String
        let kind: String
        let seconds: Int

        var length: String { Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 2))) }
    }
    static let kinds = [
        Kind(name: "window", count: 2), Kind(name: "label", count: 3), Kind(name: "lower third", count: 1),
        Kind(name: "card", count: 2),
    ]
    static let partRoots = ["window", "status line"]
    static let partsInside = [
        "window": ["title bar", "body"], "title bar": ["title text", "buttons"], "body": ["list", "stage"],
    ]
    static let partsOpen: Set<String> = ["window", "title bar"]
    static let partSelected: String? = "title bar"
    static let clips = [
        Clip(name: "boat scene", kind: "clip", seconds: 252), Clip(name: "intro take 3", kind: "voice", seconds: 48),
        Clip(name: "spring path", kind: "clip", seconds: 727),
    ]
    /// The page of an app's own part: its strip of clips, where the playhead stands, the hosted view and the card.
    static let stripSize = (width: 640.0, height: 72.0)
    static let stripTime = 180.0
    static let hostedSize = (width: 240.0, height: 80.0)
    static let hostedColour = CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1)
    static let cardWidth = 320.0
    /// How many rows the long list of the lists page holds.
    static let manyRows = 100_000
    /// The tools of the commands page, each with its key and its picture, and the rows of its list.
    struct Tool {
        let id: String
        let name: String
        let key: Key
        let icon: Icon.Name
    }
    static let tools = [
        Tool(id: "tool.play", name: "Play", key: Key("p"), icon: .play),
        Tool(id: "tool.record", name: "Record", key: Key("r"), icon: .record),
        Tool(id: "tool.zoom", name: "Zoom", key: Key("z"), icon: .zoom),
        Tool(id: "tool.lock", name: "Lock", key: Key("l"), icon: .lock),
    ]
    /// The line under the strips: the tool in use by its name.
    static func toolLine(_ id: String) -> String {
        "tool in use: " + (tools.first { $0.id == id }?.name.lowercased() ?? id)
    }
    static let takes = ["Take 1", "Take 2", "Take 3", "Take 4"]
    static let takesHeight = 100.0
    /// Sizes of the lists page, in points.
    static let collectionHeight = 190.0
    static let tableWidth = 300.0
    static let kindWidth = 64.0
    static let lengthWidth = 72.0
    static let themeKeysHint = "keys: 1 to 4 wear a theme, 0 follows the system, C flips more contrast"
    static let toolSize = CGSize(width: 240, height: 160)
    /// The sizes that two boxes of the layout page state in their names, in points.
    static let fixedWidth = 96.0
    static let fillLimit = 120.0
    /// How many rows the layout page's scrolled area holds: more than fit, so that it scrolls.
    static let scrolledRows = 40

    /// The text page's words: a paragraph that wraps, and two lines too long for their box.
    static let paragraph =
        "A paragraph is set in the prose face and wraps where its room ends. It is shown as it was written, "
        + "whatever case the theme asks of its labels, and it is spoken as written too."
    /// A label long enough to wrap: it takes the case the theme asks, which the paragraph above does not.
    static let wrappedLabel =
        "A label that wraps is set in the label face and takes the case the theme asks of its labels. "
        + "A screen reader still hears it as it was written."
    static let longLine = "a line that is longer than the box it was given"
    static let longPath = "/Users/you/Movies/Projects/2026/Launch/Renders/final-cut-v12.mov"
    /// The width of the boxes that cut those lines, in points.
    static let cutWidth = 240.0
    static let functionKey = 5
    /// The box of each picture of the text page, in points.
    static let pictureBox = CGSize(width: 96, height: 96)
    /// A file that is not there, for a picture that fails.
    static let missingPicture = "/Users/you/Pictures/not-there.png"

    /// A picture made here, so that the demo carries no picture file: 64 by 32 pixels in four upright bands,
    /// which shows what `fill` cuts off.
    static func samplePicture() -> CGImage? {
        let (width, height) = (64, 32)
        let bands: [(red: Double, green: Double, blue: Double)] = [
            (0.86, 0.31, 0.27), (0.95, 0.73, 0.25), (0.30, 0.62, 0.46), (0.25, 0.44, 0.78),
        ]
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let band = width / bands.count
        for (index, color) in bands.enumerated() {
            context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
            context.fill(CGRect(x: index * band, y: 0, width: band, height: height))
        }
        return context.makeImage()
    }
}

/// Things that differ, for the demo's "mixed" examples: one value that stands for them all.
@MainActor enum Differing {
    /// True until the value is first set: "the first change sets the value for all of them" (CONTROLS,
    /// "Mixed"), and then they differ no more. It is a value the app sets as it is told of the change, so a
    /// field that puts back what a return changed, on escape, puts it back too, and the things differ again.
    static func mixed<T: Equatable>(_ value: Value<T>) -> Reading<Bool> {
        let differ = Value(true)
        let watch = value.watch { differ.value = false }
        return differ.map { differs in
            withExtendedLifetime(watch) { differs }
        }
    }
}
