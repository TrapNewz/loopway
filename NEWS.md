# News

## 0.3.0
More files work now, and importing is sorted by kind of file. Tested automatically with made-up files, but not yet on an iPhone.

- Clash files: Loopway takes their WireGuard servers and tells you what it left out.
- WireGuard files of more providers, and of your own server at home. The names no longer matter.
- You see every file you imported and can take out a single one.
- OpenVPN files don't work yet, and Loopway says so.
- Many fixes: switching to a server with another key could lock up, IPv6 could go around the VPN, filters and DNS with other files, wrong "not working" messages, and more.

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
