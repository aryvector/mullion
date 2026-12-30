import Foundation

/// Reads what the settings file holds, in one pass and as input that is not trusted (spec section 16). A
/// value this library could not have written is left out and its place is noted; what stands beside it is
/// kept. No value is looked at twice, so the work grows with the file and never faster, whatever is in it.
struct KeptReader {
    /// So many places are named in a message, before it says only how many more there are.
    static let mostNamed = 8

    /// The places of the first values left out, as `workspaces.edit.now.layout.across[0].share`, and how many
    /// were left out in all.
    private(set) var left: [String] = []
    private(set) var leftCount = 0
    /// The places as a message says them.
    var places: String {
        let named = left.joined(separator: ", ")
        return leftCount > left.count ? Words.settingsMore(named, leftCount - left.count) : named
    }
    /// How many values were looked at, for the test of the work a file can ask for.
    private(set) var looked = 0
    /// Where the value stands that is looked at.
    private var path: [String] = []
    /// The panels that the arrangement being read has so far: a panel stands in one place.
    private var panels: Set<String> = []

    private typealias Members = [(name: String, value: JSONValue)]
    private typealias Read<T> = (inout KeptReader, JSONValue) -> T?

    /// The settings of a file, or nil when it is no settings file of a format this library reads.
    mutating func settings(_ root: JSONValue) -> Kept? {
        guard let file = root.members, let format = member(file, "format", { $1.whole }),
            (1...Kept.newestFormat).contains(format)
        else { return nil }
        var kept = Kept()
        kept.format = format
        kept.contrast = member(file, "contrast") { $1.truth }
        kept.day = member(file, "day") { $1.name }
        kept.keySet = member(file, "keySet") { $1.short }
        kept.keySets = member(file, "keySets") { $0.sets($1) }
        kept.night = member(file, "night") { $1.name }
        kept.text = member(file, "text") { $1.whole }
        kept.theme = member(file, "theme") { $1.name }
        kept.windows = member(file, "windows") {
            $0.group($1, most: Kept.mostWindows, fits: TokenNames.isShort) {
                $1.numbers.flatMap { Kept.isBox($0) ? $0 : nil }
            }
        }
        kept.workspace = member(file, "workspace") { $1.short }
        kept.workspaces = member(file, "workspaces") {
            $0.group($1, most: Kept.mostWorkspaces, fits: TokenNames.isShort) { $0.workspace($1) }
        }
        return kept
    }

    // MARK: Any value

    /// One value at its place in the file. When nothing of it can be used, it is left out as a whole, and
    /// its place is noted instead of the places inside it.
    private mutating func entry<T>(_ name: String, _ value: JSONValue, _ read: Read<T>) -> T? {
        looked += 1
        path.append(name)
        defer { path.removeLast() }
        let before = (left, leftCount)
        if let found = read(&self, value) { return found }
        (left, leftCount) = before
        leftCount += 1
        if left.count < Self.mostNamed { left.append(String(path.joined().dropFirst())) }
        return nil
    }

    /// The value a group has under a name. One that is not there, or null, is no fault.
    private mutating func member<T>(_ group: Members, _ name: String, _ read: Read<T>) -> T? {
        guard let value = group.first(where: { $0.name == name })?.value else { return nil }
        if case .null = value.kind { return nil }
        return entry(".\(name)", value, read)
    }

    /// The items of a list that can be used. A list that is too long is the fault of no one of them, and is
    /// left out whole.
    private mutating func list<T>(_ value: JSONValue, most: Int, _ read: Read<T>) -> [T]? {
        guard case .list(let items) = value.kind, items.count <= most else { return nil }
        var kept: [T] = []
        for (index, item) in items.enumerated() {
            if let item = entry("[\(index)]", item, read) { kept.append(item) }
        }
        return kept.isEmpty && !items.isEmpty ? nil : kept
    }

    /// The values of a group whose names are the user's or the app's, by those names; as `list` else.
    private mutating func group<T>(
        _ value: JSONValue, most: Int, fits: (String) -> Bool, _ read: Read<T>
    ) -> [String: T]? {
        guard let members = value.members, members.count <= most else { return nil }
        var kept: [String: T] = [:]
        for (name, value) in members {
            kept[name] = entry(".\(shown(name))", value) { fits(name) ? read(&$0, $1) : nil }
        }
        return kept.isEmpty && !members.isEmpty ? nil : kept
    }

    // MARK: Shortcut sets

    private mutating func sets(_ value: JSONValue) -> [SetFile]? {
        var names: Set<String> = []
        // Two sets of one name: the second could never be chosen.
        return list(value, most: Kept.mostSets) { reader, value in
            reader.set(value).flatMap { names.insert($0.name).inserted ? $0 : nil }
        }
    }

    private mutating func set(_ value: JSONValue) -> SetFile? {
        guard let file = value.members, let format = member(file, "format", { $1.whole }), format >= 1,
            let name = member(file, "name", { $1.name }),
            let keys = member(
                file, "keys",
                {
                    $0.group($1, most: SetFile.mostCommands, fits: SetFile.isId) {
                        $0.list($1, most: SetFile.mostKeysRead) { $1.text }
                    }
                })
        else { return nil }
        var set = SetFile(ShortcutSet(name, keys: [:]))
        (set.format, set.keys) = (format, keys)
        set.from = member(file, "from") { $1.name }
        return set
    }

    // MARK: Workspaces

