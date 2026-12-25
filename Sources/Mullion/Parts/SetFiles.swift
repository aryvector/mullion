import AppKit
import UniformTypeIdentifiers

/// Where the shortcuts editor writes a set to and reads one from: the system's save and open panels, as
/// sheets on the window. A test gives its own.
@MainActor struct SetFiles {
    /// Asks where to save, and writes. `done` is told nil once the file is written, or why it was not. It is
    /// not told when the user closes the panel without saving.
    var save:
        @MainActor (_ data: Data, _ name: String, _ surface: Surface, _ done: @escaping @MainActor (String?) -> Void) ->
            Void =
            SetFiles.askAndSave
    /// Asks for a file, and reads it as a file that is not trusted. `done` is not told when the user closes
    /// the panel without choosing.
    var open:
        @MainActor (_ surface: Surface, _ done: @escaping @MainActor (Result<Data, PlainFile.Refusal>) -> Void) -> Void =
            SetFiles.askAndOpen

    static func askAndSave(
        _ data: Data, _ name: String, _ surface: Surface, _ done: @escaping @MainActor (String?) -> Void
    ) {
        guard let window = surface.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        // The name is the user's own or came with a file: what could be read as a path is taken out, and
        // what hides or breaks a line.
        panel.nameFieldStringValue = String(shown(name).map { "/:\\".contains($0) ? "-" : $0 })
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let file = panel.url else { return }
            Task { @MainActor in done(await write(data, to: file)) }
        }
    }

    static func askAndOpen(
        _ surface: Surface, _ done: @escaping @MainActor (Result<Data, PlainFile.Refusal>) -> Void
    ) {
        guard let window = surface.window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let file = panel.url else { return }
            Task { @MainActor in done(await read(file)) }
        }
    }

    /// Writes off the main thread (spec section 15, "The main thread never waits"). Nil once the file is written,
    /// or why it was not.
    nonisolated static func write(_ data: Data, to file: URL) async -> String? {
        await Task.detached(priority: .userInitiated) {
            do {
                try data.write(to: file, options: .atomic)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
    }

    /// Reads off the main thread, as a file that is not trusted.
    nonisolated static func read(_ file: URL) async -> Result<Data, PlainFile.Refusal> {
        await Task.detached(priority: .userInitiated) {
            do throws(PlainFile.Refusal) {
                return .success(try PlainFile.bytes(of: file, atMost: SetFile.largestFile))
            } catch {
                return .failure(error)
            }
        }.value
    }
}
