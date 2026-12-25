import Foundation

/// The parts of a file that every kind of token file shares.
private struct OpenedFile {
    var members: [(name: String, value: JSONValue)]
    var line: Int

    init(_ data: Data) throws(TokenProblem) {
        guard data.count <= TokenSet.largestFile else { throw TokenProblem(message: Words.fileTooLarge, line: nil) }
        let root = try JSONReader.read(data)
        guard let members = root.members else { throw TokenProblem(message: Words.fileNotObject, line: root.line) }
        self.members = members
        line = root.line
        guard let format = self["format"] else { throw TokenProblem(message: Words.noFormat, line: line) }
        guard case .number(let number) = format.kind, number >= 1, number == number.rounded(), number < 1_000_000 else {
            throw wrong("format", Words.wantsFormat, format)
        }
        // Format 1 is the only one so far. A later Mullion reads every older format (spec section 17).
        guard number == 1 else { throw TokenProblem(message: Words.newerFormat(Int(number)), line: format.line) }
    }

    /// The keys of a full set and of an app's file.
    static let setKeys: Set = ["format", "name", "note", "base", "themes"]

    subscript(name: String) -> JSONValue? { members.first { $0.name == name }?.value }

    /// Checks the `name` of a set or an app's file (it says nothing a reader uses, but a wrong value is a broken
    /// file all the same), and gives back each top-level name such a file does not have as skipped.
    fileprivate func checkedSetKeys() throws(TokenProblem) -> Skipped {
        if let name = self["name"] { _ = try checked(name, "name", as: .name) }
        var skipped = Skipped()
        for member in members where !Self.setKeys.contains(member.name) {
            skipped.add(member.name, member.value)
        }
        return skipped
    }

    func group(_ name: String) throws(TokenProblem) -> [(name: String, value: JSONValue)]? {
        try self[name]?.group(name)
    }
}

private func wrong(_ name: String, _ wants: String, _ value: JSONValue) -> TokenProblem {
    TokenProblem(message: Words.wrongValue(name, wants: wants), line: value.line)
}

/// A name is short and holds nothing that hides or breaks a line: no control, format or line-break character.
func isPlain(_ scalar: Unicode.Scalar) -> Bool {
    // Asked for every character of every name: a switch, where a list of the four kinds was an allocation each time.
    switch scalar.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: false
    default: true
    }
}

func isName(_ name: String) -> Bool {
    !name.isEmpty && name.unicodeScalars.count <= TokenNames.longestName && name.unicodeScalars.allSatisfy(isPlain)
}

/// A name from a file as a message shows it to a person: its plain start.
func shown(_ name: String) -> String {
    var plain = String.UnicodeScalarView()
    plain.append(contentsOf: name.unicodeScalars.lazy.filter(isPlain).prefix(TokenNames.longestName))
    return String(plain)
}

/// The names one file had that no version of Mullion knows: the first hundred of them. A file of nothing but
/// unknown names must not fill memory with messages.
private struct Skipped {
    private(set) var notes: [TokenProblem] = []

    mutating func add(_ name: String, _ value: JSONValue) { add(note: Words.unknownName(shown(name)), value) }

    /// A note in words of its own, for a name that is known and stands where it is not read. The words are made
    /// only for a note that is kept: a file of 100,000 unknown names costs a hundred messages, not 100,000.
    mutating func add(note message: @autoclosure () -> String, _ value: JSONValue) {
        guard notes.count < TokenSet.mostNotes else { return }
        notes.append(TokenProblem(message: message(), line: value.line))
    }

    /// These notes after those of the files read before. When there are too many, the oldest go.
    func after(_ earlier: [TokenProblem]) -> [TokenProblem] { Array((earlier + notes).suffix(TokenSet.mostNotes)) }
}

/// Checks one value against the shape its name asks for.
private func checked(_ value: JSONValue, _ name: String, as kind: TokenKind) throws(TokenProblem) -> TokenValue {
    switch (kind, value.kind) {
    case (.length, .number(let number)) where (0...TokenNames.largestNumber).contains(number): return .number(number)
    case (.length, _): throw wrong(name, Words.wantsLength, value)
    case (.size, .number(let number)) where number > 0 && number <= TokenNames.largestNumber: return .number(number)
    case (.size, _): throw wrong(name, Words.wantsSize, value)
    case (.text, .text(let text)): return .text(text)
    case (.text, _): throw wrong(name, Words.wantsText, value)
    case (.name, .text(let text)) where isName(text): return .text(text)
    case (.name, _): throw wrong(name, Words.wantsName, value)
    case (.steps, .list(let items)):
        let steps = items.compactMap { item -> Double? in
            if case .number(let number) = item.kind, number > 0, number <= TokenNames.largestNumber {
                number
            } else {
                nil
            }
        }
        guard items.count == 4, steps.count == 4 else { throw wrong(name, Words.wantsSteps, value) }
        return .numbers(steps)
    case (.steps, _): throw wrong(name, Words.wantsSteps, value)
    case (.textCase, .text(let text)) where TextCase(rawValue: text) != nil: return .text(text)
    case (.textCase, _): throw wrong(name, Words.wantsCase, value)
    case (.windowFrame, .text(let text)) where WindowFrame(rawValue: text) != nil: return .text(text)
    case (.windowFrame, _): throw wrong(name, Words.wantsFrame, value)
    case (.ease, .text(let text)) where Ease(token: text) != nil: return .text(text)
    case (.ease, _): throw wrong(name, Words.wantsEase, value)
    case (.color, .text(let text)):
        guard let color = Color(token: text) else { throw wrong(name, Words.wantsColor, value) }
        return .color(color)
    case (.color, _): throw wrong(name, Words.wantsColor, value)
    }
}

