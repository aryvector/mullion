import Foundation
import Mullion

/// The demo's third page: text and marks (CONTROLS, "Text and marks"). Text in its ranks, sizes and faces,
/// wrapped and cut; headings; key chips; every icon of the set; pictures shown, cut to their box and failed.
///
/// The key N changes one text, to show that a text that follows a value is drawn again alone.
@MainActor struct TextPage {
    private let presses = Value(0)

    var keys: [String: () -> Void] { ["n": { [presses] in presses.value += 1 }] }

    @Parts private var icons: [any Part] {
        let all = Icon.Name.allCases
        for row in [all.prefix(all.count / 2), all.dropFirst(all.count / 2)] {
            Row {
                // An icon that stands alone has a name. Here it is the icon's own, in words: "fold arrow".
                for icon in row {
                    Icon(icon, name: "\(icon)".map { $0.isUppercase ? " " + $0.lowercased() : "\($0)" }.joined())
                }
            }
        }
    }

    @Parts private var pictures: [any Part] {
        if let sample = DemoData.samplePicture() {
            let (width, height) = (DemoData.pictureBox.width, DemoData.pictureBox.height)
            Picture(sample, fit: .fit, name: "fitted").width(.fixed(width)).height(.fixed(height))
            Picture(sample, fit: .fill, name: "filled").width(.fixed(width)).height(.fixed(height))
            Picture(sample, fit: .trueSize, name: "true size")
        }
        Picture(file: URL(fileURLWithPath: DemoData.missingPicture), name: "missing file")
            .width(.fixed(DemoData.pictureBox.width * 2)).height(.fixed(DemoData.pictureBox.height))
    }

    var part: any Part {
        Column {
            Heading("text and marks")
            Row {
                Text("ink")
                Text("muted", rank: .muted)
                Text("accent", rank: .accent)
                Text("small", size: .textSmall)
                Text("large", size: .textLarge)
                Text("Shown As Typed", verbatim: true)
                Spacer()
                Text(presses.map { "press N to add one: \($0)" }, rank: .muted, verbatim: true)
            }
            Text(DemoData.paragraph, face: .prose, lines: .wrap)
            Text(DemoData.wrappedLabel, rank: .muted, lines: .wrap)
            Row {
                Text(DemoData.longLine).width(.fixed(DemoData.cutWidth))
                Text(DemoData.longPath, cut: .middle, verbatim: true).width(.fixed(DemoData.cutWidth))
            }
            Row {
                Text("ProRes 422 LT, 2560 × 1440", verbatim: true, selectable: true)
                Text("can be selected: press it or tab to it, then ⌘C copies it", rank: .muted)
            }
            Heading("keys", level: 2)
            Row {
                KeyChip(.command("z"))
                KeyChip(.command("z").holding(.shift))
                KeyChip(Key("k", [.control, .option]))
                KeyChip(.return)
                KeyChip(.escape)
                KeyChip(.space)
                KeyChip(.left)
                KeyChip(.function(DemoData.functionKey))
            }
            Heading("icons", level: 2)
            for row in icons { row }
            Heading("pictures", level: 2)
            Row(align: .start) { for picture in pictures { picture } }
        }
    }
}
