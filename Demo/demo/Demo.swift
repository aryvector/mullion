import Foundation
import Mullion

// The demo app: every control in every state and theme, one page for each family of controls.
// Start it with `swift run demo`. What follows `--` chooses what it shows:
//   --page tokens    the theme that is worn and every colour and text size of it (the page at start)
//   --page layout    the parts that lay others out
//   --page text      text, headings, key chips, icons and pictures
//   --page buttons   buttons, the main button, toggle buttons and links
//   --page choices   tick boxes, choices, switches, sliders, progress bars and a meter
//   --page fields    text fields, number and search fields, text areas and selects
//   --page keys      key fields and colour fields
//   --page lists     a list, a tree and a table
//   --page commands  controls made from commands, tool strips and rows that move
//   --page shortcuts the shortcuts editor
//   --page look      the theme picker
//   --page panels    window parts: a title bar with workspaces, panels, tabs, splits and the layout menu
//   --page messages  messages in place, an empty state, a dialog, hints and tooltips
//   --page more      what an app adds: parts in the title bar, a second window, rows in command search, a
//                    shortcut set, commands of the library's renamed; several rows selected
//   --page own       what an app draws itself: a custom part, a hosted view and a block
//   --page empty     a window with nothing in it, for the memory budget
//   --page hello     the small window of the spec's first section, for the budget of the start
//   --theme <file>   reads a theme file and wears its theme
//   --tool           opens a small tool window beside the first
// Keys: T takes the next text size on every page but empty and hello; 1 to 4, 0 and C choose the theme on the
// tokens page; N changes one box on the layout page and one text on the text page. Each is a command of the app:
// it stands in the menu bar, in command search and in the shortcuts editor.
// A page is chosen when the app starts: each has a window to itself, as its pictures and its tests hold it.

@main
struct Demo: App {
    /// The running app, for the pages that show the theme and switch it. Set before the first window is made.
    @MainActor private final class Running {
        var program: Program?
        /// The name of the theme of `--theme`.
        var theme: String?
        /// What the keys of the page that shows do, by their character.
        var keys: [String: () -> Void] = [:]
    }

    private let running = Running()
    private let commandsPage = CommandsPage()
    private let listsPage = ListsPage()
    private let panelsPage = PanelsPage()
    private let morePage = MorePage()
    private var isMore: Bool { Self.value("--page") == "more" }

    private static func value(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        return arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    var window: Window {
        let (width, height) = (DemoData.windowSize.width, DemoData.windowSize.height)
        switch Self.value("--page") {
        case "empty": return Window(DemoData.name, width: width, height: height) {}
        case "hello": return HelloPage().window
        case "layout":
            let page = LayoutPage()
            running.keys = keys(of: page.keys)
            return Window(DemoData.name, width: width, height: height) {
                page.part
            } status: {
                for part in page.status { part }
            }
        case "fields": return plain(FieldsPage().part)
        case "buttons": return plain(ButtonsPage().part)
        case "choices": return plain(ChoicesPage().part)
        case "keys": return plain(KeysPage().part)
        case "lists": return plain(listsPage.page)
        case "commands": return plain(commandsPage.part)
        case "shortcuts": return plain(Column { ShortcutsEditor() })
        case "look": return plain(Column { ThemePicker() })
        case "panels":
            running.keys = textKey
            return panelsPage.window
        case "messages":
            running.keys = textKey
            return MessagesPage().window
        case "more":
            running.keys = textKey
            return morePage.window
        case "own": return plain(OwnPage().part)
        case "text":
            let page = TextPage()
            running.keys = keys(of: page.keys)
            return Window(DemoData.name, width: width, height: height) { page.part }
        default:
            guard let look = running.program?.look else { return Window(DemoData.name) {} }
            let page = TokensPage(look: look)
            running.keys = keys(of: page.keys)
            return Window(DemoData.name, width: width, height: height) { page.part }
        }
    }

    /// A page's own keys, and the key of the text size.
    private func keys(of page: [String: () -> Void]) -> [String: () -> Void] {
        page.merging(textKey) { first, _ in first }
    }

    /// A page that has no keys of its own.
    private func plain(_ part: any Part) -> Window {
        running.keys = textKey
        return Window(DemoData.name, width: DemoData.windowSize.width, height: DemoData.windowSize.height) { part }
    }

    /// The pages' keys as commands. A page is made with its window, after the commands are asked for, so a
    /// command looks its key up when it runs.
    var commands: [Command] {
        func key(_ character: Character, _ id: String, _ name: String) -> Command {
            Command("demo.\(id)", name: name, key: Key(character)) { [running] in running.keys[String(character)]?() }
        }
        var commands = [key("t", "textSize", "Next text size")]
        switch Self.value("--page") {
        case "empty", "hello", "fields", "buttons", "choices", "keys", "shortcuts", "look", "messages", "own":
            break
        case "panels": commands += panelsPage.commands
        case "lists": commands += listsPage.commands
        case "more": commands += morePage.commands
        case "commands": commands += commandsPage.commands
        case "layout", "text": commands.append(key("n", "change", "Change the sample"))
        default:
            commands += (1...DemoData.themeKeys).map { key(Character("\($0)"), "theme\($0)", "Wear theme \($0)") }
            commands += [key("0", "follow", "Follow the system"), key("c", "contrast", "More contrast")]
        }
        return commands
    }

    var windows: [Window] { isMore ? morePage.windows : [] }
    var searchRows: [SearchRow] { isMore ? morePage.searchRows : [] }
    var shortcutSets: [ShortcutSet] { isMore ? morePage.shortcutSets : [] }

    /// The key T takes the next step of the text size setting, and after the largest the theme's own size.
    private var textKey: [String: () -> Void] {
        guard let look = running.program?.look else { return [:] }
        return [
            "t": {
                let next = (look.textStep ?? -1) + 1
                look.setTextStep(next < look.theme.textSteps.count ? next : nil)
            }
        ]
    }

    private static func end(_ reason: String) -> Never {
        FileHandle.standardError.write(Data("\(DemoData.name): \(reason)\n".utf8))
        exit(1)
    }

    /// Mullion's own themes and the one of `--theme`, as an app gives its own: a kept choice of it is then known. A
    /// broken file ends the demo with what is wrong in it.
    var tokens: TokenSet {
        get throws {
            let bundled = try TokenSet.bundled()
            guard let file = Self.value("--theme") else { return bundled }
            do throws(TokenProblem) {
                // At the app's start, before its first window: the one time a file is read on the main thread.
                let all = try bundled.adding(theme: TokenSet.contents(of: URL(fileURLWithPath: file)))
                running.theme = all.themeNames.first { !bundled.themeNames.contains($0) }
                return all
            } catch {
                Self.end(error.line.map { "line \($0): \(error.message)" } ?? error.message)
            }
        }
    }

    static func main() {
        let demo = Demo()
        Program.run(demo) { program in
            demo.running.program = program
            if let theme = demo.running.theme { program.look.choose(.pinned(theme)) }
            if CommandLine.arguments.contains("--tool") {
                // After the first window, so that it stays the first.
                DispatchQueue.main.async {
                    program.open(
                        Window(
                            DemoData.toolName, width: DemoData.toolSize.width, height: DemoData.toolSize.height,
                            kind: .tool
                        ) { LayoutPage.sample("tool") })
                }
            }
        }
    }
}
