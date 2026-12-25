import Foundation
import os

/// What an app keeps between runs, as its settings file holds it (spec section 4, `settings`).
struct Kept: Encodable, Equatable, Sendable {
    static let newestFormat = 1
    /// Places are kept for this many windows at most; a file with more is not one this library wrote.
    static let mostWindows = 64

    var format = Kept.newestFormat
    /// The theme the user pinned. Without one the app follows the system with `day` and `night`.
    var theme: String?
    var day: String?
    var night: String?
    var contrast: Bool?
    /// The step of the text size setting, counted from the smallest.
    var text: Int?
    /// The place and size of each window that is remembered, by its name: x, y, width, height, in points of
    /// the screen.
    var windows: [String: [Double]]?
    /// The name of the shortcut set in use, and the user's own sets (spec section 7).
    var keySet: String?
    var keySets: [SetFile]?
    /// The workspace that shows, and what the user did with each workspace, by its name (spec section 8).
    var workspace: String?
    var workspaces: [String: Desk.Kept]?
    /// No app has more workspaces; a file with more is not one this library wrote.
    static let mostWorkspaces = 64
    /// No user keeps more sets than this; a file with more is not one this library wrote.
    static let mostSets = Shortcuts.mostOwn
    /// How deep the file nests at most: six values lead to the layout of a kept arrangement, each split
    /// inside a split adds two, and the panel ids of an area are two below it.
    static let deepest = 6 + 2 * Arrangement.deepest + 2

    /// True when every value is one this library could have written: `KeptReader` reads no other. A file is never
    /// trusted (spec section 16).
    var isSound: Bool {
        let given = [keySet, workspace].compactMap { $0 } + (windows ?? [:]).keys + (workspaces ?? [:]).keys
        let sets = keySets ?? []
        return (1...Self.newestFormat).contains(format)
            && [theme, day, night].allSatisfy { $0.map(isName) != false } && given.allSatisfy(TokenNames.isShort)
            && (windows?.count ?? 0) <= Self.mostWindows && windows?.values.allSatisfy(Self.isBox) != false
            && (workspaces?.count ?? 0) <= Self.mostWorkspaces && workspaces?.values.allSatisfy(\.isSound) != false
            // Two sets of one name: the second could never be chosen.
            && sets.count <= Self.mostSets && sets.allSatisfy(\.isSound) && Set(sets.map(\.name)).count == sets.count
    }

    /// A place on the screen and a size, no number of them larger than any number of a tokens file.
    static func isBox(_ box: [Double]) -> Bool {
        box.count == 4 && box.allSatisfy { abs($0) <= TokenNames.largestNumber } && box[2] >= 1 && box[3] >= 1
    }

    var choice: ThemeChoice? {
        if let theme { return .pinned(theme) }
        if let day, let night { return .followSystem(day: day, night: night) }
        return nil
    }
}

/// The app's settings: one readable text file in a folder of its own (spec section 4).
///
/// The file is read once, at start, as input that is not trusted. It is written to a new file that then takes
/// the old one's place, so a crash leaves one whole file (spec section 16).
@MainActor final class Settings {
    nonisolated static let fileName = "settings.json"
    nonisolated static let setAsideName = "settings.broken.json"
    /// The file this library writes is a few hundred bytes without shortcut sets of the user's own, and is
    /// never written larger than this. Anything larger is not a settings file.
    nonisolated static let largestFile = 1 << 20

    /// Nil for an app that keeps no settings.
    private let folder: URL?
    var kept = Kept()
    /// What the file holds now, so that an unchanged setting writes nothing.
    private var written: Kept?
    /// A file that could not be read is moved aside before the first write, not written over: under this
    /// name, beside any that was set aside before.
    private var setsAside: String?
    /// So many broken files are kept at most; the last of them is then the one that is replaced.
    static let mostAside = 8
    /// A file written by a newer version of the library is left alone.
    private var writes = true
    /// True once a state the file could not hold was said.
    private var refused = false
    /// How many writes of the file ran on the main thread, for the test of "the main thread never waits".
    let writesOnMain = OSAllocatedUnfairLock(initialState: 0)

    /// The file is written by one queue, in the order asked, so that the main thread never waits for the
    /// disk (spec section 15).
    private let disk = DispatchQueue(label: Settings.fileName, qos: .utility)
    /// Told what went wrong in a write, on the thread that wrote.
    var failed: (@Sendable (String) -> Void)?

    /// Waits until every write asked for so far has ended: for the end of the app, which must not end before
    /// its file is whole, and for a test that reads the file.
    func wait() { disk.sync {} }
    /// What went wrong while reading or writing, or was asked for and is not there, in plain words, each once.
    /// Empty when nothing did.
    private(set) var problems: [String] = []

    func add(_ problem: String) { if !problems.contains(problem) { problems.append(problem) } }

