import Foundation

/// Unpacks "deflate", what zip files use. Written for files nobody checked: it never reads
/// or writes past an end, and stops at `limit` bytes.
struct Inflate {
    enum Problem: Error { case damaged, tooLarge }

    private let input: [UInt8]
    private let limit: Int
    private var place = 0
    private var bits: UInt32 = 0
    private var bitCount = 0
    private var output: [UInt8] = []

    static func unpack(_ input: [UInt8], limit: Int) throws -> [UInt8] {
        var unpacker = Inflate(input: input, limit: limit)
        return try unpacker.run()
    }

    private init(input: [UInt8], limit: Int) {
        self.input = input
        self.limit = limit
    }

    private mutating func run() throws -> [UInt8] {
        var isLast = false
        while !isLast {
            isLast = try take(1) == 1
            switch try take(2) {
            case 0: try copyStored()
            case 1: try unpackBlock(lengths: Self.fixedLengths, distances: Self.fixedDistances)
            case 2:
                let (lengths, distances) = try readTables()
                try unpackBlock(lengths: lengths, distances: distances)
            default: throw Problem.damaged
            }
        }
        return output
    }

    private mutating func take(_ count: Int) throws -> Int {
        while bitCount < count {
            guard place < input.count else { throw Problem.damaged }
            bits |= UInt32(input[place]) << UInt32(bitCount)
            place += 1
            bitCount += 8
        }
        let value = bits & ((1 << UInt32(count)) - 1)
        bits >>= UInt32(count)
        bitCount -= count
        return Int(value)
    }

    private mutating func write(_ byte: UInt8) throws {
        guard output.count < limit else { throw Problem.tooLarge }
        output.append(byte)
    }

    private mutating func copyStored() throws {
        // Starts at the next whole byte.
        bits = 0
        bitCount = 0
        guard place + 4 <= input.count else { throw Problem.damaged }
        let length = Int(input[place]) | Int(input[place + 1]) << 8
        let check = Int(input[place + 2]) | Int(input[place + 3]) << 8
        place += 4
        guard length == ~check & 0xFFFF, place + length <= input.count else { throw Problem.damaged }
        guard output.count + length <= limit else { throw Problem.tooLarge }
        output.append(contentsOf: input[place..<place + length])
        place += length
    }

    // MARK: Huffman codes

    private struct Table {
        /// How many codes there are of each length, and their symbols in order.
        var counts = [Int](repeating: 0, count: 16)
        var symbols: [Int]

        init(_ lengths: [Int]) throws {
            for length in lengths { counts[length] += 1 }
            counts[0] = 0
            // More codes than fit would make decoding ambiguous.
            var free = 1
            for length in 1...15 {
                free = free * 2 - counts[length]
                if free < 0 { throw Problem.damaged }
            }
            var starts = [Int](repeating: 0, count: 17)
            for length in 1...15 { starts[length + 1] = starts[length] + counts[length] }
            symbols = [Int](repeating: 0, count: counts.reduce(0, +))
            for (symbol, length) in lengths.enumerated() where length > 0 {
                symbols[starts[length]] = symbol
                starts[length] += 1
            }
        }
    }

    private mutating func symbol(_ table: Table) throws -> Int {
        var (code, first, index) = (0, 0, 0)
        for length in 1...15 {
            code |= try take(1)
            let count = table.counts[length]
            if code - first < count { return table.symbols[index + code - first] }
            index += count
            first = (first + count) << 1
            code <<= 1
        }
        throw Problem.damaged
    }

    private mutating func unpackBlock(lengths: Table, distances: Table) throws {
        while true {
            let symbol = try symbol(lengths)
            if symbol < 256 {
                try write(UInt8(symbol))
                continue
            }
            if symbol == 256 { return }
            guard symbol - 257 < Self.lengthBase.count else { throw Problem.damaged }
            let length = Self.lengthBase[symbol - 257] + (try take(Self.lengthExtra[symbol - 257]))
            let far = try self.symbol(distances)
            guard far < Self.distanceBase.count else { throw Problem.damaged }
            let distance = Self.distanceBase[far] + (try take(Self.distanceExtra[far]))
            guard distance <= output.count else { throw Problem.damaged }
            for _ in 0..<length { try write(output[output.count - distance]) }
        }
    }

    private mutating func readTables() throws -> (Table, Table) {
        let lengthCount = try take(5) + 257
        let distanceCount = try take(5) + 1
        let codeCount = try take(4) + 4
        guard lengthCount <= 286, distanceCount <= 30 else { throw Problem.damaged }
        var codes = [Int](repeating: 0, count: 19)
        for i in 0..<codeCount { codes[Self.codeOrder[i]] = try take(3) }
        let table = try Table(codes)
        var all: [Int] = []
        while all.count < lengthCount + distanceCount {
            let symbol = try symbol(table)
            switch symbol {
            case 0...15: all.append(symbol)
            case 16:
                guard let last = all.last else { throw Problem.damaged }
                all += [Int](repeating: last, count: 3 + (try take(2)))
            case 17: all += [Int](repeating: 0, count: 3 + (try take(3)))
            default: all += [Int](repeating: 0, count: 11 + (try take(7)))
            }
        }
        guard all.count == lengthCount + distanceCount, all[256] > 0 else { throw Problem.damaged }
        return (try Table(Array(all[..<lengthCount])), try Table(Array(all[lengthCount...])))
    }

    private static let codeOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    private static let lengthBase = [
        3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258,
    ]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBase = [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
        8193, 12289, 16385, 24577,
    ]
    private static let distanceExtra = [
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
    ]
    // Both are known to be right.
    private static let fixedLengths = try! Table(
        [Int](repeating: 8, count: 144) + [Int](repeating: 9, count: 112) + [Int](repeating: 7, count: 24)
            + [Int](repeating: 8, count: 8))
    private static let fixedDistances = try! Table([Int](repeating: 5, count: 30))
}
