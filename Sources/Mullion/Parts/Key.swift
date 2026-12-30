import CoreGraphics

/// One key of the keyboard, with the keys held beside it (spec section 7).
///
/// ```swift
/// let save = Key.command("s")
/// let redo = Key("z", [.command, .shift])
/// let next = Key.tab.holding(.control)
/// ```
///
/// A key says how it is shown, in the system's own signs, and how it is spoken.
///
/// Cost: a few bytes.
public struct Key: Hashable, Sendable {
    /// The keys held while another is pressed.
    ///
    /// ```swift
    /// Key("p", [.command, .shift])
    /// ```
    ///
    /// Cost: one byte.
    public struct Held: OptionSet, Hashable, Sendable {
        /// The set as bits.
        public let rawValue: UInt8
        /// The four keys, as a set.
        public init(rawValue: UInt8) { self.rawValue = rawValue & 0b1111 }
        /// ⌃
        public static let control = Held(rawValue: 1)
        /// ⌥
        public static let option = Held(rawValue: 2)
        /// ⇧
        public static let shift = Held(rawValue: 4)
        /// ⌘
        public static let command = Held(rawValue: 8)
    }

    enum Base: Hashable, Sendable {
        case character(Character)
        case named(Named)
        case function(Int)
    }

    enum Named: Hashable, Sendable, CaseIterable {
        case `return`, keypadEnter, tab, space, delete, forwardDelete, escape
        case left, right, up, down, home, end, pageUp, pageDown
    }

    let base: Base
    let held: Held

    /// The key that types this character, with these keys held. A letter is the same key in either case.
    public init(_ character: Character, _ held: Held = []) {
        base = .character(Character(character.lowercased()))
        self.held = held
    }

    init(_ base: Base, _ held: Held = []) {
        self.base = base
        self.held = held
    }

    /// Left for right and right for left, with the same keys held: the key as a part reads it whose inside is
    /// turned round in a right-to-left window.
    var turned: Key {
        switch base {
        case .named(.left): Key(.named(.right), held)
        case .named(.right): Key(.named(.left), held)
        default: self
        }
    }

    /// This character with ⌘ held: `.command("n")`.
    public static func command(_ character: Character) -> Key { Key(character, .command) }

    /// The same key with these keys held as well.
    public func holding(_ more: Held) -> Key { Key(base, held.union(more)) }

    /// The return key.
    public static let `return` = Key(.named(.return))
    /// The enter key of the number pad.
    public static let keypadEnter = Key(.named(.keypadEnter))
    /// The tab key.
    public static let tab = Key(.named(.tab))
    /// The space bar.
    public static let space = Key(.named(.space))
    /// The delete key, which removes what is before the cursor.
    public static let delete = Key(.named(.delete))
    /// The key that removes what is after the cursor.
    public static let forwardDelete = Key(.named(.forwardDelete))
    /// The escape key.
    public static let escape = Key(.named(.escape))
    /// The left arrow.
    public static let left = Key(.named(.left))
    /// The right arrow.
    public static let right = Key(.named(.right))
    /// The up arrow.
    public static let up = Key(.named(.up))
    /// The down arrow.
    public static let down = Key(.named(.down))
    /// The home key.
    public static let home = Key(.named(.home))
    /// The end key.
    public static let end = Key(.named(.end))
    /// The page up key.
    public static let pageUp = Key(.named(.pageUp))
    /// The page down key.
    public static let pageDown = Key(.named(.pageDown))
    /// A function key, F1 to F12. Another number is taken as the nearer of the two.
    public static func function(_ number: Int) -> Key { Key(.function(min(max(number, 1), 12))) }

