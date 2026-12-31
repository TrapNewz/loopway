# Privacy

Loopway has no server, no account, no analytics and no ads. Nobody who works on it can see anything about you.

## What stays on your iPhone

| What | Where |
|---|---|
| Your private key and your address in the tunnel | In the Keychain of the app, and in the Keychain of its VPN extension. Never in a backup, a log or an export. |
| The list of servers from your file | In the app and in the extension's Keychain |
| Settings, favourites, names of Wi-Fi networks you typed | In the app |
| The live log | Only in memory, gone when the VPN turns off. Keys, account numbers and your address in the tunnel are blacked out. It leaves the iPhone only if you share it yourself. |

*Settings › Your files › Delete everything* removes all of it, also from the extension. Do that before you delete the app: iOS can keep Keychain entries of deleted apps.

## What leaves your iPhone

1. **Your traffic**, encrypted, to the Mullvad server you are connected to. Mullvad's [privacy policy](https://mullvad.net/en/help/privacy-policy) applies there.
2. **Pings** to one Mullvad server in up to eight nearby cities, a few more on the Servers screen, to find the quickest one. Where a ping gets no answer, an empty connection to port 443. They go outside the tunnel, so your internet provider can see that your iPhone reached these addresses, as it can see the VPN itself.
3. **One request** to `api.mullvad.net` for the public list of servers, at most twice a day. It says nothing about you. As with every request, the receiver sees your IP address, or the VPN's if you are connected. Without an answer Loopway works from your file alone.

With *Loopback only*, none of this happens.

If you type your own DNS server, your lookups go there: through the tunnel, or directly if it is a device in your home network.

## What Loopway doesn't ask for

Your location, your contacts, your photos, or your Mullvad account number. Your iPhone's time zone gives a rough idea of which cities are near, and stays on the iPhone.
