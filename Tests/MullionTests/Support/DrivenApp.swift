import Foundation
import Testing

/// Lets two tests at the most have an app running. Tests run on every core at once, and each app has a window: dozens
/// opened and closed within seconds are a load on the window server that no test needs.
private enum AppsAtOnce {
    /// How many tests may have an app running.
    private static let most = 2
    private static let turn = NSCondition()
    nonisolated(unsafe) private static var holders: [ObjectIdentifier: Int] = [:]

    /// Waits for a turn. A test that has one starts its further apps without a wait: it runs on one thread from its
    /// first line to its last, as no test that starts an app is `async`.
    static func enter() -> ObjectIdentifier {
        let test = ObjectIdentifier(Thread.current)
        turn.withLock {
            while holders[test] == nil, holders.count >= most { turn.wait() }
            holders[test, default: 0] += 1
        }
        return test
    }

    static func leave(_ test: ObjectIdentifier) {
        turn.withLock {
            holders[test] = holders[test].flatMap { $0 > 1 ? $0 - 1 : nil }
            turn.broadcast()
        }
    }
}

/// The demo app, started for one test and worked through its test driver (spec section 23).
///
/// Each test starts its own app, with its own pipe and answers file in its own scratch folder.
final class DrivenApp {
    let folder: URL
    private let process = Process()
    private let pipe: URL
    private let answers: URL
    private var read = 0
    private let turn = AppsAtOnce.enter()

    /// The built products folder: the test bundle sits beside the demo. Asked of the bundle that holds this
    /// class, since the list of all bundles is at times read before the test bundle is in it, and a test then
    /// started an older demo from another build.
    static var products: URL { Bundle(for: DrivenApp.self).bundleURL.deletingLastPathComponent() }