/// An app's own value: a number, a colour, or another text. A text that starts like a colour must be one.
private func checkedAppValue(_ value: JSONValue, _ name: String) throws(TokenProblem) -> TokenValue {
    switch value.kind {
    case .number(let number) where abs(number) <= TokenNames.largestNumber: return .number(number)
    case .text(let text) where text.hasPrefix("#") || text.hasPrefix("rgba("):
        return try checked(value, name, as: .color)
    case .text(let text): return .text(text)
    default: throw wrong(name, Words.wantsAppValue, value)
    }
}

private func checkedScheme(_ value: JSONValue) throws(TokenProblem) -> Scheme {
    guard case .text(let text) = value.kind, let scheme = Scheme(rawValue: text) else {
        throw wrong("scheme", Words.wantsScheme, value)
    }
    return scheme
}

private func checkedThemeName(_ name: String, _ value: JSONValue) throws(TokenProblem) -> String {
    guard isName(name) else { throw wrong("name", Words.wantsName, value) }
    return name
}

private func isAppName(_ name: String) -> Bool {
    name.hasPrefix(TokenNames.appPrefix) && isName(name)
}

extension TokenSet {
    /// Reads a full set, such as Mullion's own `tokens.json`: `base` and `themes`.
    init(tokens data: Data) throws(TokenProblem) {
        let file = try OpenedFile(data)
        var skipped = try file.checkedSetKeys()

        var base: [String: TokenValue] = [:]
        for member in try file.group("base") ?? [] {
            if let kind = TokenNames.baseKinds[member.name] {
                base[member.name] = try checked(member.value, member.name, as: kind)
            } else {
                skipped.add(member.name, member.value)
            }
        }
        if let missing = TokenNames.base.first(where: { base[$0.name] == nil }) {
            throw TokenProblem(
                message: Words.missingName(missing.name, in: Words.base), line: file["base"]?.line ?? file.line)
        }

        var entries: [Entry] = []
        for theme in try file.group("themes") ?? [] {
            let name = try checkedThemeName(theme.name, theme.value)
            let members = try theme.value.group(name)
            var values = base
            var scheme: Scheme?
            for member in members {
                if member.name == "scheme" {
                    scheme = try checkedScheme(member.value)
                } else if TokenNames.colorSet.contains(member.name) {
                    values[member.name] = try checked(member.value, member.name, as: .color)
                } else {
                    skipped.add(member.name, member.value)
                }
            }
            let missing = TokenNames.colors.first { values[$0] == nil } ?? (scheme == nil ? "scheme" : nil)
            guard let scheme, missing == nil else {
                throw TokenProblem(
                    message: Words.missingName(missing ?? "scheme", in: Words.theme(name)), line: theme.value.line)
            }
            entries.append(Entry(theme: Theme(name: name, scheme: scheme, values: values), parent: nil))
        }
        guard !entries.isEmpty else { throw TokenProblem(message: Words.noThemes, line: file.line) }
        self.init(entries: entries, notes: skipped.notes)
    }

