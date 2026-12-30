import CoreGraphics

extension Text {
    /// The text as a control: a press on it, space or return does something. For words that are read first and pressed
    /// now and then, such as the name of a row that shows it elsewhere, or "too loud at 02:41" that goes there.
    ///
    /// ```swift
    /// Text(loudest, rank: .muted, verbatim: true).onPress { goToLoudest() }.hint("goes there")
    /// ```
    ///
    /// It looks as the text does, and gets a line under it while the pointer is over it: where nothing else says that it
    /// can be pressed, use a `Button`. For a text that leads somewhere else and shows it always, use a `Link`. While the
    /// text is empty there is nothing to press and nothing to stop at. A screen reader says the text and "button".
    ///
    /// Cost: one node beside the text's own.
    /// - Parameters:
    ///   - enabled: while it reads false the text is off.
    ///   - action: what a press does.
    public func onPress(when enabled: Reading<Bool>? = nil, _ action: @escaping @MainActor () -> Void) -> any Part {
        PressedText(text: self, enabled: enabled, action: action)
    }
}

struct PressedText: BuiltIn {
    let text: Text
    let enabled: Reading<Bool>?
    let action: @MainActor () -> Void

    func node() -> Node { PressedTextNode(text.make(), when: enabled, action) }
}

/// A text that is pressed: a control without a box, as tall as a target, with the text in the middle.
@MainActor class PressedTextNode: ControlNode {
    private let text: TextNode
    private let action: @MainActor () -> Void
    /// Where the text stands in it.
    private var box = CGRect.zero

    init(_ text: TextNode, when enabled: Reading<Bool>?, _ action: @escaping @MainActor () -> Void = {}) {
        (self.text, self.action) = (text, action)
        super.init(when: enabled)
        text.enabled = enabled
        // The control says it.
        text.isSpoken = false
        if let reading = text.follows { follow(reading) }
        adopt([text])
    }

    private var isEmpty: Bool { text.words.isEmpty }

    override func valueChanged() {
        if isEmpty, hasFocus { surface?.focus(nil) }
        super.valueChanged()
    }

    override var takesPointer: Bool { !isEmpty }
    override var takesFocus: Bool { !isEmpty && super.takesFocus }
    override var wrapsItself: Bool { text.wrapsItself }
    override func act() { action() }

    /// The whole of the text, where the pointer is on it and it is cut.
    final func cutText(at point: CGPoint?) -> String? { point.flatMap { text.told(at: $0)?.line } }

    // A text that is cut is whole in its tooltip.
    override func told(at point: CGPoint?) -> Told? { super.told(at: point) ?? text.told(at: point) }

    override func ask(_ pass: LayoutPass) -> Request {
        var request = text.measure(pass)
        request.least.height = max(request.least.height, pass.theme[.sizeTarget])
        request.wanted.height = max(request.wanted.height, request.least.height)
        return request
    }

    override func arrange(_ pass: LayoutPass) {
        let tall = min(text.request.wanted.height, frame.height)
        box = CGRect(x: 0, y: pass.onPixels((frame.height - tall) / 2), width: frame.width, height: tall)
        text.place(in: box.offsetBy(dx: frame.minX, dy: frame.minY), pass)
    }

    override func narrowest(_ theme: Theme) -> Double { text.narrowest(theme) }

    /// The words themselves: where it is given more room than they need, nothing is drawn beside them.
    private var words: CGRect {
        CGRect(x: 0, y: box.minY, width: min(text.wide ?? frame.width, frame.width), height: box.height)
    }

    override var ringBox: CGRect { words }

    // The pointer over it draws a line under the words, and a press a thicker one.
    override func draw(_ painter: Painter) {
        guard !isOff, !isEmpty, isOver || isPressed else { return }
        let (words, thick) = (words, painter.theme[isPressed ? .lineFocus : .lineThin])
        painter.fill(CGRect(x: 0, y: words.maxY - thick, width: words.width, height: thick), .ink)
    }

    override var items: [Item] { isEmpty ? [] : [item(.button, name: text.words)] }
}
