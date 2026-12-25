import Foundation
import Mullion

/// A page of an old cookery book: cream paper, brown ink and one serif face for everything.
let paper = """
    { "format": 1, "name": "paper", "parent": "light", "scheme": "light",
      "base": { "font.mono": "Georgia", "font.prose": "Georgia", "text.case": "as-written",
                "text.heading.prefix": "§", "text.small": 12, "text.body": 14, "text.title": 16,
                "text.prose": 16, "text.large": 28, "text.lineheight": 1.5, "size.row": 28 },
      "color.bg": "#faf3e3", "color.card": "#f1e6cd", "color.raised": "#fffaf0", "color.track": "#e6d8b8",
      "color.ink": "#33261a", "color.muted": "#6b5640", "color.line": "#d9c8a4", "color.edge": "#8f7a58",
      "color.accent": "#8a2f1d", "color.solid": "#8a2f1d", "color.on-solid": "#faf3e3",
      "color.tint": "rgba(138, 47, 29, 0.08)", "color.focus": "#8a2f1d" }
    """

struct Recipe: Equatable {
    let time: String
    let needs: String
    let steps: String
}

let recipes: [String: Recipe] = [
    "Recipes": Recipe(
        time: "Two chapters, four recipes",
        needs: "Nothing yet. Choose a chapter or a recipe on the left.",
        steps: "Every recipe here is short enough to read once and cook from memory."),
    "Soups": Recipe(
        time: "Chapter one, two recipes",
        needs: "A heavy pan with a lid, a sharp knife and something to blend with.",
        steps: "Start slowly: an onion that has had ten minutes in butter does half of the work. Salt at the end, "
            + "since a soup gets saltier as it cooks down."),
    "Breads": Recipe(
        time: "Chapter two, two recipes",
        needs: "A wide bowl, a hot oven or a hot pan, and a clean cloth.",
        steps: "Weigh the flour, and hold back a little of the water: every flour drinks a different amount. Let the "
            + "bread cool before you cut it."),
    "Leek and potato soup": Recipe(
        time: "40 minutes, serves 4",
        needs: "3 leeks, 4 potatoes, 1 onion, a litre of stock, butter, a little cream.",
        steps: "Cook the onion and the leeks slowly in butter until they are soft but not brown. Add the potatoes in "
            + "small pieces and the stock, and let it simmer for twenty minutes. Blend it, stir in the cream, and "
            + "taste before you add salt."),
    "Tomato soup": Recipe(
        time: "1 hour, serves 4",
        needs: "1 kilo of ripe tomatoes, 1 onion, 4 cloves of garlic, olive oil, basil.",
        steps: "Roast the tomatoes, the onion and the garlic in olive oil until their edges are dark. Blend them with "
            + "a cup of hot water. Tear the basil over the bowls at the table."),
    "Soda bread": Recipe(
        time: "50 minutes, one loaf",
        needs: "450 grams of flour, 1 teaspoon of baking soda, 1 teaspoon of salt, 400 ml of buttermilk.",
        steps: "Mix the dry things, pour in the buttermilk and bring the dough together with one hand. Do not knead "
            + "it. Shape a round, cut a deep cross into it, and bake it in a hot oven until it sounds hollow."),
    "Flatbread": Recipe(
        time: "25 minutes, 8 pieces",
        needs: "300 grams of flour, 150 ml of warm water, 2 spoons of olive oil, salt.",
        steps: "Knead everything for five minutes and let it rest for ten. Roll out eight thin rounds and cook each "
            + "one in a dry, very hot pan for a minute a side."),
]

@main
struct Recipes: App {
    let chapters = ListValue(["Soups", "Breads"])
    let inside = [
        "Soups": ListValue(["Leek and potato soup", "Tomato soup"]),
        "Breads": ListValue(["Soda bread", "Flatbread"]),
    ]
    let none = ListValue<String>([])
    let open = Value<Set<String>>(["Soups", "Breads"])
    let chosen = Value<String?>("Leek and potato soup")

    var tokens: TokenSet { get throws { try TokenSet.bundled().adding(theme: Data(paper.utf8)) } }
    var theme: ThemeChoice { .pinned("paper") }

    var window: Window {
        Window("Recipes", width: 840, height: 460) {
            Split {
                Area("Contents", smallest: 200) {
                    Tree(
                        chapters, holds: { inside[$0] != nil }, children: { inside[$0] ?? none }, open: open,
                        selected: chosen, named: "Contents", typeToJump: { $0 }, row: { Text($0) }
                    )
                    .padding(.space2)
                }
                Area("Recipe", share: 2, smallest: 300) {
                    Scroll {
                        Column(gap: .space6) {
                            Text(chosen.map { $0 ?? "Recipes" }, size: .textLarge, lines: .wrap, verbatim: true)
                            Text(shown { $0.time }, rank: .muted, verbatim: true)
                            Heading("You need", level: 2)
                            Text(shown { $0.needs }, face: .prose, lines: .wrap, verbatim: true)
                            Heading("What to do", level: 2)
                            Text(shown { $0.steps }, face: .prose, lines: .wrap, verbatim: true)
                        }
                        .padding(.space7)
                    }
                }
            }
            .height(.fill)
        }
    }

    /// One text of the chosen recipe or chapter, or of the front page while nothing is chosen.
    func shown(_ text: @escaping (Recipe) -> String) -> Reading<String> {
        chosen.map { recipes[$0 ?? "Recipes"].map(text) ?? "" }
    }
}
