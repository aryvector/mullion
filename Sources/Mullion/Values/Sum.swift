import Foundation

/// What is typed into a number field: a number, or a simple sum of numbers with `+ - * /` and brackets
/// (CONTROLS, "Number field"). Typed text is hostile input: it is read once, from start to end, to a fixed
/// depth, and anything that is not a sum is no number.
enum Sum {
    /// How deep brackets and signs may nest.
    private static let deepest = 32

    /// The decimal sign of the user's region.
    static var decimal: Character { Locale.current.decimalSeparator?.first ?? "." }

    /// The number the text stands for. Nil when it is no sum, or when the sum has no result, as with a
    /// division by nothing. A point is always read as the decimal sign; `decimal` is the region's own.
    static func value(of text: String, decimal: Character = ".") -> Double? {
        var reader = Reader(letters: Array(text), decimal: decimal)
        guard let value = reader.sum(), reader.isAtEnd, value.isFinite else { return nil }
        return value
    }

    /// A number as the user's region writes it, with this many digits after the decimal sign and no signs
    /// between thousands, so that it can be typed back as it is shown.
    static func written(_ number: Double, digits: Int) -> String {
        let places = max(digits, 0)
        // A number that rounds to nothing is written without a minus.
        let rounds = (number * pow(10, Double(places))).rounded() == 0
        return (rounds ? 0 : number).formatted(.number.precision(.fractionLength(places)).grouping(.never))
    }

    /// True for a number that is a whole count of `part`, as far as a double can tell.
    static func isWhole(_ number: Double, of part: Double) -> Bool {
        guard part > 0 else { return false }
        let count = number / part
        return abs(count - count.rounded()) <= 1e-9 * max(1, abs(count))
    }

    private struct Reader {
        let letters: [Character]
        let decimal: Character
        var at = 0
        var depth = 0

        private var next: Character? {
            mutating get {
                while at < letters.count, letters[at].isWhitespace { at += 1 }
                return at < letters.count ? letters[at] : nil
            }
        }

        var isAtEnd: Bool { mutating get { next == nil } }

        /// Products added to and taken from each other, from the left.
        mutating func sum() -> Double? {
            guard var total = product() else { return nil }
            while let sign = next, "+-−".contains(sign) {
                at += 1
                guard let more = product() else { return nil }
                total += sign == "+" ? more : -more
            }
            return total
        }

        private mutating func product() -> Double? {
            guard var total = factor() else { return nil }
            while let sign = next, "*×/÷".contains(sign) {
                at += 1
                guard let more = factor() else { return nil }
                total = "*×".contains(sign) ? total * more : total / more
            }
            return total
        }

        /// A number, a sum in brackets, or one of them with a minus before it.
        private mutating func factor() -> Double? {
            depth += 1
            defer { depth -= 1 }
            guard depth <= Sum.deepest, let first = next else { return nil }
            if "-−".contains(first) {
                at += 1
                return factor().map { -$0 }
            }
            if first == "+" {
                at += 1
                return factor()
            }
            if first == "(" {
                at += 1
                guard let inner = sum(), next == ")" else { return nil }
                at += 1
                return inner
            }
            var digits = ""
            var hasPoint = false
            while at < letters.count {
                let letter = letters[at]
                if letter.isASCII, letter.isNumber {
                    digits.append(letter)
                } else if !hasPoint, letter == "." || letter == decimal {
                    hasPoint = true
                    digits.append(".")
                } else {
                    break
                }
                at += 1
            }
            return digits == "." ? nil : Double(digits)
        }
    }
}
