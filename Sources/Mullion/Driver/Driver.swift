#if DEBUG
    import AppKit

    /// Cuts what a pipe gives into command lines, and never holds more than one line of the allowed length.
    struct CommandLines {
        let longest: Int
        private var kept: [UInt8] = []
        /// Inside a line that was already too long: the rest of it is let go.
        private var skipping = false

        init(longest: Int) { self.longest = longest }

        /// The lines that `bytes` complete; nil stands for a line that was longer than the limit, which is given
        /// once and then let go. A carriage return before the line's end is not part of the line. The limit is
        /// counted in the bytes as they came, before they are read as text. An empty line comes out too: every
        /// line gets its answer.
        mutating func take(_ bytes: some Sequence<UInt8>) -> [String?] {
            let carriageReturn = UInt8(ascii: "\r")
            var lines: [String?] = []
            for byte in bytes {
                if byte == UInt8(ascii: "\n") {
                    if kept.last == carriageReturn { kept.removeLast() }
                    if !skipping { lines.append(kept.count > longest ? nil : String(decoding: kept, as: UTF8.self)) }
                    kept = []
                    skipping = false
                } else if !skipping {
                    kept.append(byte)
                    // One byte more is kept than a line may have: it may be the carriage return.
                    if kept.count > longest + 1 {
                        lines.append(nil)
                        kept = []
                        skipping = true
                    }
                }
            }
            return lines
        }
    }

    /// The test driver (spec section 23): commands from a pipe, applied to the app's own windows as events.
    ///
    /// It never moves the real pointer, posts nothing to the system and needs no permission. It exists in debug
    /// builds only.
    @MainActor final class Driver {
        /// Marks the driver's own "everything before me was handled" event in the app's queue.
        static let markerSubtype: Int16 = 0x4D55
        nonisolated static let longestCommand = 4096
        /// Commands taken from the pipe and not yet answered, at most. Past it the reader waits.
        nonisolated static let mostWaiting = 256
        /// No place or distance in a command is larger. It keeps every number inside what an event can hold.
        static let largestNumber = 100_000.0
        static let dragSteps = 8

        private let pipe: String
        private let answers: URL
        private var waiting: [String?] = []
        private var busy = false
        private var taking = false
        private let room = DispatchSemaphore(value: Driver.mostWaiting)
        private var serial = 0
        private var monitor: Any?
        private var eventNumber = 0
        private var chosen: NSWindow?
        /// The window the system sends key presses to. In an app that is never the front one that is, whatever window
        /// the event names, the one that was asked last to be the key window or was pressed last, a tool window only
        /// where a part that needs keys was pressed (measured on macOS 27). No call tells which it is, so it is noted.
        private(set) static weak var keyed: NSWindow?
        static var isRunning = false
        static func gaveKeyboard(to window: NSWindow) { if isRunning { keyed = window } }
        /// The menu of the system's that the command which runs has opened.
        private var systemsMenu: NSMenu?
        /// The app's open windows, the first one first.
        private let windows: () -> [NSWindow]
        /// Where the driver's pointer is, for a scroll: the place of the last click or the end of the last drag.
        private var pointer: CGPoint?

        /// The pipe and the answers file named on the command line, when the app was started to be driven.
        static func paths(in arguments: [String]) -> (pipe: String, answers: String)? {
            func value(_ name: String) -> String? {
                arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
            }
            switch (value("--drive"), value("--answers")) {
            case (let pipe?, let answers?): return (pipe, answers)
            case (nil, nil) where !arguments.contains("--drive") && !arguments.contains("--answers"): return nil
            default: end("the test driver needs both: --drive <pipe> --answers <file>")
            }
        }

        /// A start that cannot be driven says why on the error output and ends, with a status that is not 0.
        nonisolated static func end(_ reason: String) -> Never {
            FileHandle.standardError.write(Data("driver: \(reason)\n".utf8))
            exit(1)
        }

        /// True for an app started with `--still`: the clock of its windows stands, as for a window that is
        /// hidden, so that a picture of it is the same whenever it is taken.
        static func isStill(in arguments: [String]) -> Bool { arguments.contains("--still") }

        /// The scratch folder for the app's settings, when one is named on the command line (`--settings`),
        /// so that a driven app never reads or writes a person's own.
        static func settingsFolder(in arguments: [String]) -> URL? {
            guard let at = arguments.firstIndex(of: "--settings") else { return nil }
            guard at + 1 < arguments.count else { end("--settings needs a folder after it") }
            return URL(fileURLWithPath: arguments[at + 1], isDirectory: true)
        }

        /// The size of the text that the app is to call 100%, in place of its own `App.textScale` (`--text-scale`): 1 to
        /// compare a picture with one of a design.
        static func textScale(in arguments: [String]) -> Double? {
            guard let at = arguments.firstIndex(of: "--text-scale") else { return nil }
            guard at + 1 < arguments.count, let scale = Double(arguments[at + 1]), scale > 0 else {
                end("--text-scale needs a number after it, such as 1.15")
            }
            return scale
        }

        init(pipe: String, answers: String, windows: @escaping () -> [NSWindow]) {
            self.pipe = pipe
            self.answers = URL(fileURLWithPath: answers)
            self.windows = windows
            Self.isRunning = true
        }

        func start() {
            // An answers file that cannot be written is said once, now, and not for every command.
            // A pipe or a device in its place is refused before it is opened: opening one can wait for ever.
            var info = stat()
            let plain = stat(answers.path, &info) != 0 || info.st_mode & S_IFMT == S_IFREG
            let made =
                plain
                && (FileManager.default.fileExists(atPath: answers.path)
                    || FileManager.default.createFile(atPath: answers.path, contents: nil))
            guard made, let handle = try? FileHandle(forWritingTo: answers), (try? handle.close()) != nil else {
                Driver.end(
                    "the answers file cannot be written; name a plain file in a folder that is there after --answers")
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .applicationDefined) { [weak self] event in
                guard event.subtype.rawValue == Self.markerSubtype else { return event }
                MainActor.assumeIsolated { self?.finish(serial: event.data1) }
                return nil
            }
            // A loop of the system's that follows the pointer, as the text view's after a press, runs in the
            // event tracking mode (`NSApplication.h`) and takes pointer events only: the marker waits behind it.
            // Once that loop has taken every event and waits for more, the step that waits goes on.
            let follower = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0
            ) { [weak self] _, _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // Told to end as it begins, before its loop runs, a menu stays open (tried).
                    self.systemsMenu?.cancelTrackingWithoutAnimation()
                    if let waits = self.waitsInALoop { self.finish(serial: waits) }
                }
            }
            let tracking = CFRunLoopMode(RunLoop.Mode.eventTracking.rawValue as CFString)
            CFRunLoopAddObserver(CFRunLoopGetMain(), follower, tracking)
            NotificationCenter.default.addObserver(
                self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
            let (pipe, room) = (pipe, room)
            Thread.detachNewThread { [weak self] in
                var lines = CommandLines(longest: Driver.longestCommand)
                var buffer = [UInt8](repeating: 0, count: 4096)
                // Opened without waiting for a writer. Anything but a pipe would be read again from its start.
                let file = open(pipe, O_RDONLY | O_NONBLOCK)
                var info = stat()
                guard file >= 0, fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFIFO,
                    // The app holds a writing end of its own. So the pipe never reports its end when a writer
                    // leaves, and a writer that comes while another goes is never cut off.
                    open(pipe, O_WRONLY) >= 0, fcntl(file, F_SETFL, fcntl(file, F_GETFL) & ~O_NONBLOCK) == 0
                else { Driver.end(Driver.noPipe) }
                while true {
                    let count = read(file, &buffer, buffer.count)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { Driver.end(Driver.noPipe) }
                    for line in lines.take(buffer.prefix(count)) {
                        // Waits here while many commands are unanswered: the pipe fills and its writer waits.
                        room.wait()
                        DispatchQueue.main.async { self?.take(line) }
                    }
                }
            }
        }

        nonisolated static let noPipe = "the pipe cannot be read; make it with mkfifo and name it after --drive"

        private func take(_ line: String?) {
            waiting.append(line)
            next()
        }

        /// One command at a time: the next starts when the one before was answered. A loop, not a call from
        /// each answer, so that many commands answered at once do not pile up calls.
        private func next() {
            guard !taking else { return }
            taking = true
            defer { taking = false }
            while !busy, !waiting.isEmpty {
                (busy, systemsMenu) = (true, nil)
                if let line = waiting.removeFirst() {
                    // A command may arrive before the window's first layout; nothing has a place until then.
                    window?.contentView?.layoutSubtreeIfNeeded()
                    run(line)
                } else {
                    answer("error the command is too long")
                }
            }
        }

        /// A menu of the system's runs a loop of its own until a person closes it, and no command could be answered
        /// meanwhile. So the driver closes it once that loop waits, and the answer says so.
        @objc private func menuOpened(_ note: Notification) { systemsMenu = note.object as? NSMenu }

        // MARK: Answers

        /// What is done once every event posted so far has been handled.
        private var afterHandled: (() -> Void)?

        func answer(_ text: String) {
            do {
                if !FileManager.default.fileExists(atPath: answers.path) { try Data().write(to: answers) }
                let handle = try FileHandle(forWritingTo: answers)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data((text + "\n").utf8))
            } catch {
                // Whoever drives the app reads the answers file. When it cannot be written, the terminal is left.
                FileHandle.standardError.write(Data("driver: no answer could be written: \(error)\n".utf8))
            }
            room.signal()
            busy = false
            next()
        }

        /// Answers once every event posted so far has been handled by the app.
        func answerAfterEvents(_ text: String = "ok") {
            afterEvents { [weak self] in
                guard let self else { return }
                answer(systemsMenu == nil ? text : Self.systemMenu)
            }
        }

        /// Does `then` once every event posted so far has been handled by the app. With `orInALoop`, also once a
        /// loop of the system's that follows the pointer waits for the next event: a press on the system's text
        /// view is followed there until the button is let go, and the next step of a drag must be posted while it
        /// runs.
        private func afterEvents(orInALoop: Bool = false, _ then: @escaping () -> Void) {
            serial += 1
            afterHandled = then
            waitsInALoop = orInALoop ? serial : nil
            let marker = NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                subtype: Self.markerSubtype, data1: serial, data2: 0)
            guard let marker else { return answer("error the system made no event") }
            NSApp.postEvent(marker, atStart: false)
        }

        /// The marker that a loop of the system's may stand in for, while a drag waits for it.
        private var waitsInALoop: Int?

        private func finish(serial done: Int) {
            guard done == serial, busy, let then = afterHandled else { return }
            (afterHandled, waitsInALoop) = (nil, nil)
            then()
        }

        // MARK: The window

        /// The window the commands go to: the one that was chosen while it is open, or else the first.
        var window: NSWindow? {
            let open = windows()
            return open.first { $0 === chosen } ?? open.first
        }
        var surface: Surface? { window?.contentView as? Surface }

        static let outside = "error that place is outside the window's content"
        nonisolated static let systemMenu =
            "error the system's own menu opened there, as that of a text typed in; a driven app closes it at once"

        /// Whether a place, given from the top left corner of the content, lies on the content. An event
        /// made for a place beyond it reaches nothing, and "ok" would say it did.
        func isInContent(_ x: Double, _ y: Double) -> Bool {
            guard let size = window?.contentView?.bounds.size else { return false }
            return CGRect(origin: .zero, size: size).contains(CGPoint(x: x, y: y))
        }

        /// A place given from the top left corner of the content, as the window counts it.
        func windowPoint(_ x: Double, _ y: Double) -> CGPoint? {
            guard let window, let content = window.contentView else { return nil }
            return content.convert(CGPoint(x: x, y: content.isFlipped ? y : content.bounds.height - y), to: nil)
        }

        // MARK: Commands

        /// How each command is written, for the answer to one that was written wrongly: the first column of
        /// the table in SPEC 23, which a test holds these to.
        private static let clickUse = "[double] click <x> <y> [right] [keys]"
        private static let uses = [
            "click": clickUse, "move": "move <x> <y>",
            "drag": "drag <x1> <y1> <x2> <y2> [keys]", "scroll": "scroll <dx> <dy> [keys]",
            "key": "key <keys>", "text": "text \"<characters>\"",
            "shot": "shot <path>", "stale": "stale", "tree": "tree", "wait": "wait", "stats": "stats",
            "files": "files <x> <y> \"<path>\" [\"<path>\" ...]",
            "quit": "quit", "window": "window <title>", "size": "size <width> <height>",
            "gesture":
                "gesture magnify <amount> <x> <y>, gesture smart <x> <y> or gesture swipe <left, right, up or down>",
        ]

        /// The commands that start with numbers, and those of them that take held keys after the numbers.
        private static let numbered = ["click", "move", "drag", "scroll", "size"]
        private static let withKeys = ["click", "drag", "scroll"]

        /// A number as a command writes it: digits, with a minus before them and a point among them at most.
        /// What a programming language would also read (`0x10`, `+5`, `1e3`, `nan`) is not a number here.
        private static func number(_ word: Substring) -> Double? {
            let parts = (word.hasPrefix("-") ? word.dropFirst() : word)
                .split(separator: ".", omittingEmptySubsequences: false)
            // Digits, or digits on both sides of one point.
            let plain =
                (1...2).contains(parts.count)
                && parts.allSatisfy { part in
                    !part.isEmpty && part.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
                }
            return plain ? Double(word) : nil
        }

        /// What stands between a pair of quotes, or nil when `written` is not in quotes.
        static func unquoted(_ written: Substring) -> String? {
            written.count >= 2 && written.hasPrefix("\"") && written.hasSuffix("\"")
                ? String(written.dropFirst().dropLast()) : nil
        }

        private func run(_ line: String) {
            // Control characters and line breaks of any kind: none belongs in a command, and none is copied
            // into the answers.
            let refused: [Unicode.GeneralCategory] = [.control, .lineSeparator, .paragraphSeparator]
            guard line.unicodeScalars.allSatisfy({ !refused.contains($0.properties.generalCategory) }) else {
                return answer("error the line holds a control character")
            }
            var words = line.split(separator: " ", omittingEmptySubsequences: true)
            guard !words.isEmpty else { return answer("error the line is empty") }
            let double = words[0] == "double"
            if double { words.removeFirst() }
            // `double` stands before `click` and before nothing else.
            guard !double || words.first == "click" else {
                return answer("error wrong values. Write it as: \(Self.clickUse)")
            }
            guard let command = words.first.map(String.init), let use = Self.uses[command] else {
                return answer("error unknown command: \(Self.shown(words.first ?? ""))")
            }
            func wrong() { answer("error wrong values. Write it as: \(use)") }

            let arguments = words.dropFirst()
            let numbers = arguments.prefix { Self.number($0) != nil }.compactMap(Self.number)
            // After the numbers of a pointer command come held keys such as ⌘⇧, and `right` for a click.
            var held: NSEvent.ModifierFlags = []
            var right = false
            if Self.numbered.contains(command) {
                guard numbers.allSatisfy({ abs($0) <= Self.largestNumber }) else {
                    return answer("error a number is too large: \(Int(Self.largestNumber)) is the largest")
                }
                for word in arguments.dropFirst(numbers.count) {
                    let keys = DriverKey.held(in: word, keepingAKey: false)
                    if word == "right", command == "click", !right {
                        right = true
                    } else if keys.rest.isEmpty, !keys.flags.isEmpty, Self.withKeys.contains(command) {
                        held.formUnion(keys.flags)
                    } else {
                        return wrong()
                    }
                }
            }
            let after = line.drop { $0 == " " }.dropFirst(command.count).drop { $0 == " " }
            switch (command, numbers.count, arguments.count) {
            case ("click", 2, _): click(numbers[0], numbers[1], right: right, double: double, held: held)
            case ("move", 2, 2): move(numbers[0], numbers[1])
            case ("drag", 4, _): drag(from: (numbers[0], numbers[1]), to: (numbers[2], numbers[3]), held: held)
            case ("scroll", 2, _): scroll(numbers[0], numbers[1], held: held)
            case ("size", 2, 2) where numbers.allSatisfy({ $0 >= 1 }): size(numbers[0], numbers[1])
            case ("key", _, 1): key(words[1])
            case ("text", _, 1...):
                guard let typed = Self.unquoted(after) else { return wrong() }
                text(typed)
            case ("shot", _, 1...): shot(Self.unquoted(after) ?? String(after))
            case ("stale", _, 0): stale()
            case ("tree", _, 0): tree()
            case ("wait", _, 0): wait()
            case ("stats", _, 0): stats()
            case ("window", _, 1...):
                let title = Self.unquoted(after) ?? String(after)
                guard let found = windows().first(where: { $0.title == title }) else {
                    return answer("error no window has that title")
                }
                chosen = found
                answer("ok")
            case ("files", 2, 3...):
                let paths = after.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)[2]
                guard let named = Self.unquoted(paths) else { return wrong() }
                files(named.components(separatedBy: "\" \""), numbers[0], numbers[1])
            case ("gesture", _, 2...): if !gesture(arguments.map(String.init)) { wrong() }
            case ("quit", _, 0):
                // `ok` once the app ends; the Quit command is refused while a window may not close, as while a
                // dialog is open, and `terminate` then comes back.
                let ends = NotificationCenter.default.addObserver(
                    forName: NSApplication.willTerminateNotification, object: NSApp, queue: nil
                ) { _ in MainActor.assumeIsolated { self.answer("ok") } }
                NSApp.terminate(nil)
                NotificationCenter.default.removeObserver(ends)
                answer("error the app did not quit: a window may not close now, as while a dialog is open")
            default: wrong()
            }
        }

        /// Files dragged in from another app and let go, at Mullion's own input layer: only the system starts such a
        /// drag (spec section 23).
        private func files(_ paths: [String], _ x: Double, _ y: Double) {
            guard let surface else { return answer("error there is no window") }
            guard isInContent(x, y) else { return answer(Self.outside) }
            surface.carry(.files(paths.map { URL(fileURLWithPath: $0) }), to: CGPoint(x: x, y: y))
            answer(surface.letGo() ? "ok" : "error nothing there takes these files")
        }

        /// A trackpad gesture, at Mullion's own input layer: the system gives no way to make its event up
        /// (spec section 23). A pinch is a gesture that begins, changes by the amount and ends. False for a
        /// line that is written wrongly.
        private func gesture(_ words: [String]) -> Bool {
            let numbers = words.dropFirst().map { Self.number(Substring($0)) }
            guard numbers.allSatisfy({ abs($0 ?? 0) <= Self.largestNumber }) else { return false }
            var made: [Gesture] = []
            var at: [Double?] = []
            switch (words[0], words.count) {
            case ("magnify", 4):
                guard let amount = numbers[0] else { return false }
                made = [.magnify(0, .began), .magnify(amount, .changed), .magnify(0, .ended)]
                at = [numbers[1], numbers[2]]
            case ("smart", 3): (made, at) = ([.smart], [numbers[0], numbers[1]])
            case ("swipe", 2):
                let ways: [String: Input.Swipe] = ["left": .left, "right": .right, "up": .up, "down": .down]
                guard let way = ways[words[1]] else { return false }
                made = [.swipe(way)]
            default: return false
            }
            guard let surface else {
                answer("error there is no window")
                return true
            }
            // A swipe names no place: it happens where the pointer is, or in the title bar when the pointer
            // was never moved.
            var point = pointer.map { surface.convert($0, from: nil) } ?? CGPoint(x: surface.bounds.midX, y: 1)
            if at.count == 2 {
                guard let x = at[0], let y = at[1] else { return false }
                point = CGPoint(x: x, y: y)
            }
            for gesture in made { surface.gesture(gesture, at: point) }
            answer("ok")
            return true
        }

        private func post(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int, held: NSEvent.ModifierFlags)
            -> Bool
        {
            guard let window else { return false }
            // As the tool window itself answers the system: a menu or a dialog that is open needs the keyboard too.
            let needsKeys = surface.map { $0.overlay != nil || $0.needsKeys(at: $0.convert(point, from: nil)) }
            if type == .leftMouseDown, !(window is NSPanel) || needsKeys == true { Self.gaveKeyboard(to: window) }
            eventNumber += 1
            let up = type == .leftMouseUp || type == .rightMouseUp
            let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: held, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: eventNumber, clickCount: clicks,
                pressure: up ? 0 : 1)
            guard let event else { return false }
            NSApp.postEvent(event, atStart: false)
            return true
        }

        private func click(_ x: Double, _ y: Double, right: Bool, double: Bool, held: NSEvent.ModifierFlags) {
            guard let point = windowPoint(x, y) else { return answer("error there is no window") }
            guard isInContent(x, y) else { return answer(Self.outside) }
            pointer = point
            var made = true
            for clicks in double ? [1, 2] : [1] {
                made = made && post(right ? .rightMouseDown : .leftMouseDown, at: point, clicks: clicks, held: held)
                made = made && post(right ? .rightMouseUp : .leftMouseUp, at: point, clicks: clicks, held: held)
            }
            made ? answerAfterEvents() : answer("error the system made no event")
        }

        /// The pointer moves with no button down. One of the two commands that do not go through the app's queue
        /// (spec section 23): the system sends a move only to the window under the real pointer, which a
        /// driven window never is. So it is handed to the view that lies at that place.
        private func move(_ x: Double, _ y: Double) {
            guard let window, let content = window.contentView, let point = windowPoint(x, y) else {
                return answer("error there is no window")
            }
            guard isInContent(x, y) else { return answer(Self.outside) }
            pointer = point
            eventNumber += 1
            let event = NSEvent.mouseEvent(
                with: .mouseMoved, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: eventNumber, clickCount: 0, pressure: 0)
            guard let event else { return answer("error the system made no event") }
            let under = content.superview.flatMap { content.hitTest($0.convert(point, from: nil)) }
            (under ?? content).mouseMoved(with: event)
            answerAfterEvents()
        }

        private func drag(from: (Double, Double), to: (Double, Double), held: NSEvent.ModifierFlags) {
            guard let start = windowPoint(from.0, from.1), let end = windowPoint(to.0, to.1) else {
                return answer("error there is no window")
            }
            // A drag starts on the content. It may end beyond it, as a real one may.
            guard isInContent(from.0, from.1), let window else { return answer(Self.outside) }
            // A real pointer goes along a path on the screen, and each of its events lies where the pointer is in
            // the window as the window is then. A posted event keeps its place from the window's top left
            // corner, as it is when the event is taken from the queue (measured on macOS 27): so each step is
            // posted once the one before was handled, which may have moved that corner.
            let (first, last) = (window.convertPoint(toScreen: start), window.convertPoint(toScreen: end))
            guard post(.leftMouseDown, at: start, clicks: 1, held: held) else {
                return answer("error the system made no event")
            }
            // The steps, then the button let go where the last step is.
            func step(_ number: Int) {
                guard let window = self.window else { return answer("error there is no window") }
                let part = min(Double(number) / Double(Self.dragSteps), 1)
                let point = window.convertPoint(
                    fromScreen: CGPoint(x: first.x + (last.x - first.x) * part, y: first.y + (last.y - first.y) * part))
                let up = number > Self.dragSteps
                pointer = point
                guard post(up ? .leftMouseUp : .leftMouseDragged, at: point, clicks: 1, held: held) else {
                    return answer("error the system made no event")
                }
                up ? answerAfterEvents() : afterEvents(orInALoop: true) { step(number + 1) }
            }
            afterEvents(orInALoop: true) { step(1) }
        }

        private func key(_ word: Substring) {
            guard let key = DriverKey(word) else { return answer("error that key is not known: \(Self.shown(word))") }
            guard let chosen = window else { return answer("error there is no window") }
            // A person's key press reaches a tool window only while it has the keyboard, and else the window that has.
            let reached = chosen is NSPanel ? windows().first { $0 === Self.keyed } : nil
            let window = reached ?? chosen
            func event(_ type: NSEvent.EventType, writes: String, alone: String) -> NSEvent? {
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: key.flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: writes, charactersIgnoringModifiers: alone, isARepeat: false, keyCode: key.code)
            }
            // What the key writes with shift or option held is the keyboard layout's to say: ⇧' writes ".
            // A key with a name writes nothing of the layout's.
            let first = key.isNamed ? nil : event(.keyDown, writes: key.characters, alone: key.characters)
            let writes = first?.characters(byApplyingModifiers: key.flags.intersection([.shift, .option]))
            let alone = first?.characters(byApplyingModifiers: key.flags.intersection(.shift))
            // The window that was chosen may not be the one that was pressed last.
            window.makeKey()
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard let event = event(type, writes: writes ?? key.characters, alone: alone ?? key.characters)
                else { return answer("error the system made no event") }
                // In an app that is never the front one the menu bar is asked for every key first, and its lines have
                // no window to act on (measured on macOS 27). So the driver offers the press to its window, and then
                // sends the bar's line there; a press nothing took goes on.
                if type == .keyDown, key.isOffered {
                    if window.performKeyEquivalent(with: event) { continue }
                    if let line = Self.menuLine(for: key), let action = line.action {
                        // A test never reads or writes the clipboard of the person at the Mac, and a text view has
                        // no other.
                        if Self.clipboard.contains(action), window.firstResponder is NSText {
                            return answer("error a driven app leaves the clipboard alone: no cut, copy or paste")
                        }
                        if window.firstResponder?.tryToPerform(action, with: line) == true { break }
                    }
                }
                // The system keeps ⌃↩ as its context-menu key and calls the front window for it (read in
                // NSResponder.h). A driven window is never the front one, so the driver makes that call.
                // shortcut: the key the system has at first; a user who moved it is not played by a test.
                if type == .keyDown, key.isMenuKey {
                    let call = #selector(NSResponder.showContextMenuForSelection(_:))
                    if window.firstResponder?.tryToPerform(call, with: nil) == true { break }
                }
                NSApp.postEvent(event, atStart: false)
            }
            answerAfterEvents()
        }

        private static let clipboard = [
            #selector(NSText.cut(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:)),
        ]

        /// The line of the menu bar that has this key. A capital letter as a line's key stands for shift.
        private static func menuLine(for key: DriverKey) -> NSMenuItem? {
            let held = key.flags.intersection([.command, .shift, .option, .control])
            func find(in menu: NSMenu) -> NSMenuItem? {
                for line in menu.items {
                    if let inner = line.submenu, let found = find(in: inner) { return found }
                    let letter = line.keyEquivalent
                    guard !letter.isEmpty, letter.lowercased() == key.characters.lowercased() else { continue }
                    let shift: NSEvent.ModifierFlags = letter == letter.lowercased() ? [] : .shift
                    if line.keyEquivalentModifierMask.union(shift) == held { return line }
                }
                return nil
            }
            return NSApp.mainMenu.flatMap(find)
        }

        /// A scroll is made as a Quartz event and turned into the app's kind; it is never posted to the system.
        /// Its phases: it begins, it moves, it ends; the distance is shared between the first two.
        ///
        /// One of the two commands that do not go through the app's queue (spec section 23): the system has no way
        /// to make a scroll event that names a window, and the app's queue drops one that names none. Tried:
        /// the two "window under the pointer" fields of the Quartz event do not reach the app's event. So it is
        /// handed to the window, which sends it on as it sends a real one. Commands are answered one at a
        /// time, so it still arrives in the order it was written.
        ///
        /// Over a system's scroll view, such as the text view lent to a text area, it is one turn of a wheel,
        /// with no phase: the system's view follows a gesture that begins from the system's own stream of
        /// events, where a gesture handed to the window never ends, so the scrolls after it would be lost.
        private func scroll(_ dx: Double, _ dy: Double, held: NSEvent.ModifierFlags) {
            guard let window, let content = window.contentView else { return answer("error there is no window") }
            let place = pointer ?? content.convert(CGPoint(x: content.bounds.midX, y: content.bounds.midY), to: nil)
            let screenHeight = NSScreen.screens.first?.frame.height ?? 0
            let (x, y) = (Int32(dx.rounded()), Int32(dy.rounded()))
            let under = content.hitTest(content.superview?.convert(place, from: nil) ?? place)
            let parts: [(CGScrollPhase?, Int32, Int32)] =
                under is NSScrollView || under?.enclosingScrollView != nil
                ? [(nil, x, y)] : [(.began, x / 2, y / 2), (.changed, x - x / 2, y - y / 2), (.ended, 0, 0)]
            for (phase, x, y) in parts {
                let made = CGEvent(
                    scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)
                guard let made else { return answer("error the system made no event") }
                made.location = CGPoint(x: place.x, y: screenHeight - place.y)
                made.flags = CGEventFlags(rawValue: UInt64(held.rawValue))
                if let phase { made.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
                guard let event = NSEvent(cgEvent: made) else { return answer("error the system made no event") }
                window.sendEvent(event)
            }
            answerAfterEvents()
        }

        /// Gives the window this size, as a pull on its edge would: never smaller than its content needs. A
        /// driven window has no edge to pull (spec section 23, "Where").
        private func size(_ width: Double, _ height: Double) {
            guard let host = window?.delegate as? WindowHost else { return answer("error there is no window") }
            host.resize(to: CGSize(width: width, height: height))
            answerAfterEvents()
        }

        /// Typing: the text is handed over as composed text, as the input system does at the end of composing.
        private func text(_ typed: String) {
            guard let client = window?.firstResponder as? any NSTextInputClient else {
                return answer("error nothing that takes text has the focus")
            }
            client.insertText(typed, replacementRange: NSRange(location: NSNotFound, length: 0))
            answerAfterEvents()
        }

        /// Answers once every change has been drawn. A driven window is out of sight, where the system may not
        /// ask its layers to draw, so what changed is drawn here, by the same calls the screen's frame makes.
        private func wait() {
            guard let surface else { return answerAfterEvents() }
            Task {
                // A picture that is being read is a change on its way. Laying out after one may start the next.
                while surface.look.pictures.isLoading {
                    await surface.look.pictures.idle()
                    surface.layoutSubtreeIfNeeded()
                }
                surface.drawNow()
                answerAfterEvents()
            }
        }
    }
#endif
