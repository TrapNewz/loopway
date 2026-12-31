# How Loopway works

```mermaid
flowchart LR
  subgraph app[App]
    ui[Screens] --> model[AppModel]
    model --> keys[(Keychain)]
  end
  subgraph ext[VPN extension]
    engine[Engine] --> adapter[WireGuardKit]
    adapter --> go[wireguard-go + loopback]
    engine --> copy[(own Keychain)]
  end
  model -- start options, messages --> engine
  go <--> tun[iOS tunnel]
  go <--> net[VPN server]
```

| Folder | What |
|---|---|
| `Core/` | Everything that can be decided without a phone: reading files, choosing servers, when to switch, routes, settings. Tested on Linux. |
| `Tunnel/` | Go: the bridge to wireguard-go, the loopback in `loopback/`, and the DNS without a VPN in `dns/`. |
| `Vendor/WireGuardKit/` | WireGuard's Swift code with a few [changes](../Vendor/WireGuardKit/CHANGES.md). |
| `Extension/` | What iOS runs as the VPN. `Engine` connects the decisions of `Core` with the tunnel. |
| `App/` | The screens. |
| `Shared/` | Keychain, measuring, and how the two talk. Compiled into both. |

## The loopback

A sideloading tool wants to talk to its own iPhone as if it were a computer. It connects to `10.7.0.1`. That address has to come back to the phone, with the sender and the receiver swapped:

```
app       → 10.66.1.2 : 50000 → 10.7.0.1 : 62078     iOS puts it into the tunnel
loopback  → 10.7.0.1  : 50000 → 10.66.1.2 : 62078    swapped, straight back to iOS
service   → 10.66.1.2 : 62078 → 10.7.0.1 : 50000     the answer goes into the tunnel
loopback  → 10.7.0.1  : 62078 → 10.66.1.2 : 50000    swapped again, the app has its answer
```

WireGuardKit gives the tunnel's file descriptor to Go, so Swift never sees packets. That's why this sits in Go: `loopback.Device` wraps the `tun.Device` before wireguard-go gets it.

- **`Read`** looks at each packet. IPv4 for `10.7.0.1`: swap the addresses, write it back, and don't hand it on. Everything else passes unchanged. If a whole batch was for the loopback, it reads again, because wireguard-go expects at least one packet.
- **Checksums** stay right. They are sums over both addresses, and a sum doesn't change when two parts trade places.
- **`Write`** throws away packets from the VPN that claim to come from `10.7.0.1`.
- **A lock** keeps the loopback's writes and WireGuard's apart.
- A failed write loses that one packet. TCP repeats it. The VPN goes on.

**Loopback only** uses the same wrapper with `loopback.Pump` instead of WireGuard. The only route is `10.7.0.1/32` and there is no DNS, so nothing else enters the tunnel. When the phone goes offline in the VPN mode, WireGuard stops and the pump takes over until the network is back.

## The way of a start

1. The app packs key, servers, settings and its newest measurements, and passes them as start options. No App Group and no shared Keychain, because signing the app again can break both.
2. The extension keeps a copy in its own Keychain. When iOS starts it later without the app, it uses that.
3. `Selection` picks up to eight near cities: by the phone's place if the user allowed it, otherwise by time zone. The app finds the place, because an extension can't ask iOS. The extension measures them if the app didn't, and builds a queue of servers.
4. The first one gets 12 seconds for its handshake. Then it's the next one's turn.

iOS says "connected" as soon as the extension runs. The app shows "Connected" only after a real handshake.

The app asks the extension over a line of its own: a port on `127.0.0.1`, on which the extension listens. iOS has a way for this too (`sendProviderMessage`), but on an iPhone where the signing profile didn't fit the IDs of app and extension it handed back an empty answer, although the loopback ran. That way is only the second choice now. Every app on the phone can reach the port, so each question and answer is encrypted with a secret that the app makes once and hands over with the start options. An answer fits only its question, and old questions are refused.

If the extension still doesn't answer, the app writes the reason into the live log and tries both halves itself: it calls itself at `10.7.0.1`, and it asks the DNS server inside the tunnel. Neither needs the extension's word.

