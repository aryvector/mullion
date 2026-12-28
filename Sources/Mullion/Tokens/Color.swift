import CoreGraphics
import Foundation

/// A colour in sRGB, each part from 0 to 1.
///
/// ```swift
/// let wash = theme[.tint].over(theme[.bg])
/// let readable = theme[.ink].contrast(with: wash) >= 4.5
/// ```
///
/// Cost: four numbers, no allocation.
public struct Color: Sendable, Hashable {
    /// Red, from 0 to 1, in sRGB.
    public var red: Double
    /// Green, from 0 to 1.
    public var green: Double
    /// Blue, from 0 to 1.
    public var blue: Double
    /// How much it covers: 0 shows what is beneath, 1 hides it.
    public var alpha: Double

    /// A colour from its parts, each from 0 to 1, in sRGB.
    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// The colour of a screen's own frame, where a window goes on into it.
    static let black = Color(red: 0, green: 0, blue: 0)

    /// This colour laid over an opaque one, as a see-through wash shows on a surface.
    public func over(_ surface: Color) -> Color {
        Color(
            red: red * alpha + surface.red * (1 - alpha),
            green: green * alpha + surface.green * (1 - alpha),
            blue: blue * alpha + surface.blue * (1 - alpha))
    }

    /// The contrast between two opaque colours as WCAG 2 counts it, from 1 to 21.
    ///
    /// Alpha is not looked at. For a see-through colour ask for what the eye gets: `ink.over(card).contrast(with: card)`.
    public func contrast(with other: Color) -> Double {
        let (high, low) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (high + 0.05) / (low + 0.05)
    }

    /// A step from this colour toward another: 0 is this one, 1 the other.
    func mixed(with other: Color, by part: Double) -> Color {
        Color(
            red: red + (other.red - red) * part,
            green: green + (other.green - green) * part,
            blue: blue + (other.blue - blue) * part,
            alpha: alpha + (other.alpha - alpha) * part)
    }

    private var luminance: Double {
        // The constants are WCAG 2's definition of relative luminance, not values of the look.
        func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

extension Color {
    /// Reads the three forms a tokens file allows: `#rrggbb`, `#rrggbbaa` and `rgba(r, g, b, a)`.
    init?(token text: String) {
        let bytes = Array(text.utf8)
        if bytes.first == UInt8(ascii: "#") {
            guard bytes.count == 7 || bytes.count == 9 else { return nil }
            var parts: [Double] = []
            for start in stride(from: 1, to: bytes.count, by: 2) {
                guard let high = Character(Unicode.Scalar(bytes[start])).hexDigitValue,
                    let low = Character(Unicode.Scalar(bytes[start + 1])).hexDigitValue
                else { return nil }
                parts.append(Double(high * 16 + low) / 255)
            }
            self.init(red: parts[0], green: parts[1], blue: parts[2], alpha: parts.count == 4 ? parts[3] : 1)
        } else {
            guard let parts = Self.numbers(in: text, after: "rgba", count: 4),
                parts[0...2].allSatisfy({ (0...255).contains($0) }), (0...1).contains(parts[3])
            else { return nil }
            self.init(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: parts[3])
        }
    }

    /// The numbers of `name(a, b, c)`, when there are exactly `count` of them and each is finite.
    static func numbers(in text: String, after name: String, count: Int) -> [Double]? {
        guard text.hasPrefix(name + "("), text.hasSuffix(")"), text.utf8.count <= 128 else { return nil }
        let inner = text.dropFirst(name.count + 1).dropLast()
        // Only plain decimal numbers: the system's own reading would also take "nan", "inf" and hexadecimal.
        let plain = Set("0123456789.-")
        let parts = inner.split(separator: ",", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part -> Double? in
            let digits = part.trimmingCharacters(in: .whitespaces)
            return digits.allSatisfy(plain.contains) ? Double(digits) : nil
        }
        // Every part must be a number: one that is not makes the whole text wrong, it is not left out.
        return parts.count == count && numbers.count == count ? numbers : nil
    }
}

extension Color {
    /// The parts as whole numbers from 0 to 255: red, green, blue, and how much it covers.
    var bytes: [Int] {
        // A part that is no number counts as nought: `max` hands back its first number then.
        [red, green, blue, alpha].map { Int((min(max(0, $0), 1) * 255).rounded()) }
    }

    /// The colour as a tokens file writes it: `#rrggbb`, or `#rrggbbaa` when it lets what is beneath through.
    var hex: String {
        let digits = Array("0123456789abcdef")
        let parts = alpha < 1 ? bytes : Array(bytes.prefix(3))
        return "#" + String(parts.flatMap { [digits[$0 / 16], digits[$0 % 16]] })
    }
}

extension Color {
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}
