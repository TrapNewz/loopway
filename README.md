<p align="center"><img src="App/Assets.xcassets/AppIcon.appiconset/light.png" width="112" alt="Loopway icon"></p>
<h1 align="center">Loopway</h1>
<p align="center">A VPN <b>and</b> the loopback that sideloading needs, in one iPhone app.</p>

An iPhone runs only one VPN at a time. If you use a VPN and also refresh sideloaded apps, you have to keep switching. Loopway does both in one connection:

- **Your own VPN, with the best server found for you.** You bring the WireGuard, OpenVPN or configuration files (`.yaml`) of your provider. It looks for the cities near you, measures the way to them and takes the quickest. Everywhere, only in Canada, only in the USA, or exactly the server you pick.
- **Profiles.** Each file you import can be used by itself, or several together. Every profile keeps its own server, DNS and loopback, and you change it at the top of *Home*.
- **The loopback for sideloading tools.** Traffic for `10.7.0.1` comes straight back to your iPhone and never leaves it. This also works alone, without a VPN and offline.
- **Your choice of DNS.** Keep the one of your VPN, or override it with NextDNS, Cloudflare, Quad9, AdGuard, Google or your own, encrypted. With a NextDNS API key you also see what was asked and blocked, and the log as it happens.
- **Only a DNS, if that is all you want.** No VPN and no file needed. Your IP address isn't hidden then, and the app says so.

Free and open source. No ads, no tracking, no server of its own. For a VPN, you bring your own subscription or server.

> [!IMPORTANT]
> Loopway isn't made by or connected to any VPN provider.

