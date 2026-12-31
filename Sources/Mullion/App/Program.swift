import AppKit

/// A running app: the theme it wears, its settings and its open windows.
@MainActor package final class Program: NSObject, NSApplicationDelegate {
    package let look: Look
    let settings: Settings
    private let undo: Undo
    private let driven: Bool
    private(set) var hosts: [WindowHost] = []
    /// True in a driven app whose clock runs: one that was not started with `--still` (spec section 23).
    private var runsUnseen = false
    /// What hands the app its mistakes, from before the program was made until it ends.
    private var mistakes: Mistake.Watch?
    private var system: SystemLook?
    /// The system's colour picker is one panel for the app: every window opens it through this.
    private let picker = ColorPicker()
    let commands: CommandBook
    private(set) var menus: Menus?
    /// The shortcut set whose problems were said last, and the watch that says those of the next.
    private var loaded: String?
    private var following: Watch?
    /// The app's value for whether the look is changed (`App.lookIsChanged`), and what hears the app set it.
    private var lookIsChanged: Value<Bool>?
    private var resetting: Watch?
    /// What tells the app which of its commands ran (`App.ran`).
    private var telling: Watch?
    private var retaking: Watch?
    private weak var settingsHost: WindowHost?
    /// The app's first window, which a click on the Dock icon opens again when none is open.
    var first: Window?
    var quitsWithLastWindow = true
    /// The further windows that are open, each by the value that says so, and the watching of those values.
    private(set) var opened: [ObjectIdentifier: WindowHost] = [:]
    private var followed: [Watch] = []
    /// Every screen of the Mac. A test gives its own.
    var screens: @MainActor () -> [Screen] = Screen.all
    /// The window that goes because its screen does: nobody closed it.
    private weak var leaving: WindowHost?
    /// The watches for the keys that the system hands to no window, and for the presses outside a menu's window.
    private var keptKeys: Any?
    private var presses: Any?
    /// The tool window that was pressed last, until the user works in another window, and the window that got the keyboard
    /// last.
    private weak var toolPressed: NSWindow?
    private weak var keyed: NSWindow?
    /// How wide and how tall the settings window opens, in targets: room for the picker and a dozen commands.
    private static let settingsTargets = 30.0

    /// What the app is called where the system asks for a name: in the menu bar, and for its settings folder
    /// when it has no bundle id (spec section 19).
    nonisolated static var appName: String { ProcessInfo.processInfo.processName }

    init(look: Look, settings: Settings, undo: Undo, driven: Bool, commands: CommandBook = CommandBook { [] }) {
        self.commands = commands
        self.look = look
        self.settings = settings
        self.undo = undo
        self.driven = driven
        super.init()
        // What the user chose before wins over what the app starts with. A theme that is no longer there is
        // passed over, and the app wears what it would without the setting.
        let wearsUsual = settings.kept.choice.map { !look.choose($0) } ?? false
        // Every name that is gone, also one that the choice does not hang on: the next write drops it.
        var gone: [String] = []
        for name in [settings.kept.theme, settings.kept.day, settings.kept.night].compactMap({ $0 })
        where !look.tokens.themeNames.contains(name) && !gone.contains(name) { gone.append(name) }
        if !gone.isEmpty { settings.add(Words.keptThemesGone(gone.joined(separator: ", "), usual: wearsUsual)) }
        look.setMoreContrast(settings.kept.contrast ?? false)
        // A size the theme does not have is said, and the nearest it has is taken and kept.
        var step = settings.kept.text
        if let asked = step, let last = look.theme.textSteps.indices.last, !(0...last).contains(asked) {
            settings.add(Words.keptTextSize(asked, last: last))
            step = min(max(asked, 0), last)
        }
        look.setTextStep(step)
        look.chosen = { [weak self] in self?.keep() }
        // A set that is chosen or changed is kept at once, as a theme is.
        commands.shortcuts.keep = { [weak self] active, own in
            self?.settings.keep(keySet: active, own: own)
            self?.settings.save()
        }
        ShortcutsEditor.follow(commands.shortcuts)
        loaded = commands.shortcuts.active
        following = commands.watch { [weak self] in self?.sayClashes() }
        // A write that fails while the app runs is said in each window open, as a file that could not be read.
        settings.failed = { [weak self] problem in
            Self.say(problem)
            Task { @MainActor in
                for host in self?.hosts ?? [] { host.surface.notice = problem }
            }
        }
    }

    /// The shortcut sets of an app: those it ships, and the user's own and the one in use as they were kept.
    /// A key of a kept set that cannot be read is left out, and said.
    static func shortcuts(_ builtIn: [ShortcutSet], kept settings: Settings, system: SystemKeys = SystemKeys())
        -> Shortcuts
    {
        let own = (settings.kept.keySets ?? []).map { file in
            let (set, notes) = file.read()
            notes.forEach(say)
            return set
        }
        return Shortcuts(builtIn: builtIn, own: own, active: settings.kept.keySet, system: system)
    }

    /// "Two commands on one key in the same place is reported when the set is loaded" (spec section 7): said
    /// once for each set that comes into use, with the keys of it that macOS keeps.
    private func sayClashes() {
        guard commands.shortcuts.active != loaded else { return }
        loaded = commands.shortcuts.active
        sayProblems()
    }

    func sayProblems() { commands.problems { [look] in look.written($0) }.forEach(Self.say) }

    /// Opens a window and shows it.
    package func open(_ window: Window) { show(window) }

    @discardableResult private func show(_ window: Window) -> WindowHost {
        // One over the whole screen gives the keyboard back to the window it came from.
        weak let before =
            window.kind == .screen && window.on == nil ? NSApplication.shared.windows.first(where: \.hasKeyboard) : nil
        // The parts of a window look for the commands when they are built: the surface has them before.
        let host = WindowHost(
            window, look: look, undo: undo, driven: driven, kept: window.keptName.flatMap(settings.window),
            screen: window.on == nil ? mainScreen?.frame : asked(by: window)?.frame
        ) { [self] surface in
            surface.runsUnseen = runsUnseen
            surface.colorPicker = picker
            surface.commands = commands
            surface.openSettings = { [weak self] in self?.openSettings() }
            surface.followWindow = { [weak self] in self?.follow([$0]) }
            surface.deskStore = settings.deskStore
            // Each is also on the error output, on a line of its own.
            surface.notice = settings.problems.joined(separator: " ")
        }
        host.closed = { [weak self] host in
            self?.keep()
            self?.hosts.removeAll { $0 === host }
            self?.clearScreen()
            if host.window.hasKeyboard, before?.isVisible == true { before?.makeKey() }
            // Closed by the user: the value that opened it says so.
            if host !== self?.leaving { window.shown?.value = false }
            self?.readScreens()
            self?.quitIfLast()
        }
        host.gotKeyboard = { [weak self] in self?.gotKeyboard($0) }
        host.toolInHand = { [weak self] in self?.toolInHand }
        host.changedScreen = { [weak self] in self?.readScreens() }
        hosts.append(host)
        clearScreen()
        host.show(driven: driven)
        readScreens()
        return host
    }

    /// Notes which screens have none of the app's work on them.
    func readScreens() {
        let free = Screen.free(of: screens(), beside: hosts.filter(\.isMain).map(\.window.frame))
        if Screen.held.value != free { Screen.held.value = free }
    }

    /// The screen a window is to cover, while that one is free.
    private func asked(by window: Window) -> Screen? {
        window.on.flatMap { on in Screen.held.value.first { $0.id == on.value } }
    }

    /// The screen the app's main window is on.
    private var mainScreen: NSScreen? {
        (NSApplication.shared.mainWindow ?? hosts.first { !($0.window is NSPanel) && !$0.isBeside }?.window)?.screen
    }

    /// While a window covers the whole screen the menu bar and the Dock are away, and the tool windows that were open
    /// float over nothing. A driven app stays out of sight and changes nothing of the screen.
    private func clearScreen() {
        guard !driven else { return }
        let application = NSApplication.shared
        // Beside the app's work the menu bar and the Dock stay where they are, so what covers that screen lies over them,
        // and a tool window over it. In front of another app it lies over nothing.
        let over = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        let isOver = application.isActive && hosts.contains(where: \.isBeside)
        for host in hosts where host.isBeside { host.window.level = isOver ? over : .normal }
        let covers = hosts.contains { $0.fillsScreen && !$0.isBeside }
        for host in hosts where host.window is NSPanel {
            host.window.level = covers ? .normal : isOver ? NSWindow.Level(rawValue: over.rawValue + 1) : .floating
        }
        // Over a window in full screen both are away already, and what the system set for it stays.
        guard !application.presentationOptions.contains(.fullScreen) else { return }
        application.presentationOptions = covers ? [.hideDock, .hideMenuBar] : []
    }

    /// The window over the whole screen comes back with the app, and with the keyboard.
    package func applicationDidBecomeActive(_ notification: Notification) {
        hosts.last { $0.fillsScreen && !$0.isBeside }?.show(driven: driven)
        clearScreen()
    }

    /// What lies over a screen beside the app's work makes room for the other app.
    package func applicationDidResignActive(_ notification: Notification) { clearScreen() }

    /// A screen that was unplugged or has another size now: what covered it covers the one the app is on.
    package func applicationDidChangeScreenParameters(_ notification: Notification) {
        for host in hosts where host.fillsScreen && !host.isBeside { host.cover(mainScreen?.frame) }
        readScreens()
    }

    /// Takes the app's further windows: each is open while its value reads true, and one without a value
    /// from now on.
    func follow(_ windows: [Window]) {
        for window in windows {
            guard let shown = window.shown else {
                open(window)
                continue
            }
            followed.append(shown.watch { [weak self] in self?.settle(window) })
            if let on = window.on {
                followed.append(on.watch { [weak self] in self?.settle(window) })
                followed.append(Screen.held.watch { [weak self] in self?.settle(window) })
            }
            settle(window)
        }
    }

    private func settle(_ window: Window) {
        guard let shown = window.shown else { return }
        let key = ObjectIdentifier(shown)
        let host = opened[key].flatMap { host in hosts.contains { $0 === host } ? host : nil }
        if shown.value, window.on != nil {
            guard let screen = asked(by: window) else {
                opened[key] = nil
                leaving = host
                host?.window.close()
                leaving = nil
                return
            }
            if let host { host.cover(screen.frame) }
        }
        if shown.value {
            // Asked for again while it is open, the same window comes forward.
            if let host { host.show(driven: driven) } else { opened[key] = show(window) }
        } else {
            // Closed by its own button, the host is gone from `hosts` already: it is let go of here too.
            opened[key] = nil
            host?.window.close()
        }
    }

    /// A click on the Dock icon of an app that stayed open without a window: its first window opens again.
    package func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if isWithoutWindow, let first { open(first) }
        return true
    }

    /// The command "settings": the library's own settings window, with the theme picker and the shortcuts
    /// editor, opened once and brought forward after that. An app with settings of its own gives a command
    /// with the id `app.settings`, which stands in the place of this one.
    func openSettings() {
        if let host = settingsHost, hosts.contains(where: { $0 === host }) {
            host.show(driven: driven)
            return
        }
        let side = Self.settingsTargets * look.theme[.sizeTarget]
        open(
            Window(
                Words.settingsTitle, width: side, height: side, smallestWidth: side, smallestHeight: side / 2,
                remember: .named("settings")
            ) {
                Column {
                    Heading(Words.look, level: 2)
                    ThemePicker()
                    Heading(Words.shortcuts, level: 2)
                    ShortcutsEditor()
                }
                .padding(.space6)
            })
        settingsHost = hosts.last
    }

    /// The system keeps ⌃⇥ and ⌃⇧⇥ for its own walk through a window's controls and hands them to no window
    /// (measured: neither reaches a key handler). They are the keys of next panel and previous panel, so the app
    /// takes them before the system does, and offers them to the window they were pressed in.
    private func takeKeptKeys() {
        keptKeys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let key = Key(event) else { return event }
            let number = event.windowNumber
            let taken = MainActor.assumeIsolated {
                self?.typed(key, inWindow: number)
                return self?.takesKept(key, inWindow: number) ?? false
            }
            return taken ? nil : event
        }
    }

    /// A menu "closes on a click outside" (CONTROLS, "Menu"). A press in its own window is the surface's; one in
    /// another window of the app, on whatever part of it, closes it here and goes on to do its work there.
    private func watchPresses() {
        presses = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let number = event.windowNumber
            MainActor.assumeIsolated {
                for host in self?.hosts ?? [] where host.window.windowNumber != number { host.surface.closeMenu() }
                self?.pressed(inWindow: number)
            }
            return event
        }
    }

    /// The tool window the user works in though another window has the keyboard: the one pressed last, on a part that needs no
    /// keys. "Close window" is for it, and not for the window behind it.
    var toolInHand: NSWindow? { toolPressed?.isVisible == true ? toolPressed : nil }

    func pressed(inWindow number: Int) {
        guard let window = hosts.first(where: { $0.window.windowNumber == number })?.window else { return }
        toolPressed = window is NSPanel ? window : nil
    }

    /// A key with command held is a command's and says nothing of the window, as ⌘W itself. Any other is typed into its window.
    func typed(_ key: Key, inWindow number: Int) {
        if !key.held.contains(.command), toolPressed?.windowNumber != number { toolPressed = nil }
    }

    /// The keyboard went to another window, as by ⌘` or with one that opens: that one is in hand. The app coming back to the
    /// front gives it to the window that had it.
    private func gotKeyboard(_ window: NSWindow) {
        if let keyed, keyed !== window { toolPressed = nil }
        keyed = window
    }

    /// True when the key was control with tab and the window it was pressed in had a command for it.
    func takesKept(_ key: Key, inWindow number: Int) -> Bool {
        guard key.base == .named(.tab), key.held.contains(.control) else { return false }
        return hosts.first { $0.window.windowNumber == number }?.surface.keyPressed(key) ?? false
    }

    /// The menu bar, from the commands. The system is told again which menu lists the windows and which has
    /// its help search each time the bar is filled.
    /// - Parameter arranged: The app's menus (`App.menuBar`).
    func showMenus(in application: NSApplication, arranged: @escaping @MainActor () -> [BarMenu] = { [] }) {
        let menus = Menus(
            book: commands, appName: Self.appName, written: { [look] in look.written($0) }, arranged: arranged)
        let tell = { [weak menus, weak application] in
            application?.windowsMenu = menus?.windowMenu
            application?.helpMenu = menus?.helpMenu
        }
        menus.filled = tell
        application.mainMenu = menus.bar
        tell()
        self.menus = menus
    }

    /// Notes the user's choices and where each window is, and writes the settings file when something changed.
    func keep() {
        for host in hosts {
            if let name = host.keptName, let frame = host.keptFrame { settings.keep(window: name, frame) }
            host.surface.desk?.desk.write()
        }
        settings.keep(look.choice, contrast: look.ownContrast, textStep: look.textStep)
        settings.save()
        lookIsChanged?.value = look.isChanged
    }

    package func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        quitsWithLastWindow
    }

    /// The system asks the question above only when the last window it shows closes: a minimised window that
    /// is closed is not asked of (measured on macOS 27), and the app ran on with no window. So the app asks
    /// itself on the next turn, once what the close was part of has ended, as a driven command's answer. Only
    /// the running app's program does: a test's never ends its process.
    private func quitIfLast() {
        guard isWithoutWindow, quitsWithLastWindow, NSApplication.shared.delegate === self else { return }
        perform(#selector(quitWithNoWindow), with: nil, afterDelay: 0)
    }

    @objc private func quitWithNoWindow() { if isWithoutWindow { NSApplication.shared.terminate(nil) } }

    /// What is shown beside the app's work is no work.
    var isWithoutWindow: Bool { hosts.allSatisfy(\.isBeside) }

    /// Quitting closes every window, so each is asked as when it is closed alone (spec section 4, `onClose`).
    package func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Self.mayQuit(hosts) ? .terminateNow : .terminateCancel
    }

    /// True when no window refuses to close. The first that refuses is the last that is asked.
    static func mayQuit(_ hosts: [WindowHost]) -> Bool {
        // In all of them first: what one window saves may hold what is typed in another.
        for host in hosts { host.takeTyped() }
        return hosts.allSatisfy { $0.windowShouldClose($0.window) }
    }

    // The app does not end before its settings are whole on the disk.
    package func applicationWillTerminate(_ notification: Notification) {
        keep()
        settings.wait()
        // The system now closes each window. The user did not: a panel that floats does so at the next start too.
        for host in hosts { host.closed = nil }
    }

    /// Hands the look what the app chose: the theme it starts with and where its texts are.
    static func take(_ app: some App, into look: Look) {
        let choice = app.theme
        for name in look.missing(in: choice) { Mistake.found(Words.themeNotKnown(name)) }
        look.choose(choice)
        look.first = look.choice
        look.words = app.words
        look.textScale = held(app.textScale)
        look.tooltips = app.tooltips
    }

    /// A scale of the text that a window can still be used at.
    static func held(_ scale: Double) -> Double { scale.isFinite ? min(max(scale, 0.5), 3) : 1 }

    /// What goes wrong outside a window is said on the error output. A problem of the settings file is also
    /// said in the window (`Surface.notice`), and a mistake in app code is told to the app (`App.mistake`).
    nonisolated static func say(_ text: String) {
        FileHandle.standardError.write(Data("\(appName): \(plain(text))\n".utf8))
    }

    /// A message as the error output gets it. It may quote a name out of a file that is not trusted: a
    /// character that steers a terminal, ends a line or cannot be seen is written as its number.
    nonisolated static func plain(_ text: String) -> String {
        let steering: [Unicode.GeneralCategory] = [.control, .format, .lineSeparator, .paragraphSeparator]
        return text.unicodeScalars.map { scalar in
            steering.contains(scalar.properties.generalCategory)
                ? "\\u{\(String(scalar.value, radix: 16, uppercase: true))}" : String(scalar)
        }.joined()
    }

    private static func end(_ reason: String) -> Never {
        say(reason)
        exit(1)
    }

    /// Where the app's settings are: a folder named after the app in the user's folder for app data. Nil for
    /// an app that keeps none, and for a driven app that was given no scratch folder, so that a test never
    /// reads or writes a person's own settings.
    static func settingsFolder(keeps: Bool, driven: Bool, scratch: URL?) -> URL? {
        guard keeps else { return nil }
        if let scratch { return scratch }
        let name = Bundle.main.bundleIdentifier ?? appName
        guard !driven, !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return nil }
        do {
            let data = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            return data.appendingPathComponent(name)
        } catch {
            say(Words.settingsNotKept(error.localizedDescription))
            return nil
        }
    }

    /// Keeps the app's value true while the look is not the first one, and puts that one back when the app sets it false.
    private func tell(_ isChanged: Value<Bool>?) {
        guard let isChanged else { return }
        (lookIsChanged, isChanged.value) = (isChanged, look.isChanged)
        resetting = isChanged.watch { [weak self] in
            guard let look = self?.look, look.isChanged != isChanged.value else { return }
            if look.isChanged { look.wearFirst() } else { isChanged.value = false }
        }
    }

    /// The program of an app, before its first window: its look, its settings and its commands.
    static func start(_ app: some App, driven: Bool, scratch: URL?) -> Program {
        // Heard before the tokens and the commands are read: either can find a mistake (spec section 16).
        let mistakes = Mistake.Watch { app.mistake($0) }
        let tokens: TokenSet
        do {
            tokens = try app.tokens
        } catch let problem as TokenProblem {
            end(problem.message)
        } catch {
            end(error.localizedDescription)
        }
        guard
            let look = Look(
                tokens: tokens, systemIsDark: SystemLook.isDark, systemWantsContrast: SystemLook.wantsContrast)
        else { end(Words.noThemes) }
        take(app, into: look)

        let settings = Settings(folder: settingsFolder(keeps: app.settings, driven: driven, scratch: scratch))
        let sets = shortcuts(app.shortcutSets, kept: settings)
        let commands = CommandBook(rows: { app.searchRows }, shortcuts: sets, { app.commands })
        let program = Program(look: look, settings: settings, undo: app.undo, driven: driven, commands: commands)
        settings.problems.forEach(say)
        program.sayProblems()
        program.mistakes = mistakes
        program.telling = commands.watchRuns { app.ran($0) }
        program.tell(app.lookIsChanged)
        program.retaking = app.tokensVersion?.watch { [weak program] in
            do { program?.look.take(try app.tokens) } catch {
                say((error as? TokenProblem)?.message ?? error.localizedDescription)
            }
        }
        return program
    }

    /// Starts the app and returns when it quits. `ready` is told the program before the first window is asked
    /// for, for the demo, whose pages show the theme and switch it.
    package static func run(_ app: some App, ready: (Program) -> Void = { _ in }) -> Never {
        let application = NSApplication.shared
        #if DEBUG
            let paths = Driver.paths(in: CommandLine.arguments)
            let scratch = Driver.settingsFolder(in: CommandLine.arguments)
        #else
            let paths: (pipe: String, answers: String)? = nil
            let scratch: URL? = nil
        #endif
        let driven = paths != nil
        // A driven app has no Dock icon and takes no focus, so the Mac stays free for the person at it.
        // "Prohibited" is the one policy the system never activates: an "accessory" app with a window on screen
        // is put in front of the app that person is using about half a second after it starts (measured). The
        // SDK says of "prohibited" that such an app may not create windows; on this system its window is shown
        // and takes the driver's events, and the driver's tests fail at once on a system where it is not.
        application.setActivationPolicy(driven ? .prohibited : .regular)

        let program = start(app, driven: driven, scratch: scratch)
        #if DEBUG
            program.runsUnseen = driven && !Driver.isStill(in: CommandLine.arguments)
            if driven, let scale = Driver.textScale(in: CommandLine.arguments) { program.look.textScale = held(scale) }
        #endif
        program.system = SystemLook(telling: program.look)
        ready(program)

        application.delegate = program
        program.showMenus(in: application) { app.menuBar }
        program.takeKeptKeys()
        program.watchPresses()
        // A window of parts has no tabs of the system's kind.
        NSWindow.allowsAutomaticWindowTabbing = false
        (program.first, program.quitsWithLastWindow) = (app.window, app.quitsWithLastWindow)
        #if DEBUG
            // Made before the first window opens: it notes which window has the keyboard.
            let driver = paths.map { paths in
                Driver(pipe: paths.pipe, answers: paths.answers) { [weak program] in
                    program?.hosts.map(\.window) ?? []
                }
            }
        #endif
        program.open(app.window)
        program.follow(app.windows)
        if !driven { application.activate() }
        #if DEBUG
            driver?.start()
            // The app holds its delegate weakly, so the program and the driver are kept alive from here.
            withExtendedLifetime((program, driver)) { application.run() }
        #else
            withExtendedLifetime(program) { application.run() }
        #endif
        exit(0)
    }
}