    /// - Parameters:
    ///   - pipeIsAFile: starts the app on a plain file where the pipe should be, for the test of that fault.
    ///   - namesPipe, namesAnswers: false leaves `--drive` or `--answers` out, for the tests of those faults.
    ///   - answersIsAFolder, answersIsThePipe: names the test's folder, or the pipe, where the answers file
    ///     should be, for the tests of those faults.
    ///   - app: another app built on Mullion than the demo, such as a sample.
    init(
        _ arguments: [String] = [], pipeIsAFile: Bool = false, namesPipe: Bool = true, namesAnswers: Bool = true,
        answersIsAFolder: Bool = false, answersIsThePipe: Bool = false, app: URL? = nil
    ) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("mullion-test-" + UUID().uuidString)
        // Before the first line that can throw: only an object that is whole gives its turn back.
        pipe = folder.appendingPathComponent("pipe")
        answers = folder.appendingPathComponent("answers")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if pipeIsAFile {
            try Data("wait\n".utf8).write(to: pipe)
        } else if mkfifo(pipe.path, 0o600) != 0 {
            throw DriveProblem(text: "no pipe could be made")
        }
        try Data().write(to: answers)
        let named = answersIsAFolder ? folder : answersIsThePipe ? pipe : answers
        process.executableURL = app ?? Self.products.appendingPathComponent("demo")
        process.arguments =
            (namesPipe ? ["--drive", pipe.path] : [])
            + (namesAnswers ? ["--answers", named.path] : []) + arguments
        process.standardOutput = FileHandle.nullDevice
        let errors = folder.appendingPathComponent("errors")
        try Data().write(to: errors)
        process.standardError = try FileHandle(forWritingTo: errors)
        try process.run()
    }

    deinit {
        // The next app starts once this one and its window are gone.
        if process.isRunning { end() }
        try? FileManager.default.removeItem(at: folder)
        AppsAtOnce.leave(turn)
    }

    var processIdentifier: Int32 { process.processIdentifier }

    /// Ends the app and waits until it is gone, so the processor time it used is counted as this test's own.
    func end() {
        if process.isRunning { process.terminate() }
        // One that hears no signal would hold the run for ever.
        if !hasEnded(within: 10) { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }

    /// Sends one command and gives back its answer: every line up to the one that starts with `ok` or `error`.
    @discardableResult func send(_ command: String, timeout: TimeInterval = 10) throws -> [String] {
        try write([command])
        return try answer(to: command, timeout: timeout)
    }

    /// One writer: opens the pipe, writes its lines and closes it, without waiting for an answer.
    func write(_ commands: [String]) throws {
        let handle = try writer()
        try handle.write(contentsOf: Data(commands.map { $0 + "\n" }.joined().utf8))
        try handle.close()
    }

    /// The pipe, open for writing. A plain open would wait for ever on an app that has ended or has not opened
    /// its end, and the whole run would stand still; this one looks again until the app has the pipe open.
    private func writer(timeout: TimeInterval = 10) throws -> FileHandle {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let file = open(pipe.path, O_WRONLY | O_NONBLOCK)
            if file >= 0 {
                _ = fcntl(file, F_SETFL, fcntl(file, F_GETFL) & ~O_NONBLOCK)
                return FileHandle(fileDescriptor: file, closeOnDealloc: true)
            }
            guard errno == ENXIO, process.isRunning, Date() < deadline else {
                throw DriveProblem(text: "the app does not read its pipe: \(String(cString: strerror(errno)))")
            }
            usleep(2_000)
        }
    }

    /// One writer that keeps the pipe open and waits for each answer before it writes the next line.
    func sendKeepingThePipeOpen(_ commands: [String]) throws -> [[String]] {
        let handle = try writer()
        defer { try? handle.close() }
        return try commands.map { command in
            try handle.write(contentsOf: Data((command + "\n").utf8))
            return try answer(to: command, timeout: 10)
        }
    }

    /// The next answer in the answers file: every line up to the one that starts with `ok` or `error`.
    func answer(to command: String, timeout: TimeInterval = 10) throws -> [String] {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let text = String(decoding: (try? Data(contentsOf: answers)) ?? Data(), as: UTF8.self)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
            if let end = lines.dropFirst(read).firstIndex(where: { $0.hasPrefix("ok") || $0.hasPrefix("error") }) {
                defer { read = end + 1 }
                return Array(lines[read...end])
            }
            usleep(2000)
        }
        throw DriveProblem(text: "no answer to \"\(command.prefix(80))\" within \(timeout) s")
    }

    /// Waits until the app has ended by itself. False when it still runs after `timeout`.
    func hasEnded(within timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline { usleep(10_000) }
        return !process.isRunning
    }

    /// What the app wrote to its error output, and the status it ended with. Read after it has ended.
    var errors: String {
        String(decoding: (try? Data(contentsOf: folder.appendingPathComponent("errors"))) ?? Data(), as: UTF8.self)
    }
    var status: Int32? { process.isRunning ? nil : process.terminationStatus }

    /// Everything the app has written into its answers file.
    var allAnswers: String { String(decoding: (try? Data(contentsOf: answers)) ?? Data(), as: UTF8.self) }

    /// Sends a command that must be answered with `ok`.
    @discardableResult func ok(_ command: String) throws -> [String] {
        let answer = try send(command)
        guard answer.last?.hasPrefix("ok") == true else {
            throw DriveProblem(text: "\"\(command)\" was answered with: \(answer.last ?? "nothing")")
        }
        try look(after: command)
        return answer
    }

    /// False for an app whose work is measured: the look below draws the window once more.
    var looksAtScreen = !Budget.on

    private static let steps: Set = [
        "click", "double", "move", "drag", "scroll", "key", "text", "files", "gesture", "size", "wait",
    ]

    /// After each step the screen shows what the window would draw anew, and nothing that was there before (SPEC 15).
    private func look(after command: String) throws {
        guard looksAtScreen, let word = command.split(separator: " ").first, Self.steps.contains(String(word)) else {
            return
        }
        // The step may have closed the window, or ended the app.
        guard process.isRunning, let answer = try? send("stale") else { return }
        for line in answer where line.hasPrefix("stale ") {
            Issue.record("after \"\(command)\" the screen is not what the window draws: \(line)")
        }
    }

    /// True once `holds` does, asked again and again for a few seconds at most: for what the app does after a
    /// pause of its own. No test waits a fixed time for it.
    func comes(within seconds: TimeInterval = 5, _ holds: (DrivenApp) throws -> Bool) throws -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if try holds(self) { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return try holds(self)
    }

    /// The numbers and words of `stats`, by name.
    func stats() throws -> [String: String] {
        let line = try ok("stats").last ?? ""
        return Dictionary(
            line.split(separator: " ").dropFirst().compactMap { field -> (String, String)? in
                let parts = field.split(separator: "=", maxSplits: 1)
                return parts.count == 2 ? (String(parts[0]), String(parts[1])) : nil
            }, uniquingKeysWith: { first, _ in first })
    }

    func number(_ name: String) throws -> Double { Double(try stats()[name] ?? "") ?? -1 }

    /// The accessibility tree, one element a line.
    func tree() throws -> [TreeLine] { try ok("tree").dropLast().compactMap(TreeLine.init) }
}

