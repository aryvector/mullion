import CoreGraphics

/// The workspaces of one window and what the user did with them: which shows, where its panels are, the
/// arrangements that are kept. The parts on screen are built from it, and it is what the settings file keeps.
@MainActor final class Desk {
    /// An arrangement the user kept, under the name the layout menu lists it by.
    struct Saved: Encodable, Equatable, Sendable {
        var name: String
        var arrangement: Arrangement
    }

    /// What the settings file keeps of one workspace.
    struct Kept: Encodable, Equatable, Sendable {
        var now: Arrangement?
        var saved: [Saved]?
        /// How wide the folded panels were when they were last open, by id: their places keep that in the next run too.
        /// Beside the arrangement and not in it, so that two arrangements are the same whatever fitted into them.
        var widths: [String: Double]?
        /// How long the areas that hug had grown, where that is more than their panels wanted at the end.
        var grown: [Grown]?

        static let mostSaved = 32

        var isSound: Bool {
            let saved = saved ?? []
            // A name is a line of the layout menu: one that is empty, hides or breaks a line, or is given
            // twice was not written here.
            return saved.count <= Self.mostSaved && now?.isSound != false
                && (grown ?? []).count <= Arrangement.mostPanels && (grown ?? []).allSatisfy(\.isSound)
                && (widths ?? [:]).allSatisfy { Arrangement.isId($0) && Arrangement.isLength($1) }
                && saved.allSatisfy { $0.arrangement.isSound && isName($0.name) }
                && Set(saved.map(\.name)).count == saved.count
        }
    }

    /// How long an area that hugs had grown in a split of this width: it does not shrink there until the split has another.
    struct Grown: Encodable, Equatable, Sendable {
        /// The panels of the area, the one in front of a stack first: with another in front it is as long as that one wants.
        var panels: [String]
        var length: Double
        var width: Double

        var isSound: Bool {
            (1...Arrangement.mostPanels).contains(panels.count) && panels.allSatisfy(Arrangement.isId)
                && Arrangement.isLength(length) && Arrangement.isLength(width)
        }
    }

    /// How a desk reads and writes the settings file: the name of the workspace that shows, and each
    /// workspace by its name.
    struct Store {
        var read: @MainActor () -> (current: String?, spaces: [String: Kept])
        var write: @MainActor (_ current: String, _ spaces: [String: Kept]) -> Void
    }

    struct Space {
        let name: String
        let key: Key?
        /// The parts of a page, which shows them as they are and has no panels. Nil for a workspace of panels.
        let page: [any Part]?
        /// The arrangement the app wrote: what "reset this workspace" gives back.
        let start: Arrangement
        let panels: [String: Panel]
        var now: Arrangement
        /// What "undo reset" puts back. Nil once the layout changed again.
        var beforeReset: Arrangement?
    }

    /// A value of the app's that names the panel in front of a `Tabs`.
    private struct Front {
        let space: String
        let ids: [String]
        let value: Value<String>
        /// The panel it named last, or nothing while none of them shows. Nil until it was named once.
        var named: String?
        var watch: Watch?
    }

    private(set) var spaces: [Space]
    private var fronts: [Front] = []
    let current: Value<String>
    private var following: [Watch] = []
    /// While it reads false the user changes neither the workspace nor its panels.
    let opens: Reading<Bool>?
    /// False while the title bar's swipe is turned off.
    var swipes: Reading<Bool>?
    weak var node: DeskNode?
    /// The layout button of the window's title bar.
    weak var button: LayoutButtonNode?
    /// True for tabs inside a panel that are drawn as a boxed row: they do not fold and are not moved.
    var inRow = false
    /// True in a window whose title bar has the layout button, also while the button is left out.
    var hasLayoutMenu = false
    /// The app's own lines at the end of the layout menu.
    var ownLines: Menu?
    private var store: Store?
    /// The kept arrangements of the workspaces that the settings file does not hold.
    private var unfiled: [String: [Saved]] = [:]
    /// The panel that the user or the app asked for last: its area is the last to fold for want of room.
    private(set) var asked: String?
    /// The panels of the workspace that shows whose area folded for want of room.
    private(set) var cramped: Set<String> = []
    /// What follows the `folded` and the `shown` of the panels.
    private var panelWatches: [Watch] = []
    /// The `folded` that is being told, and not asked. Several panels may share it.
    private var telling: Value<Bool>?
    /// Opens a window that is open while its value says so: for a panel that floats.
    var follow: ((Window) -> Void)?
    /// The smallest width of each panel when it was last open: its place keeps that while it is folded.
    var openWidths: [String: Double] = [:]
    /// How long the areas that hug have grown, by workspace and the panels of the area.
    private(set) var grown: [String: [[String]: Grown]] = [:]
    /// The panels that floated in a window of their own, by workspace and id, each with the value that
    /// keeps its window open, and whether it floats now. A panel has one window and one value, however
    /// often it floats.
    private var floats: [String: (shown: Value<Bool>, watch: Watch, isOpen: Bool)] = [:]

