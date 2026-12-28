import CoreGraphics

/// What a part says of itself in the status line's hint and in its tooltip (CONTROLS, "Hint", "Tooltip"): its
/// name, its key and one line on what it will do.
struct Told: Equatable {
    var name: String
    var key: Key?
    var line: String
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
/// Cost: one node. It is drawn again when what it says changes, and at no other time.
public struct Hint: BuiltIn {
    let own: Reading<String>?

    /// A hint with the app's own line for the time no control has anything to say.
    public init(_ own: Reading<String>? = nil) { self.own = own }

    func node() -> Node { HintNode(own) }
}

@MainActor final class HintNode: Node {
    /// The name stands at the leading edge.
    override var mirrorsInside: Bool { true }

    private let own: Reading<String>?
    /// The texts as they were cut to their room: searched for once, not at every draw (spec section 15).
    private var cut = (name: FittedText(), line: FittedText())
    private var ownWatch: Watch?
    private var hintWatch: Watch?
    /// What it shows now. The app's own line has no name.
    private(set) var shown = Told(name: "", key: nil, line: "")

    init(_ own: Reading<String>?) {
        self.own = own
        super.init()
        shown.line = own?.value ?? ""
        ownWatch = own?.watch { [weak self] in self?.ownChanged() }
    }

    override func joined() {
        hintWatch = surface?.watchHints { [weak self] in self?.settle() }
        settle()
    }

    private var ownLine: String {
        guard let own else { return "" }
        return surface?.look.written(own.value) ?? own.value
    }

    // "Status line messages … are announced to the screen reader without stealing focus."
    private func ownChanged() {
        if !ownLine.isEmpty { surface?.say(ownLine, now: false) }
        surface?.ownLineIsNews = !ownLine.isEmpty
        settle()
    }

    private func settle() {
        // The app's own line comes first; the library's own, a problem of the settings file, where it is empty.
        let rest = ownLine.isEmpty ? surface?.notice ?? "" : ownLine
        let new = surface?.toldNow ?? Told(name: "", key: nil, line: rest)
        guard new != shown else { return }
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
    /// section 10). It is spoken as written. A line without a name is shown as it is: the app's own, or the
    /// whole of a text that was cut, which may be the user's.
    var line: String { shown.name.isEmpty ? shown.line : surface?.look.shown(shown.line) ?? shown.line }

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
            shown.name.isEmpty || shown.line.isEmpty ? shown.name + shown.line : Words.listed(shown.name, shown.line)
        return said.isEmpty ? [] : [Item(.text, name: said, box: CGRect(origin: .zero, size: frame.size))]
    }
}
