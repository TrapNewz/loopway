#!/bin/bash
# Only for publish.yml. Releases the IPA of the green build of exactly this commit, and offers it
# in feather.json in the same run. Either both happen or none.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '/MARKETING_VERSION:/ {print $2; exit}' project.yml)
stop() { echo "::error title=Nothing was published::$1"; exit 1; }

# Nothing, "true" for one that an earlier try left behind and nobody can see, or "false".
draft=$(gh release view "v$version" --json isDraft --jq .isDraft 2> /dev/null || true)
if [ "$draft" = false ]; then stop "Version $version is already out. Raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml first."; fi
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

# Exactly what NEWS.md says: the owner approves that text.
printf '%s\n' "$news" | sed '/./,$!d' > files/notes.md
title="Loopway $version, test version"
# Nobody sees a draft.
if [ "$draft" = true ]; then
  gh release upload "v$version" files/Loopway.ipa --clobber
  gh release edit "v$version" --target "$GITHUB_SHA" --title "$title" --notes-file files/notes.md
else
  gh release create "v$version" files/Loopway.ipa --draft --target "$GITHUB_SHA" --title "$title" --notes-file files/notes.md
fi

# The list for Feather, on the newest main, which may have moved.
offer() {
  git fetch -q --depth=1 origin main && git checkout -q --force --detach FETCH_HEAD || return 1
  python3 -I tools/feather.py files/Loopway.ipa || return 1
  git add feather.json
  git diff --cached --quiet && return 0
  git commit -qm "Offer Loopway $version in Feather"
}
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
offer || stop "feather.json could not be made. The release is still a draft."

# First the file, then the list: nobody is told about a version that can't be loaded yet.
gh release edit "v$version" --draft=false
isOffered=
for _ in 1 2 3; do
  # Someone else may have changed main in between.
  if git push -q origin HEAD:main; then isOffered=yes; break; fi
  sleep "${PAUSE:-3}"
  offer || break
done
if [ -z "$isOffered" ]; then
  gh release edit "v$version" --draft
  # Or the next try would use it again, for another commit.
  gh api -X DELETE "repos/$GH_REPO/git/refs/tags/v$version" > /dev/null
  stop "feather.json could not be changed, so the release was taken back. Is main protected?"
fi

python3 -I tools/offered.py files/Loopway.ipa || { echo "::error title=Look at the release now::Loopway $version is out, but what Feather gets doesn't fit it."; exit 1; }