    init(_ parts: [any Part], current: Value<String>?, when opens: Reading<Bool>? = nil) {
        self.opens = opens
        var found: [Front] = []
        spaces = parts.compactMap { part in
            guard let space = part as? Workspace else {
                Mistake.found(Words.onlyWorkspaces)
                return nil
            }
            var panels: [String: Panel] = [:]
            var start = Arrangement()
            var named: [(ids: [String], value: Value<String>)] = []
            if !space.isPage { start.root = Self.spot(of: space.parts, into: &panels, &start, &named) }
            found += named.map { Front(space: space.name, ids: $0.ids, value: $0.value) }
            return Space(
                name: space.name, key: space.key, page: space.isPage ? space.parts : nil, start: start, panels: panels,
                now: start)
        }
        self.current = current ?? Value(parts.lazy.compactMap { ($0 as? Workspace)?.name }.first ?? "", undo: false)
        following = [self.current.watch { [weak self] in self?.switched() }]
        if let opens { following.append(opens.watch { [weak self] in self?.node?.surface?.deskTurned() }) }
        fronts = found
        for index in fronts.indices {
            fronts[index].watch = fronts[index].value.watch { [weak self] in self?.bringNamed(index) }
        }
        for (place, space) in spaces.enumerated() {
            for panel in space.panels.values {
                let folds = panel.folded?.watch { [weak self] in self?.foldWasSet(panel) }
                let shows = panel.shown?.watch { [weak self] in self?.shownWasSet(panel, in: place) }
                panelWatches += [folds, shows].compactMap { $0 }
            }
        }
        nameFronts()
        tellShown()
    }

    // The tabs of a part that is let go of stand in their stack again when they come back.
    isolated deinit { for float in floats.values where float.isOpen { float.shown.value = false } }

    // MARK: The arrangement the app wrote

    private static func spot(
        of parts: [any Part], into panels: inout [String: Panel], _ start: inout Arrangement,
        _ fronts: inout [(ids: [String], value: Value<String>)]
    ) -> Arrangement.Spot? {
        let spots = parts.compactMap { spot(of: $0, into: &panels, &start, &fronts) }
        // Several parts with no split round them stand one over the other.
        return spots.count > 1 ? Arrangement.Spot(areas: spots, isAcross: false) : spots.first
    }

    private static func spot(
        of part: any Part, into panels: inout [String: Panel], _ start: inout Arrangement,
        _ fronts: inout [(ids: [String], value: Value<String>)]
    ) -> Arrangement.Spot? {
        func stack(_ stacked: [Panel], front: Value<String>? = nil) -> Arrangement.Spot? {
            // An id that is written twice names one panel: the first.
            let new = stacked.filter { panels[$0.id] == nil }
            for panel in new {
                panels[panel.id] = panel
            }
            start.hidden.formUnion(new.filter { $0.hidden || $0.shown?.value == false }.map(\.id))
            let first = new.first { $0.id == front?.value } ?? new.first { !start.hidden.contains($0.id) } ?? new.first
            if let front, !new.isEmpty { fronts.append((new.map(\.id), front)) }
            // A stack starts as the panel in front says.
            if first?.folded?.value == true { start.folded.formUnion(new.map(\.id)) }
            if new.count < stacked.count { Mistake.found(Words.panelTwice) }
            return new.isEmpty ? nil : Arrangement.Spot(tabs: new.map(\.id), front: first?.id)
        }
        switch part {
        case let panel as Panel: return stack([panel])
        case let tabs as Tabs: return stack(tabs.panels, front: tabs.front)
        case let split as Split:
            let areas = split.areas.compactMap { spot(of: $0, into: &panels, &start, &fronts) }
            return areas.isEmpty ? nil : Arrangement.Spot(areas: areas, isAcross: split.axis == .across)
        case let area as Area:
            guard var spot = spot(of: area.parts, into: &panels, &start, &fronts) else { return nil }
            // "With a share of 0 it starts folded": an area that may fold keeps a share of nothing.
            let share = area.share.isFinite && (area.share > 0 || (area.share == 0 && area.folds)) ? area.share : 1
            (spot.share, spot.smallest, spot.folds, spot.hugs) = (share, area.smallest, area.folds, area.hugs)
            return spot
        default:
            Mistake.found(Words.onlyPanels)
            return nil
        }
    }

