#!/bin/bash
# Builds wireguard-go with the loopback for iPhone and simulator:
#   Tunnel/build.sh          -> build/tunnel/iphoneos/libwg-go.a and build/tunnel/iphonesimulator/libwg-go.a
# Needs a Mac with Xcode and exactly the Go version in go.mod.
set -euo pipefail
cd "$(dirname "$0")"
out=$(cd .. && pwd)/build/tunnel
wanted=$(awk '$1 == "toolchain" {print $2}' go.mod)
have=$(go env GOVERSION)
if [ "$have" != "$wanted" ]; then
  echo "This needs $wanted, not $have. The patch below was only checked with that one." >&2
  exit 1
fi

# Go's clock stands still while the phone sleeps, and WireGuard's timers with it.
# WireGuard's patch changes that. It must apply completely, or the build stops.
real=$(go env GOROOT)
export GOROOT="$out/goroot"
if [ ! -f "$GOROOT/.patched" ]; then
  mkdir -p "$GOROOT"
  rsync -a --delete "$real/" "$GOROOT/"
  chmod -R u+w "$GOROOT"
  patch -p1 -f -N -d "$GOROOT" < goruntime-boottime-over-monotonic.diff
  if grep -rq mach_absolute_time "$GOROOT"/src/runtime/sys_darwin.go "$GOROOT"/src/runtime/sys_darwin_arm64.s; then
    echo "The patch for Go's clock did not apply." >&2
    exit 1
  fi
  touch "$GOROOT/.patched"
fi

export CGO_ENABLED=1 GOOS=ios GOARCH=arm64 GOFLAGS=-mod=readonly GOTOOLCHAIN=local
for platform in iphoneos iphonesimulator; do
  sdk=$(xcrun --sdk $platform --show-sdk-path)
  version=-miphoneos-version-min=26.0
  [ $platform = iphonesimulator ] && version=-mios-simulator-version-min=26.0
  export CC="$(xcrun --sdk $platform --find clang)"
  export CGO_CFLAGS="$version -isysroot $sdk -arch arm64" CGO_LDFLAGS="$version -isysroot $sdk -arch arm64"
  mkdir -p "$out/$platform"
  "$GOROOT/bin/go" build -ldflags=-w -trimpath -buildmode c-archive -o "$out/$platform/libwg-go.a" .
  rm -f "$out/$platform/libwg-go.h"
  ls -lh "$out/$platform/libwg-go.a"
done
