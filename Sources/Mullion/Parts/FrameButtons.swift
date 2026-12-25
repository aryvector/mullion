import AppKit

/// One of the three square line buttons that end the title bar of a drawn frame (CONTROLS, "Title bar"):
/// `size.target` wide, with the states of a bare button; close turns to `color.bad` under the pointer. Each does
/// what the system's button of that name does, through the same calls of the window.
@MainActor final class FrameButtonNode: ControlNode {
    enum Kind {
        case minimise, zoom, close
    }

    let kind: Kind

    init(_ kind: Kind, when enabled: Reading<Bool>? = nil) {
        self.kind = kind
        super.init(when: enabled)
    }

    // The system's three buttons are not stops of the keyboard either: their keys are ⌘M, ⌘W and the window menu.
    override var takesFocus: Bool { false }

    override func act() {
        guard let window = surface?.window else { return }
        switch kind {
        case .minimise: window.performMiniaturize(nil)
        // In full screen the system's green button takes the window out of it.
        case .zoom: window.styleMask.contains(.fullScreen) ? window.toggleFullScreen(nil) : window.performZoom(nil)
        case .close: window.performClose(nil)
        }
    }

    override func ask(_ pass: LayoutPass) -> Request {
        let side = pass.theme[.sizeTarget]
        return Request(least: CGSize(width: side, height: side), wanted: CGSize(width: side, height: side))
    }

    override func draw(_ painter: Painter) {
        let theme = painter.theme
        let box = CGRect(origin: .zero, size: frame.size)
        let warns = kind == .close && (isOver || isPressed)
        if isPressed { painter.fill(box, .track) } else if isOver { painter.fill(box, .tint) }
        if isOver || isPressed { painter.outline(box, warns ? .bad : .ink) }
        let ink: Token<Color> = isOff ? .off : warns ? .bad : .ink
        // Held, its mark stands a thin line lower: a state is never shown by colour alone.
        let side = theme[.sizeIcon]
        let middle = box.midY + (isPressed ? theme[.lineThin] : 0)
        painter.stroke(
            icon.strokes, grid: IconShapes.grid,
            in: CGRect(x: box.midX - side / 2, y: middle - side / 2, width: side, height: side), ink)
    }

    private var icon: Icon.Name {
        switch kind {
        case .minimise: .minimise
        case .zoom: .zoom
        case .close: .close
        }
    }

    /// "Spoken as 'minimise, button', 'zoom, button', 'close, button'."
    var name: String {
        switch kind {
        case .minimise: Words.minimise
        case .zoom: Words.zoom
        case .close: Words.close
        }
    }

    override var items: [Item] { [item(.button, name: name)] }
}
