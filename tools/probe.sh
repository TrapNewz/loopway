#!/bin/bash
# Runs the app's own measuring code on a Mac, against one Mullvad server in a few cities, to
# see whether they answer pings: tools/probe.sh
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
folder="$root/build/probe"
mkdir -p "$folder/Sources/probe"
cat > "$folder/Package.swift" << 'SWIFT'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "probe", platforms: [.macOS(.v15)], dependencies: [.package(path: "../../Core")], targets: [
    .executableTarget(name: "probe", dependencies: [.product(name: "LoopwayCore", package: "Core")]),
])
SWIFT
cp "$root/Shared/Probe.swift" "$root/Shared/HostNames.swift" "$folder/Sources/probe/"
cat > "$folder/Sources/probe/main.swift" << 'SWIFT'
import Foundation
import LoopwayCore

struct Relay: Decodable { var hostname: String; var ipv4_addr_in: String; var active: Bool }
let (data, _) = try await URLSession.shared.data(from: URL(string: ServerList.address)!)
let relays = try JSONDecoder().decode([Relay].self, from: data).filter(\.active)
print("Server list: \(ServerList.read(data)?.count ?? 0) servers understood")
let targets = ["ca-mtr", "ca-van", "us-nyc", "us-lax", "de-fra"].compactMap { city in
    relays.first { $0.hostname.hasPrefix(city) }.map { Probe.Target(city: city, host: $0.ipv4_addr_in) }
}
let start = Date.now
let result = await Probe.measure(targets, over: nil)
print("Measured \(result.count) of \(targets.count) in \(String(format: "%.1f", Date.now.timeIntervalSince(start))) s")
for (city, time) in result.sorted(by: { $0.value < $1.value }) { print(city, String(format: "%.1f ms", time)) }
SWIFT
swift run --package-path "$folder" -q probe
host=$(curl -s https://api.mullvad.net/www/relays/wireguard/ | python3 -c 'import json, sys; print(next(r["ipv4_addr_in"] for r in json.load(sys.stdin) if r["active"] and r["hostname"].startswith("us-lax")))')
echo "The system's own ping:"
ping -c 3 "$host" || true
echo "TCP to port 443:"
nc -z -G 3 "$host" 443 && echo "accepted" || echo "refused or no answer"
