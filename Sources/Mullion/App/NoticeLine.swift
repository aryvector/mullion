import CoreGraphics

/// The status line the kit draws for a window whose own has no hint, or that has none (spec sections 8 and 14):
/// a problem of the settings file is said there. It takes no room while there is nothing to say.
@MainActor final class NoticeLine: Node {
    private let line = LineNode(bar: .sizeStatus, edge: .top)
    private var watch: Watch?
    private var shows = false

    override init() {
        super.init()
        line.adopt([HintNode(nil)])
    }

    override func ownWish() -> Pair<Wish.Kind> { Pair(width: .fill, height: .hug) }

    override func joined() {
        watch = surface?.watchHints { [weak self] in self?.noticeMayHaveChanged() }
        noticeMayHaveChanged()
    }

    private func noticeMayHaveChanged() {
        let now = surface?.notice.isEmpty == false
        guard now != shows else { return }
        shows = now
        adopt(now ? [line] : [])
    }

    override func ask(_ pass: LayoutPass) -> Request { children.first?.measure(pass) ?? Request() }

    override func arrange(_ pass: LayoutPass) { children.first?.place(in: frame, pass) }

    /// The parts of a window, built: true where one is a hint, which says the problem itself.
    static func isHeard(in nodes: [Node]) -> Bool {
        nodes.contains { $0 is HintNode || isHeard(in: $0.children) }
    }
}
