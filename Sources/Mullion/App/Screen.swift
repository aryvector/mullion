import AppKit

/// A screen of the Mac that one thing can be shown on over all of it, while the app's work goes on where it is
/// (`Window(on:)`).
///
/// ```swift
/// let other = Value<String?>(nil)
/// Window("video", kind: .screen, shown: showing, on: other) { Video() }
/// other.value = Screen.free.value.first?.id
/// ```
///
/// Cost: two short texts and four numbers. The screens are listed at the start, and again as one comes or goes.
public struct Screen: Sendable, Equatable, Identifiable {
    /// The screen itself, whatever socket it is in and in whatever order the screens are: it is the same after the screen was
    /// away, and at the next start.
    public let id: String
    /// What the system calls it: "Studio Display".
    public let name: String
    /// Where it lies among the others, in points.
    let frame: CGRect

    /// The screens that hold none of the app's main windows, by the place they have, from the left. A screen that mirrors
    /// another one is none of its own. It changes as a screen is plugged in or goes, and as a window is taken from one to
    /// another.
    ///
    /// Cost: nothing until one of those happens.
    @MainActor public static var free: Reading<[Screen]> { held }

    @MainActor static let held = Value<[Screen]>([], undo: false)

    /// What the system lists.
    @MainActor static func all() -> [Screen] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                CGDisplayMirrorsDisplay(number) == kCGNullDirectDisplay,
                let id = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
            else { return nil }
            return Screen(
                id: CFUUIDCreateString(nil, id) as String, name: screen.localizedName, frame: screen.frame)
        }
    }

    /// Those of `all` on which no window lies. A window is on the screen that has the most of it.
    static func free(of all: [Screen], beside windows: [CGRect]) -> [Screen] {
        let taken = windows.compactMap { window in
            all.map { (id: $0.id, part: $0.frame.intersection(window)) }
                .filter { !$0.part.isEmpty }
                .max { $0.part.width * $0.part.height < $1.part.width * $1.part.height }?.id
        }
        return all.filter { !taken.contains($0.id) }.sorted {
            ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY)
        }
    }
}