    // MARK: Which workspace shows

    private var place: Int? { spaces.firstIndex { $0.name == current.value } ?? spaces.indices.first }
    var space: Space? { place.map { spaces[$0] } }
    var names: [String] { spaces.map(\.name) }
    /// The workspaces that have a tab: a page has none.
    var tabs: [String] { spaces.filter { $0.page == nil }.map(\.name) }
    var isOpen: Bool { opens?.value != false }
    /// True while there are panels the user can arrange.
    var arranges: Bool { isOpen && space?.page == nil }

    @discardableResult func show(_ name: String) -> Bool {
        guard names.contains(name) else { return false }
        current.value = name
        return true
    }

    /// The workspace after the current one, or with `back` the one before it. They go round. From a page it is the first,
    /// or the last.
    @discardableResult func showNext(back: Bool = false) -> Bool {
        let tabs = tabs
        guard hasNext, let space, let last = tabs.indices.last else { return false }
        guard let place = tabs.firstIndex(of: space.name) else { return show(tabs[back ? last : 0]) }
        return show(tabs[(place + (back ? last : 1)) % tabs.count])
    }

    /// True while there is another workspace to go to.
    var hasNext: Bool { isOpen && tabs.contains { $0 != space?.name } }

    /// True for a workspace the user can go to now. A page is always one.
    func offers(_ name: String) -> Bool {
        spaces.contains { $0.name == name && ($0.page != nil || isOpen) }
    }

    /// The user asked for this workspace, by its command.
    func ask(for name: String) -> Bool { offers(name) && show(name) }

    private func switched() {
        cramped = []
        keep()
        // The lines of its menu are of the workspace that went.
        button?.close()
        node?.build()
        settleFloats()
        node?.surface?.deskTurned()
    }

    /// What the id of a workspace's own command starts with: its name follows.
    static let workspace = "view.workspace."

    /// True for the id of a command that a window with workspaces brings: the app's list does not hold it before the
    /// window is there.
    static func brings(_ id: String) -> Bool {
        [next, layout, move].contains(id) || [workspace, "view.arrangement."].contains(where: id.hasPrefix)
    }

    /// Why a command of workspaces is off in a window. The app has one list of commands for all its windows: they are off
    /// in one without workspaces too.
    private static func offHint(in surface: Surface) -> String {
        guard let desk = surface.desk?.desk else { return Words.workspacesOff }
        return desk.isOpen ? Words.noPanelsHere : Words.workspacesShut
    }

    /// A command for each workspace: its name, its key, and a tick while it shows.
    var commands: [Command] {
        // One workspace is not switched to: it has the layout menu and the move menu only.
        let several = spaces.count > 1 ? spaces : []
        // shortcut: the tick of the workspace that shows follows the window whose desk brought the commands;
        // ask the window in front when an app has two windows with workspaces.
        let shows = several.map { space in
            let name = space.name
            return Command(
                Self.workspace + name, name: Words.workspace(name), keys: space.key.map { [$0] } ?? [],
                on: current.map { $0 == name }, work: .window { $0.desk?.desk.ask(for: name) ?? false },
                can: { $0.desk?.desk.offers(name) ?? false }, offHintIn: Self.offHint)
        }
        let next = Command(
            Self.next, name: Words.nextWorkspace, hint: Words.nextWorkspaceHint,
            work: .window { $0.desk?.desk.showNext() ?? false }, can: { $0.desk?.desk.hasNext ?? false },
            // It says nothing where the one there is shows: its hint is enough.
            offHintIn: { $0.desk?.desk.isOpen == true ? "" : Self.offHint(in: $0) })
        return shows + (several.isEmpty ? [] : [next]) + [
            Command(
                Self.layout, name: Words.layout, hint: Words.layoutHint,
                work: .window { $0.desk?.openLayoutMenu() ?? false }, can: { $0.desk?.desk.arranges ?? false },
                offHintIn: Self.offHint),
            Command(
                Self.move, name: Words.movePanel, hint: Words.movePanelHint,
                work: .window { $0.desk?.openMoveMenu() ?? false }, can: { $0.desk?.desk.arranges ?? false },
                offHintIn: Self.offHint),
        ]
    }