> [!WARNING]
> **0.5.0 is a test version.** The VPN, the loopback and other DNS servers work on a real iPhone. OpenVPN, profiles, configuration files, files of more providers, *DNS only*, the NextDNS log and the notification about a new server are new, and so far only tested automatically. Please [tell us](https://github.com/TrapNewz/Loopway/issues) how it goes.

| Connected | Servers | A city | Settings |
|---|---|---|---|
| ![Connected](docs/pictures/home-light.png) | ![Servers](docs/pictures/servers-light.png) | ![Los Angeles](docs/pictures/city-dark.png) | ![Settings](docs/pictures/settings-dark.png) |

*Pictures from the simulator, with made-up servers and times.*

## Install

You need an iPhone with iOS 26 or newer, and a certificate that allows **Network Extensions**. Apple gives that only to paid developer accounts. A free Apple ID isn't enough, for this or any other VPN app.

1. Add this source in **Feather**, or in another app that reads AltStore sources: under Sources, tap **+** and paste

   ```
   https://raw.githubusercontent.com/TrapNewz/Loopway/main/feather.json
   ```
2. Get Loopway from there, sign it with your certificate, and install it. Leave options that remove extensions or PlugIns off: the VPN is one.
3. Open Loopway. It leads you through three steps: import, allow the VPN, connect. If you only want the loopback or a DNS, tap that instead of importing.

**To update,** open Feather. Once the source is added, it shows new versions of Loopway by itself. Sign and install them over the old one, with the same certificate, and your settings stay.

You can also download `Loopway.ipa` from [Releases](https://github.com/TrapNewz/Loopway/releases) and open it in your signing app.

**It doesn't connect?** Open *Settings › Live log* and look at the first lines. They say whether the app and its VPN part were signed with Network Extensions. Below that, the log shows which servers were tried and whether they answered. If none does, check that your subscription is still running and that the device of your file still exists. Please [report it](https://github.com/TrapNewz/Loopway/issues/new/choose) with this log. Keys are left out of it, but never add your VPN file.

**"This signature can't do VPN"** means that the certificate or its profile lacks Network Extensions. In Feather, tap your certificate and look for `com.apple.developer.networking.networkextension` in its entitlements.

### Your VPN file

| Kind | Works |
|---|---|
| WireGuard files (`.conf`), one or many, from any provider or your own server | Yes. Country and city are read from the name where it says them, like `us-lax-wg-002.conf`. |
| A zip full of them | Yes, no need to unpack it |
| Configuration files (`.yaml`) with a list of servers | Their WireGuard servers, yes. If the file sends `10.7.0.1` back to the phone (`loopback-address`), Loopway turns its loopback on and says so. It also tells you what it left out: servers of other kinds, rules and groups. |
| OpenVPN files (`.ovpn`), one, many or in a zip | Yes, with the keys inside the file or beside it. If the servers want a user name and a password, Loopway asks for them. Files for `dev tap`, one-time codes, proxies or hidden connections don't work, and Loopway says so. WireGuard is quicker and easier on the battery, so take that if your provider has both. |

1. Sign in on your provider's website and open the page for WireGuard configurations.
2. Choose iOS, generate a key, and choose **all countries**, so that Loopway can compare them.
3. Download the zip and choose it in Loopway.

The file holds your private key. Delete it from your downloads afterwards, and never send it to anyone, also not in a bug report.

### For sideloading tools

Turn **Loopback** on in Loopway, connect, and use the tool as usual. Turn other loopback VPNs off, because iOS runs only one. If you don't want a VPN at all, choose *Loopback only* or *DNS only* under *Settings › Connection*.

## Good to know

- **How does it choose?** With a ping to one server in up to eight nearby cities, outside the tunnel. Servers whose place nobody knows are measured too, up to 24 at a time. Which cities are near it knows from your approximate location, if you allow it, and otherwise from your time zone. While connected it measures again now and then, and changes the city only when another one is clearly quicker several times in a row. The lowest time counts, also if that server is farther away. The live log names both times. The round arrow on Home looks again at once.
- **Does it block everything when the VPN drops?** If you turn that on, iOS blocks traffic while Loopway is on, with a few exceptions Apple makes. The app says which.
- **What does it send?** See [PRIVACY.md](PRIVACY.md). Short: your traffic to your VPN server, and for some providers one request for a public list of servers. Your location stays on your iPhone. If you choose another DNS, your lookups go there.
- **Which DNS is in use?** *Settings › DNS and blocking* says it, and whether it answers. With a VPN, Siri may not work while the DNS is encrypted, which is a known problem of iOS.
- **Blocked names still show up on iOS 27?** Developers report that iOS's *Connectivity Assist* can ask again over mobile data, around any VPN. Loopway can't prevent that. Turning Connectivity Assist off in the iPhone's settings may help.

## Build it yourself

You need Xcode 27, the Go version in `Tunnel/go.mod` and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
./Tunnel/build.sh           # wireguard-go with the loopback
./OpenVPN/build.sh iphoneos iphonesimulator
xcodegen                    # Loopway.xcodeproj
./tools/build.sh phone      # build/Loopway.ipa
```

Without a Mac: fork this repository and run the *Build* workflow. The tests don't need a Mac either: `swift test --package-path Core` and `cd Tunnel && go test ./...`.

How it works is in [docs/DESIGN.md](docs/DESIGN.md), and why in [docs/DECISIONS.md](docs/DECISIONS.md). Help is welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).

## En français

**Loopway réunit un VPN et le loopback du sideloading dans une seule app pour iPhone.** iOS ne fait marcher qu'un VPN à la fois : d'habitude, il faut choisir entre son VPN et l'outil qui actualise ses apps. Loopway fait les deux.

- Avec les fichiers WireGuard, OpenVPN ou de configuration (`.yaml`) de votre propre fournisseur VPN, il trouve tout seul la ville la plus rapide près de vous : partout, au Canada ou aux États-Unis. Votre position reste sur l'iPhone.
- Les profils gardent chacun leurs fichiers, leur serveur, leur DNS et leur loopback. Vous en changez en haut de l'accueil.
- Gardez le DNS de votre VPN ou remplacez-le par NextDNS, Cloudflare, Quad9, AdGuard, Google ou le vôtre. Un DNS seul, sans VPN ni fichier, marche aussi : votre adresse IP n'est alors pas masquée.
- Le trafic vers `10.7.0.1` revient à l'iPhone, comme les outils de sideloading en ont besoin. Cela marche aussi sans VPN et hors ligne.

**Installer :** il faut iOS 26 et un certificat qui autorise *Network Extensions*, donc un compte développeur payant. Ajoutez la source ci-dessus dans Feather, signez l'app sans retirer ses extensions, puis suivez les trois étapes. Les mises à jour apparaissent ensuite dans Feather. L'app est entièrement en français.

La version 0.5.0 est une version de test. Loopway n'est fait par aucun fournisseur VPN et n'a de lien avec aucun.

## Licence

[GPL-3.0](LICENSE). Loopway uses code by others, see [LICENSES.md](LICENSES.md).
