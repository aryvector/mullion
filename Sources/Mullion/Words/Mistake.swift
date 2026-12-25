import Foundation
import os

/// A mistake in app code (spec section 16): a debug build stops with a message that names it and the line. A
/// release build reports it to the app and carries on in the safest way.
enum Mistake {
    /// A test hears the mistakes of the app it plays here, where a debug build would stop. Nil outside one.
    @TaskLocal static var heard: (@Sendable (String) -> Void)?

    /// Under this name a mistake is posted in a release build, from whatever thread found it. The app's
    /// `Mistake.Watch` hands it on.
    static let posted = Notification.Name("Mullion.mistake")
    static let messageKey = "message"

    static func found(_ message: @autoclosure () -> String, file: StaticString = #fileID, line: UInt = #line) {
        if let heard { return heard(message()) }
        #if DEBUG
            assertionFailure(message(), file: file, line: line)
        #else
            report("\(message()) (\(file), line \(line))")
        #endif
    }

    /// What a release build does with a mistake: word to the app's watch, which says it.
    static func report(_ text: String) {
        NotificationCenter.default.post(name: posted, object: nil, userInfo: [messageKey: text])
    }

    /// Says each mistake reported while it lives once: a line on the error output at once, and the app told on
    /// the main thread. A mistake found at every frame, such as a token no file gave, is not said at every
    /// frame. A program makes it before anything that can find a mistake, and lets it go when it ends.
    @MainActor final class Watch {
        private let observer: any NSObjectProtocol

        init(say: @escaping @Sendable (String) -> Void = Program.say, tell: @escaping @MainActor (String) -> Void) {
            let said = OSAllocatedUnfairLock(initialState: Set<String>())
            observer = NotificationCenter.default.addObserver(forName: posted, object: nil, queue: nil) { note in
                guard let text = note.userInfo?[messageKey] as? String, said.withLock({ $0.insert(text).inserted })
                else { return }
                say(text)
                Task { @MainActor in tell(text) }
            }
        }

        isolated deinit { NotificationCenter.default.removeObserver(observer) }
    }
}