    /// The held keys with their signs, in the order the system writes them: ⌃ ⌥ ⇧ ⌘.
    static let heldOrder: [(held: Held, sign: Character)] = [
        (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]

    /// The signs of the held keys. A letter that follows one in a text is a key's name.
    static let heldSigns = Set(heldOrder.map(\.sign))

    /// The signs of the keys held with this one.
    var heldWritten: String { String(Self.heldOrder.filter { held.contains($0.held) }.map(\.sign)) }

    /// The words of the keys held with this one, in the same order.
    private var heldWords: [String] {
        [
            (Held.control, Words.keyControl), (.option, Words.keyOption), (.shift, Words.keyShift),
            (.command, Words.keyCommand),
        ].filter { held.contains($0.0) }.map(\.1)
    }

    /// A text with each sign of a key as its words, "⌘⇧P" as " command  shift P": a key is then found by its
    /// signs in any order, and by signs and words mixed.
    static func signsInWords(_ text: String) -> String {
        let held = heldOrder.map { (String($0.sign), Key(" ", $0.held).heldWords.joined()) }
        return (held + Named.allCases.map { ($0.sign, $0.word) }).reduce(text) {
            $0.replacingOccurrences(of: $1.0, with: " \($1.1) ")
        }
    }

    /// The key as the system writes it in a menu: ⇧⌘Z.
    var signs: String {
        let key: String
        switch base {
        case .character(let character): key = character.uppercased()
        case .function(let number): key = Words.keyFunction(number)
        case .named(let named): key = named.sign
        }
        return heldWritten + key
    }

    /// The key as a button shows it after its name. Escape and return alone are words there: their signs are hard to tell
    /// apart that small.
    @MainActor func onButton(_ look: Look) -> String {
        switch self {
        case .escape: look.shown(Words.keyEscapeShort)
        case .return: look.shown(Words.keyReturn)
        case .space: look.shown(Words.keySpace)
        default: signs
        }
    }

    /// The key in words, for a screen reader: "shift command Z".
    var spoken: String {
        let key: String
        switch base {
        case .character(let character): key = Self.word(of: character) ?? character.uppercased()
        case .function(let number): key = Words.keyFunction(number)
        case .named(let named): key = named.word
        }
        return (heldWords + [key]).joined(separator: " ")
    }

    /// The word of a key that writes a sign on the US keyboard, whose keys the kit names: "comma" for ",".
    private static func word(of character: Character) -> String? {
        switch character {
        case ",": Words.keyComma
        case ".": Words.keyFullStop
        case "-": Words.keyMinus
        case "+": Words.keyPlus
        case "*": Words.keyAsterisk
        case "=": Words.keyEquals
        case "[": Words.keyLeftBracket
        case "]": Words.keyRightBracket
        case "\\": Words.keyBackslash
        case ";": Words.keySemicolon
        case "'": Words.keyApostrophe
        case "/": Words.keySlash
        case "`": Words.keyGrave
        default: nil
        }
    }
}

extension Key.Named {
    /// The sign the system shows for this key.
    var sign: String {
        switch self {
        case .return: "↩"
        case .keypadEnter: "⌤"
        case .tab: "⇥"
        // The sign "␣" is not told from a line at the size of a key.
        case .space: Words.keySpace
        case .delete: "⌫"
        case .forwardDelete: "⌦"
        case .escape: "⎋"
        case .left: "←"
        case .right: "→"
        case .up: "↑"
        case .down: "↓"
        case .home: "↖"
        case .end: "↘"
        case .pageUp: "⇞"
        case .pageDown: "⇟"
        }
    }

    var word: String {
        switch self {
        case .return: Words.keyReturn
        case .keypadEnter: Words.keyEnter
        case .tab: Words.keyTab
        case .space: Words.keySpace
        case .delete: Words.keyDelete
        case .forwardDelete: Words.keyForwardDelete
        case .escape: Words.keyEscape
        case .left: Words.keyLeft
        case .right: Words.keyRight
        case .up: Words.keyUp
        case .down: Words.keyDown
        case .home: Words.keyHome
        case .end: Words.keyEnd
        case .pageUp: Words.keyPageUp
        case .pageDown: Words.keyPageDown
        }
    }
}

/// A shortcut shown next to a name (CONTROLS, "Key chip"). Buttons, menus and tooltips place it themselves.
///
/// ```swift
/// Row {
///     Text("Save")
///     KeyChip(.command("s"))
/// }
/// ```
///
/// Drawn small and muted, in the system's own signs for keys. A screen reader says the key in words.
///
/// Cost: one text.
public struct KeyChip: BuiltIn {
    let key: Key?
    let command: String?

    /// A chip that shows this key.
    public init(_ key: Key) {
        self.key = key
        command = nil
    }

    /// The first key of a command, as it is now: it follows the shortcuts editor. A command without a key
    /// shows nothing.
    ///
    /// ```swift
    /// KeyChip(command: "clip.split")
    /// ```
    ///
    /// Cost: as a key chip; it watches the app's commands.
    public init(command id: String) {
        key = nil
        command = id
    }

    func node() -> Node {
        guard let command else {
            let node = TextNode(.fixed(key?.signs ?? ""), rank: .muted, size: .textSmall, verbatim: true)
            node.spokenAs = key?.spoken
            return node
        }
        return CommandChipNode(command)
    }
}

/// The chip of a command's key: its text is the key the command has now.
@MainActor final class CommandChipNode: TextNode {
    private let id: String
    private let signs = Reading("")
    private var bound: Watch?

    init(_ id: String) {
        self.id = id
        super.init(.value(signs), rank: .muted, size: .textSmall, verbatim: true)
        spokenAs = ""
    }

    override func joined() {
        guard let book = surface?.commands else { return }
        bound = book.watch([id]) { [weak self] in self?.bind() }
        bind()
    }

    private func bind() {
        let key = surface?.commands?.keys(of: id).first
        spokenAs = key?.spoken ?? ""
        signs.take(key?.signs ?? "")
    }

    // A key alone does not say what it runs: its tooltip is the command's, "name, key, one line".
    override func told(at point: CGPoint?) -> Told? {
        guard let look = surface?.look, let book = surface?.commands, let found = book.find(id) else { return nil }
        let now = found.hintNow?() ?? ""
        return Told(
            name: look.written(found.name), key: book.keys(of: id).first,
            line: look.written(now.isEmpty ? found.hint : now))
    }
}
