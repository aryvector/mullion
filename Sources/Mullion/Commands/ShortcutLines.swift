/// One command as a row of the shortcuts editor (CONTROLS, "Shortcuts editor").
struct ShortcutLine: Equatable {
    let id: String
    let group: String
    let name: String
    /// The keys it has with the set in use: none, one or two.
    let keys: [Key]
    /// The names of the other commands that have one of its keys. Empty where none has.
    let clash: String
}

extension CommandBook {
    /// Every command as a row, in the commands' order. With something typed, only those it finds: by a name
    /// that holds the typed letters side by side, or by a key as it is shown, such as "⌘K". Command search
    /// also finds letters that stand apart, and puts those last; a table has no last. The command `kept` is
    /// listed whatever is typed. With `only`, the commands of these ids alone are looked through. `written` looks a
    /// name up in the app's strings table.
    func lines(
        finding typed: String, keeping kept: String? = nil, only: Set<String>? = nil, written: (String) -> String
    ) -> [ShortcutLine] {
        let wanted = typed.lowercased().filter { $0 != " " }
        // A keyboard types no ⌘: a key is found by its words, in any order, "cmd shift p" as "shift cmd p",
        // and by some of them, "opt". Its signs are its words in any order too, "⌘⇧P" as "⇧⌘P".
        let short = ["cmd": "command", "ctrl": "control", "opt": "option", "alt": "option"]
        let words = Key.signsInWords(typed).lowercased().replacingOccurrences(of: "^", with: " control ")
            .split { " +-".contains($0) }.map { short[String($0)] ?? String($0) }
        func says(_ key: Key) -> Bool {
            let said = key.spoken.lowercased().split(separator: " ")
            return !words.isEmpty && words.allSatisfy { said.contains(Substring($0)) }
        }
        let match = NameMatch(typed)
        let phrase = typed.lowercased().split(separator: " ").joined(separator: " ")
        return all.compactMap { command in
            guard command.isListed else { return nil }
            if let only, command.id != kept, !only.contains(command.id) { return nil }
            let name = command.named(by: written)
            let keys = keys(of: command.id)
            guard
                wanted.isEmpty || command.id == kept
                    || (match.places(in: Array(name.lowercased())).map { $0.rank < NameMatch.Rank.spread } ?? false)
                    // Words typed as they stand in the name: "close window" finds Close Window.
                    || (phrase.contains(" ") && name.lowercased().contains(phrase))
                    || keys.contains(where: { $0.signs.lowercased().contains(wanted) })
                    || keys.contains(where: says)
            else { return nil }
            var others: [String] = []
            for key in keys {
                let sharing = resolved.clashes[Shortcuts.Spot(key: key, panel: command.panel)] ?? []
                others += sharing.filter { $0 != command.id && !others.contains($0) }
            }
            // A key the set gave away from a command it does not name shows on both rows too.
            for taken in resolved.taken where taken.by == command.id || taken.from == command.id {
                let other = taken.by == command.id ? taken.from : taken.by
                if !others.contains(other) { others.append(other) }
            }
            return ShortcutLine(
                id: command.id, group: Command.Group.title(of: command.group, written: written), name: name,
                keys: keys, clash: others.map { find($0)?.named(by: written) ?? $0 }.joined(separator: ", "))
        }
    }
}
