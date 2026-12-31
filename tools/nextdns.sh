#!/bin/bash
# Runs the app's own NextDNS code on a Mac against the real test.nextdns.io: tools/nextdns.sh
# It needs no account. A Mac that doesn't use NextDNS has to hear exactly that, not "couldn't check".
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
folder="$root/build/nextdns"
mkdir -p "$folder/Sources/nextdns"
cat > "$folder/Package.swift" << 'SWIFT'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "nextdns", platforms: [.macOS(.v15)], dependencies: [.package(path: "../../Core")], targets: [
    .executableTarget(name: "nextdns", dependencies: [.product(name: "LoopwayCore", package: "Core")]),
])
SWIFT
cp "$root/App/Sources/Model/NextDNSClient.swift" "$folder/Sources/nextdns/"
cat > "$folder/Sources/nextdns/main.swift" << 'SWIFT'
import Foundation
import LoopwayCore

func show(_ what: String, _ data: Data, _ status: Int) -> NextDNS.Usage {
    let usage = NextDNS.usage(data, profile: "abc123", known: [])
    print("\(what): HTTP \(status), \(data.count) bytes, starts with \(String(decoding: data.prefix(24), as: UTF8.self).debugDescription), means \(usage)")
    return usage
}

// How 0.2.0 asked: with the name iOS gives every app.
let (page, response) = try await URLSession(configuration: .ephemeral).data(from: NextDNS.testURL)
_ = show("Without a name", page, (response as? HTTPURLResponse)?.statusCode ?? 0)

guard case .success(let answer) = await NextDNSClient.ask(NextDNS.testURL, key: nil) else { fatalError("no answer") }
let usage = show("As the app asks", answer.data, answer.status)
switch usage {
case .inactive, .active, .otherProfile: print("NextDNS answers the app.")
default: exit(1)
}
SWIFT
cd "$folder"
swift run -q nextdns
