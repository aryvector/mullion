import CoreGraphics

/// What a part says of itself in the status line's hint and in its tooltip (CONTROLS, "Hint", "Tooltip"): its
/// name, its key and one line on what it will do.
struct Told: Equatable {
    var name: String
    var key: Key?
    var line: String
    /// True where the line may be the user's own words, such as the whole of a text that was cut: it is then shown as it is
    /// written, and else in the theme's case.
    var isVerbatim = false
}

extension Part {
    /// The same part with one line on what it will do, for the status line's hint, its tooltip and a
    /// screen reader's help.
    ///
    /// ```swift
    /// Button("add") { add() }.hint("puts a new task at the end of the list")
    /// ```
    ///
    /// A part made from a command has the command's hint without this. After `labelled()` the line is the control's too.
    ///
    /// Cost: the line itself. Nothing is drawn or measured for it until the pointer rests on the part.
    public func hint(_ line: String) -> any Part {
        Shaped(part: self) {
            $0.hintLine = line
            $0.control.hintLine = line
        }
    }
}

/// The hint of a status line (spec section 14; CONTROLS, "Hint").
///
/// ```swift
/// Row {
///     Hint()
///     Spacer()
/// }
/// ```
///
/// It shows, in bold, the name of the control under the pointer or with the focus, and then what it will
/// do. With no such control it shows the app's own line: give it a value, and what the value says is shown
/// there and announced to a screen reader when it changes, without taking the focus. A new line is shown at once,
/// whatever the pointer rests on, until the pointer moves or tab goes on. It is one line high and cuts what does
/// not fit.
///
/// The app's line can begin with a bold word of its own, as a control's does with its name. Set the word before the line:
/// a new line is announced with it, and a new word alone is not.
///
/// ```swift
/// Hint(line, name: did)   // did: "undid", line: "delete 17:05"
/// ```
///
/// The app's line is shown as it is written, since it may hold a name of the user's. A sentence that is all the app's own is
/// shown in the theme's case, as every label is, while `verbatim` reads false. Set it before the line, as the word.
///
/// Cost: one node. It is drawn again when what it says changes, and at no other time.
public struct Hint: BuiltIn {
    let own: Reading<String>?
    let name: Reading<String>?
    let verbatim: Reading<Bool>?

    /// A hint with the app's own line for the time no control has anything to say.
    /// - Parameters:
    ///   - name: what stands before that line in bold. Nothing where it is empty.
    ///   - verbatim: false while that line is a sentence of the app's, shown in the theme's case. Left out, every line is
    ///     shown as it is written.
    public init(_ own: Reading<String>? = nil, name: Reading<String>? = nil, verbatim: Reading<Bool>? = nil) {
        (self.own, self.name, self.verbatim) = (own, name, verbatim)
    }

    func node() -> Node { HintNode(own, name, verbatim) }
}

@MainActor final class HintNode: Node {
    /// The name stands at the leading edge.
    override var mirrorsInside: Bool { true }

    private let own: Reading<String>?
    private let ownName: Reading<String>?
    private let ownVerbatim: Reading<Bool>?
    /// The texts as they were cut to their room: searched for once, not at every draw (spec section 15).
    private var cut = (name: FittedText(), line: FittedText())
    private var ownWatches: [Watch] = []
    private var hintWatch: Watch?
    /// What it shows now. The app's own line has the name the app gave it, or none.
    private(set) var shown = Told(name: "", key: nil, line: "")
    /// True while it shows the app's own line or the library's, and nothing of a control.
    private var isOwn = true

    init(_ own: Reading<String>?, _ ownName: Reading<String>? = nil, _ ownVerbatim: Reading<Bool>? = nil) {
        (self.own, self.ownName, self.ownVerbatim) = (own, ownName, ownVerbatim)
        super.init()
        shown.line = own?.value ?? ""
        ownWatches = [
            own?.watch { [weak self] in self?.ownChanged() }, ownName?.watch { [weak self] in self?.settle() },
            ownVerbatim?.watch { [weak self] in self?.settle() },
        ].compactMap(\.self)
    }