struct DriveProblem: Error, CustomStringConvertible {
    let text: String
    var description: String { text }
}

/// What a line of a menu says besides its place: "ticked, 2 of 5, S" is "ticked, S". The places have a test
/// of their own.
func withoutPlace(_ said: String) -> String {
    said.split(separator: ", ").filter { $0.wholeMatch(of: /[0-9]+ of [0-9]+/) == nil }.joined(separator: ", ")
}

/// One line of the driver's `tree`: `AXRadioButton "light" value="1" focused at 12,72 344x24`.
struct TreeLine {
    var depth = 0
    var role = ""
    var name = ""
    var value: String?
    /// The words of the role, where the element has its own.
    var described: String?
    var states: Set<String> = []
    var box: CGRect?

    init?(_ line: String) {
        let trimmed = line.drop { $0 == " " }
        depth = (line.count - trimmed.count) / 2
        guard let open = trimmed.firstIndex(of: "\"") else { return nil }
        role = trimmed[..<open].trimmingCharacters(in: .whitespaces)
        var rest = trimmed[open...]
        guard let name = Self.quoted(&rest) else { return nil }
        self.name = name
        if rest.hasPrefix(" value=") {
            rest = rest.dropFirst(" value=".count)
            guard let value = Self.quoted(&rest) else { return nil }
            self.value = value
        }
        if rest.hasPrefix(" described=") {
            rest = rest.dropFirst(" described=".count)
            guard let described = Self.quoted(&rest) else { return nil }
            self.described = described
        }
        let words = rest.split(separator: " ")
        if let at = words.firstIndex(of: "at"), words.count >= at + 3 {
            let origin = words[at + 1].split(separator: ",").compactMap { Double($0) }
            let size = words[at + 2].split(separator: "x").compactMap { Double($0) }
            if origin.count == 2, size.count == 2 {
                box = CGRect(x: origin[0], y: origin[1], width: size[0], height: size[1])
            }
            states = Set(words[..<at].map(String.init))
        } else {
            states = Set(words.map(String.init))
        }
    }

    /// Reads a text in quotes from the start of `rest` and leaves what follows it. Inside the quotes a backslash
    /// stands before a quote and a backslash, and `\\n` and `\\r` are line ends (spec section 23).
    static func quoted(_ rest: inout Substring) -> String? {
        guard rest.first == "\"" else { return nil }
        var (text, index) = ("", rest.index(after: rest.startIndex))
        while index < rest.endIndex {
            let character = rest[index]
            index = rest.index(after: index)
            if character == "\"" {
                rest = rest[index...]
                return text
            } else if character == "\\", index < rest.endIndex {
                let next = rest[index]
                index = rest.index(after: index)
                // A character written as its number: `\u{2028}`.
                if next == "u", let end = rest[index...].firstIndex(of: "}"),
                    let scalar = UInt32(rest[index..<end].dropFirst(), radix: 16).flatMap(Unicode.Scalar.init)
                {
                    text.unicodeScalars.append(scalar)
                    index = rest.index(after: end)
                } else {
                    text.append(next == "n" ? "\n" : next == "r" ? "\r" : next)
                }
            } else {
                text.append(character)
            }
        }
        return nil
    }
}

/// Runs a system tool to its end and gives back its exit status and everything it wrote.
func runTool(_ tool: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    return (process.terminationStatus, text)
}
