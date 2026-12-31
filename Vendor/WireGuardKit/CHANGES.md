# What was changed in WireGuardKit

Taken from [WireGuard/wireguard-apple](https://github.com/WireGuard/wireguard-apple) at commit
`2fec12a6e1f6e3460b6ee483aa00ad29cddadab1` (15 February 2023), MIT licence, see `COPYING`.

| File | Change |
|---|---|
| `WireGuardAdapter.swift` | Takes a `TunnelSetup` with ready network settings. Can run the loopback without WireGuard, and keeps it running while the phone is offline. Hands network settings to iOS again only when they changed. Statistics instead of the whole configuration, which holds the private key. Waits for iOS with a semaphore, because the old way could miss the answer. Errors are handed on instead of `fatalError()`. |
| `PacketTunnelSettingsGenerator.swift` | Only makes the text for wireguard-go. Routes and addresses come from `NetworkPlan` in LoopwayCore. |
| `wireguard.h` | The functions of Loopway's bridge. |
| `api-apple.go` | Moved to `Tunnel/`. Puts the loopback in front of WireGuard, runs it alone, and gives statistics. Locks around everything Swift can call from several threads. Limits Go's memory. |
| `WireGuardKitC.h` | Includes `sys/types.h`, which Xcode 27 asks for. |
| `Package.swift` | iOS only. |
| everything else | Unchanged. |

wireguard-go itself is not changed. Its version is in `Tunnel/go.mod`.
