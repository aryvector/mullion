import CoreGraphics

// The panels of a window, as the commands of spec section 8 reach them: "next panel, previous panel, fold".

extension Surface {
    /// The panels that show, in reading order.
    var panels: [PanelNode] { root?.panels ?? [] }

    /// The panels the keyboard is in, on the title or on one of the parts, the nearest first: a panel may stand
    /// inside another.
    var panelsAroundFocus: [PanelNode] {
        var found: [PanelNode] = []
        var around = focused
        while let node = around {
            if let panel = node as? PanelNode { found.append(panel) }
            around = node.parent
        }
        return found
    }

    /// The nearest of them.
    var panelWithFocus: PanelNode? { panelsAroundFocus.first }

    /// Whether the keyboard is inside the panel of this id: its commands run then (spec section 7).
    func hasFocus(in panel: String) -> Bool { panelsAroundFocus.contains { $0.panel.id == panel } }

    /// Gives the keyboard to the title of the next panel, or of the one before, and round again. With the
    /// keyboard in no panel, to the first or the last.
    func focusPanel(forward: Bool) -> Bool {
        let all = panels
        guard !all.isEmpty else { return false }
        let now = panelWithFocus.flatMap { panel in all.firstIndex { $0 === panel } }
        let next = now.map { ($0 + (forward ? 1 : all.count - 1)) % all.count } ?? (forward ? 0 : all.count - 1)
        focus(all[next].bar)
        return true
    }
}
