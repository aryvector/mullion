import AppKit

// What a surface tells a screen reader (spec section 13): one element for each item of each part that
// shows, in reading order.

/// The elements made for one part, kept so that the part is the same objects to a screen reader from one
/// reading to the next: a reader that stands on a slider keeps its place while the slider changes.
struct Spoken {
    var items: [ItemElement] = []
    /// The groups its options or rows are told in, by name.
    var groups: [String: ItemElement] = [:]
}

/// A change of a part that a screen reader is told of.
enum Announced {
    case value, selection
    /// A row of a tree was unfolded or folded.
    case opened, closed
}

extension Surface {
    func itemsChanged() { elements = nil }

    package override func isAccessibilityElement() -> Bool { true }
    package override func accessibilityRole() -> NSAccessibility.Role? { .group }
    package override func accessibilityLabel() -> String? { name }
    package override func isAccessibilityEnabled() -> Bool { true }

    package override func accessibilityChildren() -> [Any]? {
        isRead = true
        if let elements { return elements }
        var made: [NSObject] = []
        var main: ItemElement?
        var next: [ObjectIdentifier: Spoken] = [:]
        // `view` is what shows of the surface here: what a scrolled area cuts off is not on screen, and is
        // not handed over as if it were.
        func read(_ node: Node, in view: CGRect) {
            let old = kept[ObjectIdentifier(node)] ?? Spoken()
            var new = Spoken()
            // The group that the options or menu items now being read belong to. It does not reach across parts.
            var group: (name: String, element: ItemElement)?
            // Its members, handed to it in one piece when the part is read: a menu of 200 rows is no 200 lists.
            var members: [(group: ItemElement, element: ItemElement)] = []
            // A part with the keyboard and no item that has it, as a list with no row selected, is told as
            // focused by its first group.
            var (first, itemFocused): (ItemElement?, Bool) = (nil, false)
            // The text view of the field with the focus speaks for the field.
            if let own = node.hostedView as? NSObject {
                made.append(own)
            } else if node === editing, let editor {
                made.append(editor)
            }
            for (place, item) in node.items.enumerated() {
                let element = place < old.items.count ? old.items[place] : ItemElement()
                new.items.append(element)
                fill(element, with: item, in: node)
                itemFocused = itemFocused || item.hasFocus
                guard element.box.intersects(view) else { continue }
                if item.isDefault, main == nil { main = element }
                guard let (name, kind) = item.role.group else {
                    group = nil
                    made.append(element)
                    continue
                }
                if group?.name != name {
                    let parent = old.groups[name] ?? ItemElement()
                    new.groups[name] = parent
                    parent.surface = self
                    parent.box = element.box
                    parent.setAccessibilityEnabled(true)
                    parent.setAccessibilityParent(self)
                    parent.setAccessibilityRole(kind)
                    parent.setAccessibilityLabel(name)
                    switch item.role {
                    case .row(_, let count, _, _, .table(let columns)):
                        parent.setAccessibilityValue(Words.table(rows: count, columns: columns))
                    case .row(_, let count, _, _, _), .menuItem(_, _, let count):
                        parent.setAccessibilityValue(Words.items(count))
                    default: parent.setAccessibilityValue(nil)
                    }
                    made.append(parent)
                    group = (name, parent)
                    first = first ?? parent
                }
                if let parent = group?.element {
                    parent.box = parent.box.union(element.box)
                    element.setAccessibilityParent(parent)
                    members.append((parent, element))
                }
            }
            for parent in new.groups.values {
                parent.setAccessibilityChildren(members.filter { $0.group === parent }.map(\.element))
                parent.setAccessibilityFocused(parent === first && node === focused && !itemFocused)
            }
            if !new.items.isEmpty { next[ObjectIdentifier(node)] = new }
            guard !node.speaksAlone else { return }
            let inner = node.clips ? view.intersection(node.frame) : view
            for child in node.children where child.frame.intersects(inner) { read(child, in: inner) }
        }
        // The window behind a dialog takes no input (CONTROLS, "Dialog"), so none of it is offered.
        if let root, overlay?.isModal != true { read(root, in: bounds) }
        if let overlay {
            let start = made.count
            read(overlay, in: bounds)
            if let dialog = overlay as? DialogNode { made[start...] = [whole(dialog, of: made[start...], &next)] }
        }
        window?.setAccessibilityDefaultButton(main)
        kept = next
        elements = made
        return made
    }

    /// A dialog as one thing, named by its question, with what it holds inside it (CONTROLS, "Dialog":
    /// "delete 3 saved elements? dialog", then the body). The question, its first part, is the name and is
    /// not told again.
    private func whole(
        _ dialog: DialogNode, of parts: ArraySlice<NSObject>, _ next: inout [ObjectIdentifier: Spoken]
    ) -> ItemElement {
        let id = ObjectIdentifier(dialog)
        let whole = kept[id]?.groups[""] ?? ItemElement()
        next[id, default: Spoken()].groups[""] = whole
        whole.surface = self
        whole.box = dialog.frame
        whole.setAccessibilityEnabled(true)
        whole.setAccessibilityParent(self)
        whole.setAccessibilityRole(.group)
        whole.setAccessibilitySubrole(.dialog)
        whole.setAccessibilityLabel(look.written(dialog.title))
        let inside = Array(parts.dropFirst())
        for part in inside { (part as? NSAccessibilityElement)?.setAccessibilityParent(whole) }
        whole.setAccessibilityChildren(inside)
        return whole
    }

