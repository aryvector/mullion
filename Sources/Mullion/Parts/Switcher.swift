/// Shows other parts for each state of a value: the fields of what is selected, a line that is there only while it has
/// something to say.
///
/// ```swift
/// Panel("inspector") {
///     Switcher(selected.map { $0.kind }) { kind in
///         switch kind {
///         case .clip: ClipFields()
///         case .title: TitleFields()
///         case .none: Text("nothing selected")
///         }
///     }
/// }
/// ```
///
/// The block runs once at the start and once after each change of the value. Its parts stand under each other, as in a
/// `Column`. With no parts it takes no room, and the column or row around it leaves no gap for it.
///
/// The parts of the state before are let go of. What is to be there when they come back, such as a text or the tab in
/// front, belongs in a value of the app's; the place of a scrolled area is lost. A field that is typed in takes its
/// text first, as when it loses the keyboard, and the keyboard goes to the title of the panel around it.
///
/// Give it the kind of the thing that is shown and not the thing itself, or everything in it is built again for each.
///
/// Cost: the parts that show. Those of another state are not built, draw nothing and follow no value.
public struct Switcher<T: Equatable>: BuiltIn {
    let value: Reading<T>
    let parts: @MainActor (T) -> [any Part]

    /// The parts that the block names for what the value is now.
    public init(_ value: Reading<T>, @Parts _ parts: @escaping @MainActor (T) -> [any Part]) {
        self.value = value
        self.parts = parts
    }

    func node() -> Node {
        let line = LineNode(.down, gap: .space4, align: .start)
        line.leavesNoGap = true
        let (value, parts) = (value, parts)
        var shown = value.value
        line.adopt(parts(shown).build())
        line.acting = [
            value,
            value.watch { [weak line] in
                guard let line, value.value != shown else { return }
                line.letGoOfKeyboard()
                // What goes may set a value of the app's, as a field that takes its text, and that may change this one
                // once more: it is shown by then, or it is what is built here.
                guard value.value != shown else { return }
                shown = value.value
                // They go first: none of them answers a value that the new ones set.
                line.adopt([])
                line.adopt(parts(shown).build())
                line.surface?.itemsChanged()
            },
        ]
        return line
    }
}

extension Node {
    /// The keyboard is never left on a part that does not show: it goes to the title of the panel around it.
    fileprivate func letGoOfKeyboard() {
        guard let surface, surface.focused?.isInside(self) == true else { return }
        let around = sequence(first: parent, next: { $0?.parent }).lazy.compactMap { $0 as? PanelNode }.first
        surface.focus(around?.bar)
    }
}
