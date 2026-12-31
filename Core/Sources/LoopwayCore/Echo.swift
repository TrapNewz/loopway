import Foundation

/// A ping as bytes. The socket that sends it is in Shared/Probe.swift.
public enum Echo {
    /// For IPv6 the system works out the sum, because the addresses belong to it.
    public static func request(identifier: UInt16, sequence: UInt16, isIPv6: Bool = false) -> [UInt8] {
        var bytes: [UInt8] = [isIPv6 ? 128 : 8, 0, 0, 0] + [identifier, sequence].flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
        bytes += Array("loopway-loopway-".utf8)
        if isIPv6 { return bytes }
        let sum = checksum(bytes)
        (bytes[2], bytes[3]) = (UInt8(sum >> 8), UInt8(sum & 0xFF))
        return bytes
    }

    /// The sequence number of an answer to one of our pings. iOS puts the IP header in
    /// front of what it hands over, but not for IPv6.
    public static func answer(_ bytes: [UInt8], identifier: UInt16, isIPv6: Bool = false) -> UInt16? {
        var start = 0
        if !isIPv6, let first = bytes.first, first >> 4 == 4 { start = Int(first & 0x0F) * 4 }
        guard bytes.count >= start + 8, bytes[start] == (isIPv6 ? 129 : 0), bytes[start + 1] == 0 else { return nil }
        let number = { (place: Int) in UInt16(bytes[start + place]) << 8 | UInt16(bytes[start + place + 1]) }
        return number(4) == identifier ? number(6) : nil
    }

    static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        for place in stride(from: 0, to: bytes.count, by: 2) {
            sum += UInt32(bytes[place]) << 8 | (place + 1 < bytes.count ? UInt32(bytes[place + 1]) : 0)
        }
        while sum > 0xFFFF { sum = sum >> 16 + sum & 0xFFFF }
        return ~UInt16(sum)
    }

    /// The middle one, so that a single slow answer doesn't count.
    public static func typical(_ times: [Double]) -> Double? {
        let sorted = times.sorted()
        return sorted.isEmpty ? nil : sorted[(sorted.count - 1) / 2]
    }
}