    // The surface holds the keys for the part that has the focus; that part is the one told as focused.
    package override func isAccessibilityFocused() -> Bool { window?.firstResponder === self && focused == nil }

    /// The element of the part the keyboard works: the text view that is typed in, or the item that says it
    /// has the focus. The surface itself while no part has it.
    var spokenFocus: NSObject {
        if let editor, window?.firstResponder === editor { return editor }
        _ = accessibilityChildren()
        guard let focused, let spoken = kept[ObjectIdentifier(focused)] else { return self }
        return spoken.items.first { $0.isAccessibilityFocused() }
            ?? spoken.groups.values.first { $0.isAccessibilityFocused() } ?? self
    }

    /// Tells a screen reader that the keyboard went to another part, so that it follows the tab key. Nothing
    /// is made for it while nobody reads the window.
    func focusMoved() {
        if isRead { NSAccessibility.post(element: spokenFocus, notification: .focusedUIElementChanged) }
    }

    /// Tells a screen reader that a part's value changed (SPEC 13: "Changes of value are announced"): its
    /// elements say the new value, and the one with the keyboard, the item `at` or the part's first posts the
    /// change. Nothing is made while nobody reads the window.
    func announce(_ change: Announced, of node: Node, at place: Int? = nil) {
        guard isRead else { return }
        // A part made since the window was last read is laid out and read now.
        if kept[ObjectIdentifier(node)] == nil {
            layoutSubtreeIfNeeded()
            itemsChanged()
            _ = accessibilityChildren()
        }
        guard let spoken = kept[ObjectIdentifier(node)] else { return }
        let items = node.items
        for (element, item) in zip(spoken.items, items) { fill(element, with: item, in: node) }
        let chosen = place.flatMap { spoken.items.indices.contains($0) ? spoken.items[$0] : nil }
        let focused = spoken.items.first { $0.isAccessibilityFocused() }
        guard let element = chosen ?? focused ?? spoken.groups.values.first ?? spoken.items.first else { return }
        let notice: NSAccessibility.Notification =
            switch change {
            case .value: .valueChanged
            case .selection: .selectedRowsChanged
            case .opened: .rowExpanded
            case .closed: .rowCollapsed
            }
        #if DEBUG
            posted.append(notice)
        #endif
        NSAccessibility.post(element: element, notification: notice)
    }

    /// A state of on, off or some of both: the number the system's own tick boxes give (0 off, 1 on, 2 mixed),
    /// and under it the words the entry speaks (CONTROLS, "Spoken places and counts").
    private static func tell(_ element: ItemElement, _ on: Bool?, as yes: String, _ no: String) {
        element.setAccessibilityValue(on.map { $0 ? 1 : 0 } ?? 2)
        element.setAccessibilityValueDescription(on.map { $0 ? yes : no } ?? Words.mixed)
    }

    /// A number in a range, and how it is said: "60%", "-6 dB". Without a number only the words are told.
    private static func tell(_ element: ItemElement, _ now: Double?, in range: ClosedRange<Double>, as words: String) {
        element.setAccessibilityValueDescription(words)
        guard let now else { return }
        element.setAccessibilityValue(now)
        element.setAccessibilityMinValue(range.lowerBound)
        element.setAccessibilityMaxValue(range.upperBound)
    }