    static let next = "view.nextWorkspace"
    static let layout = "view.layout"
    static let move = "view.movePanel"

    // MARK: What the user does with the panels

    /// Changes the arrangement that shows, and builds the window's panels from it again.
    func change(focus id: String? = nil, _ work: (inout Arrangement) -> Void) {
        guard let place else { return }
        let wasOut = id.map(ask(forPanel:)) ?? false
        let old = spaces[place].now
        work(&spaces[place].now)
        // The panel the change is about shows: an area its line folded away opens for it.
        if let id { spaces[place].now.open(id) }
        guard spaces[place].now != old else {
            // Its area had folded for want of room, which the arrangement does not know.
            if wasOut { node?.build(focus: id) }
            return
        }
        spaces[place].beforeReset = nil
        keep(brought: id)
        show(place, after: old, brought: id, focus: id)
    }

    /// Shows the workspace after a change. Another panel in front of its stack changes that stack and no other: a press
    /// or a drag that has begun beside it goes on.
    private func show(_ place: Int, after old: Arrangement, brought: String?, focus id: String? = nil) {
        if let brought, spaces[place].now.behindFronts == old.behindFronts, node?.bring(brought, focus: id) == true {
            return
        }
        node?.build(focus: id)
        settleFloats()
    }

    /// A panel was folded or opened by its arrow: noted, and nothing is built again.
    func fold(_ id: String, _ folded: Bool) {
        guard let place, !cramped.contains(id), spaces[place].now.folded.contains(id) != folded else { return }
        spaces[place].now.fold(id, folded)
        spaces[place].beforeReset = nil
        keep()
    }

    /// The line of a split was moved: noted, and nothing is built again.
    func shared(_ lengths: [Double], hugging: Set<Int>, at path: [Int]) {
        guard let place else { return }
        spaces[place].now.share(lengths, hugging: hugging, at: path)
        spaces[place].beforeReset = nil
        keep()
    }

    /// An area that hugs has this length now, more than its panels want, or no more than they want.
    func grew(to length: Double?, at path: [Int], width: Double) {
        guard let space, let area = space.now.root?.spot(at: path[...])?.inOrder else { return }
        let new = length.map { Grown(panels: area, length: $0, width: width) }
        if grown[space.name]?[area] != new { grown[space.name, default: [:]][area] = new }
    }

    func setHidden(_ id: String, _ hidden: Bool) {
        change(focus: hidden ? nil : id) { if hidden { $0.hidden.insert(id) } else { $0.hidden.remove(id) } }
    }

    func setFloating(_ id: String, _ floating: Bool) {
        change(focus: floating ? nil : id) {
            if floating { $0.floating.insert(id) } else { $0.floating.remove(id) }
        }
    }

    // MARK: The panel in front, as a value of the app's names it

    /// The app set the value: that panel comes to the front of its stack, in its own workspace.
    private func bringNamed(_ index: Int) {
        let front = fronts[index]
        let id = front.value.value
        guard front.ids.contains(id), let place = spaces.firstIndex(where: { $0.name == front.space }) else { return }
        // Told here, and not asked for by the app.
        guard front.named != id else { return }
        fronts[index].named = id
        let wasOut = place == self.place && ask(forPanel: id)
        if wasOut || !spaces[place].now.isSeen(id) { bring(id, in: place) }
    }

