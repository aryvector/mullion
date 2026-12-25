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
}