    /// Makes an element say what the item says now. An element that is used again says nothing it said before.
    private func fill(_ element: ItemElement, with item: Item, in node: Node) {
        element.surface = self
        element.box = node.onSurface(item.box)
        // A screen reader's press is a press of the user.
        element.press = item.press.map { press in { [weak self] in self?.answer(press) } }
        element.adjust = nil
        element.setAccessibilityParent(self)
        element.setAccessibilityLabel(item.name)
        // "The hint is part of the control's description, so nothing extra is announced."
        let hint = item.hint.isEmpty ? look.written(node.hintLine) : item.hint
        element.setAccessibilityHelp(hint.isEmpty ? nil : hint)
        element.setAccessibilityEnabled(!item.isOff)
        element.setAccessibilityFocused(item.hasFocus)
        element.setAccessibilitySubrole(nil)
        element.setAccessibilityRoleDescription(nil)
        element.setAccessibilityValue(nil)
        element.setAccessibilityValueDescription(nil)
        element.setAccessibilityMinValue(nil)
        element.setAccessibilityMaxValue(nil)
        element.setAccessibilitySelected(false)
        element.folds = false
        switch item.role {
        case .text:
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityValue(item.value)
        case .heading(let level):
            // By the system's own text for the role. AppKit's header has `NSAccessibilityHeadingRole` for it, but
            // the SDK's list of Swift names leaves that one out.
            element.setAccessibilityRole(NSAccessibility.Role(rawValue: kAXHeadingRole as String))
            // The level is the heading's value, as the system's own headings give it.
            element.setAccessibilityValue(level)
        case .option(let on, _):
            element.setAccessibilityRole(.radioButton)
            element.setAccessibilityValue(on ? 1 : 0)
            element.setAccessibilitySelected(on)
            // Its place, its state and, for a tool, its key (CONTROLS, "Choice" and "Tool strip"). How
            // VoiceOver speaks it was not tried.
            if !item.value.isEmpty { element.setAccessibilityValueDescription(item.value) }
        case .toggle(let on):
            element.setAccessibilityRole(.checkBox)
            element.setAccessibilitySubrole(.switch)
            Self.tell(element, on, as: Words.on, Words.off)
        case .tick(let on):
            element.setAccessibilityRole(.checkBox)
            Self.tell(element, on, as: Words.ticked, Words.notTicked)
        case .toggleButton(let on):
            element.setAccessibilityRole(.checkBox)
            element.setAccessibilitySubrole(.toggle)
            Self.tell(element, on, as: Words.on, Words.off)
        case .link:
            element.setAccessibilityRole(.link)
        case .button:
            element.setAccessibilityRole(.button)
            // Its key in words. How VoiceOver speaks it was not tried.
            if !item.value.isEmpty { element.setAccessibilityValue(item.value) }
        case .textField:
            element.setAccessibilityRole(.textField)
            element.setAccessibilityValue(item.value)
        case .textArea:
            element.setAccessibilityRole(.textArea)
            element.setAccessibilityValue(item.value)
        case .popUp:
            element.setAccessibilityRole(.popUpButton)
            element.setAccessibilityValue(item.value)
        case .row(let place, _, let selected, _, let kind):
            element.setAccessibilityRole(.row)
            element.setAccessibilityIndex(place)
            element.setAccessibilitySelected(selected)
            element.setAccessibilityValue(item.value)
            if case .tree(let level, let open) = kind {
                element.setAccessibilitySubrole(.outlineRow)
                // The system counts levels from 0.
                element.setAccessibilityDisclosureLevel(level - 1)
                if let open { element.setAccessibilityDisclosed(open) }
            }
        case .columnHeading(let ascending):
            // As the system's own tables tell a heading: a button that sorts.
            element.setAccessibilityRole(.button)
            element.setAccessibilitySubrole(.sortButton)
            element.setAccessibilityRoleDescription(Words.columnHeading)
            element.setAccessibilitySortDirection(ascending.map { $0 ? .ascending : .descending } ?? .unknown)
            if !item.value.isEmpty { element.setAccessibilityValue(item.value) }
        case .menuItem(let lit, _, _):
            element.setAccessibilityRole(.menuItem)
            element.setAccessibilitySelected(lit)
            if !item.value.isEmpty { element.setAccessibilityValue(item.value) }
        case .searchField:
            element.setAccessibilityRole(.textField)
            element.setAccessibilitySubrole(.searchField)
            element.setAccessibilityValue(item.value)
        case .stepper:
            element.setAccessibilityRole(.incrementor)
            element.setAccessibilityValue(item.value)
            element.adjust = item.adjust
        case .colorWell:
            element.setAccessibilityRole(.colorWell)
            element.setAccessibilityValue(item.value)
        case .slider(let now, let range):
            element.setAccessibilityRole(.slider)
            element.adjust = item.adjust
            Self.tell(element, now, in: range, as: item.value)
        case .tab(let place, let count, let selected):
            element.setAccessibilityRole(.radioButton)
            element.setAccessibilitySubrole(.tabButtonSubrole)
            element.setAccessibilityValue(selected ? 1 : 0)
            // "stage, tab, 1 of 2, selected": the place is said, selected is the state.
            element.setAccessibilityValueDescription(Words.place(place, of: count))
            element.setAccessibilitySelected(selected)
        case .menuButton(let open):
            element.setAccessibilityRole(.menuButton)
            element.setAccessibilityExpanded(open)
            element.folds = true
        case .area:
            element.setAccessibilityRole(.group)
            if !item.value.isEmpty { element.setAccessibilityValue(item.value) }
        case .group(let open):
            element.setAccessibilityRole(.group)
            element.setAccessibilityExpanded(open)
            element.folds = true
            if !item.value.isEmpty { element.setAccessibilityValue(item.value) }
        case .splitter(let now, let range):
            element.setAccessibilityRole(.splitter)
            element.adjust = item.adjust
            Self.tell(element, now, in: range, as: item.value)
        case .progress(let done):
            element.setAccessibilityRole(.progressIndicator)
            Self.tell(element, done, in: 0...1, as: item.value)
        case .level(let now, let range):
            element.setAccessibilityRole(.levelIndicator)
            Self.tell(element, now, in: range, as: item.value)
        case .image:
            element.setAccessibilityRole(.image)
            // Only a picture that is not as it should be has something to say beyond its name.
            if !item.value.isEmpty { element.setAccessibilityValue(item.value) }
        }
        if item.isSelected { element.setAccessibilitySelected(true) }
    }
}
