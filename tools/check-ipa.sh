#!/bin/bash
# Fails if the IPA lacks the extension, an entitlement or the reason for the location:
# tools/check-ipa.sh <Loopway.ipa>
set -euo pipefail
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
unzip -q "$1" -d "$folder"
app="$folder/Payload/Loopway.app"
tunnel="$app/PlugIns/LoopwayTunnel.appex"
fail() { echo "::error::$1"; exit 1; }

value() { plutil -extract "$2" raw -o - "$1/Info.plist"; }
for part in "$app" "$tunnel"; do
  [ -d "$part" ] || fail "$(basename "$part") is missing"
  codesign -d --entitlements - --xml "$part" 2> /dev/null > "$folder/entitlements.plist"
  allowed=$(plutil -extract 'com\.apple\.developer\.networking\.networkextension' json -o - "$folder/entitlements.plist") || fail "$(basename "$part") has no Network Extension entitlement"
  [[ "$allowed" == *packet-tunnel-provider* ]] || fail "$(basename "$part") lacks packet-tunnel-provider"
  echo "$(basename "$part"): $(value "$part" CFBundleIdentifier) $(value "$part" CFBundleShortVersionString), entitlement $allowed"
  file "$part/$(value "$part" CFBundleExecutable)"
done
[ "$(value "$tunnel" NSExtension.NSExtensionPointIdentifier)" = com.apple.networkextension.packet-tunnel ] || fail "the extension is of another kind"
# Without this text iOS doesn't ask for the location at all.
reason() { local text; text=$(plutil -extract NSLocationWhenInUseUsageDescription raw -o - "$1" 2> /dev/null) && [ -n "$text" ]; }
reason "$app/Info.plist" || fail "the reason for the location is missing"
for language in en fr; do
  reason "$app/$language.lproj/InfoPlist.strings" || fail "the reason for the location is missing in $language.lproj/InfoPlist.strings"
  # The VPN part writes notifications, and has to find the words in its own folder.
  for part in "$app" "$tunnel"; do
    plutil -extract 'news\.title' raw -o - "$part/$language.lproj/Localizable.strings" > /dev/null 2>&1 || fail "the words are missing in $(basename "$part"), $language"
  done
done
nm "$tunnel/LoopwayTunnel" 2> /dev/null | grep -q _wgAloneOn && echo "The loopback is inside." || echo "Symbols are stripped, the loopback can't be seen from outside."
if [ -n "$(find "$folder" -name '*.mobileprovision' -o -name '*.conf' -o -name '*.p12')" ]; then fail "something private is inside"; fi