## Choosing and changing

- **Measuring:** three pings each, four cities at a time, the middle value counts. The sockets are bound to Wi-Fi or mobile data, so they don't go through the tunnel. If ping gets no answer, the time a TCP connection to port 443 takes.
- **In a city:** servers that are online first, then the highest speed, where a provider publishes a list of its servers, then spread at random by a number each installation makes once.
- **Changing the city** breaks open connections. So `SwitchRule` wants at least 15 ms *and* 25 % less, three rounds in a row for the same city, 10 minutes after the last change, and 60 ms less while a lot is being loaded.
- **A city where nobody answers:** before another one is tried, all are measured again. If nobody answers at all, it is the network, and the same city gets two more rounds. A city that was really silent counts again after 10 minutes, one that answered pings but let nobody in after an hour.
- **A dead server:** `HealthRule` looks for data that gets no answer for 25 seconds, or keys older than 190 seconds. A quiet tunnel is not a dead one, because servers don't answer keepalives.
- **In the beginning:** for 3 minutes after connecting, little is open yet, so one quicker change is allowed: 8 ms and 15 % less, twice in a row.
- **When the user asks again:** a new place, new numbers, and another city as soon as it is 5 ms quicker (`RefreshRule`).
- **One change at a time:** `Engine.settle` hands the newest wish to WireGuardKit when the change before is finished. Settings that are changed within half a second go together.
- Rounds: 5 seconds after a change of network, then every 10 minutes, or every 40 seconds while a change looks likely.

While the extension looks for another server, its routes stay. Traffic waits instead of going around the VPN.

## Routes

| Mode | Into the tunnel | Around it |
|---|---|---|
| VPN and loopback | everything, plus `10.7.0.1/32` and the DNS servers | home networks, if allowed |
| VPN only | everything, plus the DNS servers | home networks, if allowed |
| DNS only | `10.7.0.53/32`, and `10.7.0.1/32` with the loopback | everything else |
| Loopback only | `10.7.0.1/32` | everything else |

`10.7.0.1` and the DNS of many VPNs lie in ranges that count as home networks. They have their own routes, and the most exact route wins.

## DNS

Without the override, the DNS of the VPN file or its filters answer. With it, `NetworkPlan` takes the chosen server: plain, over HTTPS or over TLS. iOS does the encryption (`NEDNSOverHTTPSSettings`, `NEDNSOverTLSSettings`), and all its addresses have routes into the tunnel. A VPN provider can redirect plain lookups, but not encrypted ones. Before the first encrypted lookup iOS asks the same addresses for the server's name in plain, and then checks its certificate.

New DNS or routes only change iOS's settings. WireGuard goes on untouched. `DNSWatch` in the app looks up a random name after each change. If that fails while the tunnel works, the app says so and offers the way back.

The NextDNS dashboard is only in the app: `NextDNSClient` asks, `NextDNS` in Core reads the answers.

**DNS only** has no server. iOS gets one DNS address, `10.7.0.53`, and only that and the loopback are routed into the tunnel. `loopback.Pump` hands packets for it to `dns.Server`, which asks the chosen service over HTTPS, TLS or plain UDP and TCP, outside the tunnel, and writes the answer back. Connections are kept, and made anew after a change of the network or when one stays silent. If nobody answers, iOS hears "server failed" and not nothing.

**The log** comes from the same API: a page first, then a line that stays open and brings new entries (`NextDNSLogModel`). It only runs while the log is on the screen, and after a break it goes on where it was.

## Memory

iOS ends a packet tunnel at about 50 MB. wireguard-go uses its small buffers on iOS, Go gets a soft limit of 24 MB, there is one tunnel at a time, and debug builds write the use into the log every minute.

## Signing

Signing apps can change the bundle ID. So the app looks up the extension's ID in its own `PlugIns` folder. It also reads `embedded.mobileprovision`, and explains it when Network Extensions are missing.

The IPA has an ad-hoc signature, which is nobody's. It is there to carry the entitlements, and `tools/check-ipa.sh` checks them in every build.