    /// The app brings a panel to the front of its stack. The keyboard stays where it is.
    private func bring(_ id: String, in place: Int) {
        let old = spaces[place].now
        spaces[place].now.hidden.remove(id)
        // One that floats shows again in its own window.
        if !spaces[place].now.floating.contains(id) {
            spaces[place].now.bringToFront(id)
            spaces[place].now.open(id)
        }
        appChanged(place, from: old, brought: id)
    }

    private func appChanged(_ place: Int, from old: Arrangement, brought: String? = nil) {
        spaces[place].beforeReset = nil
        keep()
        if place == self.place { show(place, after: old, brought: brought) }
    }

    /// The app set the `shown` of a panel, or was told here what the arrangement holds already.
    private func shownWasSet(_ panel: Panel, in place: Int) {
        guard let shown = panel.shown?.value, spaces[place].now.hidden.contains(panel.id) == shown else { return }
        if shown {
            if place == self.place { ask(forPanel: panel.id) }
            bring(panel.id, in: place)
        } else {
            let old = spaces[place].now
            spaces[place].now.hidden.insert(panel.id)
            appChanged(place, from: old)
        }
    }

    private func tellShown() {
        for (place, space) in spaces.enumerated() {
            for (id, panel) in space.panels {
                // As it is by now: the value of the one before may have changed the arrangement.
                let isShown = !spaces[place].now.hidden.contains(id)
                if let shown = panel.shown, shown.value != isShown { shown.value = isShown }
            }
        }
    }

    /// Each value names a panel that shows, and none while none of its panels does: then any name brings one back. Where
    /// several show, as after the user moved the tabs apart, it is the one the user brought forward last, or the one it
    /// names already. Only what changed here is told: another window or workspace may have the same value.
    private func nameFronts(_ brought: String? = nil) {
        for index in fronts.indices {
            // As it is by now: the value of the one before may have brought a panel of this one forward.
            let front = fronts[index]
            guard let now = spaces.first(where: { $0.name == front.space })?.now else { continue }
            let isHere = front.space == space?.name
            let shown = front.ids.filter { now.isSeen($0) && !(isHere && cramped.contains($0)) }
            let new = [brought, front.value.value, front.named].lazy.compactMap { $0 }.first(where: shown.contains)
            let name = new ?? shown.first ?? ""
            guard name != front.named else { continue }
            fronts[index].named = name
            front.value.value = name
        }
    }

    // MARK: Panels the window has no room for

    /// Notes the panel that was asked for. True when its area had folded for want of room: it is the last to fold in the
    /// next building.
    @discardableResult private func ask(forPanel id: String) -> Bool {
        asked = id
        guard cramped.contains(id) else { return false }
        cramped.subtract(space?.now.root?.neighbours(of: id) ?? [id])
        return true
    }

    /// The areas of these panels have no room now. A panel says it is folded meanwhile, so the app that sets its `folded`
    /// to false, or names it in the `front` of its tabs, asks for it. The arrangement keeps it open.
    func cramp(_ out: Set<String>) {
        guard let space else { return }
        // Also where they are the same as before: a building told them that they are open.
        for id in out where space.now.isSeen(id) { tell(space.panels[id], folded: true) }
        guard out != cramped else { return }
        cramped = out
        nameFronts()
    }

    /// Tells the app whether a panel is folded.
    func tell(_ panel: Panel?, folded: Bool) {
        guard let panel, let value = panel.folded, value.value != folded else { return }
        let before = telling
        telling = value
        value.value = folded
        telling = before
    }

    private func foldWasSet(_ panel: Panel) {
        let id = panel.id
        guard panel.folded !== telling, panel.folded?.value == false, ask(forPanel: id) else { return }
        nameFronts(id)
        node?.build()
    }

    // MARK: Reset, and the arrangements that are kept

    var canUndoReset: Bool { space?.beforeReset != nil }

    /// "Reset this workspace", and on the same line "undo reset" until the layout changes again.
    func resetOrUndo() {
        guard let place else { return }
        if let before = spaces[place].beforeReset {
            (spaces[place].now, spaces[place].beforeReset) = (before, nil)
        } else {
            guard spaces[place].now != spaces[place].start else { return }
            (spaces[place].beforeReset, spaces[place].now) = (spaces[place].now, spaces[place].start)
        }
        grown[spaces[place].name] = nil
        keep()
        node?.build()
        settleFloats()
    }

