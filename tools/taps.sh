#!/bin/bash
# Runs the UI tests of a finished build: tools/taps.sh <folder with the .xctestrun>
set -euo pipefail
list=$(find "$1" -name '*.xctestrun' | head -1)
phone=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for r, devices in json.load(sys.stdin)["devices"].items() if "iOS" in r for d in devices if "iPhone" in d["name"]]
print(([d for d in phones if "Pro Max" in d["name"]] or phones)[-1]["udid"])')
xcrun simctl boot "$phone" || true
xcrun simctl bootstatus "$phone" -b > /dev/null
code=0
xcodebuild test-without-building -xctestrun "$list" -destination "id=$phone" -skip-testing:LoopwayUITests/LoopwayUITests/testFilm -resultBundlePath build/taps.xcresult -parallel-testing-enabled NO > build/taps.log 2>&1 || code=$?
grep -E '^AUDIT|error:|Test Case .*(passed|failed)|\*\* TEST|^ *(→|Button|StaticText|Other|Switch|TextField|Image|ScrollView|Window|Application)' build/taps.log | awk '!seen[$0]++' | head -400 || tail -40 build/taps.log

# A film of the same app, because pictures don't show how things move.
mkdir -p build/film
xcrun simctl io "$phone" recordVideo --codec h264 --force build/film/film.mp4 > /dev/null 2>&1 &
film=$!
sleep 2
xcodebuild test-without-building -xctestrun "$list" -destination "id=$phone" -only-testing:LoopwayUITests/LoopwayUITests/testFilm \
  -parallel-testing-enabled NO > build/film.log 2>&1 || { grep -E 'error:' build/film.log; code=1; }
kill -INT $film
wait $film || true
ls -lh build/film
exit $code
