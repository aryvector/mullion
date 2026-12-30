/// What an app hangs on a part beside its look: work that runs when a value changes, and the keyboard.
extension Part {
    /// The same part, with work that runs after each change of a value while the part is in a window.
    ///
    /// ```swift
    /// editor.onChange(of: zoom) { zoom in timeline.fit(to: zoom) }
    /// ```
    ///
    /// It does not run for the value there is as the part appears. In a panel that is folded or hidden, or behind
    /// another tab, it does not run: hang it on a part that always shows, as the window's first. To work one value out
    /// from another, `Reading.map` is simpler, and can not be forgotten.
    ///
    /// Cost: nothing between changes.
    public func onChange<T>(of value: Reading<T>, _ act: @escaping @MainActor (T) -> Void) -> any Part {
        Shaped(part: self) { [value] node in
            node.acting.append(value)
            node.acting.append(
                value.watch { [weak node, weak value] in
                    guard node?.surface != nil, let value else { return }
                    act(value.value)
                })
        }
    }

    /// The same part, with work that runs when it comes on screen, with true, and when it goes off, with false. For what
    /// must not go on unseen, as a microphone that a meter listens to.
    ///
    /// ```swift
    /// Hosted("level", view: meter).onScreen { shows in if shows { microphone.open() } else { microphone.close() } }
    /// ```
    ///
    /// It is off screen while its window is closed, minimised, hidden with the app, on another desktop or wholly behind
    /// other windows; in a panel that is folded, hidden or behind another tab; in a workspace that does not show; where it
    /// is scrolled out of sight; and once it is gone. A part of no size never comes on screen. The two are told in turn,
    /// the first with true.
    ///
    /// Cost: one look at its box in each layout of the window.
    public func onScreen(_ tell: @escaping @MainActor (Bool) -> Void) -> any Part {
        Shaped(part: self) { $0.acting.append(OnScreen($0, tell)) }
    }

    /// The same part, whose fields of one line give the keyboard back on return: once the text is taken, it goes to the part
    /// that had it before it came into one of them. For the fields beside a thing that is worked on with keys, such as an
    /// inspector beside a timeline: after return, space plays again. A text with a problem keeps the keyboard. Return ends
    /// there and presses no main button.
    ///
    /// ```swift
    /// Panel("Inspector", id: "inspector") {
    ///     Form { NumberField("Opacity", number: opacity, unit: "%") }.leavesOnReturn()
    /// }
    /// ```
    ///
    /// Cost: one byte, and a walk up the tree when the keyboard moves.
    public func leavesOnReturn() -> any Part { Shaped(part: self) { $0.givesBackOnReturn = true } }

    /// The same part, which takes the keyboard when a value becomes true: the first part in it that the keyboard stops
    /// at, as the first field of a form. The value goes back to false by itself, so that it can ask again.
    ///
    /// ```swift
    /// let asksForName = Value(false, undo: false)
    /// TextField("Name", text: name).takesKeyboard(when: asksForName)
    /// // in the command "new project":
    /// asksForName.value = true
    /// ```
    ///
    /// A value that is true already as the part appears counts too: the command may open the panel or the dialog in the
    /// same step.
    ///
    /// Cost: nothing between changes.
    public func takesKeyboard(when value: Value<Bool>) -> any Part {
        Shaped(part: self) { node in
            node.askedByValue = value
            node.acting.append(value.watch { [weak node] in node?.askForKeyboard() })
        }
    }

    /// The same part, whose menu opens when a value becomes true: the menu of the first button or select in it, or the
    /// one it was given with `menu(_:)`. The value goes back to false by itself, so that it can ask again.
    ///
    /// ```swift
    /// let addsElement = Value(false, undo: false)
    /// Button("Add", icon: .add, menu: Menu(["add.text", "add.box"])).opensMenu(when: addsElement)
    /// // in the command "add an element", with a key of its own:
    /// addsElement.value = true
    /// ```
    ///
    /// The menu opens where a press opens it, and has the keys while it is open. Then the keyboard is where it was, but
    /// for a select, which keeps it. A value that is true already as the part appears counts too. A button or a
    /// select that is off opens none of its own, and nothing opens behind an open dialog.
    ///
    /// A letter or a digit that starts none of the names in a button's menu closes the menu and goes to the part that has the
    /// keyboard, so that a time can be typed where a menu of its forms is open.
    ///
    /// Cost: nothing between changes.
    public func opensMenu(when value: Value<Bool>) -> any Part {
        Shaped(part: self) { node in
            node.menuAskedByValue = value
            node.acting.append(value.watch { [weak node] in node?.askForMenu() })
        }
    }

    /// The same part, which comes into view when a press or a key in the same scrolled area changed a value: for what stands
    /// under a list and follows the row that was chosen.
    ///
    /// ```swift
    /// Scroll {
    ///     List(properties, selected: chosen, named: "Properties") { Text($0.name) }.height(.fixed(300))
    ///     Switcher(chosen) { field(for: $0) }.comesIntoView(with: chosen)
    /// }
    /// ```
    ///
    /// The areas around it move no further than it takes to show it whole, and what was pressed stays in sight, of a list the
    /// row. They move once the press is over, and in a list that opens its rows by a double click once no second click can
    /// come. A value that is changed from elsewhere, by the app or by a press in another panel, moves nothing.
    ///
    /// Cost: nothing between changes.
    public func comesIntoView<T>(with value: Reading<T>) -> any Part {
        Shaped(part: self) { [value] node in
            node.acting.append(value)
            node.acting.append(
                value.watch { [weak node] in
                    guard let node else { return }
                    node.surface?.bringIntoView(node)
                })
        }
    }
}

/// Tells an app that a part came on screen or went off.
@MainActor final class OnScreen {
    private weak var node: Node?
    private let tell: @MainActor (Bool) -> Void
    private var isOn = false

    init(_ node: Node, _ tell: @escaping @MainActor (Bool) -> Void) { (self.node, self.tell) = (node, tell) }

    /// Looks again: on a surface that shows, whether something of the part's box does.
    func look() {
        var isOn = false
        if let node, let surface = node.surface, surface.beats.isShowing {
            isOn = !node.frame.intersection(surface.view(of: node)).isEmpty
        }
        guard isOn != self.isOn else { return }
        self.isOn = isOn
        tell(isOn)
    }
}
