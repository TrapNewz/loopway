# Code and data by others

Loopway itself is released under [GPL-3.0](LICENSE).

| What | Where | Licence |
|---|---|---|
| [wireguard-apple](https://github.com/WireGuard/wireguard-apple), © 2018-2023 WireGuard LLC | `Vendor/WireGuardKit`, `Tunnel/api-apple.go`, `Tunnel/goruntime-boottime-over-monotonic.diff`, all changed as told in [CHANGES.md](Vendor/WireGuardKit/CHANGES.md) | [MIT](Vendor/WireGuardKit/COPYING) |
| [wireguard-go](https://git.zx2c4.com/wireguard-go/), © 2017-2025 WireGuard LLC | Built into the extension | [MIT](https://git.zx2c4.com/wireguard-go/tree/LICENSE) |
| [Go](https://go.dev) and golang.org/x/crypto, net, sys, © The Go Authors | Built into the extension | [BSD-3-Clause](https://go.dev/LICENSE) |
| [OpenVPN 3 Core](https://github.com/OpenVPN/openvpn3), © 2012- OpenVPN Inc. | Built into the extension, not changed | [MPL-2.0](https://github.com/OpenVPN/openvpn3/blob/master/LICENSES/MPL-2.0.txt) |
| [Mbed TLS](https://github.com/Mbed-TLS/mbedtls), © The Mbed TLS Contributors | Built into the extension, for OpenVPN | Apache-2.0 |
| [Asio](https://github.com/chriskohlhoff/asio), © 2003-2026 Christopher M. Kohlhoff | The same | [BSL-1.0](https://www.boost.org/LICENSE_1_0.txt) |
| [{fmt}](https://github.com/fmtlib/fmt), © Victor Zverovich and contributors, and [JsonCpp](https://github.com/open-source-parsers/jsoncpp), © 2007-2010 Baptiste Lepilleur and The JsonCpp Authors | The same | MIT |
| [LZ4](https://github.com/lz4/lz4) and [xxHash](https://github.com/Cyan4973/xxHash), © Yann Collet | The same | BSD-2-Clause |
| [Google Sans Flex](https://fonts.google.com/specimen/Google+Sans+Flex), © Google | `App/Resources/GoogleSansFlex.ttf` | [OFL 1.1](App/Resources/GoogleSansFlex-OFL.txt) |
| [Material Color Utilities](https://github.com/material-foundation/material-color-utilities), © Google | Only used by `tools/palettes.mjs` to work out the colours | Apache-2.0 |
| [Catppuccin](https://github.com/catppuccin/catppuccin), © 2021 Catppuccin | The colours of "Mocha" | MIT |
| Mullvad's [public server list](https://api.mullvad.net/app/v1/relays) | Names and rough places of cities in `PlaceTable.swift` | Public facts, no code |
| [PinchyPlay](https://github.com/TrapNewz/PinchyPlay), © TrapNewz | Ideas and pieces of the Material parts | GPL-3.0 |

Mullvad is a trademark of Mullvad VPN AB, WireGuard of Jason A. Donenfeld, OpenVPN of OpenVPN Inc. Loopway isn't connected to any of them.

The versions of what is built in are in `Tunnel/go.mod` and `OpenVPN/sources.txt`. That is also where their source code is.