    /// The arrangements the user kept in the workspace that shows.
    var saved: [Saved] { space.map { saved(in: $0.name) } ?? [] }

    /// The settings hold the one list of each workspace's name, and every window with a workspace of that name
    /// reads it there. A workspace without a name, and one of an app that keeps no settings, has a list of its own.
    private func saved(in workspace: String) -> [Saved] {
        guard let store, !workspace.isEmpty else { return unfiled[workspace] ?? [] }
        return store.read().spaces[workspace]?.saved ?? []
    }

    /// The kept arrangement that is the one on screen now, if one is.
    var savedNow: Int? { saved.firstIndex { $0.arrangement == space?.now } }

    /// "Save this arrangement"; and while the arrangement on screen is a kept one, the same line takes it
    /// off the list again. Without a name it gets the next number.
    func saveOrRemove(as given: String? = nil) {
        guard let space else { return }
        var list = saved
        if let kept = savedNow {
            list.remove(at: kept)
        } else if list.count < Kept.mostSaved {
            list.append(Saved(name: given ?? nextName, arrangement: space.now))
        }
        if store == nil || space.name.isEmpty { unfiled[space.name] = list }
        keep([space.name: list])
        bringSaved(of: [space.name])
    }

    /// The first number that no kept arrangement of the workspace that shows is named by.
    private var nextName: String {
        let taken = Set(saved.map(\.name))
        return (1...Kept.mostSaved + 1).lazy.map(Words.arrangement).first { !taken.contains($0) } ?? ""
    }

    /// The field beside "save this arrangement" that asks for the name it is kept under. The next number stands there already:
    /// return keeps it.
    func askName() -> NamingNode {
        NamingNode(
            Words.arrangementName, name: nextName, act: Words.save, check: { [weak self] in self?.wrong(with: $0) },
            done: { [weak self] in self?.saveOrRemove(as: $0) })
    }

    /// What is wrong with a name for the arrangement on screen. Two that differ in capitals alone are one name: a theme may
    /// write all of them small.
    private func wrong(with name: String) -> String? {
        if name.isEmpty { return Words.noName }
        if !isName(name) { return Words.longName }
        return saved.contains { $0.name.lowercased() == name.lowercased() } ? Words.nameTaken : nil
    }

    /// A command for each kept arrangement of a workspace (spec section 7: "a saved arrangement with its own
    /// key"). It shows the workspace and puts the arrangement on screen.
    // shortcut: the id holds the arrangement's name, which is a word of the language the app ran in when it
    // was kept; give a kept arrangement a number of its own when an app is translated.
    private func savedCommands(of workspace: String) -> [Command] {
        saved(in: workspace).map { saved in
            let name = saved.name
            return Command(
                "view.arrangement.\(workspace).\(name)",
                name: workspace.isEmpty ? name : Words.keptArrangement(name, in: workspace),
                work: .window { $0.desk?.desk.use(name, in: workspace) ?? false },
                can: { $0.desk?.desk.offers(workspace) ?? false }, offHintIn: Self.offHint)
        }
    }

    /// Puts the kept arrangement of this name on screen, in its workspace. False when there is none.
    @discardableResult func use(_ name: String, in workspace: String) -> Bool {
        guard offers(workspace), let space = spaces.first(where: { $0.name == workspace }),
            let kept = saved(in: workspace).first(where: { $0.name == name })
        else { return false }
        show(workspace)
        change { $0 = kept.arrangement.fitted(to: space.start) }
        return true
    }

    /// The commands of the kept arrangements follow the lists of these workspaces. Only the window's own desk
    /// has such commands, not that of a `Tabs` inside one of its panels.
    // shortcut: panels that stand in no workspace have a list for each window and one set of commands for all, that
    // of the window that changed its list last; give those lists a name when an app has two such windows.
    private func bringSaved(of changed: [String]) {
        guard let node, let surface = node.surface, surface.desk === node else { return }
        surface.commands?.bring(changed.map { ($0, savedCommands(of: $0)) })
    }

    // MARK: The settings file

