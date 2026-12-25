import AppKit

/// The system's colour picker, for the colour field that opened it last (CONTROLS, "Colour field").
///
/// The picker is one panel for the whole app. It tells what it shows to whoever listens, so this listens
/// only from the moment a field opens it, and hands on only a colour that differs from the one before.
@MainActor final class ColorPicker: NSObject {
    private var changed: ((Color) -> Void)?
    private var last: Color?

    /// Shows the picker on `start`. `changed` is told each colour the user then sets, in sRGB, each part a
    /// whole 255th. With `shows` false the picker is made ready and not put on the screen.
    func open(from start: Color, shows: Bool, changed: @escaping (Color) -> Void) {
        let panel = NSColorPanel.shared
        // Nobody hears the panel being set to where it starts.
        self.changed = nil
        NotificationCenter.default.removeObserver(self)
        panel.showsAlpha = true
        panel.isContinuous = true
        panel.color = NSColor(srgbRed: start.red, green: start.green, blue: start.blue, alpha: start.alpha)
        last = Self.color(of: panel)
        self.changed = changed
        NotificationCenter.default.addObserver(
            self, selector: #selector(colorChanged), name: NSColorPanel.colorDidChangeNotification, object: panel)
        if shows { panel.orderFront(nil) }
    }

    private static func color(of panel: NSColorPanel) -> Color? {
        guard let color = panel.color.usingColorSpace(.sRGB) else { return nil }
        func whole(_ part: CGFloat) -> Double { (min(max(Double(part), 0), 1) * 255).rounded() / 255 }
        return Color(
            red: whole(color.redComponent), green: whole(color.greenComponent), blue: whole(color.blueComponent),
            alpha: whole(color.alphaComponent))
    }

    @objc private func colorChanged(_ note: Notification) {
        guard let new = Self.color(of: NSColorPanel.shared), new != last else { return }
        last = new
        changed?(new)
    }
}
