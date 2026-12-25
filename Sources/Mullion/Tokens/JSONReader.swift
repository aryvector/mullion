import Foundation

/// One value of a JSON text, with the line it starts on.
struct JSONValue {
    enum Kind {
        case object([(name: String, value: JSONValue)])
        case list([JSONValue])
        case text(String)
        /// A number too large to be one is infinite here: each reader checks the range of its own numbers.
        case number(Double)
        case truth(Bool)
        case null
    }

    let kind: Kind
    let line: Int

    var members: [(name: String, value: JSONValue)]? {
        if case .object(let members) = kind { members } else { nil }
    }

    /// The members of a value that must be a group in curly brackets. `name` says which value, in the problem.
    func group(_ name: String) throws(TokenProblem) -> [(name: String, value: JSONValue)] {
        guard let members else { throw TokenProblem(message: Words.notGroup(name), line: line) }
        return members
    }
}

/// Reads JSON from bytes that are not trusted.
///
/// The system's reader gives no line for a value and no order for names; both are needed here, for "what is wrong
/// and on which line" and for themes listed as the file lists them. Every length is checked before it is used.
struct JSONReader {
    /// A token file nests three deep. More is refused before it can use the stack.
    static let deepest = 8
    /// How deep this text may nest: `deepest`, or what the reader of a file that nests deeper asks for.
    private let limit: Int
    static let longestText = 4096
    static let longestNumber = 32

    private let bytes: [UInt8]
    private var at = 0
    private var line = 1

    static func read(_ data: Data, deepest limit: Int = deepest) throws(TokenProblem) -> JSONValue {
        var reader = JSONReader(bytes: [UInt8](data), limit: limit)
        reader.skipSpace()
        let value = try reader.value(depth: 0)
        reader.skipSpace()
        guard reader.at == reader.bytes.count else { throw reader.problem(Words.jsonAfterEnd) }
        return value
    }

    private init(bytes: [UInt8], limit: Int) { (self.bytes, self.limit) = (bytes, limit) }

    private var next: UInt8? { at < bytes.count ? bytes[at] : nil }

    private func problem(_ message: String) -> TokenProblem { TokenProblem(message: message, line: line) }

    private mutating func skipSpace() {
        while let byte = next, byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 {
            if byte == 0x0A { line += 1 }
            at += 1
        }
    }

    private mutating func value(depth: Int) throws(TokenProblem) -> JSONValue {
        guard depth <= limit else { throw problem(Words.jsonTooDeep) }
        let start = line
        switch next {
        case UInt8(ascii: "{"): return JSONValue(kind: .object(try object(depth: depth)), line: start)
        case UInt8(ascii: "["): return JSONValue(kind: .list(try list(depth: depth)), line: start)
        case UInt8(ascii: "\""): return JSONValue(kind: .text(try text()), line: start)
        case UInt8(ascii: "t"):
            try word("true")
            return JSONValue(kind: .truth(true), line: start)
        case UInt8(ascii: "f"):
            try word("false")
            return JSONValue(kind: .truth(false), line: start)
        case UInt8(ascii: "n"): try word("null")
        case .some(let byte) where byte == UInt8(ascii: "-") || (0x30...0x39).contains(byte):
            return JSONValue(kind: .number(try number()), line: start)
        default: throw problem(Words.jsonNoValue)
        }
        return JSONValue(kind: .null, line: start)
    }

    private mutating func word(_ word: String) throws(TokenProblem) {
        let wanted = Array(word.utf8)
        guard at + wanted.count <= bytes.count, Array(bytes[at..<at + wanted.count]) == wanted else {
            throw problem(Words.jsonNoValue)
        }
        at += wanted.count
    }

    private mutating func object(depth: Int) throws(TokenProblem) -> [(name: String, value: JSONValue)] {
        at += 1
        var members: [(name: String, value: JSONValue)] = []
        var seen: Set<String> = []
        skipSpace()
        if next == UInt8(ascii: "}") {
            at += 1
            return members
        }
        while true {
            skipSpace()
            guard next == UInt8(ascii: "\"") else { throw problem(Words.jsonNoName) }
            let name = try text()
            guard seen.insert(name).inserted else { throw problem(Words.jsonTwice(shown(name))) }
            skipSpace()
            guard next == UInt8(ascii: ":") else { throw problem(Words.jsonNoColon(shown(name))) }
            at += 1
            skipSpace()
            members.append((name, try value(depth: depth + 1)))
            skipSpace()
            if next == UInt8(ascii: ",") {
                at += 1
            } else if next == UInt8(ascii: "}") {
                at += 1
                return members
            } else {
                throw problem(Words.jsonNoComma)
            }
        }
    }

