# What was changed in WireGuardKit

Taken from [WireGuard/wireguard-apple](https://github.com/WireGuard/wireguard-apple) at commit
`2fec12a6e1f6e3460b6ee483aa00ad29cddadab1` (15 February 2023), MIT licence, see `COPYING`.

| File | Change |
|---|---|
| `WireGuardAdapter.swift` | Takes a `TunnelSetup` with ready network settings. Can run the loopback and lookups without WireGuard, or carry packets to someone else who does the VPN, and keeps it running while the phone is offline. Hands network settings to iOS again only when they changed, and leaves WireGuard alone when only they or the loopback changed. Another server while offline waits for the network. Starts again what ended by itself. Statistics instead of the whole configuration, which holds the private key. Waits for iOS with a semaphore, because the old way could miss the answer. Errors are handed on instead of `fatalError()`. No addresses of servers in the log. |
| `PacketTunnelSettingsGenerator.swift` | Only makes the text for wireguard-go. Routes and addresses come from `NetworkPlan` in LoopwayCore. A new server keeps its address when it can't be translated for the network at hand. An address alone never brings a server back that is gone. |
| `wireguard.h` | The functions of Loopway's bridge. |
| `api-apple.go` | Moved to `Tunnel/`, where `tunnel.go` holds what can be tested without a phone. Puts the loopback in front of WireGuard, runs it alone or with a DNS of the phone's own, and gives statistics. Locks around everything Swift can call from several threads. A new server gets a new port, so that the old one isn't heard anymore, and the old one goes before the key changes. Down and up of the interface don't reach WireGuard. No statistics from something that has ended. Limits Go's memory. |
| `WireGuardKitC.h` | Includes `sys/types.h`, which Xcode 27 asks for. |
| `Package.swift` | iOS only. |
| everything else | Unchanged. |

wireguard-go itself is not changed. Its version is in `Tunnel/go.mod`.
