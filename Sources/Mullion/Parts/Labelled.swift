/// A name that is drawn and not spoken, in `color.off` while its part is off.
@MainActor private func drawn(_ name: String, rank: Rank = .ink, when enabled: Reading<Bool>?) -> any Part {
    Shaped(part: Text(name, rank: rank)) { node in
        (node as? TextNode)?.isSpoken = false
        (node as? TextNode)?.enabled = enabled
    }
}

/// A control with its name drawn beside it or over it, and said once (spec section 13): the control says its
/// name to a screen reader, and the name that is drawn is not spoken a second time.
@MainActor private func labelled(_ name: String, above: Bool, when enabled: Reading<Bool>? = nil, _ part: any Part)
    -> any Part
{
    if above {
        // Muted, as the label over a field is.
        return named(
            Column {
                drawn(name, rank: .muted, when: enabled)
                part
            })
    }
    return named(
        Row {
            drawn(name, when: enabled)
            part
        })
}

/// The line of a name and its control, so that what is said of the line is said of the control.
@MainActor private func named(_ line: any Part) -> any Part {
    Shaped(part: line) { ($0 as? LineNode)?.isLabelled = true }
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

/// A field that is typed in or opens a menu, its label beside its box. The label stays there while a problem shows under the box.
@MainActor private func beside(_ label: String, when enabled: Reading<Bool>?, _ field: any Part) -> any Part {
    named(
        Row(align: .start) {
            Row { drawn(label, when: enabled) }.height(.fixed(.sizeTarget))
            field
        })
}

extension TextField {
    /// The field with its label drawn before it and not over it, as in a panel's title bar, where a line over the field
    /// has no room. With `above` it is the field as it is. A screen reader hears the name once.
    ///
    /// ```swift
    /// TextField("Stretch to", text: length).labelled()
    /// ```
    ///
    /// Cost: two more nodes and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        guard !above else { return self }
        var field = self
        field.showsLabel = false
        return beside(label, when: enabled, field)
    }

    /// The field without its label drawn, for a row whose name stands before it already. A screen reader still
    /// hears the label.
    ///
    /// ```swift
    /// TextField("Search in", text: folder).unlabelled()
    /// ```
    ///
    /// Cost: a line of text less than the field itself.
    public func unlabelled() -> any Part {
        var field = self
        field.showsLabel = false
        return field
    }
}

extension NumberField {
    /// The field with its label drawn before it and not over it, as in a panel's title bar, where a line over the field
    /// has no room. With `above` it is the field as it is. A screen reader hears the name once.
    ///
    /// ```swift
    /// NumberField("Speed", number: speed, unit: "%").labelled()
    /// ```
    ///
    /// Cost: two more nodes and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        guard !above else { return self }
        var field = self
        field.showsLabel = false
        return beside(label, when: enabled, field)
    }

    /// The field without its label drawn, for a row whose name stands before it already. A screen reader still
    /// hears the label.
    ///
    /// ```swift
    /// NumberField("Height", number: height, unit: "px").unlabelled()
    /// ```
    ///
    /// Cost: a line of text less than the field itself.
    public func unlabelled() -> any Part {
        var field = self
        field.showsLabel = false
        return field
    }
}

extension Select {
    /// The select with its label drawn before it and not over it. With `above` it is the select as it is. A screen reader
    /// hears the name once.
    ///
    /// ```swift
    /// Select("Case", options: ["As written", "Lowercase"], selected: textCase).labelled()
    /// ```
    ///
    /// Cost: two more nodes and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        guard !above else { return self }
        var field = self
        field.showsLabel = false
        return beside(label, when: enabled, field)
    }

    /// The select without its label drawn, for a row whose name stands before it already. A screen reader still
    /// hears the label.
    ///
    /// ```swift
    /// Select("Own layout", options: names, selected: layout).unlabelled()
    /// ```
    ///
    /// Cost: a line of text less than the select itself.
    public func unlabelled() -> any Part {
        var field = self
        field.showsLabel = false
        return field
    }
}

extension ColorField {
    /// The field with its label drawn before it and not over it. With `above` it is the field as it is. A screen reader
    /// hears the name once.
    ///
    /// ```swift
    /// ColorField("Fill", color: fill).labelled()
    /// ```
    ///
    /// Cost: two more nodes and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        guard !above else { return self }
        var field = self
        field.showsLabel = false
        return beside(label, when: enabled, field)
    }

    /// The field without its label drawn, for a row whose name stands before it already. A screen reader still
    /// hears the label.
    ///
    /// ```swift
    /// ColorField("Second color", color: second).unlabelled()
    /// ```
    ///
    /// Cost: a line of text less than the field itself.
    public func unlabelled() -> any Part {
        var field = self
        field.showsLabel = false
        return field
    }
}

extension TextArea {
    /// The area with its label drawn before it and not over it. With `above` it is the area as it is. A screen reader
    /// hears the name once.
    ///
    /// ```swift
    /// TextArea("Notes", text: notes).labelled()
    /// ```
    ///
    /// Cost: two more nodes and a line of text, laid out once.
    public func labelled(above: Bool = false) -> any Part {
        guard !above else { return self }
        var field = self
        field.showsLabel = false
        return beside(label, when: enabled, field)
    }
}
