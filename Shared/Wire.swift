import Foundation
import LoopwayCore

/// How the app and the extension write things to each other. 524 servers are about 80 KB as
/// text, and iOS doesn't like large start options, so they are packed.
enum Wire {
    static func pack(_ value: some Encodable) throws -> Data {
        try (JSONEncoder().encode(value) as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        try JSONDecoder().decode(type, from: (data as NSData).decompressed(using: .lzfse) as Data)
    }
}
