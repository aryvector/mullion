import Darwin
import Foundation
import IOKit.ps
import Testing

/// The harness of the budget tests (spec sections 15 and 18): each line is measured alone, on a quiet Mac.
///
/// A budget number is the median of at least ten runs, printed with its spread, the conditions and how busy the Mac
/// was. A reading taken on a busy Mac is taken again, three times at most; then the line says "noisy" and waits for a
/// quiet moment: it is reported as a known issue, which shows in the count of the run and fails nothing, and the line
/// is not taken.
enum Budget {
    /// Budget tests measure, so they run alone: `MULLION_BUDGETS=1 swift test --filter Budget`.
    static let on = ProcessInfo.processInfo.environment["MULLION_BUDGETS"] == "1"
    static let fewestRuns = 10
    /// The build the numbers are taken in. A line's limits are the spec's and are held in an optimised build,
    /// the kind a user gets: `MULLION_BUDGETS=1 swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG
    /// -Xswiftc -DOPTIMISED --build-path .build/opt --filter Budget`. Every `swift test` is a debug build.
    #if OPTIMISED
        static let isOptimised = true
    #else
        static let isOptimised = false
    #endif
    static let build = isOptimised ? "optimised build with the test driver" : "debug build"
    static let mostTries = 3
    /// Quiet, in cores used by everything but the test and its apps: the average over the measurement, and the
    /// busiest second of it.
    static let quietAverage = 2.0
    static let quietPeak = 4.0

    struct Refused: Error, CustomStringConvertible {
        let description: String
    }

    struct Reading {
        let median: Double
        let low: Double
        let high: Double
        let runs: Int

        /// Refuses fewer than ten runs: a number from fewer is not a budget number.
        init(_ values: [Double]) throws {
            guard values.count >= Budget.fewestRuns else {
                throw Refused(
                    description:
                        "\(values.count) runs are not enough for a budget number; it takes \(Budget.fewestRuns)")
            }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            median = sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
            low = sorted[0]
            high = sorted[sorted.count - 1]
            runs = sorted.count
        }
    }

    static func isQuiet(average: Double, peak: Double) -> Bool { average < quietAverage && peak <= quietPeak }

    /// One line of a budget: what is measured, and the most it may be.
    struct Line {
        var name: String
        let limit: Double
        let unit: String
        /// The most the slowest run may be, for a line of which every run counts, such as 4 ms in the median and 8.3
        /// ms at worst.
        var worst: Double?
        /// For a line that code which is not optimised cannot hold: the most the median may be in a debug
        /// build, as a guard against getting slower. The line itself is then held in an optimised build only.
        var guarded: Double?

        /// The same limits for another thing that is measured.
        func named(_ name: String) -> Line {
            var line = self
            line.name = name
            return line
        }

        /// What the median and the slowest run are held to in this build.
        var held: (limit: Double, worst: Double?, isGuard: Bool) {
            if !Budget.isOptimised, let guarded { return (guarded, nil, true) }
            return (limit, worst, false)
        }
    }

    /// Takes the runs, judges the median against the limit and prints the line with what was read.
    /// - Parameter take: gives one value for each run, ten or more.
    static func hold(
        _ name: String, limit: Double, unit: String, worst: Double? = nil, guarded: Double? = nil,
        conditions: String, _ take: () throws -> [Double]
    ) throws {
        let line = Line(name: name, limit: limit, unit: unit, worst: worst, guarded: guarded)
        try hold([line], conditions: conditions) { [try take()] }
    }

    /// Several lines read in one measurement, so that each is judged with the Mac as busy as it was while its
    /// own numbers were taken.
    /// - Parameter take: gives, for each line in order, one value for each run, ten or more.
    /// - Returns: the reading of each line, or nil when the Mac was busy on every try and the number waits.
    @discardableResult
    static func hold(_ lines: [Line], conditions: String, _ take: () throws -> [[Double]]) throws -> [Reading]? {
        var printed: [String] = []
        for attempt in 1...mostTries {
            let load = Load()
            let values: [[Double]]
            do {
                values = try take()
            } catch {
                _ = load.stop()
                throw error
            }
            let (average, peak) = load.stop()
            guard values.count == lines.count else {
                throw Refused(description: "\(values.count) sets of runs for \(lines.count) budget lines")
            }
            let readings = try values.map { try Reading($0) }
            let quiet = isQuiet(average: average, peak: peak)
            printed = zip(lines, readings).map { line, reading in
                let held = line.held
                let what = held.isGuard ? "guard of the debug build" : "limit"
                var text =
                    "budget: \(line.name): median \(shown(reading.median)) \(line.unit), spread \(shown(reading.low)) "
                    + "to \(shown(reading.high)), \(what) \(shown(held.limit)) \(line.unit), "
                    + "\(reading.median <= held.limit ? "inside" : "OVER"); "
                if held.isGuard {
                    text += "the line is \(shown(line.limit)) \(line.unit)"
                    text += line.worst.map { " and \(shown($0)) for the slowest run" } ?? ""
                    text += ", held in an optimised build; "
                } else if let worst = held.worst {
                    text +=
                        "slowest \(shown(reading.high)), limit \(shown(worst)) \(line.unit), "
                        + "\(reading.high <= worst ? "inside" : "OVER"); "
                }
                return text + "\(reading.runs) runs; \(quiet ? "quiet" : "noisy") (the rest of the Mac used "
                    + "\(shown(average)) cores, \(shown(peak)) at most, try \(attempt)); \(conditions); \(state())"
            }
            if quiet {
                for text in printed { print(text) }
                for (line, reading) in zip(lines, readings) {
                    let held = line.held
                    #expect(reading.median <= held.limit, "\(line.name) is over its budget")
                    if let worst = held.worst {
                        #expect(reading.high <= worst, "the slowest run of \(line.name) is over its budget")
                    }
                }
                return readings
            }
        }
        for text in printed { print(text) }
        let names = lines.map(\.name).joined(separator: "; ")
        withKnownIssue("waiting: \(names)") {
            Issue.record("the Mac was busy on each of \(mostTries) tries; the number waits for a quiet moment")
        }
        return nil
    }