    private mutating func list(depth: Int) throws(TokenProblem) -> [JSONValue] {
        at += 1
        var items: [JSONValue] = []
        skipSpace()
        if next == UInt8(ascii: "]") {
            at += 1
            return items
        }
        while true {
            skipSpace()
            items.append(try value(depth: depth + 1))
            skipSpace()
            if next == UInt8(ascii: ",") {
                at += 1
            } else if next == UInt8(ascii: "]") {
                at += 1
                return items
            } else {
                throw problem(Words.jsonNoComma)
            }
        }
    }

    private mutating func text() throws(TokenProblem) -> String {
        at += 1
        var out: [UInt8] = []
        while true {
            guard let byte = next else { throw problem(Words.jsonOpenText) }
            guard out.count <= Self.longestText else { throw problem(Words.jsonLongText) }
            at += 1
            switch byte {
            case UInt8(ascii: "\""):
                // Bytes copied from the file are checked here: a broken UTF-8 sequence is refused.
                guard let text = String(validating: out, as: UTF8.self) else { throw problem(Words.jsonBadText) }
                return text
            case UInt8(ascii: "\\"): out.append(contentsOf: try escape())
            case 0..<0x20: throw problem(Words.jsonBadText)
            default: out.append(byte)
            }
        }
    }

    private mutating func escape() throws(TokenProblem) -> [UInt8] {
        guard let byte = next else { throw problem(Words.jsonOpenText) }
        at += 1
        switch byte {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): return [byte]
        case UInt8(ascii: "b"): return [0x08]
        case UInt8(ascii: "f"): return [0x0C]
        case UInt8(ascii: "n"): return [0x0A]
        case UInt8(ascii: "r"): return [0x0D]
        case UInt8(ascii: "t"): return [0x09]
        case UInt8(ascii: "u"):
            var unit = try hex4()
            if (0xD800..<0xDC00).contains(unit) {  // the first half of a pair: the second must follow
                guard next == UInt8(ascii: "\\"), at + 1 < bytes.count, bytes[at + 1] == UInt8(ascii: "u") else {
                    throw problem(Words.jsonBadText)
                }
                at += 2
                let low = try hex4()
                guard (0xDC00..<0xE000).contains(low) else { throw problem(Words.jsonBadText) }
                unit = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
            }
            guard let scalar = Unicode.Scalar(unit) else { throw problem(Words.jsonBadText) }
            return Array(String(Character(scalar)).utf8)
        default: throw problem(Words.jsonBadText)
        }
    }

    private mutating func hex4() throws(TokenProblem) -> UInt32 {
        guard at + 4 <= bytes.count else { throw problem(Words.jsonOpenText) }
        var unit: UInt32 = 0
        for byte in bytes[at..<at + 4] {
            guard let digit = Character(Unicode.Scalar(byte)).hexDigitValue else { throw problem(Words.jsonBadText) }
            unit = unit << 4 | UInt32(digit)
        }
        at += 4
        return unit
    }

    /// JSON's own number form, checked by hand; then the system turns the checked text into a number.
    private mutating func number() throws(TokenProblem) -> Double {
        let start = at
        func digits(_ reader: inout JSONReader) -> Int {
            let from = reader.at
            while let byte = reader.next, (0x30...0x39).contains(byte) { reader.at += 1 }
            return reader.at - from
        }
        if next == UInt8(ascii: "-") { at += 1 }
        let whole = digits(&self)
        guard whole > 0, whole == 1 || bytes[at - whole] != UInt8(ascii: "0") else {
            throw problem(Words.jsonBadNumber)
        }
        if next == UInt8(ascii: ".") {
            at += 1
            guard digits(&self) > 0 else { throw problem(Words.jsonBadNumber) }
        }
        if next == UInt8(ascii: "e") || next == UInt8(ascii: "E") {
            at += 1
            if next == UInt8(ascii: "+") || next == UInt8(ascii: "-") { at += 1 }
            guard digits(&self) > 0 else { throw problem(Words.jsonBadNumber) }
        }
        guard at - start <= Self.longestNumber, let number = Double(String(decoding: bytes[start..<at], as: UTF8.self))
        else { throw problem(Words.jsonBadNumber) }
        return number
    }
}
