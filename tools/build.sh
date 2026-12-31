#!/bin/bash
# tools/build.sh simulator  -> build/Loopway-simulator.tar.gz
# tools/build.sh phone      -> build/Loopway.ipa
set -euo pipefail
cd "$(dirname "$0")/.."

build() { # folder, configuration, sdk, destination, what to do, signing
  xcodebuild -project Loopway.xcodeproj -scheme Loopway -configuration "$2" -sdk "$3" -destination "$4" \
    -derivedDataPath "build/$1" -skipPackagePluginValidation -IDEBuildingContinueBuildingAfterErrors=YES ${6:-CODE_SIGNING_ALLOWED=NO} "${5:-build}" > "build/$1.log" 2>&1 || {
    grep -E 'error:|fatal|Undefined|ld: ' -A 4 "build/$1.log" | head -120 || true
    tail -25 "build/$1.log"
    exit 1
  }
  grep -E 'warning: ' "build/$1.log" | grep -E '/(App|Shared|Extension|Core)/' | sort -u || true
}

case $1 in
  simulator)
    build sim Debug iphonesimulator 'generic/platform=iOS Simulator' build-for-testing CODE_SIGN_IDENTITY=-
    # The app, and the tests with their list, for the Macs that try it.
    (cd build/sim/Build/Products && tar -czf ../../../Loopway-simulator.tar.gz Debug-iphonesimulator/Loopway.app Debug-iphonesimulator/LoopwayUITests-Runner.app ./*.xctestrun)
    ls -lh build/Loopway-simulator.tar.gz
    ;;
  phone)
    build phone Release iphoneos 'generic/platform=iOS'
    rm -rf build/ipa build/Loopway.ipa
    mkdir -p build/ipa/Payload
    cp -R build/phone/Build/Products/Release-iphoneos/Loopway.app build/ipa/Payload/
    app=build/ipa/Payload/Loopway.app
    # Which commit it was made from, for the Publish button.
    plutil -replace LoopwaySource -string "$(./tools/source.sh)" "$app/Info.plist"
    # A signature by nobody. It carries the entitlements, so that whoever signs the app for a
    # phone can see what it needs. The inner one first.
    codesign --force --sign - --entitlements Shared/Loopway.entitlements "$app/PlugIns/LoopwayTunnel.appex"
    codesign --force --sign - --entitlements Shared/Loopway.entitlements "$app"
    (cd build/ipa && zip -qry ../Loopway.ipa Payload)
    ls -lh build/Loopway.ipa
    ;;
esac
