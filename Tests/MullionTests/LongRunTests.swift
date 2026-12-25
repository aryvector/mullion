import Darwin
import Foundation
import Testing

// SPEC 18, "Long run": "A scripted hour of opening, typing, scrolling, switching themes and closing ends with no
// more memory in use than at its start, and no leak." It takes too long to run on every change:
// `MULLION_LONG_RUN=60 swift test --filter LongRun` runs it for 60 minutes.
//
// Back where it started: memory and graphics memory within 16 MB, read 5 s after the last release; no more open files
// and at most 2 more threads than at the start, the start being read after one warm-up pass of the script; the
// settings folder within 1 MB. The run that counts lasts 60 minutes; a shorter one is a quick check. One descriptor
// at most is set aside, a unix datagram socket whose peer is the system log (`_PATH_LOG`, sys/syslog.h), which the
// system opens once to report a fault of its own and keeps. A second such socket counts, as does every other
// descriptor.

/// The minutes the long run lasts, from `MULLION_LONG_RUN`. Nil when it is not asked for.
let longRunMinutes = ProcessInfo.processInfo.environment["MULLION_LONG_RUN"].flatMap(Double.init)

@Suite(.enabled(if: longRunMinutes != nil && !underAChecker)) struct LongRun {
    /// What the long run reads of the app: its footprint in bytes, its threads and its open files.
    private struct Reading {
        let footprint: Double
        let threads: Int
        let files: Int
        /// Whether a socket to the system log was set aside from `files`.
        let setAside: Bool
    }

    private func read(_ app: DrivenApp) throws -> Reading {
        let pid = "\(app.processIdentifier)"
        // One line a thread after the heading line.
        let threads = try runTool("/bin/ps", ["-M", "-p", pid]).output.split(separator: "\n").count - 1
        let files = try runTool("/usr/sbin/lsof", ["-p", pid]).output.split(separator: "\n").count - 1
        let setAside = try logSockets(of: app.processIdentifier) > 0
        return Reading(
            footprint: try app.number("footprint"), threads: threads, files: files - (setAside ? 1 : 0),
            setAside: setAside)
    }

    /// One pass of the script on the demo's panels page: the theme switched and a word typed through command
    /// search, which opens and closes; a panel folded and opened; the panel's menu opened and closed; the list
    /// scrolled; the next text size; the settings window opened and closed; the window made as large as the
    /// screen's room allows and given back its size, so the warm-up pass pays for the largest size.
    private func pass(_ app: DrivenApp, list: CGPoint, size: String) throws {
        try app.ok("key ⌘⇧p")
        try app.ok("text \"switch theme\"")
        try app.ok("key return")
        try app.ok("key ⌘⇧p")
        try app.ok("text \"help\"")
        try app.ok("key escape")
        try app.ok("key ⌃tab")
        for _ in 0..<2 {
            try app.ok("key ⌘⇧p")
            try app.ok("text \"fold\"")
            try app.ok("key return")
        }
        try app.ok("click \(Int(list.x)) \(Int(list.y)) right")
        try app.ok("key escape")
        try app.ok("scroll 0 -12")
        try app.ok("scroll 0 12")
        try app.ok("key t")
        try app.ok("key ⌘,")
        try app.ok("window \"Settings\"")
        try app.ok("key ⌘w")
        #expect(try app.send("window \"Settings\"") == ["error no window has that title"], "the window closed")
        try app.ok("window \"mullion demo\"")
        try app.ok("size 1800 1100")
        try app.ok("wait")
        try app.ok("size \(size)")
        try app.ok("wait")
    }

    /// The bytes of every file in a folder and the folders inside it.
    private func bytes(in folder: URL) -> Int {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        return (files?.allObjects as? [URL] ?? []).reduce(0) {
            $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    @Test func aLongRunEndsWhereItStarted() throws {
        let minutes = try #require(longRunMinutes)
        let settings = FileManager.default.temporaryDirectory.appendingPathComponent(
            "mullion-long-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: settings) }
        let app = try DrivenApp(["--page", "panels", "--settings", settings.path])
        try app.ok("wait")
        let box = try #require(try app.tree().first { $0.name == "Kinds" }?.box, "the list of kinds shows")
        let list = CGPoint(x: box.midX, y: box.midY)
        try app.ok("move \(Int(list.x)) \(Int(list.y))")
        let size = "\(Int(try app.number("width"))) \(Int(try app.number("height")))"
        // Printed only: the warm-up pass pays once for the largest size, and the count starts after it.
        let firstStart = try app.number("footprint")
        try pass(app, list: list, size: size)
        #expect(try app.number("switch-ms") > 0, "the script switched no theme")
        Thread.sleep(forTimeInterval: 5)
        let start = try read(app)
        let end = Date().addingTimeInterval(minutes * 60)
        var passes = 0
        while Date() < end {
            try pass(app, list: list, size: size)
            passes += 1
        }
        Thread.sleep(forTimeInterval: 5)
        let last = try read(app)
        let megabyte = 1_048_576.0
        let grown = (last.footprint - start.footprint) / megabyte
        let (before, first, then) = (
            String(format: "%.1f", firstStart / megabyte), String(format: "%.1f", start.footprint / megabyte),
            String(format: "%.1f", last.footprint / megabyte)
        )
        func aside(_ reading: Reading) -> String { reading.setAside ? ", less the socket to the system log" : "" }
        print(
            "long run\(minutes < 60 ? ", a quick check" : ""): \(passes) passes in \(minutes) minutes; footprint "
                + "\(before) MB before the warm-up pass, \(first) MB at the start, \(then) MB at the end; "
                + "threads \(start.threads) to \(last.threads); "
                + "open files \(start.files)\(aside(start)) to \(last.files)\(aside(last)); "
                + "settings folder \(bytes(in: settings)) bytes")
        #expect(grown <= 16, "the footprint grew by \(grown) MB")
        #expect(last.threads <= start.threads + 2)
        #expect(last.files <= start.files)
        #expect(bytes(in: settings) <= 1_048_576, "the settings folder holds \(bytes(in: settings)) bytes")
        let (status, report) = try runTool("/usr/bin/leaks", ["\(app.processIdentifier)"])
        #expect(report.contains(" 0 leaks for 0 total leaked bytes"), "\(report.suffix(1500))")
        #expect(status == 0)
    }
}

/// A path with every link followed, or nil when nothing is there.
private func resolved(_ path: String) -> String? {
    guard let full = realpath(path, nil) else { return nil }
    defer { free(full) }
    return String(cString: full)
}

/// How many of a process's descriptors are unix datagram sockets connected to the system log, read through the
/// system's process information (libproc.h, sys/proc_info.h): each socket's family, type and peer.
func logSockets(of pid: Int32) throws -> Int {
    let stride = MemoryLayout<proc_fdinfo>.stride
    let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard size > 0, let log = resolved(_PATH_LOG) else { throw DriveProblem(text: "no descriptors of \(pid)") }
    // Room for a few more, opened between the two calls.
    var all = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 8)
    let filled = all.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
    return all.prefix(Int(filled) / stride).filter { fd in
        guard fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { return false }
        var info = socket_fdinfo()
        let want = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, want) == want else { return false }
        let socket = info.psi
        guard socket.soi_family == AF_UNIX, socket.soi_type == SOCK_DGRAM, socket.soi_kind == Int32(SOCKINFO_UN)
        else { return false }
        var peer = socket.soi_proto.pri_un.unsi_caddr.ua_sun
        let path = withUnsafeBytes(of: &peer.sun_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return resolved(path) == log
    }.count
}

/// The reading of the long run's set-aside socket, held on sockets of the test's own process.
@Test func aSocketToTheSystemLogIsCountedOncePerSocket() throws {
    func connectedToLog() -> Int32 {
        let socket = Darwin.socket(AF_UNIX, SOCK_DGRAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { room in
            for (index, byte) in _PATH_LOG.utf8.enumerated() { room[index] = byte }
        }
        let joined = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        #expect(joined == 0, "the system log took no connection")
        return socket
    }
    let before = try logSockets(of: getpid())
    let first = connectedToLog()
    defer { close(first) }
    #expect(try logSockets(of: getpid()) == before + 1)
    let second = connectedToLog()
    defer { close(second) }
    #expect(try logSockets(of: getpid()) == before + 2)
}
