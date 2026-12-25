import AppKit

/// Carries the system's dark or light setting and its "increase contrast" and "reduce motion" settings to a `Look`, when they change,
/// and tells it when the system is short of memory.
///
/// Nothing polls: the app's appearance is watched by key-value observing, the contrast setting by the workspace's
/// own notice, memory pressure by the system's own source.
@MainActor final class SystemLook {
    private var appearance: NSKeyValueObservation?
    private var contrast: (any NSObjectProtocol)?
    private var bars: (any NSObjectProtocol)?
    let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)

    static var isDark: Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    static var wantsContrast: Bool { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var barsAlwaysShow: Bool { NSScroller.preferredScrollerStyle == .legacy }

    init(telling look: Look) {
        let tell: @MainActor () -> Void = { [weak look] in
            look?.systemChanged(isDark: Self.isDark, wantsContrast: Self.wantsContrast)
            look?.reducesMotion = Self.reducesMotion
            look?.barsAlwaysShow = Self.barsAlwaysShow
        }
        look.reducesMotion = Self.reducesMotion
        look.barsAlwaysShow = Self.barsAlwaysShow
        bars = NotificationCenter.default.addObserver(
            forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated(tell) }
        appearance = NSApplication.shared.observe(\.effectiveAppearance) { _, _ in MainActor.assumeIsolated(tell) }
        contrast = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated(tell) }
        // Spec section 15: every cache gives memory back when the system reports pressure.
        pressure.setEventHandler { [weak look] in MainActor.assumeIsolated { look?.giveBack() } }
        pressure.activate()
    }

    isolated deinit {
        pressure.cancel()
        appearance?.invalidate()
        if let contrast { NSWorkspace.shared.notificationCenter.removeObserver(contrast) }
        if let bars { NotificationCenter.default.removeObserver(bars) }
    }
}
