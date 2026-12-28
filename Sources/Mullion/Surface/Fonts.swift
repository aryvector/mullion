import CoreText
import Foundation

/// The faces and the laid-out lines of text a painter draws with, kept once they are made.
///
/// Making a face searches the system's fonts, and laying out a line costs about ten times as much as drawing it.
/// So both are made once and kept (spec section 15, "Text is laid out once"). A line holds no colour, so it
/// outlives a change of theme. Each shelf has a limit; when it is full the oldest entry goes, and the laid-out
/// lines are given back when the system is short of memory. One book belongs to one `Look` and is used on the
/// main thread only: the system's laid-out lines are not for sharing between threads.
@MainActor final class FontBook {
    static let mostFaces = 64
    static let mostFamilies = 8
    static let mostLines = 2048
    /// A longer text is laid out each time it is drawn: one long text must not push out many short ones.
    static let longestKeptText = 256

    private struct Face: Hashable {
        var family: String
        var size: Double
        var bold: Bool
        /// Slanted, for a placeholder: a second sign beside its colour (spec section 13).
        var italic = false
        /// Digits of one width, where the face can: for data, not for a paragraph (spec section 10).
        var evenDigits: Bool
        /// Plain letters in the medium weight, where the family that ships inside Mullion has one.
        var medium = false
    }

    private struct Line: Hashable {
        var text: String
        var face: Face
    }

    /// A shelf that holds at most `most` entries and gives up its oldest for a new one.
    private struct Shelf<Key: Hashable, Kept> {
        let most: Int
        var kept: [Key: Kept] = [:]
        var order: [Key] = []
        var oldest = 0

        mutating func keep(_ value: Kept, for key: Key) {
            kept[key] = value
            if order.count < most {
                order.append(key)
            } else {
                kept[order[oldest]] = nil
                order[oldest] = key
                oldest = (oldest + 1) % most
            }
        }
    }

    /// True for light letters on a dark ground: plain text is set in the medium weight. The system draws them thinner than
    /// dark letters on a light ground. Measured at 11 points against the design's pictures: light letters have 85 % of
    /// their ink in regular and 93 % in medium, dark ones 102 % and 111 %. Every letter of the two is as wide.
    var isMedium: Bool

    init(isMedium: Bool = false) { self.isMedium = isMedium }

    private var faces = Shelf<Face, CTFont>(most: FontBook.mostFaces)
    private var lines = Shelf<Line, CTLine>(most: FontBook.mostLines)

    /// How many laid-out lines are kept now.
    var keptLines: Int { lines.kept.count }

    /// Lets go of every laid-out line. They are laid out again when next drawn; the faces stay.
    func giveBack() { lines = Shelf(most: FontBook.mostLines) }