    /// Takes what the settings file kept: for each workspace its arrangement, fitted to the panels the app
    /// has now, and the workspace that showed. Once: a desk has one store.
    func attach(_ new: Store?) {
        // Tabs that stand in no workspace have nothing to keep, and would write their empty name as the one that shows.
        guard store == nil, let new, names.contains(where: { !$0.isEmpty }) else { return }
        store = new
        let kept = new.read()
        for (place, space) in spaces.enumerated() where !space.name.isEmpty && space.page == nil {
            guard let read = kept.spaces[space.name], read.isSound else { continue }
            // What was measured before the settings were read is the start of a panel that is folded in them.
            openWidths.merge((read.widths ?? [:]).filter { space.panels[$0.key] != nil }) { _, kept in kept }
            for area in read.grown ?? [] { grown[space.name, default: [:]][area.panels] = area }
            if var now = read.now?.fitted(to: space.start) {
                // Where no layout button is, nothing brings a panel back: none is hidden or floats there
                // but those the app wrote so, whatever the file says.
                if !hasLayoutMenu { (now.hidden, now.floating) = (space.start.hidden, space.start.floating) }
                spaces[place].now = now
            }
        }
        nameFronts()
        tellShown()
        // While the workspaces wait, only a page comes back: a workspace would show without what it is for.
        if let name = kept.current, offers(name) { current.value = name }
        // A workspace the file has no arrangement for says nothing of what another window keeps.
        bringSaved(of: tabs.filter { !saved(in: $0).isEmpty })
    }

    /// Writes the arrangement of each workspace. The lists of kept ones are written as the settings have them now,
    /// but those that `changed`: another window may have changed them since this one was opened.
    private func keep(_ changed: [String: [Saved]] = [:], brought: String? = nil) {
        nameFronts(brought)
        tellShown()
        write(changed)
    }

    /// Writes how the workspaces are now, as at the end of a run: an area may have grown since anything was arranged.
    func write(_ changed: [String: [Saved]] = [:]) {
        guard let store else { return }
        let filed = store.read().spaces
        var kept: [String: Kept] = [:]
        for space in spaces where !space.name.isEmpty && space.page == nil {
            // A workspace as the app wrote it is not kept: the app may write it anew.
            let list = changed[space.name] ?? filed[space.name]?.saved ?? []
            let widths = openWidths.filter { space.now.folded.contains($0.key) }
            // Only of areas there are, in the order they stand in.
            let grown = (space.now.root?.all ?? []).compactMap { $0.hugs ? self.grown[space.name]?[$0.inOrder] : nil }
            kept[space.name] = Kept(
                now: space.now == space.start ? nil : space.now, saved: list.isEmpty ? nil : list,
                widths: widths.isEmpty ? nil : widths, grown: grown.isEmpty ? nil : grown)
        }
        store.write(current.value, kept)
    }

    // MARK: Panels that float

    /// The window of a panel that floats comes to the front: asked for again while it is open, it does.
    func bringForward(_ id: String) {
        guard let space, let float = floats["\(space.name)/\(id)"], float.isOpen else { return }
        float.shown.tellWatchers()
    }

    /// Opens a window for each panel of the workspace that floats and is not hidden, and closes the windows
    /// of the others.
    func settleFloats() {
        guard let space, let follow else { return }
        let wanted = Set(space.now.floating.subtracting(space.now.hidden).map { "\(space.name)/\($0)" })
        for (key, float) in floats where float.isOpen && !wanted.contains(key) {
            floats[key]?.isOpen = false
            float.shown.value = false
        }
        for id in space.now.floating.subtracting(space.now.hidden) {
            let key = "\(space.name)/\(id)"
            if let float = floats[key] {
                floats[key]?.isOpen = true
                float.shown.value = true
                continue
            }
            guard let panel = space.panels[id] else { continue }
            let shown = Value(true, undo: false)
            // Closed by its own close button, the panel is hidden: the layout menu brings it back.
            let watch = shown.watch { [weak self, weak shown] in
                guard let self, shown?.value == false, floats[key]?.isOpen == true else { return }
                floats[key]?.isOpen = false
                setHidden(id, true)
            }
            floats[key] = (shown, watch, true)
            var window = Window(panel.title.value, kind: .tool, remember: .named("panel.\(key)"), shown: shown) {
                Made { [weak self] in PanelNode(panel, desk: self) }
            }
            window.follows = panel.title
            follow(window)
        }
    }
}
