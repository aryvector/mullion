import Mullion

struct Cost: Equatable {
    var name: String
    let kind: String
    let amount: Int
}

@main
struct Budget: App {
    static let kinds = ["home", "food", "travel", "fun"]
    static let limit = 1500

    static let first = [
        Cost(name: "rent", kind: "home", amount: 780), Cost(name: "weekly shop", kind: "food", amount: 164),
        Cost(name: "train pass", kind: "travel", amount: 92), Cost(name: "power and water", kind: "home", amount: 118),
        Cost(name: "concert", kind: "fun", amount: 45), Cost(name: "market", kind: "food", amount: 38),
    ]

    let costs = ListValue(first)
    let month = Value("december")
    let total = Value(first.reduce(0) { $0 + $1.amount })
    let selected = Value<Int?>(nil)
    let sortedBy = Value<TableSort?>(TableSort("amount", ascending: false))
    let name = Value("")
    let kind = Value(1)
    let amount = Value("20")

    /// The amount that is typed, where it is one.
    static func whole(_ text: String) -> Int? { Int(text).flatMap { (1...10_000).contains($0) ? $0 : nil } }

    // A list tells a reading its count and not its sums, so each command that changes the list sets the total too.
    // Both are one step of undo.
    var commands: [Command] {
        [
            Command(
                "cost.add", name: "add", key: .command("n"), hint: "puts the cost in the table",
                offHint: "type what a cost is for to add it", when: name.map { $0.contains { !$0.isWhitespace } }
            ) {
                // The field says what is wrong with another amount.
                guard let amount = Self.whole(amount.value) else { return }
                let cost = Cost(name: name.value, kind: Self.kinds[kind.value], amount: amount)
                costs.append(cost)
                total.value += cost.amount
                name.value = ""
            },
            Command(
                "cost.remove", name: "remove", key: .delete, hint: "takes the selected cost out of the table",
                offHint: "select a cost first", when: selected.map { $0 != nil }
            ) {
                guard let row = selected.value, costs.rows.indices.contains(row) else { return }
                total.value -= costs.rows[row].amount
                costs.remove(at: row)
            },
        ]
    }

    var columns: [TableColumn<Cost>] {
        let rename = CellEdit<Cost>(
            text: { $0.name },
            take: { cost, typed in
                typed.allSatisfy(\.isWhitespace) ? nil : Cost(name: typed, kind: cost.kind, amount: cost.amount)
            })
        return [
            TableColumn("what", sorts: { $0.name < $1.name }, edit: rename, cell: { Text($0.name) }),
            TableColumn(
                "kind", width: .fixed(100), sorts: { $0.kind < $1.kind }, cell: { Text($0.kind, rank: .muted) }),
            TableColumn(
                "amount", align: .end, width: .fixed(110), sorts: { $0.amount < $1.amount },
                cell: { Text("\($0.amount)") }),
        ]
    }

    var theme: ThemeChoice { .pinned("light-contrast") }

    var window: Window {
        Window("budget", width: 560, height: 440, note: month) {
            Meter("spent", level: total.map(Double.init), range: 0...Double(Self.limit), warnFrom: 1200, badFrom: 1400)
            {
                "\(Int($0)) of \(Self.limit)"
            }.labelled()
            Row {
                Heading("costs")
                Text(costs.count.map { "\($0)" }, rank: .muted)
                Spacer()
                Button(command: "cost.remove", style: .bare)
            }
            Table(costs, columns: columns, selected: selected, sortedBy: sortedBy, named: "costs")
            Row(align: .start) {
                TextField("what", text: name)
                Select("kind", options: Self.kinds, selected: kind)
                TextField("amount", text: amount) {
                    Self.whole($0) == nil ? "Type a whole number from 1 to 10000." : nil
                }
                .width(.fixed(130))
            }
            Row {
                Spacer()
                Button(command: "cost.add", style: .main)
            }
        } status: {
            Hint(total.map { "\(Self.limit - $0) left this month" })
        }
    }
}