    override func joined() {
        hintWatch = surface?.watchHints { [weak self] in self?.settle() }
        settle()
    }

    private var ownLine: String {
        guard let own else { return "" }
        return surface?.look.written(own.value) ?? own.value
    }

    /// The app's own line with its name. Without a line there is no name either.
    private var ownTold: Told {
        let name = ownLine.isEmpty ? "" : ownName?.value ?? ""
        return Told(
            name: surface?.look.written(name) ?? name, key: nil, line: ownLine, isVerbatim: ownVerbatim?.value ?? true)
    }

    /// The app's line as it is read: "undid delete 17:05".
    private static func said(_ own: Told) -> String { own.name.isEmpty ? own.line : own.name + " " + own.line }

    // "Status line messages … are announced to the screen reader without stealing focus."
    private func ownChanged() {
        if !ownLine.isEmpty { surface?.say(Self.said(ownTold), now: false) }
        surface?.ownLineIsNews = !ownLine.isEmpty
        if !ownLine.isEmpty { surface?.refused = nil }
        settle()
    }

    private func settle() {
        // The app's own line comes first; the library's own, a problem of the settings file, where it is empty.
        let rest = ownLine.isEmpty ? Told(name: "", key: nil, line: surface?.notice ?? "", isVerbatim: true) : ownTold
        let control = surface?.toldNow
        let new = control ?? rest
        guard new != shown || isOwn != (control == nil) else { return }
        isOwn = control == nil
        if new.line == surface?.notice, !new.line.isEmpty, new.line != saidNotice {
            saidNotice = new.line
            surface?.say(new.line, now: false)
        }
        shown = new
        changed()
    }

    /// The library's own line that was spoken last: it is said once, not each time the pointer leaves a part.
    private var saidNotice = ""

    override var paints: Bool { true }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    // "Never grows the status line": one line, whatever it says.
    override func ask(_ pass: LayoutPass) -> Request {
        let tall = pass.theme.lineHeight(.textSmall)
        return Request(least: CGSize(width: 0, height: tall), wanted: CGSize(width: 0, height: tall))
    }

    override func draw(_ painter: Painter) {
        let name = surface?.look.shown(shown.name) ?? shown.name
        let fitted = cut.name(name, to: frame.width, size: .textSmall, painter)
        painter.text(fitted, at: .zero, size: .textSmall, bold: true)
        let start = name.isEmpty ? 0 : painter.width(of: fitted, size: .textSmall, bold: true) + painter.theme[.space3]
        guard start < frame.width, !shown.line.isEmpty else { return }
        let shownLine = cut.line(line, to: frame.width - start, size: .textSmall, painter)
        painter.text(shownLine, at: CGPoint(x: start, y: 0), size: .textSmall, .muted)
    }

    /// The line on what the control will do, as it is drawn: in the theme's case, as the name is (spec
    /// section 10). It is spoken as written. One that may be the user's words is shown as it is.
    var line: String { shown.isVerbatim ? shown.line : surface?.look.shown(shown.line) ?? shown.line }

    // "Text that does not fit is cut … The full text is in the tooltip" (spec section 10).
    override func told(at point: CGPoint?) -> Told? {
        guard point != nil, let look = surface?.look else { return nil }
        let theme = look.theme
        func wide(_ text: String, bold: Bool = false, kept: Bool = true) -> Double {
            look.fonts.width(of: text, family: theme[.fontMono], size: theme[.textSmall], bold: bold, kept: kept)
        }
        let name = look.shown(shown.name)
        let start = name.isEmpty ? 0 : wide(name, bold: true) + theme[.space3]
        let shownLine = cut.line(line, to: frame.width - start, size: theme[.textSmall]) { wide($0, kept: false) }
        return shownLine == line ? nil : shown
    }

    override var items: [Item] {
        let said =
            isOwn
            ? Self.said(shown)
            : shown.name.isEmpty || shown.line.isEmpty ? shown.name + shown.line : Words.listed(shown.name, shown.line)
        return said.isEmpty ? [] : [Item(.text, name: said, box: CGRect(origin: .zero, size: frame.size))]
    }
}
