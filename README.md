<p align="center"><img src="App/Assets.xcassets/AppIcon.appiconset/light.png" width="112" alt="Loopway icon"></p>
<h1 align="center">Loopway</h1>
<p align="center">A VPN <b>and</b> the loopback that sideloading needs, in one iPhone app.</p>

An iPhone runs only one VPN at a time. If you use a VPN and also refresh apps with BariStore or SideStore, you have to keep switching. Loopway does both in one connection:

- **Your Mullvad VPN, with the best server found for you.** It measures the way to nearby cities and takes the quickest. Everywhere, only in Canada, only in the USA, or exactly the server you pick.
- **The loopback for sideloading tools.** Traffic for `10.7.0.1` comes straight back to your iPhone and never leaves it. This also works alone, without a VPN and offline.

Free and open source. No ads, no tracking, no server of its own. You bring your own [Mullvad](https://mullvad.net) subscription.

> [!IMPORTANT]
> Loopway isn't made by Mullvad VPN AB and isn't connected to it. Mullvad is a trademark of Mullvad VPN AB.

> [!WARNING]
> **0.1.0 is a test version.** Its parts are tested automatically, but the simulator can't run a VPN. Whether the VPN and the loopback work on a real iPhone still has to be confirmed. Please [tell us](https://github.com/TrapNewz/Loopway/issues) how it goes.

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
3. Open Loopway. It leads you through three steps: import, allow the VPN, connect.

You can also download `Loopway.ipa` from [Releases](https://github.com/TrapNewz/Loopway/releases) and open it in your signing app.

**It doesn't connect?** Open *Settings › Live log* and look at the first lines. They say whether the app and its VPN part were signed with Network Extensions, and whether the profile fits the ID of the VPN part. A profile for one single ID fits only the app, not its VPN part. You can share this log in an issue: keys are left out.

**"This signature can't do VPN"** means that the certificate or its profile lacks Network Extensions. In Feather, tap your certificate and look for `com.apple.developer.networking.networkextension` in its entitlements.

### Your Mullvad file

1. Open [Mullvad's configuration page](https://mullvad.net/en/account/wireguard-config) and sign in.
2. Choose iOS, generate a key, and choose **all countries**, so that Loopway can compare them.
3. Download the zip and choose it in Loopway. You don't have to unpack it.

The file holds your private key. Delete it from your downloads afterwards, and never send it to anyone, also not in a bug report.

### For BariStore and SideStore

Turn **Loopback** on in Loopway, connect, and use the tool as usual. Turn other loopback VPNs off, because iOS runs only one. If you don't want a VPN at all, choose *Loopback only* in Settings.

## Good to know

- **How does it choose?** With a ping to one server in up to eight nearby cities, outside the tunnel. It uses your time zone to guess which cities are near, not your location. While connected it measures again now and then, and changes the city only when another one is clearly quicker three times in a row.
- **Does it block everything when the VPN drops?** If you turn that on, iOS blocks traffic while Loopway is on, with a few exceptions Apple makes. The app says which.
- **What does it send?** See [PRIVACY.md](PRIVACY.md). Short: your traffic to your Mullvad server, and one request for Mullvad's public server list.

## Build it yourself

You need Xcode 27, the Go version in [`Tunnel/go.mod`](Tunnel/go.mod) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
./Tunnel/build.sh           # wireguard-go with the loopback
xcodegen                    # Loopway.xcodeproj
./tools/build.sh phone      # build/Loopway.ipa
```

Without a Mac: fork this repository and run the *Build* workflow. The tests don't need a Mac either: `swift test --package-path Core` and `cd Tunnel && go test ./...`.

How it works is in [docs/DESIGN.md](docs/DESIGN.md), and why in [docs/DECISIONS.md](docs/DECISIONS.md). Help is welcome, see [CONTRIBUTING.md](CONTRIBUTING.md).

## En français

**Loopway réunit un VPN et le loopback du sideloading dans une seule app pour iPhone.** iOS ne fait marcher qu'un VPN à la fois : d'habitude, il faut choisir entre son VPN et l'outil qui actualise ses apps. Loopway fait les deux.

- Avec votre propre abonnement Mullvad, il trouve tout seul la ville la plus rapide : partout, au Canada ou aux États-Unis.
- Le trafic vers `10.7.0.1` revient à l'iPhone, comme BariStore et SideStore en ont besoin. Cela marche aussi sans VPN et hors ligne.

**Installer :** il faut iOS 26 et un certificat qui autorise *Network Extensions*, donc un compte développeur payant. Ajoutez la source ci-dessus dans Feather, signez l'app sans retirer ses extensions, puis suivez les trois étapes. L'app est entièrement en français.

La version 0.1.0 est une version de test. Loopway n'est pas fait par Mullvad VPN AB et n'a aucun lien avec cette entreprise.

## Licence

[GPL-3.0](LICENSE). Loopway uses code by others, see [LICENSES.md](LICENSES.md).
