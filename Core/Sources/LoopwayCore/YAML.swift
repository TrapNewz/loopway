import Foundation

/// As much of YAML as the profiles of proxy apps use: maps and lists in both ways of writing them,
/// all kinds of text, comments, anchors and `<<`. Everything that isn't a map or a list is text,
/// and whoever asks decides what it means: `name: 007` is a name.
///
/// A profile comes from anywhere, so every step goes forward, and depth and copies have an end.
enum YAML: Sendable {
    case nothing
    case text(String)
    case list([YAML])
    case map([String: YAML])

    /// Without a place or a piece of the text: keys may be near it.
    struct Broken: Error, Equatable {}

    /// The first document in there.
    static func read(_ text: String) throws(Broken) -> YAML {
        var reader = YAMLReader(text)
        return try reader.document()
    }

    subscript(key: String) -> YAML? { if case .map(let all) = self { all[key] } else { nil } }

    var text: String? { if case .text(let text) = self { text } else { nil } }
    /// Nothing at all is an empty list, and so is a thing of another kind.
    var list: [YAML] { if case .list(let all) = self { all } else { [] } }
    var map: [String: YAML] { if case .map(let all) = self { all } else { [:] } }

    var isEmpty: Bool {
        switch self {
        case .nothing: true
        case .text(let text): text.isEmpty
        case .list(let all): all.isEmpty
        case .map(let all): all.isEmpty
        }
    }
}

private struct YAMLReader {
    typealias Broken = YAML.Broken

    /// Lines end with "\n" only, and a zero is the end of everything.
    private let bytes: [UInt8]
    private var place = 0
    /// Where the text of this line begins, and how far it is indented.
    private var (lineStart, indent) = (0, 0)
    private var anchors: [String: YAML] = [:]
    /// Entries copied by `<<`. A few lines could otherwise ask for billions.
    private var copied = 0

    private static let deepest = 32
    private static let mostCopied = 300_000

    init(_ text: String) {
        var clean: [UInt8] = []
        clean.reserveCapacity(text.utf8.count + 1)
        var last: UInt8 = 0
        for byte in text.utf8 where byte != 0 {
            // Windows ends a line with two signs, and very old Macs with the first of them.
            if !(byte == 10 && last == 13) { clean.append(byte == 13 ? 10 : byte) }
            last = byte
        }
        if clean.starts(with: [0xEF, 0xBB, 0xBF]) { clean.removeFirst(3) }
        clean.append(0)
        bytes = clean
    }

    // MARK: Moving on

