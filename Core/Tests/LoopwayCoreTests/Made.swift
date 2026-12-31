import Foundation

@testable import LoopwayCore

/// Everything here is made up. The keys are only a letter repeated.
enum Made {
    static func key(_ letter: Character) -> String {
        Data(repeating: letter.asciiValue!, count: 32).base64EncodedString()
    }

    static func conf(key secret: Character = "p", server: Character = "s", endpoint: String = "192.0.2.1:51820") -> String {
        """
        [Interface]
        # Device: Made Up
        PrivateKey = \(key(secret))
        Address = 10.99.1.2/32,fc00:bbbb:bbbb:bb01::1:2/128
        DNS = 10.64.0.1

        [Peer]
        PublicKey = \(key(server))
        AllowedIPs = 0.0.0.0/0,::0/0
        Endpoint = \(endpoint)
        """
    }

    static func server(_ id: String) -> Server {
        Server(id: id, publicKey: key("s"), host: "192.0.2.1", port: 51820)
    }

    static func servers(_ cities: String..., each: Int = 3) -> [Server] {
        cities.flatMap { city in (1...each).map { server("\(city)-wg-00\($0)") } }
    }

    /// A zip like other programs make them, stored without packing unless `packed` is given.
    static func zip(_ files: [(String, Data)], packed: [String: [UInt8]] = [:], flags: UInt16 = 0) -> Data {
        var (body, directory) = ([UInt8](), [UInt8]())
        let two = { (n: Int) in [UInt8(n & 0xFF), UInt8(n >> 8 & 0xFF)] }
        let four = { (n: Int) in two(n & 0xFFFF) + two(n >> 16) }
        for (name, data) in files {
            let raw = packed[name] ?? [UInt8](data)
            let method = packed[name] == nil ? 0 : 8
            let about = two(Int(flags)) + two(method) + four(0) + four(Int(ZipReader.crc32([UInt8](data))))
                + four(raw.count) + four(data.count) + two(name.utf8.count) + two(0)
            directory += four(0x0201_4B50) + two(20) + two(20) + about + two(0) + two(0) + two(0) + four(0) + four(body.count) + Array(name.utf8)
            body += four(0x0403_4B50) + two(20) + about + Array(name.utf8) + raw
        }
        let end = four(0x0605_4B50) + two(0) + two(0) + two(files.count) + two(files.count) + four(directory.count) + four(body.count) + two(0)
        return Data(body + directory + end)
    }
}

/// Random numbers that are the same every time, so that a failure can be repeated.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ state >> 29
    }
}