    private mutating func workspace(_ value: JSONValue) -> Desk.Kept? {
        guard let file = value.members else { return nil }
        let before = leftCount
        var kept = Desk.Kept()
        kept.now = member(file, "now") { $0.arrangement($1) }
        var names: Set<String> = []
        kept.saved = member(file, "saved") {
            $0.list($1, most: Desk.Kept.mostSaved) { reader, value in
                reader.saved(value).flatMap { names.insert($0.name).inserted ? $0 : nil }
            }
        }
        kept.widths = member(file, "widths") {
            $0.group($1, most: Arrangement.mostPanels, fits: Arrangement.isId) { $1.length }
        }
        kept.grown = member(file, "grown") {
            $0.list($1, most: Arrangement.mostPanels) { $0.grown($1) }
        }
        return kept == Desk.Kept() && leftCount > before ? nil : kept
    }

    private mutating func grown(_ value: JSONValue) -> Desk.Grown? {
        guard let file = value.members, let length = member(file, "length", { $1.length }),
            let width = member(file, "width", { $1.length }),
            let panels = member(
                file, "panels",
                {
                    $0.list($1, most: Arrangement.mostPanels) {
                        $1.text.flatMap { Arrangement.isId($0) ? $0 : nil }
                    }
                }), !panels.isEmpty
        else { return nil }
        return Desk.Grown(panels: panels, length: length, width: width)
    }

    private mutating func saved(_ value: JSONValue) -> Desk.Saved? {
        guard let file = value.members, let name = member(file, "name", { $1.name }),
            let arrangement = member(file, "arrangement", { $0.arrangement($1) })
        else { return nil }
        return Desk.Saved(name: name, arrangement: arrangement)
    }

    private mutating func arrangement(_ value: JSONValue) -> Arrangement? {
        guard let file = value.members else { return nil }
        let before = leftCount
        panels = []
        var read = Arrangement()
        read.root = member(file, "layout") { $0.spot($1, depth: 0) }
        func ids(_ name: String) -> Set<String> {
            Set(
                member(file, name) {
                    $0.list($1, most: Arrangement.mostPanels) { $1.text.flatMap { Arrangement.isId($0) ? $0 : nil } }
                } ?? [])
        }
        (read.folded, read.hidden, read.floating) = (ids("folded"), ids("hidden"), ids("floating"))
        return read == Arrangement() && leftCount > before ? nil : read
    }

    /// One area. An area that has a panel is never left out, so the panels noted are those that are kept.
    private mutating func spot(_ value: JSONValue, depth: Int) -> Arrangement.Spot? {
        guard depth <= Arrangement.deepest, let file = value.members else { return nil }
        let areas: Read<[Arrangement.Spot]> = {
            $0.list($1, most: Arrangement.mostPanels) { $0.spot($1, depth: depth + 1) }
        }
        var spot = Arrangement.Spot()
        spot.share = member(file, "share") { $1.length } ?? 1
        // A name that is not one of the app's own areas is dropped when the arrangement is held to the app's.
        spot.smallest = member(file, "smallest") {
            $1.length.map(Least.points) ?? $1.text.flatMap { Arrangement.isId($0) ? .token(Token($0)) : nil }
        }
        spot.folds = member(file, "folds") { $1.truth } ?? false
        spot.hugs = member(file, "hugs") { $1.truth } ?? false
        let down = member(file, "down", areas)
        spot.areas = down ?? member(file, "across", areas) ?? []
        spot.isAcross = down == nil
        if down != nil { _ = member(file, "across") { _, _ in Never?.none } }
        guard spot.isStack else {
            // An area is a split or a stack: what a stack has beside the areas of a split is left out.
            for name in ["tabs", "front"] { _ = member(file, name) { _, _ in Never?.none } }
            return spot
        }
        spot.tabs = member(file, "tabs") { $0.list($1, most: Arrangement.mostPanels) { $0.panel($1) } } ?? []
        guard let first = spot.tabs.first else { return nil }
        spot.front =
            member(file, "front") { [tabs = spot.tabs] in $1.text.flatMap { tabs.contains($0) ? $0 : nil } } ?? first
        return spot
    }

    private mutating func panel(_ value: JSONValue) -> String? {
        guard let id = value.text, Arrangement.isId(id), panels.count < Arrangement.mostPanels,
            panels.insert(id).inserted
        else { return nil }
        return id
    }
}

extension JSONValue {
    fileprivate var text: String? { if case .text(let text) = kind { text } else { nil } }
    fileprivate var truth: Bool? { if case .truth(let truth) = kind { truth } else { nil } }
    fileprivate var number: Double? { if case .number(let number) = kind { number } else { nil } }
    fileprivate var whole: Int? { number.flatMap { Int(exactly: $0) } }
    /// A length or a share.
    fileprivate var length: Double? { number.flatMap { Arrangement.isLength($0) ? $0 : nil } }
    /// The numbers of a list of nothing else.
    fileprivate var numbers: [Double]? {
        guard case .list(let items) = kind else { return nil }
        let numbers = items.compactMap(\.number)
        return numbers.count == items.count ? numbers : nil
    }
    /// A name a person reads.
    fileprivate var name: String? { text.flatMap { isName($0) ? $0 : nil } }
    /// A name the app gave, which may be any short text.
    fileprivate var short: String? { text.flatMap { TokenNames.isShort($0) ? $0 : nil } }
}
