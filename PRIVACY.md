# Privacy

Loopway has no server, no account, no analytics and no ads. Nobody who works on it can see anything about you.

## What stays on your iPhone

| What | Where |
|---|---|
| Your private keys and your addresses in the tunnel | In the Keychain of the app, and in the Keychain of its VPN extension. Never in a backup, a log or an export. |
| The user name and the password for your VPN servers, if an OpenVPN file wants them | The same. They only go to the servers in that file, encrypted. The password of a locked key goes nowhere. |
| The list of servers from your files, and the names of these files | In the app and in the extension's Keychain |
| Settings, profiles and their names, favourites, names of Wi-Fi networks you typed | In the app. The VPN part only gets the files and settings of the profile in use. |
| Roughly where you are, if you allow it: rounded to about 10 km, with the time | In the app, and in the extension's Keychain so that the VPN can choose well when iOS starts it. Never in a backup or a log. |
| Your NextDNS API key, if you enter one | Only in the Keychain of the app. The extension never gets it. |
| The live log | Only in memory. The VPN part forgets it when the VPN turns off, and the app when it closes. Keys, account numbers, NextDNS profiles and your address in the tunnel are blacked out. It leaves the iPhone only if you share it yourself. |
| The log of your NextDNS profile, while you look at it | Only in memory, gone when you leave that page. It is never part of the live log. |

*Settings › Your files › Delete everything* removes all of it, also from the extension. Do that before you delete the app: iOS can keep Keychain entries of deleted apps.

## Notifications

If you turn them on, the VPN part writes a notification on your iPhone when it changes the server: the city, the server, its time, the one before and why. Nothing is sent for that, and no push service is involved. It stands on your locked screen, where others may read it, unless you hide that in the iPhone's settings. When you open Loopway, it is taken away. If you turn them on or off while the VPN is off, and iOS then connects by itself, that counts from the next time you open Loopway with the VPN on.

## What leaves your iPhone

1. **Your traffic**, encrypted, to the server you are connected to. The privacy policy of your VPN provider applies there.
2. **Pings** to one of your servers in up to eight nearby cities, and to up to 24 whose place Loopway doesn't know, to find the quickest one. A few more on the Servers screen. Where a ping gets no answer, an empty connection to port 443. They go outside the tunnel, so your internet provider can see that your iPhone reached these addresses, as it can see the VPN itself.
3. **One request** to `api.mullvad.net` for the public list of servers, at most twice a day, only while the VPN is chosen, and only if you imported servers of the provider that publishes this list. With files of anyone else this request is never made. It says nothing about you. As with every request, the receiver sees your IP address, or the VPN's if you are connected. Without an answer Loopway works from your file alone.

4. **The names of your servers,** if your file has names instead of addresses. Then the DNS of the network you are in is asked for the address, outside the tunnel.

With *Loopback only* or *DNS only*, none of these four happens.

## If you choose another DNS

Without a change, the DNS server in your file answers. If your file has none, Quad9 does, through the tunnel. If you turn on *Override the VPN's DNS*, the names your iPhone looks up go to the service you picked instead, through the tunnel. NextDNS, Cloudflare, Quad9, AdGuard and Google get them encrypted, and their own privacy policies apply. A DNS server in your home network is asked directly.

If you type the name of a server instead of its address, the DNS your iPhone uses at that moment is asked for the address, once, when you save it.

With *DNS only* there is no VPN. The names go straight to the service you picked, or to Quad9 until you pick one, encrypted unless you typed a plain address. Everything else goes its usual way: websites and your internet provider see your IP address and where you connect to, as without Loopway.

While you are connected, Loopway checks now and then whether names are found, by looking up a random name below `github.io` or `wordpress.com`. No page is opened. If nothing is found, it also asks a DNS server through the tunnel for the root of all names, to see whether the VPN itself works: the one in your file, or Quad9 if none is known, as with OpenVPN.

## If you use NextDNS

With an API key, the app asks `api.nextdns.io` for your profiles, and for the numbers of the dashboard while you look at it. While the log is on the screen, it asks the same address for the entries, and keeps a line open for new ones.

The app asks `test.nextdns.io` whether the lookups of this iPhone arrive at NextDNS: after connecting, if NextDNS is your DNS, and while you look at the dashboard, whichever DNS you use. That page never gets your key.

NextDNS keeps logs the way you set it in your account. Without an API key, and with another DNS, none of this happens.

## Your location

You decide. The first time Loopway has to choose a city, iOS asks if it may know where you are while you use it. Loopway only asks for the approximate place, rounds it, and compares it with a list of cities on your iPhone. It is sent to nobody, and Apple isn't asked for the name of the place either. The pings above go to cities near you, as they did before.

If you say no, or turn it off in *Settings › Location*, your iPhone's time zone gives a rough idea instead. The place in the app is deleted then. A copy the VPN keeps goes with the next connection, and isn't used anymore after 90 days.

## What Loopway doesn't ask for

Your exact location, your contacts, your photos, or your account number with your VPN provider.