    private var here: UInt8 { bytes[place] }
    private var after: UInt8 { place + 1 < bytes.count ? bytes[place + 1] : 0 }
    private var column: Int { indent + place - lineStart }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 }
    /// A space, the end of the line or the end of everything.
    private static func isGap(_ byte: UInt8) -> Bool { isSpace(byte) || byte == 10 || byte == 0 }
    /// `,` `[` `]` `{` `}`
    private static func isFlow(_ byte: UInt8) -> Bool { byte == 0x2C || byte == 0x5B || byte == 0x5D || byte == 0x7B || byte == 0x7D }

    private mutating func skipSpaces() { while Self.isSpace(here) { place += 1 } }
    private mutating func skipLine() { while here != 10 && here != 0 { place += 1 } }

    /// At the first sign of a line. A tab isn't allowed there, but if one is there, it counts as
    /// two: then files that only use tabs still have the right shape.
    private mutating func beginLine() {
        indent = 0
        while Self.isSpace(here) {
            indent += here == 0x09 ? 2 : 1
            place += 1
        }
        lineStart = place
    }

    /// `---` and `...`
    private var isMarker: Bool {
        guard column == 0, here == 0x2D || here == 0x2E, place + 3 < bytes.count else { return false }
        return bytes[place + 1] == here && bytes[place + 2] == here && Self.isGap(bytes[place + 3])
    }

    /// To the next thing that is neither a space nor a comment. False at the end.
    private mutating func next() -> Bool {
        while true {
            skipSpaces()
            if here == 0x23 { skipLine() }
            if here == 0 { return false }
            if here != 10 { return true }
            place += 1
            beginLine()
            if isMarker { place = bytes.count - 1 }
        }
    }

    private var isLineOver: Bool { here == 10 || here == 0 || here == 0x23 }

    private mutating func endLine() throws(Broken) {
        skipSpaces()
        guard isLineOver else { throw Broken() }
    }

    // MARK: The document

    mutating func document() throws(Broken) -> YAML {
        beginLine()
        // Comments and lines like `%YAML 1.2` may stand before the three dashes.
        while here == 10 || here == 0x23 || (here == 0x25 && column == 0) {
            skipLine()
            if here == 10 { place += 1 }
            beginLine()
        }
        if here == 0x2D, isMarker { place += 3 }
        guard next() else { return .nothing }
        let start = column
        _ = properties()
        let all: YAML
        if isLineOver { all = next() ? try block(-1, column, 0) : .nothing } else { all = try block(-1, start, 0) }
        guard !next() else { throw Broken() }
        return all
    }

    /// What belongs to the key or the dash at `own`: on the same line, or on the next ones.
    private mutating func value(_ own: Int, isKey: Bool, _ depth: Int) throws(Broken) -> YAML {
        skipSpaces()
        var start = column
        var name = properties()
        let found: YAML
        if isLineOver {
            // The dashes of a list may stand right below its key.
            guard next(), column > own || (isKey && column == own && isDash) else { return keep(.nothing, name) }
            let parent = column > own ? own : own - 1
            start = column
            if let other = properties() {
                name = other
                if isLineOver {
                    guard next(), column > parent else { return keep(.nothing, name) }
                    start = column
                }
            }
            found = try block(parent, start, depth)
        } else {
            found = try isKey ? inline(own, depth) : block(own, start, depth)
        }
        return keep(found, name)
    }

    private mutating func keep(_ value: YAML, _ name: String?) -> YAML {
        if let name { anchors[name] = value }
        return value
    }

    /// A list, a map or text. `start` is where it begins, `parent` how far the thing around it is indented.
    private mutating func block(_ parent: Int, _ start: Int, _ depth: Int) throws(Broken) -> YAML {
        guard depth < Self.deepest else { throw Broken() }
        if isDash { return try list(start, depth) }
        if let first = try key() { return try map(start, first, depth) }
        return try inline(parent, depth)
    }

    private var isDash: Bool { here == 0x2D && Self.isGap(after) }

    private mutating func list(_ own: Int, _ depth: Int) throws(Broken) -> YAML {
        var all: [YAML] = []
        while true {
            place += 1
            all.append(try value(own, isKey: false, depth + 1))
            guard next(), column >= own else { break }
            guard column == own else { throw Broken() }
            // The next key of the map around it.
            guard isDash else { break }
        }
        return .list(all)
    }

    private mutating func map(_ own: Int, _ first: String, _ depth: Int) throws(Broken) -> YAML {
        var (all, merges): ([String: YAML], [YAML]) = ([:], [])
        var name = first
        while true {
            let value = try value(own, isKey: true, depth + 1)
            if name == "<<" {
                merges.append(value)
            } else if case .list(let more) = value, case .list(var before)? = all[name] {
                // Twice the same key isn't allowed. But two profiles in one file are two lists, and
                // the first one shouldn't disappear without a word.
                copied += before.count + more.count
                guard copied <= Self.mostCopied else { throw Broken() }
                before += more
                all[name] = .list(before)
            } else { all[name] = value }
            guard next(), column >= own else { break }
            guard column == own, let another = try key() else { throw Broken() }
            name = another
        }
        return .map(try merged(all, merges))
    }

    /// `<<: *usual`: everything from there that isn't said here.
    private mutating func merged(_ mine: [String: YAML], _ merges: [YAML]) throws(Broken) -> [String: YAML] {
        var all = mine
        for merge in merges {
            var sources = [merge]
            if case .list(let several) = merge { sources = several }
            for source in sources {
                let more = source.map
                copied += more.count + 1
                guard copied <= Self.mostCopied else { throw Broken() }
                all.merge(more) { old, _ in old }
            }
        }
        return all
    }

    /// The key that stands here, and goes behind its colon. Nothing if it isn't one.
    private mutating func key() throws(Broken) -> String? {
        let old = (place, lineStart, indent)
        _ = properties()
        if here == 0x22 || here == 0x27 {
            // A long text over many lines isn't one. Reading it twice would only take time.
            var end = place + 1
            while bytes[end] != here, bytes[end] != 10, bytes[end] != 0 { end += bytes[end] == 0x5C && here == 0x22 && bytes[end + 1] != 0 ? 2 : 1 }
            guard bytes[end] == here else {
                (place, lineStart, indent) = old
                return nil
            }
            let name = try quoted()
            skipSpaces()
            if here == 0x3A, Self.isGap(after) {
                place += 1
                return name
            }
        } else if !Self.isFlow(here) {
            var end = place
            while bytes[end] != 10, bytes[end] != 0 {
                if bytes[end] == 0x3A, Self.isGap(bytes[end + 1]) {
                    let name = Self.trimmed(bytes[place..<end])
                    place = end + 1
                    return name
                }
                if bytes[end] == 0x23, end > place, Self.isSpace(bytes[end - 1]) { break }
                end += 1
            }
        }
        (place, lineStart, indent) = old
        return nil
    }

    /// `&name` and `!!kind` in front of something. The kind doesn't matter here.
    private mutating func properties() -> String? {
        var name: String?
        while here == 0x26 || here == 0x21 {
            let isName = here == 0x26
            let start = place + 1
            while !Self.isGap(here), !Self.isFlow(here) { place += 1 }
            if isName { name = String(decoding: bytes[start..<place], as: UTF8.self) }
            skipSpaces()
        }
        return name
    }

    private static func trimmed(_ piece: ArraySlice<UInt8>) -> String {
        var piece = piece
        while let last = piece.last, isSpace(last) { piece.removeLast() }
        return String(decoding: piece, as: UTF8.self)
    }

    // MARK: Text

    /// Something that isn't a list or a map over several lines.
    private mutating func inline(_ parent: Int, _ depth: Int) throws(Broken) -> YAML {
        let found: YAML
        switch here {
        case 0x22, 0x27: found = .text(try quoted())
        case 0x5B, 0x7B: found = try flow(depth)
        case 0x7C, 0x3E: return try lines(parent)
        case 0x2A:
            guard let known = alias() else { return try plain(parent) }
            found = known
        default: return try plain(parent)
        }
        try endLine()
        return found
    }

    /// What `*name` stands for. Nothing if nobody has this name: `*.lan` without quotes is a mistake
    /// people make, and then it is text.
    private mutating func alias() -> YAML? {
        var end = place + 1
        while !Self.isGap(bytes[end]), !Self.isFlow(bytes[end]) { end += 1 }
        guard let known = anchors[String(decoding: bytes[place + 1..<end], as: UTF8.self)] else { return nil }
        place = end
        return known
    }

    /// Up to the end of the line or a comment.
    private mutating func piece() -> String {
        let start = place
        while here != 10, here != 0, !(here == 0x23 && place > start && Self.isSpace(bytes[place - 1])) { place += 1 }
        return Self.trimmed(bytes[start..<place])
    }

    /// Text without quotes. It goes on in lines that are indented further.
    private mutating func plain(_ parent: Int) throws(Broken) -> YAML {
        var text = piece()
        while here == 10 {
            let old = (place, lineStart, indent)
            var breaks = 0
            while here == 10 {
                place += 1
                breaks += 1
                beginLine()
            }
            guard here != 0, here != 0x23, indent > parent, !isMarker else {
                (place, lineStart, indent) = old
                break
            }
            // Then this line belongs to something else, and is indented wrongly.
            guard try key() == nil else { throw Broken() }
            text += breaks == 1 ? " " : String(repeating: "\n", count: breaks - 1)
            text += piece()
        }
        return Self.meaning(text)
    }

    private static func meaning(_ text: String) -> YAML { ["", "~", "null", "Null", "NULL"].contains(text) ? .nothing : .text(text) }

    /// Behind `|` every line stays one, and behind `>` they become one.
    private mutating func lines(_ parent: Int) throws(Broken) -> YAML {
        let isFolded = here == 0x3E
        place += 1
        var (width, end): (Int?, UInt8) = (nil, 0)
        while !Self.isGap(here) {
            if here == 0x2B || here == 0x2D { end = here } else if (0x31...0x39).contains(here) { width = max(parent, 0) + Int(here - 0x30) } else { throw Broken() }
            place += 1
        }
        try endLine()
        skipLine()
        var text: [UInt8] = []
        /// Empty lines, and the end of the line before them.
        var breaks = 0
        var wasDeeper = false
        while here == 10 {
            let before = place
            place += 1
            let start = place
            beginLine()
            if here == 10 || here == 0 {
                if here == 10 { breaks += 1 }
                continue
            }
            let wanted = width ?? indent
            guard indent >= wanted, wanted > parent else {
                // The next step has to see this line from its beginning.
                place = before
                break
            }
            width = wanted
            // What is indented further than the first line belongs to the text.
            place = start
            for _ in 0..<wanted where Self.isSpace(here) && place < lineStart { place += 1 }
            let isDeeper = isFolded && Self.isSpace(here)
            if text.isEmpty {
                text.append(contentsOf: repeatElement(10, count: breaks))
            } else if isFolded, !isDeeper, !wasDeeper {
                text.append(contentsOf: breaks == 0 ? [0x20] : [UInt8](repeating: 10, count: breaks))
            } else {
                text.append(contentsOf: repeatElement(10, count: breaks + 1))
            }
            (breaks, wasDeeper) = (0, isDeeper)
            let from = place
            skipLine()
            text.append(contentsOf: bytes[from..<place])
        }
        if !text.isEmpty, end != 0x2D, here != 0 || breaks > 0 || bytes[place - 1] == 10 { text.append(contentsOf: repeatElement(10, count: end == 0x2B ? breaks + 1 : 1)) }
        return .text(String(decoding: text, as: UTF8.self))
    }

    private mutating func quoted() throws(Broken) -> String {
        let quote = here
        var text: [UInt8] = []
        place += 1
        while true {
            switch here {
            case 0: throw Broken()
            case quote:
                place += 1
                // Two of them are one that belongs to the text.
                guard quote == 0x27, here == 0x27 else { return String(decoding: text, as: UTF8.self) }
                text.append(quote)
                place += 1
            case 10:
                while let last = text.last, Self.isSpace(last) { text.removeLast() }
                var breaks = 0
                while here == 10 {
                    place += 1
                    breaks += 1
                    beginLine()
                }
                text.append(contentsOf: breaks == 1 ? [0x20] : [UInt8](repeating: 10, count: breaks - 1))
            case 0x5C where quote == 0x22:
                place += 1
                try escaped(&text)
            default:
                text.append(here)
                place += 1
            }
        }
    }

    /// Behind a backslash.
    private mutating func escaped(_ text: inout [UInt8]) throws(Broken) {
        let sign = here
        guard sign != 0 else { throw Broken() }
        place += 1
        switch sign {
        case 10: beginLine()
        case UInt8(ascii: "n"): text.append(10)
        case UInt8(ascii: "t"), 0x09: text.append(9)
        case UInt8(ascii: "r"): text.append(13)
        case UInt8(ascii: "a"): text.append(7)
        case UInt8(ascii: "b"): text.append(8)
        case UInt8(ascii: "v"): text.append(11)
        case UInt8(ascii: "f"): text.append(12)
        case UInt8(ascii: "e"): text.append(27)
        case UInt8(ascii: "0"): text.append(0)
        case UInt8(ascii: "_"): text.append(contentsOf: "\u{A0}".utf8)
        case UInt8(ascii: "N"): text.append(contentsOf: "\u{85}".utf8)
        case UInt8(ascii: "L"): text.append(contentsOf: "\u{2028}".utf8)
        case UInt8(ascii: "P"): text.append(contentsOf: "\u{2029}".utf8)
        case UInt8(ascii: "x"): append(try number(2), &text)
        case UInt8(ascii: "U"): append(try number(8), &text)
        case UInt8(ascii: "u"):
            var code = try number(4)
            // JSON writes a flag or an emoji as pairs.
            if (0xD800...0xDBFF).contains(code), here == 0x5C, after == UInt8(ascii: "u") {
                let old = place
                place += 2
                let second = try number(4)
                if (0xDC00...0xDFFF).contains(second) { code = 0x10000 + (code - 0xD800) << 10 + (second - 0xDC00) } else { place = old }
            }
            append(code, &text)
        default: text.append(sign)
        }
    }

    private func append(_ code: UInt32, _ text: inout [UInt8]) { text.append(contentsOf: String(Unicode.Scalar(code) ?? "\u{FFFD}").utf8) }

    private mutating func number(_ digits: Int) throws(Broken) -> UInt32 {
        var value: UInt32 = 0
        for _ in 0..<digits {
            guard here < 0x80, let digit = Character(Unicode.Scalar(here)).hexDigitValue else { throw Broken() }
            value = value << 4 | UInt32(digit)
            place += 1
        }
        return value
    }

    // MARK: In brackets

    /// Spaces, ends of lines and comments.
    private mutating func skipGap() throws(Broken) {
        while Self.isGap(here) || here == 0x23 {
            // Nobody closed the bracket.
            if here == 0 { throw Broken() }
            if here == 0x23 { skipLine() } else if here == 10 {
                place += 1
                beginLine()
            } else { place += 1 }
        }
    }

    /// `[a, b]` or `{a: b}`, over as many lines as it likes.
    private mutating func flow(_ depth: Int) throws(Broken) -> YAML {
        guard depth < Self.deepest else { throw Broken() }
        let isMap = here == 0x7B
        let end: UInt8 = isMap ? 0x7D : 0x5D
        var (all, map, merges): ([YAML], [String: YAML], [YAML]) = ([], [:], [])
        place += 1
        while true {
            try skipGap()
            if here == end { break }
            let first = try item(depth)
            try skipGap()
            if here == 0x3A || isMap {
                var second = YAML.nothing
                if here == 0x3A {
                    place += 1
                    try skipGap()
                    if here != 0x2C, here != end { second = try item(depth) }
                }
                let name: String
                switch first {
                case .text(let text): name = text
                case .nothing: name = ""
                case .list, .map: throw Broken()
                }
                if !isMap { all.append(.map([name: second])) } else if name == "<<" { merges.append(second) } else { map[name] = second }
                try skipGap()
            } else {
                all.append(first)
            }
            if here == 0x2C { place += 1 } else if here != end { throw Broken() }
        }
        place += 1
        return isMap ? .map(try merged(map, merges)) : .list(all)
    }

    private mutating func item(_ depth: Int) throws(Broken) -> YAML {
        let name = properties()
        try skipGap()
        switch here {
        case 0x22, 0x27: return keep(.text(try quoted()), name)
        case 0x5B, 0x7B: return keep(try flow(depth + 1), name)
        case 0x2A: if let known = alias() { return keep(known, name) }
        default: break
        }
        var text = ""
        while true {
            let start = place
            while here != 10, here != 0, !Self.isFlow(here), !(here == 0x3A && (Self.isGap(after) || Self.isFlow(after))),
                !(here == 0x23 && place > start && Self.isSpace(bytes[place - 1]))
            { place += 1 }
            text += Self.trimmed(bytes[start..<place])
            guard here == 10 else { break }
            try skipGap()
            guard !Self.isFlow(here), here != 0x3A else { break }
            text += " "
        }
        return keep(Self.meaning(text), name)
    }
}
