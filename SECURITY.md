# Security

## Report a problem

Please don't open a public issue for a security problem. Use **[Report a vulnerability](https://github.com/TrapNewz/Loopway/security/advisories/new)** on GitHub. It is private.

**Never send your Mullvad files, your private key, your account number, certificates or profiles,** also not in a private report. Nobody needs them to find a bug.

If your key got out by accident: remove that device in your Mullvad account and make a new one.

Only the newest version gets fixes.

## What Loopway protects, and how

- The private key is only in the Keychain (*after first unlock, this device only*). In the code it is a type that prints itself as "hidden".
- A NextDNS API key is in the app's Keychain, prints itself as "hidden" too, and is only ever sent to `api.nextdns.io`.
- wireguard-go never hands its configuration back, because the key is in it. The app can only ask for counters.
- Packets that come out of the VPN and claim to be from `10.7.0.1` are thrown away. Otherwise a server could talk to services of the iPhone that trust the loopback.
- Imported files are treated as hostile: nothing is written to disk by name, sizes are limited, nothing in them is run.
- Every build scans the whole history for secrets. Actions are pinned to commits, and jobs can only read, except the one that publishes.

## What it can't promise

- iOS decides what goes around a VPN. *Block traffic when the VPN drops* closes most of that, with exceptions Apple makes.
- Developers report that on iOS 27 *Connectivity Assist* can send lookups and connections over mobile data, around any VPN app.
- The IPA isn't signed by us, because you sign it yourself. Compare its SHA-256 with the one in the release, and only use signing apps you trust: they can read and change every app they sign.
- Nobody outside has checked the code yet.
