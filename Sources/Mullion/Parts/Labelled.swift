/// A control with its name drawn beside it or over it, and said once (spec section 13): the control says its
/// name to a screen reader, and the name that is drawn is not spoken a second time.
@MainActor private func labelled(_ name: String, above: Bool, when enabled: Reading<Bool>? = nil, _ part: any Part)
    -> any Part
{
    // The name is drawn as its part is: in `color.off` while the part is off.
    let label = Shaped(part: Text(name)) { node in
        (node as? TextNode)?.isSpoken = false
        (node as? TextNode)?.enabled = enabled
    }
    if above {
        return Column {
            label
            part
        }
    }
    return Row {
        label
        part
    }
}

extension Slider {
    /// The slider with its name drawn before it, or over it with `above`. A screen reader hears the name once.
    ///
    /// ```swift
    /// Slider("Opacity", number: opacity).labelled()
    /// ```
    ///
    /// Cost: one more node and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        Mullion.labelled(name, above: above, when: enabled, self)
    }
}

extension Meter {
    /// The meter with its name drawn before it, or over it with `above`. A screen reader hears the name once.
    ///
    /// ```swift
    /// Meter("Level", level: level).labelled()
    /// ```
    ///
    /// Cost: one more node and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part { Mullion.labelled(name, above: above, self) }
}

extension Choice {
    /// The choice with its name drawn before it, or over it with `above`. A screen reader hears the name once.
    ///
    /// ```swift
    /// Choice("What to export", options: ranges, selected: range, shape: .list).labelled(above: true)
    /// ```
    ///
    /// Cost: one more node and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        Mullion.labelled(name, above: above, when: enabled, self)
    }
}

extension KeyField {
    /// The field with its name drawn before it, or over it with `above`. A screen reader hears the name once.
    ///
    /// ```swift
    /// KeyField("Shortcut for split clip", key: key).labelled()
    /// ```
    ///
    /// Cost: one more node and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        Mullion.labelled(name, above: above, when: enabled, self)
    }
}
