# Decisions

What was open, what was chosen, and why.

| Question | Choice | Why |
|---|---|---|
| Which WireGuardKit? | The original at its last commit, copied into this repository, with a new bridge and the newest wireguard-go | Forks were looked at in December 2026. One of a VPN provider is maintained but made for its own app, with multihop and post-quantum parts. Amnezia's brings Xray and about 50 more dependencies. The Swift part of the original still works; what gets old is wireguard-go, and that is a normal pinned dependency here. |
| Which Go? | Exactly 1.27.5 | WireGuard's patch for Go's clock has to fit. `Tunnel/build.sh` stops if it doesn't apply or the version is another. |
| Which Xcode? | 27, with iOS 26 as the oldest system | GitHub's `xcode-27` Macs. |
| How to measure? | Ping, then TCP to port 443 | The servers of one provider answered both. Checked on 31 December 2026 from a Mac at GitHub with the app's own code (`tools/probe.sh`): 5 of 5 servers, the same times as the system's `ping`. A handshake would need the key and could disturb the running tunnel. |
| Where is the user? | The approximate location, if allowed, rounded to a tenth of a degree. Otherwise the time zone | The owner's wish for 0.2.0. A time zone is up to 2,000 km wide. The exact place would bring nothing more. The name shown is the nearest city with a server, because asking Apple for the real one would send the place out. |
| When to ask for the location? | Once, at the first connect that needs it. After that only when the user taps the round arrow | The question makes sense there. iOS forgets "Allow Once" and says "never asked" again, so Loopway remembers by itself that it asked (`AskRule`). The last place counts for 90 days. |
| Lowest time or shortest distance? | The lowest time, also if the server is farther away | The owner's wish. The place only decides which servers are measured. |
| Every server of a city is silent | Everyone is measured again. If nobody answers, it is the network, and the same city is tried again, twice at most | Otherwise a short gap would leave the phone in a slower city for an hour. |
| DNS without a VPN | Loopway answers at `10.7.0.53` in the tunnel and asks the chosen service by itself (`Tunnel/dns`) | iOS's own setting for that needs another entitlement, and couldn't run beside the loopback. |
| `loopback-address` in a file | `10.7.0.1` turns the loopback on, and the app says so. Others are named as left out | It was in the file, so it was wanted. The tools need exactly this address. |
| Which DNS services? | NextDNS, Cloudflare, Quad9, AdGuard, Google, or typed | Known, free to use, with addresses of their own for encrypted DNS. |
| DNS that doesn't answer | The app says so and offers the VPN's DNS with one tap | Changing it silently would send lookups to someone who wasn't chosen. |
| NextDNS | The user's own API key, only in the app. A place in the bar once there is one. The log only in memory | Their API is documented for this, and their terms allow a program that uses one's own account. |
| Chart | Drawn with plain shapes | Developers report missing bars in Swift Charts on iOS 27. |
| Address of the phone in *loopback only* | `10.7.0.0/32` | What other loopback apps use, as far as is known. With `/32` nothing else in `10.7.0.x` is touched. |
| Address of the phone with VPN | Only the one from the file | The swap works with any address. A second one could end up as the sender of normal traffic, which the server would drop. |
| Packets from the VPN that claim to be `10.7.0.1` | Dropped | Wasn't asked for, but a server could otherwise reach services that trust the loopback. |
| Keepalive | Every 25 seconds | Keeps the way back open in routers, so that notifications arrive. Costs a little battery. |
| "Chosen networks" for connecting by itself | Typed names; there Loopway doesn't start, but isn't stopped either | Reading the name of the current Wi-Fi needs the location permission. |
| Turning it off by hand | Also pauses connecting by itself until the next connect | Otherwise iOS would turn it on again at once. |
| Deleting everything | Starts the extension for a moment if it isn't running | Only the extension can reach its own Keychain. |
| A single server that is down | Its neighbours in the same city | Closest to what was chosen. The app says so. |
| Files with any name | Taken. Country and city are read from the name where it says them, otherwise the place is unknown and the server is found by measuring | Every provider names its files in its own way. A wrong place would be worse than none. |
| Where cities are | A table in the app, made from Natural Earth and OurAirports, both in the public domain | Asking someone would send out where one's servers are. |
| Configuration files (`.yaml`) | Only their WireGuard servers. Rules, groups and other kinds of servers are left out, and the app says so | The rest needs another engine. Nothing is skipped silently. |
| OpenVPN | [OpenVPN 3 Core](https://github.com/OpenVPN/openvpn3) with Mbed TLS, not changed, behind a few functions of our own (`OpenVPN/`). Packets go through a pair of sockets, so the loopback and all the rest stay as they are with WireGuard | It is the library of OpenVPN itself, and its licence (MPL-2.0) fits. Mbed TLS is small, and iOS gives a VPN about 50 MB. |
| What is taken from an OpenVPN file | Only settings that are known to be harmless. What the phone can't do is told, the rest is left out | A file can ask for programs to be run. |
| An OpenVPN server that refuses the login | Nothing is tried again with the same user name and password until someone types them again. Servers from another file may take over | Some servers lock an account after a few tries. |
| Before an OpenVPN server has answered | Everything already goes into the tunnel, and waits there | Otherwise it would go around the VPN for a few seconds. |
| Old encryption in OpenVPN | AES and ChaCha20, also in the older CBC way. Not Blowfish and not 3DES | Those two are broken, and Mbed TLS doesn't have them anymore. |
| Profiles | Files, the way (VPN, DNS or loopback), the DNS, the loopback and the chosen server belong to a profile. Everything else counts for all, above all whether anything may go around the VPN | Nobody should lose that protection by changing a profile and not notice |
| A new file | Gets a profile of its own, and what is in use stays. Files that are chosen together get one together. Only an empty profile takes the file itself | A file that was only tried out shouldn't change what the VPN does. Hundreds of single files would make hundreds of profiles |
| Another profile while the VPN is off | If iOS starts the VPN by itself before Loopway was opened again, it is still the one from before. Once the app is open it goes over to the new one | Only the VPN part can change its copy, and starting it just for that would push out another VPN that is on. What iOS blocks always fits what it starts |
| Two files with the same servers | Each file is kept whole. Only in one profile together does the newer one win | Two devices of one account have the same servers with different keys. Before 0.5.0 the second pushed the first out |
| The update to 0.5.0 | Everything that was there is one profile and goes on as before. With two to five files, each also gets one of its own | Nobody has to import again, and the list is useful at once |
| What a file is | Read from what is in it, not from its name | Files are renamed on the way. |
| No DNS in the file | Quad9, inside the VPN | Without one, no website would open. |
| MTU | 1280, or less if the file says so | Small enough for every network. |
| VPN without IPv6 | IPv6 ends in the tunnel | Otherwise it would go around the VPN. |
| Servers with a name instead of an address | Looked up outside the tunnel, each time it connects | Inside, the lookup would wait for the connection that waits for it. |
| "Block without VPN" with a server that only leads home | Off for that server | It carries no internet, so everything would be blocked. |
| Zip and deflate | Written here | iOS can't read zips by itself, and a hostile file shouldn't meet a big library. About 250 lines, tested with broken files. |
| File picker | Apple's `UIDocumentPickerViewController`, asked for a copy | SwiftUI's own one opens files where they lie. Apps that were signed again often may not do that, and then nothing happens. The copy is deleted once it was read. |
| When the VPN part doesn't start | Show what iOS said, and write into the live log how the app was signed | Signing is the most likely reason, and only the phone knows. |
| How app and extension talk | A port on 127.0.0.1, encrypted; iOS's own way only as a second choice | iOS's way depends on the signature, and Loopway is mostly signed again by others. |
| New sockets and a new configuration | A new server gets a new port, opened while no server is set, so that the old one's calls end. Otherwise never at the same time, and shorter queues than wireguard-go's own on iOS | Both could make wireguard-go wait for itself forever. Shown with tests on 31 December 2026. |
| Names of other apps and of VPN companies | Not in the app, the news or the pictures: only kinds of files. DNS services are named, because one picks them | The owner's wish. `PRIVACY.md` names an address where the app asks it, and the README the apps one installs with. |
| Telling about a new server | A notification written by the VPN part, always the same one, without a sound. Off until someone turns it on | The app is closed when it happens. |
| No Live Activity | Apple only supports updating one in the background through a push server, and ends it after eight hours | It would show an old server as the present one, and Loopway has no server. It would also need one more extension to sign. |
| Colours | Worked out with Google's library at development time | The app needs no colour library. Contrast is checked by the same script. |
| Font | Google Sans Flex (OFL), as in PinchyPlay | Fits Material. |
| Haptics, motion | One set of springs in `Motion` | Same feeling everywhere. With Reduce Motion things fade. |
| Demo tunnel | Only in simulator builds | The real app can never pretend to be connected. |
| Contributions | GPL-3.0, plus permission for the owner to use other terms | Keeps the App Store possible. |
| Releases | One per version, `feather.json` keeps all of them. The Publish workflow changes both in one run, takes the release back if the list can't be changed, and then loads both to compare version, build, size, link and file | Feather can offer older ones too. The owner's wish: the source is updated whenever a version comes out. |