    init(folder: URL?) {
        self.folder = folder
        guard let folder else { return }
        let data: Data
        do {
            data = try PlainFile.bytes(of: folder.appendingPathComponent(Self.fileName), atMost: Self.largestFile)
        } catch .missing {
            // No file yet: the usual settings, and nothing to write until one of them changes.
            written = kept
            return
        } catch {
            setAside(in: folder)
            return
        }
        // The format is read alone and first: a newer one may write a value in a way this one cannot read,
        // and its file is newer, not broken.
        struct Head: Decodable {
            var format: Int
        }
        if let head = try? JSONDecoder().decode(Head.self, from: data), head.format > Kept.newestFormat {
            writes = false
            problems.append(Words.settingsNewer)
            return
        }
        // One odd value does not cost the user every setting: it is left out and named, the rest is used. A file
        // that is no JSON, or gives a name twice, is broken as a whole.
        var reader = KeptReader()
        guard let root = try? JSONReader.read(data, deepest: Kept.deepest), let read = reader.settings(root) else {
            setAside(in: folder)
            return
        }
        (kept, written) = (read, read)
        if reader.leftCount > 0 { setAside(in: folder, leftOut: reader.places) }
    }

    /// Notes that the file is to be kept under another name before the first write, and says why: it could
    /// not be read, or the values at these places were left out.
    private func setAside(in folder: URL, leftOut places: String? = nil) {
        let names = [Self.setAsideName] + (2...Self.mostAside).map { "settings.broken.\($0).json" }
        let free = names.first { !FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
        let name = free ?? names[names.count - 1]
        setsAside = name
        problems.append(places.map { Words.settingsPartly($0, name) } ?? Words.settingsBroken(name))
    }

    func window(_ name: String) -> CGRect? {
        guard let box = kept.windows?[name], box.count == 4 else { return nil }
        // "A window's size is whole points", also when the file says otherwise.
        return CGRect(x: box[0], y: box[1], width: box[2].rounded(), height: box[3].rounded())
    }

    /// Notes a window's place and size under its name. A name or a place the file could not hold is not kept.
    func keep(window name: String, _ frame: CGRect) {
        var windows = kept.windows ?? [:]
        windows[name] = [frame.minX, frame.minY, frame.width, frame.height]
        var new = kept
        new.windows = windows
        take(new)
    }

    /// Takes a new state when the file could hold it. One it could not hold is said, once a run, and what
    /// was kept before stays.
    private func take(_ new: Kept) {
        guard !new.isSound else {
            kept = new
            return
        }
        guard !refused else { return }
        refused = true
        let problem = Words.settingsNotKept(Words.settingsTooMuch)
        add(problem)
        failed?(problem)
    }

    func keep(_ choice: ThemeChoice, contrast: Bool, textStep: Int?) {
        (kept.theme, kept.day, kept.night) = (nil, nil, nil)
        switch choice {
        case .pinned(let name): kept.theme = name
        case .followSystem(let day, let night): (kept.day, kept.night) = (day, night)
        }
        kept.contrast = contrast
        kept.text = textStep
    }

    /// Notes the workspace that shows and what the user did with each of these workspaces.
    func keep(workspace: String, _ spaces: [String: Desk.Kept]) {
        var new = kept
        new.workspace = workspace
        new.workspaces = (kept.workspaces ?? [:]).merging(spaces) { $1 }
        take(new)
    }

    /// Notes the shortcut set in use and the user's own sets.
    func keep(keySet active: String?, own: [ShortcutSet]) {
        var new = kept
        (new.keySet, new.keySets) = (active, own.isEmpty ? nil : own.map(SetFile.init))
        take(new)
    }

    /// Writes the file when something changed since it was last written. The write is handed to the queue:
    /// who must have the file on the disk calls `wait` after it.
    func save() {
        guard let folder, writes, kept != written else { return }
        let (kept, aside, failed, onMain) = (kept, setsAside, failed, writesOnMain)
        // Taken as written at once, so that the next change is compared with this one. A write that fails
        // says so, and the next change is written whole again.
        (written, setsAside) = (kept, nil)
        disk.async { [weak self] in
            if Thread.isMainThread { onMain.withLock { $0 += 1 } }
            guard let problem = Self.write(kept, into: folder, movingAside: aside) else { return }
            failed?(problem)
            Task { @MainActor in
                self?.add(problem)
                self?.written = nil
                if let aside { self?.setsAside = aside }
            }
        }
    }

    /// How a window's workspaces read and write this file.
    var deskStore: Desk.Store {
        Desk.Store { [self] in
            (kept.workspace, kept.workspaces ?? [:])
        } write: { [self] current, spaces in
            keep(workspace: current, spaces)
            save()
        }
    }

    /// Writes one state of the settings to a new file that then takes the old one's place. Answers what went
    /// wrong, or nil.
    private nonisolated static func write(_ kept: Kept, into folder: URL, movingAside: String?) -> String? {
        let file = folder.appendingPathComponent(fileName)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(kept)
            // A file the next start would refuse as too large is not written: the one of before stays.
            guard data.count <= largestFile else { return Words.settingsNotKept(Words.settingsTooMuch) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let movingAside {
                let aside = folder.appendingPathComponent(movingAside)
                try? FileManager.default.removeItem(at: aside)
                try FileManager.default.moveItem(at: file, to: aside)
            }
            try data.write(to: file, options: .atomic)
            return nil
        } catch {
            return Words.settingsNotKept(error.localizedDescription)
        }
    }
}
