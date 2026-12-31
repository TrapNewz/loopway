#!/bin/bash
# Selects the newest Xcode that is not a beta.
set -euo pipefail
newest=$(for app in /Applications/Xcode_*.app; do realpath "$app"; done | sort -u | grep -viE 'beta|candidate' | sort -V | tail -1)
sudo xcode-select -s "$newest"
xcodebuild -version
