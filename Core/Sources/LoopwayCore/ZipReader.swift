import Foundation

/// Reads the files of a zip into memory. Nothing is ever written to disk, so a path like
/// `../../somewhere` can do no harm.
public struct ZipReader {
    public enum Problem: Error, Equatable { case notAZip, damaged, locked, tooLarge }

    public struct Limits: Sendable {
        public var archive = 32 << 20
        public var entries = 5000
        public var file = 64 << 10
        public var total = 16 << 20
        public init() {}
    }

    public struct Entry: Equatable, Sendable {
        /// Only the last part of the path.
        public var name: String
        public var data: Data
        /// The rest of the path. It may say where a server is, like `Canada/1.conf`.
        public var folder = ""
    }

    /// The files whose name `isWanted`. One damaged file ends it: half an import would look
    /// like a whole one.
    public static func read(_ archive: Data, limits: Limits = Limits(), isWanted: (String) -> Bool) throws -> [Entry] {
        guard archive.count <= limits.archive else { throw Problem.tooLarge }
        let bytes = [UInt8](archive)
        guard let end = endRecord(bytes) else { throw Problem.notAZip }
        let count = number16(bytes, end + 10)
        var place = number32(bytes, end + 16)
        // These values mean "look in the zip64 part", which only files over 4 GB need.
        guard count != 0xFFFF, place != 0xFFFF_FFFF else { throw Problem.tooLarge }
        guard count <= limits.entries else { throw Problem.tooLarge }

        var entries: [Entry] = []
        var total = 0
        for _ in 0..<count {
            guard place + 46 <= end, number32(bytes, place) == 0x0201_4B50 else { throw Problem.damaged }
            let flags = number16(bytes, place + 8)
            let method = number16(bytes, place + 10)
            let check = number32(bytes, place + 16)
            let packed = number32(bytes, place + 20)
            let size = number32(bytes, place + 24)
            let nameLength = number16(bytes, place + 28)
            let more = number16(bytes, place + 30) + number16(bytes, place + 32)
            let start = number32(bytes, place + 42)
            let nameEnd = place + 46 + nameLength
            guard nameEnd + more <= end else { throw Problem.damaged }
            let path = text(bytes[place + 46..<nameEnd])
            place = nameEnd + more

            let parts = path.split(whereSeparator: { $0 == "/" || $0 == "\\" })
            guard !path.hasSuffix("/"), !path.hasPrefix("__MACOSX/"), let name = parts.last.map(String.init),
                !name.hasPrefix("."), isWanted(name)
            else { continue }
            guard flags & 1 == 0 else { throw Problem.locked }
            guard size <= limits.file, packed <= limits.archive else { throw Problem.tooLarge }

            guard start + 30 <= bytes.count, number32(bytes, start) == 0x0403_4B50 else { throw Problem.damaged }
            let content = start + 30 + number16(bytes, start + 26) + number16(bytes, start + 28)
            guard content + packed <= bytes.count else { throw Problem.damaged }
            let raw = Array(bytes[content..<content + packed])
            let data: [UInt8]
            switch method {
            case 0: data = raw
            case 8:
                do { data = try Inflate.unpack(raw, limit: limits.file) } catch Inflate.Problem.tooLarge {
                    throw Problem.tooLarge
                } catch { throw Problem.damaged }
            default: throw Problem.damaged
            }
            guard data.count == size, crc32(data) == UInt32(check) else { throw Problem.damaged }
            total += data.count
            guard total <= limits.total else { throw Problem.tooLarge }
            entries.append(Entry(name: name, data: Data(data), folder: parts.dropLast().joined(separator: "/")))
        }
        return entries
    }

    /// Names are UTF-8 today. Windows still writes `Montréal` as DOS did, with one byte for each letter.
    private static func text(_ name: ArraySlice<UInt8>) -> String {
        String(bytes: name, encoding: .utf8) ?? String(name.map { $0 < 128 ? Character(Unicode.Scalar($0)) : dosLetters[Int($0) - 128] })
    }

    /// The upper half of code page 850. Of 437, the American one, it has all letters of Western Europe at the same places.
    private static let dosLetters = Array(
        "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜø£Ø×ƒáíóúñÑªº¿®¬½¼¡«»░▒▓│┤ÁÂÀ©╣║╗╝¢¥┐"
            + "└┴┬├─┼ãÃ╚╔╩╦╠═╬¤ðÐÊËÈıÍÎÏ┘┌█▄¦Ì▀ÓßÔÒõÕµþÞÚÛÙýÝ¯´\u{AD}±‗¾¶§÷¸°¨·¹³²■\u{A0}")

    public static func looksLikeZip(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B]) }

    /// It is the last thing in the file, with a comment of up to 65535 bytes behind it.
    private static func endRecord(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        let last = bytes.count - 22
        for place in stride(from: last, through: max(0, last - 0xFFFF), by: -1)
        where bytes[place] == 0x50 && number32(bytes, place) == 0x0605_4B50 {
            if place + 22 + number16(bytes, place + 20) == bytes.count { return place }
        }
        return nil
    }

    private static func number16(_ bytes: [UInt8], _ place: Int) -> Int {
        Int(bytes[place]) | Int(bytes[place + 1]) << 8
    }

    private static func number32(_ bytes: [UInt8], _ place: Int) -> Int {
        number16(bytes, place) | number16(bytes, place + 2) << 16
    }

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    private static let crcTable: [UInt32] = (0..<256).map { start in
        (0..<8).reduce(UInt32(start)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
    }
}