    /// Lays an app's own tokens file over this set (spec section 9, "An app's own names").
    ///
    /// Each name starts with `app.` and has a value in `base`, or a colour in each theme. A theme that came from
    /// a file of its own takes its parent's colour when the app's file does not name it. Add the app's file
    /// before the user's theme files, so that a theme file can change the app's names too.
    public func adding(appTokens data: Data) throws(TokenProblem) -> TokenSet {
        let file = try OpenedFile(data)
        var result = self
        var skipped = try file.checkedSetKeys()

        var base: [String: TokenValue] = [:]
        for member in try file.group("base") ?? [] {
            if TokenNames.isMullion(member.name) {
                throw TokenProblem(message: Words.mullionName(member.name), line: member.value.line)
            } else if isAppName(member.name) {
                base[member.name] = try checkedAppValue(member.value, member.name)
            } else {
                skipped.add(member.name, member.value)
            }
        }

        var colors: [String: [String: TokenValue]] = [:]  // by theme, then by name
        var colorNames: [(name: String, line: Int)] = []
        var seen: Set<String> = []
        for theme in try file.group("themes") ?? [] {
            guard entry(theme.name) != nil else {
                skipped.add(theme.name, theme.value)
                continue
            }
            for member in try theme.value.group(theme.name) {
                if TokenNames.isMullion(member.name) {
                    throw TokenProblem(message: Words.mullionName(member.name), line: member.value.line)
                } else if isAppName(member.name) {
                    guard base[member.name] == nil else {
                        throw TokenProblem(message: Words.appNameInBoth(member.name), line: member.value.line)
                    }
                    colors[theme.name, default: [:]][member.name] = try checked(member.value, member.name, as: .color)
                    if seen.insert(member.name).inserted { colorNames.append((member.name, member.value.line)) }
                } else {
                    skipped.add(member.name, member.value)
                }
            }
        }

        // A parent always comes before the themes laid over it, so its values are complete when they are asked.
        for index in result.entries.indices {
            let old = result.entries[index]
            var values = old.theme.values.merging(base) { _, new in new }
            for color in colorNames {
                let inherited = old.parent.flatMap { result.entry($0)?.theme.values[color.name] }
                guard let value = colors[old.theme.name]?[color.name] ?? inherited else {
                    throw TokenProblem(
                        message: Words.missingName(color.name, in: Words.theme(old.theme.name)), line: color.line)
                }
                values[color.name] = value
            }
            result.entries[index].theme = Theme(name: old.theme.name, scheme: old.theme.scheme, values: values)
        }
        result.notes = skipped.after(notes)
        return result
    }

    /// The same, from a file: at most 1 MB of it is read.
    public func adding(appTokensAt file: URL) throws(TokenProblem) -> TokenSet {
        try adding(appTokens: Self.contents(of: file))
    }

    /// Adds one theme from a file of its own: at most 1 MB of it is read. See `adding(theme:)`.
    public func adding(themeAt file: URL) throws(TokenProblem) -> TokenSet {
        try adding(theme: Self.contents(of: file))
    }

    /// Adds one theme from a file of its own (spec section 9, "A custom theme").
    ///
    /// The file names its `parent` and gives only what it changes: colours by name, and `base` values such as
    /// fonts or corner rounding. Without a `scheme` it keeps its parent's. A theme that fails the contrast
    /// floors still loads: ask `contrastFailures(in:)` and show them.
    public func adding(theme data: Data) throws(TokenProblem) -> TokenSet {
        let file = try OpenedFile(data)
        guard let nameValue = file["name"] else {
            throw TokenProblem(message: Words.missingName("name", in: Words.file), line: file.line)
        }
        guard case .text(let text) = nameValue.kind else { throw wrong("name", Words.wantsName, nameValue) }
        let name = try checkedThemeName(text, nameValue)
        guard entry(name) == nil else { throw TokenProblem(message: Words.themeExists(name), line: nameValue.line) }
        guard let parentValue = file["parent"] else {
            throw TokenProblem(message: Words.missingName("parent", in: Words.file), line: file.line)
        }
        guard case .text(let parentName) = parentValue.kind, let parent = entry(parentName)?.theme else {
            var parent = ""
            if case .text(let text) = parentValue.kind { parent = shown(text) }
            throw TokenProblem(message: Words.unknownParent(parent), line: parentValue.line)
        }

        var result = self
        var skipped = Skipped()
        var values = parent.values
        var scheme = parent.scheme
        /// A name the parent already has keeps its kind: a theme changes values, never what a name means.
        func change(_ member: (name: String, value: JSONValue), inBase: Bool) throws(TokenProblem) {
            let name = member.name
            if inBase, let kind = TokenNames.baseKinds[name] {
                values[name] = try checked(member.value, name, as: kind)
            } else if !inBase, TokenNames.colorSet.contains(name) {
                values[name] = try checked(member.value, name, as: .color)
            } else if isAppName(name), let old = values[name] {
                let new = try checkedAppValue(member.value, name)
                switch (old, new, inBase) {
                case (.number, .number, true), (.text, .text, true), (.color, .color, _): values[name] = new
                default: throw TokenProblem(message: Words.kindChanged(name), line: member.value.line)
                }
            } else if !inBase, TokenNames.baseKinds[name] != nil {
                skipped.add(note: Words.belongsInBase(name), member.value)
            } else if inBase, TokenNames.colorSet.contains(name) {
                skipped.add(note: Words.belongsBesideBase(name), member.value)
            } else {
                skipped.add(name, member.value)
            }
        }
        for member in file.members {
            switch member.name {
            case "format", "name", "note", "parent": continue
            case "scheme": scheme = try checkedScheme(member.value)
            case "base": for inner in try file.group("base") ?? [] { try change(inner, inBase: true) }
            default: try change(member, inBase: false)
            }
        }
        result.entries.append(Entry(theme: Theme(name: name, scheme: scheme, values: values), parent: parentName))
        result.notes = skipped.after(notes)
        return result
    }
}
