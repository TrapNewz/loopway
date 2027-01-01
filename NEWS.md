# News

## 0.5.0
Profiles for your files, and OpenVPN next to WireGuard. Tested automatically, also with real OpenVPN servers, but not yet on an iPhone.

- Profiles: tap the name at the top of Home and pick which file Loopway uses. Each profile keeps its own server, DNS and loopback, and changing it while connected doesn't stop the VPN.
- Under Your files you can tap the file to use. Under Profiles in Settings you can put several files together, or make a profile for a DNS alone.
- A new file no longer replaces the one you use, also with the same servers and another key.
- Import `.ovpn` files, one, many or a zip. Keys beside the file work too, if you choose them together.
- If the servers want a user name and a password, Loopway asks once and keeps them in the Keychain. You can change them under Your files.
- If a server doesn't accept your password, Loopway says so and doesn't keep trying.
- OpenVPN files for `dev tap`, one-time codes or proxies can't work, and Loopway says so.

Your servers and settings stay, all together in one profile. Needs iOS 26 and a certificate with Network Extensions.

## 0.4.0
Loopway tells you when it changes the server by itself. Tested automatically, but not yet on an iPhone.

- A notification with the new server and its ms, the one before and its ms, and why it changed. It comes while Loopway isn't open.
- You turn it on in Settings, under Notifications. Until then nothing is asked and nothing comes.
- No sound. If the server changes again within ten minutes, the same notification is updated and your screen stays dark.
- A tap opens the city of the new server.

Your settings and servers stay. Needs iOS 26 and a certificate with Network Extensions.

## 0.3.0
More files, only a DNS if you like, and NextDNS with its own place and a live log. Tested automatically, but not yet on an iPhone.

- Only a DNS: works without a VPN and without a file. Your IP address isn't hidden then, and Loopway says so.
- NextDNS has its own place in the bar, with a log that shows new lookups live, what was blocked and why.
- Configuration files (.yaml): Loopway takes their WireGuard servers, turns the loopback on if the file asks for it, and tells you what it left out.
- WireGuard files of more providers, and of your own server at home. The names no longer matter.
- Importing is sorted by kind of file, and you can take out a single one. OpenVPN files don't work yet.
- Smart still takes the lowest ms, but a short network gap no longer leaves you on a slower server. The live log names both times.
- Your location: Loopway asks once, keeps the last place longer, and explains what "Allow Once" does.
- The first row in Settings is called Connection now.
- Many fixes: switching to a server with another key could lock up, IPv6 could go around the VPN, wrong "not working" messages, and more.

Your settings and servers stay. Needs iOS 26 and a certificate with Network Extensions.

## 0.2.1
Fixed: the NextDNS page said "NextDNS can't be reached" on an iPhone that was using it. Loopway got NextDNS's web page instead of the plain answer, because it asked in the wrong way. Now it asks like NextDNS's own test tool.

- If a check fails, Loopway says "Couldn't check". It no longer looks as if you weren't connected.
- The line under it is a full sentence now.

The new way to ask is tested against the real NextDNS, but not yet on an iPhone. Your settings and servers stay. Needs iOS 26 and a certificate with Network Extensions.

## 0.2.0
Confirmed on a real iPhone: the VPN connects. New in this version, tested automatically but not yet on an iPhone:

- Smart now looks for servers near your real location, if you allow it. The round arrow checks again. Your location stays on your iPhone.
- DNS: keep your VPN's, or override it with NextDNS, Cloudflare, Quad9, AdGuard, Google or your own, encrypted.
- NextDNS dashboard with your own API key: queries, what was blocked, top domains, devices.
- Fixed: changing DNS no longer restarts the connection, a slower city could win at the start, the old server kept calling after a change, and more.

Your settings and servers stay. Needs iOS 26 and a certificate with Network Extensions.

## 0.1.0
Your own WireGuard VPN and the sideloading loopback in one iPhone app. The loopback works on a real iPhone. The VPN is tested on a Mac but not yet confirmed on an iPhone. Needs iOS 26 and a certificate with Network Extensions.
