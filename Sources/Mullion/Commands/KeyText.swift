// A key as a shortcut file writes it (spec section 7: "Shortcut sets are named lists of id and keys in one
// readable text file"): the signs of the held keys in the system's order, then the key. `⇧⌘Z`, `⌃return`, `F5`,
// `space`. The names are the same in every language, as an id is.
extension Key {
    /// No key is written with more characters: four signs and the longest name.
    static let longestWritten = 20

    var written: String {
        let key: String
        switch base {
        case .character(" "): key = Named.space.written
        case .character(let character):
            // A capital where the letter has one of its own: ß, ı and µ have none that leads back to them.
            let capital = character.uppercased()
            key = capital.count == 1 && capital.lowercased() == String(character) ? capital : String(character)
        case .function(let number): key = "F\(number)"
        case .named(let named): key = named.written
        }
        return heldWritten + key
    }

    /// The key a file wrote. Nil for a text that names no key: the file is not trusted.
    init?(written text: String) {
        guard text.count <= Self.longestWritten else { return nil }
        var held: Held = []
        var rest = Substring(text)
        // A sign written twice is not taken, and the last character is always the key.
        while rest.count > 1, let first = rest.first, let sign = Self.heldOrder.first(where: { $0.sign == first }),
            !held.contains(sign.held)
        {
            held.insert(sign.held)
            rest = rest.dropFirst()
        }
        let name = rest.lowercased()
        // By its name, or by its sign as the editor shows it: who writes a file by hand writes what they see.
        if let named = Named.allCases.first(where: { $0.written == name || $0.sign == name }) {
            self.init(.named(named), held)
        } else if name.hasPrefix("f"), let number = Int(name.dropFirst()), (1...12).contains(number),
            name == "f\(number)"
        {
            self.init(.function(number), held)
        } else if rest.count == 1, let key = rest.first, !Self.heldSigns.contains(key), Self.isPlain(key) {
            self.init(key, held)
        } else {
            return nil
        }
    }

    /// True for a character a key can stand for: one that shows, and is no space.
    private static func isPlain(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy {
            switch $0.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator,
                .spaceSeparator:
                false
            default: true
            }
        }
    }
}

extension Key.Named {
    /// The name a shortcut file writes for this key.
    var written: String {
        switch self {
        case .return: "return"
        case .keypadEnter: "enter"
        case .tab: "tab"
        case .space: "space"
        case .delete: "delete"
        case .forwardDelete: "forwarddelete"
        case .escape: "escape"
        case .left: "left"
        case .right: "right"
        case .up: "up"
        case .down: "down"
        case .home: "home"
        case .end: "end"
        case .pageUp: "pageup"
        case .pageDown: "pagedown"
        }
    }
}
