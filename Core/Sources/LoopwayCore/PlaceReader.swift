import Foundation

/// Finds out where a server is from what it is called. Providers write that in many ways.
public enum PlaceReader {
    /// `ca-mtr`, `ca-xxx` if only the country can be told, or nothing.
    public static func place(in name: String, host: String = "") -> String? {
        ConfReader.serverName(in: name).map { String($0.prefix(6)) }
    }

    /// For a server without a name like `ca-mtr-wg-301`: the same for the same server every time,
    /// so that choices and favourites survive another import.
    public static func id(name: String, publicKey: String, host: String, port: UInt16) -> String {
        let clean = name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        return String(String(clean).split(separator: "-").joined(separator: "-").prefix(60))
    }
}
