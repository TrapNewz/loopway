#!/bin/bash
# Only for publish.yml. Releases the IPA of the green build of exactly this commit.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '/MARKETING_VERSION:/ {print $2; exit}' project.yml)
stop() { echo "::error title=Nothing was published::$1"; exit 1; }

if gh release view "v$version" > /dev/null 2>&1; then stop "Version $version is already out. Raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml first."; fi
news=$(awk -v wanted="## $version" '/^## / {on = ($0 == wanted); next} on' NEWS.md)
[ -n "${news//[[:space:]]/}" ] || stop "NEWS.md says nothing about $version."

run=$(gh api "repos/$GH_REPO/actions/workflows/build.yml/runs?head_sha=$GITHUB_SHA&event=push&status=success" --jq '.workflow_runs[0].id // empty')
[ -n "$run" ] || stop "The build of this commit isn't green yet. Wait for it and start this again."
id=$(gh api "repos/$GH_REPO/actions/runs/$run/artifacts?per_page=100" --jq '[.artifacts[] | select(.name == "Loopway.ipa" and (.expired | not))][0].id // empty')
[ -n "$id" ] || stop "The build has no IPA anymore. Run the Build workflow on main again."
mkdir -p files
gh api "repos/$GH_REPO/actions/artifacts/$id/zip" > files/Loopway.ipa

python3 -I - files/Loopway.ipa "$version" "$(./tools/source.sh)" << 'CHECK' || stop "The IPA doesn't belong to this commit."
import plistlib, sys, zipfile
ipa, version, source = sys.argv[1:]
with zipfile.ZipFile(ipa) as archive:
    about = plistlib.loads(archive.read("Payload/Loopway.app/Info.plist"))
    archive.getinfo("Payload/Loopway.app/PlugIns/LoopwayTunnel.appex/Info.plist")
sys.exit(about["CFBundleShortVersionString"] != version or about["LoopwaySource"] != source)
CHECK

sum=$(sha256sum files/Loopway.ipa | cut -d' ' -f1)
printf '%s\n\nTo install it, see the [README](https://github.com/%s#install). Not made by or connected to any VPN provider.\n\nSHA-256 of `Loopway.ipa`: `%s`\n' "$news" "$GH_REPO" "$sum" > files/notes.md
gh release create "v$version" files/Loopway.ipa --target "$GITHUB_SHA" --title "Loopway $version" --notes-file files/notes.md

# Last, so that nobody is told about a version that can't be loaded yet. main may have moved.
git fetch -q --depth=1 origin main
git checkout -q --detach FETCH_HEAD
python3 -I tools/feather.py files/Loopway.ipa
git add feather.json
git diff --cached --quiet && exit 0
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git commit -qm "Offer Loopway $version in Feather"
git push -q origin HEAD:main || stop "The release is out, but feather.json could not be changed. Is main protected?"
