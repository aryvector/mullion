import Foundation

/// Every token and every theme an app can wear: Mullion's own, plus what the app and the user add.
///
/// ```swift
/// var tokens = try TokenSet.bundled()
/// tokens = try tokens.adding(appTokensAt: appTokensFile)
/// let theme = tokens.theme("dark")
/// ```
///
/// Cost: about 60 values for each theme. Reading a file is done once, at start or when the user picks a theme
/// file; a file that is refused leaves the set as it was.
public struct TokenSet: Sendable {
    /// Mullion's own file is under 5 KB. Anything near this size is not a tokens file.
    static let largestFile = 1 << 20
    /// Notes kept from one file. A file of nothing but unknown names must not fill memory with messages.
    static let mostNotes = 100

    struct Entry: Sendable {
        var theme: Theme
        /// The theme this one was laid over, for a theme that came from a file of its own.
        var parent: String?
    }

    var entries: [Entry]

    /// What was skipped while reading: names no version of Mullion knows. The files still loaded.
    public internal(set) var notes: [TokenProblem]

    static var bundledURL: URL? { Bundle.module.url(forResource: "tokens", withExtension: "json") }

    /// The four themes that ship with Mullion: `dark`, `light`, `dark-contrast` and `light-contrast`.
    /// The file is read once, the first time it is asked for: every block that names no set asks. A failure is kept too.
    public static func bundled() throws(TokenProblem) -> TokenSet { try fromBundle.get() }

    private static let fromBundle = Result { () throws(TokenProblem) -> TokenSet in
        guard let url = bundledURL else { throw TokenProblem(message: Words.bundledMissing, line: nil) }
        return try TokenSet(tokens: contents(of: url))
    }

    /// The bytes of a tokens file. A file over the size limit is refused before it is read whole, and what is
    /// no plain file (a pipe, a device, a folder) is refused before it is read at all: reading one could wait
    /// for ever.
    package static func contents(of file: URL) throws(TokenProblem) -> Data {
        do {
            return try PlainFile.bytes(of: file, atMost: largestFile)
        } catch {
            switch error {
            case .missing(let reason), .unreadable(let reason):
                throw TokenProblem(message: Words.fileNotRead(reason), line: nil)
            case .notPlain: throw TokenProblem(message: Words.notAFile, line: nil)
            case .tooLarge: throw TokenProblem(message: Words.fileTooLarge, line: nil)
            }
        }
    }

    /// The names of the themes, in the order the files gave them.
    public var themeNames: [String] { entries.map(\.theme.name) }

    func entry(_ name: String) -> Entry? { entries.first { $0.theme.name == name } }

    /// The theme of that name, or nil when there is none.
    ///
    /// With `moreContrast` it is the theme's contrast twin, the theme of the same name with `-contrast` added.
    /// A theme without a twin is corrected for this call only: muted text, outlines and dividers are moved
    /// toward the text colour until they reach 7 to 1 and 4.5 to 1 on the window colour. A theme that is itself
    /// the twin of another is given as it is.
    public func theme(_ name: String, moreContrast: Bool = false) -> Theme? {
        guard let found = entry(name)?.theme else { return nil }
        guard moreContrast, twinned(name) == nil else { return found }
        return entry(name + TokenNames.twinSuffix)?.theme ?? found.corrected()
    }

    /// The name of the theme this one is the contrast twin of. Nil for a theme that is no twin: a name that
    /// only ends like a twin's, with no theme to be the twin of, is a theme like any other.
    func twinned(_ name: String) -> String? {
        guard name.hasSuffix(TokenNames.twinSuffix) else { return nil }
        let base = String(name.dropLast(TokenNames.twinSuffix.count))
        return entry(base) == nil ? nil : base
    }

    /// The pairs of that theme that are under their contrast floor. Empty for a theme that passes.
    public func contrastFailures(in name: String) -> [ContrastFailure] {
        guard let theme = entry(name)?.theme else { return [] }
        var failures: [ContrastFailure] = []
        func check(_ foreground: Token<Color>, on surface: Color, named background: String, floor: Double) {
            // A see-through colour is judged as it shows: laid over its surface, and that over the window.
            let ground = surface.over(theme[.bg])
            let ratio = theme[foreground].over(ground).contrast(with: ground)
            if ratio < floor {
                failures.append(
                    ContrastFailure(foreground: foreground.name, background: background, ratio: ratio, floor: floor))
            }
        }
        for pair in Floors.pairs {
            check(pair.foreground, on: theme[pair.background], named: pair.background.name, floor: pair.floor)
        }
        for surface in Floors.tintSurfaces {
            check(
                .accent, on: theme[.tint].over(theme[surface].over(theme[.bg])),
                named: "\(Token<Color>.tint.name) over \(surface.name)", floor: Floors.text)
        }
        return failures
    }
}

extension Theme {
    /// This theme at the size the app calls 100% and one step of the text size setting from there (spec section 5, "Text
    /// can grow"): every text size is multiplied, and the heights of bars, rows and controls with it, so that they grow with
    /// their text. Smaller text makes none of them smaller: a row or a control stays a target that can be hit.
    ///
    /// Those sizes are whole points, as the widths of texts are: a part that adds one to the width of its text asks for a
    /// box with its edges on pixels, and the text in it is not cut.
    func scaled(by scale: Double, step: Double = 1) -> Theme {
        guard scale != 1 || step != 1 else { return self }
        let (text, size) = (scale * step, max(scale, 1) * max(step, 1))
        var values = values
        for (name, value) in values {
            guard case .number(let number) = value else { continue }
            if TokenNames.textSizes.contains(name) {
                values[name] = .number(number * text)
            } else if size > 1, name.hasPrefix(TokenNames.sizePrefix) || name.hasPrefix(TokenNames.appSizePrefix) {
                // What the product of two such numbers is off by does not count as a part of a point.
                values[name] = .number((number * size - 1e-6).rounded(.up))
            }
        }
        return Theme(name: self.name, scheme: scheme, values: values)
    }

    /// This theme with more contrast, for a theme that has no contrast twin (spec section 9).
    func corrected() -> Theme {
        var values = values
        let (ink, window) = (self[.ink], self[.bg])
        for (token, floor) in [(Token<Color>.muted, Floors.strongText), (.edge, Floors.text), (.line, Floors.text)] {
            let start = self[token]
            // Small even steps toward the text colour; the first that reaches the floor is taken.
            let steps = (0...Floors.correctionSteps).lazy.map {
                start.mixed(with: ink, by: Double($0) / Double(Floors.correctionSteps))
            }
            values[token.name] = .color(steps.first { $0.over(window).contrast(with: window) >= floor } ?? ink)
        }
        return Theme(name: name, scheme: scheme, values: values)
    }
}
