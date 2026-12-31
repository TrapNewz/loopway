#!/bin/bash
# Puts test files into a draft release, which only people who can write to this repository
# see: tools/handout.sh <file>...
set -euo pipefail
name=test-build
id=$(gh api "repos/$GH_REPO/releases?per_page=100" --jq "[.[] | select(.draft and .name == \"$name\")][0].id // empty")
if [ -z "$id" ]; then
  id=$(gh api "repos/$GH_REPO/releases" -f tag_name=$name -f name=$name -F draft=true \
    -f body="Files of the newest build, for trying. Not a release: the public one comes from the Publish workflow." --jq .id)
fi
for file in "$@"; do
  old=$(gh api "repos/$GH_REPO/releases/$id/assets?per_page=100" --jq ".[] | select(.name == \"$(basename "$file")\") | .id")
  for asset in $old; do gh api -X DELETE "repos/$GH_REPO/releases/assets/$asset"; done
  curl -sSf -X POST -H "Authorization: Bearer $GH_TOKEN" -H "Content-Type: application/octet-stream" --data-binary "@$file" \
    "https://uploads.github.com/repos/$GH_REPO/releases/$id/assets?name=$(basename "$file")" > /dev/null
  echo "$(basename "$file") $(wc -c < "$file")"
done
