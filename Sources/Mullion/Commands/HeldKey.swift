import AppKit

/// The key of a command that lasts while it is down (`Command.whileHeld(_:)`), from its press until it comes up, a key that was
/// held with it does, or its window loses the keyboard: no key says to another window that it came up.
@MainActor final class HeldKey {
    let id: String
    private let key: Key
    private let code: UInt16?
    private var letGo: (@MainActor () -> Void)?
    private var monitor: Any?
    private var lost: (any NSObjectProtocol)?

    init(_ key: Key, of id: String, in window: NSWindow?, letGo: @escaping @MainActor () -> Void) {
        (self.id, self.key, self.letGo) = (id, key, letGo)
        code = NSApp?.currentEvent.flatMap { $0.type == .keyDown ? $0.keyCode : nil }
        // Only events of this app, and only while the key is down. The system sends no window a key that comes up with ⌘ held.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.hear(event) }
            return event
        }
        guard let window else { return }
        lost = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    /// A key came up, or another one is held with it.
    func hear(_ event: NSEvent) {
        let isUp =
            event.type == .keyUp
            ? code.map { $0 == event.keyCode } ?? (Key(event)?.base == key.base)
            : !Key.Held(event.modifierFlags).isSuperset(of: key.held)
        if isUp { end() }
    }

    func end() {
        // Once: letting go may itself take the keyboard from the window.
        let work = letGo
        letGo = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let lost { NotificationCenter.default.removeObserver(lost) }
        (monitor, lost) = (nil, nil)
        work?()
    }

    isolated deinit { end() }
}
