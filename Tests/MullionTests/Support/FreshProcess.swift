import Foundation
import Testing

/// A page of 1,000 controls shown by the small program `thousand`, in a process of its own for every reading.
///
/// A footprint read in the test's own process is given pages that earlier runs freed, and then reads less than
/// the controls hold. A process that has drawn nothing before has no such pages.
enum FreshProcess {
    struct Problem: Error, CustomStringConvertible {
        let description: String
    }

    /// The bytes of a kilobyte, and the kilobytes a control's footprint may read under its own bytes from the
    /// allocator before the reading counts as not taken: the footprint is whole pages, the bytes are not.
    static let kilobyte = 1024.0
    static let slack = 0.5

    /// What the program wrote: `footprint`, `heap`, `tiles`, `width`, `height` and `draws`, by name.
    static func show(_ arguments: [String]) throws -> [String: Double] {
        let (process, pipe) = (Process(), Pipe())
        process.executableURL = DrivenApp.products.appendingPathComponent("thousand")
        process.arguments = arguments
        process.standardOutput = pipe
        try process.run()
        let written = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Problem(description: "thousand \(arguments) failed") }
        var numbers: [String: Double] = [:]
        for pair in written.split(whereSeparator: \.isWhitespace) {
            let parts = pair.split(separator: "=")
            if parts.count == 2, let number = Double(parts[1]) { numbers[String(parts[0])] = number }
        }
        return numbers
    }

    /// Ten readings of 1,000 controls of a kind ("mixed" for the simple four by turns), each beside a reading
    /// of a surface of the same size that one box draws full: the footprint a control adds above those pixels
    /// in KB, the bytes it holds from the allocator in KB, and the footprint of the full surface's process in
    /// MB. A reading whose two surfaces hold other numbers of tiles, or whose footprint lies under the
    /// allocator's bytes, was not taken, and is an issue.
    static func thousand(of kind: String) throws -> (above: [Double], held: [Double], full: [Double]) {
        var (above, held, full): ([Double], [Double], [Double]) = ([], [], [])
        for _ in 0..<Budget.fewestRuns {
            let page = try show([kind])
            let (width, height) = (Int(page["width"] ?? 0), Int(page["height"] ?? 0))
            let empty = try show(["none", "\(width)", "\(height)"])
            guard let pageBytes = page["footprint"], let emptyBytes = empty["footprint"], let heap = page["heap"],
                pageBytes > 0, emptyBytes > 0, (page["draws"] ?? 0) > 0, (empty["draws"] ?? 0) > 0
            else { throw Problem(description: "thousand \(kind) gave no reading") }
            #expect(page["tiles"] == empty["tiles"], "not measured: the two surfaces hold other pixels")
            let (added, own) = ((pageBytes - emptyBytes) / 1000 / kilobyte, heap / 1000 / kilobyte)
            #expect(added >= own - slack, "not measured: the footprint reads under the bytes it holds")
            above.append(added)
            held.append(own)
            full.append(emptyBytes / kilobyte / kilobyte)
        }
        return (above, held, full)
    }

    /// Ten readings of the window of 400 controls in four panels, each beside a surface of the same size that
    /// one box draws full, in MB: what the window adds above an empty surface, each of the two less the
    /// pixels of its own layers (a window holds none where nothing is drawn); the pixels the window's layers
    /// hold; the footprint of its process; and the pixels of the whole area. A reading that lies under the
    /// bytes the window holds from the allocator was not taken.
    static func window() throws -> (above: [Double], pixels: [Double], whole: [Double], area: Double) {
        let megabyte = kilobyte * kilobyte
        var (above, pixels, whole, area): ([Double], [Double], [Double], Double) = ([], [], [], 0)
        for _ in 0..<Budget.fewestRuns {
            let page = try show(["window"])
            let empty = try show(["none", "\(Int(page["width"] ?? 0))", "\(Int(page["height"] ?? 0))"])
            guard let pageBytes = page["footprint"], let emptyBytes = empty["footprint"], let tiles = page["tiles"],
                let full = empty["tiles"], let heap = page["heap"], pageBytes > 0, emptyBytes > 0,
                (page["draws"] ?? 0) > 0, (empty["draws"] ?? 0) > 0
            else { throw Problem(description: "thousand window gave no reading") }
            let tile = 512.0 * 256 * 4
            let added = ((pageBytes - tiles * tile) - (emptyBytes - full * tile)) / megabyte
            #expect(added >= heap / megabyte - slack, "not measured: the footprint reads under the bytes it holds")
            above.append(added)
            pixels.append(tiles * tile / megabyte)
            whole.append(pageBytes / megabyte)
            area = full * tile / megabyte
        }
        return (above, pixels, whole, area)
    }
}
