#!/bin/bash
# Takes pictures in a simulator: tools/pictures.sh <Loopway.app> <folder> <light|dark> <en|fr|more>...
# "en" and "fr" are every screen, "more" is other colours, large text and strong contrast.
# Everything on them is made up, see DemoTunnel.swift.
set -euo pipefail
app=$1 out=$2 mode=$3
shift 3
id=com.trapnewz.loopway
mkdir -p "$out"

phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for r, devices in json.load(sys.stdin)["devices"].items() if "iOS" in r for d in devices if "iPhone" in d["name"]]
print(([d for d in phones if "Pro Max" in d["name"]] or phones)[-1]["udid"])')
xcrun simctl boot "$phone" || true
xcrun simctl bootstatus "$phone" -b > /dev/null
xcrun simctl status_bar "$phone" override --time 9:41 --batteryLevel 100 --cellularBars 4 || true
xcrun simctl install "$phone" "$app"

picture() { # name, seconds, arguments
  local name=$1 wait=$2
  shift 2
  xcrun simctl terminate "$phone" $id 2> /dev/null || true
  xcrun simctl launch "$phone" $id -mode "$mode" "$@" > /dev/null
  sleep "$wait"
  xcrun simctl io "$phone" screenshot "$out/$name.png" 2> /dev/null
  echo "$(date +%T) $name"
}

# The very first start takes long on a new simulator.
picture warm-up 20 -state off
rm "$out/warm-up.png"
for set in "$@"; do
if [ "$set" != more ]; then
  language=$set
  p() { local name=$1; shift; picture "$language-$name" 2 -language $language "$@"; }
  p welcome-1 -state welcome
  p welcome-1-failed -state welcome -import damaged
  p welcome-2 -state step2
  p welcome-3 -state step3
  p home-off -state off
  p home-connecting -state connecting
  p home-connected -state connected
  p home-loopback -state loopback
  p home-dns -state dns
  p home-ask -state off -place unasked
  p home-denied -state off -place denied
  p home-dns-fails -state connected -dns quad9 -dnsstate fails
  p servers -state connected -tab servers
  p servers-canada -state off -tab servers -area ca
  p servers-usa -state off -tab servers -area us
  p servers-all -state off -tab servers -area all
  p servers-search -state off -tab servers -search lond
  p servers-unplaced -state off -tab servers -servers configuration -area all
  p servers-configuration -state off -tab servers -servers configuration
  p servers-none -state off -tab servers -servers none
  p home-none -state off -servers none
  p servers-search-name -state off -tab servers -servers mixed -search canada
  p home-unplaced -state connected -servers mixed -chosen server:relay-07
  p city-cityless -state connected -tab servers -servers mixed -page city:ca-xxx
  p city -state connected -tab servers -page city:us-lax
  p settings -state connected -tab settings
  for page in mode location auto protection news dns nextdns look profiles files log about; do p "settings-$page" -state connected -tab settings -page $page; done
  p settings-mode-dns -state dns -tab settings -page mode
  p settings-dns-only -state dns -tab settings -page dns
  p settings-protection-dns -state dns -tab settings -page protection
  p servers-dns -state dns -tab servers
  p files-empty -state off -tab settings -page files -servers none
  p files-wireguard -state off -tab settings -page files -servers mixed -open wireGuard
  p files-configuration -state off -tab settings -page files -servers mixed -open configuration
  p files-openvpn -state off -tab settings -page files -servers mixed -open openVPN
  p files-left -state off -tab settings -page files -servers mixed -import left
  p files-missing -state off -tab settings -page files -import missing
  p files-login -state off -tab settings -page files -servers login
  p login -state off -tab settings -page files -servers openvpn -login new
  p login-refused -state off -tab home -servers login -login refused
  p files-unusable -state off -tab settings -page files -import nothing
  p files-many -state off -tab settings -page files -servers files
  p files-end -state off -tab settings -page files -end YES
  p profiles -state connected -servers mixed -menu home
  p profiles-many -state off -servers mixed -profiles many -menu home
  p profiles-long -state off -servers mixed -profiles long -menu home
  p files-profiles -state off -tab settings -page files -servers mixed -profiles long -menu files
  p settings-profiles -state off -tab settings -page profiles -servers mixed -profiles long
  p profile-new -state off -servers mixed -edit new
  p profile-edit -state off -servers mixed -profiles long -edit first
  p settings-news-denied -state off -tab settings -page news -news denied
  p settings-news-on -state connected -tab settings -page news -news on
  p settings-location-once -state off -tab settings -page location -place once
  p settings-location-off -state off -tab settings -page location -place off
  p settings-dns-on -state connected -tab settings -page dns -dns nextdns -nextdns key
  p settings-dns-own -state connected -tab settings -page dns -dns cloudflare -open own -end YES
  p settings-dns-fails -state connected -tab settings -page dns -dns quad9 -dnsstate fails
  p settings-nextdns-numbers -state connected -tab settings -page nextdns -dns nextdns -nextdns key
  p settings-nextdns-unclear -state connected -tab settings -page nextdns -dns nextdns -nextdns unclear
  p settings-nextdns-lists -state connected -tab settings -page nextdns -dns nextdns -nextdns key -end YES
  p nextdns -state connected -tab nextdns -dns nextdns -nextdns key
  p nextdns-log -state connected -tab nextdns -part log -dns nextdns -nextdns key
  p trouble-entitlement -state noEntitlement
  p trouble-extension -state noExtension
else
for color in sky fern iris rose ember honey mocha; do picture "color-$color" 3 -language en -state connected -color $color; done
picture color-mocha-servers 3 -language en -state connected -color mocha -tab servers
picture black 3 -language en -state off -black YES -tab settings
xcrun simctl ui "$phone" content_size accessibility-large
picture large-home 3 -language en -state connected
picture large-home-dns 3 -language fr -state dns
picture large-nextdns-log 3 -language fr -state connected -tab nextdns -part log -nextdns key
picture large-servers 3 -language en -state connected -tab servers
picture large-dns-fails 3 -language fr -state connected -dns quad9 -dnsstate fails
picture large-nextdns 3 -language fr -state connected -tab settings -page nextdns -nextdns key
picture large-files 3 -language fr -state off -tab settings -page files -servers mixed -open configuration
picture large-files-left 3 -language fr -state off -tab settings -page files -servers mixed -import left
picture large-files-end 3 -language fr -state off -tab settings -page files -end YES
picture large-unplaced 3 -language fr -state off -tab servers -servers mixed -search relay
picture large-profiles 3 -language fr -state connected -servers mixed -profiles long -menu home
picture large-settings-profiles 3 -language fr -state off -tab settings -page profiles -servers mixed -profiles long
picture large-welcome 3 -language fr -state welcome
xcrun simctl ui "$phone" content_size large
xcrun simctl ui "$phone" increase_contrast enabled
picture contrast 3 -language en -state connected -tab servers
xcrun simctl ui "$phone" increase_contrast disabled
fi
done

# A crash leaves a report behind.
reports=$(find ~/Library/Logs/DiagnosticReports -name 'Loopway*' 2> /dev/null || true)
if [ -n "$reports" ]; then
  cp $reports "$out/"
  echo "The app crashed:"
  head -c 6000 "$(echo "$reports" | head -1)"
  exit 1
fi
ls "$out" | wc -l