    /// The faces that ship inside Mullion, made from what their files hold the first time a face is asked for. Found by
    /// name a face could be another copy, installed on this Mac; and of a line 32,768 points wide or wider the system
    /// draws nothing in a face found by name, in a text view neither (measured on macOS 27).
    // shortcut: a family of the app's own is found by name, so in it so wide a line, some 5,000 letters, stays blank. It
    // has to be drawn in stretches, and the text view given line fragments that do, when an app needs it.
    static let bundled: [CTFontDescriptor] = {
        guard let folder = Bundle.module.url(forResource: "fonts", withExtension: nil),
            let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "ttf" }.compactMap { file in
            // Read whole, 1.1 MB for the four: of a mapped file parts are read after the start (spec section 15).
            (try? Data(contentsOf: file)).flatMap { CTFontManagerCreateFontDescriptorFromData($0 as CFData) }
        }
    }()

    /// One line of text in that face, laid out, with the face. It takes its colour from where it is drawn.
    /// An unknown family gives the system's nearest face, never nothing. `kept: false` is for a text that is
    /// only tried for its width, as while a place to cut is searched: it must not push out what is shown.
    func line(
        _ text: String, family: String, size: Double, bold: Bool, italic: Bool = false, evenDigits: Bool = true,
        kept: Bool = true
    ) -> (line: CTLine, font: CTFont) {
        let face = Face(
            family: family, size: size, bold: bold, italic: italic, evenDigits: evenDigits,
            medium: isMedium && !bold && !italic)
        let font = font(face)
        let key = Line(text: text, face: face)
        if let line = lines.kept[key] { return (line, font) }
        let line = CTLineCreateWithAttributedString(Mark.string(text, font))
        if kept, text.utf8.count <= Self.longestKeptText { lines.keep(line, for: key) }
        return (line, font)
    }

    /// The face alone, for a text that is laid out elsewhere: on the thread that draws a block.
    func face(family: String, size: Double, bold: Bool, italic: Bool = false, evenDigits: Bool) -> CTFont {
        font(
            Face(
                family: family, size: size, bold: bold, italic: italic, evenDigits: evenDigits,
                medium: isMedium && !bold && !italic))
    }

    /// How wide that text is drawn, in whole points.
    func width(
        of text: String, family: String, size: Double, bold: Bool, evenDigits: Bool = true, kept: Bool = true
    ) -> Double {
        let line = line(text, family: family, size: size, bold: bold, evenDigits: evenDigits, kept: kept).line
        return CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up)
    }

    /// True where bold letters are as wide as plain ones: both faces of the family have one width for every letter.
    func boldIsAsWide(family: String, size: Double, evenDigits: Bool) -> Bool {
        [false, true].allSatisfy { bold in
            CTFontGetSymbolicTraits(face(family: family, size: size, bold: bold, evenDigits: evenDigits))
                .contains(.traitMonoSpace)
        }
    }

    /// The text broken into lines no wider than `width`, at the places the system breaks a line: between
    /// words, and inside a word only when the word alone is too wide. A line break in the text is kept. No more
    /// than `most` lines are looked for.
    func rows(
        of text: String, family: String, size: Double, bold: Bool, evenDigits: Bool = true, width: Double,
        most: Int = .max
    ) -> [String] {
        guard width.isFinite else { return text.components(separatedBy: .newlines) }
        let whole = text as NSString
        let rows = breaks(
            of: text, family: family, size: size, bold: bold, evenDigits: evenDigits, width: width, most: most
        )
        .map { whole.substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
        return rows.isEmpty ? [""] : rows
    }

    #if DEBUG
        /// How many characters were handed to the system to be broken into rows, for the tests of what a scroll and a
        /// draw cost.
        private(set) var broken = 0
    #endif

    /// Where `rows` breaks the text: the range of each line in it, in UTF-16 units, none for an empty text.
    func breaks(
        of text: String, family: String, size: Double, bold: Bool, evenDigits: Bool = true, width: Double,
        most: Int = .max
    ) -> [NSRange] {
        let font = font(Face(family: family, size: size, bold: bold, evenDigits: evenDigits))
        let setter = CTTypesetterCreateWithAttributedString(Mark.string(text, font))
        let length = (text as NSString).length
        #if DEBUG
            broken += length
        #endif
        var rows: [NSRange] = []
        var start = 0
        while start < length, rows.count < most {
            // At least one character a line, so that no width, however small, holds the loop.
            let count = max(CTTypesetterSuggestLineBreak(setter, start, max(width, 0)), 1)
            rows.append(NSRange(location: start, length: min(count, length - start)))
            start += count
        }
        return rows
    }

    private func font(_ face: Face) -> CTFont {
        if let font = faces.kept[face] { return font }
        // To find a face the system reads the font files, which it must not do after the app's start (spec section
        // 15). So a family's faces are found together, with the first of them, and another size is taken from those.
        let family = Self.found[face.family] ?? Self.find(face.family)
        if Self.found[face.family] == nil, Self.found.count >= Self.mostFamilies { Self.found = [:] }
        Self.found[face.family] = family
        let place =
            face.medium
            ? (face.evenDigits ? 9 : 8) : (face.bold ? 1 : 0) + (face.italic ? 2 : 0) + (face.evenDigits ? 4 : 0)
        let font = CTFontCreateCopyWithAttributes(family[place], face.size, nil, nil)
        faces.keep(font, for: face)
        return font
    }

    /// Each family that was asked for: its faces, plain and bold, upright and slanted, without and with digits of
    /// one width, and then the medium one without and with them. One list for all books, since each block has a book of
    /// its own.
    private static var found: [String: [CTFont]] = [:]

    /// The one of these faces nearest to what is asked for, nil in another family. None is bold and slanted: the slanted one
    /// stands in, since the slant is a sign of its own. Of two that fit, regular and medium, it is the lighter
    /// unless `medium`, whichever file was read first.
    static func nearest(
        in faces: [CTFontDescriptor], _ family: String, bold: Bool, italic: Bool, medium: Bool = false
    ) -> CTFontDescriptor? {
        faces.filter {
            let own = CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String
            return own?.caseInsensitiveCompare(family) == .orderedSame
        }.map { face in
            let traits = CTFontDescriptorCopyAttribute(face, kCTFontTraitsAttribute) as? [CFString: Any]
            let has = CTFontSymbolicTraits(rawValue: traits?[kCTFontSymbolicTrait] as? UInt32 ?? 0)
            let off = (has.contains(.traitItalic) == italic ? 0 : 2) + (has.contains(.traitBold) == bold ? 0 : 1)
            let weight = traits?[kCTFontWeightTrait] as? Double ?? 0
            return (face, off, medium ? -weight : weight)
        }.min { ($0.1, $0.2) < ($1.1, $1.2) }?.0
    }

    private static func find(_ family: String) -> [CTFont] {
        // Where a bundled face is missing text is drawn in another, or in one of the system: readable, and a packaging fault.
        if bundled.count != 4 { assertionFailure(Words.fontsMissing) }
        // Digits of one width, so a number does not jitter as it changes (spec section 10). Measured: the
        // system's Georgia has no such feature, and a paragraph reads better with the digits of its face.
        let oneWidth: [CFString: Any] = [kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1]
        func face(_ found: CTFontDescriptor, _ evenDigits: Bool) -> CTFont {
            let digits = [kCTFontFeatureSettingsAttribute: evenDigits ? [oneWidth] : []] as CFDictionary
            // Only a face that is on the Mac: the system may otherwise fetch one by the name a theme gives.
            return CTFontCreateWithFontDescriptorAndOptions(
                CTFontDescriptorCreateCopyWithAttributes(found, digits), 0, nil,
                [.preventAutoDownload, .preventAutoActivation])
        }
        let faces = [false, true].flatMap { evenDigits in
            [0, CTFontSymbolicTraits.traitItalic.rawValue].flatMap { slant in
                [0, CTFontSymbolicTraits.traitBold.rawValue].map { weight in
                    face(
                        nearest(in: bundled, family, bold: weight != 0, italic: slant != 0)
                            ?? CTFontDescriptorCreateWithAttributes(
                                [
                                    kCTFontFamilyNameAttribute: family,
                                    kCTFontTraitsAttribute: [kCTFontSymbolicTrait: weight | slant],
                                ] as CFDictionary), evenDigits)
                }
            }
        }
        // A family of the app's own is drawn in the weight it has.
        guard let medium = nearest(in: bundled, family, bold: false, italic: false, medium: true) else {
            return faces + [faces[0], faces[4]]
        }
        return faces + [face(medium, false), face(medium, true)]
    }
}