    /// Whether readings of the same line taken one after another agree: each median lies inside the spread of every
    /// other, widened by `step` on each side. A number that comes in steps, as a time made of whole pieces, moves by
    /// a step between runs with no change in the code.
    static func agree(_ readings: [Reading], widenedBy step: Double) -> Bool {
        readings.indices.allSatisfy { one in
            readings.indices.allSatisfy { other in
                one == other
                    || (readings[other].low - step...readings[other].high + step).contains(readings[one].median)
            }
        }
    }

    private static func shown(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e9
            ? String(Int(value)) : String(format: value < 10 ? "%.2f" : "%.1f", value)
    }

    /// The power and heat state, which change what a processor gives.
    private static func state() -> String {
        let process = ProcessInfo.processInfo
        let heat = ["nominal", "fair", "serious", "critical"]
        let thermal = process.thermalState.rawValue
        // "AC Power" or "Battery Power", in the system's own words.
        let source = IOPSCopyPowerSourcesInfo().map {
            IOPSGetProvidingPowerSourceType($0.takeRetainedValue()).takeUnretainedValue() as String
        }
        return
            "on \(source ?? "an unknown power source"), low power mode \(process.isLowPowerModeEnabled ? "on" : "off"), "
            + "heat \(heat.indices.contains(thermal) ? heat[thermal] : "unknown")"
    }
}

/// How busy the Mac is with everything else over a measurement, in cores, read once a second from the system's
/// own counters: all cores' busy time less this test's own and that of its apps that have ended. An app that
/// still runs is counted as someone else's work, so the reading errs toward "noisy".
final class Load: @unchecked Sendable {
    private let lock = NSLock()
    private var running = true
    private var peak = 0.0
    private let firstTicks = Load.busyTicks()
    private let firstOwn = Load.ownSeconds()
    private let firstTime = Date()

    init() {
        Thread.detachNewThread { [self] in
            var (ticks, own, time) = (firstTicks, firstOwn, firstTime)
            while true {
                Thread.sleep(forTimeInterval: 1)
                let (nowTicks, nowOwn, now) = (Load.busyTicks(), Load.ownSeconds(), Date())
                let cores = Load.cores(from: ticks, to: nowTicks, less: nowOwn - own, over: now.timeIntervalSince(time))
                (ticks, own, time) = (nowTicks, nowOwn, now)
                lock.lock()
                defer { lock.unlock() }
                guard running else { return }
                peak = max(peak, cores)
            }
        }
    }

    /// The system adds what the cores did to its counters once a second (measured on macOS 27): over less than two of those
    /// steps a busy Mac looks idle.
    static let shortest = 2.0

    /// The average over the whole measurement and the busiest one-second sample. A measurement that was shorter than the
    /// counters can tell is watched on until they can.
    func stop() -> (average: Double, peak: Double) {
        let left = Load.shortest - Date().timeIntervalSince(firstTime)
        if left > 0 { Thread.sleep(forTimeInterval: left) }
        let average = Load.cores(
            from: firstTicks, to: Load.busyTicks(), less: Load.ownSeconds() - firstOwn,
            over: Date().timeIntervalSince(firstTime))
        lock.lock()
        defer { lock.unlock() }
        running = false
        return (average, max(peak, average))
    }

    static func cores(from: UInt64, to: UInt64, less own: Double = 0, over seconds: Double) -> Double {
        guard seconds > 0, to >= from else { return 0 }
        return max(0, Double(to - from) / Double(sysconf(_SC_CLK_TCK)) - own) / seconds
    }

    /// Processor seconds this test process has used, with those of its child processes that have ended.
    static func ownSeconds() -> Double {
        [RUSAGE_SELF, RUSAGE_CHILDREN].reduce(0) { sum, who in
            var usage = rusage()
            guard getrusage(who, &usage) == 0 else { return sum }
            let seconds = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            return sum + seconds + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
    }

    /// Processor seconds a process that still runs has used so far. Nil when the system does not say.
    static func seconds(of process: pid_t) -> Double? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(process, RUSAGE_INFO_V2, $0)
            }
        }
        var base = mach_timebase_info_data_t()
        guard result == 0, mach_timebase_info(&base) == KERN_SUCCESS, base.denom > 0 else { return nil }
        // The system counts a process's time in its own ticks.
        return Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom) / 1e9
    }

    /// Ticks in which any core ran a user, a system or a low-priority task, summed over the cores.
    static func busyTicks() -> UInt64 {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let ticks = info.cpu_ticks
        return UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.3)
    }
}
